//! The eframe window: the same loop as `headless`, on wgpu.  The program clock is the window's own time
//! (`clock_base_ms` plus seconds since start), the one place a clock is read; the program only ever sees it as the
//! `now` argument of `step`.
//!
//! The window runs on the host's own winit event loop behind the input shim (`shim`, docs/design/input-injection.md):
//! with no mode the shim passes every event through.  `--record` copies the person's input at the shim into a
//! platform trace; a platform trace given to `--drive` is handed to eframe as winit events in place of the person's
//! input, frame by frame on the recording's clock.  A legacy trace given to `--drive` still replaces egui's input per
//! frame, as before.

use crate::command::Authority;
use crate::host::{Host, Program};
use crate::trace::{Frames, Header, Input};
use crate::ui::{draw, Layout};
use std::cell::RefCell;
use std::path::PathBuf;
use std::rc::Rc;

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
    /// clock follows the trace's (`headless::clock_ms`) while they last (a legacy trace)
    pub drive: crate::trace::Frames,
    /// close the window once the result of the first driven input has been presented (startup measurements)
    pub close_after_input: bool,
    /// a platform trace to drive the window with, through the shim
    pub platform: Option<(Header, Frames)>,
    /// record the person's input at the shim (the recording is in `shim::Outcome` when the run ends)
    pub record: bool,
    /// close the window once a platform drive has run its last frame
    pub close_after_drive: bool,
    /// a platform drive hands each frame over no earlier than its recorded time (the recording's pace, WG-6867)
    pub pace: bool,
    /// a platform drive keeps a frame log (`framelog`), returned in `shim::Outcome::frame_log`
    pub frame_log: bool,
    /// a scripted live resize of the window (a drag of its edge), measured per phase; see [`ResizeDrag`]
    pub resize_drag: Option<ResizeDrag>,
}

/// A scripted live resize, as a person drags a window edge: each frame the window is asked for the next inner size of
/// the path, so the OS resizes the real window and sends the host the `Resized` events it sends a drag, and the surface
/// is reconfigured, drawn and presented at each size.  The run has three telemetry phases: 1 idle at the first size,
/// 2 the drag, 3 idle at the last size, then the window closes.  Needs `one_pixel_per_point` (sizes are pixels).
#[derive(Clone, Debug)]
pub struct ResizeDrag {
    /// the inner size asked for at each frame of the drag, in points
    pub path: Vec<(f32, f32)>,
    /// frames of idle (the window repainting at its own pace) measured before the drag and after it
    pub idle_frames: u32,
}

impl ResizeDrag {
    /// A drag through `waypoints`: each leg takes `frames` frames, eased like a hand (slow start, fast middle, slow end).
    pub fn through(waypoints: &[(f32, f32)], frames: u32, idle_frames: u32) -> ResizeDrag {
        let mut path = Vec::new();
        for w in waypoints.windows(2) {
            for i in 1..=frames {
                let t = i as f32 / frames as f32;
                let e = t * t * t * (t * (6.0 * t - 15.0) + 10.0);
                path.push(((w[0].0 + (w[1].0 - w[0].0) * e).round(), (w[0].1 + (w[1].1 - w[0].1) * e).round()));
            }
        }
        ResizeDrag { path, idle_frames }
    }
}

impl Default for WindowOpts {
    fn default() -> Self {
        WindowOpts { max_frames: None, clock_base_ms: 0, screenshot: None, size: (1920.0, 1080.0),
            one_pixel_per_point: false, dithering: true, drive: Vec::new(), close_after_input: false, platform: None,
            record: false, close_after_drive: false, pace: false, frame_log: false, resize_drag: None }
    }
}

