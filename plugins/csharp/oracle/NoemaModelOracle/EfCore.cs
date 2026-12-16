// The EF Core adapter of the model oracle (NM-32). Every context of a project is built the way its own tooling builds
// it (a design-time factory, else its options constructor with the relational provider the project ships, else its
// parameterless constructor), and the design-time model is read: tables, columns, inheritance and the join tables of
// many-to-many navigations. No connection is opened: the provider is given a connection string it never uses.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;

namespace NoemaModelOracle
{
    internal static class EfCore
    {
        private const string Ns = "Microsoft.EntityFrameworkCore";
        private const string Relational = Ns + ".Relational";
        /// <summary>Given to the provider and never opened.</summary>
        private const string UnusedConnection = "Data Source=noema-model-oracle";

        public static void Export(BuiltProject p, Ids ids, ModelOut o)
        {
            var alc = new ProjectLoadContext(p.TargetPath);
            Assembly asm, ef;
            try
            {
                asm = alc.LoadFromAssemblyPath(p.TargetPath);
                ef = alc.LoadFromAssemblyName(new AssemblyName(Ns));
            }
            catch (Exception e)
            {
                o.Unknown("orm.runtime_unavailable", ids.Assembly(p.AssemblyName), Refl.Why(e));
                return;
            }
            var dbContext = ef.GetType(Ns + ".DbContext");
            var types = Refl.Types(asm);
            var contexts = types.Where(t => t.IsClass && !t.IsAbstract && !t.ContainsGenericParameters && dbContext.IsAssignableFrom(t))
                .OrderBy(t => t.FullName, StringComparer.Ordinal).ToList();
            if (contexts.Count == 0) return;
            Assembly rel = null;
            try { rel = alc.LoadFromAssemblyName(new AssemblyName(Relational)); }
            catch (Exception) { }
            var ext = new Extensions(rel == null ? new[] { ef } : new[] { rel, ef });
            var provider = new Lazy<(MethodInfo, string)>(() => Provider(alc, ef));
            var source = "ef-core " + ef.GetName().Version + " on " + RuntimeInformation.FrameworkDescription;
            foreach (var t in contexts)
            {
                var ctx = ids.Type(t);
                if (rel == null)
                {
                    o.Unknown("orm.runtime_unavailable", ctx, "the project ships no relational provider, so the model has no tables");
                    continue;
                }
                object context, model;
                try
                {
                    context = Construct(t, types, ef, provider);
                    if (context is string why) { o.Unknown("orm.context_unconstructible", ctx, why); continue; }
                    model = Model(context, ef);
                }
                catch (Exception e)
                {
                    o.Unknown("orm.model_failed", ctx, Refl.Why(e));
                    continue;
                }
                try { Read(model, ctx, ids, ext, rel, o); }
                catch (Exception e)
                {
                    o.Unknown("orm.model_failed", ctx, Refl.Why(e));
                    continue;
                }
                o.Row("evidence", ctx, "oracle-run", source);
                (context as IDisposable)?.Dispose();
            }
        }

