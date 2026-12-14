//! The input shim: the point where OS input enters a window run (docs/design/input-injection.md section 2.2).
//!
//! The host runs eframe's application (`eframe::create_native`) on its own winit event loop, wrapped in `Shim`, which
//! sees every callback winit makes before eframe does.  With no mode it passes everything through.  Recording, it
//! copies each input event as a `platform::PEvent` with its arrival time.  Driving, it drops the person's input and
//! hands eframe the recording's events instead, as winit `WindowEvent`s, so egui-winit translates them exactly as
//! real input; keys, which winit does not let a crate construct, are translated by the mirror (`platform::Translator`)
//! and spliced into the frame's input in order by the application's `raw_input_hook` (`window.rs`).

use crate::platform;
use crate::trace::Frames;
#[cfg(not(target_arch = "wasm32"))]
pub use native::*;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode { Pass, Record, Drive }

/// What the shim and the application share (one thread: eframe's application and the shim run on winit's).
pub struct Shared {
    pub mode: Mode,
    /// the window's winit id, from the first event winit delivers for it
    pub window: Option<u64>,
    /// the application's egui context, to wake a frame that has no events
    pub ctx: Option<egui::Context>,
    /// the session clock (recording): event and frame times are microseconds since this instant
    pub start: std::time::Instant,
    /// egui-winit's state, mirrored: followed from real events (recording) or injected ones (driving)
    pub mirror: platform::Translator,
    /// recording: real events since the last frame took them
    pub pending: Vec<(u64, platform::PEvent)>,
    /// driving: the recording's frames
    pub frames: Frames,
    /// driving: how many recorded frames the application wants injected, and how many are
    pub want: usize,
    pub injected: usize,
    /// driving: for each `ModifiersChanged` injected for the current frame, the key translation it marks (or `None`
    /// for a real modifier change)
    pub splices: Vec<Option<Vec<egui::Event>>>,
    /// driving: the mirror's translation of the current frame (the conformance check)
    pub predicted: Vec<egui::Event>,
    /// a refusal that stops the drive
    pub error: Option<String>,
    /// what the run leaves behind: the egui log, the transcript, the recording, conformance differences
    pub out: Outcome,
    /// driving at the recording's pace (`--pace`): frame k is handed to eframe no earlier than its recorded time after
    /// the first frame's, on the wall clock; the instant of the first injection once it has happened
    pub pace: Option<Option<std::time::Instant>>,
    /// driving with a frame log (`--frame-log`): one row per recorded frame, filled by the shim and the application
    pub log: Option<Vec<crate::framelog::Row>>,
}

#[derive(Default)]
pub struct Outcome {
    pub egui_log: Vec<String>,
    pub transcript: Vec<String>,
    pub recording: Frames,
    pub header: Option<crate::trace::Header>,
    /// driven frames whose egui input differs from the mirror's translation
    pub mismatches: Vec<String>,
    /// recorded frames the drive consumed
    pub driven: usize,
    /// the frame log of the drive (`--frame-log`)
    pub frame_log: Vec<crate::framelog::Row>,
}

impl Shared {
    pub fn new(mode: Mode) -> Self {
        Shared { mode, window: None, ctx: None, start: std::time::Instant::now(), mirror: platform::Translator::default(),
            pending: Vec::new(), frames: Vec::new(), want: 0, injected: 0, splices: Vec::new(), predicted: Vec::new(), error: None, out: Outcome::default(),
            pace: None, log: None }
    }

    /// Microseconds since the session start.
    pub fn now_us(&self) -> u64 { self.start.elapsed().as_micros() as u64 }
}

