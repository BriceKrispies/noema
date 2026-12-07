"""Reports and maintenance claims: the C# utilization report and the maintenance rules."""
from support import book, cancel_all, check, expect_booked, stamp

LASER = "Quarry.Rules.LaserHoursRule"
RETIRED = "Quarry.Rules.RetiredToolRule"


def server_utilization(env):
    """Counts and minutes per tool over the server's non-cancelled reservations, from its member listings."""
    agg = {}
    for m in env.member_ids():
        st, js, txt = env.api.get(f"/api/reservations?member={m}")
        check(st == 200 and isinstance(js, list), f"GET /api/reservations?member={m}: {st} {txt[:120]!r}")
        for r in js:
            if not r["cancelled"]:
                n, mins = agg.get(r["toolId"], (0, 0))
                agg[r["toolId"]] = (n + 1, mins + r["minutes"])
    total_n = sum(n for n, _ in agg.values())
    total_mins = sum(mins for _, mins in agg.values())
    db_n, db_mins = env.query("SELECT COUNT(*), COALESCE(SUM(minutes), 0) FROM reservations WHERE cancelled=0")[0]
    check((total_n, total_mins) == (db_n, db_mins),
          f"the member listings (every member in the database) hold {total_n} reservations and {total_mins} minutes, "
          f"the database {db_n} and {db_mins}: the comparison does not cover every reservation")
    return agg


def report_matches(env, stage):
    st, js, txt = env.dotnet.get("/reports/utilization")
    check(st == 200 and isinstance(js, list), f"{stage}: GET /reports/utilization: {st} {txt[:120]!r}")
    ids = [row["toolId"] for row in js]
    check(ids == sorted(set(ids)), f"{stage}: report must be ordered by toolId without repeats, got {ids}")
    got = {row["toolId"]: (row["reservations"], row["minutes"]) for row in js}
    want = server_utilization(env)
    check(got == want,
          f"{stage}: report (toolId: reservations, minutes) is {got}, the server's reservations give {want}")


def utilization_matches(env):
    cid = "reports.utilization-matches"
    day = env.day(cid)
    api = env.api
    made = []
    try:
        report_matches(env, "before any booking")
        booked = expect_booked(book(api, 2, 2, stamp(day, "10:00"), stamp(day, "11:01")), "61 min booking", made)
        report_matches(env, "just after a booking")
        cancel_all(api, [booked["id"]])
        made.remove(booked["id"])
        report_matches(env, "just after a cancellation")
    finally:
        cancel_all(api, made)


def expected_maintenance_pairs(env):
    """(tool id, rule) pairs the rules must log: class-3 tools over 600 reserved minutes, retired tools still reserved."""
    pairs = set()
    for (tool_id,) in env.query("SELECT id FROM tools WHERE tool_class=3"):
        mins = env.query("SELECT COALESCE(SUM(minutes), 0) FROM reservations WHERE tool_id=? AND cancelled=0",
                         (tool_id,))[0][0]
        if mins > 600:
            pairs.add((tool_id, LASER))
    for (tool_id,) in env.query("SELECT DISTINCT t.id FROM tools t JOIN reservations r ON r.tool_id = t.id "
                                "WHERE t.retired=1 AND r.cancelled=0"):
        pairs.add((tool_id, RETIRED))
    return pairs


def logged_pairs(env):
    rows = env.query("SELECT tool_id, rule FROM maintenance_logs WHERE rule IN (?, ?)", (LASER, RETIRED))
    return set(rows)


def run_maintenance(env):
    st, js, txt = env.dotnet.request("POST", "/maintenance/run")
    check(st == 200 and isinstance(js, list) and all(isinstance(r, dict) and "rule" in r and "written" in r for r in js),
          f"POST /maintenance/run: expected 200 with [{{rule, written}}], got {st} {txt[:160]!r}")
    return js


def rules_run(env):
    want = expected_maintenance_pairs(env)
    check(len(want) > 0, "fixture problem: no class-3 tool over 600 minutes and no retired tool with reservations")
    answer = run_maintenance(env)
    names = " ".join(str(r["rule"]) for r in answer)
    check("LaserHoursRule" in names and "RetiredToolRule" in names,
          f"the run answered for rules {[r['rule'] for r in answer]}, expected both rules")
    got = logged_pairs(env)
    check(got == want,
          f"maintenance_logs for the two rules: expected (tool, rule) {sorted(want)}, got {sorted(got)}")


def idempotent(env):
    run_maintenance(env)
    rows_before = env.query("SELECT COUNT(*) FROM maintenance_logs")[0][0]
    second = run_maintenance(env)
    written = sum(int(r["written"]) for r in second)
    rows_after = env.query("SELECT COUNT(*) FROM maintenance_logs")[0][0]
    check(written == 0 and rows_after == rows_before,
          f"a second run on the same day must write no rows: answered written {written}, "
          f"log rows {rows_before} before and {rows_after} after")


CHECKS = {
    "reports.utilization-matches": utilization_matches,
    "maintenance.rules-run": rules_run,
    "maintenance.idempotent": idempotent,
}
