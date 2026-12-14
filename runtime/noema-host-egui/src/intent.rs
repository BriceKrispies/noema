//! Intent scripts: what a person means to do ("click ui:107", "type #FF8800", "stroke canvas:60000 3,4 20,4"),
//! carried out by the human-input model (`human`) against the application's own layout, and run through a headless
//! `Session` as platform events on the virtual 60 Hz clock.  The session's trace is an ordinary platform recording
//! that replays headless and windowed (docs/design/input-injection.md section 8.2).  Nothing here knows an
//! application: targets are widget ids and canvas pixels the frame on screen shows.
//!
//! ```text
//! # comment; blank lines are ignored; ` # ...` ends a line except on `type` lines
//! seed 42                      # the human's seed (before the first action; default 1)
//! click ui:107                 # move there along a human path, dwell, click (`click ui:107 right` for the right button,
//!                              # `click ui:34001 ctrl` with Ctrl held through the click)
//! double-click ui:21003
//! menu 1002                    # click the menu title holding entry 1002, then the entry
//! move ui:107                  # move without clicking
//! drag ui:300 ui:301           # press on one widget, drag to the other, release
//! stroke canvas:60000 3,4 20,4 20,20   # press on pixel (3,4) of canvas 60000, drag through the pixels, release
//! type #FF8800                 # the rest of the line, typed on a US layout
//! key ctrl+A                   # a key or chord (`key Enter`)
//! scroll ui:400 0 -3           # wheel notches over a widget
//! wheel canvas:60000 10,12 0 3 ctrl   # wheel notches over a canvas pixel with modifiers held (`wheel ui:ID DX DY [MODS]`)
//! wait 400                     # let 400 ms pass
//! click @layers/layer[label='Layer 2'] ctrl   # an addressed node (WG-6968): `@SELECTOR` wherever `ui:ID` is taken
//! stroke @canvas 3,4 20,4      # pixels of an addressed canvas (`wheel @canvas X,Y DX DY` likewise)
//! menu @file/recent/first      # performs the reach steps (open `file`, hover `recent`), then clicks
//! snapshot after-first         # settle, then write the view dump and every addressed canvas (`record --snapshots DIR`)
//! ```
//! A selector is resolved when its intent starts, against the frame on screen, and must match exactly one node
//! (`docs/design/ui-addressing.md` section 6); the pointer aims inside its hit area, never only at its centre.
//! The header of the recording (size, scale, warm-up frames) comes from the caller (`trace::Header`).

use crate::headless::{frame_us, Session};
use crate::host::Program;
use crate::human::{Human, Rect};
use crate::model::Node;
use crate::platform::{Button, PEvent};
use crate::trace::Input;

pub struct Runner<'a, P: Program> {
    pub s: &'a mut Session<P>,
    pub h: Human,
    /// events made by the human not yet delivered to a frame
    sent: usize,
}

fn num<T: std::str::FromStr>(s: Option<&str>, what: &str) -> Result<T, String> {
    s.ok_or(format!("missing {what}"))?.parse().map_err(|_| format!("bad {what}"))
}

impl<'a, P: Program> Runner<'a, P> {
    /// A runner on a session that has run `begin_platform`; the human's cursor starts at the left edge of the window,
    /// a little below the middle, outside it until the first move.
    pub fn new(s: &'a mut Session<P>, seed: u64) -> Self {
        let (_, h) = s.screen();
        let ppp = s.ppp() as f64;
        let mut human = Human::new(seed, (0.0, (h as f64 * 0.6 * ppp).round()));
        // the window has focus when the session starts, as a window a person just opened does
        human.events.push((0, PEvent::Focus(true)));
        Runner { s, h: human, sent: 0 }
    }

    /// Run frames until every event the human made is delivered and the clock has reached the human's time, then one
/// more frame, which shows the result.  Frame k
    /// (at `frame_us(k)`) holds the events with `frame_us(k-1) < t <= frame_us(k)`.
    pub fn sync(&mut self) -> Result<(), String> {
        loop {
            let k = self.s.frames_run();
            let t = frame_us(k);
            let mut inputs = vec![Input::At(t)];
            while self.sent < self.h.events.len() && self.h.events[self.sent].0 <= t {
                let (et, e) = self.h.events[self.sent].clone();
                inputs.push(Input::Platform(et, e));
                self.sent += 1;
            }
            self.s.frame(inputs).map_err(|e| e.to_string())?;
            if self.sent == self.h.events.len() && t >= self.h.t {
                // the program handled the last input in that frame; the next frame shows the result, and that is
                // what the person sees before acting again
                let k = self.s.frames_run();
                self.s.frame(vec![Input::At(frame_us(k))]).map_err(|e| e.to_string())?;
                self.h.t = self.h.t.max(frame_us(k));
                return Ok(());
            }
        }
    }

