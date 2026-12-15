// Loads a solution or project through the SDK's MSBuild hosted in this process (NM-20): restore, build, then a
// design-time `Compile` (SkipCompilerExecution, ProvideCommandLineArgs) whose compiler command line is the compilation.
// A project with no command line is loaded from its evaluation and says so.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text.Json;
using System.Xml.Linq;
using Microsoft.Build.Construction;
using Microsoft.Build.Evaluation;
using Microsoft.Build.Execution;
using Microsoft.Build.Framework;
using Microsoft.Build.Locator;

namespace NoemaCsExport
{
    internal sealed class LoadProblem
    {
        public string Kind;     // a word: restore-failed, build-failed, design-time-failed, hintpath-missing, ...
        public string Subject;  // what it is about (a path or a name), anchored
        public string Detail;   // the first message, anchored
    }

    /// <summary>One project as loaded: the compiler command line of its design-time build, or of its evaluation.</summary>
    internal sealed class LoadedProject
    {
        public string Name;
        public string File;
        public string Dir;
        public string Tfm = "";
        public string Mode = "design-time";
        public string Restore = "skipped";
        public string Build = "skipped";
        public string ObjDir;
        /// <summary>What the build wrote, the assembly's name and the target framework's identifier.</summary>
        public string TargetPath = "";
        public string AssemblyName = "";
        public string FrameworkId = "";
        /// <summary>obj/project.assets.json as the project names it, "" when it restores none.</summary>
        public string Assets = "";
        public List<string> CscArgs = new List<string>();
        public List<string> ProjectRefs = new List<string>();
        public List<LoadProblem> Problems = new List<LoadProblem>();
    }

    internal sealed class LoadResult
    {
        public string EntryKind;
        public string Entry;
        public string Configuration;
        public List<LoadedProject> Projects = new List<LoadedProject>();
        /// <summary>Projects the entry lists that are not loaded: (path, reason, detail).</summary>
        public List<(string path, string reason, string detail)> Unloaded = new List<(string, string, string)>();
        public List<LoadProblem> Problems = new List<LoadProblem>();
    }

    internal sealed class LoadOptions
    {
        public string Entry;
        public string Configuration = "Debug";
        public Dictionary<string, string> Properties = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        public bool Restore = true;
        public bool Build = true;
    }

    internal static class Loader
    {
        /// <summary>Registers the SDK that the entry's folder selects (global.json included). Must run before any
        /// MSBuild type is touched.</summary>
        public static void RegisterSdk(string entry)
        {
            if (MSBuildLocator.IsRegistered) return;
            // the SDK's tasks start the compiler with the host that runs them; this process is that host
            if (string.IsNullOrEmpty(Environment.GetEnvironmentVariable("DOTNET_HOST_PATH"))
                && Environment.ProcessPath != null
                && Path.GetFileNameWithoutExtension(Environment.ProcessPath).Equals("dotnet", StringComparison.OrdinalIgnoreCase))
                Environment.SetEnvironmentVariable("DOTNET_HOST_PATH", Environment.ProcessPath);
            var dir = Path.GetDirectoryName(Path.GetFullPath(entry));
            var inst = MSBuildLocator.QueryVisualStudioInstances(new VisualStudioInstanceQueryOptions
            {
                DiscoveryTypes = DiscoveryType.DotNetSdk,
                WorkingDirectory = dir,
            }).FirstOrDefault();
            if (inst == null) throw new InvalidOperationException("no .NET SDK found for " + dir);
            MSBuildLocator.RegisterInstance(inst);
        }

        public static LoadResult Load(LoadOptions o) => MsBuild.Load(o);

        /// <summary>The projects of a solution file, in file order: (absolute path, configuration, platform, included).
        /// A .slnx the SDK's parser cannot read is read here: its `Project Path` elements.</summary>
        internal static List<(string path, bool msbuild, string reason)> SlnxProjects(string slnx)
        {
            var dir = Path.GetDirectoryName(slnx);
            var list = new List<(string, bool, string)>();
            foreach (var p in XDocument.Load(slnx).Descendants().Where(e => e.Name.LocalName == "Project"))
            {
                var rel = (string)p.Attribute("Path");
                if (string.IsNullOrEmpty(rel)) continue;
                list.Add((Path.GetFullPath(Path.Combine(dir, rel.Replace('\\', Path.DirectorySeparatorChar))), true, null));
            }
            return list;
        }