        /// <summary>The context, or the reason it cannot be built.</summary>
        private static object Construct(Type t, List<Type> types, Assembly ef, Lazy<(MethodInfo use, string why)> provider)
        {
            // 1. a design-time factory of the program's own
            var factory = types.Where(f => f.IsClass && !f.IsAbstract && !f.ContainsGenericParameters && f.GetConstructor(Type.EmptyTypes) != null)
                .SelectMany(f => f.GetInterfaces().Where(i => i.IsGenericType && i.GetGenericTypeDefinition().FullName == Ns + ".Design.IDesignTimeDbContextFactory`1"
                    && i.GetGenericArguments()[0] == t).Select(i => (f, i)))
                .OrderBy(x => x.f.FullName, StringComparer.Ordinal).FirstOrDefault();
            if (factory.f != null)
                return Refl.Unwrap(() => factory.i.GetMethod("CreateDbContext").Invoke(Activator.CreateInstance(factory.f), new object[] { new string[0] }));
            // 2. the options constructor, with the provider the project ships
            var optionsType = ef.GetType(Ns + ".DbContextOptions`1").MakeGenericType(t);
            var ctors = t.GetConstructors().OrderBy(c => c.GetParameters().Length).ToList();
            var withOptions = ctors.FirstOrDefault(c => c.GetParameters().Length == 1 && c.GetParameters()[0].ParameterType.IsAssignableFrom(optionsType));
            if (withOptions != null)
            {
                var (use, why) = provider.Value;
                if (use == null) return why;
                var builderType = ef.GetType(Ns + ".DbContextOptionsBuilder`1").MakeGenericType(t);
                var builder = Activator.CreateInstance(builderType);
                var args = new object[] { builder, UnusedConnection }.Concat(use.GetParameters().Skip(2).Select(x => x.HasDefaultValue ? x.DefaultValue : null)).ToArray();
                Refl.Unwrap(() => use.Invoke(null, args));
                var options = builderType.GetProperties().First(x => x.Name == "Options" && x.DeclaringType == builderType).GetValue(builder);
                return Refl.Unwrap(() => withOptions.Invoke(new[] { options }));
            }
            // 3. a parameterless constructor: the context configures itself
            var bare = ctors.FirstOrDefault(c => c.GetParameters().Length == 0);
            if (bare != null) return Refl.Unwrap(() => bare.Invoke(new object[0]));
            return "no design-time factory, options constructor or parameterless constructor";
        }

        /// <summary>The relational provider's `Use...(builder, connectionString)` method, from the assemblies in the
        /// project's output folder that build on the relational layer.</summary>
        private static (MethodInfo, string) Provider(ProjectLoadContext alc, Assembly ef)
        {
            var builder = ef.GetType(Ns + ".DbContextOptionsBuilder");
            var found = new List<MethodInfo>();
            foreach (var f in Directory.GetFiles(alc.Dir, "*.dll").OrderBy(x => x, StringComparer.Ordinal))
            {
                var name = Path.GetFileNameWithoutExtension(f);
                if (name == Ns || name.StartsWith(Ns + ".Relational", StringComparison.Ordinal) || name.StartsWith(Ns + ".Abstractions", StringComparison.Ordinal)) continue;
                List<string> refs;
                try { refs = Oracle.References(f); }
                catch (Exception) { continue; }
                if (!refs.Contains(Relational)) continue;
                Assembly a;
                try { a = alc.LoadFromAssemblyPath(f); }
                catch (Exception) { continue; }
                var uses = Refl.Types(a).Where(t => t.IsPublic && t.IsAbstract && t.IsSealed)
                    .SelectMany(t => t.GetMethods(BindingFlags.Public | BindingFlags.Static))
                    .Where(m => m.Name.StartsWith("Use", StringComparison.Ordinal) && !m.IsGenericMethodDefinition)
                    .Where(m =>
                    {
                        var ps = m.GetParameters();
                        return ps.Length >= 2 && ps[0].ParameterType == builder && ps[1].ParameterType == typeof(string) && ps.Skip(2).All(x => x.IsOptional);
                    }).ToList();
                // a provider assembly may offer several (a cloud flavour beside the server): the one it is named for
                var named = uses.Where(m => name.Contains(m.Name.Substring(3), StringComparison.Ordinal)).ToList();
                found.AddRange(named.Count > 0 ? named : uses);
            }
            if (found.Count == 1) return (found[0], null);
            if (found.Count == 0) return (null, "no relational provider in the project's output");
            return (null, "more than one relational provider: " + string.Join(", ", found.Select(m => m.DeclaringType.Assembly.GetName().Name + "." + m.Name).OrderBy(x => x, StringComparer.Ordinal)));
        }

        /// <summary>The design-time model (every annotation kept), else the runtime model.</summary>
        private static object Model(object context, Assembly ef)
        {
            var services = (IServiceProvider)Refl.Get(context, "Instance");
            var dt = ef.GetType(Ns + ".Metadata.IDesignTimeModel");
            var dtm = dt == null ? null : services.GetService(dt);
            return dtm != null ? Refl.Get(dtm, "Model") : Refl.Get(context, "Model");
        }

