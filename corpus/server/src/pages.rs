//! `GET /pages/{name}`: a server-rendered page with the bootstrap JSON injected.

use std::path::PathBuf;

use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::response::{Html, IntoResponse, Response};
use serde_json::json;

use crate::db::{self, ToolRow};
use crate::settings::SettingKeys;
use crate::{templates, AppState};

const NOT_FOUND_PAGE: &str = r#"<!DOCTYPE html>
<html><head><title>Not found</title></head>
<body><h1>Not found</h1>
<script>console.warn("no such page: " + location.pathname);</script>
</body></html>"#;

fn templates_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("templates")
}

pub async fn page(State(st): State<AppState>, Path(name): Path<String>) -> Response {
    if name.is_empty() || !name.bytes().all(|b| b.is_ascii_lowercase() || b == b'-') {
        return (StatusCode::NOT_FOUND, Html(NOT_FOUND_PAGE)).into_response();
    }
    let Ok(mut template) = std::fs::read_to_string(templates_dir().join(format!("{name}.html")))
    else {
        return (StatusCode::NOT_FOUND, Html(NOT_FOUND_PAGE)).into_response();
    };

    let (settings, tools) = {
        let conn = st.lock();
        let settings = db::settings(&conn).clone();
        let tools = db::fetch_all::<ToolRow>(&conn, db::TOOLS_SQL, []).unwrap_or_default();
        (settings, tools)
    };

    let payload = json!({
        "settings": settings,
        "tools": tools,
        "requests": crate::requests_seen(),
    });
    // `</` becomes `<\/` so no JSON string can close the script element.
    let json_text = serde_json::to_string(&payload)
        .expect("payload serializes")
        .replace("</", "<\\/");
    let bootstrap =
        format!("<script type=\"application/json\" id=\"bootstrap\">{json_text}</script>");

    if !template.contains("{{{bootstrap}}}") {
        if template.contains("</body>") {
            template = template.replacen("</body>", "{{{bootstrap}}}</body>", 1);
        } else {
            template.push_str("{{{bootstrap}}}");
        }
    }

    let title = settings
        .get(SettingKeys::APP_TITLE)
        .cloned()
        .unwrap_or_default();
    let html = templates::render(&template, &|key: &str| -> Option<String> {
        match key {
            "app.title" => Some(title.clone()),
            "page.name" => Some(name.clone()),
            "server.version" => Some(env!("CARGO_PKG_VERSION").to_string()),
            "bootstrap" => Some(bootstrap.clone()),
            _ => None,
        }
    });
    Html(html).into_response()
}
