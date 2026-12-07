//! Booking rules: the seven checks of `POST /api/reservations`, cancellation, availability, balance.

use axum::http::StatusCode;
use rusqlite::{params, Connection, OptionalExtension, TransactionBehavior};
use serde_json::{json, Value};

use crate::api_types::{NewReservation, Reservation};
use crate::db::{self, ReservationRow};
use crate::handlers::Failure;
use crate::timeutil;

const SLOT_MINUTES: i64 = 15;
const FIRST_SLOT_MINUTE: i64 = 8 * 60;
const SLOT_COUNT: i64 = 56; // 08:00 through 21:45
const DAY_SECONDS: i64 = 86_400;

/// Active reservations a tier may hold.
pub fn quota(tier: i64) -> Option<i64> {
    match tier {
        0 => Some(3),
        1 => Some(5),
        2 => Some(10),
        _ => None,
    }
}

/// Out-of-range values become `u32::MAX`, which the fee rule then refuses with its own code.
fn clamp(v: i64) -> u32 {
    u32::try_from(v).unwrap_or(u32::MAX)
}

/// Runs the booking checks in contract order. Checks 6, 7 and the insert share one IMMEDIATE transaction.
pub fn book(conn: &mut Connection, body: &[u8]) -> Result<(StatusCode, Reservation), Failure> {
    let bad =
        |msg: &str| Failure::new(StatusCode::BAD_REQUEST, -15, format!("{msg} ({})", here!()));

    // 1: body parses, timestamps have the exact format
    let req: NewReservation =
        serde_json::from_slice(body).map_err(|e| bad(&format!("body does not parse: {e}")))?;
    let starts = timeutil::parse_utc(&req.starts_at)
        .ok_or_else(|| bad("startsAt must be YYYY-MM-DDTHH:MM:SSZ"))?;
    let ends = timeutil::parse_utc(&req.ends_at)
        .ok_or_else(|| bad("endsAt must be YYYY-MM-DDTHH:MM:SSZ"))?;

    // 2: the tool and the member exist
    let tool = conn
        .query_row(
            "SELECT tool_class, retired FROM tools WHERE id = ?1",
            [req.tool_id],
            |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?)),
        )
        .optional()?;
    let member_tier = conn
        .query_row(
            "SELECT tier FROM members WHERE id = ?1",
            [req.member_id],
            |r| r.get::<_, i64>(0),
        )
        .optional()?;
    let (tool_class, retired) = tool.ok_or_else(|| {
        Failure::new(
            StatusCode::NOT_FOUND,
            -14,
            format!("no tool {} ({})", req.tool_id, here!()),
        )
    })?;
    let tier = member_tier.ok_or_else(|| {
        Failure::new(
            StatusCode::NOT_FOUND,
            -14,
            format!("no member {} ({})", req.member_id, here!()),
        )
    })?;

    // 3: the tool is not retired
    if retired != 0 {
        return Err(Failure::new(
            StatusCode::CONFLICT,
            -11,
            format!("tool {} is retired", req.tool_id),
        ));
    }

    // 4: endsAt is after startsAt
    if ends <= starts {
        return Err(bad("endsAt must be after startsAt"));
    }
    let minutes = (ends - starts + 59) / 60;

    // 5: the fee rule gives a fee
    let fee = quarry_fees::quote(
        clamp(tool_class),
        clamp(minutes),
        clamp(tier),
        clamp(req.flags),
    );
    if fee < 0 {
        return Err(Failure::new(
            StatusCode::UNPROCESSABLE_ENTITY,
            fee,
            format!("the fee rule refused the reservation ({})", here!()),
        ));
    }

    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;

    // 6: no active reservation of the same tool overlaps [startsAt, endsAt)
    let clash: Option<i64> = tx
        .query_row(
            "SELECT id FROM reservations
             WHERE tool_id = ?1 AND cancelled = 0 AND starts_at < ?3 AND ends_at > ?2
             LIMIT 1",
            params![req.tool_id, req.starts_at, req.ends_at],
            |r| r.get(0),
        )
        .optional()?;
    if let Some(other) = clash {
        return Err(Failure::new(
            StatusCode::CONFLICT,
            -10,
            format!("overlaps reservation {other}"),
        ));
    }

    // 7: the member has fewer active reservations than the tier allows
    let active: i64 = tx.query_row(
        "SELECT COUNT(*) FROM reservations WHERE member_id = ?1 AND cancelled = 0",
        [req.member_id],
        |r| r.get(0),
    )?;
    let limit = quota(tier).unwrap_or(0);
    if active >= limit {
        return Err(Failure::new(
            StatusCode::UNPROCESSABLE_ENTITY,
            -12,
            format!("member holds {active} of {limit} places for tier {tier}"),
        ));
    }

    tx.execute(
        "INSERT INTO reservations (tool_id, member_id, starts_at, ends_at, minutes, flags, fee_cents, cancelled)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 0)",
        params![req.tool_id, req.member_id, req.starts_at, req.ends_at, minutes, req.flags, fee],
    )?;
    let id = tx.last_insert_rowid();
    tx.execute(
        "INSERT INTO fee_ledger (reservation_id, member_id, amount_cents, recorded_at, source)
         VALUES (?1, ?2, ?3, strftime('%Y-%m-%dT%H:%M:%SZ', 'now'), 'server')",
        params![id, req.member_id, fee],
    )?;
    tx.commit()?;

    Ok((
        StatusCode::CREATED,
        Reservation {
            id,
            tool_id: req.tool_id,
            member_id: req.member_id,
            starts_at: req.starts_at,
            ends_at: req.ends_at,
            minutes,
            flags: req.flags,
            fee_cents: fee,
            cancelled: false,
        },
    ))
}

