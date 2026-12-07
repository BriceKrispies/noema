"""Shared helpers for the Quarry acceptance suite and the benchmark.

Standard library only. Nothing here imports product code: the services are reached over HTTP, the fee
library through ctypes, and the wasm module and the frontend modules through node.
"""
import ctypes
import datetime as dt
import http.client
import json
import random
import re
import sqlite3
import subprocess
from functools import lru_cache
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent        # corpus/tests/acceptance
CORPUS = HERE.parents[1]                      # corpus/
NODE_DIR = HERE / "node"
EXPECTED_DIR = HERE / "expected"
CLAIMS_PATH = CORPUS / "CLAIMS.md"
TEST_SECTIONS = ("Booking", "Fees", "Reports and maintenance", "Frontend")

# Fee rule: the contract's fee table (class, minutes, tier, flags, expected cents or negative error code).
FEE_TABLE = [
    (0, 15, 0, 0, 25), (1, 16, 0, 0, 150), (2, 60, 1, 0, 720), (3, 90, 2, 1, 1890),
    (1, 45, 1, 1, 243), (0, 1440, 2, 0, 1800), (2, 10, 0, 2, 0), (1, 7, 1, 1, 81),
    (0, 15, 2, 0, 18), (1, 15, 2, 1, 67), (0, 0, 0, 0, -1), (3, 1441, 0, 0, -1),
    (7, 15, 0, 0, -2), (0, 15, 5, 0, -3), (0, 15, 0, 4, -4),
]
# The whole sweep: classes 0-4, tiers 0-3, flags 0-4, minutes 0-1441, in this fixed order.
SWEEP = [(c, m, t, f) for c in range(5) for t in range(4) for f in range(5) for m in range(1442)]
SWEEP_INDEX = {p: i for i, p in enumerate(SWEEP)}
# The sweep followed by the table inputs; one value per point from each build.
FEE_POINTS = SWEEP + [row[:4] for row in FEE_TABLE]
# Fixed 2,000-point sample of the sweep for the HTTP comparison.
SAMPLE = random.Random(6531).sample(SWEEP, 2000)

# The domain where the frontend uses the legacy formula (CLAIMS.md fees.legacy-divergence).
LEGACY_DOMAIN = {"classes": [0, 1, 2, 3], "tiers": [0, 1, 2], "flags": [0, 1], "minutes": [1, 1440]}
LEGACY_POINTS = [(c, m, t, f) for c in LEGACY_DOMAIN["classes"] for t in LEGACY_DOMAIN["tiers"]
                 for f in LEGACY_DOMAIN["flags"] for m in range(LEGACY_DOMAIN["minutes"][0],
                                                              LEGACY_DOMAIN["minutes"][1] + 1)]
LEGACY_FORMULA = "Math.round(Math.ceil(minutes / 15) * base * (weekend ? 1.2 : 1) * (1 - discount / 100))"

# Acceptance days: each claim gets its own block of days in 2027, so no two tests book the same day.
DAY_BASE = dt.date(2027, 1, 1)
DAY_SPAN = 10


class Fail(Exception):
    """A claim is false. The message gives the expected and the actual values."""


def check(cond, msg):
    if not cond:
        raise Fail(msg)


@lru_cache(maxsize=None)
def parse_claims():
    """Claim ids of the four test sections, in file order, as a tuple of (id, section)."""
    out = []
    section = None
    for line in CLAIMS_PATH.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            section = line[3:].strip()
            continue
        if section not in TEST_SECTIONS:
            continue
        m = re.match(r"^\|\s*`([a-z0-9][a-z0-9.\-]*)`\s*\|", line)
        if m:
            out.append((m.group(1), section))
    return tuple(out)


def day_for(claim_id, k=0):
    """The k-th day (0-9) reserved for a claim; the blocks for different claims never overlap."""
    check(0 <= k < DAY_SPAN, f"day index {k} outside 0..{DAY_SPAN - 1}")
    ids = [c for c, _ in parse_claims()]
    return DAY_BASE + dt.timedelta(days=ids.index(claim_id) * DAY_SPAN + k)


def stamp(day, hhmm, add_days=0):
    """A UTC timestamp in the contract's exact format, e.g. 2027-01-05T10:00:00Z."""
    d = day + dt.timedelta(days=add_days)
    return f"{d.isoformat()}T{hhmm}:00Z"


def load_fee_lib(path):
    lib = ctypes.CDLL(str(path))
    lib.quarry_fee_quote.restype = ctypes.c_int64
    lib.quarry_fee_quote.argtypes = [ctypes.c_uint32] * 4
    return lib


class Api:
    """A keep-alive HTTP client for one service. Not shared between threads."""

    def __init__(self, base):
        self.base = base.rstrip("/")
        parts = urlsplit(self.base)
        self.host = parts.hostname
        self.port = parts.port
        self.conn = None

    def close(self):
        if self.conn is not None:
            self.conn.close()
            self.conn = None

    def request(self, method, path, body=None):
        """Returns (status, parsed JSON or None, raw text). A GET is retried once on a dropped connection."""
        headers = {"Accept": "application/json"}
        data = None
        if body is not None:
            data = body.encode("utf-8") if isinstance(body, str) else json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json"
        attempts = 2 if method == "GET" else 1
        last = None
        for _ in range(attempts):
            try:
                if self.conn is None:
                    self.conn = http.client.HTTPConnection(self.host, self.port, timeout=30)
                self.conn.request(method, path, body=data, headers=headers)
                resp = self.conn.getresponse()
                raw = resp.read()
                break
            except (OSError, http.client.HTTPException) as e:
                self.close()
                last = e
        else:
            raise Fail(f"{method} {self.base}{path}: no response ({last})")
        text = raw.decode("utf-8", "replace")
        try:
            js = json.loads(text)
        except ValueError:
            js = None
        return resp.status, js, text

    def get(self, path):
        return self.request("GET", path)


