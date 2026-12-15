// The resolver relations (NM-21, docs/design/csharp-parity.md): what the compiler knows, as `row` records of the export.
// Declarations, types, generics, attributes, interface mapping, calls, arguments, constants, assignments, lambdas,
// catches, throws, metrics and guards from the control-flow graph. No library is named here.
using System;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using Microsoft.CodeAnalysis.FlowAnalysis;
using Microsoft.CodeAnalysis.Operations;
using Microsoft.CodeAnalysis.Text;

namespace NoemaCsExport
{
    internal static partial class Program
    {
        /// <summary>The assembly names of every project the entry loads: their symbols are repository symbols.</summary>
        internal static HashSet<string> RepoAssemblies = new HashSet<string>(StringComparer.Ordinal);

        /// <summary>Project files whose restore inventory is written: a multi-targeted project loads once per framework.</summary>
        private static readonly HashSet<string> ManifestDone = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        private const int GuardConds = 8, GuardAlts = 6;

        private sealed class Rows
        {
            private readonly StringBuilder _sb;
            private readonly Action<string> _count;
            private readonly CSharpCompilation _comp;
            private readonly Dictionary<string, string> _fullOf;
            private readonly HashSet<string> _seen = new HashSet<string>(StringComparer.Ordinal);
            private readonly Dictionary<SyntaxTree, int[]> _bytes = new Dictionary<SyntaxTree, int[]>();
            private readonly INamedTypeSymbol _exprTree;

            private SyntaxTree _tree;
            private SemanticModel _model;
            private TextSpan _cur;
            private Dictionary<string, (TextSpan span, ITypeSymbol type)> _trefs;
            private List<string> _trefOrder;
            private Dictionary<string, (SyntaxNode node, int loc)> _metric;
            private Dictionary<string, int> _decisions;
            private List<(SyntaxNode site, string caller)> _sites;

            public Rows(StringBuilder sb, Action<string> count, CSharpCompilation comp, Dictionary<string, string> fullOf)
            {
                _sb = sb; _count = count; _comp = comp; _fullOf = fullOf;
                _exprTree = comp.GetTypeByMetadataName("System.Linq.Expressions.Expression`1");
                RepoAssemblies.Add(comp.AssemblyName ?? "");
            }

            public void All()
            {
                foreach (var tree in _comp.SyntaxTrees)
                {
                    _tree = tree;
                    _model = _comp.GetSemanticModel(tree);
                    _trefs = new Dictionary<string, (TextSpan, ITypeSymbol)>(StringComparer.Ordinal);
                    _trefOrder = new List<string>();
                    _metric = new Dictionary<string, (SyntaxNode, int)>(StringComparer.Ordinal);
                    _decisions = new Dictionary<string, int>(StringComparer.Ordinal);
                    var root = tree.GetRoot();
                    Declarations(root);
                    Bodies(root);
                    Metrics();
                    TypeRefs();
                }
            }

            // ---- output ----

            private void Row(string rel, TextSpan key, params string[] cols)
            {
                var (lo, hi) = Bytes(_tree, key);
                var line = new StringBuilder("row\t").Append(rel).Append('\t').Append(Hex(_tree.FilePath)).Append('\t')
                    .Append(lo.ToString(CultureInfo.InvariantCulture)).Append('\t').Append(hi.ToString(CultureInfo.InvariantCulture));
                foreach (var c in cols) line.Append('\t').Append(Hex(c ?? ""));
                var s = line.ToString();
                if (!_seen.Add(s)) return;
                _sb.Append(s).Append('\n');
                _count("row." + rel);
            }

            private static string N(int n) => n.ToString(CultureInfo.InvariantCulture);

            /// <summary>A node column: the byte range of the node in its file.</summary>
            private string S(SyntaxNode n) => S(n.Span);

            private string S(TextSpan span)
            {
                var (lo, hi) = Bytes(_tree, span);
                return "b" + N(lo) + "-" + N(hi);
            }

            private (int, int) Bytes(SyntaxTree tree, TextSpan span)
            {
                var m = ByteMap(tree);
                return (m[Math.Min(span.Start, m.Length - 1)], m[Math.Min(span.End, m.Length - 1)]);
            }

            /// <summary>The byte offset of each character position: UTF-8, after a byte-order mark the file has.</summary>
            private int[] ByteMap(SyntaxTree tree)
            {
                if (_bytes.TryGetValue(tree, out var m)) return m;
                var text = tree.GetText().ToString();
                var bom = 0;
                if (_fullOf.TryGetValue(tree.FilePath, out var full) && File.Exists(full))
                {
                    using var f = File.OpenRead(full);
                    var b = new byte[3];
                    if (f.Read(b, 0, 3) == 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) bom = 3;
                }
                m = new int[text.Length + 1];
                m[0] = bom;
                for (int i = 0; i < text.Length; i++)
                {
                    var c = text[i];
                    int len = c < 0x80 ? 1 : c < 0x800 ? 2 : char.IsHighSurrogate(c) ? 4 : char.IsLowSurrogate(c) ? 0 : 3;
                    m[i + 1] = m[i] + len;
                }
                _bytes[tree] = m;
                return m;
            }

            // ---- ids ----

            /// <summary>A symbol's id: its construct name in the repository, `lib:` outside it, `local:` for a local or
            /// parameter; null for what has no id (an anonymous function, a type parameter, an error type).</summary>
            private string SymId(ISymbol s)
            {
                switch (s)
                {
                    case null: return null;
                    case IAliasSymbol a: return SymId(a.Target);
                    case IParameterSymbol p: return LocalId(p);
                    case ILocalSymbol l: return LocalId(l);
                    case IRangeVariableSymbol r: return LocalId(r);
                    case IMethodSymbol m when m.MethodKind == MethodKind.LocalFunction: return LocalFnId(m);
                    case IMethodSymbol m when m.MethodKind == MethodKind.AnonymousFunction: return null;
                    case ITypeParameterSymbol: return null;
                    case IDiscardSymbol: return null;
                    case ITypeSymbol t when t.TypeKind == TypeKind.Error: return null;
                }
                var d = s.OriginalDefinition;
                if (d is IMethodSymbol dm && dm.ReducedFrom != null) d = dm.ReducedFrom.OriginalDefinition;
                if (d is INamedTypeSymbol dn && dn.IsTupleType && dn.TupleUnderlyingType != null) d = dn.TupleUnderlyingType.OriginalDefinition;
                var doc = d.GetDocumentationCommentId();
                if (doc == null) return null;
                if (d is INamespaceSymbol) return "csharp.namespace:" + doc;
                var asm = d.ContainingAssembly?.Name;
                if (asm != null && !RepoAssemblies.Contains(asm)) return "lib:" + asm + ":" + doc;
                return "csharp." + Prefix(d) + ":" + doc;
            }

