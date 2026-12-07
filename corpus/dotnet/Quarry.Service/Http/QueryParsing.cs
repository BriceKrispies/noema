using System.Globalization;
using Microsoft.AspNetCore.Http;

namespace Quarry.Service.Http;

public readonly record struct FeeInputs(uint ToolClass, uint Minutes, uint Tier, uint Flags);

public static class QueryParsing
{
    private static readonly string[] FeeFields = ["class", "minutes", "tier", "flags"];

    public static bool TryFeeInputs(IQueryCollection query, out FeeInputs inputs, out string? error)
    {
        var values = new uint[FeeFields.Length];
        for (var i = 0; i < FeeFields.Length; i++)
        {
            var raw = query[FeeFields[i]].ToString();
            if (!uint.TryParse(raw, NumberStyles.None, CultureInfo.InvariantCulture, out values[i]))
            {
                inputs = default;
                error = FeeFields[i] + " must be an unsigned integer";
                return false;
            }
        }

        inputs = new FeeInputs(values[0], values[1], values[2], values[3]);
        error = null;
        return true;
    }

    public static string Shape(string[] names) => names switch
    {
        [] => "none",
        [var only] => only,
        [var first, .., var last] => first + ".." + last,
    };
}
