// Reference for the .sln decoder (WG-6552): Microsoft's own solution parser, Microsoft.Build.Construction.SolutionFile
// of the pinned SDK (MSBuild.dll, loaded by reflection from the staged SDK tree; no package is restored).
//
// It prints the model that plugins/data/DataFormats/Sln.lean decodes, in the canonical value dump (one line per node,
// PATH|KIND[PAYLOAD], keys as hex of their UTF-8 text), so the two outputs compare byte for byte.
//
// Captured through the sandboxed toolchain (scripts/toolchain-dotnet.sh, then tool.run of tool.dotnet-run with
// inputs src/app.csproj, src/NuGet.config, src/Program.cs and src/<solution> as hex); the captured lines are the ones
// beginning with "|" or "/" (the build's own output is not part of the dump).
using System;
using System.Collections;
using System.IO;
using System.Reflection;
using System.Text;

static class P
{
    static readonly StringBuilder Out = new StringBuilder();

    static void Main()
    {
        string root = Environment.GetEnvironmentVariable("DOTNET_ROOT") ?? "";
        string sdk = Path.Combine(root, "sdk", "10.0.204");
        AppDomain.CurrentDomain.AssemblyResolve += (s, e) =>
        {
            string p = Path.Combine(sdk, new AssemblyName(e.Name).Name + ".dll");
            return File.Exists(p) ? Assembly.LoadFrom(p) : null;
        };
        Assembly asm = Assembly.LoadFrom(Path.Combine(sdk, "Microsoft.Build.dll"));
        Type sf = asm.GetType("Microsoft.Build.Construction.SolutionFile", true);
        MethodInfo parse = sf.GetMethod("Parse", BindingFlags.Public | BindingFlags.Static);
        // the solution is an input beside app.csproj: the program runs from src/bin/Debug/net10.0
        string path = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "Quarry.sln"));
        object model = parse.Invoke(null, new object[] { path });

        var projects = new ArrayList();
        foreach (object p in (IEnumerable)sf.GetProperty("ProjectsInOrder").GetValue(model))
        {
            Type t = p.GetType();
            var obj = new ArrayList();
            obj.Add(Pair("name", Get(t, p, "ProjectName")));
            obj.Add(Pair("path", Get(t, p, "RelativePath")));
            obj.Add(Pair("guid", Get(t, p, "ProjectGuid")));
            obj.Add(Pair("type", Get(t, p, "ProjectType")));
            obj.Add(Pair("parent", Get(t, p, "ParentProjectGuid")));
            projects.Add(obj);
        }
        var cfgs = new ArrayList();
        foreach (object c in (IEnumerable)sf.GetProperty("SolutionConfigurations").GetValue(model))
        {
            Type t = c.GetType();
            var obj = new ArrayList();
            obj.Add(Pair("full", Get(t, c, "FullName")));
            obj.Add(Pair("config", Get(t, c, "ConfigurationName")));
            obj.Add(Pair("platform", Get(t, c, "PlatformName")));
            cfgs.Add(obj);
        }
        var top = new ArrayList();
        top.Add(Pair("projects", projects));
        top.Add(Pair("configurations", cfgs));
        Emit("", top);

        var stdout = Console.OpenStandardOutput();
        byte[] bytes = new UTF8Encoding(false).GetBytes(Out.ToString());
        stdout.Write(bytes, 0, bytes.Length);
        stdout.Flush();
    }

    // a pair is a two-element ArrayList: key (string) and value (string, ArrayList of pairs, or ArrayList of objects)
    static ArrayList Pair(string k, object v) { var a = new ArrayList(); a.Add(k); a.Add(v); return a; }

    static string Get(Type t, object o, string name)
    {
        object v = t.GetProperty(name, BindingFlags.Public | BindingFlags.Instance)?.GetValue(o);
        return v == null ? null : v.ToString();
    }

    static string Hex(string s)
    {
        var sb = new StringBuilder();
        foreach (byte b in Encoding.UTF8.GetBytes(s)) sb.Append(b.ToString("x2"));
        return sb.ToString();
    }

    // Walks a value as the dump does: an object is a list of pairs, an array a list of values, a string a string,
    // null is null. Objects are the ArrayLists whose first element is a key pair (see Pair).
    static void Emit(string path, object v)
    {
        if (v == null) { Out.Append(path).Append("|n\n"); return; }
        if (v is string s) { Out.Append(path).Append("|s").Append(Hex(s)).Append('\n'); return; }
        var list = (ArrayList)v;
        if (list.Count == 2 && list[0] is string)
        {
            // a bare pair is never a value on its own in this model; it is only reached inside an object
            throw new InvalidOperationException("unexpected pair");
        }
        bool isObject = list.Count > 0 && list[0] is ArrayList first && first.Count == 2 && first[0] is string;
        if (isObject)
        {
            Out.Append(path).Append("|o\n");
            foreach (ArrayList pr in list)
                Emit(path + "/k" + Hex((string)pr[0]), pr[1]);
        }
        else
        {
            Out.Append(path).Append("|a\n");
            for (int i = 0; i < list.Count; i++) Emit(path + "/i" + i, list[i]);
        }
    }
}
