//! Host telemetry (WG-6833): spans and attributes in the JSON Lines schema of docs/telemetry.md (version 1), so the
//! host's trace merges with the other Noema tools' traces of a run.  The spans are the host's startup (process main,
//! app init, the graphics device, the window, the first frame, the first driven input) and are recorded once each.
//!
//! On when the command line has `--telemetry=PATH` (taken out by [`init`] before the arguments are read), or when the
//! process runs inside a run of the run journal (`NOEMA_RUN_DIR` set, `NOEMA_JOURNAL` not `off`): then its trace is
//! the next free `NN-noema-app.jsonl` of that folder.  Off otherwise, and off a span or mark costs one relaxed load of
//! a flag.  Records are kept in memory and written by [`finish`] (the window calls it when it closes).  Telemetry
//! never reads or changes the program: traces, transcripts and frames are the same with it on or off.
//!
//! Times are nanoseconds since [`init`] (a monotonic clock); the header's `epoch_ns` is the wall clock at t = 0, so a
//! launcher that notes its own wall time before starting the process measures process start too.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

struct Tel {
    path: String,
    head: String,
    buf: String,
    next: u64,
    names: Vec<&'static str>,
}

static ON: AtomicBool = AtomicBool::new(false);
static TEL: Mutex<Option<Tel>> = Mutex::new(None);
static T0: OnceLock<Instant> = OnceLock::new();

fn esc(s: &str) -> String {
    let mut o = String::with_capacity(s.len() + 2);
    o.push('"');
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

/// The trace file of this process inside the run journal's current run, reserved with an exclusive create.
fn journal_file() -> Option<(String, Option<String>)> {
    if std::env::var("NOEMA_JOURNAL").map(|v| v == "off").unwrap_or(false) { return None; }
    let dir = std::path::PathBuf::from(std::env::var("NOEMA_RUN_DIR").ok().filter(|d| !d.is_empty())?);
    if !dir.is_dir() { return None; }
    let top = std::fs::read_dir(&dir).ok()?.flatten()
        .filter_map(|e| { let n = e.file_name().to_string_lossy().into_owned(); n.ends_with(".jsonl").then(|| n.split('-').next()?.parse::<u32>().ok()).flatten() })
        .max().unwrap_or(0);
    (1..=64u32).find_map(|i| {
        let p = dir.join(format!("{:02}-noema-app.jsonl", top + i));
        std::fs::OpenOptions::new().write(true).create_new(true).open(&p).ok()?;
        Some((p.to_string_lossy().into_owned(), dir.file_name().map(|n| n.to_string_lossy().into_owned())))
    })
}

/// Take `--telemetry=PATH` out of `args` and start recording when it, or a run of the run journal, asks for it.
pub fn init(args: Vec<String>) -> Vec<String> {
    let t0 = *T0.get_or_init(Instant::now);
    let mut path = None;
    let rest: Vec<String> = args.into_iter().filter(|a| match a.strip_prefix("--telemetry=") {
        Some(p) => { path = Some(p.to_string()); false }
        None => true,
    }).collect();
    let target = match path { Some(p) => Some((p, None)), None => journal_file() };
    if let Some((path, run)) = target {
        let epoch = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0)
            .saturating_sub(t0.elapsed().as_nanos());
        let runf = run.map(|r| format!(",\"run\":{}", esc(&r))).unwrap_or_default();
        let head = format!("{{\"schema\":\"noema-telemetry\",\"version\":1,\"unit\":\"ns\",\"clock\":\"Instant\",\"pid\":{},\"epoch_ns\":{epoch},\"process\":\"noema-app\"{runf}}}\n", std::process::id());
        *TEL.lock().unwrap() = Some(Tel { path, head, buf: String::new(), next: 1, names: Vec::new() });
        ON.store(true, Ordering::Release);
    }
    rest
}

/// Whether telemetry is on.
#[inline]
pub fn enabled() -> bool { ON.load(Ordering::Relaxed) }

/// Nanoseconds since recording started (0 when off).
pub fn now() -> u128 { T0.get().map(|t| t.elapsed().as_nanos()).unwrap_or(0) }

/// A small number for the calling thread, stable for the process.
fn tid() -> u64 {
    use std::sync::atomic::AtomicU64;
    static NEXT: AtomicU64 = AtomicU64::new(1);
    thread_local!(static ID: u64 = NEXT.fetch_add(1, Ordering::Relaxed));
    ID.with(|i| *i)
}

/// Record the span `name` from `start` to `end` (nanoseconds since start) with its attributes, the first time only;
/// returns whether it was recorded.
pub fn record(name: &'static str, start: u128, end: u128, attrs: &[(&'static str, String)]) -> bool {
    if !enabled() { return false; }
    let tid = tid();
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return false };
    if t.names.contains(&name) { return false; }
    t.names.push(name);
    let id = t.next;
    t.next += 1;
    t.buf += &format!("{{\"k\":\"b\",\"id\":{id},\"p\":0,\"n\":{},\"t\":{start},\"tid\":{tid}}}\n", esc(name));
    for (k, v) in attrs { t.buf += &format!("{{\"k\":\"a\",\"id\":{id},\"n\":{},\"s\":{}}}\n", esc(k), esc(v)); }
    t.buf += &format!("{{\"k\":\"e\",\"id\":{id},\"t\":{end},\"tid\":{tid}}}\n");
    true
}

/// Record the instant `name` (a span of no length), the first time only.
#[inline]
pub fn mark(name: &'static str) {
    if enabled() { let t = now(); record(name, t, t, &[]); }
}

/// Run `f` as the span `name`.
#[inline]
pub fn span<T>(name: &'static str, f: impl FnOnce() -> T) -> T {
    if !enabled() { return f(); }
    let start = now();
    let r = f();
    record(name, start, now(), &[]);
    r
}

/// Record the instant `name` with attributes (computed only when telemetry is on), the first time only.
pub fn note(name: &'static str, attrs: impl FnOnce() -> Vec<(&'static str, String)>) {
    if enabled() { let t = now(); record(name, t, t, &attrs()); }
}

/// Whether the span `name` was recorded (never, when telemetry is off).
#[inline]
pub fn has(name: &str) -> bool {
    enabled() && TEL.lock().unwrap().as_ref().is_some_and(|t| t.names.iter().any(|n| *n == name))
}

/// Write the trace (the header and every record so far) to its file; later records are written by a later call.
pub fn finish() {
    if !enabled() { return; }
    if let Some(t) = TEL.lock().unwrap().as_mut() {
        if let Err(e) = std::fs::write(&t.path, format!("{}{}", t.head, t.buf)) { eprintln!("telemetry {}: {e}", t.path); }
    }
}