        /// <summary>What a restore resolved for a project: each library of obj/project.assets.json as its type
        /// (`package`, `project`) and `Name/Version`, in name order (NM-26).</summary>
        internal static List<(string type, string lib)> AssetsLibraries(string assetsFile)
        {
            var libs = new List<(string, string)>();
            if (string.IsNullOrEmpty(assetsFile) || !System.IO.File.Exists(assetsFile)) return libs;
            using var doc = JsonDocument.Parse(System.IO.File.ReadAllText(assetsFile));
            if (!doc.RootElement.TryGetProperty("libraries", out var all)) return libs;
            foreach (var l in all.EnumerateObject())
            {
                var type = l.Value.TryGetProperty("type", out var ty) ? ty.GetString() ?? "" : "";
                libs.Add((type, l.Name));
            }
            libs.Sort((a, b) => string.CompareOrdinal(a.Item2, b.Item2));
            return libs;
        }

        /// <summary>The packages' compile assemblies of a target in obj/project.assets.json: for a project whose
        /// design-time build did not resolve them.</summary>
        internal static List<string> AssetsCompileRefs(string assetsFile, string tfm)
        {
            var refs = new List<string>();
            if (!System.IO.File.Exists(assetsFile)) return refs;
            using var doc = JsonDocument.Parse(System.IO.File.ReadAllText(assetsFile));
            var root = doc.RootElement;
            var folders = root.TryGetProperty("packageFolders", out var pf) ? pf.EnumerateObject().Select(x => x.Name).ToList() : new List<string>();
            if (!root.TryGetProperty("targets", out var targets) || !root.TryGetProperty("libraries", out var libs)) return refs;
            JsonElement target = default;
            bool found = false;
            foreach (var t in targets.EnumerateObject())
            {
                // a target is named by its framework (`net10.0`, or `.NETCoreApp,Version=v10.0`), with `/rid` for a runtime
                if (t.Name.Contains('/')) continue;
                if (!found || string.Equals(t.Name, tfm, StringComparison.OrdinalIgnoreCase)) { target = t.Value; found = true; }
            }
            if (!found) return refs;
            foreach (var lib in target.EnumerateObject())
            {
                if (!lib.Value.TryGetProperty("type", out var ty) || ty.GetString() != "package") continue;
                if (!lib.Value.TryGetProperty("compile", out var compile)) continue;
                var libPath = libs.TryGetProperty(lib.Name, out var le) && le.TryGetProperty("path", out var lp) ? lp.GetString() : lib.Name.ToLowerInvariant();
                foreach (var c in compile.EnumerateObject())
                {
                    if (c.Name.EndsWith("/_._", StringComparison.Ordinal)) continue;
                    foreach (var f in folders)
                    {
                        var full = Path.Combine(f, libPath.Replace('/', Path.DirectorySeparatorChar), c.Name.Replace('/', Path.DirectorySeparatorChar));
                        if (System.IO.File.Exists(full)) { refs.Add(full); break; }
                    }
                }
            }
            return refs;
        }

        /// <summary>Orders projects by dependency depth (a project after every project it references), then by name.</summary>
        internal static List<LoadedProject> Order(List<LoadedProject> ps)
        {
            var byFile = ps.GroupBy(p => p.File, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.ToList(), StringComparer.OrdinalIgnoreCase);
            var depth = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            int Depth(string f, HashSet<string> seen)
            {
                if (depth.TryGetValue(f, out var d)) return d;
                if (!seen.Add(f) || !byFile.ContainsKey(f)) return 0;
                var refs = byFile[f].SelectMany(p => p.ProjectRefs).Where(byFile.ContainsKey).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
                var v = refs.Count == 0 ? 0 : 1 + refs.Max(r => Depth(r, seen));
                seen.Remove(f);
                depth[f] = v;
                return v;
            }
            return ps.OrderBy(p => Depth(p.File, new HashSet<string>(StringComparer.OrdinalIgnoreCase)))
                     .ThenBy(p => p.Name, StringComparer.Ordinal).ToList();
        }
    }

