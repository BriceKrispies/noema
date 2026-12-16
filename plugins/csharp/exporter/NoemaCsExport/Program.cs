// The C# semantic exporter (WG-6542, layer 2 of the C# dialect).
//
// Usage: NoemaCsExport --root DIR --out FILE
//   DIR  the corpus solution directory (corpus/dotnet): its projects are the export's compilations, in the order
//        below. Each project's sources are its *.cs files outside bin/ and obj/, plus the files the SDK generated
//        into its obj/ (global usings, assembly info), which the build has already written.
//   FILE the export: NSEM version 1, tab-separated records, one per line, strings as lowercase hex (see
//        plugins/csharp/CsharpExport/Model.lean for the decoder and the exact record shapes).
//
// The environment DOTNET_ROOT names the SDK installation; the framework's reference packs are read from it.
// The compilations reference the framework reference packs and every assembly the build left in this program's
// output folder (the projects it references, with their package dependencies), except the one being compiled.
// Generators are run here, on the compilation, exactly as the SDK runs analyzers: SchemaGen (the one generator of
// the solution) gets db/schema.sql as its additional text; its output is part of the compilation and is recorded
// with the generator's name and its input.
//
// Nothing is written but the output file. Output is deterministic: no clock, no random order, sorted paths.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using System.Globalization;
using Microsoft.CodeAnalysis.Operations;
using Microsoft.CodeAnalysis.Text;

namespace NoemaCsExport
{
    internal sealed class SchemaText : AdditionalText
    {
        private readonly string _path;
        private readonly SourceText _text;
        public SchemaText(string path)
        {
            _path = path;
            _text = SourceText.From(File.ReadAllText(path, Encoding.UTF8), Encoding.UTF8);
        }
        public override string Path => _path;
        public override SourceText GetText(CancellationToken cancellationToken = default) => _text;
    }

    internal static partial class Program
    {
        // The solution's projects in dependency order; the generator runs on the one that uses it.
        private static readonly string[] Projects = { "Quarry.Abstractions", "Quarry.SchemaGen", "Quarry.Rules", "Quarry.Service" };
        private const string GeneratedUsing = "Quarry.Service";
        // the adversarial fixture (plugins/csharp/fixture): a project with no connection to the corpus, exported with --fixture
        private static readonly string[] FixtureProjects = { "Semantics" };

        private static readonly HashSet<OperationKind> Supported = new HashSet<OperationKind>
        {
            OperationKind.Literal, OperationKind.LocalReference, OperationKind.ParameterReference,
            OperationKind.FieldReference, OperationKind.PropertyReference, OperationKind.Invocation,
            OperationKind.ObjectCreation, OperationKind.Binary, OperationKind.Unary, OperationKind.Conversion,
            OperationKind.SimpleAssignment, OperationKind.CompoundAssignment, OperationKind.Return,
            OperationKind.Block, OperationKind.ExpressionStatement, OperationKind.VariableDeclarationGroup,
            OperationKind.VariableDeclaration, OperationKind.VariableDeclarator, OperationKind.Conditional,
            OperationKind.Coalesce, OperationKind.ArrayCreation, OperationKind.ArrayElementReference,
            OperationKind.Await, OperationKind.Throw, OperationKind.Loop,
            OperationKind.Argument, OperationKind.ArrayInitializer, OperationKind.Tuple,
            OperationKind.InstanceReference, OperationKind.MethodBody, OperationKind.ConstructorBody,
            OperationKind.Interpolation, OperationKind.InterpolatedString, OperationKind.Branch, OperationKind.Increment, OperationKind.Decrement, OperationKind.VariableInitializer,
            OperationKind.Switch, OperationKind.SwitchCase, OperationKind.CaseClause, OperationKind.InterpolatedStringText,
            OperationKind.IsType, OperationKind.AnonymousFunction, OperationKind.LocalFunction, OperationKind.Empty,
            OperationKind.DefaultValue, OperationKind.SwitchExpression, OperationKind.SwitchExpressionArm,
            OperationKind.ListPattern, OperationKind.SlicePattern, OperationKind.DeclarationPattern,
            OperationKind.ConstantPattern, OperationKind.DiscardPattern, OperationKind.UsingDeclaration, OperationKind.Using,
            OperationKind.AnonymousObjectCreation, OperationKind.YieldReturn, OperationKind.YieldBreak, OperationKind.NameOf,
            OperationKind.TranslatedQuery, OperationKind.DelegateCreation, OperationKind.MethodReference,
            OperationKind.Try, OperationKind.CatchClause, OperationKind.IsPattern, OperationKind.NegatedPattern,
            OperationKind.RelationalPattern, OperationKind.BinaryPattern, OperationKind.TypePattern, OperationKind.TypeOf,
            OperationKind.ConditionalAccess, OperationKind.ConditionalAccessInstance,
        };

        // Any failure is also written beside the export (FILE.err): the sandbox returns no stdout or stderr of a
        // build step, so a failing export would otherwise be silent.
        private static int Main(string[] args)
        {
            try
            {
                return Run(args);
            }
            catch (Exception e)
            {
                Console.Error.WriteLine(e);
                for (int i = 0; i + 1 < args.Length; i++)
                    if (args[i] == "--out") File.WriteAllText(args[i + 1] + ".err", e.ToString());
                return 3;
            }
        }

        private static int Run(string[] args)
        {
            // --agree CASES --agree-out OUT: the oracle of the layer-3 agreement (WG-6542). Runs ClrType of
            // Quarry.SchemaGen (private, reached by reflection) on each recorded case and writes the outputs.
            if (Array.IndexOf(args, "--agree") >= 0)
                return Agree(args[Array.IndexOf(args, "--agree") + 1], args[Array.IndexOf(args, "--agree-out") + 1]);
            string root = null, outFile = null;
            bool fixture = false;
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--fixture") fixture = true;
                else if (i + 1 < args.Length && args[i] == "--root") root = args[++i];
                else if (i + 1 < args.Length && args[i] == "--out") outFile = args[++i];
            }
            if (outFile == null)
            {
                Console.Error.WriteLine("usage: NoemaCsExport [--root DIR] --out FILE");
                return 2;
            }
            // without --root, the corpus solution directory is found above this program's output folder: the
            // work directory holds corpus/dotnet beside plugins/
            root ??= fixture ? FindUp(AppContext.BaseDirectory, Path.Combine("plugins", "csharp", "fixture"), "Semantics") : FindCorpus(AppContext.BaseDirectory);
            if (root == null)
            {
                Console.Error.WriteLine("corpus/dotnet not found above " + AppContext.BaseDirectory);
                return 2;
            }
            var dotnetRoot = Environment.GetEnvironmentVariable("DOTNET_ROOT");
            if (string.IsNullOrEmpty(dotnetRoot))
            {
                Console.Error.WriteLine("DOTNET_ROOT is not set");
                return 2;
            }
            var refDirs = new List<string>
            {
                Path.Combine(dotnetRoot, "packs", "Microsoft.NETCore.App.Ref", FrameworkVersion(dotnetRoot), "ref", "net10.0"),
                Path.Combine(dotnetRoot, "packs", "Microsoft.AspNetCore.App.Ref", FrameworkVersion(dotnetRoot), "ref", "net10.0"),
            };
            foreach (var d in refDirs)
                if (!Directory.Exists(d)) { Console.Error.WriteLine("missing reference pack: " + d); return 2; }

            var self = Assembly.GetExecutingAssembly().GetName().Name;
            var outDir = AppContext.BaseDirectory;
            var builtRefs = Directory.GetFiles(outDir, "*.dll").ToList();

            var sb = new StringBuilder();
            sb.Append("nsem\t1\n");
            // the build's source path, as the build stated it (buildroot.txt beside this program)
            var buildRootFile = Path.Combine(outDir, "buildroot.txt");
            if (File.Exists(buildRootFile))
                sb.Append("build\t").Append(Hex(File.ReadAllText(buildRootFile, Encoding.UTF8).TrimEnd('\r', '\n'))).Append('\n');
            var schema = Path.Combine(root, "..", "db", "schema.sql");
            var images = new ReferenceImages();
            foreach (var name in fixture ? FixtureProjects : Projects)
            {
                var projDir = Path.Combine(root, name);
                var refs = new List<MetadataReference>();
                foreach (var d in refDirs)
                    foreach (var dll in Directory.GetFiles(d, "*.dll").OrderBy(x => x, StringComparer.Ordinal))
                        refs.Add(images.Load(dll));
                foreach (var dll in builtRefs.OrderBy(x => x, StringComparer.Ordinal))
                {
                    var asm = Path.GetFileNameWithoutExtension(dll);
                    if (asm == name || asm == self || asm.StartsWith("NoemaCsExport", StringComparison.Ordinal)) continue;
                    if (!IsManagedAssembly(dll)) continue;
                    refs.Add(images.Load(dll));
                }
                ExportProject(sb, name, projDir, refs, images, !fixture && name == GeneratedUsing ? schema : null);
            }
            File.WriteAllBytes(outFile, new UTF8Encoding(false).GetBytes(sb.ToString()));
            Console.WriteLine("exported " + outFile);
            return 0;
        }

        /// <summary>
        /// The layer-3 oracle (WG-6542). A cases file is named for its function (`ToPascal.cases.tsv`, run by
        /// reflection in the pinned runtime) or is `models.cases.tsv` (the library models, one per line by name).
        /// Each line: `id TAB arg TAB arg ...`; an argument is `s:HEX` (a UTF-8 string), `i:N` (int), `c:N` (a
        /// UTF-16 code unit), `b:0|1` (bool) or `a:N,N,...` (char[]). Each output line is `id TAB result`: `s:HEX`,
        /// `i:N`, `c:N`, `b:0|1`, `as:HEX,HEX,...` (string[]), or `x:TypeName` when the call threw.
        /// </summary>
        static partial void ObservePackage(string[] lines, string outPath, ref bool complete);

