//! Long-session telemetry: per-frame phase times and the size of every structure the host keeps, written as one
//! JSON line per window of frames.  Off unless `NOEMA_TELEMETRY=<path>` names the file to write; the window length
//! is `NOEMA_TELEMETRY_WINDOW` frames (default 120).  Nothing here knows an application: the program is measured only
//! through the host's own calls (`step`, `view`) and the frames it returns.
//!
//! A line: `{"frame":N,"t_ms":..,"frames":n,"ms":{"total":{"p50":..,"p95":..,"p99":..,"max":..},..},"per_frame":{..},
//! "sizes":{..}}`.  Phases (milliseconds per frame): `total` (the host's work in one frame), `interval` (wall time
//! from the start of the previous frame to the start of this one: what the user sees, presentation included),
//! `advance` (due timers and platform answers), `view` (the program's view and its conversion), `validate`,
//! `draw` (egui layout and painting of the frame), `dispatch` (the program's steps for this frame's input), and
//! `step` (all program steps of the frame, inside `advance` and `dispatch`).  `per_frame` holds window means of
//! counts (`steps`, `nodes`, `canvas_px`, heap `allocs`).  `sizes` holds the sizes at the window's end.
//!
//! The process heap is measured by a counting allocator the binary installs (`set_heap_probe`); without one the heap
//! fields are absent.

use std::io::Write;
use std::sync::OnceLock;
use std::time::Instant;

/// Live heap bytes and the number of allocations made so far, from the binary's allocator.
pub type HeapProbe = fn() -> (u64, u64);

static HEAP: OnceLock<HeapProbe> = OnceLock::new();

/// Install the process's heap probe (once; later calls are ignored).
pub fn set_heap_probe(p: HeapProbe) { let _ = HEAP.set(p); }

fn heap() -> Option<(u64, u64)> { HEAP.get().map(|p| p()) }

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

/// Time and counts the host accumulates during one frame; `Telemetry::end_frame` takes and resets them.
#[derive(Clone, Copy, Debug, Default)]
pub struct Prof {
    pub step_ns: u64,
    pub steps: u32,
    /// calls of the program's `view` (a frame served from the cache is not one)
    pub views: u32,
    pub view_ns: u64,
    pub validate_ns: u64,
}

impl Prof {
    pub fn take(&mut self) -> Prof { std::mem::take(self) }
}

/// The phases of one frame, measured by the loop that runs it (window or headless).
#[derive(Clone, Copy, Debug, Default)]
pub struct FrameTimes {
    pub advance_ns: u64,
    pub draw_ns: u64,
    pub dispatch_ns: u64,
    pub total_ns: u64,
}

#[derive(Clone, Copy, Debug, Default)]
struct Sample {
    total: u64, interval: u64, advance: u64, view: u64, validate: u64, draw: u64, dispatch: u64, step: u64,
    steps: u32, views: u32, nodes: u64, canvas_px: u64, allocs: u64,
}

pub struct Telemetry {
    out: std::io::BufWriter<std::fs::File>,
    window: usize,
    start: Instant,
    frame: u64,
    last_start: Option<Instant>,
    allocs_at_start: u64,
    samples: Vec<Sample>,
}