            private static string Prefix(ISymbol d) => d switch
            {
                INamedTypeSymbol => "type",
                IMethodSymbol m => m.MethodKind == MethodKind.Constructor || m.MethodKind == MethodKind.StaticConstructor ? "ctor" : "method",
                IPropertySymbol => "property",
                IFieldSymbol => "field",
                IEventSymbol => "event",
                _ => "symbol",
            };

            /// <summary>The member a body belongs to: an anonymous function's enclosing member, an accessor's property or event.</summary>
            private static ISymbol Norm(ISymbol s)
            {
                while (s is IMethodSymbol m)
                {
                    if (m.MethodKind == MethodKind.AnonymousFunction) { s = m.ContainingSymbol; continue; }
                    if (m.AssociatedSymbol != null && m.MethodKind != MethodKind.Ordinary) return m.AssociatedSymbol;
                    return m;
                }
                return s;
            }

            private string Offset(ISymbol s)
            {
                var loc = s.Locations.FirstOrDefault(l => l.IsInSource);
                return loc == null ? "-" : N(Bytes(loc.SourceTree, loc.SourceSpan).Item1);
            }

            private string LocalId(ISymbol s) => "local:" + (SymId(Norm(s.ContainingSymbol)) ?? "?") + "#" + s.Name + "@" + Offset(s);

            private string LocalFnId(IMethodSymbol m) => "csharp.method:" + (StripPrefix(SymId(Norm(m.ContainingSymbol))) ?? "?") + "#" + m.Name + "@" + Offset(m);

            private static string StripPrefix(string id)
            {
                if (id == null || !id.StartsWith("csharp.", StringComparison.Ordinal)) return id;
                var i = id.IndexOf(':');
                return i < 0 ? id : id.Substring(i + 1);
            }

            private string CallerId(SyntaxNode n) => SymId(Norm(_model.GetEnclosingSymbol(n.SpanStart))) ?? "";

            // ---- type references ----

            /// <summary>A type use, `tref:` and its fully qualified display; the file's `type_ref` rows are written at the end.</summary>
            private string Tref(ITypeSymbol t)
            {
                if (t == null) return "";
                var s = "tref:" + TText(t);
                if (!_trefs.ContainsKey(s)) { _trefs[s] = (_cur, t); _trefOrder.Add(s); }
                return s;
            }

            private static INamedTypeSymbol Named(INamedTypeSymbol n)
            {
                if (n.IsUnboundGenericType) n = n.OriginalDefinition;
                if (n.IsTupleType && n.TupleUnderlyingType != null) n = n.TupleUnderlyingType;
                return n;
            }

            private static string TText(ITypeSymbol t)
            {
                switch (t)
                {
                    case ITypeParameterSymbol tp: return (tp.TypeParameterKind == TypeParameterKind.Method ? "!!" : "!") + N(tp.Ordinal);
                    case IArrayTypeSymbol a: return TText(a.ElementType) + "[" + new string(',', a.Rank - 1) + "]";
                    case IPointerTypeSymbol p: return TText(p.PointedAtType) + "*";
                    case IDynamicTypeSymbol: return "dynamic";
                    case INamedTypeSymbol n0:
                    {
                        if (n0.TypeKind == TypeKind.Error) return "?" + n0.Name;
                        var n = Named(n0);
                        if (n.OriginalDefinition.SpecialType == SpecialType.System_Nullable_T && n.TypeArguments.Length == 1)
                            return TText(n.TypeArguments[0]) + "?";
                        string head;
                        if (n.ContainingType != null) head = TText(n.ContainingType) + "." + n.Name;
                        else if (n.Arity == 0) return n.WithNullableAnnotation(NullableAnnotation.NotAnnotated).ToDisplayString(SymbolDisplayFormat.FullyQualifiedFormat);
                        else head = "global::" + (n.ContainingNamespace == null || n.ContainingNamespace.IsGlobalNamespace ? "" : n.ContainingNamespace.ToDisplayString() + ".") + n.Name;
                        return n.Arity == 0 ? head : head + "<" + string.Join(", ", n.TypeArguments.Select(TText)) + ">";
                    }
                    default: return t.ToDisplayString(SymbolDisplayFormat.FullyQualifiedFormat);
                }
            }

            /// <summary>`type_ref` and `type_ref_arg` of every type use of the file, at its first use, arguments included.</summary>
            private void TypeRefs()
            {
                for (int i = 0; i < _trefOrder.Count; i++)
                {
                    var s = _trefOrder[i];
                    var (span, t) = _trefs[s];
                    _cur = span;
                    if (!(t is INamedTypeSymbol n0) || n0.TypeKind == TypeKind.Error) continue;
                    var n = Named(n0);
                    var def = SymId(n.OriginalDefinition);
                    if (def != null) Row("type_ref", span, s, def);
                    for (int k = 0; k < n.TypeArguments.Length; k++)
                        Row("type_ref_arg", span, s, N(k), Tref(n.TypeArguments[k]));
                }
            }

            // ---- declarations ----

            private void Declarations(SyntaxNode root)
            {
                if (root is CompilationUnitSyntax cu) TopLevel(cu);
                foreach (var node in root.DescendantNodes())
                {
                    switch (node)
                    {
                        case BaseNamespaceDeclarationSyntax ns:
                        {
                            var sym = _model.GetDeclaredSymbol(ns) as INamespaceSymbol;
                            var parts = ns.Name.ToString().Split('.').Length;
                            for (var s = sym; s != null && !s.IsGlobalNamespace && parts-- > 0; s = s.ContainingNamespace)
                                Decl(s, SymId(s), "namespace", ns);
                            break;
                        }
                        case BaseTypeDeclarationSyntax td:
                            if (_model.GetDeclaredSymbol(td) is INamedTypeSymbol t1) TypeDecl(td, t1);
                            break;
                        case DelegateDeclarationSyntax dd:
                            if (_model.GetDeclaredSymbol(dd) is INamedTypeSymbol t2) TypeDecl(dd, t2);
                            break;
                        case BaseMethodDeclarationSyntax md:
                            if (_model.GetDeclaredSymbol(md) is IMethodSymbol m1) MethodDecl(md, m1);
                            break;
                        case LocalFunctionStatementSyntax lf:
                            if (_model.GetDeclaredSymbol(lf) is IMethodSymbol m2) MethodDecl(lf, m2);
                            break;
                        case BasePropertyDeclarationSyntax pd when pd is PropertyDeclarationSyntax || pd is IndexerDeclarationSyntax:
                            if (_model.GetDeclaredSymbol(pd) is IPropertySymbol p) PropertyDecl(pd, p);
                            break;
                        case EventDeclarationSyntax ed:
                            if (_model.GetDeclaredSymbol(ed) is IEventSymbol e1) EventDecl(ed, e1);
                            break;
                        case BaseFieldDeclarationSyntax fd:
                            foreach (var v in fd.Declaration.Variables)
                            {
                                var s = _model.GetDeclaredSymbol(v);
                                if (s is IFieldSymbol f) FieldDecl(v, f);
                                else if (s is IEventSymbol e2) EventDecl(v, e2);
                            }
                            break;
                        case EnumMemberDeclarationSyntax em:
                            if (_model.GetDeclaredSymbol(em) is IFieldSymbol ef) FieldDecl(em, ef);
                            break;
                        case AttributeSyntax a:
                            Attribute(a);
                            break;
                    }
                }
            }

