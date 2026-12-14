//! A seeded, deterministic model of a person at a mouse and keyboard (docs/design/input-injection.md section 8.1).
//! Everything it does becomes timed platform events (`platform::PEvent`, physical pixels, microseconds); the same
//! seed gives the same session.  Pure: no clock, no window, no application.

use crate::platform::{Button, Key, Location, Logical, PEvent, Phase, Wheel, CTRL, ALT, SHIFT, LOGO};

/// splitmix64: small, fast, and the same on every platform.
#[derive(Clone, Debug)]
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self { Rng(seed) }
    pub fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^ (z >> 31)
    }
    /// uniform in [0, 1)
    pub fn unit(&mut self) -> f64 { (self.next_u64() >> 11) as f64 / (1u64 << 53) as f64 }
    pub fn range(&mut self, a: f64, b: f64) -> f64 { a + (b - a) * self.unit() }
    /// a duration in whole microseconds, uniform between `a` and `b` milliseconds
    pub fn ms(&mut self, a: f64, b: f64) -> u64 { (self.range(a, b) * 1000.0).round() as u64 }
    /// standard normal (Box-Muller)
    pub fn gauss(&mut self) -> f64 {
        let u = self.unit().max(1e-12);
        let v = self.unit();
        (-2.0 * u.ln()).sqrt() * (std::f64::consts::TAU * v).cos()
    }
}

/// A rectangle in physical pixels: min and max corners.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Rect { pub x0: f64, pub y0: f64, pub x1: f64, pub y1: f64 }

impl Rect {
    pub fn center(&self) -> (f64, f64) { ((self.x0 + self.x1) / 2.0, (self.y0 + self.y1) / 2.0) }
    fn side(&self) -> f64 { (self.x1 - self.x0).min(self.y1 - self.y0).max(1.0) }
}

/// The model's constants (docs/design/input-injection.md section 8.1).
#[derive(Clone, Debug)]
pub struct Params {
    /// Fitts' law intercept and slope, ms
    pub fitts_a: f64,
    pub fitts_b: f64,
    /// the mouse's report interval, us
    pub report_us: u64,
    /// hand tremor, px (standard deviation)
    pub tremor: f64,
    /// a move longer than this (px) overshoots and corrects
    pub overshoot_over: f64,
    /// positions are rounded to 1/`subpixel` of a pixel
    pub subpixel: f64,
}

impl Default for Params {
    fn default() -> Self { Params { fitts_a: 120.0, fitts_b: 150.0, report_us: 8000, tremor: 0.3, overshoot_over: 300.0, subpixel: 4.0 } }
}

pub struct Human {
    pub rng: Rng,
    pub p: Params,
    /// cursor position, physical px
    pub pos: (f64, f64),
    /// the clock, us since the session start
    pub t: u64,
    /// held modifiers (`platform` bits)
    mods: u8,
    inside: bool,
    /// the motion not yet reported as whole device counts
    motion_left: (f64, f64),
    /// the events produced so far, in time order
    pub events: Vec<(u64, PEvent)>,
}

fn min_jerk(u: f64) -> f64 { let u = u.clamp(0.0, 1.0); u * u * u * (10.0 - 15.0 * u + 6.0 * u * u) }

fn bezier(p: [(f64, f64); 4], s: f64) -> (f64, f64) {
    let m = 1.0 - s;
    let (a, b, c, d) = (m * m * m, 3.0 * m * m * s, 3.0 * m * s * s, s * s * s);
    (a * p[0].0 + b * p[1].0 + c * p[2].0 + d * p[3].0, a * p[0].1 + b * p[1].1 + c * p[2].1 + d * p[3].1)
}

impl Human {
    /// A person whose cursor rests at `start` (physical px), outside the window until it first moves.
    pub fn new(seed: u64, start: (f64, f64)) -> Self {
        Human { rng: Rng::new(seed), p: Params::default(), pos: start, t: 0, mods: 0, inside: false, motion_left: (0.0, 0.0), events: Vec::new() }
    }

    fn emit(&mut self, e: PEvent) { self.events.push((self.t, e)); }

    pub fn wait_ms(&mut self, ms: f64) { self.t += (ms * 1000.0).round() as u64; }

    fn q(&self, v: f64) -> f64 { (v * self.p.subpixel).round() / self.p.subpixel }

