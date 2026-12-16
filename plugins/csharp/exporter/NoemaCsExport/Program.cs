// The C# semantic exporter (WG-6542, layer 2 of the C# dialect).
// Usage: NoemaCsExport --load ENTRY [--root DIR] [--configuration NAME] [--property NAME=VALUE ...] [--no-restore]
//        [--no-build] [--model] --out FILE. With --model FILE is the runtime model oracle's output (NM-32). ENTRY (.sln, .slnx or a project) is loaded through the SDK's MSBuild (Loader.cs);
// FILE is NSEM 3 (plugins/csharp/FORMAT.md). Output is deterministic and holds no absolute path.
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
using Microsoft.CodeAnalysis.Diagnostics;
using Microsoft.CodeAnalysis.Operations;
using Microsoft.CodeAnalysis.Text;

namespace NoemaCsExport
{
    /// <summary>An additional file of the compilation, as the compiler gives it to generators.</summary>
    internal sealed class FileText : AdditionalText
    {
        private readonly string _path;
        private readonly SourceText _text;
        public FileText(string path)
        {
            _path = path;
            _text = SourceText.From(File.ReadAllText(path, Encoding.UTF8), Encoding.UTF8);
        }
        public override string Path => _path;
        public override SourceText GetText(CancellationToken cancellationToken = default) => _text;
    }

    internal static partial class Program
    {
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
            // --agree CASES --agree-out OUT: the oracle of the layer-3 agreement (WG-6542). Runs members of the
            // assemblies beside this program by reflection on each recorded case and writes the outputs.
            if (Array.IndexOf(args, "--agree") >= 0)
            {
                ResolveBeside();
                return Agree(args[Array.IndexOf(args, "--agree") + 1], args[Array.IndexOf(args, "--agree-out") + 1]);
            }
            string root = null, outFile = null;
            var model = false;
            var opts = new LoadOptions();
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--model") model = true;
                else if (args[i] == "--no-restore") opts.Restore = false;
                else if (args[i] == "--no-build") opts.Build = false;
                else if (i + 1 < args.Length && args[i] == "--load") opts.Entry = args[++i];
                else if (i + 1 < args.Length && args[i] == "--root") root = args[++i];
                else if (i + 1 < args.Length && args[i] == "--out") outFile = args[++i];
                else if (i + 1 < args.Length && args[i] == "--configuration") opts.Configuration = args[++i];
                else if (i + 1 < args.Length && args[i] == "--property")
                {
                    var kv = args[++i];
                    var eq = kv.IndexOf('=');
                    if (eq <= 0) { Console.Error.WriteLine("--property takes NAME=VALUE: " + kv); return 2; }
                    opts.Properties[kv.Substring(0, eq)] = kv.Substring(eq + 1);
                }
                else { Console.Error.WriteLine("unknown argument: " + args[i]); return 2; }
            }
            if (outFile == null || opts.Entry == null)
            {
                Console.Error.WriteLine("usage: NoemaCsExport --load ENTRY [--root DIR] [--configuration NAME] [--property NAME=VALUE ...] [--no-restore] [--no-build] --out FILE");
                return 2;
            }
            opts.Entry = Path.GetFullPath(opts.Entry);
            if (!File.Exists(opts.Entry)) { Console.Error.WriteLine("no such file: " + opts.Entry); return 2; }
            var ext = Path.GetExtension(opts.Entry).ToLowerInvariant();
            // a solution's paths are relative to its folder; a project's to the folder above its own, so that they
            // start with the project's folder as a solution's do
            root = Path.GetFullPath(root ?? (ext == ".sln" || ext == ".slnx" ? Path.GetDirectoryName(opts.Entry)
                : Path.GetDirectoryName(Path.GetDirectoryName(opts.Entry)) ?? Path.GetDirectoryName(opts.Entry)));
            Anchors.Init(root);

