//! Drive a program through real egui frames with no window: an explicit clock, a settable screen size, scripted
//! input.  This is the loop the window runs, minus the GPU; it is how input traces are recorded and replayed.

use crate::command::Authority;
use crate::host::{Host, Program};
use crate::model::ModelError;
use crate::trace::{Frames, Input};
use crate::ui::{draw, Layout};

/// A node whose events are muted: its routing id, and its key (a click carries it, so one row of a keyed family is muted
/// alone; the other events carry only the id).
struct Muted { id: u32, key: crate::model::Key }

impl Muted {
    fn hears(&self, e: &crate::model::Event) -> bool {
        use crate::model::Event as E;
        match e {
            E::Click(id, c) => *id == self.id && c.key == self.key,
            E::Toggled(id, _) | E::Choice(id, _) | E::NumberChanged(id, _) | E::NumberCommitted(id, _) | E::TextChanged(id, _)
            | E::FieldCommitted(id, _) | E::MenuPick(id) => *id == self.id,
            E::CanvasPointer { id, .. } | E::SurfacePointer { id, .. } => *id == self.id,
            _ => false,
        }
    }
}

/// the drawing area of a session until a trace says otherwise
pub const SCREEN: (f32, f32) = (1280.0, 720.0);
/// seconds per frame: the clock is a function of the frame number, never the wall clock
pub const FRAME_DT: f64 = 1.0 / 60.0;

/// The program clock (ms) of a frame: 60 frames a second, in integers.
pub fn clock_ms(frame: u64) -> u64 { frame * 50 / 3 }

/// The time (us) of frame `k` on the virtual 60 Hz clock of a synthesised session: `floor(k * 50000 / 3)`, so
/// `frame_us(k) / 1000 == clock_ms(k)` (docs/design/input-injection.md section 5).
pub fn frame_us(k: u64) -> u64 { k * 50_000 / 3 }

pub struct Session<P: Program> {
    pub host: Host<P>,
    pub layout: Layout,
    ctx: egui::Context,
    frame: u64,
    screen: (f32, f32),
    /// where the pointer was last moved, pressed or released
    pointer: Option<(f32, f32)>,
    /// the inputs fed so far, per frame: the trace being recorded
    pub trace: Frames,
    /// per-frame times and sizes, when telemetry is on (`telemetry`)
    pub telemetry: Option<crate::telemetry::Frames>,
    /// egui-winit's translation of platform events, mirrored (`platform::Translator`)
    pub translator: crate::platform::Translator,
    /// pixels per point (`ppp` inputs)
    ppp: f32,
    /// whether the session has seen a platform event: its `RawInput.focused` then follows the platform's focus
    platform: bool,
    /// one `platform::log_line` per frame, when on: what egui was given
    pub egui_log: Option<Vec<String>>,
    /// the selectors whose nodes' events are withheld from the program (`record --mute`, WG-6968 design 6.5)
    pub mute: Vec<crate::address::Selector>,
    /// where `snapshot NAME` intents write (`record --snapshots DIR`)
    pub snapshots: Option<std::path::PathBuf>,
    /// the `replay.target-moved` reports of this run, one line each (design 8.1)
    pub target_moved: Vec<String>,
}

impl<P: Program> Session<P> {
    pub fn new(authority: Authority) -> Self { Self::with_host(Host::new(authority)) }

    /// A session around a host the caller built (for instance one with a scripted platform).
    pub fn with_host(host: Host<P>) -> Self {
        let ctx = egui::Context::default();
        crate::ui::install_fonts(&ctx);
        ctx.set_pixels_per_point(1.0);
        let mut translator = crate::platform::Translator::default();
        translator.mac = ctx.os().is_mac();
        let layout = Layout::for_surfaces(host.effects.surfaces.clone());
        Session { host, layout, ctx, frame: 0, screen: SCREEN, pointer: None, trace: Vec::new(),
            telemetry: crate::telemetry::Frames::new(), translator, ppp: 1.0, platform: false, egui_log: None,
            mute: Vec::new(), snapshots: None, target_moved: Vec::new() }
    }

