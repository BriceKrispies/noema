//! The eframe window: the same loop as `headless`, on wgpu.  The program clock is the window's own time
//! (`clock_base_ms` plus seconds since start), the one place a clock is read; the program only ever sees it as the
//! `now` argument of `step`.

use crate::command::Authority;
use crate::host::{Host, Program};
use crate::ui::{draw, Layout};
use std::path::PathBuf;

/// Options of a window run (smoke runs, a screenshot, a program resumed from a replayed trace).
#[derive(Clone, Debug, Default)]
pub struct WindowOpts {
    /// close the window after this many frames; `None` runs until closed
    pub max_frames: Option<u64>,
    /// the program clock at the window's first frame (ms), so a host resumed from a replay keeps its time
    pub clock_base_ms: u64,
    /// save a screenshot of the window to `path` after the given number of frames, then close
    pub screenshot: Option<(PathBuf, u64)>,
}

pub struct App<P: Program> {
    pub host: Host<P>,
    layout: Layout,
    opts: WindowOpts,
    frames: u64,
    shot_requested: bool,
    shot_done: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl<P: Program> App<P> {
    pub fn new(host: Host<P>, opts: WindowOpts) -> Self {
        App { host, layout: Layout::default(), opts, frames: 0, shot_requested: false, shot_done: Default::default() }
    }
}

impl<P: Program> eframe::App for App<P> {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let now = self.opts.clock_base_ms + (ui.input(|i| i.time) * 1000.0) as u64;
        self.host.advance(now);
        match self.host.view() {
            Ok(view) => {
                let events = draw(ui, &view, &mut self.layout);
                for e in events { self.host.dispatch(now, e); }
            }
            Err(e) => { ui.colored_label(egui::Color32::RED, e.to_string()); }
        }
        let ctx = ui.ctx().clone();
        let fx = &mut self.host.effects;
        if fx.dirty_window {
            if let Some(t) = &fx.title { ctx.send_viewport_cmd(egui::ViewportCommand::Title(t.clone())); }
            if let Some(c) = fx.clipboard.take() { ctx.copy_text(c); }
            if fx.close { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
            fx.dirty_window = false;
        }
        self.frames += 1;
        // a screenshot is requested once; the callback saves it and raises `shot_done`
        if let Some((path, after)) = &self.opts.screenshot {
            if self.frames >= *after && !self.shot_requested {
                self.shot_requested = true;
                let path = path.clone();
                let done = self.shot_done.clone();
                ctx.request_screenshot(move |img| {
                    let [w, h] = img.size;
                    let rgba: Vec<u8> = img.pixels.iter().flat_map(|p| p.to_array()).collect();
                    let png = crate::png::encode_rgba(w as u32, h as u32, &rgba);
                    match std::fs::write(&path, png) {
                        Ok(()) => println!("screenshot {} ({w} x {h})", path.display()),
                        Err(e) => eprintln!("screenshot: {e}"),
                    }
                    done.store(true, std::sync::atomic::Ordering::SeqCst);
                });
            }
            if self.shot_done.load(std::sync::atomic::Ordering::SeqCst) { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
        }
        if let Some(m) = self.opts.max_frames {
            if self.frames >= m { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
        }
        // timers and store completions come due without input: repaint soon
        ctx.request_repaint_after(std::time::Duration::from_millis(30));
    }
}

/// Run `P` in a native window from its initial state.
#[cfg(not(target_arch = "wasm32"))]
pub fn run<P: Program + 'static>(title: &str, authority: Authority, max_frames: Option<u64>) -> eframe::Result {
    run_host(title, Host::<P>::new(authority), WindowOpts { max_frames, ..Default::default() })
}

/// Run a host (fresh, or resumed from a replayed trace) in a native window.
#[cfg(not(target_arch = "wasm32"))]
pub fn run_host<P: Program + 'static>(title: &str, host: Host<P>, opts: WindowOpts) -> eframe::Result {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_inner_size([640.0, 400.0]).with_title(title),
        ..Default::default()
    };
    eframe::run_native(title, options, Box::new(move |_cc| Ok(Box::new(App::<P>::new(host, opts)))))
}
