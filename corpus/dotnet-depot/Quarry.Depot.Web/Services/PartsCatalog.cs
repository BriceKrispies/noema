using Quarry.Depot.Data;
using Quarry.Depot.Data.Model;
using Quarry.Depot.Data.Sql;

namespace Quarry.Depot.Web.Services;

public interface IPartsCatalog
{
    Task<Part?> FindAsync(int id, CancellationToken ct);
    int OnHand(string partNumber);
    IEnumerable<PartLevel> Shortages();
}

public class PartsCatalog : IPartsCatalog
{
    private readonly IRepository<Part> _parts;
    private readonly PartsLedger _ledger;
    private readonly StockReports _reports;

    public PartsCatalog(IRepository<Part> parts, PartsLedger ledger, StockReports reports)
    {
        _parts = parts;
        _ledger = ledger;
        _reports = reports;
    }

    public Task<Part?> FindAsync(int id, CancellationToken ct) => _parts.FindAsync(id, ct);

    public int OnHand(string partNumber)
    {
        try
        {
            return _ledger.OnHand(partNumber);
        }
        catch
        {
            // Silent: no log, no rethrow; an unreachable ledger reads as zero stock.
            return 0;
        }
    }

    public IEnumerable<PartLevel> Shortages() => _reports.BelowReorderLevel();
}
