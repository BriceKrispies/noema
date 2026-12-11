//! `noema-host-sample record <trace> <transcript>`: run the scripted user through egui frames, write the input
//!   trace and the event/command/outcome transcript.
//! `noema-host-sample replay <trace> <transcript>`: replay a trace into a fresh host and compare transcripts.
//! `noema-host-sample window [frames]`: the same app in an eframe/wgpu window (closes itself after `frames`).

use noema_host_egui::headless::{script, Session};
use noema_host_egui::sample::{default_authority, SampleProgram};
use noema_host_egui::trace;
use std::process::ExitCode;

fn transcript(s: &Session<SampleProgram>) -> String { s.host.transcript.join("\n") + "\n" }

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("record") if args.len() == 4 => {
            let mut s = Session::<SampleProgram>::new(default_authority());
            script(&mut s).expect("view");
            std::fs::write(&args[2], trace::encode(&s.trace)).expect("write trace");
            std::fs::write(&args[3], transcript(&s)).expect("write transcript");
            println!("recorded {} frames, {} transcript lines", s.trace.len(), s.host.transcript.len());
            ExitCode::SUCCESS
        }
        Some("replay") if args.len() == 4 => {
            let frames = trace::decode(&std::fs::read_to_string(&args[2]).expect("read trace")).expect("decode trace");
            let expected = std::fs::read_to_string(&args[3]).expect("read transcript");
            let mut s = Session::<SampleProgram>::new(default_authority());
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
        Some("window") => {
            let frames = args.get(2).and_then(|n| n.parse().ok());
            match noema_host_egui::window::run::<SampleProgram>("Noema host sample", default_authority(), frames) {
                Ok(()) => ExitCode::SUCCESS,
                Err(e) => { eprintln!("window: {e}"); ExitCode::FAILURE }
            }
        }
        _ => { eprintln!("usage: noema-host-sample record|replay <trace> <transcript> | window [frames]"); ExitCode::from(2) }
    }
}