        private static void Read(object model, string ctx, Ids ids, Extensions ext, Assembly rel, ModelOut o)
        {
            var storeObject = rel.GetType(Ns + ".Metadata.StoreObjectIdentifier");
            object Store(string table, string schema) => Refl.Unwrap(() => storeObject.GetMethod("Table", new[] { typeof(string), typeof(string) }).Invoke(null, new object[] { table, schema }));
            string Table(object e) => (string)ext.Call("GetTableName", e);
            string Schema(object e) => (string)ext.Call("GetSchema", e);
            bool Bag(object e) => Refl.TryGet(e, "IsPropertyBag") is bool b && b;

            var entities = Refl.Seq(Refl.Call(model, "GetEntityTypes")).OrderBy(e => (string)Refl.Get(e, "Name"), StringComparer.Ordinal).ToList();
            var joins = new SortedDictionary<string, (string table, List<(string type, string nav)> ends)>(StringComparer.Ordinal);
            foreach (var e in entities)
            {
                var type = ids.Type((Type)Refl.Get(e, "ClrType"));
                foreach (var s in Refl.Seq(Refl.Call(e, "GetDeclaredSkipNavigations")))
                {
                    var j = Refl.Get(s, "JoinEntityType");
                    var jName = (string)Refl.Get(j, "Name");
                    var jt = Table(j);
                    if (jt == null) continue;
                    var js = Schema(j);
                    if (!joins.TryGetValue(jName, out var jr)) joins[jName] = jr = (jt, new List<(string, string)>());
                    jr.ends.Add((type, (string)Refl.Get(s, "Name")));
                    foreach (var fp in Refl.Seq(Refl.Get(Refl.Get(s, "ForeignKey"), "Properties")))
                        if (ext.Call("GetColumnName", fp, Store(jt, js)) is string col)
                            o.Row("orm_join_column", ctx, jt, type, col);
                }
            }
            foreach (var (_, (table, ends)) in joins)
            {
                var es = ends.OrderBy(x => x.type, StringComparer.Ordinal).ThenBy(x => x.nav, StringComparer.Ordinal).ToList();
                var a = es[0];
                var b = es.Count > 1 ? es[1] : ("", "");
                o.Row("orm_join", ctx, table, a.type, a.nav, b.Item1, b.Item2);
            }

            foreach (var e in entities)
            {
                var clr = (Type)Refl.Get(e, "ClrType");
                var name = (string)Refl.Get(e, "Name");
                // a join entity with no class of its own is described by its orm_join rows
                if (Bag(e) && joins.ContainsKey(name)) continue;
                var type = Bag(e) ? ids.Type(clr) + "#" + name : ids.Type(clr);
                var table = Table(e);
                if (table == null)
                {
                    var other = ext.TryCall("GetViewName", e) is string v ? "view " + v
                        : ext.TryCall("GetFunctionName", e) is string f ? "function " + f
                        : ext.TryCall("GetSqlQuery", e) is string q ? "sql query" : "no table";
                    o.Unknown("orm.not_table", type, other);
                    continue;
                }
                var schema = Schema(e) ?? "";
                o.Row("orm_entity", ctx, type, table, schema);
                var baseType = Refl.Get(e, "BaseType");
                string baseTable = null;
                if (baseType != null)
                {
                    baseTable = Table(baseType);
                    var root = baseType;
                    while (Refl.Get(root, "BaseType") is object up) root = up;
                    var strategy = ext.TryCall("GetMappingStrategy", root) as string ?? (baseTable == table ? "TPH" : "TPT");
                    o.Row("orm_inherits", ctx, type, ids.Type((Type)Refl.Get(baseType, "ClrType")), strategy.ToLowerInvariant());
                }
                var store = Store(table, Schema(e));
                foreach (var prop in Refl.Seq(Refl.Call(e, "GetProperties")))
                {
                    var declaredHere = ReferenceEquals(Refl.TryGet(prop, "DeclaringType") ?? Refl.TryGet(prop, "DeclaringEntityType"), e);
                    // a property inherited into the base type's own table is the base type's column
                    if (!declaredHere && baseTable == table) continue;
                    if (!(ext.Call("GetColumnName", prop, store) is string col)) continue;
                    var nullable = ext.Call("IsColumnNullable", prop, store) is bool nb && nb;
                    o.Row("orm_column", ctx, type, (string)Refl.Get(prop, "Name"), table, col, nullable ? "1" : "0");
                }
            }
        }
    }
}
