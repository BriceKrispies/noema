using System;
using System.Collections.Generic;
using System.Linq;

namespace Semantics
{
    // Delegates and lambdas as values, and what a closure captures (ECMA-334 12.19.6, 12.8.4 and the foreach of C# 5).
    public static class Closures
    {
        // A captured local is one variable, shared by the body and every lambda that names it.
        public static int SharedCounter(int n)
        {
            int count = 0;
            Func<int> next = () => { count = count + 1; return count; };
            Action bump = () => { count = count + 10; };
            int last = 0;
            for (int i = 0; i < n; i++)
            {
                last = next();
                bump();
            }
            return count * 1000 + last;
        }

        // C# 5: a foreach variable is a new variable for each item.
        public static string ForeachCapture(List<int> xs)
        {
            var fs = new List<Func<int>>();
            foreach (int x in xs)
            {
                fs.Add(() => x * 10);
            }
            return string.Join(",", fs.Select(f => f()));
        }

        // A for-loop variable is one variable for the whole loop: every closure sees its final value.
        public static string ForCapture(int n)
        {
            var fs = new List<Func<int>>();
            for (int i = 0; i < n; i++)
            {
                fs.Add(() => i);
            }
            return string.Join(",", fs.Select(f => f()));
        }

        // A local declared inside the loop body is new for each iteration.
        public static string ForFreshCopy(int n)
        {
            var fs = new List<Func<int>>();
            for (int i = 0; i < n; i++)
            {
                int j = i;
                fs.Add(() => j + 100);
            }
            return string.Join(",", fs.Select(f => f()));
        }

        // A closure outlives the call that made it, and keeps the parameter it captured.
        public static string MakeAdders(int k, int a, int b)
        {
            Func<int, int> add = MakeAdder(k);
            return $"{add(a)},{add(b)}";
        }

        static Func<int, int> MakeAdder(int k)
        {
            return x => x + k;
        }

        // A lambda and a method group given to a translated member.
        public static int UsesDelegate(int x)
        {
            return Twice(y => y + x, 3) * 100 + Twice(Inc, x);
        }

        static int Twice(Func<int, int> f, int v)
        {
            return f(f(v));
        }

        static int Inc(int v)
        {
            return v + 1;
        }

        // A method group of a library method.
        public static int LibraryMethodGroup(string[] words)
        {
            return words.Count(string.IsNullOrEmpty);
        }

        // Arithmetic in a lambda wraps like the unchecked arithmetic of the compiler's default.
        public static string Wrapping(int a, int b)
        {
            Func<int, int, int> mul = (x, y) => x * y;
            Func<int, int> neg = x => -x;
            return $"{mul(a, b)},{neg(a)},{a + b},{a - b}";
        }
    }
}
