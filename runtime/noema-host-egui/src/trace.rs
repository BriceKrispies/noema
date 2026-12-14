//! Input traces: the raw input fed to egui frame by frame, in a line format that round-trips.
//!
//! ```text
//! frame
//! move 12.5 40
//! down 12.5 40
//! up 12.5 40
//! text hel\u{6c}o
//! ```
//! A trace holds nothing derived: replaying it into a fresh host must give the same event, command and outcome
//! transcript, because egui is driven with an explicit clock and the program is pure.
//!
//! Format 3 (WG-6968, `docs/design/ui-addressing.md` 8.1) adds target lines, `t T press ADDR BUTTON [MODS]`,
//! `t T release ADDR BUTTON`, `t T key ADDR KEY [MODS]` and `t T wheel ADDR`: the canonical address the hit test
//! returned for a press, release, key with focus or wheel.  They are annotations, not input: a replay re-runs the hit
//! test and reports a difference.  It also adds the assistive line `p T access ADDR ACTION` and the header line
//! `mute SELECTOR` (repeated).  A format-2 decoder refuses all three at their line numbers.

use crate::hostio::{PickResult, Recorded};
use egui::{Event, Modifiers, PointerButton, Pos2};

#[derive(Clone, Debug, PartialEq)]
pub enum Input {
    Move(f32, f32),
    Down(f32, f32),
    Up(f32, f32),
    Text(String),
    /// a key by its egui name (`A`, `Enter`, `Escape`, `Tab`, ...), pressed or released, with the modifiers held
    /// (bit 0 the command key, Ctrl on Windows and Linux; bit 1 Shift; bit 2 Alt)
    Key(String, bool, u8),
    /// the drawing area's size in logical points (before the first frame and whenever the window is resized)
    Screen(f32, f32),
    /// a result the host got from the platform (a file pick, a file write): replay feeds it back instead of asking
    Host(Recorded),
    /// the entropy of the run's `Started` event: the first input of every trace, which a replay delivers again
    Started(u64),
    /// the frame's time in microseconds since the session start (`frame T`): the first input of a timed frame; a
    /// frame without it is a legacy frame at `headless::clock_ms(index)`
    At(u64),
    /// a platform event (`p T EVENT`, `platform::PEvent`) and the time it happened (us): translated as egui-winit
    /// would, in the order of the frame's inputs (docs/design/input-injection.md)
    Platform(u64, crate::platform::PEvent),
    /// the pixels per point the frame ran at (`ppp F`): physical positions are divided by it
    Ppp(f32),
    /// what the hit test returned for an input at time T (us), format 3 (`t T ...`): an annotation, not input
    Target(u64, Target),
}

/// A target line of a format-3 trace: the canonical address an input landed on.  `mods` are the winit modifier bits
/// (`platform::SHIFT`, `CTRL`, `ALT`, `LOGO`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Target {
    Press { address: String, button: crate::platform::Button, mods: u8 },
    Release { address: String, button: crate::platform::Button },
    /// a key pressed while the node had keyboard focus, by its egui name (`F2`, `A`, `Enter`)
    Key { address: String, key: String, mods: u8 },
    Wheel { address: String },
}

impl Target {
    pub fn address(&self) -> &str {
        match self {
            Target::Press { address, .. } | Target::Release { address, .. } | Target::Key { address, .. } | Target::Wheel { address } => address,
        }
    }
}

/// The modifier bits as words joined by `+` (`ctrl+shift`), in the order shift, ctrl, alt, logo; `""` for none.
pub fn mods_words(m: u8) -> String {
    use crate::platform::{ALT, CTRL, LOGO, SHIFT};
    [(CTRL, "ctrl"), (SHIFT, "shift"), (ALT, "alt"), (LOGO, "logo")].iter().filter(|(b, _)| m & b != 0).map(|(_, w)| *w).collect::<Vec<_>>().join("+")
}

fn parse_mods_words(s: &str) -> Result<u8, String> {
    use crate::platform::{ALT, CTRL, LOGO, SHIFT};
    s.split('+').try_fold(0u8, |acc, w| Ok(acc | match w { "ctrl" => CTRL, "shift" => SHIFT, "alt" => ALT, "logo" => LOGO, o => return Err(format!("unknown modifier {o}")) }))
}

