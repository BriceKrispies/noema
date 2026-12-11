using System;
using System.Collections.Generic;
using System.Linq;

namespace Semantics
{
    // The set operators, Last, ElementAt and Join of LINQ to Objects, with the runtime's order and laziness.
    public static class Sets
    {
        public static string UnionOrder(List<int> a, List<int> b)
        {
            return string.Join(",", a.Union(b));
        }

        public static string IntersectOrder(List<int> a, List<int> b)
        {
            return string.Join(",", a.Intersect(b));
        }

        public static string ExceptOrder(List<int> a, List<int> b)
        {
            return string.Join(",", a.Except(b));
        }

        public static string DistinctWords(List<string> xs)
        {
            return string.Join(",", xs.Distinct());
        }

        public static string ConcatAll(List<int> a, List<int> b)
        {
            return string.Join(",", a.Concat(b));
        }

        // The sequences are read when the result is enumerated, the second one once, before the first yields.
        public static string DeferredSets(List<int> a, List<int> b)
        {
            var log = new List<string>();
            var qa = a.Select(x => { log.Add($"a{x}"); return x; });
            var qb = b.Select(x => { log.Add($"b{x}"); return x; });
            var q = qa.Intersect(qb);
            string before = string.Join(",", log);
            string items = string.Join(",", q);
            return $"{before}|{items}|{string.Join(",", log)}";
        }

        public static string UnionLog(List<int> a, List<int> b)
        {
            var log = new List<string>();
            var q = a.Select(x => { log.Add($"a{x}"); return x; }).Union(b.Select(x => { log.Add($"b{x}"); return x; }));
            foreach (var v in q)
            {
                log.Add($"v{v}");
                if (v > 5) break;
            }
            return string.Join(",", log);
        }

        public static string JoinPairs(List<int> a, List<int> b)
        {
            return string.Join(",", a.Join(b, x => x % 3, y => y % 3, (x, y) => x * 10 + y));
        }

        public static string JoinQuery(List<int> a, List<int> b)
        {
            var q = from x in a join y in b on x equals y select x;
            return string.Join(",", q);
        }

        public static string JoinNames(List<string> a, List<string> b)
        {
            return string.Join(",", a.Join(b, x => x.Length, y => y.Length, (x, y) => x + y));
        }

        public static int LastItem(List<int> xs)
        {
            return xs.Last();
        }

        public static int LastOrDef(List<int> xs)
        {
            return xs.LastOrDefault();
        }

        public static string LastAfterSelect(List<int> xs)
        {
            int calls = 0;
            var q = xs.Select(x => { calls++; return x * 2; });
            int last = q.Last();
            return $"{last},{calls}";
        }

        public static string ElementAfterSelect(List<int> xs, int i)
        {
            int calls = 0;
            var q = xs.Select(x => { calls++; return x * 2; });
            int e = q.ElementAt(i);
            return $"{e},{calls}";
        }

        public static int ElementAtOf(List<int> xs, int i)
        {
            return xs.ElementAt(i);
        }
    }
}
