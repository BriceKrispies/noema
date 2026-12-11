using System;
using System.Collections.Generic;
using System.Linq;

namespace Semantics
{
    // String members. The ordinal ones state their comparison; the others depend on the culture, which the model takes
    // as a stated fact (the runtime's invariant globalization mode) and the cases state.
    public static class Strings
    {
        public static string Ordinals(string s, string t)
        {
            return $"{s.Contains(t)}|{s.StartsWith(t, StringComparison.Ordinal)}|{s.EndsWith(t, StringComparison.OrdinalIgnoreCase)}|{s.IndexOf(t, StringComparison.Ordinal)}|{s.ToUpperInvariant()}|{s.Replace(t, "_")}|{string.Equals(s, t, StringComparison.OrdinalIgnoreCase)}";
        }

        public static string Cultural(string s, string t)
        {
            return $"{s.StartsWith(t)}|{s.EndsWith(t)}|{s.IndexOf(t)}|{s.ToUpper()}|{s.ToLower()}|{s.StartsWith(t, StringComparison.InvariantCultureIgnoreCase)}";
        }

        public static string Pieces(string s, int i)
        {
            return s.Substring(i) + "/" + s.TrimEnd() + "/" + s.PadLeft(8, '.') + "/" + s.PadRight(6);
        }

        public static string SplitTrim(string s)
        {
            return string.Join("|", s.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries));
        }

        public static string SplitKeep(string s)
        {
            return string.Join("|", s.Split(',', StringSplitOptions.None));
        }

        public static string Sorted(string[] words)
        {
            return string.Join(",", words.OrderBy(w => w));
        }

        public static string MinMax(int a, int b)
        {
            return $"{Math.Min(a, b)},{Math.Max(a, b)},{string.Empty}.";
        }
    }
}