impl std::fmt::Display for Target {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let tail = |m: u8| if m == 0 { String::new() } else { format!(" {}", mods_words(m)) };
        match self {
            Target::Press { address, button, mods } => write!(f, "press {address} {}{}", crate::platform::button_name(*button), tail(*mods)),
            Target::Release { address, button } => write!(f, "release {address} {}", crate::platform::button_name(*button)),
            Target::Key { address, key, mods } => write!(f, "key {address} {key}{}", tail(*mods)),
            Target::Wheel { address } => write!(f, "wheel {address}"),
        }
    }
}

/// Parse the part of a `t T ...` line after the time.
pub fn parse_target(s: &str) -> Result<Target, String> {
    let (verb, rest) = s.split_once(' ').ok_or("a target line needs a verb and an address")?;
    let (address, tail) = crate::address::split_canonical(rest).map_err(|e| e.to_string())?;
    let address = address.to_string();
    let w: Vec<&str> = if tail.is_empty() { vec![] } else { tail.split(' ').collect() };
    let mods = |i: usize| -> Result<u8, String> { w.get(i).map(|m| parse_mods_words(m)).unwrap_or(Ok(0)) };
    let t = match (verb, w.len()) {
        ("press", 1 | 2) => Target::Press { address, button: crate::platform::parse_button(w[0])?, mods: mods(1)? },
        ("release", 1) => Target::Release { address, button: crate::platform::parse_button(w[0])? },
        ("key", 1 | 2) => Target::Key { address, key: w[0].to_string(), mods: mods(1)? },
        ("wheel", 0) => Target::Wheel { address },
        _ => return Err(format!("bad target line `{s}`")),
    };
    Ok(t)
}

impl Input {
    pub fn to_egui(&self) -> Option<Event> {
        Some(match self {
            Input::Move(x, y) => Event::PointerMoved(Pos2::new(*x, *y)),
            Input::Down(x, y) => Event::PointerButton {
                pos: Pos2::new(*x, *y), button: PointerButton::Primary, pressed: true, modifiers: Modifiers::NONE },
            Input::Up(x, y) => Event::PointerButton {
                pos: Pos2::new(*x, *y), button: PointerButton::Primary, pressed: false, modifiers: Modifiers::NONE },
            Input::Text(t) => Event::Text(t.clone()),
            Input::Key(name, pressed, mods) => Event::Key {
                key: egui::Key::from_name(name)?, physical_key: None, pressed: *pressed, repeat: false,
                modifiers: modifiers(*mods) },
            // a size is the session's, not an egui event
            Input::Screen(..) | Input::Host(_) | Input::Started(_) | Input::At(_) | Input::Platform(..) | Input::Ppp(_) | Input::Target(..) => return None,
        })
    }
}

/// The egui modifiers of the bits of `Input::Key`: the command bit is Ctrl and the platform's command key.
pub fn modifiers(bits: u8) -> Modifiers {
    let cmd = bits & 1 != 0;
    Modifiers { alt: bits & 4 != 0, ctrl: cmd, shift: bits & 2 != 0, mac_cmd: false, command: cmd }
}

pub type Frames = Vec<Vec<Input>>;