    /// <summary>Collects the errors MSBuild reports, by project file.</summary>
    internal sealed class ErrorLogger : ILogger
    {
        public readonly List<(string project, string code, string message)> Errors = new List<(string, string, string)>();
        public LoggerVerbosity Verbosity { get; set; } = LoggerVerbosity.Quiet;
        public string Parameters { get; set; }
        public void Initialize(IEventSource eventSource)
        {
            eventSource.ErrorRaised += (s, e) =>
            {
                Errors.Add((e.ProjectFile ?? "", e.Code ?? "", e.Message ?? ""));
                Console.Error.WriteLine("msbuild: " + (e.File ?? "") + "(" + e.LineNumber + "): error " + e.Code + ": " + e.Message);
            };
        }
        public void Shutdown() { }
        public List<(string code, string message)> For(string projectFile) =>
            Errors.Where(e => string.Equals(e.project, projectFile, StringComparison.OrdinalIgnoreCase)).Select(e => (e.code, e.message)).ToList();
    }

    // The SDK's NuGet does not restore packages.config, so the exporter does what nuget.exe does: each listed package
    // is unpacked from a local source into the solution's packages folder, where the project's HintPaths point.
    internal static class PackagesConfig
    {
        public static void Restore(string project, string packagesDir, IReadOnlyDictionary<string, string> props, ErrorLogger log)
        {
            var config = Path.Combine(Path.GetDirectoryName(project), "packages.config");
            if (!System.IO.File.Exists(config)) return;
            var sources = Sources(Path.GetDirectoryName(project), props);
            foreach (var pkg in XDocument.Load(config).Root.Elements("package"))
            {
                var id = (string)pkg.Attribute("id");
                var version = (string)pkg.Attribute("version");
                if (id == null || version == null) continue;
                var target = Path.Combine(packagesDir, id + "." + version);
                if (Directory.Exists(target)) continue;
                var nupkg = sources.Select(src => Find(src, id, version)).FirstOrDefault(f => f != null);
                if (nupkg == null)
                {
                    log.Errors.Add((project, "NU1101", "Unable to find package " + id + " " + version + " for packages.config."));
                    continue;
                }
                var tmp = target + ".tmp";
                if (Directory.Exists(tmp)) Directory.Delete(tmp, true);
                using (var zip = ZipFile.OpenRead(nupkg))
                    foreach (var e in zip.Entries)
                    {
                        var name = Uri.UnescapeDataString(e.FullName);
                        if (name.EndsWith("/") || name.StartsWith("_rels/") || name.StartsWith("package/") || name == "[Content_Types].xml") continue;
                        var dest = Path.GetFullPath(Path.Combine(tmp, name));
                        if (!dest.StartsWith(Path.GetFullPath(tmp) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) continue;
                        Directory.CreateDirectory(Path.GetDirectoryName(dest));
                        e.ExtractToFile(dest, true);
                    }
                System.IO.File.Copy(nupkg, Path.Combine(tmp, id + "." + version + ".nupkg"), true);
                Directory.Move(tmp, target);
            }
        }

        // RestoreSources, the global packages folder, then the local folders the nuget.config files above name
        private static List<string> Sources(string dir, IReadOnlyDictionary<string, string> props)
        {
            var list = new List<string>();
            var rs = props.TryGetValue("RestoreSources", out var v) ? v : Environment.GetEnvironmentVariable("RestoreSources");
            if (!string.IsNullOrEmpty(rs)) list.AddRange(rs.Split(';', StringSplitOptions.RemoveEmptyEntries));
            list.Add(Environment.GetEnvironmentVariable("NUGET_PACKAGES") is { Length: > 0 } g ? g
                : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".nuget", "packages"));
            // a sandbox may deny listing the folders above the work tree
            for (var d = new DirectoryInfo(dir); d != null; d = d.Parent)
                foreach (var f in new[] { "nuget.config", "NuGet.Config", "NuGet.config" }.Select(n => new FileInfo(Path.Combine(d.FullName, n)))
                             .Where(f => f.Exists).GroupBy(f => f.FullName, StringComparer.OrdinalIgnoreCase).Select(g => g.First()))
                    try
                    {
                        foreach (var add in XDocument.Load(f.FullName).Descendants("packageSources").Elements("add"))
                        {
                            var val = Environment.ExpandEnvironmentVariables((string)add.Attribute("value") ?? "");
                            if (val.Length == 0 || val.Contains("://")) continue;
                            list.Add(Path.GetFullPath(Path.Combine(f.DirectoryName, val)));
                        }
                    }
                    catch (Exception e) when (e is System.Xml.XmlException || e is IOException || e is UnauthorizedAccessException) { }
            return list.Where(Directory.Exists).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        }