            private void Decl(ISymbol sym, string id, string kind, SyntaxNode node)
            {
                if (id == null) return;
                _cur = node.Span;
                ISymbol c = sym is IMethodSymbol { MethodKind: MethodKind.LocalFunction } ? Norm(sym.ContainingSymbol) : sym.ContainingSymbol;
                var cid = c == null || (c is INamespaceSymbol cn && cn.IsGlobalNamespace) ? "" : SymId(c) ?? "";
                Row("decl", node.Span, id, kind, sym.Name, cid, S(node));
            }

            private static SyntaxTokenList ModifierTokens(SyntaxNode node) => node switch
            {
                MemberDeclarationSyntax md => md.Modifiers,
                LocalFunctionStatementSyntax lf => lf.Modifiers,
                VariableDeclaratorSyntax v when v.Parent?.Parent is BaseFieldDeclarationSyntax f => f.Modifiers,
                _ => default,
            };

            private void Modifiers(ISymbol sym, string id, SyntaxNode node)
            {
                var ms = new List<string>();
                switch (sym.DeclaredAccessibility)
                {
                    case Accessibility.Public: ms.Add("public"); break;
                    case Accessibility.Private: ms.Add("private"); break;
                    case Accessibility.Protected: ms.Add("protected"); break;
                    case Accessibility.Internal: ms.Add("internal"); break;
                    case Accessibility.ProtectedOrInternal: ms.Add("protected"); ms.Add("internal"); break;
                    case Accessibility.ProtectedAndInternal: ms.Add("private"); ms.Add("protected"); break;
                }
                if (sym.IsStatic) ms.Add("static");
                if (sym.IsAbstract) ms.Add("abstract");
                if (sym.IsVirtual) ms.Add("virtual");
                if (sym.IsOverride) ms.Add("override");
                if (sym.IsSealed) ms.Add("sealed");
                if (sym.IsExtern) ms.Add("extern");
                if (sym is IMethodSymbol m && m.IsAsync) ms.Add("async");
                if ((sym is IFieldSymbol f && f.IsReadOnly) || (sym is INamedTypeSymbol t && t.IsReadOnly) || (sym is IMethodSymbol m2 && m2.IsReadOnly)) ms.Add("readonly");
                if (sym is IFieldSymbol f2 && f2.IsConst) ms.Add("const");
                foreach (var tok in ModifierTokens(node))
                {
                    if (tok.IsKind(SyntaxKind.PartialKeyword)) ms.Add("partial");
                    else if (tok.IsKind(SyntaxKind.NewKeyword)) ms.Add("new");
                }
                foreach (var x in ms.Distinct()) Row("modifier", node.Span, id, x);
            }

            /// <summary>Whether this declaration is the first of the symbol's (by file, then position): the symbol's own rows go there.</summary>
            private static bool IsPrimary(ISymbol sym, SyntaxNode node)
            {
                var first = sym.DeclaringSyntaxReferences.OrderBy(r => r.SyntaxTree.FilePath, StringComparer.Ordinal).ThenBy(r => r.Span.Start).FirstOrDefault();
                return first == null || (first.SyntaxTree == node.SyntaxTree && first.Span.Start == node.SpanStart);
            }

            private static string TypeKindOf(INamedTypeSymbol t) => t.TypeKind switch
            {
                TypeKind.Class => t.IsRecord ? "record" : "class",
                TypeKind.Struct => t.IsRecord ? "record_struct" : "struct",
                TypeKind.Interface => "interface",
                TypeKind.Enum => "enum",
                TypeKind.Delegate => "delegate",
                _ => t.TypeKind.ToString().ToLowerInvariant(),
            };

            private void TypeDecl(SyntaxNode node, INamedTypeSymbol sym)
            {
                var id = SymId(sym);
                if (id == null) return;
                Decl(sym, id, "type", node);
                if (!IsPrimary(sym, node)) return;
                var k = node.Span;
                Row("type_kind", k, id, TypeKindOf(sym));
                Modifiers(sym, id, node);
                if (sym.TypeKind != TypeKind.Interface && sym.BaseType != null) Row("inherits", k, id, Tref(sym.BaseType));
                foreach (var i in sym.AllInterfaces) Row("implements", k, id, Tref(i));
                foreach (var i in sym.Interfaces) Row("implements_direct", k, id, Tref(i));
                TypeParams(id, sym.TypeParameters, k);
                if (sym.DelegateInvokeMethod is IMethodSymbol inv)
                {
                    Row("member_type", k, id, Tref(inv.ReturnType));
                    Params(id, inv.Parameters, k);
                }
                if (sym.TypeKind != TypeKind.Interface)
                    foreach (var iface in sym.AllInterfaces)
                        foreach (var m in iface.GetMembers())
                        {
                            if (!(m is IPropertySymbol || m is IEventSymbol || (m is IMethodSymbol mm && mm.MethodKind == MethodKind.Ordinary))) continue;
                            if (!m.IsAbstract && !m.IsVirtual) continue;
                            var impl = sym.FindImplementationForInterfaceMember(m);
                            if (impl == null || SymbolEqualityComparer.Default.Equals(impl.OriginalDefinition, m.OriginalDefinition)) continue;
                            var a = SymId(impl);
                            var b = SymId(m);
                            if (a != null && b != null) Row("implements_member", k, a, b);
                        }
                // a primary constructor and a record's positional properties are declared by the type's parameter list
                if (node is TypeDeclarationSyntax tds && tds.ParameterList != null)
                {
                    var ctor = sym.InstanceConstructors.FirstOrDefault(c => c.DeclaringSyntaxReferences.Any(r => r.SyntaxTree == tds.SyntaxTree && r.Span.Start == tds.SpanStart));
                    if (ctor != null && SymId(ctor) is string cid)
                    {
                        Decl(ctor, cid, "ctor", tds.ParameterList);
                        Modifiers(ctor, cid, tds.ParameterList);
                        Params(cid, ctor.Parameters, tds.ParameterList.Span);
                    }
                    if (sym.IsRecord)
                        foreach (var prm in tds.ParameterList.Parameters)
                        {
                            var prop = sym.GetMembers(prm.Identifier.ValueText).OfType<IPropertySymbol>()
                                .FirstOrDefault(p => p.DeclaringSyntaxReferences.Any(r => r.SyntaxTree == prm.SyntaxTree && r.Span == prm.Span));
                            if (prop == null || !(SymId(prop) is string pid)) continue;
                            Decl(prop, pid, "property", prm);
                            Modifiers(prop, pid, prm);
                            Row("member_type", prm.Span, pid, Tref(prop.Type));
                        }
                }
            }