/// Cancels a reservation; the database trigger writes the refund.
pub fn cancel(conn: &mut Connection, id: i64) -> Result<Reservation, Failure> {
    let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
    let state: Option<i64> = tx
        .query_row(
            "SELECT cancelled FROM reservations WHERE id = ?1",
            [id],
            |r| r.get(0),
        )
        .optional()?;
    match state {
        None => {
            return Err(Failure::new(
                StatusCode::NOT_FOUND,
                -14,
                format!("no reservation {id}"),
            ))
        }
        Some(1) => {
            return Err(Failure::new(
                StatusCode::CONFLICT,
                -13,
                format!("reservation {id} already cancelled"),
            ))
        }
        Some(_) => {}
    }
    tx.execute("UPDATE reservations SET cancelled = 1 WHERE id = ?1", [id])?;
    let reservation = db::fetch_one::<ReservationRow>(&tx, db::RESERVATION_ONE_SQL, [id])?
        .ok_or_else(|| Failure::new(StatusCode::NOT_FOUND, -14, format!("no reservation {id}")))?;
    tx.commit()?;
    Ok(reservation)
}

/// The 15-minute slots of one UTC day that no active reservation overlaps.
pub fn availability(conn: &Connection, tool_id: i64, day: &str) -> Result<Value, Failure> {
    let day_start = timeutil::parse_day(day)
        .ok_or_else(|| Failure::new(StatusCode::BAD_REQUEST, -15, "day must be YYYY-MM-DD"))?;
    let retired = conn
        .query_row("SELECT retired FROM tools WHERE id = ?1", [tool_id], |r| {
            r.get::<_, i64>(0)
        })
        .optional()?;
    match retired {
        None => {
            return Err(Failure::new(
                StatusCode::NOT_FOUND,
                -14,
                format!("no tool {tool_id}"),
            ))
        }
        Some(1) => {
            return Err(Failure::new(
                StatusCode::CONFLICT,
                -11,
                format!("tool {tool_id} is retired"),
            ))
        }
        Some(_) => {}
    }

    let from = timeutil::format_utc(day_start);
    let to = timeutil::format_utc(day_start + DAY_SECONDS);
    let mut stmt = conn.prepare(
        "SELECT starts_at, ends_at FROM reservations
         WHERE tool_id = ?1 AND cancelled = 0 AND starts_at < ?3 AND ends_at > ?2",
    )?;
    let rows: Vec<(String, String)> = stmt
        .query_map(params![tool_id, from, to], |r| Ok((r.get(0)?, r.get(1)?)))?
        .collect::<rusqlite::Result<_>>()?;
    let spans: Vec<(i64, i64)> = rows
        .iter()
        .filter_map(|(s, e)| Some((timeutil::parse_utc(s)?, timeutil::parse_utc(e)?)))
        .collect();

    let free: Vec<String> = (0..SLOT_COUNT)
        .map(|i| FIRST_SLOT_MINUTE + i * SLOT_MINUTES)
        .filter_map(|minute| {
            let start = day_start + minute * 60;
            let end = start + SLOT_MINUTES * 60;
            let taken = spans.iter().any(|&(s, e)| s < end && e > start);
            (!taken).then(|| format!("{:02}:{:02}", minute / 60, minute % 60))
        })
        .collect();
    Ok(json!({ "toolId": tool_id, "day": day, "freeSlots": free }))
}

/// The sum of a member's ledger rows.
pub fn balance(conn: &Connection, member_id: i64) -> Result<Value, Failure> {
    let members: i64 = conn.query_row(
        "SELECT COUNT(*) FROM members WHERE id = ?1",
        [member_id],
        |r| r.get(0),
    )?;
    if members == 0 {
        return Err(Failure::new(
            StatusCode::NOT_FOUND,
            -14,
            format!("no member {member_id}"),
        ));
    }
    let sum: i64 = conn.query_row(
        "SELECT COALESCE(SUM(amount_cents), 0) FROM fee_ledger WHERE member_id = ?1",
        [member_id],
        |r| r.get(0),
    )?;
    Ok(json!({ "memberId": member_id, "balanceCents": sum }))
}