        private static string Find(string source, string id, string version)
        {
            var flat = Path.Combine(source, id + "." + version + ".nupkg");
            if (System.IO.File.Exists(flat)) return flat;
            var lower = id.ToLowerInvariant();
            var tree = Path.Combine(source, lower, version.ToLowerInvariant(), lower + "." + version.ToLowerInvariant() + ".nupkg");
            return System.IO.File.Exists(tree) ? tree : null;
        }
    }

    internal static class MsBuild
    {
        private static readonly string[] StaleCodes = { "NETSDK1004", "NETSDK1005", "NETSDK1047", "NU1105" };

        public static LoadResult Load(LoadOptions o)
        {
            var entry = Path.GetFullPath(o.Entry);
            var ext = Path.GetExtension(entry).ToLowerInvariant();
            var res = new LoadResult { Entry = entry, EntryKind = ext.TrimStart('.'), Configuration = o.Configuration };
            var gp = new Dictionary<string, string>(o.Properties, StringComparer.OrdinalIgnoreCase) { ["Configuration"] = o.Configuration };
            var isSln = ext == ".sln" || ext == ".slnx";

            // the projects the entry lists, each with the configuration and platform the solution maps it to
            var listed = new List<(string path, string config, string platform)>();
            if (isSln)
            {
                var dir = Path.GetDirectoryName(entry);
                gp["SolutionDir"] = dir + Path.DirectorySeparatorChar;
                gp["SolutionPath"] = entry;
                gp["SolutionName"] = Path.GetFileNameWithoutExtension(entry);
                gp["SolutionFileName"] = Path.GetFileName(entry);
                gp["SolutionExt"] = ext;
                SolutionFile sln = null;
                try { sln = SolutionFile.Parse(entry); }
                catch (Exception e) when (ext == ".slnx")
                {
                    res.Problems.Add(new LoadProblem { Kind = "solution-parser", Subject = Path.GetFileName(entry), Detail = e.GetType().Name + ": " + e.Message });
                }
                if (sln != null)
                {
                    var solutionConfig = o.Configuration + "|" + sln.GetDefaultPlatformName();
                    foreach (var p in sln.ProjectsInOrder)
                    {
                        if (p.ProjectType == SolutionProjectType.SolutionFolder) continue;
                        if (p.ProjectType != SolutionProjectType.KnownToBeMSBuildFormat)
                        {
                            res.Unloaded.Add((p.AbsolutePath, "not-msbuild", p.ProjectType.ToString()));
                            continue;
                        }
                        string cfg = null, plat = null;
                        if (p.ProjectConfigurations.TryGetValue(solutionConfig, out var pc))
                        {
                            if (!pc.IncludeInBuild) { res.Unloaded.Add((p.AbsolutePath, "not-in-build", solutionConfig)); continue; }
                            cfg = pc.ConfigurationName;
                            plat = pc.PlatformName;
                        }
                        listed.Add((p.AbsolutePath, cfg, plat));
                    }
                }
                else
                {
                    foreach (var (path, _, _) in Loader.SlnxProjects(entry)) listed.Add((path, null, null));
                }
            }
            else listed.Add((entry, null, null));

            var restoreLog = new ErrorLogger();
            var buildLog = new ErrorLogger();
            bool EntryFailed(ErrorLogger log) => log.Errors.Any(e => IsEntry(e.project, entry));
            if (o.Restore)
            {
                // as `msbuild -restore`: a separate run with its own evaluation
                var rp = new Dictionary<string, string>(gp, StringComparer.OrdinalIgnoreCase)
                {
                    ["MSBuildRestoreSessionId"] = "00000000-0000-0000-0000-000000000000",
                    ["ExcludeRestorePackageImports"] = "true",
                    ["MSBuildIsRestoring"] = "true",
                };
                var flags = BuildRequestDataFlags.ClearCachesAfterBuild | BuildRequestDataFlags.SkipNonexistentTargets
                    | BuildRequestDataFlags.IgnoreMissingEmptyAndInvalidImports;
                Run(entry, rp, "Restore", restoreLog, flags);
                // a solution whose own restore failed (a listed project is missing, say) is restored project by project
                if (isSln && EntryFailed(restoreLog))
                    foreach (var (path, _, _) in listed.Where(l => System.IO.File.Exists(l.path)))
                        Run(path, rp, "Restore", restoreLog, flags);
                var packagesDir = Path.Combine(isSln ? Path.GetDirectoryName(entry) : Path.GetDirectoryName(Path.GetDirectoryName(entry)), "packages");
                foreach (var (path, _, _) in listed.Where(l => System.IO.File.Exists(l.path)))
                    PackagesConfig.Restore(path, packagesDir, gp, restoreLog);
            }
            if (o.Build)
            {
                Run(entry, gp, "Build", buildLog, BuildRequestDataFlags.ClearCachesAfterBuild);
                if (isSln && EntryFailed(buildLog))
                    foreach (var (path, cfg, plat) in listed.Where(l => System.IO.File.Exists(l.path)))
                        Run(path, WithConfig(gp, cfg, plat), "Build", buildLog, BuildRequestDataFlags.ClearCachesAfterBuild);
            }
            foreach (var e in restoreLog.Errors.Concat(buildLog.Errors).Where(e => IsEntry(e.project, entry)).Distinct())
                res.Problems.Add(new LoadProblem { Kind = "entry-error", Subject = e.code, Detail = e.message });

            // each listed project, then the projects they reference that the entry does not list
            var queue = new Queue<(string path, string config, string platform)>(listed);
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            while (queue.Count > 0)
            {
                var (path, cfg, plat) = queue.Dequeue();
                if (!seen.Add(path)) continue;
                if (!System.IO.File.Exists(path)) { res.Unloaded.Add((path, "missing-file", "")); continue; }
                foreach (var lp in LoadProject(path, WithConfig(gp, cfg, plat), o, restoreLog, buildLog, res))
                {
                    res.Projects.Add(lp);
                    foreach (var r in lp.ProjectRefs) queue.Enqueue((r, cfg, plat));
                }
            }
            res.Projects = Loader.Order(res.Projects);
            return res;
        }

