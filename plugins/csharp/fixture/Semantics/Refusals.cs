using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace Semantics
{
    // Members the translation refuses, by name (the negative fixture). Their expected refusals are in
    // plugins/csharp/agreement/Semantics.refusals.txt.
    public class Refusals
    {
        int step = 3;

        public static int LastItem(List<int> xs)
        {
            return xs.Last();
        }

        public static string JoinQuery(List<int> a, List<int> b)
        {
            var q = from x in a join y in b on x equals y select x;
            return string.Join(",", q);
        }

        public static string DoubleKey(List<double> xs)
        {
            return string.Join(",", xs.OrderBy(x => x));
        }

        public static int AsyncLambda()
        {
            Func<Task<int>> f = async () => 1;
            return f().Result;
        }

        public IEnumerable<int> InstanceCapture(List<int> xs)
        {
            return xs.Select(x => x + step);
        }

        public static string IndexedSelect(List<int> xs)
        {
            return string.Join(",", xs.Select((x, i) => x * i));
        }

        public static string TakeSkip(List<int> xs)
        {
            return string.Join(",", xs.Skip(1).Take(2));
        }
    }
}
