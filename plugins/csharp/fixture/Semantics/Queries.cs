using System;
using System.Collections.Generic;
using System.Linq;

namespace Semantics
{
    // Query syntax, which the spec lowers to the method calls of ECMA-334 12.20.3 (the compiler's own lowering is bound).
    public static class Queries
    {
        public static string QueryWhereOrder(string[] words)
        {
            var q = from w in words
                    where w.Length > 2
                    orderby w.Length descending, w
                    select w.ToUpperInvariant();
            return string.Join(",", q);
        }

        public static string QueryLet(string[] words)
        {
            var q = from w in words
                    let n = w.Length
                    where n > 3
                    select $"{w}{n}";
            return string.Join(",", q);
        }

        public static string QueryManyFrom(List<int> xs, List<int> ys)
        {
            var q = from a in xs
                    from b in ys
                    where a < b
                    select a * 10 + b;
            return string.Join(",", q);
        }

        public static string QueryGroup(string[] words)
        {
            var q = from w in words
                    group w by w.Length into g
                    orderby g.Key
                    select $"{g.Key}x{g.Count()}";
            return string.Join(",", q);
        }

        // The query runs when it is enumerated, and again for each enumeration.
        public static string QueryDeferred(List<int> xs)
        {
            var log = new List<string>();
            var q = from x in xs where x % 2 == 0 select Note(log, x);
            string a = string.Join(",", q);
            string b = string.Join(",", q);
            return $"{a}|{b}|{log.Count}";
        }

        static int Note(List<string> log, int x)
        {
            log.Add($"n{x}");
            return x;
        }
    }
}