        private static bool IsEntry(string project, string entry) =>
            string.Equals(project, entry, StringComparison.OrdinalIgnoreCase) || project.EndsWith(".metaproj", StringComparison.OrdinalIgnoreCase);

        private static Dictionary<string, string> WithConfig(Dictionary<string, string> gp, string cfg, string plat)
        {
            var props = new Dictionary<string, string>(gp, StringComparer.OrdinalIgnoreCase);
            if (cfg != null) props["Configuration"] = cfg;
            if (plat != null) props["Platform"] = plat;
            return props;
        }

        private static void Run(string entry, Dictionary<string, string> props, string target, ErrorLogger log, BuildRequestDataFlags flags)
        {
            using var pc = new ProjectCollection(props);
            var bp = new BuildParameters(pc)
            {
                MaxNodeCount = 1,
                EnableNodeReuse = false,
                Loggers = new ILogger[] { log },
                DisableInProcNode = false,
            };
            var req = new BuildRequestData(entry, props, null, new[] { target }, null, flags);
            var r = BuildManager.DefaultBuildManager.Build(bp, req);
            if (r.OverallResult != BuildResultCode.Success && r.Exception != null)
                log.Errors.Add((entry, "exception", r.Exception.GetType().Name + ": " + r.Exception.Message));
        }