            private void TypeParams(string id, ImmutableArray<ITypeParameterSymbol> tps, TextSpan k)
            {
                foreach (var tp in tps)
                {
                    var i = N(tp.Ordinal);
                    Row("type_param", k, id, i, tp.Name);
                    foreach (var ct in tp.ConstraintTypes) Row("type_param_constraint", k, id, i, "type", Tref(ct));
                    if (tp.HasReferenceTypeConstraint) Row("type_param_constraint", k, id, i, "class", "");
                    if (tp.HasUnmanagedTypeConstraint) Row("type_param_constraint", k, id, i, "unmanaged", "");
                    else if (tp.HasValueTypeConstraint) Row("type_param_constraint", k, id, i, "struct", "");
                    if (tp.HasConstructorConstraint) Row("type_param_constraint", k, id, i, "new", "");
                    if (tp.HasNotNullConstraint) Row("type_param_constraint", k, id, i, "notnull", "");
                }
            }

            private void Params(string id, ImmutableArray<IParameterSymbol> ps, TextSpan k)
            {
                foreach (var p in ps)
                {
                    Row("param", k, id, N(p.Ordinal), p.Name, Tref(p.Type));
                    // the parameter as a declared symbol, so a rule can join a `resolves` of its uses to `param`
                    var ds = p.DeclaringSyntaxReferences.FirstOrDefault(r => r.SyntaxTree == _tree)?.GetSyntax();
                    if (ds != null && SymId(p.ContainingSymbol) == id) Row("decl", k, LocalId(p), "parameter", p.Name, id, S(ds));
                }
            }

            private void RegisterMetric(string id, SyntaxNode node)
            {
                var ls = node.GetLocation().GetLineSpan();
                if (!_metric.ContainsKey(id)) _metric[id] = (node, ls.EndLinePosition.Line - ls.StartLinePosition.Line + 1);
            }

            private void MethodDecl(SyntaxNode node, IMethodSymbol m)
            {
                var id = SymId(m);
                if (id == null) return;
                var kind = m.MethodKind switch
                {
                    MethodKind.Constructor or MethodKind.StaticConstructor => "ctor",
                    MethodKind.UserDefinedOperator or MethodKind.Conversion => "operator",
                    MethodKind.LocalFunction => "local_function",
                    _ => "method",
                };
                Decl(m, id, kind, node);
                RegisterMetric(id, node);
                if (m.PartialDefinitionPart != null) return;
                var k = node.Span;
                Modifiers(m, id, node);
                TypeParams(id, m.TypeParameters, k);
                if (kind != "ctor" && m.MethodKind != MethodKind.Destructor) Row("member_type", k, id, Tref(m.ReturnType));
                Params(id, m.Parameters, k);
                if (m.OverriddenMethod != null && SymId(m.OverriddenMethod) is string b) Row("overrides", k, id, b);
            }

            /// <summary>The entry point the compiler synthesizes for top-level statements, declared by the first statement.</summary>
            private void TopLevel(CompilationUnitSyntax cu)
            {
                var first = cu.Members.OfType<GlobalStatementSyntax>().FirstOrDefault();
                if (first == null || !(_model.GetEnclosingSymbol(first.Statement.SpanStart) is IMethodSymbol m)) return;
                var id = SymId(m);
                if (id == null) return;
                Decl(m, id, "method", first);
                Modifiers(m, id, first);
                Row("member_type", first.Span, id, Tref(m.ReturnType));
                Params(id, m.Parameters, first.Span);
            }

            private void PropertyDecl(SyntaxNode node, IPropertySymbol p)
            {
                var id = SymId(p);
                if (id == null) return;
                Decl(p, id, p.IsIndexer ? "indexer" : "property", node);
                RegisterMetric(id, node);
                var k = node.Span;
                Modifiers(p, id, node);
                Row("member_type", k, id, Tref(p.Type));
                Params(id, p.Parameters, k);
                if (p.OverriddenProperty != null && SymId(p.OverriddenProperty) is string b) Row("overrides", k, id, b);
            }

            private void EventDecl(SyntaxNode node, IEventSymbol e)
            {
                var id = SymId(e);
                if (id == null) return;
                Decl(e, id, "event", node);
                if (node is EventDeclarationSyntax) RegisterMetric(id, node);
                var k = node.Span;
                Modifiers(e, id, node);
                Row("member_type", k, id, Tref(e.Type));
                if (e.OverriddenEvent != null && SymId(e.OverriddenEvent) is string b) Row("overrides", k, id, b);
            }

            private void FieldDecl(SyntaxNode node, IFieldSymbol f)
            {
                var id = SymId(f);
                if (id == null) return;
                Decl(f, id, "field", node);
                Modifiers(f, id, node);
                Row("member_type", node.Span, id, Tref(f.Type));
            }

            // ---- attributes ----

            private void Attribute(AttributeSyntax a)
            {
                if (!(a.Parent is AttributeListSyntax list)) return;
                _cur = a.Span;
                var target = list.Target?.Identifier.ValueText ?? "";
                if (target == "assembly" || target == "module")
                {
                    var all = _comp.Assembly.GetAttributes().AddRange(_comp.SourceModule.GetAttributes());
                    AttrOf("asm:" + (_comp.AssemblyName ?? ""), all, 0, "", a);
                    return;
                }
                var owner = list.Parent;
                var syms = new List<ISymbol>();
                switch (owner)
                {
                    case BaseFieldDeclarationSyntax fd:
                        syms.AddRange(fd.Declaration.Variables.Select(v => _model.GetDeclaredSymbol(v)).Where(s => s != null));
                        break;
                    case ParameterSyntax p when target == "" || target == "param":
                        if (_model.GetDeclaredSymbol(p) is ISymbol ps) syms.Add(ps);
                        break;
                    case MemberDeclarationSyntax md:
                        if (_model.GetDeclaredSymbol(md) is ISymbol ms) syms.Add(ms);
                        break;
                    case LocalFunctionStatementSyntax lf:
                        if (_model.GetDeclaredSymbol(lf) is ISymbol ls) syms.Add(ls);
                        break;
                }
                foreach (var s in syms)
                {
                    var id = SymId(s);
                    if (id == null) continue;
                    if (target == "return")
                    {
                        if (s is IMethodSymbol m) AttrOf(id, m.GetReturnTypeAttributes(), s.GetAttributes().Length, "return:", a);
                    }
                    else if (target == "" || target == "type" || target == "method" || target == "param" || target == "property" || target == "event"
                             || (target == "field" && s is IFieldSymbol))
                        AttrOf(id, s.GetAttributes(), 0, "", a);
                }
            }

