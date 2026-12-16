using System.Data;
using Dapper;
using Microsoft.Data.SqlClient;

namespace Quarry.Depot.Data.Sql;

public record PartLevel(string PartNumber, int OnHand, int ReorderLevel);

public record OverdueOrder(int WorkOrderId, string AssetName, int DaysOpen);

/// <summary>Read models through Dapper.</summary>
public class StockReports
{
    private readonly Func<IDbConnection> _open;

    public StockReports(string connectionString) => _open = () => new SqlConnection(connectionString);

    public IEnumerable<PartLevel> BelowReorderLevel()
    {
        using var conn = _open();
        return conn.Query<PartLevel>(
            "SELECT PartNumber, OnHand, ReorderLevel FROM parts WHERE OnHand < ReorderLevel ORDER BY PartNumber").ToList();
    }

    public async Task<IReadOnlyList<OverdueOrder>> OverdueAsync(int days)
    {
        using var conn = _open();
        var rows = await conn.QueryAsync<OverdueOrder>(
            "dbo.usp_overdue_work_orders", new { days }, commandType: CommandType.StoredProcedure);
        return rows.ToList();
    }

    public int PurgeAudit(DateTime before)
    {
        using var conn = _open();
        return conn.Execute("DELETE FROM parts_audit WHERE logged_utc < @before", new { before });
    }

    public int AssignTechnician(int workOrderId, int technicianId)
    {
        const string sql = """
            UPDATE work_orders
               SET TechnicianId = @technicianId, Status = 1
             WHERE Id = @workOrderId
            """;
        using var conn = _open();
        return conn.Execute(sql, new { workOrderId, technicianId });
    }
}