pub fn encode(frames: &Frames) -> String {
    let mut s = String::new();
    for f in frames {
        match f.first() {
            Some(Input::At(t)) => s.push_str(&format!("frame {t}\n")),
            _ => s.push_str("frame\n"),
        }
        for i in f {
            match i {
                Input::At(_) => {}
                Input::Platform(t, e) => s.push_str(&format!("p {t} {e}\n")),
                Input::Target(t, x) => s.push_str(&format!("t {t} {x}\n")),
                Input::Ppp(p) => s.push_str(&format!("ppp {p}\n")),
                Input::Move(x, y) => s.push_str(&format!("move {x} {y}\n")),
                Input::Down(x, y) => s.push_str(&format!("down {x} {y}\n")),
                Input::Up(x, y) => s.push_str(&format!("up {x} {y}\n")),
                Input::Text(t) => s.push_str(&format!("text {}\n", t.escape_default())),
                Input::Key(k, p, m) => s.push_str(&format!("key {k} {} {m}\n", *p as u8)),
                Input::Screen(w, h) => s.push_str(&format!("screen {w} {h}\n")),
                Input::Started(e) => s.push_str(&format!("started {e}\n")),
                Input::Host(Recorded::Pick { id, result }) => match result {
                    PickResult::Picked(p) => s.push_str(&format!("pick {id} {}\n", p.escape_default())),
                    PickResult::Cancelled => s.push_str(&format!("pick_cancelled {id}\n")),
                    PickResult::NoBackend => s.push_str(&format!("pick_no_backend {id}\n")),
                },
                Input::Host(Recorded::Write { id, path, contents, result }) => {
                    let status = match result { Ok(()) => "ok".to_string(), Err(r) => format!("err:{r}") };
                    s.push_str(&format!("write {id} {status}\t{}\t{}\n", path.escape_default(), contents.escape_default()));
                }
            }
        }
    }
    s
}

pub(crate) fn unescape(s: &str) -> String {
    let mut out = String::new();
    let mut it = s.chars().peekable();
    while let Some(c) = it.next() {
        if c != '\\' { out.push(c); continue; }
        match it.next() {
            Some('n') => out.push('\n'),
            Some('t') => out.push('\t'),
            Some('r') => out.push('\r'),
            Some('\\') => out.push('\\'),
            Some('\'') => out.push('\''),
            Some('"') => out.push('"'),
            Some('u') => {
                let mut hex = String::new();
                it.next(); // {
                for h in it.by_ref() { if h == '}' { break; } hex.push(h); }
                if let Some(ch) = u32::from_str_radix(&hex, 16).ok().and_then(char::from_u32) { out.push(ch); }
            }
            Some(o) => { out.push('\\'); out.push(o); }
            None => out.push('\\'),
        }
    }
    out
}

/// Whether a trace starts as every run does: its first input is `started` (the entropy of the run).
pub fn starts(frames: &Frames) -> bool {
    matches!(frames.first().and_then(|f| f.iter().find(|i| !matches!(i, Input::At(_)))), Some(Input::Started(_)))
}

/// The grants a trace was recorded under: its first line, `grants` and the tokens of `Authority::tokens`, tab separated.
pub fn encode_grants(tokens: &[String]) -> String { format!("grants {}\n", tokens.join("\t")) }

pub fn grants_of(text: &str) -> Option<Vec<String>> {
    let mut lines = text.lines();
    let mut first = lines.next()?;
    if first == FORMAT2 || first == FORMAT3 { first = lines.next()?; }
    let l = first.strip_prefix("grants ")?;
    Some(l.split('\t').filter(|t| !t.is_empty()).map(String::from).collect())
}

/// The first line of a platform trace (docs/design/input-injection.md section 7).
pub const FORMAT2: &str = "format 2";
/// The first line of a platform trace with target lines, assistive lines and mutes (WG-6968); what the host writes.
pub const FORMAT3: &str = "format 3";

/// The header of a platform trace: what a replay must reproduce before its first frame.
#[derive(Clone, Debug, PartialEq)]
pub struct Header {
    /// the operating system whose egui-winit translation the recording was made with
    pub os: String,
    /// pixels per point
    pub ppp: f32,
    /// the drawing area in points
    pub screen: (f32, f32),
    /// empty frames both modes run at the first frame's time before frame 0
    pub warm: u32,
    /// the program clock's base (ms)
    pub clock_base: u64,
    /// the selectors whose nodes' program events were withheld (`mute SELECTOR`, format 3; `docs/design/ui-addressing.md` 6.5)
    pub mute: Vec<String>,
}

impl Default for Header {
    fn default() -> Self {
        Header { os: crate::platform::this_os().into(), ppp: 1.0, screen: crate::headless::SCREEN, warm: 2, clock_base: 0, mute: vec![] }
    }
}

/// Whether `text` is a platform trace.
pub fn is_platform(text: &str) -> bool { format_of(text) >= 2 }