            private void AttrOf(string sym, ImmutableArray<AttributeData> datas, int offset, string prefix, AttributeSyntax a)
            {
                for (int i = 0; i < datas.Length; i++)
                {
                    var r = datas[i].ApplicationSyntaxReference;
                    if (r == null || r.SyntaxTree != a.SyntaxTree || r.Span != a.Span) continue;
                    var d = datas[i];
                    var cls = SymId(d.AttributeClass) ?? "";
                    var idx = N(i + offset);
                    if (d.ConstructorArguments.Length == 0 && d.NamedArguments.Length == 0)
                        Row("attribute", a.Span, sym, cls, idx, prefix, "");
                    for (int k = 0; k < d.ConstructorArguments.Length; k++)
                        AttrArg(sym, cls, idx, prefix + "#" + N(k), d.ConstructorArguments[k], a);
                    foreach (var kv in d.NamedArguments)
                        AttrArg(sym, cls, idx, prefix + kv.Key, kv.Value, a);
                    return;
                }
            }

            private void AttrArg(string sym, string cls, string idx, string name, TypedConstant tc, AttributeSyntax a)
            {
                if (tc.Kind == TypedConstantKind.Array && !tc.IsNull)
                {
                    if (tc.Values.Length == 0) Row("attribute", a.Span, sym, cls, idx, name + "[]", "");
                    for (int j = 0; j < tc.Values.Length; j++)
                        Row("attribute", a.Span, sym, cls, idx, name + "[" + N(j) + "]", TcText(tc.Values[j]));
                }
                else Row("attribute", a.Span, sym, cls, idx, name, TcText(tc));
            }

            private string TcText(TypedConstant tc)
            {
                if (tc.IsNull) return "null";
                if (tc.Kind == TypedConstantKind.Type) return Tref(tc.Value as ITypeSymbol);
                if (tc.Kind == TypedConstantKind.Error) return "?";
                return ConstText(tc.Value);
            }

            /// <summary>A constant as invariant text: a string its text, `null`, `true`/`false`, a char itself, numbers invariant.</summary>
            private static string ConstText(object v) => v switch
            {
                null => "null",
                string s => s,
                bool b => b ? "true" : "false",
                char c => c.ToString(),
                IFormattable f => f.ToString(null, CultureInfo.InvariantCulture),
                _ => v.ToString(),
            };

            // ---- bodies ----

            private void Bodies(SyntaxNode root)
            {
                foreach (var node in root.DescendantNodesAndSelf())
                {
                    IOperation op = null;
                    ISymbol owner = null;
                    switch (node)
                    {
                        case CompilationUnitSyntax cu when cu.Members.OfType<GlobalStatementSyntax>().Any():
                            op = _model.GetOperation(cu);
                            break;
                        case BaseMethodDeclarationSyntax md:
                            op = _model.GetOperation(md);
                            owner = _model.GetDeclaredSymbol(md);
                            break;
                        case AccessorDeclarationSyntax ad when ad.Body != null || ad.ExpressionBody != null:
                            op = _model.GetOperation(ad);
                            owner = Norm(_model.GetDeclaredSymbol(ad));
                            break;
                        case ArrowExpressionClauseSyntax ae when ae.Parent is PropertyDeclarationSyntax || ae.Parent is IndexerDeclarationSyntax:
                            op = _model.GetOperation(ae);
                            owner = _model.GetDeclaredSymbol(ae.Parent);
                            break;
                        case EqualsValueClauseSyntax ev when (ev.Parent is VariableDeclaratorSyntax { Parent.Parent: BaseFieldDeclarationSyntax }) || ev.Parent is PropertyDeclarationSyntax:
                            op = _model.GetOperation(ev);
                            break;
                    }
                    if (op == null) continue;
                    _sites = new List<(SyntaxNode, string)>();
                    Visit(op);
                    var ownerId = owner == null ? null : SymId(owner);
                    ControlFlowGraph g = null;
                    try
                    {
                        g = op switch
                        {
                            IMethodBodyOperation mb => ControlFlowGraph.Create(mb),
                            IConstructorBodyOperation cb => ControlFlowGraph.Create(cb),
                            IFieldInitializerOperation fi => ControlFlowGraph.Create(fi),
                            IPropertyInitializerOperation pi => ControlFlowGraph.Create(pi),
                            IBlockOperation b when b.Parent == null => ControlFlowGraph.Create(b),
                            _ => null,
                        };
                    }
                    catch (Exception) { g = null; }
                    if (g == null) continue;
                    var done = new HashSet<(int, int, int)>();
                    Graph(g, ownerId, done);
                }
            }

            private void Visit(IOperation o)
            {
                if (o.Syntax == null || o.Syntax.SyntaxTree != _tree) return;
                Emit(o);
                if (o is INameOfOperation) return;
                foreach (var c in o.ChildOperations) Visit(c);
            }

            private static IOperation Unwrap(IOperation o)
            {
                while (o is IConversionOperation c && c.IsImplicit) o = c.Operand;
                return o;
            }

            private static string[] AccessKinds(IOperation op) => op.Parent switch
            {
                ISimpleAssignmentOperation sa when sa.Target == op => new[] { "set" },
                ICompoundAssignmentOperation ca when ca.Target == op => new[] { "get", "set" },
                ICoalesceAssignmentOperation co when co.Target == op => new[] { "get", "set" },
                IIncrementOrDecrementOperation inc when inc.Target == op => new[] { "get", "set" },
                _ => new[] { "get" },
            };

