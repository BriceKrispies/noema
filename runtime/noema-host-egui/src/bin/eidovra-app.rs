//! The first Eidovra slice (palette, sprite creation, status bar, autosave wake), emitted by Noema from the store
//! definitions `eid.impl.app.*`, on the egui host.
//!
//! `eidovra-app record <trace> <transcript> <marks>`: run the scripted user through egui frames; write the input
//!   trace, the event/command/outcome transcript and the named frame counts of the script.
//! `eidovra-app replay <trace> <transcript>`: replay a trace into a fresh host and compare transcripts.
//! `eidovra-app window [--preload TRACE[:FRAMES]] [--shot PNG[:FRAME]] [--frames N]`: the app in an eframe/wgpu
//!   window; with `--preload` it starts from the state a replayed trace reached (and that trace's clock).

use noema_host_egui::eidovra::{default_authority, EidovraProgram};
use noema_host_egui::headless::Session;
use noema_host_egui::model::ModelError;
use noema_host_egui::trace::{self, Input};
use noema_host_egui::ui::{CANVAS_SCALE, MENU_TITLE_BASE};
use std::process::ExitCode;

type S = Session<EidovraProgram>;

const WIDTH: u32 = 1;
const HEIGHT: u32 = 2;
const NAME: u32 = 3;
const PALETTE: u32 = 4;
const MODE: u32 = 5;
const NEW_SPRITE: u32 = 10;
const QUIT: u32 = 11;

fn transcript(s: &S) -> String { s.host.transcript.join("\n") + "\n" }

fn menu_pick(s: &mut S, item: u32) -> Result<(), ModelError> {
    s.click(MENU_TITLE_BASE)?;
    s.frame(vec![])?;
    s.click(item)
}

/// Press on palette swatch (x, y) of the 8-wide canvas and release.
fn pick_swatch(s: &mut S, x: u32, y: u32) -> Result<(), ModelError> {
    let r = *s.layout.rects.get(&PALETTE).expect("palette canvas");
    let at = (r.min.x + (x as f32 + 0.5) * CANVAS_SCALE, r.min.y + (y as f32 + 0.5) * CANVAS_SCALE);
    s.frame(vec![Input::Move(at.0, at.1)])?;
    s.frame(vec![Input::Down(at.0, at.1)])?;
    s.frame(vec![Input::Up(at.0, at.1)])?;
    s.frame(vec![]).map(|_| ())
}

fn drag(s: &mut S, id: u32, dx: f32) -> Result<(), ModelError> {
    let c = s.layout.rects.get(&id).expect("number field").center();
    s.frame(vec![Input::Move(c.x, c.y)])?;
    s.frame(vec![Input::Down(c.x, c.y)])?;
    s.frame(vec![Input::Move(c.x + dx / 2.0, c.y)])?;
    s.frame(vec![Input::Move(c.x + dx, c.y)])?;
    s.frame(vec![Input::Up(c.x + dx, c.y)])?;
    s.frame(vec![]).map(|_| ())
}

/// The scripted user.  Returns the marks: a name and the number of frames run when the user reached it.
fn script(s: &mut S) -> Result<Vec<(&'static str, usize)>, ModelError> {
    let mut marks = Vec::new();
    s.frame(vec![])?;
    s.frame(vec![])?;
    marks.push(("start", s.trace.len()));
    // the palette: pick a swatch, then another; cycle the colour mode to Indexed
    pick_swatch(s, 3, 0)?;
    pick_swatch(s, 5, 1)?;
    s.click(MODE)?;
    s.click(MODE)?;
    // name the sprite: focus the field and type
    s.click(NAME)?;
    s.frame(vec![Input::Text(" v2".into())])?;
    s.frame(vec![])?;
    marks.push(("ready", s.trace.len()));
    // File, New sprite: 64 x 64 is valid
    menu_pick(s, NEW_SPRITE)?;
    marks.push(("saving", s.trace.len()));
    s.frame(vec![])?;
    // the store append completes after its latency
    let t = s.now();
    s.wait_until(t + 600)?;
    marks.push(("created", s.trace.len()));
    // a height of 0 is refused by the size rule (a drag moves the value by a quarter per point)
    drag(s, HEIGHT, -400.0)?;
    menu_pick(s, NEW_SPRITE)?;
    s.frame(vec![])?;
    marks.push(("refused", s.trace.len()));
    // a width beyond 65535 is refused too, with a valid height again
    drag(s, HEIGHT, 260.0)?;
    drag(s, WIDTH, 300000.0)?;
    menu_pick(s, NEW_SPRITE)?;
    s.frame(vec![])?;
    // wait for the autosave wake (5 s after the sprite was created), its store append and its completion
    let t = s.now();
    s.wait_until(t + 6000)?;
    marks.push(("autosaved", s.trace.len()));
    // File, Quit
    menu_pick(s, QUIT)?;
    s.frame(vec![])?;
    marks.push(("quit", s.trace.len()));
    Ok(marks)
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
            "--frames" => opts.max_frames = it.next().and_then(|v| v.parse().ok()),
            other => { eprintln!("unknown argument {other}"); return ExitCode::from(2); }
        }
    }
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
        None => noema_host_egui::host::Host::new(default_authority()),
    };
    match run_host("Eidovra", host, opts) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => { eprintln!("window: {e}"); ExitCode::FAILURE }
    }
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("record") if args.len() == 5 => {
            let mut s = S::new(default_authority());
            let marks = script(&mut s).expect("view");
            std::fs::write(&args[2], trace::encode(&s.trace)).expect("write trace");
            std::fs::write(&args[3], transcript(&s)).expect("write transcript");
            let m: String = marks.iter().map(|(n, f)| format!("{n} {f}\n")).collect();
            std::fs::write(&args[4], m).expect("write marks");
            println!("recorded {} frames, {} transcript lines", s.trace.len(), s.host.transcript.len());
            ExitCode::SUCCESS
        }
        Some("replay") if args.len() == 4 => {
            let frames = trace::decode(&std::fs::read_to_string(&args[2]).expect("read trace")).expect("decode trace");
            let expected = std::fs::read_to_string(&args[3]).expect("read transcript");
            let mut s = S::new(default_authority());
            s.replay(&frames).expect("view");
            let got = transcript(&s);
            if got == expected {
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
            eprintln!("usage: eidovra-app record <trace> <transcript> <marks> | replay <trace> <transcript> | window [--preload TRACE[:N]] [--shot PNG[:FRAME]] [--frames N]");
            ExitCode::from(2)
        }
    }
}
