// Late-bound access to the program's own ORM assemblies: the oracle is compiled against none of them, so any version the
// program ships is the one that runs.
using System;
using System.Collections;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;

namespace NoemaModelOracle
{
    internal static class Refl
    {
        private static IEnumerable<Type> Surfaces(Type t) => new[] { t }.Concat(t.GetInterfaces());

        /// <summary>A public instance property, on the object's type or any interface it implements (explicit ones too).</summary>
        public static object Get(object o, string name)
        {
            if (o == null) return null;
            foreach (var s in Surfaces(o.GetType()))
            {
                var p = s.GetProperties(BindingFlags.Public | BindingFlags.Instance).FirstOrDefault(x => x.Name == name && x.GetIndexParameters().Length == 0);
                if (p != null) return Unwrap(() => p.GetValue(o, null));
            }
            throw new MissingMemberException(o.GetType().Name, name);
        }

        public static object TryGet(object o, string name)
        {
            try { return Get(o, name); }
            catch (MissingMemberException) { return null; }
        }

        /// <summary>A public instance method with no arguments, on the type or an interface.</summary>
        public static object Call(object o, string name)
        {
            foreach (var s in Surfaces(o.GetType()))
            {
                var m = s.GetMethods(BindingFlags.Public | BindingFlags.Instance).FirstOrDefault(x => x.Name == name && x.GetParameters().Length == 0 && !x.IsGenericMethodDefinition);
                if (m != null) return Unwrap(() => m.Invoke(o, null));
            }
            throw new MissingMethodException(o.GetType().Name, name);
        }

        public static List<object> Seq(object o) => o is IEnumerable e ? e.Cast<object>().ToList() : new List<object>();

        public static object Unwrap(Func<object> f)
        {
            try { return f(); }
            catch (TargetInvocationException e) when (e.InnerException != null) { throw e.InnerException; }
        }

        public static Exception Root(Exception e)
        {
            while ((e is TargetInvocationException || e is TypeInitializationException) && e.InnerException != null) e = e.InnerException;
            return e;
        }

        public static string Why(Exception e)
        {
            e = Root(e);
            return e.GetType().Name + ": " + ModelOut.OneLine(e.Message);
        }

        /// <summary>The types an assembly defines, those that load.</summary>
        public static List<Type> Types(Assembly a)
        {
            try { return a.GetTypes().ToList(); }
            catch (ReflectionTypeLoadException e) { return e.Types.Where(t => t != null).ToList(); }
        }

        public static bool Derives(Type t, string baseFullName)
        {
            for (var b = t.BaseType; b != null; b = b.BaseType)
                if (b.FullName == baseFullName) return true;
            return false;
        }
    }

    /// <summary>Static extension methods of a set of assemblies, found by name and argument types.</summary>
    internal sealed class Extensions
    {
        private readonly List<MethodInfo> _methods;

        public Extensions(IEnumerable<Assembly> assemblies)
        {
            _methods = assemblies.SelectMany(Refl.Types)
                .Where(t => t.IsPublic && t.IsAbstract && t.IsSealed)
                .SelectMany(t => t.GetMethods(BindingFlags.Public | BindingFlags.Static))
                .Where(m => !m.IsGenericMethodDefinition && m.GetParameters().Length > 0)
                .ToList();
        }

        private static Type Plain(Type t) => t.IsByRef ? t.GetElementType() : t;

        public object Call(string name, params object[] args)
        {
            var found = _methods.Where(m => m.Name == name && m.GetParameters().Length == args.Length
                && m.GetParameters().Zip(args, (p, a) => a == null ? !Plain(p.ParameterType).IsValueType : Plain(p.ParameterType).IsInstanceOfType(a)).All(x => x))
                .ToList();
            if (found.Count == 0) throw new MissingMethodException("extension", name);
            // the most specific receiver: an overload for a derived interface hides the general one
            var best = found.FirstOrDefault(m => found.All(o => Plain(o.GetParameters()[0].ParameterType).IsAssignableFrom(Plain(m.GetParameters()[0].ParameterType)))) ?? found[0];
            return Refl.Unwrap(() => best.Invoke(null, args));
        }

        public object TryCall(string name, params object[] args)
        {
            try { return Call(name, args); }
            catch (MissingMethodException) { return null; }
        }
    }
}