    /// One pointer report: raw device motion in whole counts (as a mouse reports it), then the cursor position.
    fn report(&mut self, to: (f64, f64)) {
        let to = (self.q(to.0), self.q(to.1));
        if to == self.pos && self.inside { return; }
        if !self.inside {
            self.emit(PEvent::Enter);
            self.inside = true;
        } else {
            let (mx, my) = (self.motion_left.0 + to.0 - self.pos.0, self.motion_left.1 + to.1 - self.pos.1);
            let (cx, cy) = (mx.trunc(), my.trunc());
            self.motion_left = (mx - cx, my - cy);
            if cx != 0.0 || cy != 0.0 { self.emit(PEvent::Motion(cx, cy)); }
        }
        self.pos = to;
        self.emit(PEvent::Cursor(to.0, to.1));
    }

    /// A point a person aims at inside `r`: around its centre, 2 px inside the edge.
    pub fn aim(&mut self, r: Rect) -> (f64, f64) {
        let (cx, cy) = r.center();
        let (sx, sy) = ((r.x1 - r.x0) / 6.0, (r.y1 - r.y0) / 6.0);
        let x = (cx + self.rng.gauss() * sx).clamp(r.x0 + 2.0f64.min((r.x1 - r.x0) / 2.0), r.x1 - 2.0f64.min((r.x1 - r.x0) / 2.0));
        let y = (cy + self.rng.gauss() * sy).clamp(r.y0 + 2.0f64.min((r.y1 - r.y0) / 2.0), r.y1 - 2.0f64.min((r.y1 - r.y0) / 2.0));
        (x, y)
    }

    /// One sub-movement to `to` lasting `mt_us`: a curved path with a minimum-jerk speed profile, sampled at the
    /// report rate, with tremor; the last report is exactly `to`.
    fn sub_move(&mut self, to: (f64, f64), mt_us: u64) {
        let from = self.pos;
        let (dx, dy) = (to.0 - from.0, to.1 - from.1);
        let d = (dx * dx + dy * dy).sqrt();
        if d < 0.5 { self.report(to); return; }
        let (nx, ny) = (-dy / d, dx / d);
        let side = if self.rng.unit() < 0.5 { -1.0 } else { 1.0 };
        let off = side * d * self.rng.range(0.04, 0.14);
        let ctrl = [from, (from.0 + dx * 0.3 + nx * off, from.1 + dy * 0.3 + ny * off),
            (from.0 + dx * 0.7 + nx * off * 0.6, from.1 + dy * 0.7 + ny * off * 0.6), to];
        let steps = (mt_us / self.p.report_us).max(1);
        for k in 1..=steps {
            self.t += self.p.report_us;
            let s = min_jerk(k as f64 / steps as f64);
            let mut p = bezier(ctrl, s);
            if k < steps {
                p.0 += self.rng.gauss() * self.p.tremor;
                p.1 += self.rng.gauss() * self.p.tremor;
            } else { p = to; }
            self.report(p);
        }
    }

    /// Move to a point inside `target` as a person does: Fitts' law duration, curved path, overshoot and correction
    /// on long moves.  `slow` scales the slope (drags are slower).  Returns the point reached.
    pub fn move_to(&mut self, target: Rect, slow: f64) -> (f64, f64) {
        let aim = self.aim(target);
        self.move_to_point(aim, target.side(), slow);
        aim
    }

    /// Move to an exact point; `width` is the target's size for Fitts' law.
    pub fn move_to_point(&mut self, aim: (f64, f64), width: f64, slow: f64) {
        let (dx, dy) = (aim.0 - self.pos.0, aim.1 - self.pos.1);
        let d = (dx * dx + dy * dy).sqrt();
        if !self.inside { self.report(self.pos); }
        if d < 0.5 { self.report(aim); return; }
        let mt = (self.p.fitts_a + self.p.fitts_b * slow * (d / width.max(4.0) + 1.0).log2()) * self.rng.range(0.85, 1.15);
        if d > self.p.overshoot_over {
            let over = self.rng.range(0.03, 0.08) * d;
            let first = (aim.0 + dx / d * over, aim.1 + dy / d * over);
            self.sub_move(first, (mt * 1000.0) as u64);
            let corr = self.rng.ms(150.0, 250.0);
            self.sub_move(aim, corr);
        } else {
            self.sub_move(aim, (mt * 1000.0) as u64);
        }
    }

    pub fn press(&mut self, b: Button) { self.emit(PEvent::Button(b, true)); }
    pub fn release(&mut self, b: Button) { self.emit(PEvent::Button(b, false)); }

