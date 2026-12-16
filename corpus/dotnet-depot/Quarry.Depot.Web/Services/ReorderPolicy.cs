using System.Linq.Expressions;
using Quarry.Depot.Data.Model;

namespace Quarry.Depot.Web.Services;

/// <summary>Decides when stock is low. The rule is a delegate chosen at construction.</summary>
public class ReorderPolicy
{
    private readonly Func<int, int, bool> _isLow;

    public event Action<string, int>? Low;

    public ReorderPolicy(int threshold)
    {
        _isLow = threshold > 0
            ? (onHand, level) => onHand < Math.Max(level, threshold)
            : (onHand, level) => onHand < level;
    }

    public bool Check(Part part)
    {
        // Delegate invocation: the target is whichever lambda the constructor stored.
        var low = _isLow(part.OnHand, part.ReorderLevel);
        if (low)
        {
            Low?.Invoke(part.PartNumber, part.OnHand);
        }
        return low;
    }

    // Built as data for a query provider; Describe compiles it only to print a sample.
    public static Expression<Func<WorkOrder, bool>> OpenOlderThan(DateTime cutoff) =>
        w => w.Status == WorkOrderStatus.Open && w.OpenedUtc < cutoff;

    public static Expression<Func<WorkOrder, bool>> ForBay(string bay)
    {
        var w = Expression.Parameter(typeof(WorkOrder), "w");
        var asset = Expression.Property(w, nameof(WorkOrder.Asset));
        var body = Expression.Equal(Expression.Property(asset, nameof(Asset.Bay)), Expression.Constant(bay));
        return Expression.Lambda<Func<WorkOrder, bool>>(body, w);
    }

    public static bool Describe(Expression<Func<WorkOrder, bool>> filter, WorkOrder sample) => filter.Compile()(sample);
}