            private void Emit(IOperation o)
            {
                switch (o)
                {
                    case IInvocationOperation inv:
                    {
                        var t = inv.TargetMethod;
                        string kind = "invoke";
                        if (t.MethodKind == MethodKind.DelegateInvoke) kind = "delegate";
                        else if (inv.Instance?.Syntax is BaseExpressionSyntax
                                 || (inv.Syntax is ConstructorInitializerSyntax ci && ci.IsKind(SyntaxKind.BaseConstructorInitializer))) kind = "base";
                        ITypeSymbol recv = inv.Instance != null ? Unwrap(inv.Instance).Type : null;
                        if (inv.Instance == null && t.IsExtensionMethod && inv.Arguments.Length > 0
                            && inv.Syntax is InvocationExpressionSyntax ie && ie.Expression is MemberAccessExpressionSyntax ma
                            && inv.Arguments[0].Value.Syntax == ma.Expression)
                            recv = Unwrap(inv.Arguments[0].Value).Type;
                        Call(inv, t, kind, recv, inv.Arguments, t.IsGenericMethod ? t.TypeArguments : ImmutableArray<ITypeSymbol>.Empty);
                        break;
                    }
                    case IObjectCreationOperation oc when oc.Constructor != null:
                        Call(oc, oc.Constructor, "create", null, oc.Arguments, ImmutableArray<ITypeSymbol>.Empty);
                        // the type built, also when its constructor is implicit and has no declaration
                        if (oc.Type != null) { _cur = oc.Syntax.Span; Row("value_type", oc.Syntax.Span, S(oc.Syntax), Tref(oc.Type)); }
                        break;
                    case IMethodReferenceOperation mr when SymId(mr.Method) is string mid:
                        // a method group: named without being called (a delegate made from it, a handler passed on)
                        _cur = mr.Syntax.Span;
                        Row("resolves", mr.Syntax.Span, S(mr.Syntax), mid);
                        break;
                    case IPropertyReferenceOperation pr:
                        foreach (var k in AccessKinds(pr))
                            Call(pr, pr.Property, k, pr.Instance == null ? null : Unwrap(pr.Instance).Type, pr.Arguments, ImmutableArray<ITypeSymbol>.Empty);
                        break;
                    case IFieldReferenceOperation fr:
                        foreach (var k in AccessKinds(fr))
                            Call(fr, fr.Field, k, fr.Instance == null ? null : Unwrap(fr.Instance).Type, ImmutableArray<IArgumentOperation>.Empty, ImmutableArray<ITypeSymbol>.Empty);
                        break;
                    case IEventAssignmentOperation ea when ea.EventReference is IEventReferenceOperation er:
                        Call(ea, er.Event, ea.Adds ? "add" : "remove", er.Instance == null ? null : Unwrap(er.Instance).Type,
                            ImmutableArray<IArgumentOperation>.Empty, ImmutableArray<ITypeSymbol>.Empty);
                        break;
                    case ILocalReferenceOperation lr when !lr.IsImplicit:
                        _cur = lr.Syntax.Span;
                        Row("resolves", lr.Syntax.Span, S(lr.Syntax), LocalId(lr.Local));
                        break;
                    case IParameterReferenceOperation pa when !pa.IsImplicit:
                        _cur = pa.Syntax.Span;
                        Row("resolves", pa.Syntax.Span, S(pa.Syntax), LocalId(pa.Parameter));
                        break;
                    case IAssignmentOperation asg when !(asg is IDeconstructionAssignmentOperation):
                        Assign(asg.Syntax, TargetId(asg.Target), asg.Value);
                        break;
                    case IVariableDeclaratorOperation vd:
                    {
                        var init = vd.Initializer ?? (vd.Parent as IVariableDeclarationOperation)?.Initializer;
                        if (init != null) Assign(vd.Syntax, LocalId(vd.Symbol), init.Value);
                        break;
                    }
                    case IFieldInitializerOperation fi:
                        foreach (var f in fi.InitializedFields) Assign(fi.Syntax.Parent ?? fi.Syntax, SymId(f), fi.Value);
                        break;
                    case IPropertyInitializerOperation pi:
                        foreach (var p in pi.InitializedProperties) Assign(pi.Syntax.Parent ?? pi.Syntax, SymId(p), pi.Value);
                        break;
                    case IReturnOperation ret when ret.Kind == OperationKind.Return && ret.ReturnedValue != null:
                        Values(ret.ReturnedValue);
                        break;
                    case ILiteralOperation lit:
                        Const(lit);
                        break;
                    case ITypeOfOperation to when !to.IsImplicit:
                        _cur = to.Syntax.Span;
                        Row("const_value", to.Syntax.Span, S(to.Syntax), Tref(to.TypeOperand));
                        break;
                    case IAnonymousFunctionOperation af:
                    {
                        _cur = af.Syntax.Span;
                        var kind = "delegate";
                        for (var p = af.Parent; p != null && (p is IDelegateCreationOperation || p is IConversionOperation); p = p.Parent)
                            if (_exprTree != null && p.Type is INamedTypeSymbol pt && SymbolEqualityComparer.Default.Equals(pt.OriginalDefinition, _exprTree))
                                kind = "expression_tree";
                        Row("lambda", af.Syntax.Span, S(af.Syntax), CallerId(af.Syntax), kind);
                        break;
                    }
                    case ICatchClauseOperation cc:
                    {
                        _cur = cc.Syntax.Span;
                        var bare = cc.Syntax is CatchClauseSyntax cs && cs.Declaration == null;
                        var v = cc.Locals.Length > 0 ? LocalId(cc.Locals[0]) : "";
                        Row("catch", cc.Syntax.Span, S(cc.Syntax), CallerId(cc.Syntax), bare ? "" : Tref(cc.ExceptionType), v);
                        if (cc.Filter != null) Row("catch_filter", cc.Syntax.Span, S(cc.Syntax), S(cc.Filter.Syntax));
                        break;
                    }
                    case IThrowOperation th:
                        _cur = th.Syntax.Span;
                        Row("throw", th.Syntax.Span, S(th.Syntax), CallerId(th.Syntax), th.Exception == null ? "" : Tref(Unwrap(th.Exception).Type));
                        break;
                }
            }

            private void Call(IOperation o, ISymbol target, string kind, ITypeSymbol recv, ImmutableArray<IArgumentOperation> args, ImmutableArray<ITypeSymbol> typeArgs)
            {
                var tid = SymId(target);
                if (tid == null) return;
                var site = o.Syntax;
                _cur = site.Span;
                var caller = CallerId(site);
                Row("call", site.Span, S(site), caller, tid, kind);
                _sites.Add((site, caller));
                for (int i = 0; i < typeArgs.Length; i++) Row("call_type_arg", site.Span, S(site), N(i), Tref(typeArgs[i]));
                if (recv != null) Row("receiver", site.Span, S(site), Tref(recv));
                foreach (var a in args)
                {
                    if (a.ArgumentKind == ArgumentKind.DefaultValue || a.Parameter == null || a.Value?.Syntax == null) continue;
                    var i = N(a.Parameter.Ordinal);
                    if (a.ArgumentKind == ArgumentKind.ParamArray && a.Value is IArrayCreationOperation ac && ac.IsImplicit && ac.Initializer != null)
                        foreach (var el in ac.Initializer.ElementValues)
                        {
                            _cur = site.Span;
                            Row("arg", site.Span, S(site), i, a.Parameter.Name, S(el.Syntax));
                            Values(el);
                        }
                    else if (!(a.ArgumentKind == ArgumentKind.ParamArray && a.Value.IsImplicit))
                    {
                        _cur = site.Span;
                        Row("arg", site.Span, S(site), i, a.Parameter.Name, S(a.Value.Syntax));
                        Values(a.Value);
                    }
                }
            }

