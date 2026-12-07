#!/usr/bin/env python3
"""Create a fresh Quarry database: schema, applied migrations, then the seeds.

Usage: python tools/seed.py <db path>

Refuses to overwrite an existing file. Standard library only (Python 3.10).
Paths and the deliberate ledger mismatch come from config/quarry.ini, with
built-in defaults when a key is missing.

The fee rule below is a fourth copy of CONTRACT.md's fee rule (the Rust crate
built as rlib, cdylib and wasm are the other three). It is written out again on
purpose and documented in scenarios/cross-data-fee-rule-python-copy.json.
"""

import configparser
import csv
import datetime as dt
import hashlib
import io
import json
import math
import sqlite3
import sys
from pathlib import Path

CORPUS = Path(__file__).resolve().parent.parent
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

SETTINGS_KEYS = {
    "app.title",
    "ui.widgets.default",
    "maintenance.rules",
    "fees.weekend_days",
    "feature.flags",
}

# ---------------------------------------------------------------------------
# Fee rule, Python copy (fourth implementation; see the module docstring).
# ---------------------------------------------------------------------------
BASE_CENTS = {0: 25, 1: 75, 2: 200, 3: 350}
TIER_DISCOUNT_PERCENT = {0: 0, 1: 10, 2: 25}


def fee_quote(tool_class, minutes, tier, flags):
    if not (1 <= minutes <= 1440):
        return -1
    if tool_class not in BASE_CENTS:
        return -2
    if tier not in TIER_DISCOUNT_PERCENT:
        return -3
    if flags & ~3:
        return -4
    units = -(-minutes // 15)  # ceil(minutes / 15) for positive minutes
    subtotal = units * BASE_CENTS[tool_class]
    if flags & 2:
        return 0
    if flags & 1:
        subtotal = subtotal * 120 // 100
    return subtotal * (100 - TIER_DISCOUNT_PERCENT[tier]) // 100


# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
DEFAULTS = {
    "schema": "db/schema.sql",
    "migrations_dir": "db/migrations",
    "settings": "db/seeds/settings.csv",
    "members_latin1": "db/seeds/members-latin1.csv",
    "members_utf16": "db/seeds/members-utf16.csv",
    "tools": "db/seeds/tools.csv",
    "reservations": "db/seeds/reservations.csv",
    "audit_events": "db/seeds/audit_events.csv",
    "mismatch_reservation": "3",
    "mismatch_cents": "3",
}


def load_config():
    cfg = configparser.ConfigParser(interpolation=None)
    ini = CORPUS / "config" / "quarry.ini"
    if ini.exists():
        # The ini carries a UTF-8 byte order mark; utf-8-sig drops it.
        cfg.read_string(ini.read_bytes().decode("utf-8-sig"))
    out = dict(DEFAULTS)
    for key in DEFAULTS:
        for section in ("seed", "fees"):
            if cfg.has_option(section, key):
                out[key] = cfg.get(section, key)
    return out


# ---------------------------------------------------------------------------
# Readers: each file's encoding is explicit.
# ---------------------------------------------------------------------------
def read_utf8(rel):
    return (CORPUS / rel).read_bytes().decode("utf-8")


def read_utf8_bom(rel):
    # tools.csv starts with a UTF-8 byte order mark.
    return (CORPUS / rel).read_bytes().decode("utf-8-sig")


def read_latin1(rel):
    return (CORPUS / rel).read_bytes().decode("latin-1")


def read_utf16le_bom(rel):
    raw = (CORPUS / rel).read_bytes()
    if raw[:2] != b"\xff\xfe":
        raise SystemExit(f"{rel}: expected a UTF-16LE byte order mark")
    return raw[2:].decode("utf-16-le")


def csv_rows(text):
    return list(csv.DictReader(io.StringIO(text, newline="")))


def parse_iso(text):
    return dt.datetime.strptime(text, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc)


# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------
def apply_schema_and_migrations(con, cfg):
    con.executescript(read_utf8(cfg["schema"]))
    applied = []
    for path in sorted((CORPUS / cfg["migrations_dir"]).glob("*.sql")):
        # The first line of each migration says whether it runs after schema.sql.
        # Migrations marked "apply: no" are history only.
        first = path.read_bytes().split(b"\n", 1)[0].decode("utf-8", "replace")
        if "apply: after-schema" in first:
            con.executescript(path.read_bytes().decode("utf-8"))
            applied.append(path.name)
    return applied


def load_members(con, cfg):
    rows = csv_rows(read_latin1(cfg["members_latin1"])) + csv_rows(read_utf16le_bom(cfg["members_utf16"]))
    for r in rows:
        json.loads(r["prefs_json"])  # must be valid JSON; stored as the exact text
        con.execute(
            "INSERT INTO members (id, handle, display, tier, joined_at, prefs_json) VALUES (?, ?, ?, ?, ?, ?)",
            (int(r["id"]), r["handle"], r["display"], int(r["tier"]), r["joined_at"], r["prefs_json"]),
        )
    return len(rows)


def load_tools(con, cfg):
    rows = csv_rows(read_utf8_bom(cfg["tools"]))
    assets = []
    for r in rows:
        widget = r["widget"] or None  # empty means NULL: the frontend falls back to the default widget
        con.execute(
            "INSERT INTO tools (id, name, tool_class, location, retired, widget) VALUES (?, ?, ?, ?, ?, ?)",
            (int(r["id"]), r["name"], int(r["tool_class"]), r["location"], int(r["retired"]), widget),
        )
        if r["photo"]:
            photo = CORPUS / "db" / "seeds" / r["photo"]
            data = photo.read_bytes()  # raises if the asset is missing
            if not data.startswith(PNG_SIGNATURE):
                raise SystemExit(f"{r['photo']}: not a PNG")
            assets.append({"tool": int(r["id"]), "file": r["photo"], "sha256": hashlib.sha256(data).hexdigest()})
    return rows, assets


def load_reservations(con, cfg, tools, members):
    tool_class = {int(t["id"]): int(t["tool_class"]) for t in tools}
    member_tier = {mid: (tier, handle) for mid, handle, tier in con.execute("SELECT id, handle, tier FROM members")}
    mismatch_id = int(cfg["mismatch_reservation"])
    mismatch_cents = int(cfg["mismatch_cents"])
    rows = csv_rows(read_utf8(cfg["reservations"]))
    for r in rows:
        rid = int(r["id"])
        tid = int(r["tool_id"])
        mid = int(r["member_id"])
        minutes = int(r["minutes"])
        flags = int(r["flags"])
        start = parse_iso(r["starts_at"])
        end = parse_iso(r["ends_at"])
        if math.ceil((end - start).total_seconds() / 60) != minutes:
            raise SystemExit(f"reservation {rid}: minutes does not match starts_at..ends_at")
        tier, handle = member_tier[mid]
        fee = fee_quote(tool_class[tid], minutes, tier, flags)
        if fee < 0:
            raise SystemExit(f"reservation {rid}: fee error {fee}")
        con.execute(
            "INSERT INTO reservations (id, tool_id, member_id, starts_at, ends_at, minutes, flags, fee_cents, cancelled) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)",
            (rid, tid, mid, r["starts_at"], r["ends_at"], minutes, flags, fee),
        )
        amount = fee
        if rid == mismatch_id:
            # Deliberate: the ledger row is short for this reservation (member 4, "marta").
            if handle != "marta":
                raise SystemExit("the deliberate mismatch must belong to member marta (id 4)")
            amount = fee - mismatch_cents
        con.execute(
            "INSERT INTO fee_ledger (reservation_id, member_id, amount_cents, recorded_at, source) "
            "VALUES (?, ?, ?, ?, 'server')",
            (rid, mid, amount, r["booked_at"]),
        )
        if int(r["cancelled"]):
            # The cancellation trigger writes the refund row and the audit event.
            con.execute("UPDATE reservations SET cancelled = 1 WHERE id = ?", (rid,))
    return len(rows)


def load_settings(con, cfg):
    rows = csv_rows(read_utf8(cfg["settings"]))
    keys = {r["key"] for r in rows}
    if keys != SETTINGS_KEYS or len(rows) != len(SETTINGS_KEYS):
        raise SystemExit(f"settings must be exactly {sorted(SETTINGS_KEYS)}")
    for r in rows:
        con.execute("INSERT INTO settings (key, value) VALUES (?, ?)", (r["key"], r["value"]))
    return len(rows)


def load_audit(con, cfg, asset_events):
    rows = csv_rows(read_utf8(cfg["audit_events"]))
    for r in rows:
        json.loads(r["payload"])
        con.execute(
            "INSERT INTO audit_events (id, at, kind, payload) VALUES (?, ?, ?, ?)",
            (int(r["id"]), r["at"], r["kind"], r["payload"]),
        )
    for a in asset_events:
        con.execute(
            "INSERT INTO audit_events (kind, payload) VALUES ('seed.asset', ?)",
            (json.dumps(a, sort_keys=True),),
        )
    return len(rows) + len(asset_events)


# ---------------------------------------------------------------------------
def main(argv):
    if len(argv) != 2:
        print("usage: python tools/seed.py <db path>", file=sys.stderr)
        return 2
    db = Path(argv[1])
    if db.exists():
        print(f"refusing to overwrite {db}", file=sys.stderr)
        return 2
    db.parent.mkdir(parents=True, exist_ok=True)
    cfg = load_config()

    con = sqlite3.connect(str(db))
    try:
        applied = apply_schema_and_migrations(con, cfg)
        n_members = load_members(con, cfg)
        tool_rows, assets = load_tools(con, cfg)
        # Audit rows carry explicit ids, so they go in before the cancel trigger adds its own.
        n_audit = load_audit(con, cfg, assets)
        n_res = load_reservations(con, cfg, tool_rows, None)
        n_settings = load_settings(con, cfg)
        bad = con.execute("PRAGMA foreign_key_check").fetchall()
        if bad:
            raise SystemExit(f"foreign key problems: {bad[:5]}")
        con.commit()
    except BaseException:
        con.close()
        db.unlink()  # remove the partial file this run created
        raise
    con.close()
    print(f"created {db}")
    print(f"  migrations applied after schema.sql: {', '.join(applied) or 'none'}")
    print(f"  members {n_members}, tools {len(tool_rows)}, reservations {n_res}, "
          f"settings {n_settings}, audit events {n_audit}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
