//! The eframe window: the same loop as `headless`, on wgpu.  The program clock is the window's own time
//! (`clock_base_ms` plus seconds since start), the one place a clock is read; the program only ever sees it as the
//! `now` argument of `step`.

use crate::command::Authority;
use crate::host::{Host, Program};
use crate::ui::{draw, Layout};
use std::path::PathBuf;

/// Options of a window run (smoke runs, a screenshot, a program resumed from a replayed trace).
#[derive(Clone, Debug)]
pub struct WindowOpts {
    /// close the window after this many frames; `None` runs until closed
    pub max_frames: Option<u64>,
    /// the program clock at the window's first frame (ms), so a host resumed from a replay keeps its time
    pub clock_base_ms: u64,
    /// save a screenshot of the window to `path` after the given number of frames, then close
    pub screenshot: Option<(PathBuf, u64)>,
    /// the window's inner size in logical points
    pub size: (f32, f32),
    /// one pixel per point: the window is `size` pixels and a screenshot is `size` pixels, whatever the display's
    /// scale (a 1920x1080 view is a 1920x1080 image on a 1.25-scale display); off keeps the display's own scale
    pub one_pixel_per_point: bool,
    /// the renderer's dithering (noise that hides banding in gradients); on by default, off gives flat colours
    /// whose pixels are the exact result of the draw, for captures that are compared
    pub dithering: bool,
    /// input frames fed to the window as its own input, one per frame, once the window has its size; the program
    /// clock follows the trace's (`headless::clock_ms`) while they last
    pub drive: crate::trace::Frames,
    /// close the window once the result of the first driven input has been presented (startup measurements)
    pub close_after_input: bool,
}

impl Default for WindowOpts {
    fn default() -> Self {
        WindowOpts { max_frames: None, clock_base_ms: 0, screenshot: None, size: (1920.0, 1080.0),
            one_pixel_per_point: false, dithering: true, drive: Vec::new(), close_after_input: false }
    }
}

pub struct App<P: Program> {
    pub host: Host<P>,
    layout: Layout,
    opts: WindowOpts,
    frames: u64,
    shot_requested: bool,
    shot_done: std::sync::Arc<std::sync::atomic::AtomicBool>,
    scale_stage: u8,
    /// the next frame of `opts.drive` to feed, once the window has its size
    driven: usize,
    /// frames run with the window at its size, before driving starts
    settled: u64,
    /// per-frame times and sizes, when telemetry is on (`telemetry`)
    telemetry: Option<crate::telemetry::Frames>,
}

impl<P: Program> App<P> {
    pub fn new(host: Host<P>, opts: WindowOpts) -> Self {
        App { host, layout: Layout::default(), opts, frames: 0, shot_requested: false, shot_done: Default::default(), scale_stage: 0, driven: 0, settled: 0,
            telemetry: crate::telemetry::Frames::new() }
    }
}

impl<P: Program> App<P> {
    /// Driving starts two frames after the window was asked for its size (or at once without a size request).
    fn driving(&self) -> bool {
        (!self.opts.one_pixel_per_point || self.scale_stage >= 2) && self.settled >= 2 && self.driven < self.opts.drive.len()
    }
}