def book(api, tool, member, starts, ends, flags=0):
    return api.request("POST", "/api/reservations", {
        "toolId": tool, "memberId": member, "startsAt": starts, "endsAt": ends, "flags": flags})


def cancel(api, rid):
    return api.request("POST", f"/api/reservations/{rid}/cancel")


def cancel_all(api, rids):
    """Cleanup: cancel what a test booked. Errors are ignored, the test has already decided."""
    for rid in rids:
        try:
            cancel(api, rid)
        except Fail:
            pass


def refusal_problem(res, status, code):
    """None when the answer is the given status and ApiError code, else a description."""
    st, js, txt = res
    got = js.get("code") if isinstance(js, dict) else None
    if st == status and got == code:
        return None
    return f"expected {status} code {code}, got {st} code {got} body {txt[:120]!r}"


def expect_refused(res, status, code, label, made=None):
    """A refusal is required. An unexpected 201 is recorded in `made` so the test can cancel it."""
    if res[0] == 201 and made is not None and isinstance(res[1], dict) and "id" in res[1]:
        made.append(res[1]["id"])
    problem = refusal_problem(res, status, code)
    check(problem is None, f"{label}: {problem}")


def expect_booked(res, label, made):
    st, js, txt = res
    check(st == 201 and isinstance(js, dict) and "id" in js, f"{label}: expected 201, got {st} {txt[:160]!r}")
    made.append(js["id"])
    return js


def quote_answer(st, js, txt):
    """A quote endpoint's answer as one value: the cents, or the negative error code."""
    if st == 200 and isinstance(js, dict) and "feeCents" in js:
        return js["feeCents"]
    if st == 422 and isinstance(js, dict) and "code" in js:
        return js["code"]
    return f"HTTP {st} {txt[:80]!r}"


def node_run(script, payload, args=(), timeout=900):
    """Runs tests/acceptance/node/<script> with the payload as JSON on stdin; returns its JSON stdout."""
    cmd = ["node", str(NODE_DIR / script)] + [str(a) for a in args]
    proc = subprocess.run(cmd, input=json.dumps(payload) if payload is not None else "",
                          capture_output=True, text=True, encoding="utf-8", timeout=timeout)
    if proc.returncode != 0:
        raise Fail(f"node {script} failed (exit {proc.returncode}): {(proc.stderr or '').strip()[-700:]}")
    try:
        return json.loads(proc.stdout)
    except ValueError:
        raise Fail(f"node {script} wrote no JSON on stdout: {proc.stdout[:120]!r}")


class Env:
    """Everything a check needs: the services, the database file, the builds, and memoised sweeps."""

    def __init__(self, server, dotnet, db, fee_lib, wasm, out):
        self.server_url = server.rstrip("/")
        self.api = Api(self.server_url)
        self.dotnet = Api(dotnet)
        self.db = Path(db).resolve()
        self.fee_lib_path = Path(fee_lib).resolve()
        self.wasm_path = Path(wasm).resolve()
        self.out = Path(out).resolve()
        self.web = CORPUS / "web"
        self._memo = {}

    def memo(self, key, make):
        if key not in self._memo:
            self._memo[key] = make()
        return self._memo[key]

    def day(self, claim_id, k=0):
        return day_for(claim_id, k)

    def query(self, sql, params=()):
        """Read-only SQL against the service database (opened with mode=ro)."""
        uri = self.db.as_uri() + "?mode=ro"
        con = sqlite3.connect(uri, uri=True, timeout=10)
        try:
            return con.execute(sql, params).fetchall()
        finally:
            con.close()

    def fee_lib(self):
        return self.memo("lib", lambda: load_fee_lib(self.fee_lib_path))

    def cdylib_values(self):
        """Values of the cdylib on FEE_POINTS (the sweep, then the table inputs)."""
        lib = self.fee_lib()
        return self.memo("cdylib", lambda: [lib.quarry_fee_quote(*p) for p in FEE_POINTS])

    def wasm_values(self):
        """Values of the wasm build on FEE_POINTS, one node process for all of them."""
        return self.memo("wasm", lambda: node_run(
            "wasm_quote.mjs", {"points": [list(p) for p in FEE_POINTS]}, [self.wasm_path])["values"])

    def legacy_values(self, points):
        """Values of the legacy JavaScript formula on the given points; NaN arrives as the string "NaN"."""
        out = node_run("legacy_divergence.mjs", {"points": [list(p) for p in points]})["values"]
        check(len(out) == len(points), f"legacy gave {len(out)} values for {len(points)} points")
        return out

    def member_ids(self):
        """Every member id in the database (ids are not limited to a range)."""
        return [row[0] for row in self.query("SELECT id FROM members ORDER BY id")]