    /// Hover dwell, press, hold, release.
    pub fn click(&mut self, b: Button) {
        let dwell = self.rng.ms(80.0, 250.0);
        self.t += dwell;
        self.press(b);
        let hold = self.rng.ms(60.0, 130.0);
        self.t += hold;
        self.release(b);
    }

    pub fn double_click(&mut self, b: Button) {
        self.click(b);
        let gap = self.rng.ms(90.0, 180.0);
        self.t += gap;
        self.press(b);
        let hold = self.rng.ms(60.0, 130.0);
        self.t += hold;
        self.release(b);
    }

    /// Press at the current point, follow `points` (physical px, each with a target width) at drag speed, release.
    pub fn drag_through(&mut self, points: &[((f64, f64), f64)]) {
        let dwell = self.rng.ms(80.0, 200.0);
        self.t += dwell;
        self.press(Button::Left);
        let hold = self.rng.ms(80.0, 150.0);
        self.t += hold;
        for &(p, w) in points {
            let (dx, dy) = (p.0 - self.pos.0, p.1 - self.pos.1);
            let d = (dx * dx + dy * dy).sqrt();
            let mt = (self.p.fitts_a + self.p.fitts_b * 1.6 * (d / w.max(4.0) + 1.0).log2()) * self.rng.range(0.85, 1.15);
            self.sub_move(p, (mt * 1000.0) as u64);
        }
        let still = self.rng.ms(60.0, 120.0);
        self.t += still;
        self.release(Button::Left);
    }

    /// Wheel notches over the current point: `dx`, `dy` lines, one notch per event.
    pub fn scroll(&mut self, dx: i32, dy: i32) {
        let n = dx.abs().max(dy.abs());
        for i in 0..n {
            let x = if i < dx.abs() { dx.signum() as f32 } else { 0.0 };
            let y = if i < dy.abs() { dy.signum() as f32 } else { 0.0 };
            self.emit(PEvent::Wheel(Wheel::Line(x, y), Phase::Moved));
            let gap = self.rng.ms(40.0, 90.0);
            self.t += gap;
        }
    }

    /// Wheel notches with modifier keys held: the modifiers go down first and up last, as `key` does.  `mods` are
    /// `platform` bits.
    /// A click with modifier keys held: each key is pressed before the click, in the order given, and released after
    /// it in reverse (Ctrl-click, Shift-click; WG-6947).
    pub fn click_with(&mut self, b: Button, mods: &[u8]) {
        for m in mods {
            self.modifier_key(*m, true);
            let lead = self.rng.ms(40.0, 100.0);
            self.t += lead;
        }
        self.click(b);
        for m in mods.iter().rev() {
            let lag = self.rng.ms(30.0, 80.0);
            self.t += lag;
            self.modifier_key(*m, false);
        }
    }

    pub fn wheel(&mut self, dx: i32, dy: i32, mods: &[u8]) {
        for b in mods {
            self.modifier_key(*b, true);
            let lead = self.rng.ms(40.0, 100.0);
            self.t += lead;
        }
        self.scroll(dx, dy);
        for b in mods.iter().rev() {
            let lag = self.rng.ms(30.0, 80.0);
            self.t += lag;
            self.modifier_key(*b, false);
        }
    }

    /// The modifier bits of a chord prefix such as `ctrl+shift` (`platform` bits, in the order written).
    pub fn parse_mods(s: &str) -> Result<Vec<u8>, String> {
        s.split('+').map(|m| match m.to_ascii_lowercase().as_str() {
            "ctrl" => Ok(CTRL), "shift" => Ok(SHIFT), "alt" => Ok(ALT), "logo" | "super" | "cmd" => Ok(LOGO),
            o => Err(format!("unknown modifier {o}")) }).collect()
    }

    fn set_mods(&mut self, m: u8) {
        if m != self.mods {
            self.mods = m;
            self.emit(PEvent::Mods(m));
        }
    }

    fn key_event(&mut self, code: &str, logical: Logical, text: Option<String>, location: Location, pressed: bool) {
        self.emit(PEvent::Key(Key { physical: Some(code.into()), logical, text, location, pressed, repeat: false, synthetic: false }));
    }

