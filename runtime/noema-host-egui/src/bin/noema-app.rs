//! Any application emitted from a store, on the egui host.
//!
//! `noema-app record <trace> <transcript> [--script FILE]`: run the generic scripted user (or, with `--script`, the
//!   input script FILE: clicks, menu picks, text, numbers, canvas pixels and keys by widget id, `script.rs`) through
//!   egui frames; write the input trace and the event/command/outcome transcript.  `--canvas ID:PNG` (repeatable) also
//!   writes the pixels of canvas node ID as the last frame shows them, one image pixel per canvas pixel.  The file dialog is a test double (it answers with
//!   `app-files/picked.txt`); a granted write goes under its directory of the working directory.
//! The application operations are denied unless granted per run: `--grant app.open_url`, `--grant app.pick_file`,
//!   `--grant-write DIR` (repeatable; `app.write_file` confined to DIR), added to the default authority, on `record`,
//!   `replay` and `window`.  A trace's first line records the grants it ran under; replay uses them, and refuses by
//!   name if the command line names different ones.
//! `noema-app replay <trace> <transcript>`: replay a trace into a fresh host and compare transcripts.
//! `noema-app window [--size WxH] [--one-pixel-per-point] [--no-dither] [--preload TRACE[:FRAMES]] [--drive TRACE] [--shot PNG[:FRAME]] [--frames N]`: the app in an
//!   eframe/wgpu window (default 1920x1080); with `--preload` it starts from the state a replayed trace reached; with
//!   `--drive` the window's own input is the trace's, frame by frame, once the window has its size (a pointer still
//!   held when the trace ends stays held, so a shot shows a pressed widget).
//!   `--one-pixel-per-point` makes the window and a `--shot` capture exactly `--size` pixels whatever the display's
//!   scale (a 1920x1080 view is a 1920x1080 PNG on a 1.25-scale display); `--no-dither` turns the renderer's
//!   dithering off, so flat colours are drawn exactly (both are `WindowOpts` settings of the host).

use noema_host_egui::app::{default_authority, AppProgram};
use noema_host_egui::command::{replay_authority, Authority};
use noema_host_egui::host::Host;
use noema_host_egui::hostio::{NativeIo, PickResult, ScriptedIo};
use noema_host_egui::headless::{script, Session};
use noema_host_egui::host::Program;
use noema_host_egui::trace;
use std::process::ExitCode;

type S = Session<AppProgram>;

/// The system allocator, counting live bytes and allocations for the long-session telemetry
/// (`noema_host_egui::telemetry`, on with `NOEMA_TELEMETRY`).  Two relaxed atomic adds per call.
mod heap {
    use std::alloc::{GlobalAlloc, Layout, System};
    use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
    pub struct Counting;
    static LIVE: AtomicU64 = AtomicU64::new(0);
    static ALLOCS: AtomicU64 = AtomicU64::new(0);
    #[allow(unsafe_code)]
    unsafe impl GlobalAlloc for Counting {
        unsafe fn alloc(&self, l: Layout) -> *mut u8 {
            LIVE.fetch_add(l.size() as u64, Relaxed); ALLOCS.fetch_add(1, Relaxed);
            unsafe { System.alloc(l) }
        }
        unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
            LIVE.fetch_add(l.size() as u64, Relaxed); ALLOCS.fetch_add(1, Relaxed);
            unsafe { System.alloc_zeroed(l) }
        }
        unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
            LIVE.fetch_sub(l.size() as u64, Relaxed);
            unsafe { System.dealloc(p, l) }
        }
        unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
            LIVE.fetch_add(n as u64, Relaxed); LIVE.fetch_sub(l.size() as u64, Relaxed); ALLOCS.fetch_add(1, Relaxed);
            unsafe { System.realloc(p, l, n) }
        }
    }
    pub fn probe() -> (u64, u64) { (LIVE.load(Relaxed), ALLOCS.load(Relaxed)) }
}

#[global_allocator]
static ALLOC: heap::Counting = heap::Counting;

/// where the test double of the file dialog says the user picked
const PICKED: &str = "app-files/picked.txt";

