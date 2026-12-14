//! Platform input: the host's serialisable mirror of winit's input vocabulary (`PEvent`), its line encoding, and
//! `Translator`, a copy of the input half of egui-winit 0.38's translation, used where egui-winit cannot run (headless,
//! and injected keys in a window: winit's `KeyEvent` cannot be built outside winit).  See
//! `docs/design/input-injection.md`.  No winit dependency: this compiles headless and on wasm32.
//!
//! Positions and deltas are winit's own units: physical pixels, `f64`, sub-pixel.

use egui::{Event, Modifiers, Pos2, RawInput, Vec2};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Button { Left, Right, Middle, Back, Forward, Other(u16) }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase { Started, Moved, Ended, Cancelled }

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Wheel { Line(f32, f32), Pixel(f64, f64) }

/// winit's logical key: a named key by its winit name (`Enter`, `Shift`, `Process`), a character string, a dead key
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Logical { Named(String), Char(String), Dead(Option<char>), Unidentified }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Location { Standard, Left, Right, Numpad }

/// A winit `KeyEvent` with the fields egui-winit 0.38 reads, plus `location` and `repeat` for the record.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Key {
    /// winit `KeyCode` name (`KeyA`, `Digit1`, `ShiftLeft`); `None` for an unidentified physical key
    pub physical: Option<String>,
    pub logical: Logical,
    pub text: Option<String>,
    pub location: Location,
    pub pressed: bool,
    pub repeat: bool,
    /// winit's `is_synthetic` (keys winit makes up when focus changes)
    pub synthetic: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Ime { Enabled, Preedit(String, Option<(usize, usize)>), Commit(String), Disabled }

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Force { Normalized(f64), Calibrated { force: f64, max: f64, altitude: Option<f64> } }

/// One platform input event (a winit `WindowEvent` or `DeviceEvent::MouseMotion`), in winit's units.
#[derive(Clone, Debug, PartialEq)]
pub enum PEvent {
    Cursor(f64, f64),
    Enter,
    Leave,
    Button(Button, bool),
    Wheel(Wheel, Phase),
    Motion(f64, f64),
    /// winit `ModifiersState` bits: shift 1, ctrl 2, alt 4, logo 8
    Mods(u8),
    Key(Key),
    Ime(Ime),
    Touch { id: u64, phase: Phase, x: f64, y: f64, force: Option<Force> },
    Focus(bool),
    Resize(u32, u32),
    Scale(f64),
    Hover(String),
    HoverCancel,
    Drop(String),
    /// the system theme: dark or light
    Theme(bool),
    Occluded(bool),
    Pinch(f64, Phase),
    Rotate(f32, Phase),
    Pan(f32, f32, Phase),
    /// the clipboard text a paste read (not a winit event: egui-winit reads the OS clipboard on a paste shortcut, a
    /// replay reads this instead)
    Clip(String),
    /// an assistive technology's action request (an AccessKit action: `click`, `focus`, ...) on the node at a canonical
    /// address (WG-6968, `docs/design/ui-addressing.md` 8.2): not a winit event; recorded so that a replay delivers it
    /// to the same node however the layout differs
    Access { address: String, action: String },
}

impl PEvent {
    /// Whether the event is a person's input (dropped from a window while it is driven), rather than environment.
    pub fn is_input(&self) -> bool {
        !matches!(self, PEvent::Resize(..) | PEvent::Scale(_) | PEvent::Occluded(_))
    }
}

pub const SHIFT: u8 = 1;
pub const CTRL: u8 = 2;
pub const ALT: u8 = 4;
pub const LOGO: u8 = 8;

// ---------------------------------------------------------------------------------------------------------------
// line encoding: `p T EVENT...` (the `p T` prefix is the trace's)

/// A string field: escaped, with spaces as `\u{20}` so fields split on spaces; `-` alone is written `\u{2d}` and the
/// empty string `""` (a bare `"` never comes out of the escape).
pub fn esc(s: &str) -> String {
    if s == "-" { return "\\u{2d}".into(); }
    if s.is_empty() { return "\"\"".into(); }
    s.escape_default().to_string().replace(' ', "\\u{20}")
}

pub fn unesc(s: &str) -> String {
    if s == "\"\"" { return String::new(); }
    crate::trace::unescape(s)
}

fn opt_str(s: &Option<String>) -> String { s.as_ref().map(|t| esc(t)).unwrap_or_else(|| "-".into()) }
fn parse_opt(s: &str) -> Option<String> { if s == "-" { None } else { Some(unesc(s)) } }