#[cfg(not(target_arch = "wasm32"))]
mod native {
use super::*;
use crate::platform::{Button, Force, Ime, Logical, PEvent, Phase, Wheel};
use crate::trace::Input;
use eframe::UserEvent;
use std::cell::RefCell;
use std::rc::Rc;
use winit::application::ApplicationHandler;
use winit::dpi::PhysicalPosition;
use winit::event::{DeviceEvent, DeviceId, ElementState, MouseButton, MouseScrollDelta, TouchPhase, WindowEvent};
use winit::event_loop::ActiveEventLoop;
use winit::keyboard::{KeyLocation, ModifiersState, PhysicalKey};
use winit::window::WindowId;

pub struct Shim<A> {
    pub inner: A,
    pub shared: Rc<RefCell<Shared>>,
}

// ---------------------------------------------------------------------------------------------------------------
// winit -> PEvent (recording)

fn mods_bits(m: ModifiersState) -> u8 {
    ((m.shift_key() as u8) * platform::SHIFT) | ((m.control_key() as u8) * platform::CTRL)
        | ((m.alt_key() as u8) * platform::ALT) | ((m.super_key() as u8) * platform::LOGO)
}

fn bits_mods(b: u8) -> ModifiersState {
    let mut m = ModifiersState::empty();
    if b & platform::SHIFT != 0 { m |= ModifiersState::SHIFT; }
    if b & platform::CTRL != 0 { m |= ModifiersState::CONTROL; }
    if b & platform::ALT != 0 { m |= ModifiersState::ALT; }
    if b & platform::LOGO != 0 { m |= ModifiersState::SUPER; }
    m
}

fn phase_of(p: TouchPhase) -> Phase {
    match p { TouchPhase::Started => Phase::Started, TouchPhase::Moved => Phase::Moved, TouchPhase::Ended => Phase::Ended, TouchPhase::Cancelled => Phase::Cancelled }
}
fn phase_to(p: Phase) -> TouchPhase {
    match p { Phase::Started => TouchPhase::Started, Phase::Moved => TouchPhase::Moved, Phase::Ended => TouchPhase::Ended, Phase::Cancelled => TouchPhase::Cancelled }
}

/// A real window event in the recording's vocabulary; `None` for events that are not input or environment.
pub fn from_window_event(e: &WindowEvent) -> Option<PEvent> {
    Some(match e {
        WindowEvent::CursorMoved { position, .. } => PEvent::Cursor(position.x, position.y),
        WindowEvent::CursorEntered { .. } => PEvent::Enter,
        WindowEvent::CursorLeft { .. } => PEvent::Leave,
        WindowEvent::MouseInput { state, button, .. } => PEvent::Button(match button {
            MouseButton::Left => Button::Left, MouseButton::Right => Button::Right, MouseButton::Middle => Button::Middle,
            MouseButton::Back => Button::Back, MouseButton::Forward => Button::Forward, MouseButton::Other(n) => Button::Other(*n),
        }, *state == ElementState::Pressed),
        WindowEvent::MouseWheel { delta, phase, .. } => PEvent::Wheel(match delta {
            MouseScrollDelta::LineDelta(x, y) => Wheel::Line(*x, *y),
            MouseScrollDelta::PixelDelta(p) => Wheel::Pixel(p.x, p.y),
        }, phase_of(*phase)),
        WindowEvent::ModifiersChanged(m) => PEvent::Mods(mods_bits(m.state())),
        WindowEvent::KeyboardInput { event, is_synthetic, .. } => PEvent::Key(platform::Key {
            physical: match event.physical_key { PhysicalKey::Code(c) => Some(format!("{c:?}")), PhysicalKey::Unidentified(_) => None },
            logical: match &event.logical_key {
                winit::keyboard::Key::Named(n) => Logical::Named(format!("{n:?}")),
                winit::keyboard::Key::Character(c) => Logical::Char(c.to_string()),
                winit::keyboard::Key::Dead(c) => Logical::Dead(*c),
                winit::keyboard::Key::Unidentified(_) => Logical::Unidentified,
            },
            text: event.text.as_ref().map(|t| t.to_string()),
            location: match event.location { KeyLocation::Standard => platform::Location::Standard, KeyLocation::Left => platform::Location::Left,
                KeyLocation::Right => platform::Location::Right, KeyLocation::Numpad => platform::Location::Numpad },
            pressed: event.state == ElementState::Pressed,
            repeat: event.repeat,
            synthetic: *is_synthetic,
        }),
        WindowEvent::Ime(i) => PEvent::Ime(match i {
            winit::event::Ime::Enabled => Ime::Enabled,
            winit::event::Ime::Disabled => Ime::Disabled,
            winit::event::Ime::Preedit(t, r) => Ime::Preedit(t.clone(), *r),
            winit::event::Ime::Commit(t) => Ime::Commit(t.clone()),
        }),
        WindowEvent::Touch(t) => PEvent::Touch { id: t.id, phase: phase_of(t.phase), x: t.location.x, y: t.location.y,
            force: t.force.map(|f| match f {
                winit::event::Force::Normalized(v) => Force::Normalized(v),
                winit::event::Force::Calibrated { force, max_possible_force, altitude_angle } =>
                    Force::Calibrated { force, max: max_possible_force, altitude: altitude_angle },
            }) },
        WindowEvent::Focused(f) => PEvent::Focus(*f),
        WindowEvent::Resized(s) => PEvent::Resize(s.width, s.height),
        WindowEvent::ScaleFactorChanged { scale_factor, .. } => PEvent::Scale(*scale_factor),
        WindowEvent::HoveredFile(p) => PEvent::Hover(p.display().to_string()),
        WindowEvent::HoveredFileCancelled => PEvent::HoverCancel,
        WindowEvent::DroppedFile(p) => PEvent::Drop(p.display().to_string()),
        WindowEvent::ThemeChanged(t) => PEvent::Theme(*t == winit::window::Theme::Dark),
        WindowEvent::Occluded(o) => PEvent::Occluded(*o),
        WindowEvent::PinchGesture { delta, phase, .. } => PEvent::Pinch(*delta, phase_of(*phase)),
        WindowEvent::RotationGesture { delta, phase, .. } => PEvent::Rotate(*delta, phase_of(*phase)),
        WindowEvent::PanGesture { delta, phase, .. } => PEvent::Pan(delta.x, delta.y, phase_of(*phase)),
        _ => return None,
    })
}

/// An event the shim hands eframe.
pub enum Injection { Window(WindowEvent), Device(DeviceEvent) }

/// A recorded event as winit would have delivered it; `None` for what winit does not let a crate construct (keys) or
/// what is a property of the window, not an event to deliver (size, scale), and for `clip`.
pub fn to_winit(e: &PEvent) -> Option<Injection> {
    let device_id = DeviceId::dummy();
    Some(Injection::Window(match e {
        PEvent::Cursor(x, y) => WindowEvent::CursorMoved { device_id, position: PhysicalPosition::new(*x, *y) },
        PEvent::Enter => WindowEvent::CursorEntered { device_id },
        PEvent::Leave => WindowEvent::CursorLeft { device_id },
        PEvent::Button(b, p) => WindowEvent::MouseInput { device_id,
            state: if *p { ElementState::Pressed } else { ElementState::Released },
            button: match b { Button::Left => MouseButton::Left, Button::Right => MouseButton::Right, Button::Middle => MouseButton::Middle,
                Button::Back => MouseButton::Back, Button::Forward => MouseButton::Forward, Button::Other(n) => MouseButton::Other(*n) } },
        PEvent::Wheel(d, p) => WindowEvent::MouseWheel { device_id, phase: phase_to(*p), delta: match d {
            Wheel::Line(x, y) => MouseScrollDelta::LineDelta(*x, *y),
            Wheel::Pixel(x, y) => MouseScrollDelta::PixelDelta(PhysicalPosition::new(*x, *y)),
        } },
        PEvent::Motion(dx, dy) => return Some(Injection::Device(DeviceEvent::MouseMotion { delta: (*dx, *dy) })),
        PEvent::Mods(b) => WindowEvent::ModifiersChanged(bits_mods(*b).into()),
        PEvent::Ime(i) => WindowEvent::Ime(match i {
            Ime::Enabled => winit::event::Ime::Enabled,
            Ime::Disabled => winit::event::Ime::Disabled,
            Ime::Preedit(t, r) => winit::event::Ime::Preedit(t.clone(), *r),
            Ime::Commit(t) => winit::event::Ime::Commit(t.clone()),
        }),
        PEvent::Touch { id, phase, x, y, force } => WindowEvent::Touch(winit::event::Touch { device_id, phase: phase_to(*phase),
            location: PhysicalPosition::new(*x, *y), id: *id, force: force.map(|f| match f {
                Force::Normalized(v) => winit::event::Force::Normalized(v),
                Force::Calibrated { force, max, altitude } =>
                    winit::event::Force::Calibrated { force, max_possible_force: max, altitude_angle: altitude },
            }) }),
        PEvent::Focus(f) => WindowEvent::Focused(*f),
        PEvent::Hover(p) => WindowEvent::HoveredFile(p.into()),
        PEvent::HoverCancel => WindowEvent::HoveredFileCancelled,
        PEvent::Drop(p) => WindowEvent::DroppedFile(p.into()),
        PEvent::Theme(d) => WindowEvent::ThemeChanged(if *d { winit::window::Theme::Dark } else { winit::window::Theme::Light }),
        PEvent::Occluded(o) => WindowEvent::Occluded(*o),
        PEvent::Pinch(d, p) => WindowEvent::PinchGesture { device_id, delta: *d, phase: phase_to(*p) },
        PEvent::Rotate(d, p) => WindowEvent::RotationGesture { device_id, delta: *d, phase: phase_to(*p) },
        PEvent::Pan(x, y, p) => WindowEvent::PanGesture { device_id, delta: PhysicalPosition::new(*x, *y), phase: phase_to(*p) },
        PEvent::Key(_) | PEvent::Resize(..) | PEvent::Scale(_) | PEvent::Clip(_) | PEvent::Access { .. } => return None,
    }))
}

/// Whether a window event is a person's input, which a drive drops.
fn is_person(e: &WindowEvent) -> bool {
    match e {
        WindowEvent::ThemeChanged(_) => true,
        WindowEvent::ActivationTokenDone { .. } | WindowEvent::DoubleTapGesture { .. } | WindowEvent::TouchpadPressure { .. }
            | WindowEvent::AxisMotion { .. } => true,
        other => from_window_event(other).is_some_and(|p| p.is_input()),
    }
}

impl Shared {
    /// The events to hand eframe for recorded frame `idx`; updates the mirror, the splices and the prediction.
    fn frame_injections(&mut self, idx: usize, ppp: f32) -> Result<Vec<Injection>, String> {
        let frame = self.frames.get(idx).cloned().unwrap_or_default();
        self.splices.clear();
        let mut pred = egui::RawInput::default();
        let mut out = Vec::new();
        for i in &frame {
            let Input::Platform(_, e) = i else {
                if matches!(i, Input::Move(..) | Input::Down(..) | Input::Up(..) | Input::Text(_) | Input::Key(..)) {
                    return Err("refused:drive.legacy-in-platform: a window drives egui-level lines only in a legacy trace".into());
                }
                continue;
            };
            match e {
                PEvent::Key(_) => {
                    // the marker: the modifiers egui-winit holds now, so its state does not change
                    let marker = WindowEvent::ModifiersChanged(bits_mods(self.mirror.mods_bits).into());
                    let before = pred.events.len();
                    self.mirror.translate(e, ppp, &mut pred);
                    self.splices.push(Some(pred.events[before..].to_vec()));
                    out.push(Injection::Window(marker));
                }
                PEvent::Mods(_) => {
                    self.mirror.translate(e, ppp, &mut pred);
                    self.splices.push(None);
                    out.extend(to_winit(e));
                }
                _ => {
                    self.mirror.translate(e, ppp, &mut pred);
                    out.extend(to_winit(e));
                }
            }
        }
        self.predicted = pred.events;
        Ok(out)
    }
}

impl<A: ApplicationHandler<UserEvent>> Shim<A> {
    pub fn new(inner: A, shared: Rc<RefCell<Shared>>) -> Self { Shim { inner, shared } }

