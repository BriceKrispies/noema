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
//! ```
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

    fn target(&self, t: &str) -> Result<Rect, String> {
        let id = t.strip_prefix("ui:").ok_or(format!("target {t} is not ui:ID"))?;
        self.widget(num(Some(id), "widget id")?)
    }

    /// Carry out one intent and deliver its events.
    pub fn intent(&mut self, line: &str) -> Result<(), String> {
        let (verb, rest) = line.split_once(' ').unwrap_or((line, ""));
        let mut it = rest.split_whitespace();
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
                let id: u32 = num(t.strip_prefix("canvas:"), "canvas id")?;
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
                let (r, cell) = if let Some(id) = t.strip_prefix("canvas:") {
                    let id: u32 = num(Some(id), "canvas id")?;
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


/// Run an intent script on a session that has run `begin_platform`.  An error names the line it stopped on.
pub fn run<P: Program>(s: &mut Session<P>, script: &str) -> Result<(), String> {
    let lines: Vec<(usize, &str)> = script.lines().enumerate().map(|(n, raw)| {
        let t = raw.trim();
        let line = if t.starts_with('#') { "" } else if t.starts_with("type ") { t } else { t.split_once(" #").map(|(a, _)| a.trim()).unwrap_or(t) };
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