    fn modifier_key(&mut self, bit: u8, pressed: bool) {
        let (code, name) = match bit { SHIFT => ("ShiftLeft", "Shift"), CTRL => ("ControlLeft", "Control"), ALT => ("AltLeft", "Alt"), _ => ("SuperLeft", "Super") };
        let m = if pressed { self.mods | bit } else { self.mods & !bit };
        // winit on Windows reports the modifier change before the modifier key's own event
        self.set_mods(m);
        self.key_event(code, Logical::Named(name.into()), None, Location::Left, pressed);
    }

    /// Press and release one key (`KeyCode` name, logical key, text on press), holding it as a person does.
    fn tap(&mut self, code: &str, logical: Logical, text: Option<String>, location: Location) {
        self.key_event(code, logical.clone(), text, location, true);
        let hold = self.rng.ms(50.0, 110.0);
        self.t += hold;
        self.key_event(code, logical, None, location, false);
    }

    /// Type `s` on a US layout with a person's cadence; Shift is pressed around shifted characters.  Characters the
    /// layout has no key for are refused.
    pub fn type_text(&mut self, s: &str) -> Result<(), String> {
        for (i, c) in s.chars().enumerate() {
            let (code, shifted) = us_key(c).ok_or(format!("no US-layout key types {c:?}"))?;
            if i > 0 {
                let gap = self.rng.ms(90.0, 220.0) + if s[..].chars().nth(i - 1) == Some(' ') { self.rng.ms(50.0, 150.0) } else { 0 };
                self.t += gap;
            }
            if shifted {
                self.modifier_key(SHIFT, true);
                let lead = self.rng.ms(30.0, 80.0);
                self.t += lead;
            }
            let logical = if c == ' ' { Logical::Named("Space".into()) } else { Logical::Char(c.to_string()) };
            self.tap(code, logical, Some(c.to_string()), Location::Standard);
            if shifted {
                let lag = self.rng.ms(20.0, 60.0);
                self.t += lag;
                self.modifier_key(SHIFT, false);
            }
        }
        Ok(())
    }

    /// A key or chord by name: `Enter`, `ctrl+A`, `ctrl+shift+Z`, `Escape`.  Modifiers go down first and up last.
    pub fn key(&mut self, chord: &str) -> Result<(), String> {
        let parts: Vec<&str> = chord.split('+').collect();
        let (mods, key) = parts.split_at(parts.len() - 1);
        let mut bits = Vec::new();
        for m in mods {
            bits.push(match m.to_ascii_lowercase().as_str() { "ctrl" => CTRL, "shift" => SHIFT, "alt" => ALT, "logo" | "super" | "cmd" => LOGO,
                o => return Err(format!("unknown modifier {o}")) });
        }
        let k = key[0];
        let (code, logical, text): (String, Logical, Option<String>) = match named_key(k) {
            Some((code, text)) => (code.into(), Logical::Named(k.into()), text.map(String::from)),
            None => {
                let mut cs = k.chars();
                let c = match (cs.next(), cs.next()) { (Some(c), None) => c.to_ascii_lowercase(), _ => return Err(format!("unknown key {k}")) };
                let (code, _) = us_key(c).ok_or(format!("unknown key {k}"))?;
                let shifted = bits.contains(&SHIFT);
                let ch = if shifted { c.to_ascii_uppercase() } else { c };
                // with Ctrl, Alt or the logo key held the key gives no text (egui-winit drops it anyway)
                let text = if bits.iter().any(|b| *b != SHIFT) { None } else { Some(ch.to_string()) };
                (code.into(), Logical::Char(ch.to_string()), text)
            }
        };
        for b in &bits {
            self.modifier_key(*b, true);
            let lead = self.rng.ms(40.0, 100.0);
            self.t += lead;
        }
        self.tap(&code, logical, text, Location::Standard);
        for b in bits.iter().rev() {
            let lag = self.rng.ms(30.0, 80.0);
            self.t += lag;
            self.modifier_key(*b, false);
        }
        Ok(())
    }
}

