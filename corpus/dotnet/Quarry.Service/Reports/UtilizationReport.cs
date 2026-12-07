using Newtonsoft.Json;

namespace Quarry.Service.Reports;

public sealed class UtilizationRow
{
    [JsonProperty("toolId")]
    public long ToolId { get; set; }

    [JsonProperty("name")]
    public string Name { get; set; } = string.Empty;

    [JsonProperty("reservations")]
    public long Reservations { get; set; }

    [JsonProperty("minutes")]
    public long Minutes { get; set; }
}

public static class UtilizationReport
{
    // Newtonsoft's default contract is PascalCase; the attributes above keep these names camelCase.
    private static readonly JsonSerializerSettings Settings = new()
    {
        Formatting = Formatting.None,
        NullValueHandling = NullValueHandling.Include,
    };

    public static async Task<IResult> RunAsync(string connString, IQueryCollection query)
    {
        var sql = $"""
            SELECT t.id AS ToolId, t.name AS Name, COUNT(r.id) AS Reservations, SUM(r.minutes) AS Minutes
            FROM {SchemaColumns.Reservations.Table} r
            JOIN {SchemaColumns.Tools.Table} t ON t.id = r.tool_id
            WHERE r.cancelled = 0
            GROUP BY t.id, t.name
            ORDER BY t.id
            """;

        await using var conn = new SqliteConnection(connString);
        await conn.OpenAsync();
        var rows = (await conn.QueryAsync<UtilizationRow>(sql)).ToList();

        var filter = UtilizationFilter.FromQuery(query);
        if (filter is not null)
        {
            rows = rows.Where(filter).ToList();
        }

        return Results.Content(JsonConvert.SerializeObject(rows, Settings), "application/json");
    }
}