        private static int Agree(string casesPath, string outPath)
        {
            var name = Path.GetFileName(casesPath);
            WorkDir = Path.GetDirectoryName(Path.GetFullPath(outPath));
            var lines = File.ReadAllLines(casesPath, new UTF8Encoding(false, true));
            if (lines.Any(line => line.TrimStart().StartsWith("#package", StringComparison.Ordinal)))
            {
                bool complete = false;
                ObservePackage(lines, outPath, ref complete);
                if (!complete) throw new InvalidDataException("No package oracle installed");
                return 0;
            }
            var asm = Assembly.Load("Quarry.SchemaGen");
            var sb = new StringBuilder();
            string target = null;
            foreach (var line in lines)
            {
                if (line.StartsWith("#target ", StringComparison.Ordinal)) { target = line.Substring(8); continue; }
                if (line.Length == 0 || line[0] == '#') continue;
                var f = line.Split('\t');
                string result;
                try
                {
                    if (name == "regex.cases.tsv") result = RegexCase(f);
                    else if (target != null) result = RunGeneric(target, f);
                    else result = name == "models.cases.tsv" ? Model(f[1], f.Skip(2).ToArray()) : Enc(Call(asm, name.Substring(0, name.IndexOf(".cases.tsv", StringComparison.Ordinal)), f.Skip(1).ToArray()));
                }
                catch (TargetInvocationException e) when (target == null && e.InnerException != null)
                {
                    result = "x:" + e.InnerException?.GetType().Name;
                }
                catch (Exception e) when (e is not OracleEncodingException && (name == "regex.cases.tsv" || name == "models.cases.tsv"))
                {
                    result = "x:" + e.GetType().Name;
                }
                sb.Append(f[0]).Append('\t').Append(result).Append('\n');
            }
            File.WriteAllBytes(outPath, new UTF8Encoding(false).GetBytes(sb.ToString()));
            Console.WriteLine("agreed " + outPath);
            return 0;
        }

        /// <summary>
        /// The regex oracle (WG-6696): a line is `id TAB op TAB i:OPTIONS TAB s:PATTERN TAB s:INPUT [TAB s:REPLACEMENT]` with
        /// op one of ismatch, match, matches, count, replace, split. A match is its groups `INDEX.LENGTH.HEXVALUE`
        /// (`-` for a group that took no part) joined by `;`.
        /// </summary>
        private static string RegexCase(string[] f)
        {
            var opts = (RegexOptions)(int)Arg(f[2]);
            var re = new Regex((string)Arg(f[3]), opts);
            var input = (string)Arg(f[4]);
            Func<Match, string> enc = m => string.Join(";", m.Groups.Cast<Group>().Select(g => g.Success
                ? g.Index.ToString(CultureInfo.InvariantCulture) + "." + g.Length.ToString(CultureInfo.InvariantCulture) + "." + Hex(g.Value) : "-"));
            switch (f[1])
            {
                case "ismatch": return Enc(re.IsMatch(input));
                case "match": return "G:" + enc(re.Match(input));
                case "matches": return "MM:" + string.Join("~", re.Matches(input).Cast<Match>().Select(enc));
                case "count": return Enc(re.Matches(input).Count);
                case "replace": return Enc(re.Replace(input, (string)Arg(f[5])));
                case "split": return Enc(re.Split(input));
                default: throw new FormatException("regex operation " + f[1]);
            }
        }

        private static object Arg(string tok)
        {
            var v = tok.Substring(2);
            switch (tok[0])
            {
                case 's': return Encoding.UTF8.GetString(Convert.FromHexString(v));
                case 'i': return int.Parse(v, CultureInfo.InvariantCulture);
                case 'u': return uint.Parse(v, CultureInfo.InvariantCulture);
                case 'c': return (char)int.Parse(v, CultureInfo.InvariantCulture);
                case 'b': return v == "1";
                case 'a': return v.Length == 0 ? new char[0] : v.Split(',').Select(x => (char)int.Parse(x, CultureInfo.InvariantCulture)).ToArray();
                case 'L': return SqlColumnList(v);
                case 'q': return QueryArg(Hexs(v));
                case 'l': return long.Parse(v, CultureInfo.InvariantCulture);
                case 'n': return null;
                case 'f': return BitConverter.Int64BitsToDouble(Convert.ToInt64(v, 16));
                case 'd': return default(System.Collections.Immutable.ImmutableArray<string>);
                case 'I': return v == "-" ? new List<int>() : v.Split(',').Select(x => int.Parse(x, CultureInfo.InvariantCulture)).ToList();
                case 'J': return v == "-" ? new int[0] : v.Split(',').Select(x => int.Parse(x, CultureInfo.InvariantCulture)).ToArray();
                case 'Z': return v == "-" ? new List<string>() : v.Split(',').Select(Hexs).ToList();
                case 'T': return SqlTableList(v);
                case 'A': return v == "-" ? new string[0] : v.Split(',').Select(Hexs).ToArray();
                default: throw new FormatException("argument " + tok);
            }
        }

        internal static ConstructorInfo ExactConstructor(Type type, params Type[] signature) =>
            type.GetConstructors(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance)
                .Single(c => c.GetParameters().Select(p => p.ParameterType).SequenceEqual(signature));

        private static ConstructorInfo SqlTableConstructor(Assembly asm) =>
            ExactConstructor(asm.GetType("Quarry.SchemaGen.SqlTable", true), typeof(string),
                typeof(IReadOnlyList<>).MakeGenericType(asm.GetType("Quarry.SchemaGen.SqlColumn", true)));

        /// <summary>A list of SqlTable: tables `hexname:col,col` separated by `;`, a column `hexname.hextype.0|1`.</summary>
        private static object SqlTableList(string v)
        {
            var asm = Assembly.Load("Quarry.SchemaGen");
            var tableType = asm.GetType("Quarry.SchemaGen.SqlTable", true);
            var ctor = SqlTableConstructor(asm);
            var list = (System.Collections.IList)Activator.CreateInstance(typeof(List<>).MakeGenericType(tableType));
            if (v.Length == 0) return list;
            foreach (var item in v.Split(';'))
            {
                var parts = item.Split(':');
                list.Add(ctor.Invoke(new object[] { Hexs(parts[0]), SqlColumnList(parts[1].Replace(",", ";")) }));
            }
            return list;
        }

        /// <summary>A list of SqlColumn: items `hexname.hextype.0|1` separated by `;` (empty: no items).</summary>
        private static object SqlColumnList(string v)
        {
            var colType = Assembly.Load("Quarry.SchemaGen").GetType("Quarry.SchemaGen.SqlColumn", true);
            var ctor = ExactConstructor(colType, typeof(string), typeof(string), typeof(bool));
            var list = (System.Collections.IList)Activator.CreateInstance(typeof(List<>).MakeGenericType(colType));
            if (v.Length == 0) return list;
            foreach (var item in v.Split(';'))
            {
                var f = item.Split('.');
                list.Add(ctor.Invoke(new object[] { Encoding.UTF8.GetString(Convert.FromHexString(f[0])),
                    Encoding.UTF8.GetString(Convert.FromHexString(f[1])), f[2] == "1" }));
            }
            return list;
        }

        private sealed class OracleEncodingException : Exception
        {
            public OracleEncodingException(Type type, Exception cause)
                : base("Cannot encode oracle value of type " + type, cause) { }
        }

        internal static string Enc(object r)
        {
            if (r == null) return "n:";
            // Reflection getters and enumeration can throw too. Such failures are
            // oracle errors, never exceptions observed from the member under test.
            try { return EncValue(r); }
            catch (Exception e) when (e is not OracleEncodingException)
            { throw new OracleEncodingException(r.GetType(), e); }
        }

        private static string EncValue(object r)
        {
            switch (r)
            {
                case string s: return "s:" + Hex(s);
                case char c: return "c:" + ((int)c).ToString(CultureInfo.InvariantCulture);
                case int i: return "i:" + i.ToString(CultureInfo.InvariantCulture);
                case uint ui: return "i:" + ui.ToString(CultureInfo.InvariantCulture);
                case long l: return "i:" + l.ToString(CultureInfo.InvariantCulture);
                case bool b: return "b:" + (b ? "1" : "0");
                case double dd: return "f:" + BitConverter.DoubleToInt64Bits(dd).ToString("x16", CultureInfo.InvariantCulture);
                case string[] arr:
                    if (arr.Any(x => x == null)) throw new NotSupportedException("Null string array element");
                    return "as:" + (arr.Length == 0 ? "-" : string.Join(",", arr.Select(Hex)));
                case IEnumerable seq when !(seq is string):
                    return "L:" + string.Join(";", seq.Cast<object>().Select(Enc));
                default:
                    // a SchemaGen object: its readable properties, by name, each encoded as a value (kernel `obj`)
                    if (r.GetType().Namespace?.StartsWith("Quarry.", StringComparison.Ordinal) == true)
                    {
                        var props = r.GetType().GetProperties(BindingFlags.Public | BindingFlags.Instance)
                            .Where(p => p.CanRead).OrderBy(p => p.Name, StringComparer.Ordinal).ToArray();
                        if (props.Length == 0 || props.Select(p => p.Name).Distinct().Count() != props.Length)
                            throw new NotSupportedException("Missing or ambiguous record properties");
                        return "r:" + string.Join("|", props.Select(p => p.Name + "=" + Enc(p.GetValue(r))));
                    }
                    throw new NotSupportedException("Unsupported oracle result");
            }
        }