/// The size of a value, for a size table: a name and a number.
pub type Sizes = Vec<(&'static str, u64)>;

impl Telemetry {
    /// Telemetry to the file `NOEMA_TELEMETRY` names, or `None` when it is unset or the file cannot be created.
    pub fn from_env() -> Option<Telemetry> {
        let path = std::env::var_os("NOEMA_TELEMETRY")?;
        let window = std::env::var("NOEMA_TELEMETRY_WINDOW").ok().and_then(|w| w.parse().ok()).filter(|w| *w > 0).unwrap_or(120);
        match std::fs::File::create(&path) {
            Ok(f) => Some(Telemetry { out: std::io::BufWriter::new(f), window, start: Instant::now(), frame: 0, last_start: None,
                allocs_at_start: 0, samples: Vec::with_capacity(window) }),
            Err(e) => { eprintln!("telemetry: {}: {e}", std::path::Path::new(&path).display()); None }
        }
    }

    /// Mark the start of a frame (the interval is measured between starts).
    pub fn begin_frame(&mut self) -> Instant {
        let now = Instant::now();
        if let Some(prev) = self.last_start.replace(now) {
            // kept on the frame that follows
            self.samples.push(Sample { interval: (now - prev).as_nanos() as u64, ..Default::default() });
        } else {
            self.samples.push(Sample::default());
        }
        self.allocs_at_start = heap().map(|h| h.1).unwrap_or(0);
        now
    }

    /// Close the frame begun last: its phases, the host's accumulated work, what it drew, and, at the end of a window,
    /// the sizes `sizes` gives (only called then).
    pub fn end_frame(&mut self, t: FrameTimes, p: Prof, frame: Option<&crate::model::Frame>, sizes: impl FnOnce() -> Sizes) {
        let (nodes, canvas_px) = frame.map(|f| count(&f.nodes)).unwrap_or((0, 0));
        let allocs = heap().map(|h| h.1.saturating_sub(self.allocs_at_start)).unwrap_or(0);
        if let Some(s) = self.samples.last_mut() {
            *s = Sample { total: t.total_ns, advance: t.advance_ns, view: p.view_ns, validate: p.validate_ns, draw: t.draw_ns,
                dispatch: t.dispatch_ns, step: p.step_ns, steps: p.steps, views: p.views, nodes, canvas_px, allocs, ..*s };
        }
        self.frame += 1;
        if self.samples.len() >= self.window { self.flush(sizes()); }
    }

    fn flush(&mut self, sizes: Sizes) {
        let n = self.samples.len();
        if n == 0 { return; }
        let ms = |f: fn(&Sample) -> u64, s: &[Sample]| -> String {
            let mut v: Vec<u64> = s.iter().map(f).collect();
            v.sort_unstable();
            let q = |p: f64| v[((p * (v.len() - 1) as f64).round() as usize).min(v.len() - 1)] as f64 / 1e6;
            format!("{{\"p50\":{:.3},\"p95\":{:.3},\"p99\":{:.3},\"max\":{:.3},\"mean\":{:.3}}}", q(0.5), q(0.95), q(0.99), q(1.0),
                v.iter().sum::<u64>() as f64 / v.len() as f64 / 1e6)
        };
        let s = &self.samples;
        // the first sample of a run has no interval
        let iv: Vec<Sample> = s.iter().copied().filter(|x| x.interval > 0).collect();
        let mean = |f: fn(&Sample) -> u64| s.iter().map(f).sum::<u64>() as f64 / n as f64;
        let mut line = format!(
            "{{\"frame\":{},\"t_ms\":{},\"frames\":{n},\"ms\":{{\"total\":{},\"interval\":{},\"advance\":{},\"view\":{},\"validate\":{},\"draw\":{},\"dispatch\":{},\"step\":{}}},\"per_frame\":{{\"steps\":{:.3},\"views\":{:.3},\"nodes\":{:.1},\"canvas_px\":{:.1},\"allocs\":{:.1}}},\"sizes\":{{",
            self.frame, self.start.elapsed().as_millis(), ms(|x| x.total, s),
            if iv.is_empty() { "null".to_string() } else { ms(|x| x.interval, &iv) },
            ms(|x| x.advance, s), ms(|x| x.view, s), ms(|x| x.validate, s), ms(|x| x.draw, s), ms(|x| x.dispatch, s), ms(|x| x.step, s),
            mean(|x| x.steps as u64), mean(|x| x.views as u64), mean(|x| x.nodes), mean(|x| x.canvas_px), mean(|x| x.allocs));
        let mut first = true;
        let heap_sizes: Sizes = heap().map(|(live, allocs)| vec![("heap_live_bytes", live), ("heap_allocs_total", allocs)]).unwrap_or_default();
        for (k, v) in sizes.iter().chain(heap_sizes.iter()) {
            if !first { line.push(','); }
            first = false;
            line.push_str(&format!("\"{k}\":{v}"));
        }
        line.push_str("}}\n");
        let _ = self.out.write_all(line.as_bytes());
        let _ = self.out.flush();
        self.samples.clear();
    }
}

impl Drop for Telemetry {
    fn drop(&mut self) { let _ = self.out.flush(); }
}

/// Nodes in a frame (clips and menus counted as one) and the canvas pixels it carries.
fn count(ns: &[crate::model::Node]) -> (u64, u64) {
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
