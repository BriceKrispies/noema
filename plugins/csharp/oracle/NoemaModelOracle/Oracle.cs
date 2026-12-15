// The runtime model oracle (NM-32): loads each built project of an entry and asks its ORM for the mapping it really
// uses, as `orm_*` rows (Noema/Query/Relations.lean). It runs the program's own code, so it runs only when an ingest
// asks for it, inside the sandbox of the export tool (docs/design/csharp-parity.md, owner decision 5).
//
// An ORM is an adapter: which assemblies mark it, how a context is built and how its model is read. The adapters are
// this plugin's data; nothing about any ORM is in the exporter or in Lean.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Reflection.Metadata;
using System.Reflection.PortableExecutable;
using System.Runtime.Loader;

namespace NoemaModelOracle
{
    /// <summary>One built project: its name, the assembly it builds, the built file, the target framework's identifier
    /// (`.NETCoreApp`, `.NETFramework`) and its folder.</summary>
    public sealed class BuiltProject
    {
        public string Name;
        public string AssemblyName;
        public string TargetPath;
        public string FrameworkId;
        public string Dir;
    }

    public static class Oracle
    {
        /// <summary>The assembly references that select an adapter: an assembly referencing the first runs in-process
        /// (.NET), one referencing the second in the .NET Framework host.</summary>
        internal const string CoreMarker = "Microsoft.EntityFrameworkCore";
        internal const string FxMarker = "EntityFramework";

        public static string Run(IReadOnlyList<BuiltProject> projects, string fxHost)
        {
            var o = new ModelOut();
            var ids = new Ids(projects.Select(p => p.AssemblyName));
            foreach (var p in projects.OrderBy(p => p.Name, StringComparer.Ordinal))
            {
                if (string.IsNullOrEmpty(p.TargetPath) || !File.Exists(p.TargetPath))
                {
                    o.Unknown("orm.unbuilt", ids.Assembly(p.AssemblyName), "no built assembly");
                    continue;
                }
                List<string> refs;
                try { refs = References(p.TargetPath); }
                catch (Exception e) when (e is BadImageFormatException || e is IOException)
                {
                    o.Unknown("orm.unbuilt", ids.Assembly(p.AssemblyName), Refl.Why(e));
                    continue;
                }
                var fx = string.Equals(p.FrameworkId, ".NETFramework", StringComparison.OrdinalIgnoreCase);
                if (!fx && refs.Contains(CoreMarker)) EfCore.Export(p, ids, o);
                else if (fx && refs.Contains(FxMarker)) Framework(p, projects, fxHost, ids, o);
            }
            return o.Text();
        }

        /// <summary>The names of the assemblies an assembly references, read from its metadata without loading it.</summary>
        internal static List<string> References(string path)
        {
            using var s = File.OpenRead(path);
            using var pe = new PEReader(s);
            var md = pe.GetMetadataReader();
            return md.AssemblyReferences.Select(h => md.GetString(md.GetAssemblyReference(h).Name)).ToList();
        }

        /// <summary>A .NET Framework project runs on the .NET Framework: the host (a .NET Framework build of this
        /// oracle) loads it in an application domain configured by the project's own configuration file.</summary>
        private static void Framework(BuiltProject p, IReadOnlyList<BuiltProject> all, string fxHost, Ids ids, ModelOut o)
        {
            var subject = ids.Assembly(p.AssemblyName);
            if (fxHost == null || !File.Exists(fxHost))
            {
                o.Unknown("orm.runtime_unavailable", subject, "the .NET Framework host of the oracle is not built");
                return;
            }
            var config = new[] { p.TargetPath + ".config", Path.Combine(p.Dir, "Web.config"), Path.Combine(p.Dir, "App.config") }.FirstOrDefault(File.Exists) ?? "";
            var psi = new ProcessStartInfo(fxHost)
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = new System.Text.UTF8Encoding(false),
            };
            foreach (var a in new[] { "--assembly", p.TargetPath, "--config", config, "--repo", string.Join(";", all.Select(x => x.AssemblyName)) })
                psi.ArgumentList.Add(a);
            try
            {
                using var proc = Process.Start(psi);
                var err = proc.StandardError.ReadToEndAsync();
                var output = proc.StandardOutput.ReadToEnd();
                if (!proc.WaitForExit(300000))
                {
                    proc.Kill(true);
                    o.Unknown("orm.runtime_unavailable", subject, "the .NET Framework host did not finish in 300 s");
                    return;
                }
                if (proc.ExitCode != 0)
                {
                    o.Unknown("orm.runtime_unavailable", subject, "the .NET Framework host failed (exit " + proc.ExitCode + "): " + err.Result);
                    return;
                }
                foreach (var l in output.Split('\n')) o.Raw(l.TrimEnd('\r'));
            }
            catch (Exception e) when (e is System.ComponentModel.Win32Exception || e is InvalidOperationException || e is IOException)
            {
                o.Unknown("orm.runtime_unavailable", subject, "the .NET Framework host cannot start: " + Refl.Why(e));
            }
        }
    }

    /// <summary>A built project's own load context: its assemblies and their dependencies come from its output folder
    /// (by its deps.json), the shared framework from the host.</summary>
    internal sealed class ProjectLoadContext : AssemblyLoadContext
    {
        private readonly AssemblyDependencyResolver _res;
        private readonly string _dir;

        public ProjectLoadContext(string mainPath) : base("model-oracle:" + Path.GetFileNameWithoutExtension(mainPath))
        {
            _res = new AssemblyDependencyResolver(mainPath);
            _dir = Path.GetDirectoryName(mainPath);
        }

        protected override Assembly Load(AssemblyName name)
        {
            var p = _res.ResolveAssemblyToPath(name);
            if (p != null) return LoadFromAssemblyPath(p);
            var f = Path.Combine(_dir, name.Name + ".dll");
            return File.Exists(f) ? LoadFromAssemblyPath(f) : null;
        }

        protected override IntPtr LoadUnmanagedDll(string unmanagedDllName)
        {
            var p = _res.ResolveUnmanagedDllToPath(unmanagedDllName);
            return p != null ? LoadUnmanagedDllFromPath(p) : IntPtr.Zero;
        }

        public string Dir => _dir;
    }
}