        /// <summary>Calls a translated function of Quarry.SchemaGen by reflection (private members are reached).</summary>
        private static object Call(Assembly asm, string fn, string[] toks)
        {
            if (fn == "At")
                return Assembly.Load("Quarry.Abstractions").GetType("Quarry.Abstractions.MaintenanceNote", true)
                    .GetMethod("At", BindingFlags.Public | BindingFlags.Static)
                    .Invoke(null, toks.Select(Arg).ToArray());
            if (fn == "SqlColumn.ctor" || fn == "SqlTable.ctor")
            {
                var args0 = toks.Select(Arg).ToArray();
                var colType0 = asm.GetType("Quarry.SchemaGen.SqlColumn", true);
                if (fn == "SqlColumn.ctor")
                    return ExactConstructor(colType0, typeof(string), typeof(string), typeof(bool)).Invoke(args0);
                return SqlTableConstructor(asm).Invoke(args0);
            }
            var args = toks.Select(Arg).ToArray();
            if (fn == "ClrType")
            {
                var colType = asm.GetType("Quarry.SchemaGen.SqlColumn", true);
                var col = ExactConstructor(colType, typeof(string), typeof(string), typeof(bool))
                    .Invoke(new object[] { "c", args[0], args[1] });
                return asm.GetType("Quarry.SchemaGen.SchemaGenerator", true)
                    .GetMethod("ClrType", BindingFlags.NonPublic | BindingFlags.Static).Invoke(null, new[] { col });
            }
            var type = asm.GetType(fn == "ReadBalanced" ? "Quarry.SchemaGen.SqlTableParser" : "Quarry.SchemaGen.SchemaGenerator", true);
            return type.GetMethod(fn, BindingFlags.NonPublic | BindingFlags.Public | BindingFlags.Static).Invoke(null, args);
        }

        /// <summary>The library models: the .NET results of the members the translation models (WG-6542).</summary>
        private static string Model(string name, string[] toks)
        {
            var a = toks.Select(Arg).ToArray();
            object r;
            switch (name)
            {
                case "P:System.String.Length": r = ((string)a[0]).Length; break;
                case "P:System.String.Chars(System.Int32)": r = ((string)a[0])[(int)a[1]]; break;
                case "M:System.String.Substring(System.Int32,System.Int32)": r = ((string)a[0]).Substring((int)a[1], (int)a[2]); break;
                case "M:System.String.Split(System.Char[],System.StringSplitOptions)":
                    r = ((string)a[0]).Split((char[])a[1], (StringSplitOptions)(int)a[2]); break;
                case "M:System.Char.ToUpperInvariant(System.Char)": r = char.ToUpperInvariant((char)a[0]); break;
                case "M:System.Text.StringBuilder.#ctor": r = new StringBuilder().ToString(); break;
                case "M:System.Text.StringBuilder.Append(System.Char)": r = new StringBuilder((string)a[0]).Append((char)a[1]).ToString(); break;
                case "M:System.Text.StringBuilder.Append(System.String)": r = new StringBuilder((string)a[0]).Append((string)a[1]).ToString(); break;
                case "M:System.Text.StringBuilder.Append(System.String,System.Int32,System.Int32)":
                    r = new StringBuilder((string)a[0]).Append((string)a[1], (int)a[2], (int)a[3]).ToString(); break;
                case "M:System.Text.StringBuilder.ToString": r = (string)a[0]; break;
                case "M:System.FormatException.#ctor(System.String)": return "x:" + new FormatException((string)a[0]).GetType().Name;
                case "F:System.StringSplitOptions.None": r = (int)StringSplitOptions.None; break;
                case "F:System.StringSplitOptions.RemoveEmptyEntries": r = (int)StringSplitOptions.RemoveEmptyEntries; break;
                case "OP:ImplicitWidening(System.Int32,System.Int64)": r = (long)(int)a[0]; break;
                case "OP:ImplicitWidening(System.UInt32,System.Int64)": r = (long)(uint)a[0]; break;
                case "P:System.Array.Length": r = ((Array)a[0]).Length; break;
                case "F:System.Globalization.NumberStyles.None": r = (int)NumberStyles.None; break;
                case "P:System.Globalization.CultureInfo.InvariantCulture": r = "invariant"; break;
                case "M:System.UInt32.TryParse(System.String,System.Globalization.NumberStyles,System.IFormatProvider,System.UInt32@)":
                {
                    var ok = uint.TryParse((string)a[0], (NumberStyles)(int)a[1], CultureInfo.InvariantCulture, out var parsed);
                    return "M:" + Enc(ok) + "~" + Enc(parsed);
                }
                case "P:Microsoft.AspNetCore.Http.IQueryCollection.Item(System.String)":
                    r = ((Microsoft.AspNetCore.Http.IQueryCollection)a[0])[(string)a[1]].ToArray(); break;
                case "M:Microsoft.Extensions.Primitives.StringValues.ToString":
                    r = new Microsoft.Extensions.Primitives.StringValues((string[])a[0]).ToString(); break;
                case "M:System.Text.StringBuilder.AppendLine(System.String)":
                    r = new StringBuilder((string)a[0]).AppendLine((string)a[1]).ToString(); break;
                case "M:System.Text.StringBuilder.Clear": r = new StringBuilder((string)a[0]).Clear().ToString(); break;
                case "M:System.Text.StringBuilder.AppendLine":
                    r = new StringBuilder((string)a[0]).AppendLine().ToString(); break;
                case "M:System.Int64.TryParse(System.String,System.Int64@)":
                {
                    var ok = long.TryParse((string)a[0], out var parsed);
                    return "M:" + Enc(ok) + "~" + Enc(parsed);
                }
                case "P:System.Collections.Immutable.ImmutableArray`1.IsDefaultOrEmpty":
                    r = a[0] is string[] sa ? System.Collections.Immutable.ImmutableArray.Create(sa).IsDefaultOrEmpty
                        : ((System.Collections.Immutable.ImmutableArray<string>)a[0]).IsDefaultOrEmpty; break;
                case "P:System.Collections.Immutable.ImmutableArray`1.Item(System.Int32)":
                    r = System.Collections.Immutable.ImmutableArray.Create((string[])a[0])[(int)a[1]]; break;
                case "M:System.String.IsNullOrEmpty(System.String)": r = string.IsNullOrEmpty((string)a[0]); break;
                case "OP:Divide(System.Int32)": r = (int)a[0] / (int)a[1]; break;
                case "OP:Divide(System.Int64)": r = (long)a[0] / (long)a[1]; break;
                case "M:System.String.Trim": r = ((string)a[0]).Trim(); break;
                case "M:System.String.TrimStart": r = ((string)a[0]).TrimStart(); break;
                case "M:System.Double.ToString": r = ((double)a[0]).ToString(); break;
                case "OP:ImplicitNumeric(System.Int64,System.Double)": r = (double)(long)a[0]; break;
                case "OP:ImplicitNumeric(System.Int32,System.Double)": r = (double)(int)a[0]; break;
                case "M:System.Collections.Generic.List`1.#ctor": r = new List<string>(); break;
                case "OP:ListAppend": { var l = new List<string>((List<string>)a[0]); l.Add((string)a[1]); r = l; break; }
                case "M:System.String.Join(System.String,System.Collections.Generic.IEnumerable{System.String})":
                    r = string.Join((string)a[0], (List<string>)a[1]); break;
                case "M:System.Linq.Enumerable.ToList``1": r = ((List<string>)a[0]).ToList(); break;
                case "OP:ExplicitNarrowing(System.Int64,System.Int32)": r = unchecked((int)(long)a[0]); break;
                case "OP:LogicalNot(System.Boolean)": r = !(bool)a[0]; break;
                case "OP:UnaryNegation(System.Int32)": r = unchecked(-(int)a[0]); break;
                case "OP:Subtract(System.Int32,System.Int32)": r = unchecked((int)a[0] - (int)a[1]); break;
                case "OP:LessThan(System.Int32,System.Int32)": r = (int)a[0] < (int)a[1]; break;
                case "F:System.String.Empty": r = string.Empty; break;
                case "F:System.StringComparison.CurrentCulture": r = (int)StringComparison.CurrentCulture; break;
                case "F:System.StringComparison.CurrentCultureIgnoreCase": r = (int)StringComparison.CurrentCultureIgnoreCase; break;
                case "F:System.StringComparison.InvariantCulture": r = (int)StringComparison.InvariantCulture; break;
                case "F:System.StringComparison.InvariantCultureIgnoreCase": r = (int)StringComparison.InvariantCultureIgnoreCase; break;
                case "F:System.StringComparison.Ordinal": r = (int)StringComparison.Ordinal; break;
                case "F:System.StringComparison.OrdinalIgnoreCase": r = (int)StringComparison.OrdinalIgnoreCase; break;
                case "F:System.StringSplitOptions.TrimEntries": r = (int)StringSplitOptions.TrimEntries; break;
                // the culture-sensitive members take the stated culture fact as their last argument; the oracle runs in the
                // runtime's invariant globalization mode (the exporter's runtimeconfig), which is that fact
                case "M:System.String.Contains(System.String)": r = ((string)a[0]).Contains((string)a[1]); break;
                case "M:System.String.Contains(System.Char)": r = ((string)a[0]).Contains((char)a[1]); break;
                case "M:System.String.StartsWith(System.String,System.StringComparison)": r = ((string)a[0]).StartsWith((string)a[1], (StringComparison)(int)a[2]); break;
                case "M:System.String.StartsWith(System.String)": r = ((string)a[0]).StartsWith((string)a[1]); break;
                case "M:System.String.StartsWith(System.Char)": r = ((string)a[0]).StartsWith((char)a[1]); break;
                case "M:System.String.EndsWith(System.String,System.StringComparison)": r = ((string)a[0]).EndsWith((string)a[1], (StringComparison)(int)a[2]); break;
                case "M:System.String.EndsWith(System.String)": r = ((string)a[0]).EndsWith((string)a[1]); break;
                case "M:System.String.EndsWith(System.Char)": r = ((string)a[0]).EndsWith((char)a[1]); break;
                case "M:System.String.IndexOf(System.Char)": r = ((string)a[0]).IndexOf((char)a[1]); break;
                case "M:System.String.IndexOf(System.String)": r = ((string)a[0]).IndexOf((string)a[1]); break;
                case "M:System.String.IndexOf(System.String,System.StringComparison)": r = ((string)a[0]).IndexOf((string)a[1], (StringComparison)(int)a[2]); break;
                case "M:System.String.Equals(System.String,System.String,System.StringComparison)": r = string.Equals((string)a[0], (string)a[1], (StringComparison)(int)a[2]); break;
                case "M:System.String.Equals(System.String,System.StringComparison)": r = ((string)a[0]).Equals((string)a[1], (StringComparison)(int)a[2]); break;
                case "M:System.String.Substring(System.Int32)": r = ((string)a[0]).Substring((int)a[1]); break;
                case "M:System.String.ToUpperInvariant": r = ((string)a[0]).ToUpperInvariant(); break;
                case "M:System.String.ToLowerInvariant": r = ((string)a[0]).ToLowerInvariant(); break;
                case "M:System.String.ToUpper": r = ((string)a[0]).ToUpper(); break;
                case "M:System.String.ToLower": r = ((string)a[0]).ToLower(); break;
                case "M:System.String.TrimEnd": r = ((string)a[0]).TrimEnd(); break;
                case "M:System.String.Replace(System.String,System.String)": r = ((string)a[0]).Replace((string)a[1], (string)a[2]); break;
                case "M:System.String.Replace(System.Char,System.Char)": r = ((string)a[0]).Replace((char)a[1], (char)a[2]); break;
                case "M:System.String.PadLeft(System.Int32)": r = ((string)a[0]).PadLeft((int)a[1]); break;
                case "M:System.String.PadLeft(System.Int32,System.Char)": r = ((string)a[0]).PadLeft((int)a[1], (char)a[2]); break;
                case "M:System.String.PadRight(System.Int32)": r = ((string)a[0]).PadRight((int)a[1]); break;
                case "M:System.String.Split(System.Char,System.StringSplitOptions)": r = ((string)a[0]).Split((char)a[1], (StringSplitOptions)(int)a[2]); break;
                case "M:System.Math.Min(System.Int32,System.Int32)": r = Math.Min((int)a[0], (int)a[1]); break;
                case "M:System.Math.Max(System.Int32,System.Int32)": r = Math.Max((int)a[0], (int)a[1]); break;
                case "M:System.Math.Min(System.Int64,System.Int64)": r = Math.Min((long)a[0], (long)a[1]); break;
                case "M:System.Math.Max(System.Int64,System.Int64)": r = Math.Max((long)a[0], (long)a[1]); break;
                case "OP:Add(System.Int32)": r = unchecked((int)a[0] + (int)a[1]); break;
                case "OP:Subtract(System.Int32)": r = unchecked((int)a[0] - (int)a[1]); break;
                case "OP:Multiply(System.Int32)": r = unchecked((int)a[0] * (int)a[1]); break;
                case "OP:Remainder(System.Int32)": r = (int)a[0] % (int)a[1]; break;
                case "OP:Add(System.Int64)": r = unchecked((long)a[0] + (long)a[1]); break;
                case "OP:Subtract(System.Int64)": r = unchecked((long)a[0] - (long)a[1]); break;
                case "OP:Multiply(System.Int64)": r = unchecked((long)a[0] * (long)a[1]); break;
                case "OP:Remainder(System.Int64)": r = (long)a[0] % (long)a[1]; break;
                case "OP:Add(System.UInt32)": r = unchecked((uint)a[0] + (uint)a[1]); break;
                case "OP:Subtract(System.UInt32)": r = unchecked((uint)a[0] - (uint)a[1]); break;
                case "OP:Multiply(System.UInt32)": r = unchecked((uint)a[0] * (uint)a[1]); break;
                case "OP:Remainder(System.UInt32)": r = (uint)a[0] % (uint)a[1]; break;
                case "OP:Or(System.StringSplitOptions)": r = (int)((StringSplitOptions)(int)a[0] | (StringSplitOptions)(int)a[1]); break;
                case "OP:And(System.StringSplitOptions)": r = (int)((StringSplitOptions)(int)a[0] & (StringSplitOptions)(int)a[1]); break;
                case "M:System.InvalidOperationException.#ctor(System.String)": return "x:" + new InvalidOperationException((string)a[0]).GetType().Name;
                case "M:System.ArgumentException.#ctor(System.String)": return "x:" + new ArgumentException((string)a[0]).GetType().Name;
                default: throw new FormatException("no model " + name);
            }
            return Enc(r);
        }