/// What a frame of a platform run is (decided in `raw_input_hook`, used by `ui` and `output_hook`).
#[derive(Clone, Copy, Debug, PartialEq)]
enum Kind {
    /// the window's own stages before a platform run starts: the program is not run
    Pre,
    /// a warm-up frame: the initial view is drawn, the program is not started
    Warm,
    /// waiting for a recorded frame (or after the last): no input, the program is not run
    Idle,
    /// recorded frame `idx` at program clock `now`
    Frame { idx: usize, now: u64 },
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
    shared: Rc<RefCell<crate::shim::Shared>>,
    kind: Kind,
    /// warm-up frames still to run
    warm_left: u32,
    /// the frame the program has been advanced for in this update
    advanced: Option<usize>,
    /// the typed events of the last pass of this update (dispatched once, after all passes, as headless does)
    pass_events: Vec<crate::model::Event>,
    /// the program clock of the frame whose first pass ran last (its second pass steps at the same time)
    pass_now: u64,
    /// driving: the recorded frame whose input the hook has prepared, and that input
    staged: Option<(usize, Vec<egui::Event>)>,
    /// driving: the next recorded frame to run
    next: usize,
    /// recording: the frame time and events gathered since the last recorded frame
    candidate: Option<(u64, Vec<(u64, crate::platform::PEvent)>)>,
    last_t: Option<u64>,
    /// the scripted resize: frames run since the window settled (idle, drag, idle)
    rz_frame: u32,
}

impl<P: Program> App<P> {
    pub fn new(host: Host<P>, opts: WindowOpts, shared: Rc<RefCell<crate::shim::Shared>>) -> Self {
        // the window is the shipped build: a frame with two nodes at one address is drawn without those addresses and
        // reported, not refused (WG-6968, owner decision Q6 d); the headless test host refuses it
        let mut host = host;
        host.address_strict = false;
        let warm_left = opts.platform.as_ref().map(|(h, _)| h.warm).unwrap_or(0);
        let layout = Layout::for_surfaces(host.effects.surfaces.clone());
        App { host, layout, opts, frames: 0, shot_requested: false, shot_done: Default::default(), scale_stage: 0, driven: 0, settled: 0,
            telemetry: crate::telemetry::Frames::new(), shared, kind: Kind::Pre, warm_left, advanced: None, pass_events: Vec::new(), pass_now: 0,
            staged: None, next: 0, candidate: None, last_t: None, rz_frame: 0 }
    }

    /// Driving starts two frames after the window was asked for its size (or at once without a size request).
    fn settled_now(&self) -> bool { (!self.opts.one_pixel_per_point || self.scale_stage >= 2) && self.settled >= 2 }

    fn driving(&self) -> bool { self.settled_now() && self.driven < self.opts.drive.len() }

    fn platform_mode(&self) -> bool { self.opts.platform.is_some() || self.opts.record }

    /// The first recorded frame's time (us), at which warm-up frames run.
    fn t0(&self) -> u64 {
        match self.opts.platform.as_ref().and_then(|(_, f)| f.first()).and_then(|f| f.first()) { Some(Input::At(t)) => *t, _ => 0 }
    }

    fn frame_time(&self, idx: usize) -> u64 {
        match self.opts.platform.as_ref().and_then(|(_, f)| f.get(idx)).and_then(|f| f.first()) { Some(Input::At(t)) => *t, _ => 0 }
    }

    /// Pin the `RawInput` fields egui-winit fills from the machine to the recording's (docs section 5).
    fn pin(&self, raw: &mut egui::RawInput) {
        let s = self.shared.borrow();
        raw.focused = s.mirror.focused;
        raw.system_theme = s.mirror.theme.map(|d| if d { egui::Theme::Dark } else { egui::Theme::Light });
        for v in raw.viewports.values_mut() {
            let (n, events) = (v.native_pixels_per_point, std::mem::take(&mut v.events));
            *v = Default::default();
            v.native_pixels_per_point = n;
            v.events = events;
        }
    }