/// Split `--grant AUTHORITY` and `--grant-write DIR` (repeatable) out of `args`: the default authority plus those
/// grants (`Some` when any was named), and the other arguments.
fn grants(args: &[String]) -> Result<(Option<Authority>, Vec<String>), String> {
    let (mut auth, mut named, mut rest) = (default_authority(), false, Vec::new());
    let mut it = args.iter();
    while let Some(a) = it.next() {
        match a.as_str() {
            "--grant" => {
                let g = it.next().ok_or("--grant takes an authority")?;
                if !matches!(g.as_str(), "app.open_url" | "app.pick_file") {
                    return Err(format!("--grant names app.open_url or app.pick_file, not {g}"));
                }
                auth = auth.grant(g);
                named = true;
            }
            "--grant-write" => { auth = auth.grant_in("app.write_file", it.next().ok_or("--grant-write takes a directory")?); named = true; }
            _ => rest.push(a.clone()),
        }
    }
    Ok((named.then_some(auth), rest))
}

/// The authority a replay of `trace` runs under (see `replay_authority`).
fn authority_for(trace: &str, cli: Option<&Authority>) -> Result<Authority, String> {
    replay_authority(trace::grants_of(trace).as_deref(), cli, &default_authority())
}

fn transcript(s: &S) -> String { s.host.transcript.join("\n") + "\n" }

fn note_view_only() {
    if !<AppProgram as Program>::INPUT {
        eprintln!("view-only application (init and view only): input is not delivered in this mode");
    }
}

#[cfg(feature = "window")]
fn window(args: &[String]) -> ExitCode {
    use noema_host_egui::window::{run_host, WindowOpts};
    let (cli, args) = match grants(args) { Ok(g) => g, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
    let args = &args[..];
    let mut opts = WindowOpts::default();
    let mut preload: Option<(String, Option<usize>)> = None;
    let mut it = args.iter();
    let split = |v: &str| match v.rsplit_once(':') {
        Some((a, n)) if n.parse::<usize>().is_ok() && !a.ends_with('\\') && a.len() > 1 => (a.to_string(), n.parse::<usize>().ok()),
        _ => (v.to_string(), None),
    };
    while let Some(a) = it.next() {
        match a.as_str() {
            "--preload" => { preload = it.next().map(|v| split(v)); }
            "--drive" => match it.next().map(|p| std::fs::read_to_string(p).map_err(|e| e.to_string()).and_then(|t| trace::decode(&t))) {
                Some(Ok(f)) => opts.drive = f,
                Some(Err(e)) => { eprintln!("--drive: {e}"); return ExitCode::from(2); }
                None => { eprintln!("--drive takes a trace"); return ExitCode::from(2); }
            },
            "--shot" => {
                if let Some((p, n)) = it.next().map(|v| split(v)) { opts.screenshot = Some((p.into(), n.unwrap_or(30) as u64)); }
            }
            "--one-pixel-per-point" => opts.one_pixel_per_point = true,
            "--no-dither" => opts.dithering = false,
            "--frames" => opts.max_frames = it.next().and_then(|v| v.parse().ok()),
            "--size" => {
                let v = it.next().map(String::as_str).unwrap_or("");
                match v.split_once('x').and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?))) {
                    Some((w, h)) => opts.size = (w, h),
                    None => { eprintln!("--size takes WxH"); return ExitCode::from(2); }
                }
            }
            other => { eprintln!("unknown argument {other}"); return ExitCode::from(2); }
        }
    }
    note_view_only();
    let host = match preload {
        Some((path, frames)) => {
            let text = std::fs::read_to_string(&path).expect("read trace");
            let mut fs = trace::decode(&text).expect("decode trace");
            if let Some(n) = frames { fs.truncate(n); }
            let auth = match authority_for(&text, cli.as_ref()) { Ok(a) => a, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            let mut s = S::new(auth);
            s.replay(&fs).expect("view");
            let (host, now) = s.into_host();
            opts.clock_base_ms = now;
            println!("preloaded {} frames, program clock {now} ms", fs.len());
            host
        }
        None => Host::new(cli.unwrap_or_else(default_authority)),
    };
    // the window is the desktop: URLs go to the system's opener, and a pick opens the system's file dialog where a backend is compiled in (`NativeIo`)
    let host = host.with_io(Box::new(NativeIo));
    match run_host("Noema", host, opts) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => { eprintln!("window: {e}"); ExitCode::FAILURE }
    }
}

