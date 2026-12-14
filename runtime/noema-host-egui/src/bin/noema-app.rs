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
//!   `--intent FILE` runs an intent script instead (`intent.rs`: a seeded human-input model clicking, dragging and
//!   typing at widget ids as platform events) and writes a platform trace (`format 2`, docs/design/input-injection.md);
//!   `--screen WxH` sets its drawing area (default 1280x720).
//! `noema-app replay <trace> <transcript>`: replay a trace into a fresh host and compare transcripts.  On `record` and
//!   `replay`, `--egui-log FILE` writes what egui was given each frame (`platform::log_line`).
//! `noema-app window [--size WxH] [--one-pixel-per-point] [--no-dither] [--preload TRACE[:FRAMES]] [--drive TRACE] [--shot PNG[:FRAME]] [--frames N]`: the app in an
//!   eframe/wgpu window (default 1920x1080); with `--preload` it starts from the state a replayed trace reached; with
//!   `--drive` the window's own input is the trace's, frame by frame, once the window has its size (a pointer still
//!   held when the trace ends stays held, so a shot shows a pressed widget).
//!   `--one-pixel-per-point` makes the window and a `--shot` capture exactly `--size` pixels whatever the display's
//!   scale (a 1920x1080 view is a 1920x1080 PNG on a 1.25-scale display); `--no-dither` turns the renderer's
//!   dithering off, so flat colours are drawn exactly (both are `WindowOpts` settings of the host).
//!   A platform trace given to `--drive` is handed to the window as winit events through the input shim, in place of
//!   the person's input (which is dropped); the window takes the trace's size and scale.  `--close-after-drive` closes
//!   it after the last frame, `--transcript FILE` and `--egui-log FILE` write what it did, `--strict` fails the run
//!   when egui-winit's translation of a frame differs from the mirror's.  `--record FILE` writes the person's input,
//!   as the shim saw it, to a new platform trace FILE (an existing file is not overwritten); it holds everything
//!   typed and pasted into the window.
//! `noema-app intents TRACE`: the intent script of a format-3 recording, with `@address` targets (`trace::intents`).
//! `noema-app resolve DUMP SELECTOR [--all]`: resolve a selector against a view dump (version 2) and print the node's
//!   line, or the error (absent with the nearest addresses, ambiguous, covered, unreachable); `--all` prints every match.
//! `noema-app addresses --compare DUMP...`: the window-size and theme stability check over dumps of one application
//!   state (docs/design/ui-addressing.md 5.3); prints every violation by address and fails if there is one.

use noema_host_egui::app::{default_authority, AppProgram};
use noema_host_egui::command::{replay_authority, Authority};
use noema_host_egui::host::Host;
use noema_host_egui::hostio::{NativeIo, PickResult, ScriptedIo};
use noema_host_egui::headless::{script, Session};
use noema_host_egui::host::Program;
use noema_host_egui::trace;
use std::process::ExitCode;

type S = Session<AppProgram>;