    fn drive_hook(&mut self, ctx: &egui::Context, raw: &mut egui::RawInput) {
        self.pin(raw);
        let t0 = self.t0();
        if !self.settled_now() { self.kind = Kind::Pre; raw.events.clear(); raw.time = Some(t0 as f64 / 1e6); return; }
        if self.warm_left > 0 { self.kind = Kind::Warm; raw.events.clear(); raw.time = Some(t0 as f64 / 1e6); return; }
        let (header, frames) = self.opts.platform.clone().expect("drive");
        let idx = self.next;
        let mut s = self.shared.borrow_mut();
        if s.error.is_some() { self.kind = Kind::Idle; raw.events.clear(); return; }
        if idx >= frames.len() || s.injected <= idx {
            // ask for the next frame's events; until they are in, this is an idle frame
            if idx < frames.len() { s.want = idx + 1; }
            self.kind = Kind::Idle;
            raw.events.clear();
            raw.time = Some(if idx == 0 { t0 } else { self.frame_time(idx - 1) } as f64 / 1e6);
            return;
        }
        let t = self.frame_time(idx);
        raw.time = Some(t as f64 / 1e6);
        self.kind = Kind::Frame { idx, now: header.clock_base + t / 1000 };
        if let Some((i, ev)) = &self.staged {
            if *i == idx { raw.events = ev.clone(); return; }
        }
        if idx == 0 {
            let got = raw.screen_rect.map(|r| (r.width(), r.height()));
            if got != Some(header.screen) {
                s.error = Some(format!("refused:replay.screen-mismatch: the window is {got:?} points, the recording {:?}", header.screen));
            }
            let ppp = ctx.pixels_per_point();
            if (ppp - header.ppp).abs() > 1e-6 {
                s.error = Some(format!("refused:replay.ppp-mismatch: the window has {ppp} pixels per point, the recording {}", header.ppp));
            }
        }
        // splice the mirrored keys in at their markers
        let splices = std::mem::take(&mut s.splices);
        let mut out = Vec::with_capacity(raw.events.len());
        let mut n = 0;
        for e in raw.events.drain(..) {
            if let egui::Event::ModifiersChanged(_) = e {
                match splices.get(n) {
                    Some(Some(keys)) => out.extend(keys.iter().cloned()),
                    Some(None) => out.push(e),
                    None => { s.error.get_or_insert_with(|| format!("refused:drive.marker-mismatch: frame {idx} has more modifier events than were injected")); }
                }
                n += 1;
            } else {
                out.push(e);
            }
        }
        if n != splices.len() {
            s.error.get_or_insert_with(|| format!("refused:drive.marker-mismatch: frame {idx}: {n} modifier events for {} injected", splices.len()));
        }
        if out != s.predicted {
            let line = format!("frame {idx}: egui-winit {:?} mirror {:?}", out, s.predicted);
            s.out.mismatches.push(line);
        }
        raw.events = out.clone();
        s.out.egui_log.push(crate::platform::log_line(raw, ctx.pixels_per_point()));
        drop(s);
        self.staged = Some((idx, out));
    }

