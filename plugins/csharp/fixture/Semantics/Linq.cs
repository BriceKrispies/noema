using System;
using System.Collections.Generic;
using System.Linq;

namespace Semantics
{
    // LINQ to Objects with the runtime's semantics: deferred execution, re-enumeration, stable ordering, grouping order,
    // and the exceptions of the empty and the overflowing.
    public static class Linq
    {
        // The query sees the list as it is when it is enumerated, each time.
        public static string DeferredMutation(List<int> xs, int add)
        {
            int calls = 0;
            var q = xs.Where(x => x > 2).Select(x => { calls++; return x * 2; });
            string before = $"{calls}";
            string first = string.Join(",", q);
            xs.Add(add);
            string second = string.Join(",", q);
            xs[0] = 7;
            string third = string.Join(",", q);
            return $"{before}|{first}|{second}|{third}|{calls}";
        }

        // The delegates of a pipeline run per item, interleaved with the consumer's body.
        public static string DeferredLog(int n)
        {
            var log = new List<string>();
            var q = Enumerable.Range(1, n)
                .Where(x => { log.Add($"w{x}"); return x % 2 == 1; })
                .Select(x => { log.Add($"s{x}"); return x * x; });
            foreach (var v in q)
            {
                log.Add($"b{v}");
            }
            return string.Join(",", log);
        }

        // Nothing runs until the query is enumerated; each enumeration runs the delegates again.
        public static string ReenumerateCalls(List<int> xs)
        {
            int calls = 0;
            var q = xs.Select(x => { calls = calls + 1; return x; });
            int a = calls;
            var l1 = q.ToList();
            int b = calls;
            var l2 = q.ToList();
            return $"{a},{b},{calls},{l1.Count},{l2.Count}";
        }

        // A list changed while it is being enumerated: the next step throws.
        public static int MutateWhileEnumerating(List<int> xs)
        {
            int sum = 0;
            foreach (int x in xs)
            {
                sum = sum + x;
                if (x == 1)
                {
                    xs.Add(100);
                }
            }
            return sum;
        }

        public static int MutateUnderSelect(List<int> xs)
        {
            int sum = 0;
            foreach (int y in xs.Select(x => x + 1))
            {
                sum = sum + y;
                xs.Add(y);
            }
            return sum;
        }

        // The count the runtime knows without enumerating, and the count it has to enumerate for.
        public static string AnyCount(List<int> xs)
        {
            int calls = 0;
            bool a = xs.Select(x => { calls = calls + 1; return x; }).Any();
            int afterAny = calls;
            int c = xs.Select(x => { calls = calls + 1; return x; }).Count();
            int afterCount = calls;
            bool w = xs.Where(x => { calls = calls + 1; return x > 1; }).Select(x => x).Any();
            return $"{a},{afterAny},{c},{afterCount},{w},{calls}";
        }

        public static string AnyCountOrdered(List<int> xs)
        {
            int calls = 0;
            bool a = xs.OrderBy(x => { calls = calls + 1; return x; }).Any();
            int afterAny = calls;
            int c = xs.OrderBy(x => { calls = calls + 1; return x; }).Count();
            int afterCount = calls;
            int f = xs.OrderBy(x => { calls = calls + 1; return -x; }).First();
            return $"{a},{afterAny},{c},{afterCount},{f},{calls}";
        }

        // OrderBy is stable: equal keys keep the order of the source.
        public static string OrderTies(string[] words)
        {
            return string.Join(",", words.OrderBy(w => w.Length));
        }

        public static string OrderDesc(string[] words)
        {
            return string.Join(",", words.OrderByDescending(w => w.Length));
        }

        public static string OrderThen(string[] words)
        {
            return string.Join(",", words.OrderBy(w => w.Length).ThenByDescending(w => w));
        }

        // The key delegates run once per item, level after level, before the first item comes out.
        public static string KeyCalls(List<int> xs)
        {
            int calls = 0;
            var q = xs.OrderBy(x => { calls = calls + 1; return -x; }).ThenBy(x => { calls = calls + 100; return x; });
            var l = q.ToList();
            return $"{calls}:{string.Join(",", l)}";
        }

        // Groups come out in the order of their first item; the items in the order of the source.
        public static string GroupOrder(string[] words)
        {
            var parts = words.GroupBy(w => w.Length).Select(g => $"{g.Key}:{string.Join("+", g)}");
            return string.Join(";", parts);
        }

        public static string GroupElements(string[] words)
        {
            var q = words.GroupBy(w => w.Length, w => w.ToUpperInvariant());
            return string.Join(";", q.Select(g => $"{g.Key}={g.Count()}"));
        }

        public static string SelectManyOrder(List<int> xs)
        {
            var log = new List<string>();
            var q = xs.SelectMany(x => { log.Add($"c{x}"); return new[] { x, x * 10 }; }).Select(y => { log.Add($"r{y}"); return y; });
            var l = q.ToList();
            return string.Join(",", log) + "|" + string.Join(",", l);
        }

        // The exceptions of the empty sequence and of the overflow.
        public static int EmptyFirst(List<int> xs)
        {
            return xs.Where(x => x > 100).First();
        }

        public static int FirstOrDef(List<int> xs)
        {
            return xs.Where(x => x > 100).FirstOrDefault();
        }

        public static int EmptyMax(List<int> xs)
        {
            return xs.Where(x => x > 100).Max();
        }

        public static int SumInts(List<int> xs)
        {
            return xs.Sum();
        }

        public static long SumSelect(List<int> xs)
        {
            return xs.Sum(x => (long)x * 3000000000);
        }

        public static string AllAny(List<int> xs)
        {
            return $"{xs.All(x => x > 0)},{xs.Any(x => x > 5)},{xs.Count(x => x % 2 == 0)},{xs.Contains(3)}";
        }

        // ToDictionary: a duplicate key throws; the entries keep the order of the source.
        public static string DictDup(string[] words)
        {
            var d = words.ToDictionary(w => w.Length);
            return $"{d.Count}";
        }

        public static string DictLookup(string[] words, int key)
        {
            var d = words.ToDictionary(w => w.Length, w => w);
            return d[key];
        }

        public static string DictTry(string[] words, int key)
        {
            var d = words.ToDictionary(w => w.Length, w => w);
            string v;
            bool ok = d.TryGetValue(key, out v);
            return $"{ok}:{v}";
        }

        public static string DictOrder(string[] words)
        {
            var d = words.ToDictionary(w => w, w => w.Length);
            return string.Join(",", d.Select(kv => $"{kv.Key}={kv.Value}")) + "|" + string.Join(",", d.Keys) + "|" + string.Join(",", d.Values);
        }

        public static int DictMutate(string[] words)
        {
            var d = words.ToDictionary(w => w, w => w.Length);
            int n = 0;
            foreach (var kv in d)
            {
                n = n + kv.Value;
                d[kv.Key + "!"] = 0;
            }
            return n;
        }
    }
}