/// The system allocator, counting live bytes and allocations for the frame telemetry (`telemetry::CountingAlloc`).
#[global_allocator]
static ALLOC: noema_host_egui::telemetry::CountingAlloc = noema_host_egui::telemetry::CountingAlloc;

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
    use noema_host_egui::window::{run_host_with, WindowOpts};
    // the graphics device is created on its own thread while the arguments are read and the host is built
    let gpu = noema_host_egui::gpu::prepare();
    let (cli, args) = match grants(args) { Ok(g) => g, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
    let args = &args[..];
    let mut opts = WindowOpts::default();
    let mut preload: Option<(String, Option<usize>)> = None;
    let mut frame_log: Option<String> = None;
    let (mut record, mut transcript_out, mut egui_log, mut strict, mut drive_text) = (None::<String>, None::<String>, None::<String>, false, None::<String>);
    #[allow(unused_mut)]
    let mut os_drive: Option<trace::Frames> = None;
    let mut it = args.iter();
    let split = |v: &str| match v.rsplit_once(':') {
        Some((a, n)) if n.parse::<usize>().is_ok() && !a.ends_with('\\') && a.len() > 1 => (a.to_string(), n.parse::<usize>().ok()),
        _ => (v.to_string(), None),
    };
    while let Some(a) = it.next() {
        match a.as_str() {
            "--preload" => { preload = it.next().map(|v| split(v)); }
            "--drive" => match it.next().map(|p| std::fs::read_to_string(p).map_err(|e| e.to_string())
                    .and_then(|t| Ok((trace::decode(&t)?, trace::header_of(&t)?, t)))) {
                Some(Ok((f, Some(h), t))) => {
                    opts.size = h.screen;
                    if h.ppp == 1.0 { opts.one_pixel_per_point = true; }
                    opts.clock_base_ms = h.clock_base;
                    opts.platform = Some((h, f));
                    drive_text = Some(t);
                }
                Some(Ok((f, None, _))) => opts.drive = f,
                Some(Err(e)) => { eprintln!("--drive: {e}"); return ExitCode::from(2); }
                None => { eprintln!("--drive takes a trace"); return ExitCode::from(2); }
            },
            "--record" => { record = it.next().cloned(); opts.record = true; }
            "--transcript" => transcript_out = it.next().cloned(),
            "--egui-log" => egui_log = it.next().cloned(),
            "--strict" => strict = true,
            // the OS-level driver: only in a debug build with the `os-input` feature (a smoke test that moves the real
            // cursor; docs/design/input-injection.md section 9)
            #[cfg(all(windows, feature = "os-input", debug_assertions))]
            "--os-drive" => match it.next().map(|p| std::fs::read_to_string(p).map_err(|e| e.to_string())
                .and_then(|t| Ok((trace::header_of(&t)?.ok_or("not a platform (format 2) trace")?, trace::decode(&t)?)))) {
                // the window opens at the trace's size and scale, so the trace's pixels land where they were aimed
                Some(Ok((h, f))) => {
                    opts.size = h.screen;
                    if h.ppp == 1.0 { opts.one_pixel_per_point = true; }
                    os_drive = Some(f);
                }
                Some(Err(e)) => { eprintln!("--os-drive: {e}"); return ExitCode::from(2); }
                None => { eprintln!("--os-drive takes a trace"); return ExitCode::from(2); }
            },
            "--close-after-drive" => opts.close_after_drive = true,
            // the frame log of a drive (`framelog`), and driving at the recording's pace (WG-6867)
            "--frame-log" => frame_log = it.next().cloned(),
            "--pace" => opts.pace = true,
            // a scripted live resize through the given sizes (`WxH,WxH,...[:FRAMES_PER_LEG[:IDLE_FRAMES]]`), measured with
            // `--telemetry`: the window starts at the first size, idles, is dragged through the sizes, idles, closes
            "--resize-drag" => {
                let spec = it.next().map(String::as_str).unwrap_or("");
                let mut parts = spec.split(':');
                let sizes: Option<Vec<(f32, f32)>> = parts.next().unwrap_or("").split(',')
                    .map(|v| v.split_once('x').and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?)))).collect();
                let leg = parts.next().map(|v| v.parse::<u32>().ok()).unwrap_or(Some(90));
                let idle = parts.next().map(|v| v.parse::<u32>().ok()).unwrap_or(Some(120));
                match (sizes, leg, idle) {
                    (Some(s), Some(leg), Some(idle)) if s.len() >= 2 && leg > 0 => {
                        opts.size = s[0];
                        opts.one_pixel_per_point = true;
                        opts.resize_drag = Some(noema_host_egui::window::ResizeDrag::through(&s, leg, idle));
                    }
                    _ => { eprintln!("--resize-drag takes WxH,WxH[,WxH...][:FRAMES[:IDLE]]"); return ExitCode::from(2); }
                }
            }
            "--shot" => {
                if let Some((p, n)) = it.next().map(|v| split(v)) { opts.screenshot = Some((p.into(), n.unwrap_or(30) as u64)); }
            }
            "--one-pixel-per-point" => opts.one_pixel_per_point = true,
            "--no-dither" => opts.dithering = false,
            "--close-after-input" => opts.close_after_input = true,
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
        None if drive_text.is_some() => {
            // a platform drive runs under the grants it recorded, from the program's initial state
            match authority_for(drive_text.as_deref().unwrap_or(""), cli.as_ref()) {
                Ok(a) => Host::new(a),
                Err(e) => { eprintln!("{e}"); return ExitCode::from(2); }
            }
        }
        None => {
            noema_host_egui::telemetry::mark("init_start");
            let h = Host::new(cli.clone().unwrap_or_else(default_authority));
            noema_host_egui::telemetry::mark("init_done");
            h
        }
    };
    // the window is the desktop: URLs go to the system's opener, and a pick opens the system's file dialog where a backend is compiled in (`NativeIo`)
    let host = host.with_io(Box::new(NativeIo));
    if opts.platform.is_some() && opts.record { eprintln!("--record and a platform --drive cannot be combined"); return ExitCode::from(2); }
    let tokens = cli.clone().unwrap_or_else(default_authority).tokens();
    let total = opts.platform.as_ref().map(|(_, f)| f.len());
    // the recording is created before the window opens, exclusively: an existing file is never overwritten
    let mut rec_file = match &record {
        Some(p) => match std::fs::OpenOptions::new().write(true).create_new(true).open(p) {
            Ok(f) => Some(f),
            Err(e) => { eprintln!("--record {p}: {e}"); return ExitCode::from(2); }
        },
        None => None,
    };
    if os_drive.is_some() && !opts.record { eprintln!("--os-drive needs --record: the window records what the OS delivered"); return ExitCode::from(2); }
    #[cfg(all(windows, feature = "os-input", debug_assertions))]
    let driver = os_drive.take().map(noema_host_egui::osinput::spawn);
    opts.frame_log = frame_log.is_some();
    let out = match run_host_with("Noema", host, opts, gpu) {
        Ok(o) => o,
        Err(e) => { eprintln!("window: {e}"); return ExitCode::FAILURE; }
    };
    if let Some(p) = &transcript_out { std::fs::write(p, out.transcript.join("\n") + "\n").expect("write transcript"); }
    if let Some(p) = &frame_log { std::fs::write(p, noema_host_egui::framelog::encode(&out.frame_log)).expect("write frame log"); }
    if let Some(p) = &egui_log { std::fs::write(p, out.egui_log.join("\n") + "\n").expect("write egui log"); }
    if let (Some(f), Some(h)) = (rec_file.as_mut(), &out.header) {
        use std::io::Write;
        f.write_all((trace::encode_header(h, &tokens) + &trace::encode(&out.recording)).as_bytes()).expect("write recording");
        println!("recorded {} frames", out.recording.len());
    }
    #[cfg(all(windows, feature = "os-input", debug_assertions))]
    if let Some(d) = driver {
        match d.join() {
            Ok(Ok(m)) => println!("os-drive: {m}"),
            Ok(Err(e)) => { println!("os-drive: {e}"); return ExitCode::FAILURE; }
            Err(_) => { println!("os-drive: the driver thread panicked"); return ExitCode::FAILURE; }
        }
    }
    if let Some(total) = total {
        println!("drove {} of {total} frames; {} frames differ from the mirror", out.driven, out.mismatches.len());
        for m in out.mismatches.iter().take(5) { println!("  {m}"); }
        if out.driven < total || (strict && !out.mismatches.is_empty()) { return ExitCode::FAILURE; }
    }
    ExitCode::SUCCESS
}

