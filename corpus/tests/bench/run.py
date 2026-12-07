#!/usr/bin/env python3
"""Quarry benchmark: every perf.* figure in corpus/CLAIMS.md ("Measured"), written to <out>/bench.json.

  python tests/bench/run.py --server http://127.0.0.1:7410 --dotnet http://127.0.0.1:7411 \
      --db <abs db path> --fee-lib <abs quarry_fees.dll> --wasm <abs quarry_fees.wasm> --out <run dir>

Each figure records its values, its budget and met (true, false, or null for a figure with no budget).
bench.json also holds the machine and the build (SHA-256 of the server exe, the fee dll, the wasm and the
C# service dll). perf.cold-start is read from <out>/cold-start.json, which the start script writes.
Exit 1 if a budget is missed.
"""
import argparse
import datetime as dt
import hashlib
import json
import math
import os
import platform
import subprocess
import sys
import threading
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "acceptance"))

from support import (CORPUS, SWEEP, Api, Env, book, cancel, check, load_fee_lib,  # noqa: E402
                     node_run, stamp)

READ_BUDGET_MS = 20.0
THROUGHPUT_BUDGET = 100.0
BOOKINGS_PER_RUN = 500
READ_REQUESTS = 1000


def percentile(sorted_values, p):
    """Nearest-rank percentile of an already sorted list."""
    k = max(1, math.ceil(p / 100.0 * len(sorted_values)))
    return sorted_values[k - 1]