    /// One frame: feed `inputs`, report the size, draw the current frame, dispatch the typed events it produced.
    pub fn frame(&mut self, inputs: Vec<Input>) -> Result<usize, ModelError> {
        let t0 = self.telemetry.as_mut().map(|t| t.begin_frame());
        let at = match inputs.first() { Some(Input::At(t)) => Some(*t), _ => None };
        let now = at.map(|t| t / 1000).unwrap_or_else(|| clock_ms(self.frame));
        for i in &inputs {
            match i {
                Input::Screen(w, h) => self.screen = (*w, *h),
                Input::Ppp(p) => { self.ppp = *p; self.ctx.set_pixels_per_point(*p); }
                Input::Platform(..) => self.platform = true,
                Input::Host(r) => self.host.feed_recorded(r.clone()),
                Input::Started(e) => self.host.feed_started(*e),
                Input::Move(x, y) | Input::Down(x, y) | Input::Up(x, y) => self.pointer = Some((*x, *y)),
                _ => {}
            }
        }
        // `Started` comes first: before the frame is drawn and before any other event; a live run's entropy is the
        // first input of the trace
        let mut inputs = inputs;
        if !self.host.started() {
            self.host.ensure_started(now);
            let drawn = self.host.take_log();
            let at_first = usize::from(at.is_some());
            inputs.splice(at_first..at_first, drawn);
        }
        // what the platform's presses, releases, wheels and keys land on, by address, against the frame on screen (the
        // frame last drawn): written as `t` lines when recording, compared when replaying (WG-6968 design 8.1); and the
        // assistive activations, delivered to the node at their address
        let inputs = self.targets(inputs);
        let mut access = Vec::new();
        for i in &inputs {
            if let Input::Platform(_, crate::platform::PEvent::Access { address, action }) = i {
                if matches!(action.as_str(), "click" | "default") { access.push(address.clone()); }
            }
        }
        let ta = crate::telemetry::Stopwatch::start();
        self.host.advance(now);
        let advance_ns = ta.ns();
        let view = self.host.view_timed(self.screen.0, self.screen.1)?;
        let mut raw = egui::RawInput::default();
        raw.screen_rect = Some(egui::Rect::from_min_size(egui::Pos2::ZERO, egui::vec2(self.screen.0, self.screen.1)));
        raw.time = Some(match at { Some(t) => t as f64 / 1e6, None => self.frame as f64 * FRAME_DT });
        // platform events are translated as egui-winit would, legacy egui-level inputs pass as they are, in order
        for i in &inputs {
            match i {
                Input::Platform(_, e) => {
                    self.translator.translate(e, self.ppp, &mut raw);
                    if let crate::platform::PEvent::Cursor(..) = e {
                        if let Some(egui::Event::PointerMoved(p)) = raw.events.last() { self.pointer = Some((p.x, p.y)); }
                    }
                }
                other => if let Some(e) = other.to_egui() { raw.events.push(e) },
            }
        }
        if self.platform {
            raw.focused = self.translator.focused;
            raw.system_theme = self.translator.theme.map(|d| if d { egui::Theme::Dark } else { egui::Theme::Light });
            raw.hovered_files = self.translator.hovered.iter().map(|p| egui::HoveredFile { path: Some(p.into()), ..Default::default() }).collect();
        }
        if let Some(l) = self.egui_log.as_mut() { l.push(crate::platform::log_line(&raw, self.ctx.pixels_per_point())); }

        // The frame's input is handled in its first pass and the result drawn in a second pass of the same frame
        // (docs/design/app-runtime.md 9.1): the events the first pass raised are stepped at once, and egui is asked
        // for one more pass, which views the new state.  The window does the same (`window.rs`), so a replay steps
        // the same events in the same order against the same views.
        let muted = self.muted()?;
        let quiet = |e: &crate::model::Event| muted.iter().any(|m| m.hears(e));
        let mut events = Vec::new();
        let (host, layout, screen) = (&mut self.host, &mut self.layout, self.screen);
        let (mut pass, mut handled, mut failed) = (0u32, 0usize, None);
        let td = crate::telemetry::Stopwatch::start();
        let out = self.ctx.run_ui(raw, |ui| {
            let v = if pass == 0 { Ok(view.clone()) } else { host.view_timed(screen.0, screen.1) };
            pass += 1;
            let v = match v { Ok(v) => v, Err(e) => { failed = Some(e); return; } };
            let evs = draw(ui, &*v, layout);
            let evs: Vec<_> = evs.into_iter().filter(|e| !quiet(e)).collect();
            if pass == 1 && !evs.is_empty() {
                handled += evs.len();
                for e in evs { host.dispatch(now, e); }
                ui.ctx().request_discard("the program stepped this frame's input: draw its result in this frame");
            } else {
                events = evs;
            }
        });
        self.translator.observe_output(&out.platform_output);
        out.drop_without_applying_deltas();
        let draw_ns = td.ns();
        self.frame += 1;
        self.trace.push(inputs);
        // the first pass's steps happened: the frame is in the trace even when viewing their result failed
        if let Some(e) = failed { return Err(e); }
        for a in access {
            match crate::address::places(&view).into_iter().find(|p| p.address == a) {
                Some(crate::address::Place { id: Some(id), .. }) => {
                    let key = crate::address::parse_canonical(&a).ok().and_then(|s| s.last().map(|g| g.key.clone())).unwrap_or_default();
                    let c = crate::model::ClickInfo { source: crate::model::ClickSource::Assistive, key, ..Default::default() };
                    let e = crate::model::Event::Click(id, c);
                    if !quiet(&e) { events.push(e); }
                }
                _ => eprintln!("noema-host: access.absent: no node at {a} in the frame on screen"),
            }
        }
        let n = handled + events.len();
        let tx = crate::telemetry::Stopwatch::start();
        for e in events { self.host.dispatch(now, e); }
        let dispatch_ns = tx.ns();
        // the platform's answers of this frame are part of its input: replay feeds them back
        let answered = self.host.take_log();
        if let Some(f) = self.trace.last_mut() { f.extend(answered); }
        if let (Some(t), Some(t0)) = (self.telemetry.as_mut(), t0) {
            let times = crate::telemetry::FrameTimes { advance_ns, draw_ns, dispatch_ns, total_ns: t0.elapsed().as_nanos() as u64, ..Default::default() };
            let (host, layout, ctx, trace) = (&self.host, &self.layout, &self.ctx, &self.trace);
            t.end_frame(times, self.host.prof, Some(&view), || {
                let mut s = host.sizes();
                s.extend(layout.sizes());
                s.extend(crate::telemetry::egui_sizes(ctx));
                s.push(("session_trace_frames", trace.len() as u64));
                s.push(("session_trace_inputs", trace.iter().map(|f| f.len() as u64).sum()));
                s
            });
        }
        self.host.prof = Default::default();
        Ok(n)
    }