fn main() -> ExitCode {
    let args = noema_host_egui::telemetry::init(std::env::args().collect());
    noema_host_egui::telemetry::mark("main");
    noema_host_egui::telemetry::set_heap_probe(noema_host_egui::telemetry::heap_probe);
    let code = run(args);
    noema_host_egui::telemetry::finish();
    code
}

fn run(args: Vec<String>) -> ExitCode {
    match args.get(1).map(String::as_str) {
        Some("record") if args.len() >= 4 => {
            note_view_only();
            let (cli, extra) = match grants(&args[4..]) { Ok(g) => g, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            let (mut script_text, mut canvases) = (None, Vec::new());
            let (mut intent_text, mut egui_log, mut screen) = (None, None, noema_host_egui::headless::SCREEN);
            let (mut view_dump, mut view_dump_v1, mut snapshots): (Option<String>, Option<String>, Option<String>) = (None, None, None);
            let (mut mute, mut picks): (Vec<String>, Vec<String>) = (Vec::new(), Vec::new());
            let mut rest = extra.iter();
            while let Some(a) = rest.next() {
                match (a.as_str(), rest.next()) {
                    ("--script", Some(path)) => match std::fs::read_to_string(path) {
                        Ok(t) => script_text = Some(t),
                        Err(e) => { eprintln!("--script {path}: {e}"); return ExitCode::from(2); }
                    },
                    ("--intent", Some(path)) => match std::fs::read_to_string(path) {
                        Ok(t) => intent_text = Some(t),
                        Err(e) => { eprintln!("--intent {path}: {e}"); return ExitCode::from(2); }
                    },
                    ("--egui-log", Some(path)) => egui_log = Some(path.clone()),
                    ("--view-dump", Some(path)) => view_dump = Some(path.clone()),
                    ("--view-dump-v1", Some(path)) => view_dump_v1 = Some(path.clone()),
                    ("--snapshots", Some(dir)) => snapshots = Some(dir.clone()),
                    ("--mute", Some(sel)) => mute.push(sel.clone()),
                    ("--pick", Some(path)) => picks.push(path.clone()),
                    ("--screen", Some(v)) => match v.split_once('x').and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?))) {
                        Some(wh) => screen = wh,
                        None => { eprintln!("--screen takes WxH"); return ExitCode::from(2); }
                    },
                    ("--canvas", Some(spec)) => match spec.split_once(':').and_then(|(id, p)| Some((id.parse::<u32>().ok()?, p.to_string()))) {
                        Some(c) => canvases.push(c),
                        None => { eprintln!("--canvas takes ID:PNG"); return ExitCode::from(2); }
                    },
                    _ => { eprintln!("unknown argument {a}"); return ExitCode::from(2); }
                }
            }
            let auth = cli.unwrap_or_else(default_authority);
            let mut header = trace::encode_grants(&auth.tokens());
            // the files the run's pick requests get, in order (`--pick`, repeated; one default file without it)
            let io = if picks.is_empty() { ScriptedIo::new([PickResult::Picked(PICKED.to_string())]) }
                else { ScriptedIo::new(picks.iter().map(|p| PickResult::Picked(p.clone()))) };
            let mut s = S::with_host(Host::new(auth.clone()).with_io(Box::new(io)));
            for m in &mute {
                match noema_host_egui::address::Selector::parse(m) {
                    Ok(sel) => s.mute.push(sel),
                    Err(e) => { eprintln!("--mute {m}: {e}"); return ExitCode::from(2); }
                }
            }
            s.snapshots = snapshots.map(std::path::PathBuf::from);
            if egui_log.is_some() { s.egui_log = Some(Vec::new()); }
            let ran = match (&intent_text, &script_text) {
                (Some(t), _) => {
                    let h = trace::Header { screen, mute: mute.clone(), ..Default::default() };
                    header = trace::encode_header(&h, &auth.tokens());
                    s.begin_platform(&h, 0).and_then(|_| noema_host_egui::intent::run(&mut s, t))
                }
                (None, Some(t)) => noema_host_egui::script::run(&mut s, t),
                (None, None) => script(&mut s).map_err(|e| e.to_string()),
            };
            if let Err(e) = ran { eprintln!("{e}"); return ExitCode::FAILURE; }
            // the pixels of a canvas the last frame shows, as the program gave them (1 pixel per canvas pixel)
            if !canvases.is_empty() {
                let view = match s.current_view() { Ok(v) => v, Err(e) => { eprintln!("{e}"); return ExitCode::FAILURE; } };
                for (id, path) in &canvases {
                    let Some(c) = noema_host_egui::script::canvas_at(&view.nodes, *id, s.layout.surfaces.as_ref()) else {
                        eprintln!("--canvas: canvas {id} is not on screen at the end of the run"); return ExitCode::FAILURE;
                    };
                    let (w, h, px) = (c.w, c.h, c.pixels);
                    let rgba: Vec<u8> = px.iter().flat_map(|p| p.to_le_bytes()).collect();
                    std::fs::write(path, noema_host_egui::png::encode_rgba(w, h, &rgba)).expect("write canvas png");
                    println!("canvas {id} {w} x {h} -> {path}");
                }
            }
            if let Some(path) = &view_dump {
                match s.address_table() {
                    Ok(t) => std::fs::write(path, t.write_dump()).expect("write view dump"),
                    Err(e) => { eprintln!("{e}"); return ExitCode::FAILURE; }
                }
            }
            if let Some(path) = &view_dump_v1 {
                let view = match s.current_view() { Ok(v) => v, Err(e) => { eprintln!("{e}"); return ExitCode::FAILURE; } };
                let mut text = noema_host_egui::script::dump_view(&view.nodes);
                if let Some((x, y)) = s.pointer() { text.push_str(&format!("pointer {x} {y}\n")); }
                std::fs::write(path, text).expect("write view dump");
            }
            std::fs::write(&args[2], header + &trace::encode(&s.trace)).expect("write trace");
            if let (Some(p), Some(l)) = (&egui_log, &s.egui_log) { std::fs::write(p, l.join("\n") + "\n").expect("write egui log"); }
            std::fs::write(&args[3], transcript(&s)).expect("write transcript");
            println!("recorded {} frames, {} transcript lines", s.trace.len(), s.host.transcript.len());
            ExitCode::SUCCESS
        }
        Some("replay") if args.len() >= 4 => {
            let text = std::fs::read_to_string(&args[2]).expect("read trace");
            let frames = trace::decode(&text).expect("decode trace");
            let (cli, extra) = match grants(&args[4..]) { Ok(g) => g, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            let egui_log = match extra.as_slice() {
                [] => None,
                [f, p] if f == "--egui-log" => Some(p.clone()),
                _ => { eprintln!("unknown argument {}", extra[0]); return ExitCode::from(2); }
            };
            let auth = match authority_for(&text, cli.as_ref()) { Ok(a) => a, Err(e) => { eprintln!("{e}"); return ExitCode::from(2); } };
            let expected = std::fs::read_to_string(&args[3]).expect("read transcript");
            let mut s = S::new(auth);
            if egui_log.is_some() { s.egui_log = Some(Vec::new()); }
            match trace::header_of(&text) {
                Ok(Some(h)) => {
                    for m in &h.mute {
                        match noema_host_egui::address::Selector::parse(m) {
                            Ok(sel) => s.mute.push(sel),
                            Err(e) => { eprintln!("mute {m}: {e}"); return ExitCode::from(2); }
                        }
                    }
                    let t0 = match frames.first().and_then(|f| f.first()) { Some(trace::Input::At(t)) => *t, _ => 0 };
                    if let Err(e) = s.begin_platform(&h, t0) { eprintln!("{e}"); return ExitCode::FAILURE; }
                }
                Ok(None) => {}
                Err(e) => { eprintln!("{e}"); return ExitCode::from(2); }
            }
            if let Err(e) = s.replay(&frames) { eprintln!("{e}"); return ExitCode::FAILURE; }
            if let (Some(p), Some(l)) = (&egui_log, &s.egui_log) { std::fs::write(p, l.join("\n") + "\n").expect("write egui log"); }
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
        Some("intents") if args.len() == 3 => {
            match std::fs::read_to_string(&args[2]).map_err(|e| e.to_string()).and_then(|t| trace::decode(&t)) {
                Ok(frames) => { print!("{}", trace::intents(&frames)); ExitCode::SUCCESS }
                Err(e) => { eprintln!("intents: {}: {e}", args[2]); ExitCode::FAILURE }
            }
        }
        Some("resolve") if args.len() >= 4 => {
            use noema_host_egui::address::{Selector, Table};
            let all = args[4..].iter().any(|a| a == "--all");
            let table = match std::fs::read_to_string(&args[2]).map_err(|e| e.to_string()).and_then(|t| Table::read_dump(&t)) {
                Ok(t) => t,
                Err(e) => { eprintln!("resolve: {}: {e}", args[2]); return ExitCode::FAILURE; }
            };
            let sel = match Selector::parse(&args[3]) { Ok(s) => s, Err(e) => { eprintln!("resolve: selector {}", e); return ExitCode::from(2); } };
            let one = |e: &noema_host_egui::address::Entry| Table { header: Default::default(), entries: vec![e.clone()] }.write_dump().lines().last().unwrap_or("").to_string();
            if all {
                for r in table.resolve_all(&sel) { println!("{}", one(&r.entry)); }
                return ExitCode::SUCCESS;
            }
            match table.resolve(&sel) {
                Ok(r) => {
                    println!("{}", one(&r.entry));
                    for step in &r.reach { println!("reach {step}"); }
                    ExitCode::SUCCESS
                }
                Err(e) => { println!("{e}"); ExitCode::FAILURE }
            }
        }
        Some("addresses") if args.len() >= 4 && args[2] == "--compare" => {
            let mut dumps = Vec::new();
            for f in &args[3..] {
                match std::fs::read_to_string(f).map_err(|e| e.to_string()).and_then(|t| noema_host_egui::address::Table::read_dump(&t)) {
                    Ok(t) => dumps.push((f.clone(), t)),
                    Err(e) => { eprintln!("addresses: {f}: {e}"); return ExitCode::FAILURE; }
                }
            }
            let v = noema_host_egui::address::compare(&dumps);
            for l in &v { println!("{l}"); }
            if v.is_empty() { println!("addresses stable across {} dumps", dumps.len()); ExitCode::SUCCESS } else { ExitCode::FAILURE }
        }
        _ => {
            eprintln!("usage: noema-app record <trace> <transcript> [--script FILE | --intent FILE] [--canvas ID:PNG]... [--view-dump FILE] [--view-dump-v1 FILE] [--snapshots DIR] [--mute SELECTOR]... [--pick PATH]... [GRANTS] | replay <trace> <transcript> [GRANTS] | window [--size WxH] [--one-pixel-per-point] [--no-dither] [--preload TRACE[:N]] [--drive TRACE] [--resize-drag WxH,WxH[:FRAMES[:IDLE]]] [--shot PNG[:FRAME]] [--frames N] [GRANTS] | intents TRACE | resolve DUMP SELECTOR [--all] | addresses --compare DUMP...; GRANTS: [--grant app.open_url] [--grant app.pick_file] [--grant-write DIR]...");
            ExitCode::from(2)
        }
    }
}
