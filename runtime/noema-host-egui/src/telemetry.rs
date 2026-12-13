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
//! Frame windows (WG-6834, long sessions): the loops that run frames (window, headless record/replay) hand each
//! frame's phase times and counts to a [`Frames`], which writes one span `frames` per window of frames (120, or
//! `NOEMA_TELEMETRY_WINDOW`) into the same trace, with numeric attributes: the window's `frame` index and `frames`,
//! each phase's `ms.<phase>.p50|p95|p99|max|mean`, the window means `per_frame.<count>`, and the structure sizes at
//! the window's end `size.<name>`.  The trace file is appended to at each window, so a run that is killed keeps its
//! windows.  `NOEMA_TELEMETRY=PATH` is the same switch as `--telemetry=PATH`.
//!
//! Times are nanoseconds since [`init`] (a monotonic clock); the header's `epoch_ns` is the wall clock at t = 0, so a
//! launcher that notes its own wall time before starting the process measures process start too.

use std::io::Write;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

struct Tel {
    path: String,
    head: String,
    buf: String,
    next: u64,
    names: Vec<&'static str>,
    /// bytes of `head` + `buf` already in the file
    written: usize,
    started: bool,
}

static ON: AtomicBool = AtomicBool::new(false);
static TEL: Mutex<Option<Tel>> = Mutex::new(None);
static T0: OnceLock<Instant> = OnceLock::new();

/// `s` as a JSON string literal.
pub fn esc(s: &str) -> String {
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
    // `NOEMA_TELEMETRY=PATH` is the same switch as `--telemetry=PATH`
    let path = path.or_else(|| std::env::var("NOEMA_TELEMETRY").ok().filter(|p| !p.is_empty()));
    let target = match path { Some(p) => Some((p, None)), None => journal_file() };
    if let Some((path, run)) = target {
        let epoch = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos()).unwrap_or(0)
            .saturating_sub(t0.elapsed().as_nanos());
        let runf = run.map(|r| format!(",\"run\":{}", esc(&r))).unwrap_or_default();
        let head = format!("{{\"schema\":\"noema-telemetry\",\"version\":1,\"unit\":\"ns\",\"clock\":\"Instant\",\"pid\":{},\"epoch_ns\":{epoch},\"process\":\"noema-app\"{runf}}}\n", std::process::id());
        *TEL.lock().unwrap() = Some(Tel { path, head, buf: String::new(), next: 1, names: Vec::new(), written: 0, started: false });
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

/// Record the instant `name` with attributes every time it happens (a fault, not a first-time mark), and write the
/// trace out so a later crash does not lose it.
pub fn event(name: &'static str, attrs: Vec<(&'static str, String)>) {
    if !enabled() { return; }
    let t = now();
    let tid = tid();
    let mut g = TEL.lock().unwrap();
    let Some(tel) = g.as_mut() else { return };
    let id = tel.next;
    tel.next += 1;
    tel.buf += &format!("{{\"k\":\"b\",\"id\":{id},\"p\":0,\"n\":{},\"t\":{t},\"tid\":{tid}}}\n", esc(name));
    for (k, v) in &attrs { tel.buf += &format!("{{\"k\":\"a\",\"id\":{id},\"n\":{},\"s\":{}}}\n", esc(k), esc(v)); }
    tel.buf += &format!("{{\"k\":\"e\",\"id\":{id},\"t\":{t},\"tid\":{tid}}}\n");
    tel.flush();
}

/// Whether the span `name` was recorded (never, when telemetry is off).
#[inline]
pub fn has(name: &str) -> bool {
    enabled() && TEL.lock().unwrap().as_ref().is_some_and(|t| t.names.iter().any(|n| *n == name))
}

/// Write what is not yet written of the trace (the header first, then every record so far) to its file; later
/// records are appended by a later call.
pub fn finish() {
    if !enabled() { return; }
    if let Some(t) = TEL.lock().unwrap().as_mut() { t.flush(); }
}

impl Tel {
    fn flush(&mut self) {
        let all_len = self.head.len() + self.buf.len();
        if self.written == all_len { return; }
        let r = (|| -> std::io::Result<()> {
            let mut f = if self.started { std::fs::OpenOptions::new().append(true).open(&self.path)? } else { std::fs::File::create(&self.path)? };
            if !self.started { f.write_all(self.head.as_bytes())?; self.written = self.head.len(); self.started = true; }
            f.write_all(self.buf[self.written - self.head.len()..].as_bytes())?;
            self.written = all_len;
            Ok(())
        })();
        if let Err(e) = r { eprintln!("telemetry {}: {e}", self.path); }
    }
}