/// The format of a trace: 3 or 2 for a platform trace, 1 for a legacy one.
pub fn format_of(text: &str) -> u8 {
    match text.lines().next() { Some(FORMAT3) => 3, Some(FORMAT2) => 2, _ => 1 }
}

/// The header lines of a platform trace and the grants line: `format 3`, `grants ...`, then the header.
pub fn encode_header(h: &Header, grants: &[String]) -> String {
    let mut s = format!("{FORMAT3}\n{}os {}\nppp {}\nscreen {} {}\nclock_base {}\nwarm {}\n", encode_grants(grants), h.os, h.ppp,
        h.screen.0, h.screen.1, h.clock_base, h.warm);
    for m in &h.mute { s.push_str(&format!("mute {m}\n")); }
    s
}

/// The header of a platform trace (`None` for a legacy trace).  Each header line at most once, all before the first
/// frame.
pub fn header_of(text: &str) -> Result<Option<Header>, String> {
    if !is_platform(text) { return Ok(None); }
    let mut h = Header::default();
    let mut seen = std::collections::BTreeSet::new();
    for (n, line) in text.lines().enumerate().skip(1) {
        if line.starts_with("frame") { break; }
        if line.is_empty() || (n == 1 && line.starts_with("grants ")) { continue; }
        let (k, v) = line.split_once(' ').ok_or(format!("line {}: malformed header", n + 1))?;
        if k == "mute" {
            if format_of(text) < 3 { return Err(format!("line {}: `mute` in a format-2 trace", n + 1)); }
            crate::address::Selector::parse(v).map_err(|e| format!("line {}: mute selector: {e}", n + 1))?;
            h.mute.push(v.to_string());
            continue;
        }
        if !seen.insert(k.to_string()) { return Err(format!("line {}: header {k} repeated", n + 1)); }
        let bad = || format!("line {}: bad {k}", n + 1);
        match k {
            "os" => h.os = v.to_string(),
            "ppp" => h.ppp = v.parse().map_err(|_| bad())?,
            "screen" => {
                let (a, b) = v.split_once(' ').ok_or_else(bad)?;
                h.screen = (a.parse().map_err(|_| bad())?, b.parse().map_err(|_| bad())?);
            }
            "warm" => h.warm = v.parse().map_err(|_| bad())?,
            "clock_base" => h.clock_base = v.parse().map_err(|_| bad())?,
            _ => return Err(format!("line {}: unknown header {k}", n + 1)),
        }
    }
    if !(h.ppp.is_finite() && h.ppp > 0.0) { return Err("header ppp must be positive".into()); }
    Ok(Some(h))
}

