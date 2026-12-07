//! Wire types. `server/build.rs` reads this file as text and writes the TypeScript twin, so every
//! struct stays in the plain `pub struct Name {` / `pub field: Type,` / `}` shape.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Tool {
    pub id: i64,
    pub name: String,
    pub tool_class: i64,
    pub location: String,
    pub widget: Option<String>,
    pub active_reservations: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Member {
    pub id: i64,
    pub handle: String,
    pub display: String,
    pub tier: i64,
    pub prefs: serde_json::Value,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Reservation {
    pub id: i64,
    pub tool_id: i64,
    pub member_id: i64,
    pub starts_at: String,
    pub ends_at: String,
    pub minutes: i64,
    pub flags: i64,
    pub fee_cents: i64,
    pub cancelled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NewReservation {
    pub tool_id: i64,
    pub member_id: i64,
    pub starts_at: String,
    pub ends_at: String,
    pub flags: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ApiError {
    pub error: String,
    pub code: i64,
}

#[cfg(test)]
mod tests {
    #[test]
    fn committed_ts_names_every_struct() {
        let ts = include_str!("../../web/src/generated/api-types.ts");
        for name in [
            "Tool",
            "Member",
            "Reservation",
            "NewReservation",
            "ApiError",
        ] {
            assert!(
                ts.contains(&format!("export interface {name} {{")),
                "{name}"
            );
        }
    }
}
