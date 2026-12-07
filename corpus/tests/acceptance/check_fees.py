"""Fee claims: the server's quote endpoint, the three builds of the fee rule, the legacy formula, the ledger."""
import json

from support import (EXPECTED_DIR, FEE_TABLE, LEGACY_DOMAIN, LEGACY_FORMULA, LEGACY_POINTS, SAMPLE, SWEEP,
                     SWEEP_INDEX, Fail, check,
                     quote_answer)

NAN = float("nan")


def fees_table(env):
    bad = []
    for c, m, t, f, want in FEE_TABLE:
        got = quote_answer(*env.api.get(f"/api/quote?class={c}&minutes={m}&tier={t}&flags={f}"))
        if got != want:
            bad.append(f"({c},{m},{t},{f}) expected {want}, got {got}")
    check(not bad, f"server /api/quote differs from the fee table on {len(bad)} rows: " + "; ".join(bad))


def fees_three_builds(env):
    n = len(SWEEP)
    cd = env.cdylib_values()
    wa = env.wasm_values()
    check(len(cd) == len(wa) == n + len(FEE_TABLE),
          f"value counts: cdylib {len(cd)}, wasm {len(wa)}, expected {n + len(FEE_TABLE)}")

    diffs = [(SWEEP[i], cd[i], wa[i]) for i in range(n) if cd[i] != wa[i]]
    check(not diffs, f"cdylib and wasm differ on {len(diffs)} of {n} sweep points; first {diffs[:5]}")

    for j, (c, m, t, f, want) in enumerate(FEE_TABLE):
        check(cd[n + j] == want and wa[n + j] == want,
              f"fee table row ({c},{m},{t},{f}): expected {want}, cdylib {cd[n + j]}, wasm {wa[n + j]}")

    bad = []
    for c, m, t, f in SAMPLE:
        rule = cd[SWEEP_INDEX[(c, m, t, f)]]
        for name, api in (("server /api/quote", env.api), ("C# /quote", env.dotnet)):
            path = "/api/quote" if name.startswith("server") else "/quote"
            got = quote_answer(*api.get(f"{path}?class={c}&minutes={m}&tier={t}&flags={f}"))
            if got != rule:
                bad.append(f"{name} ({c},{m},{t},{f}): expected {rule}, got {got}")
                if len(bad) >= 10:
                    break
        if len(bad) >= 10:
            break
    check(not bad, f"HTTP disagreement on the 2,000-point sample ({len(bad)} shown): " + "; ".join(bad))


def fees_legacy_divergence(env):
    points = sorted(LEGACY_POINTS, key=lambda p: (p[0], p[1], p[2], p[3]))
    rule_values = [env.fee_lib().quarry_fee_quote(*p) for p in points]
    legacy = env.legacy_values(points)

    measured = []
    for p, r, raw in zip(points, rule_values, legacy):
        lv = NAN if raw == "NaN" else raw
        if lv != r:
            measured.append([p[0], p[1], p[2], p[3], r, raw])

    # Write what was measured. The coordinator reviews it and commits it as the expectation.
    result = {"domain": dict(LEGACY_DOMAIN, points=len(points), formula=LEGACY_FORMULA),
              "count": len(measured), "points": measured}
    env.out.mkdir(parents=True, exist_ok=True)
    measured_path = env.out / "legacy-divergence.json"
    measured_path.write_text(json.dumps(result, separators=(",", ":")) + "\n", encoding="utf-8")

    witness = [e for e in measured if e[:4] == [0, 15, 2, 0]]
    check(len(witness) == 1 and witness[0][4] == 18 and witness[0][5] == 19,
          f"(0,15,2,0) must diverge with rule 18 and legacy 19; found {witness}")

    expected_path = EXPECTED_DIR / "legacy-divergence.json"
    if not expected_path.exists():
        raise Fail(f"no committed expectation at {expected_path}; the measured set ({len(measured)} points) "
                   f"is in {measured_path} for the coordinator to review and commit. Not auto-accepted.")
    try:
        expected = json.loads(expected_path.read_text(encoding="utf-8"))
        exp_points = expected["points"]
        exp_domain = expected["domain"]
    except (ValueError, KeyError, TypeError) as e:
        raise Fail(f"{expected_path} is not a divergence file in the expected format: {e}")
    if exp_domain != result["domain"] or exp_points != measured:
        exp_set = {tuple(e[:4]) for e in exp_points}
        got_set = {tuple(e[:4]) for e in measured}
        raise Fail(f"divergent set changed: expected {len(exp_points)} points, measured {len(measured)}; "
                   f"only measured {len(got_set - exp_set)}, only expected {len(exp_set - got_set)}; "
                   f"domain expected {exp_domain}, measured {result['domain']}; measured set in {measured_path}")


def fees_ledger_consistent(env):
    problems = []
    for m in env.member_ids():
        st, js, txt = env.dotnet.get(f"/reports/fees/{m}")
        check(st == 200 and isinstance(js, dict), f"GET /reports/fees/{m}: {st} {txt[:120]!r}")
        mism = js.get("mismatches")
        if m == 4:
            if not (isinstance(mism, list) and len(mism) == 1):
                problems.append(f"member 4 must show exactly the seeded mismatch, got {mism}")
            continue
        if mism != []:
            problems.append(f"member {m} has mismatches {mism}")

        ledger = env.query("SELECT COALESCE(SUM(amount_cents), 0) FROM fee_ledger WHERE member_id=?", (m,))[0][0]
        fees_all, refunds = env.query(
            "SELECT COALESCE(SUM(fee_cents), 0), COALESCE(SUM(CASE WHEN cancelled=1 THEN fee_cents ELSE 0 END), 0) "
            "FROM reservations WHERE member_id=?", (m,))[0]
        # Recomputed fees minus refunds: the stored fees of every reservation, less the cancelled ones.
        if js.get("ledgerTotalCents") != ledger:
            problems.append(f"member {m}: report ledgerTotalCents {js.get('ledgerTotalCents')} != fee_ledger sum {ledger}")
        if ledger != fees_all - refunds:
            problems.append(f"member {m}: fee_ledger sum {ledger} != reservation fees {fees_all} minus refunds {refunds}")
        if js.get("recomputedCents") != fees_all - refunds:
            problems.append(f"member {m}: report recomputedCents {js.get('recomputedCents')} != "
                            f"non-cancelled fees {fees_all - refunds}")
    check(not problems, "; ".join(problems))


CHECKS = {
    "fees.table": fees_table,
    "fees.three-builds-agree": fees_three_builds,
    "fees.legacy-divergence": fees_legacy_divergence,
    "fees.ledger-consistent": fees_ledger_consistent,
}