    /// The inputs of a frame with the `t` lines of its presses, releases, wheels and keys: added after each platform line
    /// that lands on an addressed node when the frame has none (recording); compared with the recorded ones when it has
    /// some (replay), each difference reported as `replay.target-moved` (WG-6968 design 8.1).
    fn targets(&mut self, inputs: Vec<Input>) -> Vec<Input> {
        use crate::platform::PEvent;
        use crate::trace::Target;
        let lands = inputs.iter().any(|i| matches!(i, Input::Platform(_, PEvent::Button(..) | PEvent::Wheel(..) | PEvent::Key(..))));
        if !lands { return inputs; }
        let Ok(table) = self.address_table() else { return inputs };
        let (mut pointer, mut mods) = (self.pointer, self.translator_mods());
        let mut found: Vec<(usize, Target)> = Vec::new();
        for (k, i) in inputs.iter().enumerate() {
            let Input::Platform(_, e) = i else { continue };
            let at = |p: Option<(f32, f32)>| p.and_then(|(x, y)| table.hit_at(x, y)).map(|e| e.address.clone());
            match e {
                PEvent::Cursor(x, y) => pointer = Some((*x as f32 / self.ppp, *y as f32 / self.ppp)),
                PEvent::Mods(m) => mods = *m,
                PEvent::Button(b, down) => if let Some(address) = at(pointer) {
                    found.push((k, if *down { Target::Press { address, button: *b, mods } } else { Target::Release { address, button: *b } }));
                },
                PEvent::Wheel(..) => if let Some(address) = at(pointer) { found.push((k, Target::Wheel { address })); },
                PEvent::Key(key) if key.pressed => if let Some(address) = table.header.focus.clone() {
                    found.push((k, Target::Key { address, key: key.physical.clone().unwrap_or_else(|| "?".into()), mods }));
                },
                _ => {}
            }
        }
        let recorded: Vec<(u64, Target)> = inputs.iter().filter_map(|i| match i { Input::Target(t, x) => Some((*t, x.clone())), _ => None }).collect();
        if !recorded.is_empty() {
            for (n, (t, r)) in recorded.iter().enumerate() {
                let now = found.get(n).map(|(_, x)| x.address().to_string()).unwrap_or_else(|| "nothing".into());
                if now != r.address() {
                    let line = format!("replay.target-moved: frame {} at {t} {r}, now hits {now}", self.frame);
                    eprintln!("noema-host: {line}");
                    self.target_moved.push(line);
                }
            }
            return inputs;
        }
        let mut out = Vec::with_capacity(inputs.len() + found.len());
        let mut f = found.into_iter().peekable();
        for (k, i) in inputs.into_iter().enumerate() {
            let t = match &i { Input::Platform(t, _) => *t, _ => 0 };
            out.push(i);
            while f.peek().is_some_and(|(j, _)| *j == k) { out.push(Input::Target(t, f.next().expect("peeked").1)); }
        }
        out
    }