    fn record_hook(&mut self, ctx: &egui::Context, raw: &mut egui::RawInput) {
        if !self.settled_now() { self.kind = Kind::Pre; return; }
        let mut s = self.shared.borrow_mut();
        let now_us = s.now_us();
        let t = match self.last_t { Some(l) if now_us <= l => l + 1, _ => now_us };
        let idx = s.out.recording.len();
        if s.out.header.is_none() {
            let screen = raw.screen_rect.map(|r| (r.width(), r.height())).unwrap_or(crate::headless::SCREEN);
            s.out.header = Some(Header { os: crate::platform::this_os().into(), ppp: ctx.pixels_per_point(), screen, warm: 2,
                clock_base: self.opts.clock_base_ms, mute: vec![] });
            // the state egui-winit holds when the recording starts, as the first frame's prelude
            s.pending.clear();
            let ppp = ctx.pixels_per_point() as f64;
            // eframe reads the system theme when it creates the window, not from an event: take it from the frame
            if s.mirror.theme.is_none() { s.mirror.theme = raw.system_theme.map(|t| t == egui::Theme::Dark); }
            let m = &s.mirror;
            let mut prelude = Vec::new();
            match m.pointer() {
                Some(p) => { prelude.push(crate::platform::PEvent::Enter); prelude.push(crate::platform::PEvent::Cursor(p.x as f64 * ppp, p.y as f64 * ppp)); }
                None => prelude.push(crate::platform::PEvent::Leave),
            }
            prelude.push(crate::platform::PEvent::Mods(m.mods_bits));
            prelude.push(crate::platform::PEvent::Focus(m.focused));
            if let Some(d) = m.theme { prelude.push(crate::platform::PEvent::Theme(d)); }
            self.candidate = Some((t, prelude.into_iter().map(|e| (t, e)).collect()));
            #[cfg(all(windows, feature = "os-input", debug_assertions))]
            crate::osinput::RECORDING.store(true, std::sync::atomic::Ordering::SeqCst);
        }
        let pending = std::mem::take(&mut s.pending);
        let cand = self.candidate.get_or_insert_with(|| (t, Vec::new()));
        cand.0 = t;
        cand.1.extend(pending);
        // a paste read the machine's clipboard: keep its text, before the key that pasted, so a replay reads that
        for e in &raw.events {
            if let egui::Event::Paste(text) = e {
                let at = cand.1.iter().rposition(|(_, p)| matches!(p, crate::platform::PEvent::Key(k) if k.pressed)).unwrap_or(cand.1.len());
                let tt = cand.1.get(at).map(|(t, _)| *t).unwrap_or(t);
                cand.1.insert(at, (tt, crate::platform::PEvent::Clip(text.clone())));
            }
        }
        raw.time = Some(t as f64 / 1e6);
        self.kind = Kind::Frame { idx, now: self.opts.clock_base_ms + t / 1000 };
        s.out.egui_log.push(crate::platform::log_line(raw, ctx.pixels_per_point()));
    }
}

impl<P: Program> eframe::App for App<P> {
    fn raw_input_hook(&mut self, ctx: &egui::Context, raw: &mut egui::RawInput) {
        if self.opts.platform.is_some() { return self.drive_hook(ctx, raw); }
        if self.opts.record { return self.record_hook(ctx, raw); }
        if self.driving() {
            crate::telemetry::mark("input_fed");
            let f = &self.opts.drive[self.driven];
            for i in f {
                // a driving trace's `started` is not this run's: the window's host has started already
                if let crate::trace::Input::Host(r) = i { self.host.feed_recorded(r.clone()); }
            }
            // the trace is the input of this frame: the window's own pointer and keys are not mixed in, and egui's
            // clock is the trace's, as headless
            raw.events = f.iter().filter_map(crate::trace::Input::to_egui).collect();
            raw.time = Some(self.driven as f64 * crate::headless::FRAME_DT);
            self.driven += 1;
        }
    }