/// Named keys a chord may use: the `KeyCode` and the text winit gives on press.
fn named_key(k: &str) -> Option<(&'static str, Option<&'static str>)> {
    Some(match k {
        "Enter" => ("Enter", Some("\r")),
        "Tab" => ("Tab", Some("\t")),
        "Escape" => ("Escape", Some("\x1b")),
        "Backspace" => ("Backspace", Some("\x08")),
        "Space" => ("Space", Some(" ")),
        "Delete" => ("Delete", None),
        "Insert" => ("Insert", None),
        "Home" => ("Home", None),
        "End" => ("End", None),
        "PageUp" => ("PageUp", None),
        "PageDown" => ("PageDown", None),
        "ArrowLeft" => ("ArrowLeft", None),
        "ArrowRight" => ("ArrowRight", None),
        "ArrowUp" => ("ArrowUp", None),
        "ArrowDown" => ("ArrowDown", None),
        f if f.starts_with('F') && f[1..].parse::<u32>().is_ok_and(|n| (1..=12).contains(&n)) => {
            const F: [&str; 12] = ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"];
            (F[f[1..].parse::<usize>().ok()? - 1], None)
        }
        _ => return None,
    })
}

/// The US-layout key that types `c`, and whether Shift is held for it.
pub fn us_key(c: char) -> Option<(&'static str, bool)> {
    const LETTERS: [&str; 26] = ["KeyA", "KeyB", "KeyC", "KeyD", "KeyE", "KeyF", "KeyG", "KeyH", "KeyI", "KeyJ", "KeyK", "KeyL",
        "KeyM", "KeyN", "KeyO", "KeyP", "KeyQ", "KeyR", "KeyS", "KeyT", "KeyU", "KeyV", "KeyW", "KeyX", "KeyY", "KeyZ"];
    const DIGITS: [&str; 10] = ["Digit0", "Digit1", "Digit2", "Digit3", "Digit4", "Digit5", "Digit6", "Digit7", "Digit8", "Digit9"];
    if c.is_ascii_lowercase() { return Some((LETTERS[(c as u8 - b'a') as usize], false)); }
    if c.is_ascii_uppercase() { return Some((LETTERS[(c as u8 - b'A') as usize], true)); }
    if c.is_ascii_digit() { return Some((DIGITS[(c as u8 - b'0') as usize], false)); }
    const SHIFTED_DIGITS: &str = ")!@#$%^&*(";
    if let Some(i) = SHIFTED_DIGITS.find(c) { return Some((DIGITS[i], true)); }
    Some(match c {
        ' ' => ("Space", false),
        '-' => ("Minus", false), '_' => ("Minus", true),
        '=' => ("Equal", false), '+' => ("Equal", true),
        '[' => ("BracketLeft", false), '{' => ("BracketLeft", true),
        ']' => ("BracketRight", false), '}' => ("BracketRight", true),
        '\\' => ("Backslash", false), '|' => ("Backslash", true),
        ';' => ("Semicolon", false), ':' => ("Semicolon", true),
        '\'' => ("Quote", false), '"' => ("Quote", true),
        ',' => ("Comma", false), '<' => ("Comma", true),
        '.' => ("Period", false), '>' => ("Period", true),
        '/' => ("Slash", false), '?' => ("Slash", true),
        '`' => ("Backquote", false), '~' => ("Backquote", true),
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn wheel_holds_its_modifiers_around_the_notches() {
        let mut h = Human::new(3, (10.0, 10.0));
        h.wheel(0, 2, &Human::parse_mods("ctrl").unwrap());
        let kinds: Vec<String> = h.events.iter().map(|(_, e)| e.to_string().split(' ').next().unwrap_or("").to_string()).collect();
        let first_wheel = kinds.iter().position(|k| k == "wheel").unwrap();
        let mods_at: Vec<usize> = kinds.iter().enumerate().filter(|(_, k)| *k == "mods").map(|(i, _)| i).collect();
        assert_eq!(kinds.iter().filter(|k| *k == "wheel").count(), 2);
        assert_eq!(mods_at.len(), 2, "one change down, one up: {kinds:?}");
        assert!(mods_at[0] < first_wheel && first_wheel < mods_at[1], "{kinds:?}");
        assert!(h.events.windows(2).all(|w| w[0].0 <= w[1].0));
        assert!(Human::parse_mods("hyper").is_err());
    }

    #[test]
    fn same_seed_same_session() {
        let run = |seed| {
            let mut h = Human::new(seed, (0.0, 0.0));
            h.move_to(Rect { x0: 500.0, y0: 400.0, x1: 540.0, y1: 420.0 }, 1.0);
            h.double_click(Button::Left);
            h.type_text("#FF8800").unwrap();
            h.key("ctrl+A").unwrap();
            h.events
        };
        assert_eq!(run(7), run(7));
        assert_ne!(run(7), run(8));
        let ev = run(7);
        assert!(ev.windows(2).all(|w| w[0].0 <= w[1].0), "time order");
    }
}