    fn translator_mods(&self) -> u8 { self.translator.mods_bits }

    /// The nodes whose events are muted in this frame: each mute selector resolved against the frame on screen; one that
    /// matches nothing mutes nothing, an ambiguous one stops the run (`mute.ambiguous`, design 6.5).
    fn muted(&self) -> Result<Vec<Muted>, ModelError> {
        if self.mute.is_empty() { return Ok(Vec::new()); }
        let view = self.current_view()?;
        let table = self.address_table().map_err(|e| ModelError::Fault { def: "mute".into(), message: e })?;
        let places = crate::address::places(&view);
        let mut out = Vec::new();
        for sel in &self.mute {
            for r in table.resolve_all(sel) {
                if let Some(p) = places.iter().find(|p| p.address == r.entry.address) {
                    if let Some(id) = p.id {
                        let key = crate::address::parse_canonical(&p.address).ok().and_then(|s| s.last().map(|g| g.key.clone())).unwrap_or_default();
                        out.push(Muted { id, key });
                    }
                }
            }
            if table.resolve(sel).is_err_and(|e| matches!(e, crate::address::ResolveError::Ambiguous(_))) {
                return Err(ModelError::Fault { def: "mute.ambiguous".into(), message: format!("{} matches more than one node", sel.text) });
            }
        }
        Ok(out)
    }

    /// The host with everything it did, and the program clock of the next frame: a window resumes from here.
    pub fn into_host(self) -> (Host<P>, u64) {
        let now = clock_ms(self.frame);
        (self.host, now)
    }

    /// The program clock of the next frame (ms).
    pub fn now(&self) -> u64 { clock_ms(self.frame) }

    /// Set up a platform trace's header (scale, size, OS) and run its warm-up frames: empty frames at time 0 that draw
    /// the program's initial view and do not start it, the same frames a window runs before frame 0.
    pub fn begin_platform(&mut self, h: &crate::trace::Header, t0: u64) -> Result<(), String> {
        if h.os != crate::platform::this_os() {
            return Err(format!("refused:replay.os-mismatch: the recording's translation is {}'s, this is {}", h.os, crate::platform::this_os()));
        }
        self.platform = true;
        self.ppp = h.ppp;
        self.ctx.set_pixels_per_point(h.ppp);
        self.screen = h.screen;
        for _ in 0..h.warm { self.warm_frame(t0).map_err(|e| e.to_string())?; }
        Ok(())
    }

