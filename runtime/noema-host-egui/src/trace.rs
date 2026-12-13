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
            Input::Screen(..) | Input::Host(_) | Input::Started(_) | Input::At(_) | Input::Platform(..) | Input::Ppp(_) => return None,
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
    if first == FORMAT2 { first = lines.next()?; }
    let l = first.strip_prefix("grants ")?;
    Some(l.split('\t').filter(|t| !t.is_empty()).map(String::from).collect())
}

/// The first line of a platform trace (docs/design/input-injection.md section 7).
pub const FORMAT2: &str = "format 2";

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
}

impl Default for Header {
    fn default() -> Self {
        Header { os: crate::platform::this_os().into(), ppp: 1.0, screen: crate::headless::SCREEN, warm: 2, clock_base: 0 }
    }
}

/// Whether `text` is a platform trace.
pub fn is_platform(text: &str) -> bool { text.lines().next() == Some(FORMAT2) }

/// The header lines of a platform trace and the grants line: `format 2`, `grants ...`, then the header.
pub fn encode_header(h: &Header, grants: &[String]) -> String {
    format!("{FORMAT2}\n{}os {}\nppp {}\nscreen {} {}\nclock_base {}\nwarm {}\n", encode_grants(grants), h.os, h.ppp,
        h.screen.0, h.screen.1, h.clock_base, h.warm)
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
    for (n, line) in text.lines().enumerate() {
        if line.is_empty() { continue; }
        if n == 0 && line == FORMAT2 { continue; }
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
                Input::Platform(t, crate::platform::parse(e).map_err(|e| format!("line {}: {e}", n + 1))?)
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
        let h = Header { os: "windows".into(), ppp: 1.5, screen: (800.0, 600.0), warm: 3, clock_base: 7 };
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
}
