//! The trusted host runtime of Noema-emitted programs (WG-6581, WG-6583).
//!
//! A program is three emitted pure functions: `init`, `step(state, event) -> (state, commands)` and
//! `view(state, w, h) -> frame`.  This crate owns everything effectful around them: it draws the view model
//! with egui, turns input into typed events, and executes commands only when their authority is granted
//! (default deny).  Nothing in it knows an application: `app` is the generic bridge to any application emitted from a store.
//!
//! The same declaration is in `codegen/Codegen/HostEgui.lean`; `command::OPS` and `host::Authority` mirror it and
//! `NoemaTests.HostTest` checks the pins.
#![deny(unsafe_code)]

pub mod app;
pub mod command;
pub mod host;
pub mod hostio;
pub mod model;
pub mod platform;
pub mod human;
pub mod intent;
pub mod png;
pub mod trace;
pub mod ui;
pub mod layoutcheck;
pub mod address;
pub mod telemetry;
pub mod framelog;
#[cfg(all(feature = "window", not(target_arch = "wasm32")))]
pub mod gpu;
#[cfg(feature = "window")]
pub mod window;
#[cfg(feature = "window")]
pub mod shim;
#[cfg(all(windows, feature = "os-input", debug_assertions))]
pub mod osinput;
pub mod headless;
pub mod script;
#[cfg(all(target_arch = "wasm32", feature = "window"))]
#[allow(unsafe_code)]
pub mod web;

/// wasm32 entry for a runtime with no JavaScript glue: replays the embedded sample trace through the headless
/// loop and exposes the transcript in linear memory.  Compiled only for wasm32.
#[cfg(target_arch = "wasm32")]
#[allow(unsafe_code)]
pub mod wasm_replay {
    use std::sync::OnceLock;
    static OUT: OnceLock<String> = OnceLock::new();
    const TRACE: &str = include_str!("../trace/app.trace");
    fn out() -> &'static str {
        OUT.get_or_init(|| {
            let frames = crate::trace::decode(TRACE).expect("trace");
            // the trace runs under the grants it recorded
            let auth = crate::command::replay_authority(crate::trace::grants_of(TRACE).as_deref(), None, &crate::app::default_authority())
                .expect("grants");
            let mut s = crate::headless::Session::<crate::app::AppProgram>::new(auth);
            s.replay(&frames).expect("view");
            s.host.transcript.join("\n") + "\n"
        })
    }
    #[no_mangle]
    pub extern "C" fn transcript_ptr() -> *const u8 { out().as_ptr() }
    #[no_mangle]
    pub extern "C" fn transcript_len() -> usize { out().len() }
}