fn phase_name(p: Phase) -> &'static str {
    match p { Phase::Started => "start", Phase::Moved => "move", Phase::Ended => "end", Phase::Cancelled => "cancel" }
}
fn parse_phase(s: &str) -> Result<Phase, String> {
    Ok(match s { "start" => Phase::Started, "move" => Phase::Moved, "end" => Phase::Ended, "cancel" => Phase::Cancelled,
        _ => return Err(format!("bad phase {s}")) })
}
pub fn button_name(b: Button) -> String {
    match b { Button::Left => "left".into(), Button::Right => "right".into(), Button::Middle => "middle".into(),
        Button::Back => "back".into(), Button::Forward => "forward".into(), Button::Other(n) => format!("other:{n}") }
}
pub fn parse_button(s: &str) -> Result<Button, String> {
    Ok(match s { "left" => Button::Left, "right" => Button::Right, "middle" => Button::Middle, "back" => Button::Back,
        "forward" => Button::Forward,
        o => Button::Other(o.strip_prefix("other:").and_then(|n| n.parse().ok()).ok_or(format!("bad button {o}"))?) })
}
fn ud(b: bool) -> &'static str { if b { "down" } else { "up" } }
fn parse_ud(s: &str) -> Result<bool, String> {
    match s { "down" => Ok(true), "up" => Ok(false), _ => Err(format!("bad state {s}")) }
}
fn b01(b: bool) -> &'static str { if b { "1" } else { "0" } }
fn p01(s: &str) -> Result<bool, String> { match s { "1" => Ok(true), "0" => Ok(false), _ => Err(format!("bad flag {s}")) } }

impl std::fmt::Display for PEvent {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            PEvent::Cursor(x, y) => write!(f, "cursor {x} {y}"),
            PEvent::Enter => write!(f, "enter"),
            PEvent::Leave => write!(f, "leave"),
            PEvent::Button(b, p) => write!(f, "button {} {}", button_name(*b), ud(*p)),
            PEvent::Wheel(Wheel::Line(x, y), p) => write!(f, "wheel line {x} {y} {}", phase_name(*p)),
            PEvent::Wheel(Wheel::Pixel(x, y), p) => write!(f, "wheel pixel {x} {y} {}", phase_name(*p)),
            PEvent::Motion(x, y) => write!(f, "motion {x} {y}"),
            PEvent::Mods(m) => write!(f, "mods {m}"),
            PEvent::Key(k) => {
                let logical = match &k.logical {
                    Logical::Named(n) => format!("named:{}", esc(n)),
                    Logical::Char(c) => format!("char:{}", esc(c)),
                    Logical::Dead(Some(c)) => format!("dead:{}", esc(&c.to_string())),
                    Logical::Dead(None) => "dead:".into(),
                    Logical::Unidentified => "-".into(),
                };
                let loc = match k.location { Location::Standard => "std", Location::Left => "left", Location::Right => "right", Location::Numpad => "numpad" };
                write!(f, "key {} {logical} {} {loc} {} {} {}", opt_str(&k.physical), opt_str(&k.text), ud(k.pressed), b01(k.repeat), b01(k.synthetic))
            }
            PEvent::Ime(Ime::Enabled) => write!(f, "ime enabled"),
            PEvent::Ime(Ime::Disabled) => write!(f, "ime disabled"),
            PEvent::Ime(Ime::Commit(t)) => write!(f, "ime commit {}", esc(t)),
            PEvent::Ime(Ime::Preedit(t, r)) => match r {
                Some((a, b)) => write!(f, "ime preedit {} {a} {b}", esc(t)),
                None => write!(f, "ime preedit {} - -", esc(t)),
            },
            PEvent::Touch { id, phase, x, y, force } => {
                let fo = match force {
                    None => "-".to_string(),
                    Some(Force::Normalized(v)) => format!("n:{v}"),
                    Some(Force::Calibrated { force, max, altitude }) =>
                        format!("c:{force}:{max}:{}", altitude.map(|a| a.to_string()).unwrap_or_else(|| "-".into())),
                };
                write!(f, "touch {id} {} {x} {y} {fo}", phase_name(*phase))
            }
            PEvent::Focus(b) => write!(f, "focus {}", b01(*b)),
            PEvent::Resize(w, h) => write!(f, "resize {w} {h}"),
            PEvent::Scale(s) => write!(f, "scale {s}"),
            PEvent::Hover(p) => write!(f, "hover {}", esc(p)),
            PEvent::HoverCancel => write!(f, "hover_cancel"),
            PEvent::Drop(p) => write!(f, "drop {}", esc(p)),
            PEvent::Theme(d) => write!(f, "theme {}", if *d { "dark" } else { "light" }),
            PEvent::Occluded(b) => write!(f, "occluded {}", b01(*b)),
            PEvent::Pinch(d, p) => write!(f, "pinch {d} {}", phase_name(*p)),
            PEvent::Rotate(d, p) => write!(f, "rotate {d} {}", phase_name(*p)),
            PEvent::Pan(x, y, p) => write!(f, "pan {x} {y} {}", phase_name(*p)),
            PEvent::Clip(t) => write!(f, "clip {}", esc(t)),
            PEvent::Access { address, action } => write!(f, "access {address} {action}"),
        }
    }
}

