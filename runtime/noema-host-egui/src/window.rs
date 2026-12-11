//! The eframe window: the same loop as `headless`, on wgpu.

use crate::command::Authority;
use crate::host::{Host, Program};
use crate::ui::{draw, Layout};

pub struct App<P: Program> {
    pub host: Host<P>,
    layout: Layout,
    /// close the window after this many frames (smoke runs); `None` runs until closed
    pub max_frames: Option<u64>,
    frames: u64,
}

impl<P: Program> App<P> {
    pub fn new(authority: Authority, max_frames: Option<u64>) -> Self {
        App { host: Host::new(authority), layout: Layout::default(), max_frames, frames: 0 }
    }
}

impl<P: Program> eframe::App for App<P> {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        match self.host.view() {
            Ok(view) => {
                let events = draw(ui, &view, &mut self.layout);
                for e in events { self.host.dispatch(e); }
            }
            Err(e) => { ui.colored_label(egui::Color32::RED, e.to_string()); }
        }
        let ctx = ui.ctx().clone();
        let fx = &mut self.host.effects;
        if fx.dirty_window {
            if let Some(t) = &fx.title { ctx.send_viewport_cmd(egui::ViewportCommand::Title(t.clone())); }
            if let Some(c) = fx.clipboard.take() { ctx.copy_text(c); }
            fx.dirty_window = false;
        }
        self.frames += 1;
        if let Some(m) = self.max_frames {
            if self.frames >= m { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
            ctx.request_repaint();
        }
    }
}

/// Run `P` in a native window.
#[cfg(not(target_arch = "wasm32"))]
pub fn run<P: Program + 'static>(title: &str, authority: Authority, max_frames: Option<u64>) -> eframe::Result {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_inner_size([640.0, 400.0]).with_title(title),
        ..Default::default()
    };
    eframe::run_native(title, options, Box::new(move |_cc| Ok(Box::new(App::<P>::new(authority, max_frames)))))
}