    /// One warm-up frame (`begin_platform`).
    fn warm_frame(&mut self, t0: u64) -> Result<(), ModelError> {
        let view = self.host.view_timed(self.screen.0, self.screen.1)?;
        let raw = egui::RawInput {
            screen_rect: Some(egui::Rect::from_min_size(egui::Pos2::ZERO, egui::vec2(self.screen.0, self.screen.1))),
            time: Some(t0 as f64 / 1e6),
            focused: self.translator.focused,
            ..Default::default()
        };
        let layout = &mut self.layout;
        let out = self.ctx.run_ui(raw, |ui| { let _ = draw(ui, &view, layout); });
        self.translator.observe_output(&out.platform_output);
        out.drop_without_applying_deltas();
        Ok(())
    }

    /// The number of frames run so far (the index of the next frame).
    pub fn frames_run(&self) -> u64 { self.frame }

    /// Pixels per point.
    pub fn ppp(&self) -> f32 { self.ppp }

    /// Where the pointer was last moved, pressed or released.
    pub fn pointer(&self) -> Option<(f32, f32)> { self.pointer }

    /// The drawing area of the session (logical points).
    pub fn screen(&self) -> (f32, f32) { self.screen }

    /// The frame the program shows now, at the session's size (what the next frame will draw before its input).
    /// The text-overflow findings of a frame, measured with this session's fonts (WG-6898).
    pub fn text_findings(&self, view: &crate::model::Frame) -> Vec<crate::layoutcheck::Finding> {
        crate::layoutcheck::text_findings(view, &|t| crate::ui::controls::measure_with(&self.ctx, t))
    }

    pub fn current_view(&self) -> Result<crate::model::Frame, ModelError> { self.host.view(self.screen.0, self.screen.1) }

    /// The addressed nodes of the frame last drawn, as the view dump, version 2, writes them (WG-6968, design 7.1): the
    /// frame on screen with the rectangles the layout drew, the host's focus, the pointer and the jobs still running.
    pub fn address_table(&self) -> Result<crate::address::Table, String> {
        use crate::address::{Area, Header};
        let view = self.current_view().map_err(|e| e.to_string())?;
        let at = &self.layout.at_rects;
        let drawn = |a: &str| at.get(a).map(|r| Area::new(r.min.x, r.min.y, r.width(), r.height()));
        let fx = &self.host.effects;
        let header = Header {
            screen: self.screen,
            ppp: self.ppp,
            theme: if view.style.dark_mode { "dark".into() } else { "light".into() },
            title: (!view.title.is_empty()).then(|| view.title.clone()),
            pointer: self.pointer,
            focus: self.layout.focused.clone(),
            busy: (fx.pending.len() + fx.requests.len()) as u32,
            choices: vec![],
            binds: view.bindings.iter().map(|b| (b.chord.clone(), (!b.scope.is_empty()).then(|| b.scope.clone()))).collect(),
        };
        let places = crate::address::places(&view);
        // a surface or canvas says where its picture is drawn (design 7.1): `surface=WxH`, the picture's top left in
        // points and its scale, so a scenario can name the sprite pixel under the pointer
        let pictures: Vec<(String, String)> = places.iter()
            .filter(|p| p.role == crate::address::Role::Canvas)
            .filter_map(|p| {
                let c = crate::script::canvas_at(&view.nodes, p.id?, self.layout.surfaces.as_ref())?;
                let scale = if c.w == 0 { 1.0 } else { c.pw / c.w as f64 };
                Some((p.address.clone(), format!("{}x{} origin={:.2},{:.2} scale={:.4}", c.w, c.h, c.x, c.y, scale)))
            })
            .collect();
        let mut table = crate::address::table_of(places, &drawn, &self.layout.withheld, self.layout.focused.as_deref(), header);
        for (a, v) in pictures {
            if let Some(e) = table.entries.iter_mut().find(|e| e.address == a) {
                let mut parts = v.split(' ');
                e.extra.push(("surface".into(), parts.next().unwrap_or("").into()));
                for kv in parts { if let Some((k, x)) = kv.split_once('=') { e.extra.push((k.into(), x.into())); } }
            }
        }
        Ok(table)
    }

