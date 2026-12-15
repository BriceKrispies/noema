// The .NET Framework host of the model oracle (NM-32) and its EF6 adapter. A .NET Framework program's model is built
// on the .NET Framework, in an application domain whose base is the program's output folder and whose configuration is
// the program's own (its connection strings and provider registrations). Each code-first context's model is built as the
// context builds it, for the configured provider with a fixed manifest token, and never with a connection; it is
// written as EDMX, and tables and join tables come from its mapping (MSL) and storage (SSDL) parts.
//
//   NoemaModelOracle.Fx --assembly DLL --config FILE --repo A;B;...   (the lines on standard output, UTF-8)
using System;
using System.Collections.Generic;
using System.Configuration;
using System.Data.Entity;
using System.Data.Entity.Infrastructure;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using System.Xml;
using System.Xml.Linq;

namespace NoemaModelOracle
{
    public static class FxMain
    {
        public static int Main(string[] args)
        {
            string asm = null, config = null, repo = "";
            for (int i = 0; i + 1 < args.Length; i += 2)
            {
                if (args[i] == "--assembly") asm = args[i + 1];
                else if (args[i] == "--config") config = args[i + 1];
                else if (args[i] == "--repo") repo = args[i + 1];
            }
            if (asm == null)
            {
                Console.Error.WriteLine("usage: NoemaModelOracle.Fx --assembly DLL --config FILE --repo A;B");
                return 2;
            }
            var bin = Path.GetDirectoryName(Path.GetFullPath(asm));
            // the worker's proxy is typed here too, and its type names the program's ORM: from the program's folder
            AppDomain.CurrentDomain.AssemblyResolve += (s, e) =>
            {
                var f = Path.Combine(bin, new AssemblyName(e.Name).Name + ".dll");
                return File.Exists(f) ? Assembly.LoadFrom(f) : null;
            };
            var setup = new AppDomainSetup { ApplicationBase = bin };
            if (!string.IsNullOrEmpty(config) && File.Exists(config)) setup.ConfigurationFile = config;
            var domain = AppDomain.CreateDomain("model-oracle", null, setup);
            try
            {
                var w = (Ef6Worker)domain.CreateInstanceFromAndUnwrap(typeof(Ef6Worker).Assembly.Location, typeof(Ef6Worker).FullName);
                var bytes = new UTF8Encoding(false).GetBytes(w.Export(Path.GetFullPath(asm), repo));
                // the sandbox lets a child write its pipes, not the parent's work folder
                using (var so = Console.OpenStandardOutput()) so.Write(bytes, 0, bytes.Length);
                return 0;
            }
            catch (Exception e)
            {
                Console.Error.WriteLine(Refl.Why(e));
                return 1;
            }
            finally
            {
                AppDomain.Unload(domain);
            }
        }
    }

    /// <summary>Runs inside the program's application domain.</summary>
    public sealed class Ef6Worker : MarshalByRefObject
    {
        /// <summary>The provider manifest token per provider, given instead of asking a server. A provider not listed is
        /// refused by name.</summary>
        private static readonly Dictionary<string, string> Tokens = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["System.Data.SqlClient"] = "2008",
            ["System.Data.SqlServerCe.4.0"] = "4.0",
        };

        public string Export(string asmPath, string repo)
        {
            var ids = new Ids(repo.Split(new[] { ';' }, StringSplitOptions.RemoveEmptyEntries));
            var o = new ModelOut();
            var asm = Assembly.LoadFrom(asmPath);
            var types = Refl.Types(asm);
            // the provider the program's configuration names for its connections (one), else EF6's default
            var named = ConfigurationManager.ConnectionStrings.Cast<ConnectionStringSettings>()
                .Select(c => c.ProviderName).Where(p => !string.IsNullOrEmpty(p)).Distinct(StringComparer.Ordinal).OrderBy(p => p, StringComparer.Ordinal).ToList();
            var invariant = named.Count == 0 ? "System.Data.SqlClient" : named[0];
            var source = "ef6 " + typeof(DbContext).Assembly.GetName().Version + " on .NET Framework " + Environment.Version + ", provider " + invariant;
            foreach (var t in types.Where(t => t.IsClass && !t.IsAbstract && !t.ContainsGenericParameters && typeof(DbContext).IsAssignableFrom(t))
                         .OrderBy(t => t.FullName, StringComparer.Ordinal))
            {
                var ctx = ids.Type(t);
                if (named.Count > 1)
                {
                    o.Unknown("orm.provider_ambiguous", ctx, "the configuration names providers " + string.Join(", ", named));
                    continue;
                }
                if (!Tokens.TryGetValue(invariant, out var token))
                {
                    o.Unknown("orm.manifest_token_unknown", ctx, "no fixed manifest token for " + invariant);
                    continue;
                }
                string edmx;
                try { edmx = Edmx(t, new DbProviderInfo(invariant, token)); }
                catch (Exception e)
                {
                    o.Unknown("orm.model_failed", ctx, Refl.Why(e));
                    continue;
                }
                Read(XDocument.Parse(edmx), t.Assembly, ctx, ids, o);
                o.Row("evidence", ctx, "oracle-run", source);
            }
            return string.Concat(o.Lines.Select(l => l + "\n"));
        }