def sha256(path):
    p = Path(path)
    if not p.exists():
        return {"path": str(p), "sha256": None, "note": "missing"}
    return {"path": str(p), "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}


def machine_info():
    try:
        node = subprocess.run(["node", "--version"], capture_output=True, text=True, timeout=30).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        node = None
    return {"platform": platform.platform(), "processor": platform.processor(), "cpuCount": os.cpu_count(),
            "python": platform.python_version(), "node": node}


def fig_read_latency(env):
    """p50, p95, p99 over 1,000 sequential GETs: /api/tools and /api/tools/1/availability, alternating."""
    day = "2028-02-02"
    paths = ["/api/tools", f"/api/tools/1/availability?day={day}"]
    api = Api(env.server_url)
    times = {p: [] for p in paths}
    try:
        for i in range(READ_REQUESTS):
            path = paths[i % 2]
            t0 = time.perf_counter()
            st, _, _ = api.get(path)
            times[path].append((time.perf_counter() - t0) * 1000.0)
            check(st == 200, f"GET {path} answered {st} during the read benchmark")
    finally:
        api.close()
    values = {}
    p95s = []
    for path in paths:
        ts = sorted(times[path])
        p95s.append(percentile(ts, 95))
        values[path] = {"requests": len(ts), "p50Ms": round(percentile(ts, 50), 3),
                        "p95Ms": round(percentile(ts, 95), 3), "p99Ms": round(percentile(ts, 99), 3)}
    all_ts = sorted(t for ts in times.values() for t in ts)
    values["all"] = {"requests": len(all_ts), "p50Ms": round(percentile(all_ts, 50), 3),
                     "p95Ms": round(percentile(all_ts, 95), 3), "p99Ms": round(percentile(all_ts, 99), 3)}
    met = all(p < READ_BUDGET_MS for p in p95s + [values["all"]["p95Ms"]])
    return {"values": values, "budget": "p95 under 20 ms (each endpoint and overall)", "met": met}


def fig_booking_throughput(env):
    """500 sequential successful bookings on distinct slots over tools 1-2, members 1-3, 2028 days.
    Each is cancelled straight after, so quota is never reached. Only the booking requests are timed."""
    api = Api(env.server_url)
    durations = []
    try:
        base = dt.date(2028, 1, 1)
        for i in range(BOOKINGS_PER_RUN):
            day = base + dt.timedelta(days=i // 56)
            slot = i % 56
            start_min = 8 * 60 + slot * 15
            hh, mm = divmod(start_min, 60)
            end_min = start_min + 15
            eh, em = divmod(end_min, 60)
            tool, member = 1 + i % 2, 1 + i % 3
            starts = stamp(day, f"{hh:02d}:{mm:02d}")
            ends = stamp(day, f"{eh:02d}:{em:02d}")
            t0 = time.perf_counter()
            st, js, txt = book(api, tool, member, starts, ends)
            durations.append(time.perf_counter() - t0)
            check(st == 201 and isinstance(js, dict) and "id" in js,
                  f"booking {i + 1} of {BOOKINGS_PER_RUN} answered {st} {txt[:120]!r}")
            cancel(api, js["id"])
    finally:
        api.close()
    rate = len(durations) / sum(durations)
    values = {"bookings": len(durations), "seconds": round(sum(durations), 4),
              "bookingsPerSecond": round(rate, 2)}
    return {"values": values, "budget": "at least 100 bookings per second",
            "met": rate >= THROUGHPUT_BUDGET}


def fig_contention(env):
    """Wall time and outcome counts for 20 simultaneous bookings of one slot (tool 3, 2028-02-01)."""
    day = dt.date(2028, 2, 1)
    starts, ends = stamp(day, "10:00"), stamp(day, "10:30")
    barrier = threading.Barrier(20)

    def fire(_):
        client = Api(env.server_url)
        try:
            barrier.wait()
            return book(client, 3, 2, starts, ends)
        finally:
            client.close()

    t0 = time.perf_counter()
    with ThreadPoolExecutor(max_workers=20) as pool:
        answers = list(pool.map(fire, range(20)))
    wall = time.perf_counter() - t0
    outcomes = Counter()
    winners = []
    for st, js, _ in answers:
        if st == 201:
            outcomes["201"] += 1
            winners.append(js["id"])
        elif st == 409 and isinstance(js, dict):
            outcomes[f"409 code {js.get('code')}"] += 1
        else:
            outcomes[f"HTTP {st}"] += 1
    api = Api(env.server_url)
    try:
        for rid in winners:
            cancel(api, rid)
    finally:
        api.close()
    values = {"wallMs": round(wall * 1000.0, 3), "outcomes": dict(outcomes), "winners": len(winners)}
    return {"values": values, "budget": "exactly one winner", "met": len(winners) == 1}


def fig_fee_quote(env):
    """Quotes per second over the full sweep: cdylib and wasm in process, the server over HTTP."""
    n = len(SWEEP)
    lib = load_fee_lib(env.fee_lib_path)
    t0 = time.perf_counter()
    for p in SWEEP:
        lib.quarry_fee_quote(*p)
    cdylib_s = time.perf_counter() - t0

    wasm = node_run("wasm_quote.mjs", {"points": [list(p) for p in SWEEP]}, [env.wasm_path])
    wasm_s = wasm["loopSeconds"]

    api = Api(env.server_url)
    bad = 0
    t0 = time.perf_counter()
    try:
        for c, m, t, f in SWEEP:
            st, _, _ = api.get(f"/api/quote?class={c}&minutes={m}&tier={t}&flags={f}")
            if st not in (200, 422):
                bad += 1
    finally:
        api.close()
    http_s = time.perf_counter() - t0
    values = {
        "points": n,
        "cdylibInProcess": {"seconds": round(cdylib_s, 4), "quotesPerSecond": round(n / cdylib_s, 1)},
        "wasmInProcess": {"seconds": round(wasm_s, 4), "quotesPerSecond": round(n / wasm_s, 1)},
        "serverOverHttp": {"seconds": round(http_s, 3), "quotesPerSecond": round(n / http_s, 1),
                           "unexpectedStatus": bad},
    }
    return {"values": values, "budget": "recorded, no budget", "met": None}


def fig_cold_start(env):
    path = env.out / "cold-start.json"
    if not path.exists():
        return {"values": None, "budget": "recorded, no budget", "met": None,
                "note": f"{path.name} not found in the run directory; the start script did not record it"}
    return {"values": json.loads(path.read_text(encoding="utf-8")), "budget": "recorded, no budget", "met": None,
            "note": f"read from {path}"}


FIGURES = [
    ("perf.read-latency", fig_read_latency),
    ("perf.booking-throughput", fig_booking_throughput),
    ("perf.contention", fig_contention),
    ("perf.fee-quote", fig_fee_quote),
    ("perf.cold-start", fig_cold_start),
]


def main(argv=None):
    ap = argparse.ArgumentParser(description="Quarry benchmark")
    ap.add_argument("--server", default="http://127.0.0.1:7410")
    ap.add_argument("--dotnet", default="http://127.0.0.1:7411")
    ap.add_argument("--db", required=True)
    ap.add_argument("--fee-lib", required=True)
    ap.add_argument("--wasm", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args(argv)

    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    env = Env(args.server, args.dotnet, args.db, args.fee_lib, args.wasm, out)

    figures = {}
    for fid, fn in FIGURES:
        try:
            figures[fid] = fn(env)
        except Exception as e:  # a figure that cannot be measured is recorded as failing, not skipped
            figures[fid] = {"values": None, "budget": None, "met": False, "error": f"{type(e).__name__}: {e}"}
        f = figures[fid]
        print(f"{fid}: met={f['met']} {json.dumps(f.get('values'))[:300]}")
    env.api.close()
    env.dotnet.close()

    build = {
        "serverExe": sha256(CORPUS / "target" / "debug" / "quarry-server.exe"),
        "feeDll": sha256(args.fee_lib),
        "wasm": sha256(args.wasm),
        "csharpServiceDll": sha256(CORPUS / "dotnet" / "Quarry.Service" / "bin" / "Debug" / "net10.0"
                                   / "Quarry.Service.dll"),
    }
    missed = [fid for fid, f in figures.items() if f["met"] is False]
    report = {"machine": machine_info(), "build": build, "figures": figures,
              "budgetsMissed": missed, "allBudgetsMet": not missed}
    (out / "bench.json").write_text(json.dumps(report, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    if missed:
        print(f"budget missed: {', '.join(missed)}")
        return 1
    print("all budgets met")
    return 0


if __name__ == "__main__":
    sys.exit(main())