pub fn decode(text: &str) -> Result<Frames, String> {
    let mut frames: Frames = Vec::new();
    let platform = is_platform(text);
    let format = format_of(text);
    for (n, line) in text.lines().enumerate() {
        if line.is_empty() { continue; }
        if n == 0 && (line == FORMAT2 || line == FORMAT3) { continue; }
        if n == usize::from(platform) && line.starts_with("grants ") { continue; }
        if !platform && (line.starts_with("format ") || line.starts_with("frame ") || line.starts_with("p ") || line.starts_with("ppp ")) {
            return Err(format!("line {}: a platform line in a trace that does not start with `{FORMAT2}`", n + 1));
        }
        if frames.is_empty() && platform && !line.starts_with("frame") { continue; } // header, read by `header_of`
        if platform && line == "frame" { return Err(format!("line {}: an untimed frame in a platform trace", n + 1)); }
        if line == "frame" { frames.push(Vec::new()); continue; }
        if let Some(t) = line.strip_prefix("frame ") {
            let t: u64 = t.parse().map_err(|_| format!("line {}: bad frame time", n + 1))?;
            if let Some(Some(Input::At(p))) = frames.last().map(|f| f.first()) {
                if t <= *p { return Err(format!("line {}: frame time {t} is not after the previous frame's {p}", n + 1)); }
            }
            frames.push(vec![Input::At(t)]);
            continue;
        }
        let cur = frames.last_mut().ok_or(format!("line {}: input before first frame", n + 1))?;
        let (kind, rest) = line.split_once(' ').ok_or(format!("line {}: malformed", n + 1))?;
        let xy = |r: &str| -> Result<(f32, f32), String> {
            let (a, b) = r.split_once(' ').ok_or(format!("line {}: needs x y", n + 1))?;
            Ok((a.parse().map_err(|_| format!("line {}: bad x", n + 1))?, b.parse().map_err(|_| format!("line {}: bad y", n + 1))?))
        };
        cur.push(match kind {
            "move" => { let (x, y) = xy(rest)?; Input::Move(x, y) }
            "down" => { let (x, y) = xy(rest)?; Input::Down(x, y) }
            "up" => { let (x, y) = xy(rest)?; Input::Up(x, y) }
            "text" => Input::Text(unescape(rest)),
            "key" => {
                let f: Vec<&str> = rest.split(' ').collect();
                if f.len() != 3 { return Err(format!("line {}: key needs name pressed mods", n + 1)); }
                Input::Key(f[0].to_string(), f[1] == "1", f[2].parse().map_err(|_| format!("line {}: bad mods", n + 1))?)
            }
            "screen" => { let (w, h) = xy(rest)?; Input::Screen(w, h) }
            "p" => {
                let (t, e) = rest.split_once(' ').ok_or(format!("line {}: needs time and event", n + 1))?;
                let t: u64 = t.parse().map_err(|_| format!("line {}: bad time", n + 1))?;
                if let Some(Input::At(f)) = cur.first() {
                    if t > *f { return Err(format!("line {}: event time {t} is after its frame's {f}", n + 1)); }
                }
                let e = crate::platform::parse(e).map_err(|e| format!("line {}: {e}", n + 1))?;
                if format < 3 && matches!(e, crate::platform::PEvent::Access { .. }) {
                    return Err(format!("line {}: an assistive line in a format-{format} trace", n + 1));
                }
                Input::Platform(t, e)
            }
            "t" => {
                if format < 3 { return Err(format!("line {}: a target line in a format-{format} trace", n + 1)); }
                let (t, x) = rest.split_once(' ').ok_or(format!("line {}: needs time and target", n + 1))?;
                let t: u64 = t.parse().map_err(|_| format!("line {}: bad time", n + 1))?;
                Input::Target(t, parse_target(x).map_err(|e| format!("line {}: {e}", n + 1))?)
            }
            "ppp" => Input::Ppp(rest.parse().map_err(|_| format!("line {}: bad ppp", n + 1))?),
            "started" => Input::Started(rest.parse().map_err(|_| format!("line {}: bad entropy", n + 1))?),
            "pick" => {
                let (id, p) = rest.split_once(' ').ok_or(format!("line {}: needs id path", n + 1))?;
                Input::Host(Recorded::Pick { id: id.parse().map_err(|_| format!("line {}: bad id", n + 1))?, result: PickResult::Picked(unescape(p)) })
            }
            "pick_cancelled" => Input::Host(Recorded::Pick { id: rest.parse().map_err(|_| format!("line {}: bad id", n + 1))?, result: PickResult::Cancelled }),
            "pick_no_backend" => Input::Host(Recorded::Pick { id: rest.parse().map_err(|_| format!("line {}: bad id", n + 1))?, result: PickResult::NoBackend }),
            "write" => {
                let mut parts = rest.splitn(3, '\t');
                let head = parts.next().unwrap_or("");
                let (path, contents) = (parts.next().ok_or(format!("line {}: needs path", n + 1))?, parts.next().ok_or(format!("line {}: needs contents", n + 1))?);
                let (id, status) = head.split_once(' ').ok_or(format!("line {}: needs id status", n + 1))?;
                let result = match status { "ok" => Ok(()), s => Err(s.strip_prefix("err:").ok_or(format!("line {}: bad status", n + 1))?.to_string()) };
                Input::Host(Recorded::Write { id: id.parse().map_err(|_| format!("line {}: bad id", n + 1))?, path: unescape(path), contents: unescape(contents), result })
            }
            k => return Err(format!("line {}: unknown input {k}", n + 1)),
        });
    }
    Ok(frames)
}