    /// After a forwarded callback: hand eframe the recorded frames the application is ready for.
    fn pump(&mut self, el: &ActiveEventLoop) {
        loop {
            let (window, injections, ctx) = {
                let mut s = self.shared.borrow_mut();
                if s.mode != Mode::Drive || s.error.is_some() || s.injected >= s.want || s.injected >= s.frames.len() { return; }
                let Some(window) = s.window.map(WindowId::from) else { return };
                let ppp = s.ctx.as_ref().map(|c| c.pixels_per_point()).unwrap_or(1.0);
                let idx = s.injected;
                // paced: wait for the frame's time on the wall clock, waking then (or earlier, if eframe asked to)
                let mut late_us = 0u64;
                if let Some(origin) = s.pace {
                    let at = |k: usize| s.frames.get(k).and_then(|f| f.first()).map(|i| if let Input::At(t) = i { *t } else { 0 }).unwrap_or(0);
                    if let Some(o) = origin {
                        let due = o + std::time::Duration::from_micros(at(idx).saturating_sub(at(0)));
                        let now = std::time::Instant::now();
                        if now >= due {
                            // late: the frame before ran past this one's time.  Re-anchor the schedule here, so the
                            // stall delays this frame's samples (which waited for it) and not every later frame, as a
                            // live window takes the input that waited during a stall in its next frame.  The frame
                            // log keeps the due time, so the latency of this frame's samples counts the wait.
                            let late = now - due;
                            late_us = late.as_micros() as u64;
                            s.pace = Some(Some(o + late));
                        } else {
                            let wake = match el.control_flow() {
                                winit::event_loop::ControlFlow::WaitUntil(t) if t < due => t,
                                winit::event_loop::ControlFlow::Poll => return,
                                _ => due,
                            };
                            el.set_control_flow(winit::event_loop::ControlFlow::WaitUntil(wake));
                            return;
                        }
                    } else {
                        s.pace = Some(Some(std::time::Instant::now()));
                    }
                }
                let now_us = s.now_us();
                if let Some(rows) = s.log.as_mut() {
                    while rows.len() <= idx { rows.push(Default::default()); }
                    rows[idx].idx = idx;
                    rows[idx].inject_us = now_us;
                    rows[idx].due_us = now_us.saturating_sub(late_us);
                }
                let inj = match s.frame_injections(idx, ppp) {
                    Ok(v) => v,
                    Err(e) => { s.error = Some(e); return; }
                };
                s.injected += 1;
                (window, inj, s.ctx.clone())
            };
            for i in injections {
                match i {
                    Injection::Window(e) => self.inner.window_event(el, window, e),
                    Injection::Device(e) => self.inner.device_event(el, DeviceId::dummy(), e),
                }
            }
            // a frame with no events must still run
            if let Some(c) = ctx { c.request_repaint(); }
        }
    }
}

impl<A: ApplicationHandler<UserEvent>> ApplicationHandler<UserEvent> for Shim<A> {
    fn resumed(&mut self, el: &ActiveEventLoop) { self.inner.resumed(el); self.pump(el); }