        private static string FindCorpus(string start)
        {
            for (var d = new DirectoryInfo(start); d != null; d = d.Parent)
            {
                var candidate = Path.Combine(d.FullName, "corpus", "dotnet");
                if (File.Exists(Path.Combine(candidate, "Quarry.sln"))) return candidate;
            }
            return null;
        }

        private static string FindUp(string start, string rel, string marker)
        {
            for (var d = new DirectoryInfo(start); d != null; d = d.Parent)
            {
                var candidate = Path.Combine(d.FullName, rel);
                if (Directory.Exists(Path.Combine(candidate, marker))) return candidate;
            }
            return null;
        }

        private static string FrameworkVersion(string dotnetRoot)
        {
            // the runtime the SDK runs on (shared/Microsoft.NETCore.App/<v>); the reference pack has the same version
            var dir = Path.Combine(dotnetRoot, "shared", "Microsoft.NETCore.App");
            return Directory.GetDirectories(dir).Select(Path.GetFileName).OrderBy(x => x, StringComparer.Ordinal).Last();
        }

        private static bool IsManagedAssembly(string path)
        {
            try
            {
                using var fs = File.OpenRead(path);
                using var pe = new System.Reflection.PortableExecutable.PEReader(fs);
                return pe.HasMetadata;
            }
            catch (BadImageFormatException) { return false; }
        }

        private static string Hex(string s) => string.IsNullOrEmpty(s) ? "" : Convert.ToHexString(Encoding.UTF8.GetBytes(s)).ToLowerInvariant();

        private static string Sha256Hex(byte[] b) => Convert.ToHexString(SHA256.HashData(b)).ToLowerInvariant();

        private static string Rel(string root, string path) => Path.GetRelativePath(root, path).Replace('\\', '/');

