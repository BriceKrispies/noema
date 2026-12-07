-- Quarry database schema (SQLite 3, JSON1 available).
-- Single source of truth for the table layout. Read at build time by:
--   * server/      include_str!("../../db/schema.sql") and applied on startup
--   * dotnet/      Quarry.SchemaGen source generator (AdditionalFiles) -> row records
--   * tools/seed.py  applies it before loading seeds
-- Changing a column here changes generated code in two other languages.

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS members (
    id          INTEGER PRIMARY KEY,
    handle      TEXT    NOT NULL UNIQUE,
    display     TEXT    NOT NULL,
    tier        INTEGER NOT NULL DEFAULT 0 CHECK (tier IN (0, 1, 2)),
    joined_at   TEXT    NOT NULL,            -- ISO-8601 UTC, e.g. 2026-01-31T09:00:00Z
    prefs_json  TEXT    NOT NULL DEFAULT '{}' -- free-form JSON, read by the frontend only
);

CREATE TABLE IF NOT EXISTS tools (
    id          INTEGER PRIMARY KEY,
    name        TEXT    NOT NULL,
    tool_class  INTEGER NOT NULL CHECK (tool_class IN (0, 1, 2, 3)),
    location    TEXT    NOT NULL,
    retired     INTEGER NOT NULL DEFAULT 0,
    widget      TEXT                         -- frontend widget module name, resolved at runtime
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
    source          TEXT    NOT NULL         -- 'server' | 'trigger' | 'dotnet'
);

CREATE TABLE IF NOT EXISTS maintenance_logs (
    id          INTEGER PRIMARY KEY,
    tool_id     INTEGER NOT NULL REFERENCES tools(id),
    rule        TEXT    NOT NULL,            -- CLR type name of the rule that wrote it
    note        TEXT    NOT NULL,
    logged_at   TEXT    NOT NULL
);

CREATE TABLE IF NOT EXISTS settings (
    key         TEXT PRIMARY KEY,
    value       TEXT NOT NULL                -- always text; each reader parses it its own way
);

CREATE TABLE IF NOT EXISTS audit_events (
    id          INTEGER PRIMARY KEY,
    at          TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now')),
    kind        TEXT NOT NULL,
    payload     TEXT NOT NULL                -- JSON
);

-- A cancelled reservation writes a negative ledger row from inside the database,
-- so the ledger has a writer that no application code shows.
CREATE TRIGGER IF NOT EXISTS trg_reservation_cancel
AFTER UPDATE OF cancelled ON reservations
WHEN NEW.cancelled = 1 AND OLD.cancelled = 0
BEGIN
    INSERT INTO fee_ledger (reservation_id, member_id, amount_cents, recorded_at, source)
    VALUES (NEW.id, NEW.member_id, -NEW.fee_cents, strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), 'trigger');
    INSERT INTO audit_events (kind, payload)
    VALUES ('reservation.cancelled', json_object('id', NEW.id, 'refund', NEW.fee_cents));
END;

CREATE VIEW IF NOT EXISTS v_tool_availability AS
SELECT t.id                         AS tool_id,
       t.name                       AS name,
       t.tool_class                 AS tool_class,
       t.widget                     AS widget,
       COUNT(r.id)                  AS active_reservations
FROM tools t
LEFT JOIN reservations r ON r.tool_id = t.id AND r.cancelled = 0
WHERE t.retired = 0
GROUP BY t.id;
