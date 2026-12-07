#!/usr/bin/env python3
"""Quarry acceptance suite: one test per claim in corpus/CLAIMS.md (Booking, Fees, Reports and maintenance, Frontend).

  python tests/acceptance/run.py --server http://127.0.0.1:7410 --dotnet http://127.0.0.1:7411 \
      --db <abs db path> --fee-lib <abs quarry_fees.dll> --wasm <abs quarry_fees.wasm> --out <run dir> \
      [--only <claim id> ...]
  python tests/acceptance/run.py --list

Prints PASS <id> or FAIL <id>: <reason>, writes <out>/results.json, exits 1 if any claim fails.
The registry must hold exactly the claim ids parsed from CLAIMS.md; a claim without a test fails the run.
"""
import argparse
import json
import sys
import time
import traceback
from pathlib import Path

from support import CLAIMS_PATH, Env, Fail, parse_claims
import check_booking
import check_fees
import check_reports
import check_web

RUN_BUDGET_SECONDS = 60

REGISTRY = {}
DUPLICATES = []
for _module in (check_booking, check_fees, check_reports, check_web):
    for _cid, _fn in _module.CHECKS.items():
        if _cid in REGISTRY:
            DUPLICATES.append(_cid)
        REGISTRY[_cid] = _fn


def registry_problems():
    claims = [c for c, _ in parse_claims()]
    missing = [c for c in claims if c not in REGISTRY]
    extra = sorted(set(REGISTRY) - set(claims))
    repeated = sorted({c for c in claims if claims.count(c) > 1})
    return missing, extra, sorted(set(DUPLICATES)), repeated


def list_claims():
    claims = parse_claims()
    missing, extra, duplicated, repeated = registry_problems()
    print(f"claims in {CLAIMS_PATH.name} (sections {', '.join(sorted({s for _, s in claims}))}):")
    for cid, section in claims:
        print(f"  {cid:<32} {section:<26} test: {'yes' if cid in REGISTRY else 'MISSING'}")
    ok = not (missing or extra or duplicated or repeated)
    if ok:
        print(f"registry matches: {len(claims)} claim ids, {len(REGISTRY)} tests, one test per claim")
    else:
        print("registry does NOT match:")
        print(f"  claims without a test: {missing}")
        print(f"  tests without a claim: {extra}")
        print(f"  registered twice: {duplicated}")
        print(f"  claim ids repeated in CLAIMS.md: {repeated}")
    return 0 if ok else 1


def run_one(env, cid):
    started = time.perf_counter()
    try:
        REGISTRY[cid](env)
        status, detail = "PASS", ""
    except Fail as e:
        status, detail = "FAIL", str(e)
    except Exception as e:  # an unexpected error is a failed claim, with where it happened
        frame = traceback.extract_tb(e.__traceback__)[-1]
        status = "FAIL"
        detail = f"unexpected {type(e).__name__}: {e} (at {Path(frame.filename).name}:{frame.lineno})"
    seconds = time.perf_counter() - started
    return {"status": status, "seconds": round(seconds, 3), "detail": detail}


def main(argv=None):
    ap = argparse.ArgumentParser(description="Quarry acceptance suite")
    ap.add_argument("--server", default="http://127.0.0.1:7410")
    ap.add_argument("--dotnet", default="http://127.0.0.1:7411")
    ap.add_argument("--db")
    ap.add_argument("--fee-lib")
    ap.add_argument("--wasm")
    ap.add_argument("--out")
    ap.add_argument("--only", nargs="+", metavar="ID", default=None)
    ap.add_argument("--list", action="store_true", help="print the claim ids and the registry match, then exit")
    args = ap.parse_args(argv)

    if args.list:
        return list_claims()

    missing, extra, duplicated, repeated = registry_problems()
    if missing or extra or duplicated or repeated:
        print("registry does not match CLAIMS.md:", file=sys.stderr)
        print(f"  claims without a test: {missing}", file=sys.stderr)
        print(f"  tests without a claim: {extra}", file=sys.stderr)
        print(f"  registered twice: {duplicated}; repeated in CLAIMS.md: {repeated}", file=sys.stderr)
        return 1

    for name in ("db", "fee_lib", "wasm", "out"):
        if not getattr(args, name.replace("-", "_")):
            ap.error(f"--{name.replace('_', '-')} is required")

    claims = [c for c, _ in parse_claims()]
    selected = claims
    if args.only:
        unknown = [c for c in args.only if c not in claims]
        if unknown:
            ap.error(f"unknown claim ids for --only: {unknown}")
        selected = [c for c in claims if c in args.only]

    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    env = Env(args.server, args.dotnet, args.db, args.fee_lib, args.wasm, out)

    started = time.perf_counter()
    results = {}
    try:
        for cid in selected:
            results[cid] = run_one(env, cid)
            r = results[cid]
            if r["status"] == "PASS":
                print(f"PASS {cid}")
            else:
                reason = " ".join(r["detail"].split())
                print(f"FAIL {cid}: {reason}")
    finally:
        env.api.close()
        env.dotnet.close()
    total = time.perf_counter() - started

    (out / "results.json").write_text(json.dumps(results, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    failed = [c for c, r in results.items() if r["status"] != "PASS"]
    print(f"{len(results) - len(failed)} of {len(results)} claims passed in {total:.1f} s")
    if total >= RUN_BUDGET_SECONDS:
        print(f"WARNING: the run took {total:.1f} s, over the {RUN_BUDGET_SECONDS} s budget")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