    /// A widget's rectangle in physical pixels, from the frame on screen now.
    fn widget(&self, id: u32) -> Result<Rect, String> {
        let r = self.s.layout.rects.get(&id).ok_or(format!("widget {id} is not on screen"))?;
        let p = self.s.ppp() as f64;
        Ok(Rect { x0: r.min.x as f64 * p, y0: r.min.y as f64 * p, x1: r.max.x as f64 * p, y1: r.max.y as f64 * p })
    }

    /// The centres of canvas pixels in physical pixels, and the size of one canvas pixel.
    fn canvas(&self, id: u32, pts: &[(u32, u32)]) -> Result<(Vec<(f64, f64)>, f64), String> {
        let view = self.s.current_view().map_err(|e| e.to_string())?;
        let c = crate::script::canvas_at(&view.nodes, id, self.s.layout.surfaces.as_ref()).ok_or(format!("canvas {id} is not on screen"))?;
        let p = self.s.ppp() as f64;
        let cell = c.pw / c.w as f64 * p;
        let centres = crate::script::canvas_points(self.s, id, pts)?;
        Ok((centres.into_iter().map(|(x, y)| (x as f64 * p, y as f64 * p)).collect(), cell))
    }

    fn target(&mut self, t: &str) -> Result<Rect, String> {
        if let Some(sel) = t.strip_prefix('@') { return self.addressed(sel).map(|(r, _)| r); }
        let id = t.strip_prefix("ui:").ok_or(format!("target {t} is not ui:ID or @SELECTOR"))?;
        self.widget(num(Some(id), "widget id")?)
    }

    /// Resolve a selector against the frame on screen, perform its reach steps as real input, and return the largest
    /// part of its hit area (physical pixels) and its routing id.
    fn addressed(&mut self, sel: &str) -> Result<(Rect, Option<u32>), String> {
        use crate::address::{ReachStep, Selector};
        let sel = Selector::parse(sel).map_err(|e| format!("selector {sel}: {e}"))?;
        let r = self.s.address_table()?.resolve(&sel).map_err(|e| e.to_string())?;
        for step in &r.reach {
            match step {
                ReachStep::Click(a) | ReachStep::Hover(a) => {
                    let (rr, _) = self.hit_of(a)?;
                    self.h.move_to(rr, 1.0);
                    if matches!(step, ReachStep::Click(_)) { self.h.click(Button::Left); }
                    self.sync()?;
                    // what opens is drawn in the next frame; a person waits to see it
                    self.h.wait_ms(120.0);
                    self.sync()?;
                }
                ReachStep::ScrollInto(a) => {
                    let (rr, _) = self.hit_of(a)?;
                    self.h.move_to(rr, 1.0);
                    let mut n = 0;
                    while !matches!(self.s.address_table()?.resolve(&sel), Ok(x) if !x.entry.state.has(crate::address::States::OFFSCREEN)) {
                        if n == 200 { return Err(format!("{}: unreachable after 200 wheel notches", sel.text)); }
                        self.h.scroll(0, -1);
                        self.sync()?;
                        n += 1;
                    }
                }
            }
        }
        self.hit_of(&r.entry.address)
    }

    /// The largest hit part of the node at a canonical address in the frame on screen, in physical pixels, and its id.
    fn hit_of(&self, address: &str) -> Result<(Rect, Option<u32>), String> {
        let t = self.s.address_table()?;
        let e = t.get(address).ok_or(format!("{address} is not in the frame on screen"))?;
        let a = e.hit_areas().into_iter().max_by(|a, b| (a.w * a.h).total_cmp(&(b.w * b.h)))
            .ok_or(format!("{address} has no hit area ({})", match &e.hit { crate::address::Hit::Covered(by) => format!("covered by {by}"), _ => "hidden".into() }))?;
        let p = self.s.ppp() as f64;
        let view = self.s.current_view().map_err(|e| e.to_string())?;
        let id = crate::address::places(&view).into_iter().find(|q| q.address == address).and_then(|q| q.id);
        Ok((Rect { x0: a.x as f64 * p, y0: a.y as f64 * p, x1: (a.x + a.w) as f64 * p, y1: (a.y + a.h) as f64 * p }, id))
    }

    /// The canvas id of a target: `canvas:ID`, or `@SELECTOR` of an addressed canvas.
    fn canvas_id(&mut self, t: &str) -> Result<u32, String> {
        match t.strip_prefix('@') {
            Some(sel) => self.addressed(sel)?.1.ok_or(format!("{t} is not a canvas")),
            None => num(t.strip_prefix("canvas:"), "canvas id"),
        }
    }