        /// <summary>The context's code-first model, built as the context builds it (its model builder version, its
        /// sets, its OnModelCreating) but for a stated provider, so that no connection is created: a connection's
        /// static set-up already fails inside an AppContainer, and opening one would need a server.</summary>
        private static string Edmx(Type t, DbProviderInfo provider)
        {
            var version = t.GetCustomAttribute<DbModelBuilderVersionAttribute>()?.Version ?? DbModelBuilderVersion.Latest;
            var builder = new DbModelBuilder(version);
            foreach (var p in t.GetProperties(BindingFlags.Public | BindingFlags.Instance).OrderBy(p => p.Name, StringComparer.Ordinal))
                if (p.PropertyType.IsGenericType && (p.PropertyType.GetGenericTypeDefinition() == typeof(DbSet<>) || p.PropertyType.GetGenericTypeDefinition() == typeof(IDbSet<>))
                    && p.GetIndexParameters().Length == 0)
                    builder.RegisterEntityType(p.PropertyType.GetGenericArguments()[0]);
            // the program's own configuration code, on an instance whose constructor (and its connection) never ran
            var context = System.Runtime.Serialization.FormatterServices.GetUninitializedObject(t);
            var configure = typeof(DbContext).GetMethod("OnModelCreating", BindingFlags.NonPublic | BindingFlags.Instance);
            Refl.Unwrap(() => configure.Invoke(context, new object[] { builder }));
            var sb = new StringBuilder();
            using (var xw = XmlWriter.Create(sb, new XmlWriterSettings { Indent = false }))
                EdmxWriter.WriteEdmx(builder.Build(provider), xw);
            return sb.ToString();
        }


        private static IEnumerable<XElement> All(XContainer x, string local) => x.Descendants().Where(e => e.Name.LocalName == local);
        private static string A(XElement e, string local) => e.Attributes().FirstOrDefault(a => a.Name.LocalName == local)?.Value;
        private static string Short(string qualified) => qualified == null ? null : qualified.Substring(qualified.LastIndexOf('.') + 1);

