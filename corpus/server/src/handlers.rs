//! Named handlers behind a trait object registry. Routes look them up by string at runtime.

use std::collections::HashMap;
use std::sync::OnceLock;

use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use rusqlite::Connection;
use serde_json::{json, Value};

use crate::api_types::ApiError;

/// A refusal: the HTTP status and the `ApiError` body.
pub struct Failure {
    pub status: StatusCode,
    pub body: ApiError,
}

impl Failure {
    pub fn new(status: StatusCode, code: i64, error: impl Into<String>) -> Self {
        Failure {
            status,
            body: ApiError {
                error: error.into(),
                code,
            },
        }
    }
}

impl IntoResponse for Failure {
    fn into_response(self) -> Response {
        (self.status, Json(self.body)).into_response()
    }
}

impl From<rusqlite::Error> for Failure {
    fn from(err: rusqlite::Error) -> Self {
        Failure::new(
            StatusCode::INTERNAL_SERVER_ERROR,
            500,
            format!("database: {err} ({})", here!()),
        )
    }
}

pub trait Handler: Send + Sync {
    fn name(&self) -> &'static str;
    fn run(&self, conn: &Connection, args: &HashMap<String, String>) -> Result<Value, Failure>;
}

struct Health;

impl Handler for Health {
    fn name(&self) -> &'static str {
        "health"
    }
    fn run(&self, _conn: &Connection, _args: &HashMap<String, String>) -> Result<Value, Failure> {
        Ok(json!({"ok": true, "service": "server", "feeVersion": quarry_fees::version()}))
    }
}

struct Quote;

impl Handler for Quote {
    fn name(&self) -> &'static str {
        "quote"
    }
    fn run(&self, _conn: &Connection, args: &HashMap<String, String>) -> Result<Value, Failure> {
        let class = arg_u32(args, "class")?;
        let minutes = arg_u32(args, "minutes")?;
        let tier = arg_u32(args, "tier")?;
        let flags = if args.contains_key("flags") {
            arg_u32(args, "flags")?
        } else {
            0
        };
        let cents = quarry_fees::quote(class, minutes, tier, flags);
        if cents < 0 {
            return Err(Failure::new(
                StatusCode::UNPROCESSABLE_ENTITY,
                cents,
                format!("the fee rule refused the input ({})", here!()),
            ));
        }
        Ok(json!({ "feeCents": cents }))
    }
}

fn arg_u32(args: &HashMap<String, String>, key: &str) -> Result<u32, Failure> {
    args.get(key)
        .and_then(|v| v.parse::<u32>().ok())
        .ok_or_else(|| {
            Failure::new(
                StatusCode::BAD_REQUEST,
                -15,
                format!("{key} must be a whole number ({})", here!()),
            )
        })
}

static REGISTRY: OnceLock<Vec<Box<dyn Handler>>> = OnceLock::new();

fn registry() -> &'static [Box<dyn Handler>] {
    REGISTRY.get_or_init(|| vec![Box::new(Health) as Box<dyn Handler>, Box::new(Quote)])
}

/// Runs the handler registered under `name`.
pub fn dispatch(
    name: &str,
    conn: &Connection,
    args: &HashMap<String, String>,
) -> Result<Value, Failure> {
    let handler = registry()
        .iter()
        .find(|h| h.name() == name)
        .ok_or_else(|| {
            Failure::new(
                StatusCode::NOT_FOUND,
                -14,
                format!("no handler {name} ({})", here!()),
            )
        })?;
    handler.run(conn, args)
}
