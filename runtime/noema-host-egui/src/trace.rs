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

use egui::{Event, Modifiers, PointerButton, Pos2};

#[derive(Clone, Debug, PartialEq)]
pub enum Input {
    Move(f32, f32),
    Down(f32, f32),
    Up(f32, f32),
    Text(String),
    /// the drawing area's size in logical points (before the first frame and whenever the window is resized)
    Screen(f32, f32),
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
            // a size is the session's, not an egui event
            Input::Screen(..) => return None,
        })
    }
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
                Input::Screen(w, h) => s.push_str(&format!("screen {w} {h}\n")),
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

pub fn decode(text: &str) -> Result<Frames, String> {
    let mut frames: Frames = Vec::new();
    for (n, line) in text.lines().enumerate() {
        if line.is_empty() { continue; }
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
            "screen" => { let (w, h) = xy(rest)?; Input::Screen(w, h) }
            k => return Err(format!("line {}: unknown input {k}", n + 1)),
        });
    }
    Ok(frames)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn round_trip() {
        let f = vec![vec![Input::Move(1.5, 2.0), Input::Text("a\nb\u{e9}".into())], vec![], vec![Input::Down(0.1, 3.0), Input::Up(0.1, 3.0)]];
        assert_eq!(decode(&encode(&f)).unwrap(), f);
    }
}