        private static void ExportProject(StringBuilder sb, string name, string projDir, List<MetadataReference> refs,
            ReferenceImages images, string schemaPath)
        {
            var root = Path.GetDirectoryName(projDir);
            var sources = new List<(string rel, string full, string kind)>();
            foreach (var f in Directory.GetFiles(projDir, "*.cs", SearchOption.AllDirectories))
            {
                var rel = Rel(Path.GetDirectoryName(projDir), f);
                var inside = rel.Split('/');
                if (inside.Length > 1 && (inside[1] == "bin" || inside[1] == "obj"))
                {
                    // the SDK's own generated sources of the build (not the generator's output): global usings, assembly info
                    if (inside[1] == "obj" && (f.EndsWith(".GlobalUsings.g.cs") || f.EndsWith(".AssemblyInfo.cs") || f.EndsWith(".AssemblyAttributes.cs")))
                        sources.Add((rel, f, "sdk"));
                    continue;
                }
                sources.Add((rel, f, "src"));
            }
            sources = sources.OrderBy(s => s.rel, StringComparer.Ordinal).ToList();

            var exporter = Assembly.GetExecutingAssembly();
            using var defines = exporter.GetManifestResourceStream("noema-defines/" + name)
                ?? throw new InvalidDataException("missing compiler defines for " + name);
            using var reader = new StreamReader(defines, Encoding.UTF8);
            var symbols = reader.ReadToEnd().Split(new[] { ';', ',', ' ', '\t', '\r', '\n' },
                StringSplitOptions.RemoveEmptyEntries);
            var parseOpts = new CSharpParseOptions(LanguageVersion.Latest, DocumentationMode.Diagnose,
                preprocessorSymbols: symbols);
            var trees = new List<SyntaxTree>();
            foreach (var s in sources)
                trees.Add(CSharpSyntaxTree.ParseText(File.ReadAllText(s.full, Encoding.UTF8), parseOpts, path: s.rel));

            // The SDK's implicit global usings (WG-6542). The build writes them into obj/, which the export's run does
            // not have; the export reproduces them from the project's SDK and `ImplicitUsings`, so that the bound model
            // is the one the build's compiler sees. A project whose obj/ already holds them is not given a second copy.
            var synthRel = name + "/obj/" + name + ".GlobalUsings.g.cs";
            var synthText = sources.Any(s => s.rel.EndsWith(".GlobalUsings.g.cs", StringComparison.Ordinal)) ? null : SdkGlobalUsings(projDir);
            if (synthText != null)
                trees.Add(CSharpSyntaxTree.ParseText(synthText, parseOpts, path: synthRel));

            // Preserve the project's executable semantics (top-level statements
            // cannot be checked as a library). Reject ambiguous configurations.
            var projectFile = Directory.GetFiles(projDir, "*.csproj").Single();
            var project = System.Xml.Linq.XDocument.Load(projectFile);
            var kinds = project.Descendants().Where(e => e.Name.LocalName == "OutputType").ToArray();
            if (kinds.Any(e => e.AncestorsAndSelf().Any(a => a.Attribute("Condition") != null)))
                throw new InvalidDataException("conditional OutputType requires evaluated build properties");
            var outputKind = kinds.SingleOrDefault()?.Value.Trim().ToLowerInvariant() switch
            {
                "exe" => OutputKind.ConsoleApplication,
                "winexe" => OutputKind.WindowsApplication,
                null when (string)project.Root.Attribute("Sdk") == "Microsoft.NET.Sdk.Web" => OutputKind.ConsoleApplication,
                "library" or null => OutputKind.DynamicallyLinkedLibrary,
                _ => throw new InvalidDataException("unknown project OutputType")
            };
            var opts = new CSharpCompilationOptions(outputKind, nullableContextOptions: NullableContextOptions.Enable,
                allowUnsafe: true, checkOverflow: false);
            var compilation = CSharpCompilation.Create(name, trees, refs, opts);

            var generatedFiles = new List<(string hint, string gen, string input, string text)>();
            var generatedPaths = new Dictionary<SyntaxTree, string>();
            if (schemaPath != null)
            {
                var gen = new Quarry.SchemaGen.SchemaGenerator();
                var driver = CSharpGeneratorDriver.Create(
                    ImmutableArray.Create<ISourceGenerator>(gen.AsSourceGenerator()),
                    additionalTexts: ImmutableArray.Create<AdditionalText>(new SchemaText(schemaPath)),
                    parseOptions: parseOpts);
                driver = (CSharpGeneratorDriver)driver.RunGeneratorsAndUpdateCompilation(compilation, out var outComp, out var diags);
                if (diags.Any(d => d.Severity == DiagnosticSeverity.Error) ||
                    driver.GetRunResult().Results.Any(r => r.Exception != null))
                    throw new InvalidDataException("source generator failed: " + string.Join("; ", diags));
                compilation = (CSharpCompilation)outComp;
                foreach (var r in driver.GetRunResult().Results)
                    foreach (var g in r.GeneratedSources)
                    {
                        generatedPaths.Add(g.SyntaxTree, "generated/" + g.HintName);
                        generatedFiles.Add((g.HintName, gen.GetType().FullName, "schema.sql", g.SourceText.ToString()));
                    }
            }

            // The reference pack supplies the compiler's LibraryImport implementation.
            // Bind against it as an SDK input, keeping the source declaration and
            // its native effect as the one member identity in the exported model.
            var sdkTrees = new HashSet<SyntaxTree>();
            var sdkPrefix = "noema-sdk/" + name + "/";
            foreach (var resource in exporter.GetManifestResourceNames().OrderBy(x => x, StringComparer.Ordinal))
            {
                var path = resource.Replace('\\', '/');
                if (!path.StartsWith(sdkPrefix + "Microsoft.Interop.LibraryImportGenerator/", StringComparison.Ordinal)) continue;
                using var input = exporter.GetManifestResourceStream(resource);
                var text = SourceText.From(input, Encoding.UTF8);
                var tree = CSharpSyntaxTree.ParseText(text, parseOpts, path: path.Substring(sdkPrefix.Length));
                sdkTrees.Add(tree);
                compilation = compilation.AddSyntaxTrees(tree);
            }
            var errors = compilation.GetDiagnostics().Where(d => d.Severity == DiagnosticSeverity.Error).Select(d => d.ToString()).ToList();
            foreach (var e in errors.Take(20)) Console.Error.WriteLine(name + ": " + e);
            if (errors.Count != 0) throw new InvalidDataException("refusing a compilation with errors: " + name);

            sb.Append("project\t").Append(Hex(name)).Append('\t').Append(sources.Count + generatedFiles.Count + sdkTrees.Count + (synthText != null ? 1 : 0)).Append('\n');
            foreach (var tree in sdkTrees.OrderBy(t => t.FilePath, StringComparer.Ordinal))
            {
                var bytes = Encoding.UTF8.GetBytes(tree.GetText().ToString());
                sb.Append("file\t").Append(Hex(name + "/obj/" + tree.FilePath.Replace('\\', '/'))).Append('\t')
                  .Append(bytes.Length).Append('\t').Append(Sha256Hex(bytes)).Append("\tsdk\t-\t-\n");
            }
            foreach (var s in sources)
            {
                var bytes = File.ReadAllBytes(s.full);
                sb.Append("file\t").Append(Hex(s.rel)).Append('\t').Append(bytes.Length).Append('\t').Append(Sha256Hex(bytes))
                  .Append('\t').Append(s.kind).Append("\t-\t-\n");
            }
            if (synthText != null)
            {
                var sbytes = Encoding.UTF8.GetBytes(synthText);
                sb.Append("file\t").Append(Hex(synthRel)).Append('\t').Append(sbytes.Length).Append('\t').Append(Sha256Hex(sbytes))
                  .Append("\tsdk\t-\t-\n");
            }
            foreach (var g in generatedFiles.OrderBy(g => g.hint, StringComparer.Ordinal))
            {
                var bytes = Encoding.UTF8.GetBytes(g.text);
                sb.Append("file\t").Append(Hex("generated/" + g.hint)).Append('\t').Append(bytes.Length).Append('\t').Append(Sha256Hex(bytes))
                  .Append("\tgen\t").Append(Hex(g.gen)).Append('\t').Append(Hex(g.input)).Append('\n');
            }

            var census = new SortedDictionary<string, int>(StringComparer.Ordinal);
            void Count(string key) { census.TryGetValue(key, out var n); census[key] = n + 1; }
            void Bind(string owner, int ordinal, IMethodSymbol target, string doc) =>
                images.WriteBinding(sb, compilation, owner, ordinal, target, doc);
            var attributedProperties = new HashSet<IPropertySymbol>(SymbolEqualityComparer.Default);
            string SourcePath(SyntaxTree tree) => generatedPaths.TryGetValue(tree, out var path) ? path :
                sdkTrees.Contains(tree) ? name + "/obj/" + tree.FilePath.Replace('\\', '/') : tree.FilePath;

            foreach (var tree in compilation.SyntaxTrees)
            {
                if (sdkTrees.Contains(tree)) continue;
                var model = compilation.GetSemanticModel(tree);
                var rel = SourcePath(tree);
                var root0 = tree.GetRoot();
                var isGenerated = generatedPaths.ContainsKey(tree);
                foreach (var node in root0.DescendantNodes())
                {
                    switch (node)
                    {
                        case BaseTypeDeclarationSyntax t:
                        {
                            var sym = model.GetDeclaredSymbol(t) as INamedTypeSymbol;
                            if (sym == null) break;
                            var doc = DocId(sym);
                            var baseT = sym.BaseType?.ToDisplayString() ?? "-";
                            Count("type." + sym.TypeKind);
                            sb.Append("type\t").Append(Hex(doc)).Append('\t').Append(sym.TypeKind).Append('\t')
                              .Append(Hex(sym.ToDisplayString())).Append('\t').Append(Hex(baseT)).Append('\t')
                              .Append(Hex(rel)).Append('\t').Append(Span(t)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                            // the positional properties of a record (WG-6542): members the compiler declares, in the
                            // order of the parameter list, so that `default(T)` and the positional constructor have their fields
                            if (t is RecordDeclarationSyntax rds && rds.ParameterList != null)
                                foreach (var prm in rds.ParameterList.Parameters)
                                {
                                    var prop = sym.GetMembers(prm.Identifier.ValueText).OfType<IPropertySymbol>().FirstOrDefault();
                                    if (prop == null) continue;
                                    Count("member.property");
                                    sb.Append("member\t").Append(Hex(DocId(prop))).Append('\t').Append(Hex(DocId(sym)))
                                      .Append("\tproperty\t").Append(Hex(prop.Name)).Append('\t').Append(Hex(prop.Type.ToDisplayString()))
                                      .Append("\t0\t").Append(Hex(string.Join(",", Attrs(prop)))).Append('\t').Append(Hex(rel)).Append('\t')
                                      .Append(Span(prm)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                                    if (attributedProperties.Add(prop)) WritePropertyAttributes(sb, prop);
                                }
                            break;
                        }
                        case BaseMethodDeclarationSyntax m:
                        {
                            var sym = model.GetDeclaredSymbol(m) as IMethodSymbol;
                            if (sym == null) break;
                            // The implementing declaration supplies the executable body and
                            // parameter names. For an SDK stub the source declaration still
                            // carries the foreign-call boundary and is the sole exported member.
                            if (sym.PartialImplementationPart is { } impl &&
                                impl.DeclaringSyntaxReferences.Any(d => !sdkTrees.Contains(d.SyntaxTree))) break;
                            // a partial method with no implementation (WG-6696): ECMA-334 removes its calls, arguments included
                            if (sym.IsPartialDefinition && sym.PartialImplementationPart == null)
                                sb.Append("const\t").Append(Hex(DocId(sym))).Append("\tpartial-no-impl\t").Append(Hex("void")).Append('\t')
                                  .Append(Hex("")).Append('\t').Append(Hex(rel)).Append('\t').Append(Span(m)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                            ExportMember(sb, model, m, sym, rel, isGenerated, census, Count, Bind);
                            break;
                        }
                        case LocalFunctionStatementSyntax lf:
                        {
                            var sym = model.GetDeclaredSymbol(lf) as IMethodSymbol;
                            if (sym == null) break;
                            ExportMember(sb, model, lf, sym, rel, isGenerated, census, Count, Bind);
                            break;
                        }
                        case VariableDeclaratorSyntax vd:
                        {
                            // constant values (WG-6542): a const field, or a static readonly field whose initialiser
                            // is a compile-time constant. The value is the invariant text; the field type says how to read it.
                            if (!(vd.Parent is VariableDeclarationSyntax vdecl && vdecl.Parent is FieldDeclarationSyntax)) break;
                            var fs = model.GetDeclaredSymbol(vd) as IFieldSymbol;
                            if (fs == null) break;
                            string kind = fs.IsConst ? "const"
                                : (fs.IsStatic && fs.IsReadOnly && vd.Initializer != null) ? "static-readonly" : null;
                            if (kind == null) break;
                            // a static readonly array of constants (a collection expression): its elements, joined by
                            // U+0001 (a character no constant contains), in order (WG-6542: the `FeeFields` table)
                            if (!fs.IsConst && vd.Initializer.Value is CollectionExpressionSyntax coll)
                            {
                                var parts = new List<string>();
                                foreach (var el in coll.Elements)
                                {
                                    if (!(el is ExpressionElementSyntax ee)) { parts = null; break; }
                                    var ev = model.GetConstantValue(ee.Expression);
                                    if (!ev.HasValue || ev.Value == null) { parts = null; break; }
                                    parts.Add(ev.Value is IFormattable efmt ? efmt.ToString(null, System.Globalization.CultureInfo.InvariantCulture) : ev.Value.ToString());
                                }
                                if (parts == null) break;
                                sb.Append("const\t").Append(Hex(DocId(fs))).Append("\tstatic-readonly-array\t")
                                  .Append(Hex(fs.Type.ToDisplayString())).Append('\t').Append(Hex(string.Join("\u0001", parts))).Append('\t')
                                  .Append(Hex(rel)).Append('\t').Append(Span(vd)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                                break;
                            }
                            // a static readonly Regex built from constants (WG-6696): the options, U+0001, the pattern
                            if (!fs.IsConst && fs.Type.ToDisplayString() == "System.Text.RegularExpressions.Regex"
                                && vd.Initializer.Value is BaseObjectCreationExpressionSyntax roc && roc.ArgumentList != null
                                && roc.ArgumentList.Arguments.Count >= 1 && roc.ArgumentList.Arguments.Count <= 2)
                            {
                                var pv = model.GetConstantValue(roc.ArgumentList.Arguments[0].Expression);
                                var ov = roc.ArgumentList.Arguments.Count == 2 ? model.GetConstantValue(roc.ArgumentList.Arguments[1].Expression) : default;
                                if (pv.HasValue && pv.Value is string pat && (roc.ArgumentList.Arguments.Count == 1 || ov.HasValue))
                                {
                                    var optv = roc.ArgumentList.Arguments.Count == 2 ? Convert.ToInt32(ov.Value, CultureInfo.InvariantCulture) : 0;
                                    sb.Append("const\t").Append(Hex(DocId(fs))).Append("\tstatic-readonly-regex\t")
                                      .Append(Hex(fs.Type.ToDisplayString())).Append('\t').Append(Hex(optv.ToString(CultureInfo.InvariantCulture) + "\u0001" + pat)).Append('\t')
                                      .Append(Hex(rel)).Append('\t').Append(Span(vd)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                                    break;
                                }
                            }
                            var cv = fs.IsConst ? fs.ConstantValue
                                : model.GetConstantValue(vd.Initializer.Value).Value;
                            if (cv == null) break;
                            var text = cv is IFormattable fmt ? fmt.ToString(null, System.Globalization.CultureInfo.InvariantCulture) : cv.ToString();
                            sb.Append("const\t").Append(Hex(DocId(fs))).Append('\t').Append(kind).Append('\t')
                              .Append(Hex(fs.Type.ToDisplayString())).Append('\t').Append(Hex(text)).Append('\t')
                              .Append(Hex(rel)).Append('\t').Append(Span(vd)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                            break;
                        }
                        case GlobalStatementSyntax gs when gs.Statement is ExpressionStatementSyntax ges
                                && ges.Expression is AssignmentExpressionSyntax gae && gae.IsKind(SyntaxKind.SimpleAssignmentExpression):
                        {
                            // start-up state: `Type.Property = constant;` at the top level of the program
                            if (!(model.GetSymbolInfo(gae.Left).Symbol is IPropertySymbol sp && sp.IsStatic)) break;
                            var sv = model.GetConstantValue(gae.Right);
                            if (!sv.HasValue || sv.Value == null) break;
                            var stext = sv.Value is IFormattable sfmt ? sfmt.ToString(null, System.Globalization.CultureInfo.InvariantCulture) : sv.Value.ToString();
                            sb.Append("startup\t").Append(Hex(DocId(sp))).Append('\t').Append(Hex(sp.Type.ToDisplayString())).Append('\t')
                              .Append(Hex(stext)).Append('\t').Append(Hex(rel)).Append('\t').Append(Span(gs)).Append('\n');
                            break;
                        }
                        case BasePropertyDeclarationSyntax p when p is PropertyDeclarationSyntax or IndexerDeclarationSyntax:
                        {
                            var sym = model.GetDeclaredSymbol(p) as IPropertySymbol;
                            if (sym == null) break;
                            Count("member.property");
                            sb.Append("member\t").Append(Hex(DocId(sym))).Append('\t').Append(Hex(DocId(sym.ContainingSymbol)))
                              .Append("\tproperty\t").Append(Hex(sym.Name)).Append('\t').Append(Hex(sym.Type.ToDisplayString()))
                              .Append("\t0\t").Append(Hex(string.Join(",", Attrs(sym)))).Append('\t').Append(Hex(rel)).Append('\t')
                              .Append(Span(p)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');
                            if (attributedProperties.Add(sym)) WritePropertyAttributes(sb, sym);
                            break;
                        }
                    }
                }
            }

            // SQL text (WG-6542): the string arguments of calls to SQL sinks (Dapper's Query and Execute families, and
            // SqliteCommand's constructor). A constant string is its value; an interpolated string is its text with the
            // constant holes filled in, and each other hole is named (`{?}`, unresolved). A string that is not a
            // constant is recorded as dynamic, with its expression.
            foreach (var tree in compilation.SyntaxTrees)
            {
                var model = compilation.GetSemanticModel(tree);
                var rel = SourcePath(tree);
                foreach (var node in tree.GetRoot().DescendantNodes())
                {
                    string sink = SqlSink(model, node);
                    if (sink == null) continue;
                    var argList = node is InvocationExpressionSyntax inv ? inv.ArgumentList.Arguments
                        : ((ObjectCreationExpressionSyntax)node).ArgumentList?.Arguments;
                    if (argList == null) continue;
                    foreach (var arg in argList)
                    {
                        var e = arg.Expression;
                        var stype = model.GetTypeInfo(e).Type;
                        if (stype == null || stype.SpecialType != SpecialType.System_String) continue;
                        var (kind, text, unresolved, holes) = FoldSqlText(model, e);
                        sb.Append("text\t").Append(Hex(OwnerDoc(model, e))).Append('\t').Append(Hex(rel)).Append('\t')
                          .Append(Span(e)).Append('\t').Append(kind).Append('\t').Append(Hex(sink)).Append('\t')
                          .Append(unresolved).Append('\t').Append(Hex(holes)).Append('\t').Append(Hex(text)).Append('\n');
                    }
                }
            }

            foreach (var kv in census)
                sb.Append("census\t").Append(Hex(kv.Key)).Append('\t').Append(kv.Value).Append('\n');
        }

        /// <summary>
        /// The text of the SDK's `GlobalUsings.g.cs` for a project: the namespaces of `ImplicitUsings`, by the project's
        /// SDK (`Microsoft.NET.Sdk`, or `Microsoft.NET.Sdk.Web`, which adds the web namespaces). The setting is read from
        /// the project file and the `Directory.Build.props` above it. Null when the project has no implicit usings or its
        /// SDK is not one of these two (the export then has none, and says so by its bound model's errors).
        /// </summary>
        private static string SdkGlobalUsings(string projDir)
        {
            var csproj = Directory.GetFiles(projDir, "*.csproj").OrderBy(x => x, StringComparer.Ordinal).FirstOrDefault();
            if (csproj == null) return null;
            var text = File.ReadAllText(csproj);
            var sdk = Regex.Match(text, "<Project\\s+Sdk=\"([^\"]+)\"").Groups[1].Value;
            bool on = false;
            foreach (var f in new[] { Path.Combine(Path.GetDirectoryName(projDir), "Directory.Build.props"), csproj })
            {
                if (!File.Exists(f)) continue;
                var m = Regex.Match(File.ReadAllText(f), "<ImplicitUsings>\\s*(\\w+)\\s*</ImplicitUsings>");
                if (m.Success) on = m.Groups[1].Value == "enable" || m.Groups[1].Value == "true";
            }
            if (!on) return null;
            var ns = new List<string> { "System", "System.Collections.Generic", "System.IO", "System.Linq", "System.Net.Http", "System.Threading", "System.Threading.Tasks" };
            if (sdk == "Microsoft.NET.Sdk.Web")
                ns.AddRange(new[] { "System.Net.Http.Json", "Microsoft.AspNetCore.Builder", "Microsoft.AspNetCore.Hosting", "Microsoft.AspNetCore.Http",
                    "Microsoft.AspNetCore.Routing", "Microsoft.Extensions.Configuration", "Microsoft.Extensions.DependencyInjection",
                    "Microsoft.Extensions.Hosting", "Microsoft.Extensions.Logging" });
            else if (sdk != "Microsoft.NET.Sdk") return null;
            ns.Sort(StringComparer.Ordinal);
            return "// <auto-generated/>\n" + string.Concat(ns.Select(n => "global using global::" + n + ";\n"));
        }

        private static string IsGenFlag(bool g) => g ? "1" : "0";

        private static void ExportMember(StringBuilder sb, SemanticModel model, SyntaxNode decl, IMethodSymbol sym, string rel,
            bool isGenerated, SortedDictionary<string, int> census, Action<string> count, BindInvocation bind)
        {
            var doc = DocId(sym);
            var kind = sym.MethodKind == MethodKind.Constructor ? "ctor" : "method";
            count("member." + kind);
            bool isExtern = sym.IsExtern;
            var attrs = Attrs(sym);
            sb.Append("member\t").Append(Hex(doc)).Append('\t').Append(Hex(DocId(sym.ContainingSymbol)))
              .Append('\t').Append(kind).Append('\t').Append(Hex(sym.Name)).Append('\t').Append(Hex(sym.ReturnType.ToDisplayString()))
              .Append('\t').Append(isExtern ? "1" : "0").Append('\t').Append(Hex(string.Join(",", attrs))).Append('\t')
              .Append(Hex(rel)).Append('\t').Append(Span(decl)).Append('\t').Append(IsGenFlag(isGenerated)).Append('\n');

            foreach (var a in attrs)
                if (a == "System.Runtime.InteropServices.DllImportAttribute" || a == "System.Runtime.InteropServices.LibraryImportAttribute")
                {
                    // the attribute, the library it names and the entry point (the member's own name when none is given)
                    var ad = sym.GetAttributes().FirstOrDefault(x => x.AttributeClass?.ToDisplayString() == a);
                    var lib = ad != null && ad.ConstructorArguments.Length > 0 ? ad.ConstructorArguments[0].Value?.ToString() ?? "" : "";
                    var entry = ad?.NamedArguments.Where(n => n.Key == "EntryPoint").Select(n => n.Value.Value?.ToString()).FirstOrDefault() ?? sym.Name;
                    Effect(sb, doc, "pinvoke", a + "|" + lib + "|" + entry, rel, decl, count);
                }
            if (isExtern && !attrs.Any(a => a.Contains("DllImport") || a.Contains("LibraryImport")))
                Effect(sb, doc, "pinvoke", "extern", rel, decl, count);

            var body = model.GetOperation(decl);
            if (body == null) return;
            int idx = 0;
            Walk(sb, body, doc, -1, ref idx, rel, census, count, bind, Signature(sym));
        }

        /// <summary>The member's signature, the extra of its root operation: `async` or `sync`, then each parameter as
        /// `name|RefKind|type`, separated by `;` (WG-6542: the translation reads which parameters are results).</summary>
        private static string Signature(IMethodSymbol sym) =>
            (sym.IsAsync ? "async" : "sync") + string.Concat(sym.Parameters.Select(p =>
                ";" + p.Name + "|" + p.RefKind + "|" + p.Type.ToDisplayString()));

        private static void Walk(StringBuilder sb, IOperation op, string owner, int parent, ref int idx, string fileRel,
            SortedDictionary<string, int> census, Action<string> count, BindInvocation bind, string rootExtra = "")
        {
            int me = idx++;
            var kind = op.Kind.ToString();
            count("op." + kind);
            string cls;
            string extra = parent < 0 ? rootExtra : "";
            // fileRel is the exported path of the declaring syntax tree. A
            // generator driver's private FilePath differs from its hint name.
            var file = fileRel;
            var span = op.Syntax == null ? "0\t0\t0\t0" : LineSpan(op.Syntax);

            // dynamic and reflection effects: recorded, not refused
            if (op.Type != null && op.Type.TypeKind == TypeKind.Dynamic) Effect(sb, owner, "dynamic", kind, file, op.Syntax, count, span);
            switch (op)
            {
                case IInvocationOperation inv:
                {
                    var target = inv.TargetMethod;
                    extra = DocId(target);
                    var ns = target.ContainingNamespace?.ToDisplayString() ?? "";
                    var ct = target.ContainingType?.ToDisplayString() ?? "";
                    if (ns.StartsWith("System.Reflection", StringComparison.Ordinal) || ct == "System.Type" || ct == "System.Activator"
                        || ct == "System.Runtime.Loader.AssemblyLoadContext" || ct == "System.AppDomain")
                        Effect(sb, owner, "reflection", extra, file, op.Syntax, count, span);
                    // the native boundary: loading a library, resolving its imports, reading memory through a native pointer
                    if (ct == "System.Runtime.InteropServices.NativeLibrary" || ct == "System.Runtime.InteropServices.Marshal")
                        Effect(sb, owner, "pinvoke", extra, file, op.Syntax, count, span);
                    if (target.Name == "Compile" && (ct.StartsWith("System.Linq.Expressions.", StringComparison.Ordinal) || ct.StartsWith("System.Linq.Expressions.Expression<", StringComparison.Ordinal)))
                        Effect(sb, owner, "expression-compile", extra, file, op.Syntax, count, span);
                    break;
                }
                case IDynamicInvocationOperation:
                case IDynamicMemberReferenceOperation:
                case IDynamicIndexerAccessOperation:
                case IDynamicObjectCreationOperation:
                    break;
                case IObjectCreationOperation oc:
                    extra = oc.Constructor == null ? "-" : DocId(oc.Constructor);
                    break;
                case ILiteralOperation lit:
                    // a string is its text (hexed once, at the field); a char is its UTF-16 code unit; other constants
                    // are their invariant text (the operation's type says how to read them)
                    if (!lit.ConstantValue.HasValue) extra = "";
                    else if (lit.ConstantValue.Value is string s) extra = s;
                    else if (lit.ConstantValue.Value is char ch) extra = ((int)ch).ToString(CultureInfo.InvariantCulture);
                    else extra = Convert.ToString(lit.ConstantValue.Value, CultureInfo.InvariantCulture) ?? "";
                    break;
                case IFieldReferenceOperation fr:
                    extra = DocId(fr.Field);
                    break;
                case ICaseClauseOperation cc:
                    extra = cc.CaseKind.ToString();
                    break;
                case ILocalReferenceOperation lr:
                    extra = lr.Local.Name;
                    break;
                case IParameterReferenceOperation par:
                    extra = par.Parameter.Name;
                    break;
                case IVariableDeclaratorOperation vdo:
                    extra = vdo.Symbol.Name;
                    break;
                case IArgumentOperation arg:
                    extra = arg.ArgumentKind.ToString() + " " + (arg.Parameter?.RefKind.ToString() ?? "-");
                    // a value the compiler fills in from the call site's file: the build's path, stated by the build
                    if (arg.ArgumentKind == ArgumentKind.DefaultValue && arg.Parameter != null
                        && arg.Parameter.GetAttributes().Any(a => a.AttributeClass?.Name == "CallerFilePathAttribute"))
                        extra += " callerfile";
                    break;
                case ILoopOperation loop:
                    extra = loop.LoopKind.ToString();
                    break;
                case IBranchOperation br:
                    extra = br.BranchKind.ToString();
                    break;
                case IBinaryOperation bin:
                    extra = bin.OperatorKind.ToString();
                    break;
                case IConversionOperation conv:
                {
                    // implicit or explicit, then the kinds of the conversion: the translation takes the identity,
                    // reference and boxing conversions as the value itself, and refuses the others by name
                    var cc = conv.Conversion;
                    var kinds = new List<string>();
                    if (cc.IsIdentity) kinds.Add("identity");
                    if (cc.IsNumeric) kinds.Add("numeric");
                    if (cc.IsReference) kinds.Add("reference");
                    // boxing and unboxing are not conversion kinds of the API: a value type to a reference type, and back
                    if (cc.IsImplicit && conv.Operand.Type != null && conv.Type != null && conv.Operand.Type.IsValueType && conv.Type.IsReferenceType) kinds.Add("boxing");
                    if (!cc.IsImplicit && conv.Operand.Type != null && conv.Type != null && conv.Operand.Type.IsReferenceType && conv.Type.IsValueType) kinds.Add("unboxing");
                    if (cc.IsUserDefined) kinds.Add("user");
                    if (cc.IsNullable) kinds.Add("nullable");
                    extra = (cc.IsImplicit ? "implicit" : "explicit") + (kinds.Count == 0 ? "" : " " + string.Join(" ", kinds));
                    break;
                }
                case IDeclarationPatternOperation dp:
                    // the variable it binds (`_` for none), whether it is `var` (it matches everything), and the type it tests
                    extra = (dp.DeclaredSymbol?.Name ?? "_") + (dp.MatchesNull ? " var" : " typed " + (dp.MatchedType?.ToDisplayString() ?? "-"));
                    break;
                case ITypePatternOperation tp:
                    extra = tp.MatchedType?.ToDisplayString() ?? "-";
                    break;
                case IRelationalPatternOperation rp:
                    extra = rp.OperatorKind.ToString();
                    break;
                case IBinaryPatternOperation bp:
                    extra = bp.OperatorKind.ToString();
                    break;
                case ITypeOfOperation to:
                    extra = to.TypeOperand?.ToDisplayString() ?? "-";
                    break;
                case ITryOperation tr:
                    extra = tr.Finally != null ? "finally" : "nofinally";
                    break;
                case ICatchClauseOperation cr:
                {
                    // the exception type with its base chain (the clause catches an exception whose type is one of them), the
                    // variable it declares (or `-`), and whether the clause has a filter
                    var chain = new List<string>();
                    for (var bt = cr.ExceptionType; bt != null; bt = bt.BaseType) chain.Add(bt.ToDisplayString());
                    var vname = "-";
                    if (cr.ExceptionDeclarationOrExpression is IVariableDeclaratorOperation cvd) vname = cvd.Symbol.Name;
                    extra = string.Join(";", chain) + "|" + vname + "|" + (cr.Filter != null ? "filter" : "nofilter");
                    break;
                }
                case IUsingDeclarationOperation ud:
                {
                    // the dispose member the compiler calls: the parameterless `DisposeAsync` or `Dispose` of the resource's type
                    var rtype = ud.DeclarationGroup.Declarations[0].Declarators[0].Symbol.Type;
                    var dname = ud.IsAsynchronous ? "DisposeAsync" : "Dispose";
                    IMethodSymbol dm = null;
                    for (var bt = rtype; bt != null && dm == null; bt = bt.BaseType)
                        dm = bt.GetMembers(dname).OfType<IMethodSymbol>().FirstOrDefault(x => x.Parameters.Length == 0 && !x.IsStatic);
                    extra = (ud.IsAsynchronous ? "async " : "sync ") + (dm == null ? "-" : DocId(dm));
                    break;
                }
                case IUnaryOperation un:
                    extra = un.OperatorKind.ToString();
                    break;
                case IAnonymousFunctionOperation af:
                    // `sync` or `async`, then the parameter names (`|` between), so a lambda's body can refer to them
                    extra = (af.Symbol.IsAsync ? "async" : "sync") + "|" + string.Join(";", af.Symbol.Parameters.Select(p => p.Name));
                    break;
                case IMethodReferenceOperation mr:
                    // the method a method group names (the delegate it converts to is the parent's type)
                    extra = DocId(mr.Method);
                    break;
                case ICompoundAssignmentOperation ca:
                    extra = ca.OperatorKind.ToString();
                    break;
                case INameOfOperation no:
                    extra = no.ConstantValue.HasValue ? Convert.ToString(no.ConstantValue.Value, CultureInfo.InvariantCulture) ?? "" : "";
                    break;
                case IIncrementOrDecrementOperation inc:
                    extra = (inc.IsPostfix ? "postfix " : "prefix ") + ((inc.Syntax?.ToString() ?? "").Contains("--") ? "decrement" : "increment");
                    break;
                case IPropertyReferenceOperation pr:
                {
                    var ns = pr.Property.ContainingNamespace?.ToDisplayString() ?? "";
                    if (ns.StartsWith("System.Reflection", StringComparison.Ordinal))
                        Effect(sb, owner, "reflection", DocId(pr.Property), file, op.Syntax, count, span);
                    extra = DocId(pr.Property);
                    break;
                }
            }

            // a dynamic operation is an effect, the others are named refusals when no rule covers them
            bool dynamicOp = op.Kind.ToString().StartsWith("Dynamic", StringComparison.Ordinal);
            if (dynamicOp) cls = "effect";
            else if (Supported.Contains(op.Kind)) cls = "supported";
            else cls = "refused";
            if (cls == "refused")
            {
                count("refusal.op:" + kind);
                sb.Append("refusal\t").Append(Hex(owner)).Append('\t').Append(Hex("op:" + kind)).Append('\t').Append(Hex(file))
                  .Append('\t').Append(span).Append('\n');
            }
            count("class." + cls);
            sb.Append("body\t").Append(Hex(owner)).Append('\t').Append(me).Append('\t').Append(parent < 0 ? "-" : parent.ToString())
              .Append('\t').Append(kind).Append('\t').Append(Hex(op.Type?.ToDisplayString() ?? "-")).Append('\t').Append(cls)
              .Append('\t').Append(Hex(file)).Append('\t').Append(span).Append('\t').Append(Hex(extra)).Append('\n');
            if (op is IInvocationOperation invocation)
                bind(owner, me, invocation.TargetMethod, extra);

            // the operand of nameof is a name, not a value: only its constant text matters
            if (op is INameOfOperation) return;
            foreach (var child in op.ChildOperations)
                Walk(sb, child, owner, me, ref idx, fileRel, census, count, bind);
        }

        private static void Effect(StringBuilder sb, string owner, string kind, string detail, string file, SyntaxNode syntax,
            Action<string> count, string span = null)
        {
            count("effect." + kind);
            span ??= syntax == null ? "0\t0\t0\t0" : LineSpan(syntax);
            sb.Append("effect\t").Append(Hex(owner)).Append('\t').Append(kind).Append('\t').Append(Hex(detail)).Append('\t')
              .Append(Hex(file)).Append('\t').Append(span).Append('\n');
        }

        private static string DocId(ISymbol s)
        {
            if (s == null) return "-";
            return s.GetDocumentationCommentId() ?? ("?" + s.ToDisplayString());
        }

        private static IEnumerable<string> Attrs(ISymbol s) =>
            s.GetAttributes().Select(a => a.AttributeClass?.ToDisplayString() ?? "?").OrderBy(x => x, StringComparer.Ordinal);

        private static string Span(SyntaxNode n) => LineSpan(n);

        private static readonly HashSet<string> SqlSinkMethods = new HashSet<string>
        {
            "Query", "QueryAsync", "QueryFirst", "QueryFirstAsync", "QueryFirstOrDefault", "QueryFirstOrDefaultAsync",
            "QuerySingle", "QuerySingleAsync", "QuerySingleOrDefault", "QuerySingleOrDefaultAsync",
            "Execute", "ExecuteAsync", "ExecuteScalar", "ExecuteScalarAsync", "ExecuteReader", "ExecuteReaderAsync",
        };

        /// <summary>The name of the SQL sink a node calls (`Type.Method`, `SqliteCommand.ctor`), or null.</summary>
        private static string SqlSink(SemanticModel model, SyntaxNode node)
        {
            if (node is InvocationExpressionSyntax inv)
            {
                var m = model.GetSymbolInfo(inv).Symbol as IMethodSymbol;
                if (m == null || !SqlSinkMethods.Contains(m.Name)) return null;
                return m.ContainingType.Name + "." + m.Name;
            }
            if (node is ObjectCreationExpressionSyntax oc)
            {
                var t = model.GetTypeInfo(oc).Type;
                return t != null && t.Name == "SqliteCommand" ? "SqliteCommand.ctor" : null;
            }
            return null;
        }

        /// <summary>The text of a string expression: (kind, text, unresolved holes, the holes' expressions).</summary>
        private static (string kind, string text, int unresolved, string holes) FoldSqlText(SemanticModel model, ExpressionSyntax e)
        {
            var cv = model.GetConstantValue(e);
            if (cv.HasValue && cv.Value is string s)
                return (e is LiteralExpressionSyntax ? "literal" : "constant", s, 0, "");
            if (e is InterpolatedStringExpressionSyntax ise)
            {
                var text = new StringBuilder();
                int unresolved = 0;
                var holes = new List<string>();
                foreach (var c in ise.Contents)
                {
                    if (c is InterpolatedStringTextSyntax t) text.Append(t.TextToken.ValueText);
                    else if (c is InterpolationSyntax ip)
                    {
                        var hv = model.GetConstantValue(ip.Expression);
                        if (hv.HasValue && hv.Value != null && ip.FormatClause == null && ip.AlignmentClause == null)
                            text.Append(Convert.ToString(hv.Value, System.Globalization.CultureInfo.InvariantCulture));
                        else
                        {
                            unresolved++;
                            text.Append("{?}");
                            holes.Add(ip.Expression.ToString());
                        }
                    }
                }
                return ("interpolated", text.ToString(), unresolved, string.Join(";", holes));
            }
            return ("dynamic", "", 1, e.ToString());
        }

        /// <summary>The documentation id of the member (or type) an expression is written in, or empty.</summary>
        private static string OwnerDoc(SemanticModel model, SyntaxNode n)
        {
            var a = n.Ancestors().FirstOrDefault(x => x is BaseMethodDeclarationSyntax || x is PropertyDeclarationSyntax
                || (x is VariableDeclaratorSyntax fd && fd.Parent?.Parent is FieldDeclarationSyntax) || x is BaseTypeDeclarationSyntax);
            ISymbol sym = null;
            if (a is BaseMethodDeclarationSyntax m) sym = model.GetDeclaredSymbol(m);
            else if (a is PropertyDeclarationSyntax p) sym = model.GetDeclaredSymbol(p);
            else if (a is VariableDeclaratorSyntax v) sym = model.GetDeclaredSymbol(v);
            else if (a is BaseTypeDeclarationSyntax t) sym = model.GetDeclaredSymbol(t);
            return sym == null ? "" : DocId(sym);
        }

        private static string LineSpan(SyntaxNode n)
        {
            var ls = n.GetLocation().GetLineSpan();
            return $"{ls.StartLinePosition.Line + 1}\t{ls.StartLinePosition.Character + 1}\t{ls.EndLinePosition.Line + 1}\t{ls.EndLinePosition.Character + 1}";
        }

        private static string LineSpan(IOperation op) => LineSpan(op.Syntax);
    }
}