fn num<T: std::str::FromStr>(s: Option<&&str>, what: &str) -> Result<T, String> {
    s.ok_or(format!("missing {what}"))?.parse().map_err(|_| format!("bad {what}"))
}

/// Parse the event part of a `p T ...` line (everything after the time).
pub fn parse(s: &str) -> Result<PEvent, String> {
    let w: Vec<&str> = s.split(' ').collect();
    let a = |i: usize| w.get(i).copied().ok_or(format!("{}: missing field {i}", w[0]));
    Ok(match w[0] {
        "cursor" => PEvent::Cursor(num(w.get(1), "x")?, num(w.get(2), "y")?),
        "enter" => PEvent::Enter,
        "leave" => PEvent::Leave,
        "button" => PEvent::Button(parse_button(a(1)?)?, parse_ud(a(2)?)?),
        "wheel" => {
            let d = match a(1)? {
                "line" => Wheel::Line(num(w.get(2), "dx")?, num(w.get(3), "dy")?),
                "pixel" => Wheel::Pixel(num(w.get(2), "dx")?, num(w.get(3), "dy")?),
                o => return Err(format!("bad wheel unit {o}")),
            };
            PEvent::Wheel(d, parse_phase(a(4)?)?)
        }
        "motion" => PEvent::Motion(num(w.get(1), "dx")?, num(w.get(2), "dy")?),
        "mods" => PEvent::Mods(num(w.get(1), "mods")?),
        "key" => {
            let lg = a(2)?;
            let logical = if lg == "-" { Logical::Unidentified }
                else if let Some(n) = lg.strip_prefix("named:") { Logical::Named(unesc(n)) }
                else if let Some(c) = lg.strip_prefix("char:") { Logical::Char(unesc(c)) }
                else if let Some(d) = lg.strip_prefix("dead:") { Logical::Dead(unesc(d).chars().next()) }
                else { return Err(format!("bad logical key {lg}")) };
            let location = match a(4)? { "std" => Location::Standard, "left" => Location::Left, "right" => Location::Right,
                "numpad" => Location::Numpad, o => return Err(format!("bad location {o}")) };
            PEvent::Key(Key { physical: parse_opt(a(1)?), logical, text: parse_opt(a(3)?), location,
                pressed: parse_ud(a(5)?)?, repeat: p01(a(6)?)?, synthetic: p01(a(7)?)? })
        }
        "ime" => match a(1)? {
            "enabled" => PEvent::Ime(Ime::Enabled),
            "disabled" => PEvent::Ime(Ime::Disabled),
            "commit" => PEvent::Ime(Ime::Commit(unesc(a(2)?))),
            "preedit" => {
                let r = if a(3)? == "-" { None } else { Some((num(w.get(3), "start")?, num(w.get(4), "end")?)) };
                PEvent::Ime(Ime::Preedit(unesc(a(2)?), r))
            }
            o => return Err(format!("bad ime {o}")),
        },
        "touch" => {
            let fo = a(5)?;
            let force = if fo == "-" { None }
                else if let Some(v) = fo.strip_prefix("n:") { Some(Force::Normalized(v.parse().map_err(|_| "bad force")?)) }
                else if let Some(v) = fo.strip_prefix("c:") {
                    let p: Vec<&str> = v.split(':').collect();
                    if p.len() != 3 { return Err("bad calibrated force".into()); }
                    Some(Force::Calibrated { force: p[0].parse().map_err(|_| "bad force")?, max: p[1].parse().map_err(|_| "bad max")?,
                        altitude: if p[2] == "-" { None } else { Some(p[2].parse().map_err(|_| "bad altitude")?) } })
                } else { return Err(format!("bad force {fo}")) };
            PEvent::Touch { id: num(w.get(1), "id")?, phase: parse_phase(a(2)?)?, x: num(w.get(3), "x")?, y: num(w.get(4), "y")?, force }
        }
        "focus" => PEvent::Focus(p01(a(1)?)?),
        "resize" => PEvent::Resize(num(w.get(1), "w")?, num(w.get(2), "h")?),
        "scale" => PEvent::Scale(num(w.get(1), "scale")?),
        "hover" => PEvent::Hover(unesc(a(1)?)),
        "hover_cancel" => PEvent::HoverCancel,
        "drop" => PEvent::Drop(unesc(a(1)?)),
        "theme" => PEvent::Theme(match a(1)? { "dark" => true, "light" => false, o => return Err(format!("bad theme {o}")) }),
        "occluded" => PEvent::Occluded(p01(a(1)?)?),
        "pinch" => PEvent::Pinch(num(w.get(1), "delta")?, parse_phase(a(2)?)?),
        "rotate" => PEvent::Rotate(num(w.get(1), "delta")?, parse_phase(a(2)?)?),
        "pan" => PEvent::Pan(num(w.get(1), "dx")?, num(w.get(2), "dy")?, parse_phase(a(3)?)?),
        "clip" => PEvent::Clip(unesc(a(1)?)),
        "access" => {
            // the address is parsed with its grammar (a text key may hold spaces); the action is the last word
            let rest = s.strip_prefix("access ").ok_or("access: missing address")?;
            let (address, action) = crate::address::split_canonical(rest).map_err(|e| format!("access: {e}"))?;
            if action.is_empty() || action.contains(' ') || !action.bytes().all(|b| b.is_ascii_lowercase() || b == b'-') {
                return Err(format!("access: bad action `{action}`"));
            }
            PEvent::Access { address: address.to_string(), action: action.to_string() }
        }
        o => return Err(format!("unknown platform event {o}")),
    })
}