        private static IEnumerable<LoadedProject> LoadProject(string path, Dictionary<string, string> props, LoadOptions o,
            ErrorLogger restoreLog, ErrorLogger buildLog, LoadResult res)
        {
            var dtProps = new Dictionary<string, string>(props, StringComparer.OrdinalIgnoreCase)
            {
                ["DesignTimeBuild"] = "true",
                ["SkipCompilerExecution"] = "true",
                ["ProvideCommandLineArgs"] = "true",
                ["BuildProjectReferences"] = "false",
                // makes CoreCompile run although the real build left its outputs up to date
                ["NonExistentFile"] = "__NonExistentSubDir__\\__NonExistentFile__",
            };
            using var pc = new ProjectCollection(dtProps);
            Project proj;
            try { proj = pc.LoadProject(path); }
            catch (Exception e)
            {
                res.Unloaded.Add((path, "evaluation-failed", e.GetType().Name + ": " + e.Message));
                yield break;
            }
            var lang = proj.GetPropertyValue("Language");
            if (!string.Equals(Path.GetExtension(path), ".csproj", StringComparison.OrdinalIgnoreCase) && lang != "C#")
            {
                res.Unloaded.Add((path, "not-csharp", lang));
                yield break;
            }
            var tf = proj.GetPropertyValue("TargetFramework");
            var tfs = proj.GetPropertyValue("TargetFrameworks");
            var inner = new List<string>();
            if (string.IsNullOrEmpty(tf) && !string.IsNullOrEmpty(tfs))
                inner.AddRange(tfs.Split(';').Select(x => x.Trim()).Where(x => x.Length > 0).Distinct());
            else inner.Add(null);
            foreach (var tfm in inner)
            {
                var p = proj;
                if (tfm != null)
                {
                    var ip = new Dictionary<string, string>(dtProps, StringComparer.OrdinalIgnoreCase) { ["TargetFramework"] = tfm };
                    p = pc.LoadProject(path, ip, null);
                }
                yield return DesignTime(p, path, tfm, inner.Count > 1, o, restoreLog, buildLog);
            }
        }

        private static LoadedProject DesignTime(Project p, string path, string tfm, bool multi, LoadOptions o,
            ErrorLogger restoreLog, ErrorLogger buildLog)
        {
            var dir = Path.GetDirectoryName(path);
            var lp = new LoadedProject
            {
                File = path,
                Dir = dir,
                Tfm = p.GetPropertyValue("TargetFramework") is { Length: > 0 } t ? t : p.GetPropertyValue("TargetFrameworkMoniker"),
                Name = Path.GetFileNameWithoutExtension(path) + (multi ? "(" + tfm + ")" : ""),
            };
            var bio = p.GetPropertyValue("BaseIntermediateOutputPath");
            lp.ObjDir = Path.GetFullPath(Path.Combine(dir, string.IsNullOrEmpty(bio) ? "obj" : bio));
            lp.TargetPath = p.GetPropertyValue("TargetPath");
            lp.AssemblyName = p.GetPropertyValue("AssemblyName");
            lp.FrameworkId = p.GetPropertyValue("TargetFrameworkIdentifier");
            foreach (var r in p.GetItems("ProjectReference"))
                lp.ProjectRefs.Add(Path.GetFullPath(Path.Combine(dir, r.EvaluatedInclude)));

            // restore: done, failed, or the assets it should have written are missing
            var assets = p.GetPropertyValue("ProjectAssetsFile");
            lp.Assets = assets ?? "";
            var needsAssets = !string.IsNullOrEmpty(assets)
                && (string.Equals(p.GetPropertyValue("UsingMicrosoftNETSdk"), "true", StringComparison.OrdinalIgnoreCase) || p.GetItems("PackageReference").Any());
            var restoreErrors = restoreLog.For(path);
            var hintMissing = p.GetItems("Reference").Where(r => r.HasMetadata("HintPath"))
                .Select(r => Path.GetFullPath(Path.Combine(dir, r.GetMetadataValue("HintPath")))).Where(h => !System.IO.File.Exists(h)).ToList();
            foreach (var h in hintMissing)
                lp.Problems.Add(new LoadProblem { Kind = "hintpath-missing", Subject = h, Detail = "" });
            if (restoreErrors.Count > 0)
            {
                lp.Restore = "failed";
                lp.Problems.Add(new LoadProblem { Kind = "restore-failed", Subject = restoreErrors[0].code, Detail = restoreErrors[0].message });
            }
            else if (needsAssets && !System.IO.File.Exists(assets)) lp.Restore = "missing";
            else if (hintMissing.Count > 0) lp.Restore = "missing";
            else if (!o.Restore) lp.Restore = "skipped";
            else lp.Restore = needsAssets || System.IO.File.Exists(Path.Combine(dir, "packages.config")) ? "ok" : "not-needed";

            var buildErrors = buildLog.For(path);
            if (o.Build)
            {
                lp.Build = buildErrors.Count == 0 ? "ok" : "failed";
                if (buildErrors.Count > 0)
                    lp.Problems.Add(new LoadProblem { Kind = "build-failed", Subject = buildErrors[0].code, Detail = buildErrors[0].message });
            }

            var log = new ErrorLogger();
            var inst = p.CreateProjectInstance();
            bool ok;
            try { ok = inst.Build(new[] { "Compile" }, new ILogger[] { log }); }
            catch (Exception e)
            {
                ok = false;
                log.Errors.Add((path, "exception", e.GetType().Name + ": " + e.Message));
            }
            lp.CscArgs = inst.GetItems("CscCommandLineArgs").Select(i => i.EvaluatedInclude).ToList();
            if (log.Errors.Any(e => StaleCodes.Contains(e.code))) lp.Restore = "stale";
            if (!ok || lp.CscArgs.Count == 0)
            {
                var first = log.Errors.FirstOrDefault();
                lp.Problems.Add(new LoadProblem { Kind = "design-time-failed", Subject = first.code ?? "", Detail = first.message ?? "" });
                lp.Mode = "evaluation";
                lp.CscArgs = EvaluationArgs(p, dir);
            }
            return lp;
        }

