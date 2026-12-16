// The generic oracle of the layer-3 agreement (WG-6542): runs a member of the corpus, by reflection, on the recorded
// cases of its `<Fn>.cases.tsv` and answers the result in the token format of plugins/csharp/FORMAT.md.
//
// A cases file that starts with `#target ASSEMBLY TYPE METHOD [instance]` is run here. Each case line is `id TAB token ...`:
//   s: i: c: b: a: A: L:  the scalar and list tokens of `Arg` (Program.cs); `A:HEX,HEX` a string[] (`A:-` is empty);
//   q:HEX   the query string of the HTTP request: the member gets the IQueryCollection the server builds from it
//           (QueryHelpers.ParseNullableQuery, as ASP.NET Core's query feature does);
//   D:HEX   a SQLite connection: an in-memory database with corpus/db/schema.sql applied and the seed script (the hex of
//           UTF-8 SQL) run on it; the member gets the connection (an `instance` target takes it as its constructor argument);
//   P:HEX   the connection string of a file database with the schema and the seed script: for a member that opens its
//           own connection;
//   G:PATH=TEXT|...   a generator initialization context with AdditionalText inputs (hex; '-' for unavailable text);
//   g: V:HEX,...      a production context and immutable string array ('-' for no strings). See GeneratorOracle.cs.
//   h:TOKEN a store answer for the proxy, or a kernel-only SQL answer or ambient fact.
// A parameter passed by `out` or `ref` takes no token; the result is then `M:` and the encoded return value and out
// values joined by `~`. A task is awaited (an exception is `x:TypeName`); the result of a task is its value.
// When the member sent SQL, the result ends with ` @` and the statements the engine traced (their parameters expanded,
// as `sqlite3_trace` reports them), each in hex, joined by `~`.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Threading.Tasks;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.Data.Sqlite;
using Microsoft.Extensions.Primitives;

namespace NoemaCsExport
{
    internal sealed class OracleDb : IDisposable
    {
        public SqliteConnection Conn;
        public readonly List<string> Trace = new List<string>();
        private SQLitePCL.delegate_trace _cb;
        private readonly string _file;

        private static string SchemaText()
        {
            for (var d = new DirectoryInfo(AppContext.BaseDirectory); d != null; d = d.Parent)
            {
                var p = Path.Combine(d.FullName, "corpus", "db", "schema.sql");
                if (File.Exists(p)) return File.ReadAllText(p, Encoding.UTF8);
            }
            throw new FileNotFoundException("corpus/db/schema.sql not found above " + AppContext.BaseDirectory);
        }

        private static void Run(SqliteConnection c, string sql)
        {
            if (string.IsNullOrWhiteSpace(sql)) return;
            using var cmd = c.CreateCommand();
            cmd.CommandText = sql;
            cmd.ExecuteNonQuery();
        }

        private void TraceOn(SqliteConnection c)
        {
            _cb = (user, stmt) => Program.Events.Add("sql " + stmt.utf8_to_string());
            SQLitePCL.raw.sqlite3_trace(c.Handle, _cb, null);
        }

        /// <summary>An in-memory database with the schema and the seed; the statements after this are traced.</summary>
        public static OracleDb Memory(string seed)
        {
            var db = new OracleDb();
            db.Conn = new SqliteConnection("Data Source=:memory:");
            db.Conn.Open();
            Run(db.Conn, SchemaText());
            Run(db.Conn, seed);
            db.TraceOn(db.Conn);
            return db;
        }

        private OracleDb(string file = null) { _file = file; }

        /// <summary>A file database with the schema and the seed, for a member that opens its own connection. The
        /// engine handle of a pooled connection keeps the trace: a connection opened and closed once here is the one
        /// the member's own `new SqliteConnection(cs)` gets back from the pool.</summary>
        public static OracleDb FileDb(string seed, string tag, out string connString)
        {
            // the folder of the output file is the writable place of the sandbox
            var path = Path.Combine(Program.WorkDir, "oracle-" + tag + ".db");
            if (File.Exists(path)) File.Delete(path);
            connString = "Data Source=" + path + ";Pooling=True";
            var db = new OracleDb(path);
            using (var c = new SqliteConnection(connString))
            {
                c.Open();
                Run(c, SchemaText());
                Run(c, seed);
            }
            db.Conn = new SqliteConnection(connString);
            db.Conn.Open();
            db.TraceOn(db.Conn);
            db.Conn.Close();
            return db;
        }

        public void Dispose()
        {
            try { Conn?.Dispose(); } catch (Exception) { }
            SqliteConnection.ClearAllPools();
        }
    }

    /// <summary>The database store a rule is given: it answers each call from the stated host answers, in order, and
    /// records the call (`store Name(arg,arg)`, the arguments in the token format).</summary>
    public class StoreProxy : DispatchProxy
    {
        public static Queue<string> Answers = new Queue<string>();
        internal static Exception Failure;