// ---------------------------------------------------------------------------------------------------------------
// key tables: egui-winit 0.38 `key_from_named_key` and `key_from_key_code`, by winit name

fn egui_key(name: &str) -> Option<egui::Key> {
    egui::Key::ALL.iter().copied().find(|k| format!("{k:?}") == name)
}

/// egui-winit's `key_from_named_key`: only the named keys it lists map to an egui key.
pub fn key_from_named(name: &str) -> Option<egui::Key> {
    let renamed = match name {
        "ContextMenu" => "Menu",
        "Standby" => "Sleep",
        "LaunchApplication1" => "LaunchApp1",
        "LaunchApplication2" => "LaunchApp2",
        n => n,
    };
    const SAME: &[&str] = &["Enter", "Tab", "ArrowDown", "ArrowLeft", "ArrowRight", "ArrowUp", "End", "Home", "PageDown",
        "PageUp", "Backspace", "Delete", "Insert", "Escape", "Cut", "Copy", "Paste", "Space", "BrowserBack",
        "BrowserForward", "BrowserRefresh", "BrowserSearch", "BrowserHome", "BrowserFavorites", "BrowserStop",
        "MediaPlayPause", "MediaTrackNext", "MediaTrackPrevious", "MediaStop", "AudioVolumeMute", "AudioVolumeDown",
        "AudioVolumeUp", "LaunchMail", "CapsLock", "NumLock", "ScrollLock", "PrintScreen", "Pause", "Fn", "Eject",
        "Help", "Power", "Clear"];
    let listed = SAME.contains(&name) || renamed != name || is_fkey(name);
    if listed { egui_key(renamed) } else { None }
}

fn is_fkey(name: &str) -> bool {
    name.strip_prefix('F').and_then(|n| n.parse::<u32>().ok()).is_some_and(|n| (1..=35).contains(&n))
}

/// egui-winit's `key_from_key_code`.
pub fn key_from_code(name: &str) -> Option<egui::Key> {
    if let Some(l) = name.strip_prefix("Key") {
        if l.len() == 1 && l.chars().all(|c| c.is_ascii_uppercase()) { return egui_key(l); }
    }
    for p in ["Digit", "Numpad"] {
        if let Some(d) = name.strip_prefix(p) {
            if d.len() == 1 && d.chars().all(|c| c.is_ascii_digit()) { return egui_key(&format!("Num{d}")); }
        }
    }
    if is_fkey(name) { return egui_key(name); }
    let renamed = match name {
        "NumpadEnter" => "Enter",
        "NumpadDivide" => "Slash",
        "BracketLeft" => "OpenBracket",
        "BracketRight" => "CloseBracket",
        "Backquote" => "Backtick",
        "NumpadSubtract" => "Minus",
        "NumpadAdd" => "Plus",
        "Equal" => "Equals",
        "ContextMenu" => "Menu",
        _ => "",
    };
    if !renamed.is_empty() { return egui_key(renamed); }
    const SAME: &[&str] = &["ArrowDown", "ArrowLeft", "ArrowRight", "ArrowUp", "Escape", "Tab", "Backspace", "Enter",
        "Insert", "Delete", "Home", "End", "PageUp", "PageDown", "Space", "Comma", "Period", "Semicolon", "Backslash",
        "Slash", "Quote", "Cut", "Copy", "Paste", "Minus", "ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight",
        "AltLeft", "AltRight", "SuperLeft", "SuperRight", "IntlBackslash", "CapsLock", "NumLock", "ScrollLock",
        "PrintScreen", "Pause", "BrowserBack", "BrowserForward", "BrowserRefresh", "BrowserSearch", "BrowserHome",
        "BrowserFavorites", "BrowserStop", "MediaPlayPause", "MediaTrackNext", "MediaTrackPrevious", "MediaStop",
        "AudioVolumeMute", "AudioVolumeDown", "AudioVolumeUp", "LaunchMail", "LaunchApp1", "LaunchApp2", "Fn", "Eject",
        "Help", "Power", "Sleep"];
    if SAME.contains(&name) { egui_key(name) } else { None }
}

