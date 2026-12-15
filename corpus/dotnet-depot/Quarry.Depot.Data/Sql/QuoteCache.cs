using Microsoft.Data.Sqlite;

namespace Quarry.Depot.Data.Sql;

/// <summary>A local SQLite file of repair quotes, kept beside the service.</summary>
public class QuoteCache
{
    private readonly string _path;

    public QuoteCache(string path) => _path = path;

    public void Put(int workOrderId, long cents)
    {
        using var conn = new SqliteConnection($"Data Source={_path}");
        conn.Open();
        using var create = new SqliteCommand(
            "CREATE TABLE IF NOT EXISTS cached_quotes (work_order_id INTEGER PRIMARY KEY, cents INTEGER NOT NULL)", conn);
        create.ExecuteNonQuery();

        using var upsert = conn.CreateCommand();
        upsert.CommandText = "INSERT OR REPLACE INTO cached_quotes (work_order_id, cents) VALUES ($id, $cents)";
        upsert.Parameters.AddWithValue("$id", workOrderId);
        upsert.Parameters.AddWithValue("$cents", cents);
        upsert.ExecuteNonQuery();
    }

    public long? Get(int workOrderId)
    {
        try
        {
            using var conn = new SqliteConnection($"Data Source={_path}");
            conn.Open();
            using var cmd = new SqliteCommand("SELECT cents FROM cached_quotes WHERE work_order_id = $id", conn);
            cmd.Parameters.AddWithValue("$id", workOrderId);
            return cmd.ExecuteScalar() is long cents ? cents : null;
        }
        catch (SqliteException)
        {
            // Silent on purpose: a missing cache file means no quote.
            return null;
        }
    }
}