fn main() -> ExitCode {
    noema_host_egui::telemetry::set_heap_probe(heap::probe);
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("record") if args.len() >= 4 => {
            note_view_only();
            let (cli, extra) = match grants(&args[4..]) { Ok(g) => g, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            let (mut script_text, mut canvases) = (None, Vec::new());
            let mut rest = extra.iter();
            while let Some(a) = rest.next() {
                match (a.as_str(), rest.next()) {
                    ("--script", Some(path)) => match std::fs::read_to_string(path) {
                        Ok(t) => script_text = Some(t),
                        Err(e) => { eprintln!("--script {path}: {e}"); return ExitCode::from(2); }
                    },
                    ("--canvas", Some(spec)) => match spec.split_once(':').and_then(|(id, p)| Some((id.parse::<u32>().ok()?, p.to_string()))) {
                        Some(c) => canvases.push(c),
                        None => { eprintln!("--canvas takes ID:PNG"); return ExitCode::from(2); }
                    },
                    _ => { eprintln!("unknown argument {a}"); return ExitCode::from(2); }
                }
            }
            let auth = cli.unwrap_or_else(default_authority);
            let header = trace::encode_grants(&auth.tokens());
            let io = ScriptedIo::new([PickResult::Picked(PICKED.to_string())]);
            let mut s = S::with_host(Host::new(auth).with_io(Box::new(io)));
            let ran = match &script_text {
                Some(t) => noema_host_egui::script::run(&mut s, t),
                None => script(&mut s).map_err(|e| e.to_string()),
            };
            if let Err(e) = ran { eprintln!("{e}"); return ExitCode::FAILURE; }
            // the pixels of a canvas the last frame shows, as the program gave them (1 pixel per canvas pixel)
            if !canvases.is_empty() {
                let view = match s.current_view() { Ok(v) => v, Err(e) => { eprintln!("{e}"); return ExitCode::FAILURE; } };
                for (id, path) in &canvases {
                    let Some((_, w, h, px)) = noema_host_egui::script::canvas_node(&view.nodes, *id) else {
                        eprintln!("--canvas: canvas {id} is not on screen at the end of the run"); return ExitCode::FAILURE;
                    };
                    let rgba: Vec<u8> = px.iter().flat_map(|p| p.to_le_bytes()).collect();
                    std::fs::write(path, noema_host_egui::png::encode_rgba(w, h, &rgba)).expect("write canvas png");
                    println!("canvas {id} {w} x {h} -> {path}");
                }
            }
            std::fs::write(&args[2], header + &trace::encode(&s.trace)).expect("write trace");
            std::fs::write(&args[3], transcript(&s)).expect("write transcript");
            println!("recorded {} frames, {} transcript lines", s.trace.len(), s.host.transcript.len());
            ExitCode::SUCCESS
        }
        Some("replay") if args.len() >= 4 => {
            let text = std::fs::read_to_string(&args[2]).expect("read trace");
            let frames = trace::decode(&text).expect("decode trace");
            let (cli, extra) = match grants(&args[4..]) { Ok(g) => g, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            if !extra.is_empty() { eprintln!("unknown argument {}", extra[0]); return ExitCode::from(2); }
            let auth = match authority_for(&text, cli.as_ref()) { Ok(a) => a, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            let expected = std::fs::read_to_string(&args[3]).expect("read transcript");
            let mut s = S::new(auth);
            if let Err(e) = s.replay(&frames) { eprintln!("{e}"); return ExitCode::FAILURE; }
            let got = transcript(&s);
            if got == expected && s.host.unused_recorded() == 0 {
                println!("replay identical: {} frames, {} transcript lines", frames.len(), s.host.transcript.len());
                ExitCode::SUCCESS
            } else {
                println!("replay DIFFERS\n--- expected\n{expected}--- got\n{got}");
                ExitCode::FAILURE
            }
        }
        #[cfg(feature = "window")]
        Some("window") => window(&args[2..]),
        _ => {
            eprintln!("usage: noema-app record <trace> <transcript> [--script FILE] [--canvas ID:PNG]... [GRANTS] | replay <trace> <transcript> [GRANTS] | window [--size WxH] [--one-pixel-per-point] [--no-dither] [--preload TRACE[:N]] [--drive TRACE] [--shot PNG[:FRAME]] [--frames N] [GRANTS]; GRANTS: [--grant app.open_url] [--grant app.pick_file] [--grant-write DIR]...");
            ExitCode::from(2)
        }
    }
}