            private string TargetId(IOperation t) => t switch
            {
                IPropertyReferenceOperation p => p.Property.IsIndexer ? (SymId(p.Property) is string ix ? "elem:" + ix : null) : SymId(p.Property),
                IFieldReferenceOperation f => SymId(f.Field),
                ILocalReferenceOperation l => LocalId(l.Local),
                IParameterReferenceOperation pa => LocalId(pa.Parameter),
                IArrayElementReferenceOperation => "elem:",
                IImplicitIndexerReferenceOperation => "elem:",
                _ => null,
            };

            private void Assign(SyntaxNode site, string target, IOperation value)
            {
                if (target == null || value?.Syntax == null || site.SyntaxTree != _tree) return;
                _cur = site.Span;
                Row("assign", site.Span, S(site), target, S(value.Syntax));
                _sites.Add((site, CallerId(site)));
                Values(value);
            }

            /// <summary>`value_type` and `const_value` of a value node, and of the branches a conditional value takes.</summary>
            private void Values(IOperation v)
            {
                if (v?.Syntax == null || v.Syntax.SyntaxTree != _tree) return;
                var u = Unwrap(v);
                var node = u.Syntax ?? v.Syntax;
                _cur = node.Span;
                if (u.Type != null) Row("value_type", node.Span, S(node), Tref(u.Type));
                if (u is ITypeOfOperation to) Row("const_value", node.Span, S(node), Tref(to.TypeOperand));
                else if (u.ConstantValue.HasValue) Row("const_value", node.Span, S(node), ConstText(u.ConstantValue.Value));
                switch (u)
                {
                    case IConditionalOperation c when c.WhenFalse != null && c.Type != null:
                        Values(c.WhenTrue); Values(c.WhenFalse); break;
                    case ICoalesceOperation co:
                        Values(co.Value); Values(co.WhenNull); break;
                    case ISwitchExpressionOperation sw:
                        foreach (var arm in sw.Arms) Values(arm.Value);
                        break;
                }
            }

            private void Const(ILiteralOperation lit)
            {
                if (!lit.ConstantValue.HasValue || lit.IsImplicit) return;
                _cur = lit.Syntax.Span;
                Row("const_value", lit.Syntax.Span, S(lit.Syntax), ConstText(lit.ConstantValue.Value));
            }

            // ---- control flow: complexity and guards ----

            private static (int, int, int) Key(SyntaxNode n) => (n.SpanStart, n.Span.Length, n.RawKind);

            private void Graph(ControlFlowGraph g, string owner, HashSet<(int, int, int)> done)
            {
                var blocks = g.Blocks;
                if (owner != null)
                {
                    _decisions.TryGetValue(owner, out var d0);
                    _decisions[owner] = d0 + blocks.Count(b => b.ConditionKind != ControlFlowConditionKind.None);
                }
                // the block of each syntax node the graph evaluates (first block wins)
                var blockOf = new Dictionary<(int, int, int), int>();
                var lambdas = new List<IFlowAnonymousFunctionOperation>();
                foreach (var b in blocks)
                {
                    var ops = b.BranchValue == null ? b.Operations : b.Operations.Add(b.BranchValue);
                    foreach (var op in ops)
                        foreach (var d in op.DescendantsAndSelf())
                        {
                            if (d.Syntax != null && d.Syntax.SyntaxTree == _tree) blockOf.TryAdd(Key(d.Syntax), b.Ordinal);
                            if (d is IFlowAnonymousFunctionOperation fa) lambdas.Add(fa);
                        }
                }
                var alts = Alternatives(g);
                var dep = ControlDependence(g);
                foreach (var (site, caller) in _sites)
                {
                    var key = Key(site);
                    if (done.Contains(key) || !blockOf.TryGetValue(key, out var bi)) continue;
                    done.Add(key);
                    var a = alts[bi];
                    // a path condition the site does not depend on (it runs whichever way the branch goes) is dropped
                    if (a != null && a != Capped) a = Simplify(a.Select(c => c.Where(l => dep[bi][l >> 1]).ToArray()).ToList()) ?? Capped;
                    _cur = site.Span;
                    if (a == Capped || (a != null && (a.Count > GuardAlts || a.Any(c => c.Length > GuardConds))))
                    {
                        Row("unknown", site.Span, "guard", caller, S(site), "guard.capped");
                        continue;
                    }
                    if (a == null || a.Any(c => c.Length == 0)) continue;
                    for (int i = 0; i < a.Count; i++)
                        foreach (var lit in a[i])
                        {
                            var cond = blocks[lit >> 1].BranchValue.Syntax;
                            Row("guard", site.Span, S(site), N(i), S(cond), (lit & 1) == 1 ? "1" : "0");
                        }
                }
                foreach (var lf in g.LocalFunctions)
                    Graph(g.GetLocalFunctionControlFlowGraph(lf), SymId(lf), done);
                foreach (var fa in lambdas)
                    Graph(g.GetAnonymousFunctionControlFlowGraph(fa), null, done);
            }

            private static readonly List<int[]> Capped = new List<int[]>();

            /// <summary>dep[x][c]: block x is control dependent on the branch of block c, directly or through the
            /// branches x depends on (post-dominators over the whole graph, a block with no successor leaving to a virtual exit).</summary>
            private static bool[][] ControlDependence(ControlFlowGraph g)
            {
                var blocks = g.Blocks;
                int n = blocks.Length, v = n;
                var succ = new List<int>[n];
                for (int i = 0; i < n; i++)
                {
                    succ[i] = new List<int>();
                    var c = blocks[i].ConditionalSuccessor?.Destination;
                    var f = blocks[i].FallThroughSuccessor?.Destination;
                    if (c != null) succ[i].Add(c.Ordinal);
                    if (f != null && !succ[i].Contains(f.Ordinal)) succ[i].Add(f.Ordinal);
                    if (succ[i].Count == 0) succ[i].Add(v);
                }
                var pdom = new bool[n + 1][];
                for (int i = 0; i <= n; i++) { pdom[i] = new bool[n + 1]; for (int j = 0; j <= n; j++) pdom[i][j] = i != v || j == v; }
                for (bool changed = true; changed;)
                {
                    changed = false;
                    for (int i = n - 1; i >= 0; i--)
                        for (int j = 0; j <= n; j++)
                        {
                            bool all = j == i || succ[i].All(s => pdom[s][j]);
                            if (pdom[i][j] != all) { pdom[i][j] = all; changed = true; }
                        }
                }
                var direct = new bool[n][];
                for (int x = 0; x < n; x++)
                {
                    direct[x] = new bool[n];
                    for (int c = 0; c < n; c++)
                    {
                        if (c == x || succ[c].Count < 2 || blocks[c].ConditionKind == ControlFlowConditionKind.None) continue;
                        if (succ[c].Any(s => s < n && pdom[s][x]) && !pdom[c][x]) direct[x][c] = true;
                    }
                }
                var dep = new bool[n][];
                for (int x = 0; x < n; x++)
                {
                    dep[x] = new bool[n];
                    var work = new Stack<int>();
                    for (int c = 0; c < n; c++) if (direct[x][c]) { dep[x][c] = true; work.Push(c); }
                    while (work.Count > 0)
                    {
                        var c = work.Pop();
                        for (int d = 0; d < n; d++) if (direct[c][d] && !dep[x][d]) { dep[x][d] = true; work.Push(d); }
                    }
                }
                return dep;
            }

