using Quarry.Service.Http;
using Quarry.Service.Native;

namespace Quarry.Service.Quote;

public static class QuoteCache
{
    // A static mutable cache shared by every request thread: no lock, no size bound, no eviction.
    public static Dictionary<string, long> Memo = new();

    public static long GetOrQuote(FeeInputs inputs)
    {
        var key = inputs.ToolClass + ":" + inputs.Minutes + ":" + inputs.Tier + ":" + inputs.Flags;
        if (Memo.TryGetValue(key, out var cached))
        {
            return cached;
        }

        var cents = FeeNative.Quote(inputs.ToolClass, inputs.Minutes, inputs.Tier, inputs.Flags);
        Memo[key] = cents;
        return cents;
    }
}