    /// Settle (no running job, no unanswered request; at most 10,000 frames), then write the view dump and every
    /// addressed canvas of the frame on screen to the snapshot directory (design 7.3).
    fn snapshot(&mut self, name: &str) -> Result<(), String> {
        let dir = self.s.snapshots.clone().ok_or("snapshot needs record --snapshots DIR")?;
        let mut n = 0;
        while self.s.address_table()?.header.busy > 0 {
            if n == 10_000 { return Err("snapshot.unsettled: still busy after 10000 frames".into()); }
            let k = self.s.frames_run();
            self.s.frame(vec![Input::At(frame_us(k))]).map_err(|e| e.to_string())?;
            self.h.t = self.h.t.max(frame_us(k));
            n += 1;
        }
        let t = self.s.address_table()?;
        std::fs::create_dir_all(&dir).map_err(|e| format!("snapshot: {e}"))?;
        std::fs::write(dir.join(format!("view-{name}.txt")), t.write_dump()).map_err(|e| format!("snapshot: {e}"))?;
        let view = self.s.current_view().map_err(|e| e.to_string())?;
        for p in crate::address::places(&view).into_iter().filter(|p| p.role == crate::address::Role::Canvas && !self.s.layout.withheld.contains(&p.address)) {
            let Some(id) = p.id else { continue };
            if let Some(c) = crate::script::canvas_at(&view.nodes, id, self.s.layout.surfaces.as_ref()) {
                let rgba: Vec<u8> = c.pixels.iter().flat_map(|px| px.to_le_bytes()).collect();
                let f = dir.join(format!("canvas-{name}-{}.png", crate::address::file_safe(&p.address)));
                std::fs::write(f, crate::png::encode_rgba(c.w, c.h, &rgba)).map_err(|e| format!("snapshot: {e}"))?;
            }
        }
        Ok(())
    }

    /// Carry out one intent and deliver its events.
    pub fn intent(&mut self, line: &str) -> Result<(), String> {
        let (verb, rest) = line.split_once(' ').unwrap_or((line, ""));
        let words = words(rest)?;
        let mut it = words.iter().map(String::as_str);
        match verb {
            "click" | "double-click" => {
                let r = self.target(it.next().ok_or("click needs a target")?)?;
                // `click ui:ID [left|right|middle] [MODS]`, MODS a chord prefix such as `ctrl` or `shift` held through the click
                let (mut b, mut mods) = (Button::Left, Vec::new());
                for w in it.by_ref() {
                    match w {
                        "left" => b = Button::Left,
                        "right" => b = Button::Right,
                        "middle" => b = Button::Middle,
                        m => mods = Human::parse_mods(m).map_err(|e| format!("{e} (a click takes a button and a chord prefix)"))?,
                    }
                }
                self.h.move_to(r, 1.0);
                if verb == "click" { self.h.click_with(b, &mods) } else if mods.is_empty() { self.h.double_click(b) } else {
                    return Err("double-click takes no modifiers".into());
                }
            }
            "move" => {
                let r = self.target(it.next().ok_or("move needs a target")?)?;
                self.h.move_to(r, 1.0);
            }
            "menu" if rest.trim_start().starts_with('@') => {
                let r = self.target(it.next().ok_or("menu needs an entry")?)?;
                self.h.move_to(r, 1.0);
                self.h.click(Button::Left);
            }
            "snapshot" => return self.snapshot(it.next().ok_or("snapshot needs a name")?),
            "menu" => {
                let id: u32 = num(it.next(), "entry id")?;
                let view = self.s.current_view().map_err(|e| e.to_string())?;
                let title = view.nodes.iter().find_map(|n| match n {
                    Node::MenuBar(_, menus) => menus.iter().position(|m| crate::script::find_entry(&m.items, id)),
                    _ => None,
                }).ok_or(format!("no menu holds entry {id}"))?;
                let r = self.widget(crate::ui::MENU_TITLE_BASE + title as u32)?;
                self.h.move_to(r, 1.0);
                self.h.click(Button::Left);
                self.sync()?;
                // the menu opens in the next frame; a person waits to see it
                self.h.wait_ms(120.0);
                self.sync()?;
                let r = self.widget(id)?;
                self.h.move_to(r, 1.0);
                self.h.click(Button::Left);
            }
            "drag" => {
                let a = self.target(it.next().ok_or("drag needs two targets")?)?;
                let b = self.target(it.next().ok_or("drag needs two targets")?)?;
                self.h.move_to(a, 1.0);
                let to = self.h.aim(b);
                self.h.drag_through(&[(to, (b.x1 - b.x0).min(b.y1 - b.y0))]);
            }
            "stroke" => {
                let t = it.next().ok_or("stroke needs a canvas")?;
                let id = self.canvas_id(t)?;
                let pixels: Vec<(u32, u32)> = it.map(|p| {
                    let (x, y) = p.split_once(',').ok_or(format!("bad pixel {p}"))?;
                    Ok((num(Some(x), "x")?, num(Some(y), "y")?))
                }).collect::<Result<_, String>>()?;
                if pixels.is_empty() { return Err("stroke needs pixels".into()); }
                let (pts, cell) = self.canvas(id, &pixels)?;
                self.h.move_to_point(pts[0], cell, 1.0);
                let rest: Vec<((f64, f64), f64)> = pts[1..].iter().map(|p| (*p, cell)).collect();
                self.h.drag_through(&rest);
            }
            "type" => self.h.type_text(rest)?,
            "key" => self.h.key(it.next().ok_or("key needs a name")?)?,
            "scroll" => {
                let r = self.target(it.next().ok_or("scroll needs a target")?)?;
                let (dx, dy): (i32, i32) = (num(it.next(), "dx")?, num(it.next(), "dy")?);
                self.h.move_to(r, 1.0);
                let dwell = self.h.rng.ms(80.0, 200.0);
                self.h.t += dwell;
                self.h.scroll(dx, dy);
            }
            "wheel" => {
                // wheel ui:ID DX DY [MODS]   or   wheel canvas:ID X,Y DX DY [MODS]
                let t = it.next().ok_or("wheel needs a target")?;
                let canvas = t.starts_with("canvas:") || (t.starts_with('@') && it.clone().next().is_some_and(|w| w.contains(',')));
                let (r, cell) = if canvas {
                    let id = self.canvas_id(t)?;
                    let p = it.next().ok_or("wheel over a canvas needs a pixel X,Y")?;
                    let (x, y) = p.split_once(',').ok_or(format!("bad pixel {p}"))?;
                    let (pts, cell) = self.canvas(id, &[(num(Some(x), "x")?, num(Some(y), "y")?)])?;
                    (pts[0], cell)
                } else {
                    let r = self.target(t)?;
                    (r.center(), (r.x1 - r.x0).min(r.y1 - r.y0))
                };
                let (dx, dy): (i32, i32) = (num(it.next(), "dx")?, num(it.next(), "dy")?);
                let mods = match it.next() { Some(m) => Human::parse_mods(m)?, None => Vec::new() };
                self.h.move_to_point(r, cell, 1.0);
                let dwell = self.h.rng.ms(80.0, 200.0);
                self.h.t += dwell;
                self.h.wheel(dx, dy, &mods);
            }
            "wait" => self.h.wait_ms(num(it.next(), "ms")?),
            v => return Err(format!("unknown intent {v}")),
        }
        self.sync()
    }
}