            /// <summary>For each block, the alternatives (OR of ANDs of branch outcomes, a literal is block*2+polarity) under which
            /// it runs: entry and handler blocks run unconditionally, back edges are cut, the set is simplified.
            /// Null: unreachable. `Capped`: too many to keep.</summary>
            private static List<int[]>[] Alternatives(ControlFlowGraph g)
            {
                var blocks = g.Blocks;
                int n = blocks.Length;
                var roots = new List<int> { 0 };
                void Regions(ControlFlowRegion r)
                {
                    if (r.Kind == ControlFlowRegionKind.Catch || r.Kind == ControlFlowRegionKind.Filter || r.Kind == ControlFlowRegionKind.Finally)
                        roots.Add(r.FirstBlockOrdinal);
                    foreach (var c in r.NestedRegions) Regions(c);
                }
                Regions(g.Root);
                IEnumerable<(int to, int lit)> Succ(BasicBlock b)
                {
                    var c = b.ConditionalSuccessor?.Destination;
                    var f = b.FallThroughSuccessor?.Destination;
                    bool cond = b.ConditionKind != ControlFlowConditionKind.None && b.BranchValue != null && c != null && f != null && c.Ordinal != f.Ordinal;
                    bool whenTrue = b.ConditionKind == ControlFlowConditionKind.WhenTrue;
                    if (c != null) yield return (c.Ordinal, cond ? b.Ordinal * 2 + (whenTrue ? 1 : 0) : -1);
                    if (f != null && (c == null || f.Ordinal != c.Ordinal)) yield return (f.Ordinal, cond ? b.Ordinal * 2 + (whenTrue ? 0 : 1) : -1);
                }
                // back edges by depth-first search from every root
                var state = new int[n];
                var forward = new List<(int from, int to, int lit)>();
                foreach (var r in roots)
                {
                    if (state[r] != 0) continue;
                    var stack = new Stack<(int node, IEnumerator<(int, int)> it)>();
                    state[r] = 1;
                    stack.Push((r, Succ(blocks[r]).GetEnumerator()));
                    while (stack.Count > 0)
                    {
                        var (u, it) = stack.Peek();
                        if (it.MoveNext())
                        {
                            var (v, lit) = it.Current;
                            if (state[v] == 1) continue;
                            forward.Add((u, v, lit));
                            if (state[v] == 0) { state[v] = 1; stack.Push((v, Succ(blocks[v]).GetEnumerator())); }
                        }
                        else { state[u] = 2; stack.Pop(); }
                    }
                }
                var preds = new List<(int from, int lit)>[n];
                var indeg = new int[n];
                for (int i = 0; i < n; i++) preds[i] = new List<(int, int)>();
                foreach (var (u, v, lit) in forward) { preds[v].Add((u, lit)); indeg[v]++; }
                var order = new List<int>();
                var q = new Queue<int>(Enumerable.Range(0, n).Where(i => indeg[i] == 0));
                var deg = (int[])indeg.Clone();
                while (q.Count > 0)
                {
                    var u = q.Dequeue();
                    order.Add(u);
                    foreach (var (x, v, _) in forward) if (x == u && --deg[v] == 0) q.Enqueue(v);
                }
                var alts = new List<int[]>[n];
                var rootSet = new HashSet<int>(roots);
                foreach (var b in order)
                {
                    var acc = new List<int[]>();
                    bool cap = false, reach = rootSet.Contains(b);
                    if (reach) acc.Add(new int[0]);
                    foreach (var (p, lit) in preds[b])
                    {
                        var pa = alts[p];
                        if (pa == null) continue;
                        reach = true;
                        if (pa == Capped) { cap = true; continue; }
                        foreach (var c in pa)
                        {
                            if (lit < 0) { acc.Add(c); continue; }
                            if (c.Contains(lit ^ 1)) continue;
                            acc.Add(c.Contains(lit) ? c : c.Append(lit).OrderBy(x => x).ToArray());
                        }
                    }
                    if (!reach) { alts[b] = null; continue; }
                    if (cap) { alts[b] = Capped; continue; }
                    var s = Simplify(acc);
                    alts[b] = s == null ? Capped : s;
                }
                return alts;
            }

            /// <summary>Distinct conjunctions, absorption, and merging of two that differ in one branch's outcome; null past the cap.</summary>
            private static List<int[]> Simplify(List<int[]> list)
            {
                var set = list.GroupBy(c => string.Join(",", c)).Select(g => g.First()).ToList();
                for (int round = 0; round < 64; round++)
                {
                    if (set.Count > 64 || set.Any(c => c.Length > 16)) return null;
                    set = set.Where(c => !set.Any(d => d.Length < c.Length && d.All(c.Contains))).ToList();
                    bool changed = false;
                    for (int i = 0; i < set.Count && !changed; i++)
                        for (int j = i + 1; j < set.Count && !changed; j++)
                        {
                            var a = set[i]; var b = set[j];
                            if (a.Length != b.Length) continue;
                            var da = a.Except(b).ToArray();
                            var db = b.Except(a).ToArray();
                            if (da.Length == 1 && db.Length == 1 && (da[0] ^ 1) == db[0])
                            {
                                var merged = a.Where(x => x != da[0]).ToArray();
                                set.RemoveAt(j); set.RemoveAt(i);
                                if (!set.Any(c => c.SequenceEqual(merged))) set.Add(merged);
                                changed = true;
                            }
                        }
                    if (!changed) break;
                }
                return set.OrderBy(c => c.Length).ThenBy(c => string.Join(",", c.Select(x => x.ToString("D8", CultureInfo.InvariantCulture))), StringComparer.Ordinal).ToList();
            }

            private void Metrics()
            {
                foreach (var kv in _metric)
                {
                    var (node, loc) = kv.Value;
                    Row("metric", node.Span, kv.Key, "loc", N(loc));
                    if (_decisions.TryGetValue(kv.Key, out var d)) Row("metric", node.Span, kv.Key, "complexity", N(d + 1));
                }
            }
        }
    }
}
