//! Startup timeline: named marks in wall-clock microseconds since the Unix epoch, so a launcher that notes its own
//! time before it starts the process can measure process start too.  Off unless `NOEMA_STARTUP_TRACE` names a file;
//! when it does, the window writes the marks there (one `name microseconds` line each) once the first driven input
//! has been presented, and closes.  Marks are cheap and never read the program.

use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

static MARKS: Mutex<Vec<(&'static str, u128)>> = Mutex::new(Vec::new());

/// Whether startup timing is on (`NOEMA_STARTUP_TRACE` is set).
pub fn enabled() -> bool { std::env::var_os("NOEMA_STARTUP_TRACE").is_some() }

/// Record `name` now, the first time only.
pub fn mark(name: &'static str) {
    if !enabled() { return; }
    let t = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_micros()).unwrap_or(0);
    let mut m = MARKS.lock().unwrap();
    if !m.iter().any(|(n, _)| *n == name) { m.push((name, t)); }
}

/// Whether `name` was recorded.
pub fn has(name: &str) -> bool { MARKS.lock().unwrap().iter().any(|(n, _)| *n == name) }

/// Write the marks to the file `NOEMA_STARTUP_TRACE` names.
pub fn write() {
    if let Some(p) = std::env::var_os("NOEMA_STARTUP_TRACE") {
        let text: String = MARKS.lock().unwrap().iter().map(|(n, t)| format!("{n} {t}\n")).collect();
        if let Err(e) = std::fs::write(&p, text) { eprintln!("startup trace: {e}"); }
    }
}