    fn ui(&mut self, ui: &mut egui::Ui, eframe_frame: &mut eframe::Frame) {
        if self.shared.borrow().ctx.is_none() { self.shared.borrow_mut().ctx = Some(ui.ctx().clone()); }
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
        if self.platform_mode() {
            let cpu_ns = eframe_frame.info().cpu_usage.map(|s| (s as f64 * 1e9) as u64).unwrap_or(0);
            self.platform_ui(ui, cpu_ns);
            return;
        }
        if ui.ctx().current_pass_index() > 0 {
            // the first pass stepped this frame's input: draw its result in this frame (docs/design/app-runtime.md
            // 9.1; headless does the same)
            let now = self.pass_now;
            let area = ui.max_rect().size();
            match self.host.view_timed(area.x, area.y) {
                Ok(view) => { for e in draw(ui, &*view, &mut self.layout) { self.host.dispatch(now, e); } }
                Err(e) => { ui.colored_label(egui::Color32::RED, e.to_string()); }
            }
            let ctx = ui.ctx().clone();
            let _ = self.host.take_log();
            self.apply_effects(&ctx);
            return;
        }
        if !self.opts.one_pixel_per_point || self.scale_stage >= 2 { self.settled += 1; }
        let now = if !self.opts.drive.is_empty() {
            self.opts.clock_base_ms + crate::headless::clock_ms(self.driven as u64)
        } else {
            self.opts.clock_base_ms + (ui.input(|i| i.time) * 1000.0) as u64
        };
        let t0 = self.telemetry.as_mut().map(|t| t.begin_frame());
        let mut times = crate::telemetry::FrameTimes::default();
        times.cpu_prev_ns = eframe_frame.info().cpu_usage.map(|s| (s * 1e9) as u64).unwrap_or(0);
        self.scripted_resize(ui.ctx());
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
                if !events.is_empty() { ui.ctx().request_discard("the program stepped this frame's input: draw its result in this frame"); }
                for e in events { self.host.dispatch(now, e); }
                times.dispatch_ns = tx.ns();
                self.pass_now = now;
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
            times.screen = (area.x, area.y);
            (times.uploads, times.upload_texels) = self.layout.take_uploads();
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
        self.apply_effects(&ctx);
        self.frames += 1;
        if self.frames == 1 { crate::telemetry::mark("frame1_end"); }
        if crate::telemetry::has("input_visible_begin") { crate::telemetry::mark("input_visible"); }
        if self.opts.close_after_input && crate::telemetry::has("input_presented") {
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
        }
        self.end_of_frame(&ctx);
        // timers and store completions come due without input: repaint soon
        ctx.request_repaint_after(std::time::Duration::from_millis(30));
    }

