// What the compiler gives a compilation besides its sources (NM-20): analyzer assemblies loaded as the compiler loads
// them, analyzer config options, and paths written without the machine's own folders.
using System;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.Loader;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.Diagnostics;

namespace NoemaCsExport
{
    /// <summary>Loads analyzer assemblies, one load context per folder. The compiler's own assemblies are this
    /// process's, as in the compiler; an analyzer built against a newer compiler is refused by Roslyn by name.</summary>
    internal sealed class GeneratorLoader : IAnalyzerAssemblyLoader
    {
        private readonly Dictionary<string, DirContext> _contexts = new Dictionary<string, DirContext>(StringComparer.OrdinalIgnoreCase);
        private readonly Dictionary<string, string> _deps = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

        public void AddDependencyLocation(string fullPath) => _deps.TryAdd(Path.GetFileNameWithoutExtension(fullPath), fullPath);

        public Assembly LoadFromPath(string fullPath)
        {
            var dir = Path.GetDirectoryName(fullPath);
            if (!_contexts.TryGetValue(dir, out var c)) _contexts[dir] = c = new DirContext(dir, _deps);
            return c.LoadFromAssemblyPath(fullPath);
        }

        private sealed class DirContext : AssemblyLoadContext
        {
            private readonly string _dir;
            private readonly Dictionary<string, string> _deps;
            public DirContext(string dir, Dictionary<string, string> deps) : base("analyzers " + dir) { _dir = dir; _deps = deps; }

            protected override Assembly Load(AssemblyName name)
            {
                var shared = Default.Assemblies.FirstOrDefault(a => string.Equals(a.GetName().Name, name.Name, StringComparison.OrdinalIgnoreCase)
                    && a.GetName().Name.StartsWith("Microsoft.CodeAnalysis", StringComparison.Ordinal));
                if (shared != null) return shared;
                var f = Path.Combine(_dir, name.Name + ".dll");
                if (File.Exists(f)) return LoadFromAssemblyPath(f);
                if (_deps.TryGetValue(name.Name, out var d) && File.Exists(d)) return LoadFromAssemblyPath(d);
                return null;
            }
        }
    }

    /// <summary>The analyzer config options of the compilation (.editorconfig, .globalconfig and the SDK's generated
    /// config), per source file by its full path.</summary>
    internal sealed class ConfigOptions : AnalyzerConfigOptionsProvider
    {
        private readonly AnalyzerConfigSet _set;
        private readonly Dictionary<string, string> _fullOf;
        public ConfigOptions(AnalyzerConfigSet set, Dictionary<string, string> fullOf) { _set = set; _fullOf = fullOf; }
        public override AnalyzerConfigOptions GlobalOptions => new Options(_set.GlobalConfigOptions.AnalyzerOptions);
        public override AnalyzerConfigOptions GetOptions(SyntaxTree tree) =>
            new Options(_set.GetOptionsForSourcePath(_fullOf.TryGetValue(tree.FilePath, out var f) ? f : tree.FilePath).AnalyzerOptions);
        public override AnalyzerConfigOptions GetOptions(AdditionalText textFile) =>
            new Options(_set.GetOptionsForSourcePath(textFile.Path).AnalyzerOptions);

        private sealed class Options : AnalyzerConfigOptions
        {
            private readonly ImmutableDictionary<string, string> _d;
            public Options(ImmutableDictionary<string, string> d) { _d = d; }
            public override bool TryGetValue(string key, out string value) => _d.TryGetValue(key, out value);
            public override IEnumerable<string> Keys => _d.Keys;
        }
    }

    /// <summary>Paths in the export: below the root they are relative; in the package folder or the .NET installation
    /// they start with `{nuget}/` or `{dotnet}/`. A run in another folder then writes the same bytes.</summary>
    internal static class Anchors
    {
        private static string _root;
        private static List<(string prefix, string name)> _all = new List<(string, string)>();

        public static void Init(string root)
        {
            _root = Norm(root);
            var nuget = Environment.GetEnvironmentVariable("NUGET_PACKAGES");
            if (string.IsNullOrEmpty(nuget))
                nuget = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".nuget", "packages");
            var dotnet = Environment.GetEnvironmentVariable("DOTNET_ROOT");
            if (string.IsNullOrEmpty(dotnet))
                dotnet = Path.GetFullPath(Path.Combine(Path.GetDirectoryName(typeof(object).Assembly.Location), "..", "..", ".."));
            _all = new List<(string, string)> { (_root, ""), (Norm(nuget), "{nuget}/"), (Norm(dotnet), "{dotnet}/") };
            _all.Sort((a, b) => b.prefix.Length.CompareTo(a.prefix.Length));
        }

        private static string Norm(string p) => Path.GetFullPath(p).Replace('\\', '/').TrimEnd('/') + "/";

        /// <summary>A path as the export writes it. A relative path (a syntax tree's) is kept as it is.</summary>
        public static string Of(string path)
        {
            if (string.IsNullOrEmpty(path) || !Path.IsPathRooted(path)) return path ?? "";
            var p = Path.GetFullPath(path).Replace('\\', '/');
            foreach (var (prefix, name) in _all)
                if (p.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)) return name + p.Substring(prefix.Length);
            var rel = Path.GetRelativePath(_root, p).Replace('\\', '/');
            return Path.IsPathRooted(rel) ? p : rel;
        }

        /// <summary>A message with the anchored folders replaced by their names.</summary>
        public static string Text(string s)
        {
            if (string.IsNullOrEmpty(s)) return s ?? "";
            foreach (var (prefix, name) in _all)
                foreach (var form in new[] { prefix, prefix.Replace('/', '\\'), prefix.TrimEnd('/'), prefix.Replace('/', '\\').TrimEnd('\\') })
                {
                    var i = 0;
                    while ((i = s.IndexOf(form, i, StringComparison.OrdinalIgnoreCase)) >= 0)
                    {
                        var with = form.EndsWith("/") || form.EndsWith("\\") ? name : (name.Length == 0 ? "." : name.TrimEnd('/'));
                        s = s.Substring(0, i) + with + s.Substring(i + form.Length);
                        i += with.Length;
                    }
                }
            return s;
        }
    }
}
