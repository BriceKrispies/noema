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
            Input::Screen(..) | Input::Host(_) | Input::Started(_) => return None,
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
        s.push_str("frame\n");
        for i in f {
            match i {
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

fn unescape(s: &str) -> String {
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
pub fn starts(frames: &Frames) -> bool { matches!(frames.first().and_then(|f| f.first()), Some(Input::Started(_))) }

/// The grants a trace was recorded under: its first line, `grants` and the tokens of `Authority::tokens`, tab separated.
pub fn encode_grants(tokens: &[String]) -> String { format!("grants {}\n", tokens.join("\t")) }

pub fn grants_of(text: &str) -> Option<Vec<String>> {
    let l = text.lines().next()?.strip_prefix("grants ")?;
    Some(l.split('\t').filter(|t| !t.is_empty()).map(String::from).collect())
}

pub fn decode(text: &str) -> Result<Frames, String> {
    let mut frames: Frames = Vec::new();
    for (n, line) in text.lines().enumerate() {
        if line.is_empty() { continue; }
        if n == 0 && line.starts_with("grants ") { continue; }
        if line == "frame" { frames.push(Vec::new()); continue; }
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
        assert!(!starts(&vec![vec![Input::Move(1.0, 2.0), Input::Started(1)]]));
    }
}