    fn window_event(&mut self, el: &ActiveEventLoop, window_id: WindowId, event: WindowEvent) {
        let mode = {
            let mut s = self.shared.borrow_mut();
            if s.window.is_none() { s.window = Some(u64::from(window_id)); }
            if s.mode == Mode::Record {
                if let Some(p) = from_window_event(&event) {
                    let t = s.now_us();
                    let ppp = s.ctx.as_ref().map(|c| c.pixels_per_point()).unwrap_or(1.0);
                    let mut scratch = egui::RawInput::default();
                    s.mirror.translate(&p, ppp, &mut scratch);
                    s.pending.push((t, p));
                }
            }
            s.mode
        };
        if mode == Mode::Drive && is_person(&event) { self.pump(el); return; }
        // the frame log: a redraw that completed a recorded frame has painted and presented it when eframe returns
        let redraw = matches!(event, WindowEvent::RedrawRequested);
        let before = self.shared.borrow().out.driven;
        self.inner.window_event(el, window_id, event);
        if redraw {
            let mut s = self.shared.borrow_mut();
            let (after, now_us) = (s.out.driven, s.now_us());
            if after > before {
                if let Some(rows) = s.log.as_mut() {
                    if let Some(r) = rows.get_mut(after - 1) { r.presented_us = now_us; }
                }
            }
        }
        self.pump(el);
    }