        private static long Integer(string token, bool allowLongTag)
        {
            // i: is also the historical spelling of Int64 store answers.
            if (!(token.StartsWith("i:", StringComparison.Ordinal) ||
                  (allowLongTag && token.StartsWith("l:", StringComparison.Ordinal))) ||
                !long.TryParse(token.Substring(2), NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var value) ||
                value.ToString(CultureInfo.InvariantCulture) != token.Substring(2))
                throw new InvalidDataException("Invalid store integer");
            return value;
        }

        private static bool Boolean(string token) => token switch
        {
            "b:0" => false,
            "b:1" => true,
            _ => throw new InvalidDataException("Invalid store boolean")
        };

        protected override object Invoke(MethodInfo m, object[] args)
        {
            // A bad host answer is a broken oracle, even if the caller catches it.
            try { return Answer(m, args); }
            catch (Exception e) { Failure = e; throw; }
        }

        private static object Answer(MethodInfo m, object[] args)
        {
            Program.Events.Add("store " + m.Name + "(" + string.Join(",", args.Select(Program.Enc)) + ")");
            var tok = Answers.Dequeue();
            var rt = m.ReturnType;
            if (rt == typeof(long)) return Integer(tok, true);
            if (rt == typeof(bool)) return Boolean(tok);
            if (!tok.StartsWith("R:", StringComparison.Ordinal) || !rt.IsGenericType ||
                rt.GetGenericTypeDefinition() != typeof(IReadOnlyList<>))
                throw new InvalidDataException("Expected a store row list");
            // a list of ToolFact: rows `Id=i:N|Name=s:HEX|ToolClass=i:N|Retired=b:0|1`, separated by `;`
            var elem = rt.GetGenericArguments()[0];
            if (elem.FullName != "Quarry.Abstractions.ToolFact")
                throw new InvalidDataException("Unsupported store row type");
            var ctor = Program.ExactConstructor(elem, typeof(long), typeof(string), typeof(int), typeof(bool));
            var list = (System.Collections.IList)Activator.CreateInstance(typeof(List<>).MakeGenericType(elem));
            var body = tok.Substring(2);
            if (body.Length == 0) return list;
            foreach (var row in body.Split(';'))
            {
                var fields = new Dictionary<string, string>(StringComparer.Ordinal);
                foreach (var field in row.Split('|'))
                {
                    var pair = field.Split('=');
                    if (pair.Length != 2 || !fields.TryAdd(pair[0], pair[1]))
                        throw new InvalidDataException("Malformed or duplicate store field");
                }
                if (fields.Count != 4 || !fields["Name"].StartsWith("s:", StringComparison.Ordinal))
                    throw new InvalidDataException("Invalid store record");
                var name = new UTF8Encoding(false, true).GetString(Convert.FromHexString(fields["Name"].Substring(2)));
                list.Add(ctor.Invoke(new object[] { Integer(fields["Id"], true), name,
                    checked((int)Integer(fields["ToolClass"], false)), Boolean(fields["Retired"]) }));
            }
            return list;
        }
    }

    internal static partial class Program
    {
        internal static string WorkDir;
        /// <summary>The ordered effects of the member under test, including generated sources.</summary>
        internal static readonly List<string> Events = new List<string>();

        private static string WithTrace(string result) =>
            Events.Count == 0 ? result : result + " @" + string.Join("~", Events.Select(Hex));

        // Preserve call boundaries, actual newline bytes and ordering relative
        // to SQL and store observations. Reject unsupported writes even when
        // the target catches a writer exception.
        private sealed class ObservedOutput : TextWriter
        {
            public bool Unsupported { get; private set; }
            public override Encoding Encoding => Encoding.UTF8;
            public override void WriteLine(string value) => Events.Add("stdout " + value + NewLine);
            public override void Write(char value)
            {
                Unsupported = true;
                throw new NotSupportedException("unsupported console write");
            }
        }

        private static string RunGeneric(string target, string[] f)
        {
            var original = Console.Out;
            var writer = new ObservedOutput { NewLine = original.NewLine };
            Console.SetOut(writer);
            try
            {
                var answer = InvokeGeneric(target, f);
                if (writer.Unsupported) throw new InvalidDataException("unsupported console output");
                return answer;
            }
            finally { Console.SetOut(original); }
        }

