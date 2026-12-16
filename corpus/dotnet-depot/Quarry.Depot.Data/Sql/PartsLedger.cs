using System.Data;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Logging;

namespace Quarry.Depot.Data.Sql;

/// <summary>Stock movements through plain ADO.NET against SQL Server.</summary>
public class PartsLedger
{
    private const string AuditTable = "parts_audit";
    private const string OrdersTable = "work_orders";
    private static readonly string[] SortableColumns = { "PartNumber", "OnHand", "ReorderLevel" };

    private readonly string _connectionString;
    private readonly ILogger<PartsLedger> _log;

    public PartsLedger(string connectionString, ILogger<PartsLedger> log)
    {
        _connectionString = connectionString;
        _log = log;
    }

    public int OnHand(string partNumber)
    {
        using var conn = new SqlConnection(_connectionString);
        conn.Open();
        using var cmd = new SqlCommand("SELECT OnHand FROM parts WHERE PartNumber = @pn", conn);
        cmd.Parameters.AddWithValue("@pn", partNumber);
        return (int)(cmd.ExecuteScalar() ?? 0);
    }

    public void Withdraw(string partNumber, int quantity)
    {
        using var conn = new SqlConnection(_connectionString);
        conn.Open();
        using var tx = conn.BeginTransaction();
        using var cmd = conn.CreateCommand();
        cmd.Transaction = tx;
        cmd.CommandText = "UPDATE parts SET OnHand = OnHand - @qty WHERE PartNumber = @pn";
        cmd.Parameters.AddWithValue("@qty", quantity);
        cmd.Parameters.AddWithValue("@pn", partNumber);
        cmd.ExecuteNonQuery();

        // Interpolation of a const: the folded text is still a constant statement.
        cmd.CommandText = $"INSERT INTO {AuditTable} (part_number, delta, logged_utc) VALUES (@pn, @delta, SYSUTCDATETIME())";
        cmd.Parameters.Clear();
        cmd.Parameters.AddWithValue("@pn", partNumber);
        cmd.Parameters.AddWithValue("@delta", -quantity);
        cmd.ExecuteNonQuery();
        tx.Commit();
    }

    public int CountByStatus(int status)
    {
        using var conn = new SqlConnection(_connectionString);
        conn.Open();
        // Concatenation of a literal and a const.
        using var cmd = new SqlCommand("SELECT COUNT(*) FROM " + OrdersTable + " WHERE Status = @s", conn);
        cmd.Parameters.AddWithValue("@s", status);
        return (int)cmd.ExecuteScalar()!;
    }

    public void Reorder(string partNumber, int quantity)
    {
        using var conn = new SqlConnection(_connectionString);
        conn.Open();
        using var cmd = new SqlCommand("dbo.usp_reorder_parts", conn) { CommandType = CommandType.StoredProcedure };
        cmd.Parameters.AddWithValue("@part_number", partNumber);
        cmd.Parameters.AddWithValue("@quantity", quantity);
        try
        {
            cmd.ExecuteNonQuery();
        }
        catch (SqlException ex)
        {
            _log.LogError(ex, "Reorder of {PartNumber} failed", partNumber);
            throw;
        }
    }

    // Deliberately dynamic: the ORDER BY column comes from the caller, so the statement is not a constant.
    public List<string> ListSorted(string sortColumn)
    {
        if (Array.IndexOf(SortableColumns, sortColumn) < 0)
        {
            _log.LogWarning("Unknown sort column {Column}", sortColumn);
        }

        var result = new List<string>();
        using var conn = new SqlConnection(_connectionString);
        conn.Open();
        using var cmd = new SqlCommand("SELECT PartNumber FROM parts ORDER BY " + sortColumn, conn);
        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            result.Add(reader.GetString(0));
        }
        return result;
    }
}