    fn device_event(&mut self, el: &ActiveEventLoop, device_id: DeviceId, event: DeviceEvent) {
        let mode = {
            let mut s = self.shared.borrow_mut();
            if s.mode == Mode::Record {
                if let DeviceEvent::MouseMotion { delta } = event {
                    let t = s.now_us();
                    let p = PEvent::Motion(delta.0, delta.1);
                    let mut scratch = egui::RawInput::default();
                    s.mirror.translate(&p, 1.0, &mut scratch);
                    s.pending.push((t, p));
                }
            }
            s.mode
        };
        if mode == Mode::Drive { self.pump(el); return; }
        self.inner.device_event(el, device_id, event);
        self.pump(el);
    }

    fn new_events(&mut self, el: &ActiveEventLoop, cause: winit::event::StartCause) { self.inner.new_events(el, cause); self.pump(el); }

    fn user_event(&mut self, el: &ActiveEventLoop, event: UserEvent) {
        let drive = self.shared.borrow().mode == Mode::Drive;
        // exhaustive: an eframe that adds a variant stops this build rather than passing it through unseen
        match event {
            UserEvent::RequestRepaint { .. } => self.inner.user_event(el, event),
            UserEvent::AccessKitActionRequest(_) => if !drive { self.inner.user_event(el, event) },
        }
        self.pump(el);
    }

    fn about_to_wait(&mut self, el: &ActiveEventLoop) { self.inner.about_to_wait(el); self.pump(el); }
    fn suspended(&mut self, el: &ActiveEventLoop) { self.inner.suspended(el); }
    fn exiting(&mut self, el: &ActiveEventLoop) { self.inner.exiting(el); }
    fn memory_warning(&mut self, el: &ActiveEventLoop) { self.inner.memory_warning(el); }
}


}