        private static string InvokeGeneric(string target, string[] f)
        {
            var t = target.Split(' ');
            var type = Assembly.Load(t[0]).GetType(t[1], true);
            bool instance = t.Length > 3 && t[3] == "instance";
            OracleDb db = null;
            ApplyStartup();
            Events.Clear();
            StoreProxy.Failure = null;
            StoreProxy.Answers = new Queue<string>(f.Skip(1).Where(x => x.StartsWith("h:", StringComparison.Ordinal)
                && !x.StartsWith("h:F.", StringComparison.Ordinal)).Select(x => x.Substring(2)));
            if (f.Skip(1).Any(x => x.StartsWith("G:", StringComparison.Ordinal) ||
                x.StartsWith("g:", StringComparison.Ordinal) || x.StartsWith("V:", StringComparison.Ordinal)))
                return WithTrace(RunGeneratorOracle(type, t, f));
            try
            {
                var args = new List<object>();
                object ctorArg = null;
                foreach (var tok in f.Skip(1))
                {
                    if (tok.StartsWith("h:", StringComparison.Ordinal)) continue;
                    if (tok == "S:") { args.Add(StoreProxyMarker); continue; }
                    if (tok.StartsWith("D:", StringComparison.Ordinal))
                    {
                        db = OracleDb.Memory(Hexs(tok.Substring(2)));
                        if (instance) ctorArg = db.Conn; else args.Add(db.Conn);
                    }
                    else if (tok.StartsWith("P:", StringComparison.Ordinal))
                    {
                        db = OracleDb.FileDb(Hexs(tok.Substring(2)), f[0], out var cs);
                        args.Add(cs);
                    }
                    else args.Add(Arg(tok));
                }
                var flags = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static | BindingFlags.Instance;
                var m = type.GetMethods(flags | BindingFlags.DeclaredOnly).Single(x =>
                    x.Name == t[2] && x.IsStatic != instance && x.GetParameters().Count(p => !p.IsOut) == args.Count);
                object receiver = instance
                    ? ExactConstructor(type, ctorArg == null ? Type.EmptyTypes : new[] { ctorArg.GetType() })
                        .Invoke(ctorArg == null ? Array.Empty<object>() : new[] { ctorArg })
                    : null;
                var ps = m.GetParameters();
                var call = new object[ps.Length];
                int ai = 0;
                for (int i = 0; i < ps.Length; i++)
                {
                    call[i] = ps[i].IsOut ? null : args[ai++];
                    // the store of a rule: a proxy of the interface the parameter has
                    if (ReferenceEquals(call[i], StoreProxyMarker))
                        call[i] = typeof(DispatchProxy).GetMethods().Single(x => x.Name == "Create" && x.IsGenericMethodDefinition &&
                            x.GetGenericArguments().Length == 2 && x.GetParameters().Length == 0)
                            .MakeGenericMethod(ps[i].ParameterType, typeof(StoreProxy)).Invoke(null, null);
                }
                object ret;
                string failed = null;
                try
                {
                    ret = m.Invoke(receiver, call);
                }
                catch (TargetInvocationException e) when (e.InnerException != null)
                { ret = null; failed = e.InnerException.GetType().Name; }
                if (ret is Task task)
                {
                    try { task.GetAwaiter().GetResult(); }
                    catch (Exception e) { failed = e.GetType().Name; }
                    ret = failed == null && m.ReturnType.IsGenericType ? m.ReturnType.GetProperty("Result").GetValue(ret) : null;
                }
                string result;
                if (failed != null) result = "x:" + failed;
                else if (ps.Any(p => p.ParameterType.IsByRef))
                {
                    var items = new List<string> { Enc(ret) };
                    for (int i = 0; i < ps.Length; i++) if (ps[i].ParameterType.IsByRef) items.Add(Enc(call[i]));
                    result = "M:" + string.Join("~", items);
                }
                else result = Enc(ret);
                // Encoding may itself enumerate a deferred result from the store.
                if (StoreProxy.Failure != null) throw new InvalidDataException("Store oracle failed", StoreProxy.Failure);
                if (args.Contains(StoreProxyMarker) && StoreProxy.Answers.Count != 0)
                    throw new InvalidDataException("Unused store answer");
                return WithTrace(result);
            }
            finally { db?.Dispose(); }
        }

        private static readonly object StoreProxyMarker = new object();
        private static bool _startupDone;

        /// <summary>The program's start-up state: the `startup` records of the export (top-level statements of the
        /// service that set library state, such as a SQL library's name matching), applied before a member runs, as the
        /// service's own start-up does. The export sits beside this program.</summary>
        private static void ApplyStartup()
        {
            if (_startupDone) return;
            _startupDone = true;
            var file = Path.Combine(AppContext.BaseDirectory, "export.nsem");
            if (!File.Exists(file)) return;
            foreach (var line in File.ReadLines(file))
            {
                if (!line.StartsWith("startup\t", StringComparison.Ordinal)) continue;
                var f = line.Split('\t');
                var doc = Hexs(f[1]);
                var value = Hexs(f[3]);
                var full = doc.Substring(2);
                var dot = full.LastIndexOf('.');
                var typeName = full.Substring(0, dot);
                var type = Type.GetType(typeName + ", " + typeName.Split('.')[0], true);
                var prop = type.GetProperty(full.Substring(dot + 1), BindingFlags.Public | BindingFlags.Static);
                prop.SetValue(null, prop.PropertyType == typeof(bool) ? bool.Parse(value) : Convert.ChangeType(value, prop.PropertyType, System.Globalization.CultureInfo.InvariantCulture));
            }
        }

        internal static string Hexs(string h) => h.Length == 0 ? "" : Encoding.UTF8.GetString(Convert.FromHexString(h));

        private static object QueryArg(string queryString)
        {
            var dict = QueryHelpers.ParseNullableQuery(queryString) ?? new Dictionary<string, StringValues>();
            return new QueryCollection(dict);
        }
    }
}
