// The output of the runtime model oracle (NM-32): `nmodel 1`, then one line per row or refusal, sorted, no duplicates.
// Fields are tab-separated and escaped as in a fact file (`\t`, `\n`, `\\`). Shared by the .NET and .NET Framework hosts.
using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;

namespace NoemaModelOracle
{
    public sealed class ModelOut
    {
        private readonly SortedSet<string> _lines = new SortedSet<string>(StringComparer.Ordinal);

        public static string Esc(string s)
        {
            var sb = new StringBuilder();
            foreach (var c in s ?? "")
            {
                if (c == '\t') sb.Append("\\t");
                else if (c == '\n') sb.Append("\\n");
                else if (c == '\\') sb.Append("\\\\");
                else sb.Append(c);
            }
            return sb.ToString();
        }

        /// <summary>A row of a relation of `Noema/Query/Relations.lean` (`orm_*`, `evidence`).</summary>
        public void Row(string rel, params string[] cols) =>
            _lines.Add("row\t" + rel + "\t" + string.Join("\t", cols.Select(Esc)));

        /// <summary>A named refusal: the oracle could not give the subject's mapping, and says why.</summary>
        public void Unknown(string reason, string subject, string hint) =>
            _lines.Add("unknown\t" + Esc(reason) + "\t" + Esc(subject) + "\t" + Esc(OneLine(hint)));

        /// <summary>A line another host already wrote in this format.</summary>
        public void Raw(string line)
        {
            if (line.StartsWith("row\t", StringComparison.Ordinal) || line.StartsWith("unknown\t", StringComparison.Ordinal)) _lines.Add(line);
        }

        public IEnumerable<string> Lines => _lines;

        public string Text()
        {
            var sb = new StringBuilder("nmodel\t1\n");
            foreach (var l in _lines) sb.Append(l).Append('\n');
            return sb.ToString();
        }

        /// <summary>The first line of a message, bounded: refusal hints must not carry paths or stack traces.</summary>
        public static string OneLine(string s)
        {
            s = s ?? "";
            var nl = s.IndexOfAny(new[] { '\r', '\n' });
            if (nl >= 0) s = s.Substring(0, nl);
            // an absolute path names the machine and the run's folder, never the same twice
            s = System.Text.RegularExpressions.Regex.Replace(s, @"(?:[A-Za-z]:|\\\\)[\\/][^'""\s]*", "<path>");
            return s.Length > 240 ? s.Substring(0, 240) : s;
        }
    }

    /// <summary>Symbol ids as the exporter writes them (plugins/csharp/FORMAT.md): a repository type is
    /// `csharp-roslyn:<assembly>:T:<doc id>`, any other `lib:<assembly>:T:<doc id>`.</summary>
    public sealed class Ids
    {
        private readonly HashSet<string> _repo;

        public Ids(IEnumerable<string> repoAssemblies)
        {
            _repo = new HashSet<string>(repoAssemblies, StringComparer.OrdinalIgnoreCase);
        }

        public static string DocId(Type t)
        {
            if (t.IsGenericType && !t.IsGenericTypeDefinition) t = t.GetGenericTypeDefinition();
            return "T:" + (t.FullName ?? t.Name).Replace('+', '.');
        }

        public string Type(Type t)
        {
            var asm = t.Assembly.GetName().Name;
            return (_repo.Contains(asm) ? "csharp-roslyn:" : "lib:") + asm + ":" + DocId(t);
        }

        public string Assembly(string name) => "asm:" + name;
    }
}