fn logical_text(l: &Logical) -> Option<&str> {
    match l {
        Logical::Named(n) => match n.as_str() { "Enter" => Some("\r"), "Backspace" => Some("\x08"), "Tab" => Some("\t"),
            "Space" => Some(" "), "Escape" => Some("\x1b"), _ => None },
        Logical::Char(c) => Some(c.as_str()),
        _ => None,
    }
}

fn is_printable_char(chr: char) -> bool {
    let private = ('\u{e000}'..='\u{f8ff}').contains(&chr) || ('\u{f0000}'..='\u{ffffd}').contains(&chr)
        || ('\u{100000}'..='\u{10fffd}').contains(&chr);
    !private && !chr.is_ascii_control()
}

const WINDOWS: bool = cfg!(target_os = "windows");

fn is_cut(m: Modifiers, k: egui::Key) -> bool {
    k == egui::Key::Cut || (m.command_only() && k == egui::Key::X) || (WINDOWS && m.shift && k == egui::Key::Delete)
}
fn is_copy(m: Modifiers, k: egui::Key) -> bool {
    k == egui::Key::Copy || (m.command_only() && k == egui::Key::C) || (WINDOWS && m.ctrl && k == egui::Key::Insert)
}
fn is_paste(m: Modifiers, k: egui::Key) -> bool {
    k == egui::Key::Paste || (m.command_only() && k == egui::Key::V) || (WINDOWS && m.shift && k == egui::Key::Insert)
}

fn egui_phase(p: Phase) -> egui::TouchPhase {
    match p { Phase::Started => egui::TouchPhase::Start, Phase::Moved => egui::TouchPhase::Move,
        Phase::Ended => egui::TouchPhase::End, Phase::Cancelled => egui::TouchPhase::Cancel }
}

/// The egui touch device id of every touch: injected touches come from winit's `DeviceId::dummy()`, and a recording
/// normalises real touch devices to it (docs/design/input-injection.md section 3).
pub const TOUCH_DEVICE: u64 = 0;

// ---------------------------------------------------------------------------------------------------------------
// the mirror translator

/// The input state egui-winit keeps between events, and its translation of platform events into `RawInput`.
#[derive(Clone, Debug, Default)]
pub struct Translator {
    pointer: Option<Pos2>,
    any_down: bool,
    pub modifiers: Modifiers,
    touch_id: Option<u64>,
    processed: std::collections::BTreeSet<Option<String>>,
    /// egui-winit's `allow_ime` (on while egui wants IME input: a text field has focus)
    pub allow_ime: bool,
    /// egui-winit's clipboard without a platform clipboard: the last text egui copied
    pub clipboard: String,
    /// `egui::Context::os().is_mac()`
    pub mac: bool,
    /// egui-winit's `egui_input.focused`: false until the platform says otherwise
    pub focused: bool,
    pub hovered: Vec<String>,
    /// the winit modifier bits egui-winit holds now (cleared on focus loss, as egui-winit clears its modifiers)
    pub mods_bits: u8,
    /// the system theme egui-winit reports: dark, light, or none yet
    pub theme: Option<bool>,
}


impl Translator {
    /// Where egui-winit believes the pointer is (points), if it is in the window.
    pub fn pointer(&self) -> Option<Pos2> { self.pointer }