/// The intent script of a recorded session (`noema-app intents TRACE`, `docs/design/ui-addressing.md` 8.1): what the
/// person did, with `@address` targets, so that it still works after the layout changes.
///
/// * a press and a release on one address are a `click` (a second one within 500 ms a `double-click`); on two
///   addresses a `drag`; a press or release that landed on no addressed node is left out;
/// * keys that type text (no modifier but Shift) and IME commits are a `type` line; any other key press is `key
///   CHORD`; modifier keys alone are left out;
/// * wheel notches over one address are a `scroll`, summed while nothing else happens (pixel deltas count 50 points
///   a notch);
/// * an assistive action is `access @ADDR ACTION`;
/// * a pause of a second or more between two actions is a `wait`, in whole tenths of a second.
///
/// Pointer paths are not kept: the human-input model makes its own when the script runs.
pub fn intents(frames: &Frames) -> String {
    use crate::platform::{Button, Logical, PEvent, Wheel, SHIFT};
    let mut out: Vec<String> = Vec::new();
    let mut typed = String::new();
    let mut mods = 0u8;
    let mut press: Option<(String, Button, u8)> = None;
    // the last click (address, button, release time) and the index of its line, for double clicks
    let mut last_click: Option<(String, Button, u64, usize)> = None;
    let mut wheel = (0.0f64, 0.0f64);
    let mut last_wheel: Option<(String, usize)> = None;
    let mut last_t: Option<u64> = None;
    fn button_word(b: Button) -> &'static str {
        match b { Button::Right => " right", Button::Middle => " middle", _ => "" }
    }
    let mods_tail = |m: u8| if m == 0 { String::new() } else { format!(" {}", mods_words(m)) };
    let flush = |out: &mut Vec<String>, typed: &mut String| {
        if !typed.is_empty() {
            out.push(format!("type {typed}"));
            typed.clear();
        }
    };
    // a pause before an action
    let pause = |out: &mut Vec<String>, last_t: &mut Option<u64>, t: u64| {
        if let Some(l) = *last_t {
            let gap = t.saturating_sub(l) / 1000;
            if gap >= 1000 { out.push(format!("wait {}", gap / 100 * 100)); }
        }
        *last_t = Some(t);
    };
    for i in frames.iter().flatten() {
        match i {
            Input::Platform(_, PEvent::Mods(m)) => mods = *m,
            Input::Platform(_, PEvent::Wheel(w, _)) => {
                let (dx, dy) = match w { Wheel::Line(x, y) => (*x as f64, *y as f64), Wheel::Pixel(x, y) => (x / 50.0, y / 50.0) };
                wheel = (wheel.0 + dx, wheel.1 + dy);
            }
            Input::Platform(t, PEvent::Ime(crate::platform::Ime::Commit(text))) => {
                if typed.is_empty() { pause(&mut out, &mut last_t, *t); }
                typed.push_str(text);
                last_wheel = None;
            }
            Input::Platform(t, PEvent::Key(k)) if k.pressed && !k.synthetic => {
                let modifier = matches!(&k.logical, Logical::Named(n) if ["Shift", "Control", "Alt", "Super", "Meta", "AltGraph", "CapsLock"].contains(&n.as_str()));
                if modifier { continue; }
                last_wheel = None;
                let text = k.text.as_deref().filter(|t| !t.is_empty() && !t.chars().any(char::is_control));
                if let (Some(text), true) = (text, mods & !SHIFT == 0) {
                    if typed.is_empty() { pause(&mut out, &mut last_t, *t); }
                    typed.push_str(text);
                    continue;
                }
                let name = match &k.logical {
                    Logical::Named(n) => n.clone(),
                    Logical::Char(c) => c.to_uppercase(),
                    _ => continue,
                };
                flush(&mut out, &mut typed);
                pause(&mut out, &mut last_t, *t);
                let chord = mods_words(mods);
                out.push(if chord.is_empty() { format!("key {name}") } else { format!("key {chord}+{name}") });
            }
            Input::Platform(t, PEvent::Access { address, action }) => {
                flush(&mut out, &mut typed);
                pause(&mut out, &mut last_t, *t);
                out.push(format!("access @{address} {action}"));
                last_wheel = None;
            }
            Input::Target(t, Target::Press { address, button, mods }) => {
                flush(&mut out, &mut typed);
                pause(&mut out, &mut last_t, *t);
                press = Some((address.clone(), *button, *mods));
                last_wheel = None;
            }
            Input::Target(t, Target::Release { address, button }) => {
                let Some((a, b, m)) = press.take() else { continue };
                if b != *button { continue; }
                last_t = Some(*t);
                if a == *address {
                    match &last_click {
                        Some((la, lb, lt, line)) if *la == a && *lb == b && t.saturating_sub(*lt) <= 500_000 && *line + 1 == out.len() => {
                            out[*line] = format!("double-click @{a}{}{}", button_word(b), mods_tail(m));
                            last_click = None;
                        }
                        _ => {
                            out.push(format!("click @{a}{}{}", button_word(b), mods_tail(m)));
                            last_click = Some((a, b, *t, out.len() - 1));
                        }
                    }
                } else {
                    out.push(format!("drag @{a} @{address}"));
                    last_click = None;
                }
            }
            Input::Target(t, Target::Wheel { address }) => {
                let (dx, dy) = (wheel.0.round() as i64, wheel.1.round() as i64);
                wheel = (0.0, 0.0);
                if dx == 0 && dy == 0 { continue; }
                flush(&mut out, &mut typed);
                match &last_wheel {
                    Some((a, line)) if a == address && *line + 1 == out.len() => {
                        let w: Vec<&str> = out[*line].split(' ').collect();
                        let (ox, oy): (i64, i64) = (w[2].parse().unwrap_or(0), w[3].parse().unwrap_or(0));
                        out[*line] = format!("scroll @{address} {} {}", ox + dx, oy + dy);
                        last_t = Some(*t);
                    }
                    _ => {
                        pause(&mut out, &mut last_t, *t);
                        out.push(format!("scroll @{address} {dx} {dy}"));
                        last_wheel = Some((address.clone(), out.len() - 1));
                    }
                }
            }
            _ => {}
        }
    }
    flush(&mut out, &mut typed);
    out.iter().map(|l| format!("{l}\n")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn grants_header() {
        let g = vec!["app.write_file=a b".to_string(), "timer".to_string()];
        let text = encode_grants(&g) + &encode(&vec![vec![Input::Move(1.0, 2.0)]]);
        assert_eq!(grants_of(&text), Some(g));
        assert_eq!(decode(&text).unwrap(), vec![vec![Input::Move(1.0, 2.0)]]);
        assert_eq!(grants_of("frame\n"), None);
    }

    #[test]
    fn round_trip() {
        let f = vec![vec![Input::Started(18446744073709551615), Input::Move(1.5, 2.0), Input::Text("a\nb\u{e9}".into())], vec![Input::Key("A".into(), true, 1), Input::Key("Enter".into(), false, 0)], vec![Input::Down(0.1, 3.0), Input::Up(0.1, 3.0)],
                     vec![Input::Host(Recorded::Pick { id: 1, result: PickResult::Picked("a b\\c\t.txt".into()) }),
                          Input::Host(Recorded::Pick { id: 2, result: PickResult::Cancelled }),
                          Input::Host(Recorded::Pick { id: 3, result: PickResult::NoBackend }),
                          Input::Host(Recorded::Write { id: 4, path: "d/a b.txt".into(), contents: "l1\nl2\t\"q\"".into(), result: Ok(()) }),
                          Input::Host(Recorded::Write { id: 5, path: "x".into(), contents: String::new(), result: Err("io-error".into()) })]];
        assert_eq!(decode(&encode(&f)).unwrap(), f);
        assert!(starts(&f));
        let timed = vec![vec![Input::At(0), Input::Started(1), Input::Ppp(1.25), Input::Screen(800.0, 600.0)],
            vec![Input::At(16666), Input::Platform(3120, crate::platform::PEvent::Cursor(812.25, 433.5)), Input::Move(1.0, 2.0)]];
        let h = Header { os: "windows".into(), ppp: 1.5, screen: (800.0, 600.0), warm: 3, clock_base: 7, mute: vec!["layers/layer[label='a b']".into()] };
        let text = encode_header(&h, &["timer".to_string()]) + &encode(&timed);
        assert_eq!(decode(&text).unwrap(), timed);
        assert_eq!(header_of(&text).unwrap(), Some(h));
        assert_eq!(grants_of(&text), Some(vec!["timer".to_string()]));
        assert!(starts(&timed));
        // a platform line in a legacy trace is refused, as is time going backwards
        assert!(decode("frame\np 0 enter\n").is_err());
        assert!(decode(&format!("{FORMAT2}\nframe 5\nframe 5\n")).is_err());
        assert!(decode(&format!("{FORMAT2}\nframe 5\np 6 enter\n")).is_err());
        assert!(!starts(&vec![vec![Input::Move(1.0, 2.0), Input::Started(1)]]));
    }

    #[test]
    fn format3_target_and_access_lines() {
        use crate::platform::{Button, PEvent, CTRL, SHIFT};
        let f = vec![vec![Input::At(16666),
            Input::Platform(100, PEvent::Access { address: "recent/file#'my notes.png'".into(), action: "click".into() }),
            Input::Target(200, Target::Press { address: "layers/layer#12".into(), button: Button::Left, mods: CTRL | SHIFT }),
            Input::Target(300, Target::Release { address: "recent/file#'a b'".into(), button: Button::Left }),
            Input::Target(400, Target::Key { address: "layers/layer#12/name".into(), key: "F2".into(), mods: 0 }),
            Input::Target(500, Target::Wheel { address: "canvas".into() })]];
        let text = encode_header(&Header::default(), &[]) + &encode(&f);
        assert!(text.starts_with("format 3\n"));
        assert_eq!(decode(&text).unwrap(), f);
        // a format-2 decoder refuses each new line at its line number
        assert!(decode("format 2\nframe 5\nt 5 wheel canvas\n").unwrap_err().starts_with("line 3:"));
        assert!(decode("format 2\nframe 5\np 5 access canvas click\n").unwrap_err().starts_with("line 3:"));
        assert!(header_of("format 2\nmute canvas\nframe 5\n").is_err());
        assert!(parse_target("press a/ left").is_err());
    }

    #[test]
    fn intents_of_a_recording() {
        use crate::platform::{Button, Ime, PEvent, Wheel, Phase, CTRL};
        let p = |t: u64, e: PEvent| Input::Platform(t, e);
        let tg = |t: u64, x: Target| Input::Target(t, x);
        let press = |a: &str, m: u8| Target::Press { address: a.into(), button: Button::Left, mods: m };
        let release = |a: &str| Target::Release { address: a.into(), button: Button::Left };
        let f = vec![vec![Input::At(0),
            tg(1_000, press("layers/layer#12", CTRL)), tg(80_000, release("layers/layer#12")),
            tg(2_000_000, press("layers/add", 0)), tg(2_080_000, release("layers/add")),
            tg(2_200_000, press("layers/add", 0)), tg(2_280_000, release("layers/add")),
            p(2_400_000, PEvent::Ime(Ime::Commit("ab".into()))), p(2_500_000, PEvent::Ime(Ime::Commit("c".into()))),
            tg(2_600_000, press("layers/layer#9", 0)), tg(2_900_000, release("layers/layer#3")),
            p(3_000_000, PEvent::Wheel(Wheel::Line(0.0, -1.0), Phase::Moved)), tg(3_000_000, Target::Wheel { address: "canvas".into() }),
            p(3_050_000, PEvent::Wheel(Wheel::Line(0.0, -2.0), Phase::Moved)), tg(3_050_000, Target::Wheel { address: "canvas".into() }),
            p(3_100_000, PEvent::Mods(CTRL)),
            p(3_100_000, PEvent::Access { address: "file/save".into(), action: "click".into() })]];
        assert_eq!(intents(&f), "click @layers/layer#12 ctrl\nwait 1900\ndouble-click @layers/add\ntype abc\ndrag @layers/layer#9 @layers/layer#3\nscroll @canvas 0 -3\naccess @file/save click\n");
    }
}
