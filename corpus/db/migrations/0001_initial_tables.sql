-- apply: no (history: the first cut, before any deployment that kept data)
-- Quarry 0001: the first tables. Later migrations add widget, prefs_json, the
-- audit table and the cancellation trigger. Kept as documentation; seed.py does
-- not run this file because schema.sql already describes the final layout.

CREATE TABLE IF NOT EXISTS members (
    id          INTEGER PRIMARY KEY,
    handle      TEXT    NOT NULL UNIQUE,
    display     TEXT    NOT NULL,
    tier        INTEGER NOT NULL DEFAULT 0 CHECK (tier IN (0, 1, 2)),
    joined_at   TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS tools (
    id          INTEGER PRIMARY KEY,
    name        TEXT    NOT NULL,
    tool_class  INTEGER NOT NULL CHECK (tool_class IN (0, 1, 2, 3)),
    location    TEXT    NOT NULL,
    retired     INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS reservations (
    id          INTEGER PRIMARY KEY,
    tool_id     INTEGER NOT NULL REFERENCES tools(id),
    member_id   INTEGER NOT NULL REFERENCES members(id),
    starts_at   TEXT    NOT NULL,
    ends_at     TEXT    NOT NULL,
    minutes     INTEGER NOT NULL,
    flags       INTEGER NOT NULL DEFAULT 0,
    fee_cents   INTEGER NOT NULL,
    cancelled   INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS fee_ledger (
    id              INTEGER PRIMARY KEY,
    reservation_id  INTEGER NOT NULL REFERENCES reservations(id),
    member_id       INTEGER NOT NULL REFERENCES members(id),
    amount_cents    INTEGER NOT NULL,
    recorded_at     TEXT    NOT NULL,
    source          TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS settings (
    key         TEXT PRIMARY KEY,
    value       TEXT NOT NULL
);
