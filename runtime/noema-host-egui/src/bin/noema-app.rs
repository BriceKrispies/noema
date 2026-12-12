//! Any application emitted from a store, on the egui host.
//!
//! `noema-app record <trace> <transcript>`: run the generic scripted user through egui frames; write the input
//!   trace and the event/command/outcome transcript.  The file dialog is a test double (it answers with
//!   `app-files/picked.txt`) and files are written under `app-files` of the working directory.
//! `noema-app replay <trace> <transcript>`: replay a trace into a fresh host and compare transcripts.
//! `noema-app window [--size WxH] [--one-pixel-per-point] [--no-dither] [--preload TRACE[:FRAMES]] [--shot PNG[:FRAME]] [--frames N]`: the app in an
//!   eframe/wgpu window (default 1920x1080); with `--preload` it starts from the state a replayed trace reached.
//!   `--one-pixel-per-point` makes the window and a `--shot` capture exactly `--size` pixels whatever the display's
//!   scale (a 1920x1080 view is a 1920x1080 PNG on a 1.25-scale display); `--no-dither` turns the renderer's
//!   dithering off, so flat colours are drawn exactly (both are `WindowOpts` settings of the host).

use noema_host_egui::app::{default_authority, AppProgram, FILES_DIR};
use noema_host_egui::host::Host;
use noema_host_egui::hostio::{NativeIo, PickResult, ScriptedIo};
use noema_host_egui::headless::{script, Session};
use noema_host_egui::host::Program;
use noema_host_egui::trace;
use std::process::ExitCode;

type S = Session<AppProgram>;

fn transcript(s: &S) -> String { s.host.transcript.join("\n") + "\n" }

fn note_view_only() {
    if !<AppProgram as Program>::INPUT {
        eprintln!("view-only application (init and view only): input is not delivered in this mode");
    }
}

#[cfg(feature = "window")]
fn window(args: &[String]) -> ExitCode {
    use noema_host_egui::window::{run_host, WindowOpts};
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
            let mut fs = trace::decode(&std::fs::read_to_string(&path).expect("read trace")).expect("decode trace");
            if let Some(n) = frames { fs.truncate(n); }
            let mut s = S::new(default_authority());
            s.replay(&fs).expect("view");
            let (host, now) = s.into_host();
            opts.clock_base_ms = now;
            println!("preloaded {} frames, program clock {now} ms", fs.len());
            host
        }
        None => Host::new(default_authority()),
    };
    // the window is the desktop: URLs go to the system's opener, and there is no file dialog backend
    let host = host.with_io(Box::new(NativeIo));
    match run_host("Noema", host, opts) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => { eprintln!("window: {e}"); ExitCode::FAILURE }
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("record") if args.len() == 4 => {
            note_view_only();
            let io = ScriptedIo::new([PickResult::Picked(format!("{FILES_DIR}/picked.txt"))]);
            let mut s = S::with_host(Host::new(default_authority()).with_io(Box::new(io)));
            if let Err(e) = script(&mut s) { eprintln!("{e}"); return ExitCode::FAILURE; }
            std::fs::write(&args[2], trace::encode(&s.trace)).expect("write trace");
            std::fs::write(&args[3], transcript(&s)).expect("write transcript");
            println!("recorded {} frames, {} transcript lines", s.trace.len(), s.host.transcript.len());
            ExitCode::SUCCESS
        }
        Some("replay") if args.len() == 4 => {
            let frames = trace::decode(&std::fs::read_to_string(&args[2]).expect("read trace")).expect("decode trace");
            let expected = std::fs::read_to_string(&args[3]).expect("read transcript");
            let mut s = S::new(default_authority());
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
            eprintln!("usage: noema-app record <trace> <transcript> | replay <trace> <transcript> | window [--size WxH] [--one-pixel-per-point] [--no-dither] [--preload TRACE[:N]] [--shot PNG[:FRAME]] [--frames N]");
            ExitCode::from(2)
        }
    }
}