            // --model: the runtime model oracle (NM-32) instead of the export. The program's own code runs, so only when
            // an ingest asks for it. Each project's output folder gets its dependencies, so that it loads on its own.
            if (model) opts.Properties["CopyLocalLockFileAssemblies"] = "true";
            Loader.RegisterSdk(opts.Entry);
            var load = Loader.Load(opts);
            if (model)
            {
                var built = load.Projects.Select(lp => new NoemaModelOracle.BuiltProject
                {
                    Name = lp.Name, AssemblyName = lp.AssemblyName, TargetPath = lp.TargetPath, FrameworkId = lp.FrameworkId, Dir = lp.Dir,
                }).ToList();
                var text = NoemaModelOracle.Oracle.Run(built, Path.Combine(AppContext.BaseDirectory, "NoemaModelOracle.Fx.exe"));
                File.WriteAllBytes(outFile, new UTF8Encoding(false).GetBytes(text));
                Console.WriteLine("model " + outFile);
                return 0;
            }
            foreach (var lp in load.Projects)
                RepoAssemblies.Add(CSharpCommandLineParser.Default.Parse(lp.CscArgs, lp.Dir, sdkDirectory: null).CompilationName is string cn
                    ? cn : lp.Name);

            var sb = new StringBuilder();
            sb.Append("nsem\t4\n");
            sb.Append("load\t").Append(load.EntryKind.Length == 0 ? "file" : load.EntryKind).Append('\t').Append(Hex(Anchors.Of(opts.Entry)))
              .Append('\t').Append(Hex(opts.Configuration)).Append('\n');
            // the build's source path, as the build of this program stated it (buildroot.txt beside it)
            var buildRootFile = Path.Combine(AppContext.BaseDirectory, "buildroot.txt");
            if (File.Exists(buildRootFile))
                sb.Append("build\t").Append(Hex(File.ReadAllText(buildRootFile, Encoding.UTF8).TrimEnd('\r', '\n'))).Append('\n');
            var head = new SortedDictionary<string, int>(StringComparer.Ordinal);
            foreach (var (path, reason, detail) in load.Unloaded.OrderBy(u => Anchors.Of(u.path), StringComparer.Ordinal))
            {
                head.TryGetValue("unloaded." + reason, out var n);
                head["unloaded." + reason] = n + 1;
                sb.Append("unloaded\t").Append(Hex(Anchors.Of(path))).Append('\t').Append(reason).Append('\t').Append(Hex(Anchors.Text(detail))).Append('\n');
            }
            foreach (var pr in load.Problems)
                LoadProblemRecord(sb, pr, k => { head.TryGetValue(k, out var n); head[k] = n + 1; });
            foreach (var kv in head)
                sb.Append("census\t").Append(Hex(kv.Key)).Append('\t').Append(kv.Value).Append('\n');
            var images = new ReferenceImages(RepoAssemblies);
            foreach (var lp in load.Projects)
                ExportProject(sb, lp, images);
            File.WriteAllBytes(outFile, new UTF8Encoding(false).GetBytes(sb.ToString()));
            Console.WriteLine("exported " + outFile);
            return 0;
        }

        /// <summary>The oracle loads the assemblies of the projects it runs from this program's folder.</summary>
        private static void ResolveBeside()
        {
            System.Runtime.Loader.AssemblyLoadContext.Default.Resolving += (ctx, name) =>
            {
                var f = Path.Combine(AppContext.BaseDirectory, name.Name + ".dll");
                return File.Exists(f) ? ctx.LoadFromAssemblyPath(f) : null;
            };
        }

        private static void LoadProblemRecord(StringBuilder sb, LoadProblem p, Action<string> count)
        {
            count("load." + p.Kind);
            sb.Append("loadproblem\t").Append(p.Kind).Append('\t').Append(Hex(p.Subject != null && Path.IsPathRooted(p.Subject) ? Anchors.Of(p.Subject) : Anchors.Text(p.Subject ?? ""))).Append('\t')
              .Append(Hex(Anchors.Text(p.Detail ?? ""))).Append('\n');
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
                case "M:System.String.TrimStart(System.Char[])": r = ((string)a[0]).TrimStart((char[])a[1]); break;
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

        private static string Hex(string s) => string.IsNullOrEmpty(s) ? "" : Convert.ToHexString(Encoding.UTF8.GetBytes(s)).ToLowerInvariant();

        private static string Sha256Hex(byte[] b) => Convert.ToHexString(SHA256.HashData(b)).ToLowerInvariant();

        private static string Rel(string root, string path) => Path.GetRelativePath(root, path).Replace('\\', '/');

        private static void ExportProject(StringBuilder sb, LoadedProject lp, ReferenceImages images)
        {
            var census = new SortedDictionary<string, int>(StringComparer.Ordinal);
            void Count(string key) { census.TryGetValue(key, out var n); census[key] = n + 1; }
            var problems = new List<LoadProblem>(lp.Problems);

            var cl = CSharpCommandLineParser.Default.Parse(lp.CscArgs, lp.Dir, sdkDirectory: null);
            foreach (var d in cl.Errors.OrderBy(d => d.Id, StringComparer.Ordinal))
                problems.Add(new LoadProblem { Kind = "cmdline", Subject = d.Id, Detail = d.GetMessage(CultureInfo.InvariantCulture) });

            // the sources, by their path below the root; the SDK's own generated sources (global usings, assembly
            // info) are the ones in the project's intermediate folder
            var objDir = lp.ObjDir.TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
            var sources = new List<(string rel, string full, string kind)>();
            foreach (var sf in cl.SourceFiles)
            {
                var full = Path.GetFullPath(sf.Path);
                if (!File.Exists(full)) { problems.Add(new LoadProblem { Kind = "source-missing", Subject = full, Detail = "" }); continue; }
                sources.Add((Anchors.Of(full), full, full.StartsWith(objDir, StringComparison.OrdinalIgnoreCase) ? "sdk" : "src"));
            }
            sources = sources.GroupBy(s => s.rel, StringComparer.Ordinal).Select(g => g.First()).OrderBy(s => s.rel, StringComparer.Ordinal).ToList();

            var parseOpts = cl.ParseOptions;
            var trees = new List<SyntaxTree>();
            var fullOf = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var s in sources)
            {
                trees.Add(CSharpSyntaxTree.ParseText(File.ReadAllText(s.full, Encoding.UTF8), parseOpts, path: s.rel));
                fullOf[s.rel] = s.full;
            }

            // the references the command line names; one whose file is not there is recorded, not guessed
            var refs = new List<MetadataReference>();
            foreach (var r in cl.MetadataReferences)
            {
                var full = Path.GetFullPath(Path.Combine(lp.Dir, r.Reference));
                if (!File.Exists(full)) { problems.Add(new LoadProblem { Kind = "reference-missing", Subject = full, Detail = "" }); continue; }
                refs.Add(images.Load(full, r.Properties));
            }
            var opts = cl.CompilationOptions.WithConcurrentBuild(false);
            var compilation = CSharpCompilation.Create(cl.CompilationName ?? lp.Name, trees, refs, opts);

            // the generators: every analyzer the project declares is loaded, and its source generators run
            var analyzers = new List<(string file, string state, string gens, string detail)>();
            var generators = new List<ISourceGenerator>();
            var loader = new GeneratorLoader();
            foreach (var a in cl.AnalyzerReferences)
            {
                var full = Path.GetFullPath(Path.Combine(lp.Dir, a.FilePath));
                if (!File.Exists(full)) { analyzers.Add((full, "missing", "", "")); continue; }
                loader.AddDependencyLocation(full);
            }
            foreach (var a in cl.AnalyzerReferences)
            {
                var full = Path.GetFullPath(Path.Combine(lp.Dir, a.FilePath));
                if (!File.Exists(full)) continue;
                var failures = new List<string>();
                var newer = false;
                var afr = new AnalyzerFileReference(full, loader);
                afr.AnalyzerLoadFailed += (_, e) =>
                {
                    if (e.ErrorCode == AnalyzerLoadFailureEventArgs.FailureErrorCode.ReferencesNewerCompiler) newer = true;
                    failures.Add(e.ErrorCode + (e.TypeName != null ? " " + e.TypeName : "") + (e.Exception != null ? ": " + e.Exception.GetType().Name : "") + (e.ReferencedCompilerVersion != null ? " compiler " + e.ReferencedCompilerVersion : ""));
                };
                ImmutableArray<ISourceGenerator> gens;
                try { gens = afr.GetGenerators(LanguageNames.CSharp); }
                catch (Exception e) { gens = ImmutableArray<ISourceGenerator>.Empty; failures.Add(e.GetType().Name + ": " + e.Message); }
                var names = string.Join(";", gens.Select(GeneratorName).OrderBy(x => x, StringComparer.Ordinal));
                var state = failures.Count > 0 ? (newer ? "newer-compiler" : "load-failed") : gens.Length > 0 ? "generators" : "no-generators";
                analyzers.Add((full, state, names, string.Join("; ", failures.Distinct())));
                generators.AddRange(gens);
            }

            var additional = cl.AdditionalFiles.Select(f => Path.GetFullPath(Path.Combine(lp.Dir, f.Path))).Where(File.Exists)
                .Select(f => (AdditionalText)new FileText(f)).ToImmutableArray();
            var input = additional.Length == 0 ? "-" : string.Join(";", additional.Select(t => Path.GetFileName(t.Path)).OrderBy(x => x, StringComparer.Ordinal));
            var configs = new List<AnalyzerConfig>();
            foreach (var c in cl.AnalyzerConfigPaths)
                if (File.Exists(c)) configs.Add(AnalyzerConfig.Parse(File.ReadAllText(c, Encoding.UTF8), c));
            var configSet = AnalyzerConfigSet.Create(configs);

            var generatedPaths = new Dictionary<SyntaxTree, string>();
            var generatedFiles = new List<(string hint, string gen, string input, string text)>();
            if (generators.Count > 0)
            {
                var driver = CSharpGeneratorDriver.Create(generators, additional, parseOpts, new ConfigOptions(configSet, fullOf));
                driver = (CSharpGeneratorDriver)driver.RunGeneratorsAndUpdateCompilation(compilation, out var outComp, out var genDiags);
                compilation = (CSharpCompilation)outComp;
                foreach (var r in driver.GetRunResult().Results)
                {
                    if (r.Exception != null)
                        problems.Add(new LoadProblem { Kind = "generator-failed", Subject = GeneratorName(r.Generator), Detail = r.Exception.GetType().Name + ": " + r.Exception.Message });
                    foreach (var g in r.GeneratedSources)
                    {
                        generatedPaths.Add(g.SyntaxTree, "generated/" + g.HintName);
                        generatedFiles.Add((g.HintName, GeneratorName(r.Generator), input, g.SourceText.ToString()));
                    }
                }
            }

            // the types the compilation cannot resolve: named, with their place
            var unresolvedTypes = compilation.GetDiagnostics()
                .Where(d => d.Severity == DiagnosticSeverity.Error && UnresolvedIds.Contains(d.Id))
                .Select(d => (id: d.Id, file: d.Location.IsInSource ? Anchors.Of(d.Location.SourceTree.FilePath) : "",
                              span: d.Location.IsInSource ? LineSpan(d.Location) : "0\t0\t0\t0", msg: d.GetMessage(CultureInfo.InvariantCulture)))
                .Distinct().OrderBy(d => d.file, StringComparer.Ordinal).ThenBy(d => d.span, StringComparer.Ordinal).ThenBy(d => d.id, StringComparer.Ordinal)
                .ThenBy(d => d.msg, StringComparer.Ordinal).ToList();
            foreach (var e in compilation.GetDiagnostics().Where(d => d.Severity == DiagnosticSeverity.Error).Take(20))
                Console.Error.WriteLine(lp.Name + ": " + e);

            sb.Append("project\t").Append(Hex(lp.Name)).Append('\t').Append(sources.Count + generatedFiles.Count).Append('\t')
              .Append(Hex(compilation.AssemblyName ?? "")).Append('\n');
            Count("load.mode." + lp.Mode);
            sb.Append("loaded\t").Append(Hex(Anchors.Of(lp.File))).Append('\t').Append(Hex(lp.Tfm)).Append('\t').Append(lp.Mode)
              .Append('\t').Append(lp.Restore).Append('\t').Append(lp.Build).Append('\n');
            // what the restore resolved, keyed by the project file: obj/ is not in layer 1, so the rules cannot read it
            var projAnchor = Hex(Anchors.Of(lp.File));
            foreach (var (type, lib) in ManifestDone.Add(lp.File) ? Loader.AssetsLibraries(lp.Assets) : new List<(string, string)>())
            {
                var slash = lib.LastIndexOf('/');
                if (slash <= 0) continue;
                Count("row.manifest");
                sb.Append("row\tmanifest\t").Append(projAnchor).Append("\t0\t0\t").Append(projAnchor).Append('\t')
                  .Append(Hex("restore." + type + ":" + lib.Substring(0, slash))).Append('\t').Append(Hex(lib.Substring(slash + 1))).Append('\n');
            }
            foreach (var (file, state, gens, detail) in analyzers)
            {
                Count("analyzer." + state);
                sb.Append("analyzer\t").Append(Hex(Anchors.Of(file))).Append('\t').Append(state).Append('\t').Append(Hex(gens))
                  .Append('\t').Append(Hex(Anchors.Text(detail))).Append('\n');
            }
            foreach (var p in problems.GroupBy(x => (x.Kind, x.Subject, x.Detail)).Select(g => g.First())) LoadProblemRecord(sb, p, Count);
            foreach (var d in unresolvedTypes)
            {
                Count("diag." + d.id);
                sb.Append("loaddiag\t").Append(d.id).Append('\t').Append(Hex(d.file)).Append('\t').Append(d.span).Append('\t')
                  .Append(Hex(Anchors.Text(d.msg))).Append('\n');
            }
            foreach (var s in sources)
            {
                var bytes = File.ReadAllBytes(s.full);
                sb.Append("file\t").Append(Hex(s.rel)).Append('\t').Append(bytes.Length).Append('\t').Append(Sha256Hex(bytes))
                  .Append('\t').Append(s.kind).Append("\t-\t-\n");
            }
            foreach (var g in generatedFiles.OrderBy(g => g.hint, StringComparer.Ordinal))
            {
                var bytes = Encoding.UTF8.GetBytes(g.text);
                sb.Append("file\t").Append(Hex("generated/" + g.hint)).Append('\t').Append(bytes.Length).Append('\t').Append(Sha256Hex(bytes))
                  .Append("\tgen\t").Append(Hex(g.gen)).Append('\t').Append(Hex(g.input)).Append('\n');
            }


            void Bind(string owner, int ordinal, IMethodSymbol target, string doc) =>
                images.WriteBinding(sb, compilation, owner, ordinal, target, doc);
            var attributedProperties = new HashSet<IPropertySymbol>(SymbolEqualityComparer.Default);
            var sdkPaths = sources.Where(s => s.kind == "sdk").Select(s => s.rel).ToHashSet(StringComparer.Ordinal);
            var sdkTrees = trees.Where(t => sdkPaths.Contains(t.FilePath)).ToHashSet();
            string SourcePath(SyntaxTree tree) => generatedPaths.TryGetValue(tree, out var path) ? path : tree.FilePath;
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

            // SQL text (WG-6542): the string arguments of calls to SQL sinks (a SQL library's Query and Execute families, and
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

            // the resolver relations (NM-21)
            new Rows(sb, Count, compilation, fullOf).All();

            foreach (var kv in census)
                sb.Append("census\t").Append(Hex(kv.Key)).Append('\t').Append(kv.Value).Append('\n');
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

        private static string LineSpan(Location loc)
        {
            var ls = loc.GetLineSpan();
            return $"{ls.StartLinePosition.Line + 1}\t{ls.StartLinePosition.Character + 1}\t{ls.EndLinePosition.Line + 1}\t{ls.EndLinePosition.Character + 1}";
        }

        /// <summary>The diagnostics of a type or namespace the compilation cannot resolve (NM-20).</summary>
        private static readonly HashSet<string> UnresolvedIds = new HashSet<string>(StringComparer.Ordinal) { "CS0012", "CS0234", "CS0246", "CS0518" };

        private static string GeneratorName(ISourceGenerator g) => GeneratorExtensions.GetGeneratorType(g).FullName;

    }
}
