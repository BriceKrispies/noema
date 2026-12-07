//! JSON endpoints. The route table is a `macro_rules!` DSL so the path list reads like the contract.

use std::collections::HashMap;

use axum::body::Bytes;
use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};

use crate::booking;
use crate::db::{self, MemberRow, ReservationRow, ToolRow};
use crate::handlers::{self, Failure};
use crate::AppState;

/// `route_table!(router; GET "/path" => handler, ...)` chains `.route` calls.
macro_rules! route_table {
    (@verb GET $handler:path) => {
        get($handler)
    };
    (@verb POST $handler:path) => {
        post($handler)
    };
    ($router:expr; $($method:ident $path:literal => $handler:path),* $(,)?) => {
        $router $(.route($path, route_table!(@verb $method $handler)))*
    };
}

pub fn api_router() -> Router<AppState> {
    route_table!(Router::new();
        GET "/api/health" => health,
        GET "/api/tools" => list_tools,
        GET "/api/tools/{id}" => get_tool,
        GET "/api/tools/{id}/availability" => availability,
        GET "/api/members/{id}" => get_member,
        GET "/api/members/{id}/balance" => balance,
        GET "/api/reservations" => list_reservations,
        POST "/api/reservations" => create_reservation,
        POST "/api/reservations/{id}/cancel" => cancel_reservation,
        GET "/api/quote" => quote,
        GET "/api/settings" => settings,
    )
}

/// Ids in paths are parsed here so a malformed id answers the same 404 `ApiError` as an unknown one.
fn parse_id(raw: &str) -> Result<i64, Failure> {
    raw.parse::<i64>().map_err(|_| {
        Failure::new(
            StatusCode::NOT_FOUND,
            -14,
            format!("no record {raw} ({})", here!()),
        )
    })
}

async fn health(State(st): State<AppState>) -> Result<Response, Failure> {
    let conn = st.lock();
    Ok(Json(handlers::dispatch("health", &conn, &HashMap::new())?).into_response())
}

async fn list_tools(State(st): State<AppState>) -> Result<Response, Failure> {
    let conn = st.lock();
    let tools = db::fetch_all::<ToolRow>(&conn, db::TOOLS_SQL, [])?;
    Ok(Json(tools).into_response())
}

async fn get_tool(
    State(st): State<AppState>,
    Path(raw): Path<String>,
) -> Result<Response, Failure> {
    let id = parse_id(&raw)?;
    let conn = st.lock();
    let tool = db::fetch_one::<ToolRow>(&conn, db::TOOL_ONE_SQL, [id])?.ok_or_else(|| {
        Failure::new(
            StatusCode::NOT_FOUND,
            -14,
            format!("no tool {id} ({})", here!()),
        )
    })?;
    Ok(Json(tool).into_response())
}

async fn availability(
    State(st): State<AppState>,
    Path(raw): Path<String>,
    Query(args): Query<HashMap<String, String>>,
) -> Result<Response, Failure> {
    let id = parse_id(&raw)?;
    let day = args.get("day").cloned().unwrap_or_default();
    let conn = st.lock();
    Ok(Json(booking::availability(&conn, id, &day)?).into_response())
}

async fn get_member(
    State(st): State<AppState>,
    Path(raw): Path<String>,
) -> Result<Response, Failure> {
    let id = parse_id(&raw)?;
    let conn = st.lock();
    let member = db::fetch_one::<MemberRow>(&conn, db::MEMBER_ONE_SQL, [id])?.ok_or_else(|| {
        Failure::new(
            StatusCode::NOT_FOUND,
            -14,
            format!("no member {id} ({})", here!()),
        )
    })?;
    Ok(Json(member).into_response())
}

async fn balance(State(st): State<AppState>, Path(raw): Path<String>) -> Result<Response, Failure> {
    let id = parse_id(&raw)?;
    let conn = st.lock();
    Ok(Json(booking::balance(&conn, id)?).into_response())
}

async fn list_reservations(
    State(st): State<AppState>,
    Query(args): Query<HashMap<String, String>>,
) -> Result<Response, Failure> {
    let member: i64 = args
        .get("member")
        .and_then(|v| v.parse().ok())
        .ok_or_else(|| {
            Failure::new(
                StatusCode::BAD_REQUEST,
                -15,
                format!("member must be a whole number ({})", here!()),
            )
        })?;
    // Built by concatenation on purpose (bad practice). The value is already an i64, so this is not injectable.
    let sql = format!(
        "SELECT id, tool_id, member_id, starts_at, ends_at, minutes, flags, fee_cents, cancelled \
         FROM reservations WHERE member_id = {member} ORDER BY id"
    );
    let conn = st.lock();
    let rows = db::fetch_all::<ReservationRow>(&conn, &sql, [])?;
    Ok(Json(rows).into_response())
}

async fn create_reservation(State(st): State<AppState>, body: Bytes) -> Result<Response, Failure> {
    let (status, reservation) = {
        let mut conn = st.lock();
        booking::book(&mut conn, &body)?
    };
    // The log line is produced by an async block after the lock is released.
    let logged = async move {
        eprintln!(
            "booked reservation {} for member {}",
            reservation.id, reservation.member_id
        );
        reservation
    };
    let reservation = logged.await;
    Ok((status, Json(reservation)).into_response())
}

async fn cancel_reservation(
    State(st): State<AppState>,
    Path(raw): Path<String>,
) -> Result<Response, Failure> {
    let id = parse_id(&raw)?;
    let reservation = {
        let mut conn = st.lock();
        booking::cancel(&mut conn, id)?
    };
    Ok(Json(reservation).into_response())
}

async fn quote(
    State(st): State<AppState>,
    Query(args): Query<HashMap<String, String>>,
) -> Result<Response, Failure> {
    let conn = st.lock();
    Ok(Json(handlers::dispatch("quote", &conn, &args)?).into_response())
}

async fn settings(State(st): State<AppState>) -> Response {
    let conn = st.lock();
    Json(db::settings(&conn)).into_response()
}
