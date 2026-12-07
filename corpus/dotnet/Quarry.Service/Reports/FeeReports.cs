using System.Dynamic;
using Newtonsoft.Json;
using Quarry.Service.Http;
using Quarry.Service.Native;

namespace Quarry.Service.Reports
{
    // Property-based on purpose: Dapper fills these by name and never needs a constructor whose
    // parameter types depend on the data. A positional record broke when ServerLedgerCents was all NULL,
    // because the reader then reports the column as BLOB and no constructor matches.
    public sealed record ReservationFeeRow
    {
        public long ReservationId { get; init; }

        public long Minutes { get; init; }

        public long Flags { get; init; }

        public long FeeCents { get; init; }

        public long ToolClass { get; init; }

        // Nullable: a reservation with no server ledger row. Dapper maps DBNull to null here.
        public long? ServerLedgerCents { get; init; }
    }

    public static class FeeReports
    {
        private const string ReservationsSql = """
            SELECT r.id AS ReservationId, r.minutes AS Minutes, r.flags AS Flags,
                   r.fee_cents AS FeeCents, t.tool_class AS ToolClass,
                   (SELECT SUM(l.amount_cents) FROM fee_ledger l
                    WHERE l.reservation_id = r.id AND l.source = 'server') AS ServerLedgerCents
            FROM reservations r
            JOIN tools t ON t.id = r.tool_id
            WHERE r.member_id = @memberId AND r.cancelled = 0
            ORDER BY r.id
            """;

        public static async Task<IResult> ForMemberAsync(string connString, long memberId)
        {
            if (!FeeNative.Available)
            {
                return Results.StatusCode(503);
            }

            await using var conn = new SqliteConnection(connString);
            await conn.OpenAsync();

            var member = await conn.QuerySingleOrDefaultAsync<MembersRow>(
                $"""SELECT * FROM {SchemaColumns.Members.Table} WHERE id = @memberId""", new { memberId });
            if (member is null)
            {
                return Results.NotFound(new ApiError("no such member", 0));
            }

            var ledgerTotal = await conn.ExecuteScalarAsync<long>(
                $"""SELECT COALESCE(SUM(amount_cents), 0) FROM {SchemaColumns.FeeLedger.Table} WHERE member_id = @memberId""",
                new { memberId });

            var rows = (await conn.QueryAsync<ReservationFeeRow>(ReservationsSql, new { memberId })).ToList();

            long recomputedTotal = 0;
            var mismatches = new List<long>();
            foreach (var row in rows)
            {
                var recomputed = FeeNative.Quote((uint)row.ToolClass, (uint)row.Minutes, (uint)member.Tier, (uint)row.Flags);
                var checkedRow = row with { FeeCents = recomputed };
                recomputedTotal += checkedRow.FeeCents;
                if (row.ServerLedgerCents is long server && server != checkedRow.FeeCents)
                {
                    mismatches.Add(row.ReservationId);
                }
            }

            // Dynamic shaping: the property names are whatever the code assigns, and they are serialized by Newtonsoft.
            dynamic shaped = new ExpandoObject();
            shaped.memberId = memberId;
            shaped.ledgerTotalCents = ledgerTotal;
            shaped.recomputedCents = recomputedTotal;
            shaped.mismatches = mismatches;
            object body = shaped;
            return Results.Content(JsonConvert.SerializeObject(body), "application/json");
        }
    }
}
