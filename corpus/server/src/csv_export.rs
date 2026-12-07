//! CSV for utilization reports. RFC 4180 line endings, so every spreadsheet reads it.
#![allow(dead_code)]

/// One row per tool: id, name, reservation count, minutes.
pub fn utilization_csv(rows: &[(i64, String, i64, i64)]) -> String {
    let mut out = String::from("toolId,name,reservations,minutes");
    for (id, name, count, minutes) in rows {
        out.push_str("\r\n");
        out.push_str(&format!("{id},{},{count},{minutes}", quote_field(name)));
    }
    out.push_str("\r\n");
    out
}

fn quote_field(text: &str) -> String {
    if text.contains([',', '"', '\r', '\n']) {
        format!("\"{}\"", text.replace('"', "\"\""))
    } else {
        text.to_string()
    }
}