/// The words of an intent's arguments: split on spaces, except inside a quoted key or match (`'a b'`, `''` a quote).
fn words(s: &str) -> Result<Vec<String>, String> {
    let (mut out, mut cur, mut quoted) = (Vec::new(), String::new(), false);
    for c in s.chars() {
        match c {
            '\'' => { quoted = !quoted; cur.push(c); }
            c if c.is_whitespace() && !quoted => if !cur.is_empty() { out.push(std::mem::take(&mut cur)); },
            c => cur.push(c),
        }
    }
    if quoted { return Err("an unclosed quote".into()); }
    if !cur.is_empty() { out.push(cur); }
    Ok(out)
}

/// A line without its ` # ...` comment: the first ` #` outside quotes (a selector's key `#'a #b'` keeps its own).
fn strip_comment(t: &str) -> &str {
    let mut quoted = false;
    let b = t.as_bytes();
    for (i, c) in t.char_indices() {
        if c == '\'' { quoted = !quoted; }
        if !quoted && c == ' ' && b.get(i + 1) == Some(&b'#') { return t[..i].trim(); }
    }
    t
}

/// Run an intent script on a session that has run `begin_platform`.  An error names the line it stopped on.
pub fn run<P: Program>(s: &mut Session<P>, script: &str) -> Result<(), String> {
    let lines: Vec<(usize, &str)> = script.lines().enumerate().map(|(n, raw)| {
        let t = raw.trim();
        let line = if t.starts_with('#') { "" } else if t.starts_with("type ") { t } else { strip_comment(t) };
        (n + 1, line)
    }).filter(|(_, l)| !l.is_empty()).collect();
    let mut seed = 1;
    let mut start = 0;
    if let Some((n, l)) = lines.first() {
        if let Some(v) = l.strip_prefix("seed ") {
            seed = v.trim().parse().map_err(|_| format!("script line {n}: bad seed"))?;
            start = 1;
        }
    }
    let mut r = Runner::new(s, seed);
    r.sync().map_err(|e| format!("script start: {e}"))?;
    for (n, line) in &lines[start..] {
        r.intent(line).map_err(|e| format!("script line {n}: {e} ({line})"))?;
    }
    // a person lets go of the mouse: the last frames show the result
    r.h.wait_ms(200.0);
    r.sync()
}
