using System.Linq.Expressions;
using System.Reflection;
using Microsoft.AspNetCore.Http;

namespace Quarry.Service.Reports;

// Builds a predicate at runtime from ?field=<property>&min=<n>, then compiles it.
public static class UtilizationFilter
{
    public static Func<UtilizationRow, bool>? FromQuery(IQueryCollection query)
    {
        var field = query["field"].ToString();
        if (field.Length == 0 || !long.TryParse(query["min"].ToString(), out var threshold))
        {
            return null;
        }

        var property = typeof(UtilizationRow).GetProperty(
            field, BindingFlags.Public | BindingFlags.Instance | BindingFlags.IgnoreCase);
        if (property is null || property.PropertyType != typeof(long))
        {
            return null;
        }

        var row = Expression.Parameter(typeof(UtilizationRow), "row");
        var body = Expression.GreaterThanOrEqual(Expression.Property(row, property), Expression.Constant(threshold));
        var lambda = Expression.Lambda<Func<UtilizationRow, bool>>(body, row);
        return lambda.Compile();
    }
}
