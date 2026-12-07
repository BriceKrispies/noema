//! Quarry server: bookings, fees, the database and the frontend pages.

#[macro_use]
mod util;
mod api_types;
mod booking;
mod csv_export;
mod db;
mod handlers;
mod pages;
mod routes;
mod settings;
#[rustfmt::skip]
mod templates;
mod timeutil;

use std::sync::{Arc, Mutex, MutexGuard};

use axum::extract::Request;
use axum::middleware::{self, Next};
use axum::response::{Redirect, Response};
use axum::routing::get;
use axum::Router;
use rusqlite::Connection;
use tower_http::services::ServeDir;

include!(concat!(env!("OUT_DIR"), "/api_generated.rs"));

/// Requests seen since start. Deliberately a `static mut` written by one middleware.
static mut REQUESTS: u64 = 0;

#[derive(Clone)]
pub struct AppState {
    pub db: Arc<Mutex<Connection>>,
}

impl AppState {
    /// Locks the connection. A poisoned lock is recovered rather than propagated.
    pub fn lock(&self) -> MutexGuard<'_, Connection> {
        self.db
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }
}

pub fn requests_seen() -> u64 {
    // SAFETY: a plain read of a counter written only by `count_requests`.
    unsafe { REQUESTS }
}

async fn count_requests(req: Request, next: Next) -> Response {
    unsafe { REQUESTS += 1 };
    next.run(req).await
}

#[cfg(windows)]
fn platform() -> &'static str {
    "windows"
}

#[cfg(not(windows))]
fn platform() -> &'static str {
    "unix"
}

#[tokio::main]
async fn main() {
    let db_path = std::env::var("QUARRY_DB").unwrap_or_else(|_| "quarry.db".to_string());
    let web_root = std::env::var("QUARRY_WEB_ROOT").unwrap_or_else(|_| "web".to_string());
    let port = std::env::var("QUARRY_PORT")
        .ok()
        .and_then(|v| v.parse::<u16>().ok())
        .unwrap_or(7410);

    let conn = db::open(&db_path).unwrap_or_else(|e| panic!("open {db_path}: {e}"));
    let db_bytes = std::fs::metadata(&db_path).map(|m| m.len()).unwrap_or(0);
    let state = AppState {
        db: Arc::new(Mutex::new(conn)),
    };

    let announce = async |port: u16| {
        eprintln!(
            "quarry-server on 127.0.0.1:{port} [{}] types={}",
            platform(),
            API_TYPE_NAMES.len()
        );
    };
    announce(port).await;
    eprintln!(
        "db {} · {}",
        util::größe_label(db_bytes),
        util::describe(Box::new(port))
    );
    eprintln!(
        "audit kinds: {}",
        util::audit_kinds().collect::<Vec<_>>().join(", ")
    );

    let app = Router::new()
        .merge(routes::api_router())
        .route("/pages/{name}", get(pages::page))
        .route(
            "/",
            get(|| async { Redirect::temporary("/app/index.html") }),
        )
        .nest_service("/app", ServeDir::new(web_root))
        .layer(middleware::from_fn(count_requests))
        .with_state(state);

    let listener = tokio::net::TcpListener::bind(("127.0.0.1", port))
        .await
        .unwrap_or_else(|e| panic!("bind port {port}: {e}"));
    axum::serve(listener, app).await.expect("serve");
}