impl<P: Program> eframe::App for App<P> {
    fn raw_input_hook(&mut self, _ctx: &egui::Context, raw: &mut egui::RawInput) {
        if self.driving() {
            crate::telemetry::mark("input_fed");
            let f = &self.opts.drive[self.driven];
            for i in f {
                // a driving trace's `started` is not this run's: the window's host has started already
                if let crate::trace::Input::Host(r) = i { self.host.feed_recorded(r.clone()); }
            }
            // the trace is the input of this frame: the window's own pointer and keys are not mixed in
            raw.events = f.iter().filter_map(crate::trace::Input::to_egui).collect();
            self.driven += 1;
        }
    }

    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        // the start of frame n+1 is after frame n was presented (eframe presents when `ui` returns)
        match self.frames {
            0 => crate::telemetry::mark("frame1_begin"),
            1 => crate::telemetry::mark("frame1_presented"),
            _ => {}
        }
        if crate::telemetry::has("input_visible") { crate::telemetry::mark("input_presented"); }
        if crate::telemetry::has("input_handled") { crate::telemetry::mark("input_visible_begin"); }
        if self.opts.one_pixel_per_point && self.scale_stage < 2 {
            // points are pixels from here on.  The window is asked for `size` of them one frame later: a size
            // command is converted with the scale in force when it is handled, so the first frame sets the scale
            // and the second asks for the size.
            let ctx = ui.ctx();
            if self.scale_stage == 0 {
                ctx.set_pixels_per_point(1.0);
            } else {
                ctx.send_viewport_cmd(egui::ViewportCommand::InnerSize(egui::vec2(self.opts.size.0, self.opts.size.1)));
            }
            self.scale_stage += 1;
        }
        if !self.opts.one_pixel_per_point || self.scale_stage >= 2 { self.settled += 1; }
        let now = if !self.opts.drive.is_empty() {
            self.opts.clock_base_ms + crate::headless::clock_ms(self.driven as u64)
        } else {
            self.opts.clock_base_ms + (ui.input(|i| i.time) * 1000.0) as u64
        };
        let t0 = self.telemetry.as_mut().map(|t| t.begin_frame());
        let mut times = crate::telemetry::FrameTimes::default();
        let ta = crate::telemetry::Stopwatch::start();
        self.host.advance(now);
        times.advance_ns = ta.ns();
        let area = ui.max_rect().size();
        let viewed = self.host.view_timed(area.x, area.y);
        match &viewed {
            Ok(view) => {
                let td = crate::telemetry::Stopwatch::start();
                self.layout.clock_ms = Some(now as i64);
                let events = draw(ui, &**view, &mut self.layout);
                times.draw_ns = td.ns();
                // the first event a driven input raised: the program handles it in this frame
                if !events.is_empty() && crate::telemetry::has("input_fed") { crate::telemetry::mark("input_handled"); }
                let tx = crate::telemetry::Stopwatch::start();
                for e in events { self.host.dispatch(now, e); }
                times.dispatch_ns = tx.ns();
                if self.layout.title.as_deref() != Some(view.title.as_str()) {
                    ui.ctx().send_viewport_cmd(egui::ViewportCommand::Title(view.title.clone()));
                    self.layout.title = Some(view.title.clone());
                }
            }
            Err(e) => { ui.colored_label(egui::Color32::RED, e.to_string()); }
        }
        let ctx = ui.ctx().clone();
        if let (Some(t), Some(t0)) = (self.telemetry.as_mut(), t0) {
            times.total_ns = t0.elapsed().as_nanos() as u64;
            let (host, layout) = (&self.host, &self.layout);
            t.end_frame(times, host.prof, viewed.as_ref().ok().map(|v| &**v), || {
                let mut s = host.sizes();
                s.extend(layout.sizes());
                s.extend(crate::telemetry::egui_sizes(&ctx));
                s
            });
        }
        self.host.prof = Default::default();
        // a window records no trace: drop the platform results of this frame
        let _ = self.host.take_log();
        let fx = &mut self.host.effects;
        if fx.dirty_window {
            if let Some(t) = &fx.title { ctx.send_viewport_cmd(egui::ViewportCommand::Title(t.clone())); }
            if let Some(c) = fx.clipboard.take() { ctx.copy_text(c); }
            if fx.close { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
            fx.dirty_window = false;
        }
        self.frames += 1;
        if self.frames == 1 { crate::telemetry::mark("frame1_end"); }
        if crate::telemetry::has("input_visible_begin") { crate::telemetry::mark("input_visible"); }
        if self.opts.close_after_input && crate::telemetry::has("input_presented") {
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
        }
        // a screenshot is requested once; the callback saves it and raises `shot_done`
        if let Some((path, after)) = &self.opts.screenshot {
            if self.frames >= *after && !self.shot_requested {
                self.shot_requested = true;
                let path = path.clone();
                let done = self.shot_done.clone();
                ctx.request_screenshot(move |img| {
                    let [w, h] = img.resolution();
                    let rgba: Vec<u8> = img.pixels().iter().flat_map(|p| p.to_array()).collect();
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
    run_host_with(title, host, opts, crate::gpu::prepare())
}

/// Run a host in a native window on a graphics device whose creation started earlier (`gpu::prepare`), so the
/// caller's own setup overlaps it.  The telemetry trace is written when the window closes.
#[cfg(not(target_arch = "wasm32"))]
pub fn run_host_with<P: Program + 'static>(title: &str, host: Host<P>, opts: WindowOpts, gpu: crate::gpu::Prepared) -> eframe::Result {
    let size = opts.size;
    let mut options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_inner_size([size.0, size.1]).with_title(title),
        dithering: opts.dithering,
        event_loop_builder: Some(Box::new(|_| crate::telemetry::mark("event_loop"))),
        window_builder: Some(Box::new(|b| { crate::telemetry::mark("window_build"); b })),
        ..Default::default()
    };
    options.wgpu_options.wgpu_setup = crate::gpu::setup(gpu);
    crate::telemetry::mark("window_requested");
    let r = eframe::run_native(title, options, Box::new(move |cc| {
        crate::telemetry::note("window_created", || cc.wgpu_render_state.as_ref().map(|rs| {
            let i = rs.adapter.get_info();
            vec![("backend", format!("{:?}", i.backend)), ("adapter", i.name), ("format", format!("{:?}", rs.target_format))]
        }).unwrap_or_default());
        Ok(Box::new(App::<P>::new(host, opts)))
    }));
    crate::telemetry::finish();
    r
}