    /// Translate one event at `ppp` pixels per point, appending to `raw` as egui-winit's `on_window_event` (and
    /// `on_mouse_motion` for `Motion`) would.
    pub fn translate(&mut self, e: &PEvent, ppp: f32, raw: &mut RawInput) {
        let ev = &mut raw.events;
        match e {
            PEvent::Scale(s) => {
                raw.viewports.entry(egui::ViewportId::ROOT).or_default().native_pixels_per_point = Some(*s as f32);
            }
            PEvent::Button(b, pressed) => {
                let button = match b {
                    Button::Left => Some(egui::PointerButton::Primary),
                    Button::Right => Some(egui::PointerButton::Secondary),
                    Button::Middle => Some(egui::PointerButton::Middle),
                    Button::Back => Some(egui::PointerButton::Extra1),
                    Button::Forward => Some(egui::PointerButton::Extra2),
                    Button::Other(_) => None,
                };
                self.button(button, *pressed, ev);
            }
            PEvent::Wheel(d, phase) => {
                let (unit, delta) = match d {
                    Wheel::Line(x, y) => (egui::MouseWheelUnit::Line, egui::vec2(*x, *y)),
                    Wheel::Pixel(x, y) => (egui::MouseWheelUnit::Point, egui::vec2(*x as f32, *y as f32) / ppp),
                };
                let source = if cfg!(target_os = "macos") {
                    match unit { egui::MouseWheelUnit::Point => egui::MouseWheelSource::Trackpad, _ => egui::MouseWheelSource::Wheel }
                } else { egui::MouseWheelSource::Unknown };
                ev.push(Event::MouseWheel { unit, delta, phase: egui_phase(*phase), source, modifiers: self.modifiers });
            }
            PEvent::Cursor(x, y) => self.cursor(*x, *y, ppp, ev),
            PEvent::Leave => {
                self.pointer = None;
                ev.push(Event::PointerGone);
            }
            PEvent::Touch { id, phase, x, y, force } => {
                ev.push(Event::Touch {
                    device_id: egui::TouchDeviceId(TOUCH_DEVICE),
                    id: egui::TouchId::from(*id),
                    phase: egui_phase(*phase),
                    pos: egui::pos2(*x as f32 / ppp, *y as f32 / ppp),
                    force: match force {
                        Some(Force::Normalized(f)) => Some(*f as f32),
                        Some(Force::Calibrated { force, max, .. }) => Some((force / max) as f32),
                        None => None,
                    },
                });
                if self.touch_id.is_none() || self.touch_id.unwrap_or_default() == *id {
                    match phase {
                        Phase::Started => {
                            self.touch_id = Some(*id);
                            self.cursor(*x, *y, ppp, &mut raw.events);
                            self.button(Some(egui::PointerButton::Primary), true, &mut raw.events);
                        }
                        Phase::Moved => self.cursor(*x, *y, ppp, &mut raw.events),
                        Phase::Ended => {
                            self.touch_id = None;
                            self.button(Some(egui::PointerButton::Primary), false, &mut raw.events);
                            self.pointer = None;
                            raw.events.push(Event::PointerGone);
                        }
                        Phase::Cancelled => {
                            self.touch_id = None;
                            self.pointer = None;
                            raw.events.push(Event::PointerGone);
                        }
                    }
                }
            }
            PEvent::Ime(ime) => match ime {
                Ime::Enabled | Ime::Disabled => {}
                Ime::Preedit(text, range) => {
                    let active = match *range {
                        Some((s, e)) => match (text.get(..s).map(|t| t.chars().count()), text.get(s..e).map(|t| t.chars().count())) {
                            (Some(sc), Some(mc)) => if WINDOWS && sc == 0 && mc == 0 { None } else { Some(sc..sc + mc) },
                            _ => None,
                        },
                        None => None,
                    };
                    ev.push(Event::Ime(egui::ImeEvent::Preedit { text: text.clone(), active_range_chars: active }));
                }
                Ime::Commit(t) => ev.push(Event::Ime(egui::ImeEvent::Commit(t.clone()))),
            },
            PEvent::Key(k) => {
                if k.synthetic && k.pressed { return; }
                if WINDOWS && self.allow_ime {
                    if k.logical == Logical::Named("Process".into()) {
                        self.processed.insert(k.physical.clone());
                        return;
                    } else if !k.pressed && self.processed.remove(&k.physical) {
                        return;
                    }
                }
                self.key(k, ev);
            }
            PEvent::Focus(f) => {
                self.focused = *f;
                raw.focused = *f;
                if !*f { self.modifiers = Modifiers::default(); self.mods_bits = 0; }
                raw.events.push(Event::WindowFocused(*f));
            }
            PEvent::Theme(dark) => {
                self.theme = Some(*dark);
                raw.system_theme = Some(if *dark { egui::Theme::Dark } else { egui::Theme::Light });
            }
            PEvent::Clip(t) => self.clipboard = t.clone(),
            // not egui input: the session delivers it to the program as a click on the addressed node
            PEvent::Access { .. } => {}
            PEvent::Hover(p) => {
                self.hovered.push(p.clone());
                raw.hovered_files.push(egui::HoveredFile { path: Some(p.into()), ..Default::default() });
            }
            PEvent::HoverCancel => {
                self.hovered.clear();
                raw.hovered_files.clear();
            }
            PEvent::Drop(p) => {
                self.hovered.clear();
                raw.hovered_files.clear();
                raw.dropped_files.push(std::sync::Arc::new(DroppedPath(p.into())));
            }
            PEvent::Mods(bits) => {
                self.mods_bits = *bits;
                let (shift, ctrl, alt, logo) = (bits & SHIFT != 0, bits & CTRL != 0, bits & ALT != 0, bits & LOGO != 0);
                self.modifiers.alt = alt;
                self.modifiers.ctrl = ctrl;
                self.modifiers.shift = shift;
                self.modifiers.mac_cmd = self.mac && logo;
                self.modifiers.command = if self.mac { logo } else { ctrl };
                ev.push(Event::ModifiersChanged(self.modifiers));
            }
            PEvent::Pinch(d, _) => ev.push(Event::Zoom((*d as f32).exp())),
            PEvent::Rotate(d, _) => ev.push(Event::Rotate(-d.to_radians())),
            PEvent::Pan(x, y, phase) => ev.push(Event::MouseWheel { unit: egui::MouseWheelUnit::Point,
                delta: Vec2::new(*x, *y) / ppp, phase: egui_phase(*phase), source: egui::MouseWheelSource::Trackpad,
                modifiers: self.modifiers }),
            PEvent::Motion(dx, dy) => {
                if self.pointer.is_some() || self.any_down {
                    ev.push(Event::MouseMoved(Vec2 { x: *dx as f32, y: *dy as f32 }));
                }
            }
            PEvent::Enter | PEvent::Resize(..) | PEvent::Occluded(_) => {}
        }
    }