/// Record a span `name` from `start` to `end` with numeric attributes, every time (a window of frames), and write
/// the trace out.
fn emit_numeric(name: &'static str, start: u128, end: u128, attrs: &[(String, f64)]) {
    let tid = tid();
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return };
    let id = t.next;
    t.next += 1;
    t.buf += &format!("{{\"k\":\"b\",\"id\":{id},\"p\":0,\"n\":{},\"t\":{start},\"tid\":{tid}}}\n", esc(name));
    for (k, v) in attrs { t.buf += &format!("{{\"k\":\"a\",\"id\":{id},\"n\":{},\"v\":{v}}}\n", esc(k)); }
    t.buf += &format!("{{\"k\":\"e\",\"id\":{id},\"t\":{end},\"tid\":{tid}}}\n");
    t.flush();
}

// ---- frame windows ----

/// Live heap bytes (relative to the start of telemetry) and the number of allocations made so far, from the
/// binary's allocator, which counts only while telemetry is on.
pub type HeapProbe = fn() -> (i64, u64);

static HEAP: OnceLock<HeapProbe> = OnceLock::new();

/// Install the process's heap probe (once; later calls are ignored).
pub fn set_heap_probe(p: HeapProbe) { let _ = HEAP.set(p); }

/// A binary's global allocator (`#[global_allocator] static A: CountingAlloc = CountingAlloc;`) that counts live
/// bytes and allocations for the frame windows.  Off, a call costs one relaxed load of the telemetry flag; on, two
/// relaxed atomic adds.  Bytes are counted from the start of telemetry (`init`, the first thing `main` does), so
/// the live figure is relative: memory freed that was allocated before `init` makes it lower.
pub struct CountingAlloc;

static LIVE: std::sync::atomic::AtomicI64 = std::sync::atomic::AtomicI64::new(0);
static ALLOCS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// The counts of [`CountingAlloc`], for [`set_heap_probe`].
pub fn heap_probe() -> (i64, u64) { (LIVE.load(Ordering::Relaxed), ALLOCS.load(Ordering::Relaxed)) }