        private static void Read(XDocument doc, Assembly program, string ctx, Ids ids, ModelOut o)
        {
            var conceptual = All(doc, "ConceptualModels").First();
            var storage = All(doc, "StorageModels").First();
            var mappings = All(doc, "Mappings").First();

            // conceptual types, and the CLR type each stands for (the code-first ClrType annotation, else its name)
            var csdlTypes = All(conceptual, "EntityType").ToDictionary(e => A(e, "Name"), StringComparer.Ordinal);
            var byName = Refl.Types(program).GroupBy(t => t.Name).Where(g => g.Count() == 1).ToDictionary(g => g.Key, g => g.First());
            string TypeOf(string csdlName)
            {
                csdlName = Short(csdlName);
                if (csdlTypes.TryGetValue(csdlName, out var e) && A(e, "ClrType") is string clr)
                {
                    var t = Type.GetType(clr, false);
                    if (t != null) return ids.Type(t);
                }
                return byName.TryGetValue(csdlName, out var bt) ? ids.Type(bt) : "?" + csdlName;
            }

            // store entity sets: table, schema, and each column's nullability
            var sets = All(storage, "EntitySet").ToDictionary(e => A(e, "Name"), e => (table: A(e, "Table") ?? A(e, "Name"), schema: A(e, "Schema") ?? "", type: Short(A(e, "EntityType"))), StringComparer.Ordinal);
            var ssdlTypes = All(storage, "EntityType").ToDictionary(e => A(e, "Name"), StringComparer.Ordinal);
            string Nullable(string set, string column)
            {
                if (!sets.TryGetValue(set, out var s) || !ssdlTypes.TryGetValue(s.type, out var st)) return "1";
                var p = All(st, "Property").FirstOrDefault(x => A(x, "Name") == column);
                return p != null && A(p, "Nullable") == "false" ? "0" : "1";
            }

            // entity type mappings: each fragment maps one type to one table
            var tableOf = new Dictionary<string, string>(StringComparer.Ordinal);
            var used = new HashSet<string>(StringComparer.Ordinal);
            var mapped = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
            foreach (var etm in All(mappings, "EntityTypeMapping"))
            {
                var tn = A(etm, "TypeName") ?? "";
                var of = tn.StartsWith("IsTypeOf(", StringComparison.Ordinal);
                var csdl = Short(of ? tn.Substring(9, tn.Length - 10) : tn);
                foreach (var frag in etm.Elements().Where(x => x.Name.LocalName == "MappingFragment"))
                {
                    var set = A(frag, "StoreEntitySet");
                    if (!sets.TryGetValue(set, out var s)) continue;
                    used.Add(set);
                    var type = TypeOf(csdl);
                    tableOf[csdl] = set;
                    if (!mapped.TryGetValue(csdl, out var ms)) mapped[csdl] = ms = new HashSet<string>(StringComparer.Ordinal);
                    o.Row("orm_entity", ctx, type, s.table, s.schema);
                    foreach (var (prop, col) in Scalars(frag, ""))
                    { ms.Add(prop); o.Row("orm_column", ctx, type, prop, s.table, col, Nullable(set, col)); }
                }
            }
            foreach (var kv in csdlTypes)
            {
                var bt = A(kv.Value, "BaseType");
                if (bt == null || !tableOf.TryGetValue(kv.Key, out var mine)) continue;
                tableOf.TryGetValue(Short(bt), out var theirs);
                // table per concrete type maps the inherited properties again in the derived table
                var inherited = Inherited(csdlTypes, Short(bt));
                var strategy = mine == theirs ? "tph" : mapped.TryGetValue(kv.Key, out var ms2) && ms2.Overlaps(inherited) ? "tpc" : "tpt";
                o.Row("orm_inherits", ctx, TypeOf(kv.Key), TypeOf(bt), strategy);
            }

            // associations mapped to a store set that no entity uses are join tables
            var assocs = All(conceptual, "Association").ToDictionary(e => A(e, "Name"), StringComparer.Ordinal);
            var navs = All(conceptual, "NavigationProperty").ToList();
            foreach (var asm in All(mappings, "AssociationSetMapping"))
            {
                var set = A(asm, "StoreEntitySet");
                if (set == null || used.Contains(set) || !sets.TryGetValue(set, out var s)) continue;
                var assocName = Short(A(asm, "TypeName"));
                if (!assocs.TryGetValue(assocName, out var assoc)) continue;
                var ends = new List<(string type, string nav)>();
                foreach (var end in asm.Elements().Where(x => x.Name.LocalName == "EndProperty"))
                {
                    var role = A(end, "Name");
                    var endType = assoc.Elements().Where(x => x.Name.LocalName == "End").Where(x => A(x, "Role") == role).Select(x => A(x, "Type")).FirstOrDefault();
                    var type = TypeOf(endType);
                    var nav = navs.FirstOrDefault(n => Short(A(n, "Relationship")) == assocName && A(n, "FromRole") == role);
                    ends.Add((type, nav == null ? "" : A(nav, "Name")));
                    foreach (var (_, col) in Scalars(end, ""))
                        o.Row("orm_join_column", ctx, s.table, type, col);
                }
                ends = ends.OrderBy(x => x.type, StringComparer.Ordinal).ThenBy(x => x.nav, StringComparer.Ordinal).ToList();
                var a = ends.Count > 0 ? ends[0] : ("", "");
                var b = ends.Count > 1 ? ends[1] : ("", "");
                o.Row("orm_join", ctx, s.table, a.Item1, a.Item2, b.Item1, b.Item2);
            }
        }

        /// <summary>The non-key properties a conceptual type declares or inherits.</summary>
        private static HashSet<string> Inherited(Dictionary<string, XElement> types, string name)
        {
            var props = new HashSet<string>(StringComparer.Ordinal);
            var keys = new HashSet<string>(StringComparer.Ordinal);
            for (var n = name; n != null && types.TryGetValue(n, out var t); n = Short(A(t, "BaseType")))
            {
                foreach (var p in t.Elements().Where(x => x.Name.LocalName == "Property")) props.Add(A(p, "Name"));
                foreach (var k in All(t, "PropertyRef")) keys.Add(A(k, "Name"));
            }
            props.ExceptWith(keys);
            return props;
        }

        /// <summary>The scalar properties of a fragment and their columns; a complex property's are `Outer.Inner`.</summary>
        private static IEnumerable<(string prop, string col)> Scalars(XElement x, string prefix)
        {
            foreach (var e in x.Elements())
            {
                if (e.Name.LocalName == "ScalarProperty") yield return (prefix + A(e, "Name"), A(e, "ColumnName"));
                else if (e.Name.LocalName == "ComplexProperty")
                    foreach (var r in Scalars(e, prefix + A(e, "Name") + ".")) yield return r;
            }
        }
    }
}