    fn cursor(&mut self, x: f64, y: f64, ppp: f32, ev: &mut Vec<Event>) {
        let p = egui::pos2(x as f32 / ppp, y as f32 / ppp);
        self.pointer = Some(p);
        ev.push(Event::PointerMoved(p));
    }

    fn button(&mut self, button: Option<egui::PointerButton>, pressed: bool, ev: &mut Vec<Event>) {
        if let (Some(pos), Some(button)) = (self.pointer, button) {
            ev.push(Event::PointerButton { pos, button, pressed, modifiers: self.modifiers });
        }
    }

    /// egui-winit's `on_keyboard_input`.
    fn key(&mut self, k: &Key, ev: &mut Vec<Event>) {
        let physical = k.physical.as_deref().and_then(key_from_code);
        let logical = match &k.logical {
            Logical::Named(n) => key_from_named(n),
            Logical::Char(c) => egui::Key::from_name(c),
            _ => None,
        };
        if let Some(active) = logical.or(physical) {
            if k.pressed {
                if is_cut(self.modifiers, active) { ev.push(Event::Cut); return; }
                if is_copy(self.modifiers, active) { ev.push(Event::Copy); return; }
                if is_paste(self.modifiers, active) {
                    let c = self.clipboard.replace("\r\n", "\n");
                    if !c.is_empty() { ev.push(Event::Paste(c)); }
                    return;
                }
            }
            ev.push(Event::Key { key: active, physical_key: physical, pressed: k.pressed, repeat: false, modifiers: self.modifiers });
        }
        if let Some(text) = k.text.as_deref().or_else(|| logical_text(&k.logical)) {
            if !text.is_empty() && text.chars().all(is_printable_char) {
                let is_cmd = self.modifiers.ctrl || self.modifiers.command || self.modifiers.mac_cmd;
                if k.pressed && !is_cmd { ev.push(Event::Text(text.to_owned())); }
            }
        }
    }

    /// Follow egui's platform output as egui-winit does: copied text becomes the clipboard, and IME is allowed while
    /// egui asks for it.
    pub fn observe_output(&mut self, out: &egui::PlatformOutput) {
        for c in &out.commands {
            if let egui::OutputCommand::CopyText(t) = c { self.clipboard = t.clone(); }
        }
        self.allow_ime = out.ime.is_some();
    }
}

/// One line of the egui log: what egui was given in a frame (time, screen, focus, events), the oracle that headless
/// and windowed replays of a recording are compared on.
pub fn log_line(raw: &RawInput, ppp: f32) -> String {
    let paths = |fs: Vec<Option<&std::path::PathBuf>>| fs.iter().map(|p| p.map(|p| p.display().to_string()).unwrap_or_default()).collect::<Vec<_>>();
    format!("t={:?} dt={:?} screen={:?} ppp={ppp:?} focused={} theme={:?} hovered={:?} dropped={:?} events={:?}", raw.time,
        raw.predicted_dt, raw.screen_rect.map(|r| r.size()), raw.focused, raw.system_theme,
        paths(raw.hovered_files.iter().map(|f| f.path.as_ref()).collect()), raw.dropped_files.iter().map(|f| f.path().display().to_string()).collect::<Vec<_>>(),
        raw.events)
}

/// A dropped file by its path, as egui-winit's own (`NativeFile`, not public) gives it.
#[derive(Debug)]
pub struct DroppedPath(pub std::path::PathBuf);

impl egui::DroppedFile for DroppedPath {
    fn path(&self) -> &std::path::Path { &self.0 }
    #[cfg(not(target_arch = "wasm32"))]
    fn bytes(&self) -> Result<Vec<u8>, String> { std::fs::read(&self.0).map_err(|e| e.to_string()) }
    #[cfg(target_arch = "wasm32")]
    fn bytes_async(&self) -> std::pin::Pin<Box<dyn std::future::Future<Output = Result<Vec<u8>, String>> + '_>> {
        Box::pin(async { Err("no file system".to_string()) })
    }
}