        /// <summary>The compiler command line from the project's evaluation alone: its Compile items, its compiler
        /// properties, the assemblies its references name (HintPath, referenced projects' outputs, the packages'
        /// compile assemblies in obj/project.assets.json) and its Analyzer and AdditionalFiles items.</summary>
        private static List<string> EvaluationArgs(Project p, string dir)
        {
            var args = new List<string>();
            string Prop(string n) => p.GetPropertyValue(n);
            var defines = Prop("DefineConstants");
            if (defines.Length > 0) args.Add("/define:" + defines);
            if (Prop("LangVersion").Length > 0) args.Add("/langversion:" + Prop("LangVersion"));
            if (Prop("Nullable").Length > 0) args.Add("/nullable:" + Prop("Nullable"));
            if (string.Equals(Prop("AllowUnsafeBlocks"), "true", StringComparison.OrdinalIgnoreCase)) args.Add("/unsafe+");
            if (string.Equals(Prop("CheckForOverflowUnderflow"), "true", StringComparison.OrdinalIgnoreCase)) args.Add("/checked+");
            var ot = Prop("OutputType").ToLowerInvariant();
            args.Add("/target:" + (ot == "exe" ? "exe" : ot == "winexe" ? "winexe" : ot == "module" ? "module" : "library"));
            foreach (var r in p.GetItems("Reference"))
                if (r.HasMetadata("HintPath"))
                {
                    var h = Path.GetFullPath(Path.Combine(dir, r.GetMetadataValue("HintPath")));
                    if (System.IO.File.Exists(h)) args.Add("/reference:" + h);
                }
            foreach (var r in p.GetItems("ProjectReference"))
            {
                if (string.Equals(r.GetMetadataValue("ReferenceOutputAssembly"), "false", StringComparison.OrdinalIgnoreCase)) continue;
                try
                {
                    var rp = new Project(Path.GetFullPath(Path.Combine(dir, r.EvaluatedInclude)), p.GlobalProperties, null, p.ProjectCollection);
                    var tp = rp.GetPropertyValue("TargetPath");
                    if (System.IO.File.Exists(tp)) args.Add("/reference:" + tp);
                }
                catch (Exception) { }
            }
            foreach (var a in Loader.AssetsCompileRefs(Prop("ProjectAssetsFile"), Prop("TargetFramework")))
                args.Add("/reference:" + a);
            foreach (var a in p.GetItems("Analyzer"))
                args.Add("/analyzer:" + Path.GetFullPath(Path.Combine(dir, a.EvaluatedInclude)));
            foreach (var a in p.GetItems("AdditionalFiles"))
                args.Add("/additionalfile:" + Path.GetFullPath(Path.Combine(dir, a.EvaluatedInclude)));
            foreach (var c in p.GetItems("Compile"))
                args.Add(Path.GetFullPath(Path.Combine(dir, c.EvaluatedInclude)));
            return args;
        }
    }
}