#[allow(unsafe_code)]
unsafe impl std::alloc::GlobalAlloc for CountingAlloc {
    unsafe fn alloc(&self, l: std::alloc::Layout) -> *mut u8 {
        if enabled() { LIVE.fetch_add(l.size() as i64, Ordering::Relaxed); ALLOCS.fetch_add(1, Ordering::Relaxed); }
        unsafe { std::alloc::System.alloc(l) }
    }
    unsafe fn alloc_zeroed(&self, l: std::alloc::Layout) -> *mut u8 {
        if enabled() { LIVE.fetch_add(l.size() as i64, Ordering::Relaxed); ALLOCS.fetch_add(1, Ordering::Relaxed); }
        unsafe { std::alloc::System.alloc_zeroed(l) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: std::alloc::Layout) {
        if enabled() { LIVE.fetch_sub(l.size() as i64, Ordering::Relaxed); }
        unsafe { std::alloc::System.dealloc(p, l) }
    }
    unsafe fn realloc(&self, p: *mut u8, l: std::alloc::Layout, n: usize) -> *mut u8 {
        if enabled() { LIVE.fetch_add(n as i64 - l.size() as i64, Ordering::Relaxed); ALLOCS.fetch_add(1, Ordering::Relaxed); }
        unsafe { std::alloc::System.realloc(p, l, n) }
    }
}

fn heap() -> Option<(i64, u64)> { if enabled() { HEAP.get().map(|p| p()) } else { None } }

/// A started timer for a phase.  `std::time::Instant` panics on `wasm32-unknown-unknown`, where the host replays
/// traces with no clock: there it measures nothing (always 0).
#[derive(Clone, Copy, Debug)]
pub struct Stopwatch(#[cfg(not(target_arch = "wasm32"))] Instant);

impl Stopwatch {
    pub fn start() -> Stopwatch {
        #[cfg(not(target_arch = "wasm32"))]
        { Stopwatch(Instant::now()) }
        #[cfg(target_arch = "wasm32")]
        { Stopwatch() }
    }
    /// Nanoseconds since `start`.
    pub fn ns(&self) -> u64 {
        #[cfg(not(target_arch = "wasm32"))]
        { self.0.elapsed().as_nanos() as u64 }
        #[cfg(target_arch = "wasm32")]
        { 0 }
    }
}

/// Time and counts the host accumulates during one frame; `Frames::end_frame` takes and resets them.
#[derive(Clone, Copy, Debug, Default)]
pub struct Prof {
    pub step_ns: u64,
    pub steps: u32,
    /// calls of the program's `view` (a frame served from the cache is not one)
    pub views: u32,
    pub view_ns: u64,
    pub validate_ns: u64,
    /// `std.ui.lazy` results reused and computed by the views (WG-6874)
    pub lazy_hits: u64,
    pub lazy_misses: u64,
}

/// The phases of one frame, measured by the loop that runs it (window or headless).
#[derive(Clone, Copy, Debug, Default)]
pub struct FrameTimes {
    pub advance_ns: u64,
    pub draw_ns: u64,
    pub dispatch_ns: u64,
    pub total_ns: u64,
    /// eframe's CPU time of the previous frame (the whole frame: egui pass, tessellation, paint, surface
    /// reconfigure and submit), 0 when unknown
    pub cpu_prev_ns: u64,
    /// the screen rectangle of this frame in points
    pub screen: (f32, f32),
    /// canvas texture uploads this frame and the texels they carried
    pub uploads: u32,
    pub upload_texels: u64,
}

#[derive(Clone, Copy, Debug, Default)]
struct Sample {
    total: u64, interval: u64, advance: u64, view: u64, validate: u64, draw: u64, dispatch: u64, step: u64,
    steps: u32, views: u32, nodes: u64, canvas_px: u64, allocs: u64, lazy_hits: u64, lazy_misses: u64,
    cpu_prev: u64, w: u64, h: u64, uploads: u32, upload_texels: u64,
}

/// The size of a value, for a size table: a name and a number.
pub type Sizes = Vec<(&'static str, u64)>;

/// Per-frame measurements of a frame loop, summarised per window into the trace.
pub struct Frames {
    window: usize,
    frame: u64,
    win_start: u128,
    last_start: Option<Instant>,
    allocs_at_start: u64,
    samples: Vec<Sample>,
    last_sizes: Sizes,
    /// a label the loop gives the frames that follow (a run's phases, e.g. idle or resizing), written with each window
    phase: u32,
}

impl Frames {
    /// Frame measurements, or `None` when telemetry is off (so a frame loop pays one `Option` test).
    pub fn new() -> Option<Frames> {
        if !enabled() { return None; }
        let window = std::env::var("NOEMA_TELEMETRY_WINDOW").ok().and_then(|w| w.parse().ok()).filter(|w| *w > 0).unwrap_or(120);
        Some(Frames { window, frame: 0, win_start: now(), last_start: None, allocs_at_start: 0, samples: Vec::with_capacity(window), last_sizes: Vec::new(), phase: 0 })
    }

    /// Mark the start of a frame (the interval is measured between starts).
    pub fn begin_frame(&mut self) -> Instant {
        let t = Instant::now();
        let interval = self.last_start.replace(t).map(|prev| (t - prev).as_nanos() as u64).unwrap_or(0);
        self.samples.push(Sample { interval, ..Default::default() });
        self.allocs_at_start = heap().map(|h| h.1).unwrap_or(0);
        t
    }

    /// Close the frame begun last: its phases, the host's accumulated work, what it drew, and, at the end of a window,
    /// the sizes `sizes` gives (only called then).
    pub fn end_frame(&mut self, t: FrameTimes, p: Prof, frame: Option<&crate::model::Frame>, sizes: impl FnOnce() -> Sizes) {
        let (nodes, canvas_px) = frame.map(|f| count(&f.nodes)).unwrap_or((0, 0));
        let allocs = heap().map(|h| h.1.saturating_sub(self.allocs_at_start)).unwrap_or(0);
        if let Some(s) = self.samples.last_mut() {
            *s = Sample { total: t.total_ns, advance: t.advance_ns, view: p.view_ns, validate: p.validate_ns, draw: t.draw_ns,
                dispatch: t.dispatch_ns, step: p.step_ns, steps: p.steps, views: p.views, nodes, canvas_px, allocs,
                lazy_hits: p.lazy_hits, lazy_misses: p.lazy_misses,
                cpu_prev: t.cpu_prev_ns, w: t.screen.0.round() as u64, h: t.screen.1.round() as u64, uploads: t.uploads,
                upload_texels: t.upload_texels, ..*s };
        }
        self.frame += 1;
        if self.samples.len() >= self.window { self.last_sizes = sizes(); self.flush(); }
    }

    /// End the current window of frames now and label the next ones `phase` (so a run's phases are summarised apart).
    pub fn cut(&mut self, phase: u32) { self.flush(); self.phase = phase; }

    fn flush(&mut self) {
        let n = self.samples.len();
        if n == 0 { return; }
        let mut a: Vec<(String, f64)> = vec![("frame".into(), self.frame as f64), ("frames".into(), n as f64), ("phase".into(), self.phase as f64)];
        let s = &self.samples;
        let mut phase = |name: &str, f: fn(&Sample) -> u64, s: &[Sample]| {
            if s.is_empty() { return; }
            let mut v: Vec<u64> = s.iter().map(f).collect();
            v.sort_unstable();
            let q = |p: f64| v[((p * (v.len() - 1) as f64).round() as usize).min(v.len() - 1)] as f64 / 1e6;
            for (k, x) in [("p50", q(0.5)), ("p95", q(0.95)), ("p99", q(0.99)), ("max", q(1.0)),
                           ("mean", v.iter().sum::<u64>() as f64 / v.len() as f64 / 1e6)] { a.push((format!("ms.{name}.{k}"), x)); }
        };
        // the first sample of a run has no interval
        let iv: Vec<Sample> = s.iter().copied().filter(|x| x.interval > 0).collect();
        phase("total", |x| x.total, s); phase("interval", |x| x.interval, &iv); phase("advance", |x| x.advance, s);
        phase("view", |x| x.view, s); phase("validate", |x| x.validate, s); phase("draw", |x| x.draw, s);
        phase("dispatch", |x| x.dispatch, s); phase("step", |x| x.step, s);
        // eframe's CPU time per frame (lagging one frame) and what the interval holds beyond it (present, vsync wait)
        let cpu: Vec<Sample> = s.iter().copied().filter(|x| x.cpu_prev > 0).collect();
        phase("cpu", |x| x.cpu_prev, &cpu);
        phase("paint", |x| x.cpu_prev.saturating_sub(x.total), &cpu);
        phase("upload_texels", |x| x.upload_texels, s);
        let mean = |f: fn(&Sample) -> u64| s.iter().map(f).sum::<u64>() as f64 / n as f64;
        for (k, x) in [("steps", mean(|x| x.steps as u64)), ("views", mean(|x| x.views as u64)), ("nodes", mean(|x| x.nodes)),
                       ("canvas_px", mean(|x| x.canvas_px)), ("allocs", mean(|x| x.allocs)),
                       ("lazy_hits", mean(|x| x.lazy_hits)), ("lazy_misses", mean(|x| x.lazy_misses)),
                       ("uploads", mean(|x| x.uploads as u64)), ("screen_w", mean(|x| x.w)), ("screen_h", mean(|x| x.h))] { a.push((format!("per_frame.{k}"), x)); }
        for (k, v) in &self.last_sizes { a.push((format!("size.{k}"), *v as f64)); }
        if let Some((live, allocs)) = heap() { a.push(("size.heap_live_bytes".into(), live as f64)); a.push(("size.heap_allocs_total".into(), allocs as f64)); }
        emit_numeric("frames", self.win_start, now(), &a);
        self.win_start = now();
        self.samples.clear();
    }
}

impl Drop for Frames {
    /// The frames of a last, partial window are written too.
    fn drop(&mut self) { self.flush(); }
}

/// Nodes in a frame (clips and menus counted as one) and the canvas pixels it carries.
pub fn count(ns: &[crate::model::Node]) -> (u64, u64) {
    use crate::model::Node;
    ns.iter().fold((0, 0), |(n, px), node| match node {
        Node::Clip(_, children) => { let (a, b) = count(children); (n + 1 + a, px + b) }
        Node::Canvas { pixels, .. } => (n + 1, px + pixels.len() as u64),
        _ => (n + 1, px),
    })
}

/// The textures egui holds (every texture of the context, the host's and egui's own font atlas) and their texels.
pub fn egui_sizes(ctx: &egui::Context) -> Sizes {
    let tm = ctx.tex_manager();
    let tm = tm.read();
    let texels: u64 = tm.allocated().map(|(_, m)| (m.resolution[0] * m.resolution[1]) as u64).sum();
    let mem_entries = ctx.memory(|m| m.data.len()) as u64;
    vec![("egui_textures", tm.num_allocated() as u64), ("egui_texels", texels), ("egui_memory_entries", mem_entries)]
}