    fn output_hook(&mut self, ctx: &egui::Context, output: &mut egui::FullOutput) {
        if !self.platform_mode() { return; }
        self.shared.borrow_mut().mirror.observe_output(&output.platform_output);
        match self.kind {
            Kind::Pre => { if !self.opts.one_pixel_per_point || self.scale_stage >= 2 { self.settled += 1; } }
            Kind::Warm => { self.warm_left = self.warm_left.saturating_sub(1); }
            Kind::Idle => {}
            Kind::Frame { idx, now } => {
                for e in std::mem::take(&mut self.pass_events) { self.host.dispatch(now, e); }
                if let Some(r) = self.shared.borrow_mut().log.as_mut().and_then(|rows| rows.get_mut(idx)) {
                    let p = self.host.prof;
                    (r.steps, r.step_ns, r.views, r.view_ns, r.validate_ns) = (p.steps, p.step_ns, p.views, p.view_ns, p.validate_ns);
                    for (_, ds) in &output.textures_delta.set {
                        for d in ds.iter() {
                            r.uploads += 1;
                            r.upload_texels += (d.image.width() * d.image.height()) as u64;
                        }
                    }
                }
                let log = self.host.take_log();
                if self.opts.record {
                    let frame = &mut self.shared.borrow_mut().out.recording[idx];
                    for i in log {
                        // the run's entropy is the first input of its frame, after the time; platform results follow
                        if let Input::Started(_) = i { frame.insert(1, i) } else { frame.push(i) }
                    }
                }
                self.apply_effects(ctx);
                if self.opts.platform.is_some() {
                    self.next = idx + 1;
                    let total = self.opts.platform.as_ref().map(|(_, f)| f.len()).unwrap_or(0);
                    let mut s = self.shared.borrow_mut();
                    s.out.driven = self.next;
                    if self.next < total { s.want = self.next + 1; }
                    let finished = self.next >= total;
                    drop(s);
                    if finished && self.opts.close_after_drive { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
                }
            }
        }
        if self.shared.borrow().error.is_some() && self.opts.close_after_drive { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
        #[cfg(all(windows, feature = "os-input", debug_assertions))]
        if crate::osinput::DONE.load(std::sync::atomic::Ordering::SeqCst) { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
        self.advanced = None;
        self.frames += 1;
        self.end_of_frame(ctx);
        if self.opts.platform.is_none() {
            ctx.request_repaint_after(std::time::Duration::from_millis(30));
        } else if !matches!(self.kind, Kind::Frame { .. }) && self.next < self.opts.platform.as_ref().map(|(_, f)| f.len()).unwrap_or(0) {
            // stages, warm-up and waiting frames have no input to wake the next one; a recorded frame is woken by
            // the shim when it hands eframe that frame's events
            ctx.request_repaint();
        }
    }
}

impl<P: Program> App<P> {
    /// The scripted live resize (`WindowOpts::resize_drag`), advanced once per frame once the window has settled: idle
    /// frames, then one requested size per frame, then idle frames, then close.  The telemetry window is cut at each
    /// change of phase.  The drag repaints at once every frame, as the OS's resize loop does; idle frames repaint at the
    /// window's usual pace.
    fn scripted_resize(&mut self, ctx: &egui::Context) {
        let Some(rz) = self.opts.resize_drag.clone() else { return };
        if !self.settled_now() { return; }
        let (warm, n) = (rz.idle_frames, rz.path.len() as u32);
        let f = self.rz_frame;
        self.rz_frame += 1;
        let cut = |s: &mut Self, phase: u32| if let Some(t) = s.telemetry.as_mut() { t.cut(phase) };
        // frames before `warm` settle the window and the caches; the first idle phase is the `warm` frames after them
        let settle = 30;
        if f == settle { cut(self, 1); }
        if f == settle + warm { cut(self, 2); }
        if f >= settle + warm && f < settle + warm + n {
            let (w, h) = rz.path[(f - settle - warm) as usize];
            ctx.send_viewport_cmd(egui::ViewportCommand::InnerSize(egui::vec2(w, h)));
            ctx.request_repaint();
        }
        if f == settle + warm + n + 5 { cut(self, 3); }
        if f >= settle + warm + n + 5 + warm { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
    }

    /// One pass of a platform frame: feed and advance the program once per frame, draw every pass; the first pass's
    /// typed events are stepped at once and a second pass draws their result, a later pass's events are kept for
    /// `output_hook` (headless draws and dispatches the same way).
    fn platform_ui(&mut self, ui: &mut egui::Ui, cpu_ns: u64) {
        let kind = self.kind;
        let logging = self.shared.borrow().log.is_some();
        if let Kind::Frame { idx, now } = kind {
            if self.advanced != Some(idx) {
                self.advanced = Some(idx);
                if logging {
                    let mut s = self.shared.borrow_mut();
                    let t = s.now_us();
                    if let Some(rows) = s.log.as_mut() {
                        while rows.len() <= idx { rows.push(Default::default()); }
                        rows[idx].idx = idx;
                        rows[idx].start_us = t;
                        // eframe's CPU time of the frame before this one
                        if idx > 0 { rows[idx - 1].cpu_ns = cpu_ns; }
                    }
                    drop(s);
                    self.host.prof = Default::default();
                }
                if self.opts.record {
                    let (t, events) = self.candidate.take().unwrap_or((0, Vec::new()));
                    self.last_t = Some(t);
                    let mut frame = vec![Input::At(t)];
                    frame.extend(events.into_iter().map(|(et, e)| Input::Platform(et.min(t), e)));
                    self.shared.borrow_mut().out.recording.push(frame);
                } else if let Some((_, frames)) = &self.opts.platform {
                    self.host.replaying = true;
                    for i in &frames[idx] {
                        match i {
                            Input::Started(e) => self.host.feed_started(*e),
                            Input::Host(r) => self.host.feed_recorded(r.clone()),
                            _ => {}
                        }
                    }
                }
                self.host.advance(now);
            }
        }
        let area = ui.max_rect().size();
        match self.host.view_timed(area.x, area.y) {
            Ok(view) => {
                let td = crate::telemetry::Stopwatch::start();
                let events = draw(ui, &view, &mut self.layout);
                if let (true, Kind::Frame { idx, .. }) = (logging, kind) {
                    let draw_ns = td.ns();
                    let (nodes, canvas_px) = crate::telemetry::count(&view.nodes);
                    // a canvas's revision, or the surface writes drawn so far (the frame shows every write before it)
                    let rev = crate::framelog::canvas_rev(&view.nodes)
                        .max(self.layout.surfaces.as_ref().map(|s| s.borrow().writes).unwrap_or(0));
                    if let Some(r) = self.shared.borrow_mut().log.as_mut().and_then(|rows| rows.get_mut(idx)) {
                        r.passes += 1;
                        r.draw_ns += draw_ns;
                        (r.nodes, r.canvas_px, r.canvas_rev) = (nodes, canvas_px, rev);
                    }
                }
                // the frame's input is stepped in its first pass and the result drawn in a second pass of the same
                // frame (docs/design/app-runtime.md 9.1; headless does the same); later passes' events wait for
                // `output_hook`
                match kind {
                    Kind::Frame { now, .. } if ui.ctx().current_pass_index() == 0 && !events.is_empty() => {
                        for e in events { self.host.dispatch(now, e); }
                        ui.ctx().request_discard("the program stepped this frame's input: draw its result in this frame");
                        self.pass_events = Vec::new();
                    }
                    Kind::Frame { .. } => self.pass_events = events,
                    _ => self.pass_events = Vec::new(),
                }
                if self.layout.title.as_deref() != Some(view.title.as_str()) {
                    ui.ctx().send_viewport_cmd(egui::ViewportCommand::Title(view.title.clone()));
                    self.layout.title = Some(view.title.clone());
                }
            }
            Err(e) => { ui.colored_label(egui::Color32::RED, e.to_string()); }
        }
    }

    fn apply_effects(&mut self, ctx: &egui::Context) {
        let fx = &mut self.host.effects;
        if fx.dirty_window {
            if let Some(t) = &fx.title { ctx.send_viewport_cmd(egui::ViewportCommand::Title(t.clone())); }
            if let Some(c) = fx.clipboard.take() { ctx.copy_text(c); }
            if fx.close { ctx.send_viewport_cmd(egui::ViewportCommand::Close); }
            fx.dirty_window = false;
        }
    }

    /// The screenshot and frame-count closes, after a frame.
    fn end_of_frame(&mut self, ctx: &egui::Context) {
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
    }
}

impl<P: Program> Drop for App<P> {
    /// The program's transcript outlives the window: the caller reads it from the shared outcome.
    fn drop(&mut self) {
        if let Ok(mut s) = self.shared.try_borrow_mut() { s.out.transcript = std::mem::take(&mut self.host.transcript); }
    }
}

/// Run `P` in a native window from its initial state.
#[cfg(not(target_arch = "wasm32"))]
pub fn run<P: Program + 'static>(title: &str, authority: Authority, max_frames: Option<u64>) -> eframe::Result {
    run_host(title, Host::<P>::new(authority), WindowOpts { max_frames, ..Default::default() }).map(|_| ())
}

/// Run a host (fresh, or resumed from a replayed trace) in a native window.
#[cfg(not(target_arch = "wasm32"))]
pub fn run_host<P: Program + 'static>(title: &str, host: Host<P>, opts: WindowOpts) -> eframe::Result<crate::shim::Outcome> {
    run_host_with(title, host, opts, crate::gpu::prepare())
}

/// Run a host in a native window on a graphics device whose creation started earlier (`gpu::prepare`), so the
/// caller's own setup overlaps it.  The telemetry trace is written when the window closes.  The window runs on the
/// host's own event loop behind the input shim; what the run recorded or drove comes back as the `Outcome`.
#[cfg(not(target_arch = "wasm32"))]
pub fn run_host_with<P: Program + 'static>(title: &str, host: Host<P>, opts: WindowOpts, gpu: crate::gpu::Prepared) -> eframe::Result<crate::shim::Outcome> {
    use crate::shim::{Mode, Shared, Shim};
    let size = opts.size;
    let mut options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default().with_inner_size([size.0, size.1]).with_title(title),
        dithering: opts.dithering,
        window_builder: Some(Box::new(|b| { crate::telemetry::mark("window_build"); b })),
        ..Default::default()
    };
    options.wgpu_options.wgpu_setup = crate::gpu::setup(gpu);
    // at most one frame queued for the display (eframe's default queues two): a paint program's stroke shows on the
    // next refresh, not the one after (WG-6874, the input-to-present queue)
    options.wgpu_options.surface = eframe::egui_wgpu::SurfaceConfig::LOW_LATENCY;
    // a legacy drive drops the person's input too (its frames replace egui's events; this also keeps egui-winit's
    // pointer and modifiers out of it)
    let mode = if opts.platform.is_some() || !opts.drive.is_empty() { Mode::Drive } else if opts.record { Mode::Record } else { Mode::Pass };
    let shared = Rc::new(RefCell::new(Shared::new(mode)));
    if let Some((h, f)) = &opts.platform {
        let mut s = shared.borrow_mut();
        s.frames = f.clone();
        s.out.header = Some(h.clone());
        if opts.pace { s.pace = Some(None); }
        if opts.frame_log { s.log = Some(Vec::new()); }
    }
    // `create_native` does not run `NativeOptions::event_loop_builder`: the host builds the loop
    let event_loop = winit::event_loop::EventLoop::<eframe::UserEvent>::with_user_event().build().map_err(eframe::Error::WinitEventLoop)?;
    crate::telemetry::mark("event_loop");
    crate::telemetry::mark("window_requested");
    let app_shared = shared.clone();
    let app = eframe::create_native(title, options, Box::new(move |cc| {
        crate::telemetry::note("window_created", || cc.wgpu_render_state.as_ref().map(|rs| {
            let i = rs.adapter.get_info();
            vec![("backend", format!("{:?}", i.backend)), ("adapter", i.name), ("format", format!("{:?}", rs.target_format))]
        }).unwrap_or_default());
        crate::ui::install_fonts(&cc.egui_ctx);
        app_shared.borrow_mut().ctx = Some(cc.egui_ctx.clone());
        Ok(Box::new(App::<P>::new(host, opts, app_shared)))
    }), &event_loop);
    let mut shim = Shim::new(app, shared.clone());
    let r = event_loop.run_app(&mut shim).map_err(eframe::Error::WinitEventLoop);
    drop(shim);
    crate::telemetry::finish();
    r?;
    let mut s = shared.borrow_mut();
    if let Some(e) = s.error.take() { return Err(eframe::Error::AppCreation(e.into())); }
    if let Some(rows) = s.log.take() { s.out.frame_log = rows; }
    Ok(std::mem::take(&mut s.out))
}

#[cfg(test)]
mod tests {
    use super::ResizeDrag;

    /// A drag ends on each waypoint after its leg's frames, steps by whole pixels, and eases (slow ends, fast middle).
    #[test]
    fn resize_drag_path_reaches_each_waypoint_and_eases() {
        let d = ResizeDrag::through(&[(1920.0, 1080.0), (1024.0, 640.0), (1920.0, 1080.0)], 90, 120);
        assert_eq!(d.path.len(), 180);
        assert_eq!(d.path[89], (1024.0, 640.0));
        assert_eq!(d.path[179], (1920.0, 1080.0));
        let w: Vec<f32> = d.path[..90].iter().map(|p| p.0).collect();
        assert!(w.windows(2).all(|p| p[1] <= p[0]), "shrinking leg never grows");
        let step = |i: usize| (w[i] - w[i + 1]).abs();
        assert!(step(0) < step(44) && step(88) < step(44));
    }
}