/// The operating system a recording's translation belongs to (egui-winit's `cfg` branches).
pub fn this_os() -> &'static str {
    if cfg!(target_os = "windows") { "windows" } else if cfg!(target_os = "macos") { "macos" } else { "linux" }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn round_trip() {
        let es = vec![
            PEvent::Cursor(12.25, 0.1 + 0.2), PEvent::Enter, PEvent::Leave, PEvent::Button(Button::Other(7), true),
            PEvent::Wheel(Wheel::Line(0.0, -1.0), Phase::Moved), PEvent::Wheel(Wheel::Pixel(1.5, -3.25), Phase::Ended),
            PEvent::Motion(-1.0, 2.0), PEvent::Mods(SHIFT | CTRL),
            PEvent::Key(Key { physical: Some("KeyA".into()), logical: Logical::Char("A".into()), text: Some("A".into()),
                location: Location::Standard, pressed: true, repeat: false, synthetic: false }),
            PEvent::Key(Key { physical: None, logical: Logical::Named("Enter".into()), text: Some("\r".into()),
                location: Location::Numpad, pressed: false, repeat: true, synthetic: true }),
            PEvent::Key(Key { physical: Some("Space".into()), logical: Logical::Char(" ".into()), text: Some("-".into()),
                location: Location::Left, pressed: true, repeat: false, synthetic: false }),
            PEvent::Key(Key { physical: Some("Quote".into()), logical: Logical::Dead(None), text: Some(String::new()),
                location: Location::Right, pressed: true, repeat: false, synthetic: false }),
            PEvent::Ime(Ime::Preedit("测 试".into(), Some((0, 3)))), PEvent::Ime(Ime::Preedit(String::new(), None)),
            PEvent::Ime(Ime::Commit("x".into())), PEvent::Ime(Ime::Enabled),
            PEvent::Touch { id: 3, phase: Phase::Started, x: 1.0, y: 2.0, force: Some(Force::Calibrated { force: 0.5, max: 1.0, altitude: None }) },
            PEvent::Touch { id: 3, phase: Phase::Moved, x: 1.0, y: 2.0, force: Some(Force::Normalized(0.25)) },
            PEvent::Focus(true), PEvent::Resize(800, 600), PEvent::Scale(1.25), PEvent::Hover("a b\\c".into()),
            PEvent::HoverCancel, PEvent::Drop("x".into()), PEvent::Theme(true), PEvent::Occluded(false),
            PEvent::Pinch(0.1, Phase::Moved), PEvent::Rotate(-2.5, Phase::Started), PEvent::Pan(1.0, 2.0, Phase::Cancelled),
            PEvent::Clip("a\r\nb -".into()), PEvent::Clip(String::new()), PEvent::Clip("-".into()),
        ];
        for e in es { assert_eq!(parse(&e.to_string()).unwrap(), e, "{e}"); }
    }

    #[test]
    fn key_tables() {
        assert_eq!(key_from_code("KeyA"), Some(egui::Key::A));
        assert_eq!(key_from_code("Numpad7"), Some(egui::Key::Num7));
        assert_eq!(key_from_code("BracketLeft"), Some(egui::Key::OpenBracket));
        assert_eq!(key_from_code("NumpadMultiply"), None);
        assert_eq!(key_from_named("Shift"), None);
        assert_eq!(key_from_named("ContextMenu"), Some(egui::Key::Menu));
        assert_eq!(key_from_named("F24"), Some(egui::Key::F24));
        assert_eq!(key_from_named("Enter"), Some(egui::Key::Enter));
    }

    #[test]
    fn ctrl_suppresses_text_and_copies() {
        let mut t = Translator::default();
        let mut raw = RawInput::default();
        t.translate(&PEvent::Mods(CTRL), 1.0, &mut raw);
        let k = |c: &str, code: &str| PEvent::Key(Key { physical: Some(code.into()), logical: Logical::Char(c.into()),
            text: Some(c.into()), location: Location::Standard, pressed: true, repeat: false, synthetic: false });
        t.translate(&k("a", "KeyA"), 1.0, &mut raw);
        t.translate(&k("c", "KeyC"), 1.0, &mut raw);
        assert_eq!(raw.events.len(), 3);
        assert!(matches!(raw.events[1], Event::Key { key: egui::Key::A, pressed: true, .. }));
        assert_eq!(raw.events[2], Event::Copy);
        // a button with no known cursor position is dropped
        t.translate(&PEvent::Button(Button::Left, true), 1.0, &mut raw);
        assert_eq!(raw.events.len(), 3);
    }
}
