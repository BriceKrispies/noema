using System;
using System.Collections.Generic;
using System.Linq;

namespace Semantics
{
    // try/catch/finally, is-patterns and typeof, and the anonymous types of a query's let and dependent from.
    public static class Control
    {
        public static string ParseOrDefault(string s)
        {
            try
            {
                return (int.Parse(s) + 1).ToString();
            }
            catch (FormatException)
            {
                return "format";
            }
            catch (OverflowException)
            {
                return "overflow";
            }
        }

        public static string Chain(string s, int i)
        {
            try
            {
                return s[i].ToString();
            }
            catch (ArgumentException)
            {
                return "argument";
            }
            catch (SystemException e)
            {
                return "system:" + e.GetType().Name;
            }
        }

        public static string Finally(List<int> log, int n)
        {
            try
            {
                if (n > 2) throw new InvalidOperationException("big");
                log.Add(n);
                return "ok";
            }
            catch (InvalidOperationException e)
            {
                log.Add(-n);
                return e.GetType().Name;
            }
            finally
            {
                log.Add(100);
            }
        }

        public static string Rethrow(int n)
        {
            try
            {
                try
                {
                    if (n == 0) throw new ArgumentException("zero");
                    return "fine";
                }
                catch (ArgumentException)
                {
                    throw;
                }
            }
            catch (Exception e)
            {
                return e.GetType().Name;
            }
        }

        public static string NoCatchMatch(int n)
        {
            try
            {
                try
                {
                    if (n == 0) throw new FormatException();
                    return "fine";
                }
                catch (ArgumentException)
                {
                    return "inner";
                }
            }
            catch (FormatException)
            {
                return "outer";
            }
        }

        public static string IsString(string s)
        {
            if (s is string t && t.Length > 1) return "long:" + t;
            if (s is null) return "null";
            return "short";
        }

        public static string Ranges(int n)
        {
            return n switch
            {
                < 0 => "neg",
                0 => "zero",
                > 0 and < 10 => "small",
                _ => "big"
            };
        }

        public static string NotNull(string s)
        {
            return s is not null ? "some" : "none";
        }

        public static string CharClass(char c)
        {
            return c is >= 'a' and <= 'z' ? "lower" : c is >= 'A' and <= 'Z' ? "upper" : "other";
        }

        public static string TypeNames()
        {
            return typeof(string).FullName + "," + typeof(int).FullName;
        }

        public static string LetAnonymous(List<int> xs)
        {
            var q = from x in xs let sq = x * x where sq > 4 select new { x, sq };
            return string.Join(",", q.Select(a => $"{a.x}:{a.sq}"));
        }

        public static string DependentFrom(List<int> xs, List<int> ys)
        {
            var q = from x in xs from y in ys where x < y select new { A = x, B = y };
            return string.Join(",", q.Select(p => $"{p.A}-{p.B}"));
        }

        public static string AnonymousGroup(List<string> xs)
        {
            var q = xs.Select(w => new { w, n = w.Length }).GroupBy(p => p.n);
            return string.Join(";", q.Select(g => g.Key + "=" + string.Join(",", g.Select(p => p.w))));
        }

        public static string ConditionalAccess(string s)
        {
            return s?.ToUpperInvariant() ?? "none";
        }
    }
}