    /// Run empty frames until the program clock has reached `ms` (a user who waits).
    pub fn wait_until(&mut self, ms: u64) -> Result<(), ModelError> {
        while self.now() < ms { self.frame(vec![])?; }
        Ok(())
    }

    /// Replay a trace into this session.  A trace whose first input is not `started` is refused before any frame
    /// runs: every run begins with the entropy it was given, so a trace without it cannot be reproduced.
    pub fn replay(&mut self, frames: &Frames) -> Result<(), String> {
        if !self.host.started() && !crate::trace::starts(frames) {
            return Err("refused:replay.no-started: the trace's first input is not `started`".into());
        }
        self.host.replaying = true;
        let r = frames.iter().try_for_each(|f| self.frame(f.clone()).map(|_| ()));
        self.host.replaying = false;
        r.map_err(|e| e.to_string())
    }

    pub fn center(&self, id: u32) -> Option<(f32, f32)> {
        self.layout.rects.get(&id).map(|r| { let c = r.center(); (c.x, c.y) })
    }

    /// Click a widget by id: move, press, release, each in its own frame.  False when it is not on screen.
    pub fn click(&mut self, id: u32) -> Result<bool, ModelError> {
        let Some((x, y)) = self.center(id) else { return Ok(false) };
        self.frame(vec![Input::Move(x, y)])?;
        self.frame(vec![Input::Down(x, y)])?;
        self.frame(vec![Input::Up(x, y)])?;
        self.frame(vec![])?;
        Ok(true)
    }

    /// Drag a widget by id sideways by `dx` points.
    pub fn drag(&mut self, id: u32, dx: f32) -> Result<bool, ModelError> {
        let Some((x, y)) = self.center(id) else { return Ok(false) };
        self.frame(vec![Input::Move(x, y)])?;
        self.frame(vec![Input::Down(x, y)])?;
        self.frame(vec![Input::Move(x + dx / 2.0, y)])?;
        self.frame(vec![Input::Move(x + dx, y)])?;
        self.frame(vec![Input::Up(x + dx, y)])?;
        self.frame(vec![])?;
        Ok(true)
    }
}

/// A scripted user that needs to know nothing of the application: it clicks every interactive widget on screen
/// in id order (a field gets text, a number a drag), opens each menu in turn and picks the first entry that
/// appears, and resizes the window once (the program sees it as the size its view is asked for).  Entries a program shows in a submenu are not reached.
pub fn script<P: Program>(s: &mut Session<P>) -> Result<(), ModelError> {
    s.frame(vec![Input::Screen(SCREEN.0, SCREEN.1)])?;
    s.frame(vec![])?;
    let ids: Vec<u32> = s.layout.rects.keys().copied().filter(|i| *i < crate::ui::MENU_TITLE_BASE).collect();
    for id in ids {
        if s.click(id)? {
            s.frame(vec![Input::Text("hello".into())])?;
            s.frame(vec![])?;
        }
        s.drag(id, 28.0)?;
    }
    s.frame(vec![Input::Screen(SCREEN.0 - 160.0, SCREEN.1 - 90.0)])?;
    s.frame(vec![])?;
    let titles: Vec<u32> = s.layout.rects.keys().copied().filter(|i| *i >= crate::ui::MENU_TITLE_BASE).collect();
    for t in titles {
        let before: std::collections::BTreeSet<u32> = s.layout.rects.keys().copied().collect();
        if !s.click(t)? { continue; }
        s.frame(vec![])?;
        let entry = s.layout.rects.keys().copied().find(|k| !before.contains(k));
        if let Some(e) = entry { s.click(e)?; }
        s.frame(vec![])?;
    }
    Ok(())
}
