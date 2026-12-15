using System.Linq.Expressions;
using Microsoft.EntityFrameworkCore;
using Quarry.Depot.Data.Model;

namespace Quarry.Depot.Data;

public class WorkOrderQueries
{
    private readonly DepotContext _db;

    public WorkOrderQueries(DepotContext db) => _db = db;

    public Task<WorkOrder?> LoadAsync(int id, CancellationToken ct) =>
        _db.WorkOrders
            .Include(w => w.Asset)
            .Include(w => w.Parts)
            .Include(w => w.Technician)
                .ThenInclude(t => t!.Certifications)
            .SingleOrDefaultAsync(w => w.Id == id, ct);

    // The predicate is an expression tree: EF translates it to SQL, nothing in it runs as .NET code.
    public Task<List<WorkOrder>> MatchingAsync(Expression<Func<WorkOrder, bool>> predicate, CancellationToken ct) =>
        _db.WorkOrders.Where(predicate).OrderBy(w => w.Id).ToListAsync(ct);

    public Task<List<PoweredTool>> DueForServiceAsync(int hours, CancellationToken ct) =>
        _db.PoweredTools.Where(t => !t.Retired && t.HoursSinceService > hours).ToListAsync(ct);

    public async Task<int> CloseAsync(int id, CancellationToken ct)
    {
        var order = await _db.WorkOrders.SingleAsync(w => w.Id == id, ct);
        order.Status = WorkOrderStatus.Closed;
        return await _db.SaveChangesAsync(ct);
    }

    public Task<List<Part>> OutOfStock() =>
        _db.Parts.FromSqlRaw("SELECT * FROM parts WHERE OnHand = 0").ToListAsync();

    public Task<int> SetStatusAsync(int id, WorkOrderStatus status, CancellationToken ct) =>
        _db.Database.ExecuteSqlInterpolatedAsync($"UPDATE work_orders SET Status = {(int)status} WHERE Id = {id}", ct);

    public int ArchiveClosed() =>
        _db.Database.ExecuteSqlRaw("EXEC dbo.usp_archive_closed_orders");
}
