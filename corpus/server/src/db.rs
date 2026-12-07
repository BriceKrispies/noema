//! Database access: the schema, the settings cache and the row mappers.

use std::collections::BTreeMap;
use std::sync::OnceLock;
use std::time::Duration;

use rusqlite::{Connection, Params, Row};

use crate::api_types::{Member, Reservation, Tool};

/// The one table definition, shared with the C# and Python areas.
pub const SCHEMA: &str = include_str!("../../db/schema.sql");

/// Tools with their location, through the availability view (retired tools are already hidden).
pub const TOOLS_SQL: &str = r#"
SELECT a.tool_id, a.name, a.tool_class, t.location, a.widget, a.active_reservations
FROM v_tool_availability AS a
JOIN tools AS t ON t.id = a.tool_id
ORDER BY a.tool_id; -- the view hides retired tools; this ';' ends the statement
"#;

pub const TOOL_ONE_SQL: &str = r#"
SELECT a.tool_id, a.name, a.tool_class, t.location, a.widget, a.active_reservations
FROM v_tool_availability AS a
JOIN tools AS t ON t.id = a.tool_id
WHERE a.tool_id = ?1
"#;

pub const MEMBER_ONE_SQL: &str = r#"
SELECT id, handle, display, tier, prefs_json FROM members WHERE id = ?1
"#;

pub const RESERVATION_ONE_SQL: &str = r#"
SELECT id, tool_id, member_id, starts_at, ends_at, minutes, flags, fee_cents, cancelled
FROM reservations WHERE id = ?1
"#;

/// Opens the database, applies the schema, and makes concurrent writers wait instead of failing.
pub fn open(path: &str) -> rusqlite::Result<Connection> {
    let conn = Connection::open(path)?;
    conn.busy_timeout(Duration::from_secs(10))?;
    // WAL lets the C# service read while a booking writes. synchronous stays FULL: every commit is durable.
    conn.execute_batch("PRAGMA synchronous = FULL;")?;
    let mode: String = conn.query_row("PRAGMA journal_mode = WAL", [], |r| r.get(0))?;
    if !mode.eq_ignore_ascii_case("wal") {
        return Err(rusqlite::Error::InvalidParameterName(format!("journal_mode is {mode}, expected wal")));
    }
    conn.execute_batch(SCHEMA)?;
    Ok(conn)
}

static SETTINGS: OnceLock<BTreeMap<String, String>> = OnceLock::new();

/// Settings are read once and never invalidated: a change made later stays invisible until restart.
pub fn settings(conn: &Connection) -> &'static BTreeMap<String, String> {
    SETTINGS.get_or_init(|| {
        let mut stmt = conn
            .prepare("SELECT key, value FROM settings")
            .expect("prepare settings");
        let rows = stmt
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
            .expect("query settings");
        let map: BTreeMap<String, String> = rows.map(|r| r.expect("settings row")).collect();
        map
    })
}

/// How a row type maps a query row into its wire type.
pub trait FromRow {
    type Row;
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self::Row>;
}

pub struct ToolRow;
pub struct MemberRow;
pub struct ReservationRow;

impl FromRow for ToolRow {
    type Row = Tool;
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Tool> {
        Ok(Tool {
            id: row.get(0)?,
            name: row.get(1)?,
            tool_class: row.get(2)?,
            location: row.get(3)?,
            widget: row.get(4)?,
            active_reservations: row.get(5)?,
        })
    }
}

impl FromRow for MemberRow {
    type Row = Member;
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Member> {
        let prefs_text: String = row.get(4)?;
        Ok(Member {
            id: row.get(0)?,
            handle: row.get(1)?,
            display: row.get(2)?,
            tier: row.get(3)?,
            prefs: serde_json::from_str(&prefs_text).unwrap_or(serde_json::Value::Null),
        })
    }
}

impl FromRow for ReservationRow {
    type Row = Reservation;
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Reservation> {
        Ok(Reservation {
            id: row.get(0)?,
            tool_id: row.get(1)?,
            member_id: row.get(2)?,
            starts_at: row.get(3)?,
            ends_at: row.get(4)?,
            minutes: row.get(5)?,
            flags: row.get(6)?,
            fee_cents: row.get(7)?,
            cancelled: row.get::<_, i64>(8)? != 0,
        })
    }
}

pub fn fetch_all<R: FromRow>(
    conn: &Connection,
    sql: &str,
    params: impl Params,
) -> rusqlite::Result<Vec<R::Row>> {
    let mut stmt = conn.prepare(sql)?;
    let rows = stmt.query_map(params, R::from_row)?;
    rows.collect()
}

pub fn fetch_one<R: FromRow>(
    conn: &Connection,
    sql: &str,
    params: impl Params,
) -> rusqlite::Result<Option<R::Row>> {
    let mut stmt = conn.prepare(sql)?;
    let mut rows = stmt.query_map(params, R::from_row)?;
    rows.next().transpose()
}
