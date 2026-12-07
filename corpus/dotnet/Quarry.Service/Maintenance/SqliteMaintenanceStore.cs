using Quarry.Generated;

namespace Quarry.Service.Maintenance;

internal sealed class SqliteMaintenanceStore(SqliteConnection connection) : IMaintenanceStore
{
    public IReadOnlyList<ToolFact> Tools()
    {
        var rows = connection.Query<ToolsRow>($"""SELECT * FROM {SchemaColumns.Tools.Table}""");
        var facts = from r in rows
                    orderby r.Id
                    select new ToolFact(r.Id, r.Name, (int)r.ToolClass, r.Retired != 0);
        return facts.ToList();
    }

    public long ReservedMinutes(long toolId) =>
        connection.ExecuteScalar<long>(
            $"""
            SELECT COALESCE(SUM(minutes), 0) FROM {SchemaColumns.Reservations.Table}
            WHERE tool_id = @toolId AND cancelled = 0
            """,
            new { toolId });

    public long OpenReservations(long toolId) =>
        connection.ExecuteScalar<long>(
            $"""SELECT COUNT(*) FROM {SchemaColumns.Reservations.Table} WHERE tool_id = @toolId AND cancelled = 0""",
            new { toolId });

    // One log per (tool, rule, UTC date): the insert is skipped when today's row already exists.
    public bool WriteLog(long toolId, string rule, string note)
    {
        var inserted = connection.Execute(
            $"""
            INSERT INTO {SchemaColumns.MaintenanceLogs.Table} (tool_id, rule, note, logged_at)
            SELECT @toolId, @rule, @note, strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
            WHERE NOT EXISTS (
                SELECT 1 FROM {SchemaColumns.MaintenanceLogs.Table}
                WHERE tool_id = @toolId AND rule = @rule AND substr(logged_at, 1, 10) = strftime('%Y-%m-%d', 'now'))
            """,
            new { toolId, rule, note });
        return inserted > 0;
    }
}
