//! Input scripts: a person's (or an agent's) use of any application, written as one action per line by widget id,
//! run through real egui frames by a headless `Session`.  The script names only ids and values the application's
//! own frame shows (`std.ui` node ids, menu entry ids, canvas pixels); the host turns each action into pointer, key
//! and text input, so the recorded trace is ordinary input and replays like any other.  Nothing here knows an
//! application.
//!
//! ```text
//! # a comment line; blank lines are ignored; ` # ...` ends a line, except on `text` lines
//! screen 1920 1080          # the drawing area in points (do this first: ids are aimed at their drawn rectangles)
//! menu 1002                 # pick menu entry 1002: open the menu that holds it, click the entry
//! click 20000               # click the button (or any widget) with id 20000
//! text 50000 My sprite      # click field 50000, select all (Ctrl+A), type the rest of the line
//! number 50010 16           # click number field 50010, select all, type 16, press Enter
//! canvas 60000 3 4          # click canvas 60000 at its pixel (3, 4)
//! stroke 60000 0 0 7 0 7 7  # press on canvas 60000 at the first pixel, move through each following pixel, release at the last
//! hold 101                  # move onto widget 101 and press the primary button, without releasing
//! hover 101                 # move onto widget 101 and press nothing (hover fills, tooltips)
//! release                   # release the primary button where the pointer is
//! key Enter                 # press and release a key (egui names); modifiers before it: key ctrl shift S
//! wait 500                  # let 500 ms of program time pass (empty frames)
//! expect selected 107       # check the frame: widget 107 is a button (Button, IconButton or GlyphButton) that is selected;
//!                           # also `unselected`, `enabled` and `disabled`; a failed check stops the script with its line
//! expect layout            # check the frame's layout, whatever the application: an undersized Button, Number or Field
//!                           # (below Style.interact_size), two nodes that take space sharing area, a control outside its
//!                           # Clip or the window, a line or stroke outside its Group, Region, Clip or the surface it is
//!                           # drawn on (WG-6995); each finding names the node, and any finding stops the script (WG-6861)
//! frames 3                  # run 3 empty frames
//! ```
//! A line that names a widget the current frame does not show stops the script with its line number.

use crate::headless::Session;
use crate::host::Program;
use crate::model::{MenuItem, Node};
use crate::trace::Input;

pub(crate) fn find_entry(items: &[MenuItem], id: u32) -> bool {
    items.iter().any(|it| match it {
        MenuItem::Entry { id: e, .. } => *e == id,
        MenuItem::Separator => false,
        MenuItem::Sub { items, .. } => find_entry(items, id),
    })
}

/// Where a frame shows the pixels of its canvas or surface node `id` (WG-6874): the top left and the size in points
/// of the whole image (a surface may be larger than its node, or panned), its size in pixels and its pixels.
pub struct CanvasAt { pub x: f64, pub y: f64, pub pw: f64, pub ph: f64, pub w: u32, pub h: u32, pub pixels: Vec<u32> }

/// The canvas or surface node `id` of a frame, searched through clips (a surface's pixels are the host's, `surfaces`).
pub fn canvas_at(ns: &[Node], id: u32, surfaces: Option<&crate::command::Surfaces>) -> Option<CanvasAt> {
    ns.iter().find_map(|n| match n {
        Node::Canvas { id: c, rect, w, h, pixels, .. } if *c == id => Some(CanvasAt {
            x: rect.x as f64, y: rect.y as f64, pw: rect.w as f64, ph: rect.h as f64, w: *w, h: *h, pixels: pixels.clone() }),
        Node::Surface { id: c, rect, view, .. } if *c == id => {
            let st = surfaces?.borrow();
            let s = st.map.get(&view.surface)?;
            let (ox, oy, scale) = crate::ui::surface_geometry(*rect, view, s.w, s.h);
            Some(CanvasAt { x: ox, y: oy, pw: s.w as f64 * scale, ph: s.h as f64 * scale, w: s.w, h: s.h, pixels: s.px.clone() })
        }
        other => canvas_at(crate::address::children(other), id, surfaces),
    })
}


/// The `(enabled, selected)` state of the button `id` of a frame, searched through clips.
fn button_state(ns: &[Node], id: u32) -> Option<(bool, bool)> {
    ns.iter().find_map(|n| match n {
        Node::Button { id: b, enabled, selected, .. } | Node::IconButton { id: b, enabled, selected, .. }
        | Node::GlyphButton { id: b, enabled, selected, .. } | Node::FaceButton { id: b, enabled, selected, .. }
        | Node::CellButton { id: b, enabled, selected, .. }
        | Node::Tab { id: b, enabled, selected, .. } if *b == id => Some((*enabled, *selected)),
        Node::TabStrip { tabs, selected, .. } if tabs.iter().any(|t| t.id == id) =>
            tabs.iter().position(|t| t.id == id).map(|i| (tabs[i].enabled, i as u32 == *selected)),
        Node::Clip(_, children) | Node::Region { children, .. } | Node::Group { children, .. } | Node::Scoped { children, .. } => button_state(children, id),
        _ => None,
    })
}

fn num<T: std::str::FromStr>(s: Option<&str>, what: &str) -> Result<T, String> {
    s.ok_or(format!("missing {what}"))?.parse().map_err(|_| format!("bad {what}"))
}

/// One frame with a key pressed and one with it released.
fn key<P: Program>(s: &mut Session<P>, name: &str, mods: u8) -> Result<(), String> {
    if egui::Key::from_name(name).is_none() { return Err(format!("unknown key {name}")); }
    s.frame(vec![Input::Key(name.into(), true, mods)]).map_err(|e| e.to_string())?;
    s.frame(vec![Input::Key(name.into(), false, mods)]).map_err(|e| e.to_string())?;
    Ok(())
}

fn click<P: Program>(s: &mut Session<P>, id: u32) -> Result<(), String> {
    if s.click(id).map_err(|e| e.to_string())? { Ok(()) } else { Err(format!("widget {id} is not on screen")) }
}

/// The centres of pixels `pts` of canvas `id` in points, all from the frame the program shows now (one view for the
/// whole action: a stroke's points are aimed before its first frame, as a person aims at what is on screen).
/// The final frame as a node tree, one line per node, depth by two spaces: `KIND ID X Y W H FLAGS TEXT` (`-` for no id;
/// FLAGS are `e` enabled and `s` selected, `-` for none; TEXT is escaped).  The evidence of an end-to-end `view` check
/// (`noema-app record --view-dump FILE`, which adds a last line `pointer X Y`, the pointer in points); it holds nothing the program did not draw.
pub fn dump_view(nodes: &[crate::model::Node]) -> String {
    use crate::model::Node;
    // `icon` is the picture's name (`-` for none); `group` the labels of the enclosing `Group`s and `Region`s joined by `/`
    // (`-` for none).  Both follow the text after a real tab, so a reader of the first columns is unaffected (WG-6898).
    fn line(out: &mut String, d: usize, group: &str, kind: &str, id: Option<u32>, r: crate::model::Rect, flags: &str, text: &str, icon: &str) {
        out.push_str(&format!("{}{kind} {} {} {} {} {} {} {}\t{icon}\t{}\n", "  ".repeat(d), id.map(|i| i.to_string()).unwrap_or("-".into()),
            r.x, r.y, r.w, r.h, if flags.is_empty() { "-" } else { flags }, text.escape_default(), if group.is_empty() { "-" } else { group }));
    }
    fn go(out: &mut String, d: usize, group: &str, ns: &[Node]) {
        let fl = |e: bool, s: bool| format!("{}{}", if e { "e" } else { "" }, if s { "s" } else { "" });
        let join = |g: &str, l: &str| if g.is_empty() { l.to_string() } else { format!("{g}/{l}") };
        let ln = |out: &mut String, kind: &str, id: Option<u32>, r: crate::model::Rect, flags: &str, text: &str, icon: &str| line(out, d, group, kind, id, r, flags, text, icon);
        for n in ns {
            match n {
                Node::Fill(r, _) => ln(out, "fill", None, *r, "", "", "-"),
                Node::Border(r, ..) => ln(out, "border", None, *r, "", "", "-"),
                Node::Line { x0, y0, x1, y1, .. } => ln(out, "line", None, crate::model::Rect { x: *x0, y: *y0, w: x1 - x0, h: y1 - y0 }, "", "", "-"),
                Node::Text { rect, text, .. } => ln(out, "text", None, *rect, "", text.text.as_str(), "-"),
                Node::Button { id, rect, label, text, enabled, selected, .. } => ln(out, "button", Some(*id), *rect, &fl(*enabled, *selected), &format!("{}\t{}", label.as_str(), text.text), "-"),
                Node::Field { id, rect, label, value, .. } => ln(out, "field", Some(*id), *rect, "", &format!("{}\t{value}", label.as_str()), "-"),
                Node::Number { id, rect, label, value, .. } => ln(out, "number", Some(*id), *rect, "", &format!("{}\t{value}", label.as_str()), "-"),
                Node::Canvas { id, rect, label, w, h, .. } => ln(out, "canvas", Some(*id), *rect, "", &format!("{}\t{w}x{h}", label.as_str()), "-"),
                Node::Clip(r, kids) => { ln(out, "clip", None, *r, "", "", "-"); go(out, d + 1, group, kids); }
                Node::MenuBar(r, menus) => ln(out, "menubar", None, *r, "", &menus.iter().map(|m| m.title.as_str()).collect::<Vec<_>>().join("\t"), "-"),
                Node::Icon(r, ..) => ln(out, "icon", None, *r, "", "", "-"),
                Node::IconButton { id, rect, label, enabled, selected, .. } => ln(out, "icon_button", Some(*id), *rect, &fl(*enabled, *selected), label.as_str(), "-"),
                Node::GlyphIcon(r, ..) => ln(out, "glyph_icon", None, *r, "", "", "-"),
                Node::GlyphButton { id, rect, label, enabled, selected, .. } => ln(out, "glyph_button", Some(*id), *rect, &fl(*enabled, *selected), label.as_str(), "-"),
                Node::Hint { rect, label, .. } => ln(out, "hint", None, *rect, "", label.as_str(), "-"),
                Node::Panel { rect, .. } => ln(out, "panel", None, *rect, "", "", "-"),
                Node::FaceButton { id, rect, label, face, enabled, selected, .. } => ln(out, "face_button", Some(*id), *rect, &fl(*enabled, *selected),
                    &format!("{}\t{}", label.as_str(), if face.show_text { face.text.text.as_str() } else { "" }), face.pic.name()),
                Node::CellButton { id, rect, label, face, enabled, selected, .. } => ln(out, "cell_button", Some(*id), *rect, &fl(*enabled, *selected),
                    &format!("{}\t{}", label.as_str(), if face.show_text { face.text.text.as_str() } else { "" }), face.pic.name()),
                Node::Tab { id, rect, label, face, selected, enabled, .. } => ln(out, "tab", Some(*id), *rect, &fl(*enabled, *selected),
                    &format!("{}\t{}", label.as_str(), if face.show_text { face.text.text.as_str() } else { "" }), face.pic.name()),
                Node::TabStrip { rect, label, tabs, selected, .. } => {
                    ln(out, "tab_strip", None, *rect, "", label.as_str(), "-");
                    for (i, t) in tabs.iter().enumerate() {
                        ln(out, "tab", Some(t.id), *rect, &fl(t.enabled, i as u32 == *selected),
                            &format!("{}\t{}", t.label.as_str(), if t.face.show_text { t.face.text.text.as_str() } else { "" }), t.face.pic.name());
                    }
                }
                Node::Dropdown { id, rect, label, face, options, selected, enabled, .. } => ln(out, "dropdown", Some(*id), *rect, &fl(*enabled, false),
                    &format!("{}\t{}\t{}\t{selected}", label.as_str(), if face.show_text { face.text.text.as_str() } else { "" },
                        options.iter().map(|o| format!("{}={}", o.label.as_str(), o.face.pic.name())).collect::<Vec<_>>().join("|")), face.pic.name()),
                Node::Checkbox { id, rect, label, checked, text, enabled, .. } => ln(out, "checkbox", Some(*id), *rect,
                    &format!("{}{}", if *enabled { "e" } else { "" }, if *checked { "c" } else { "" }), &format!("{}\t{}", label.as_str(), text.text), "-"),
                Node::Spin { id, rect, label, value, min, max, enabled, .. } => ln(out, "spin", Some(*id), *rect, &fl(*enabled, false),
                    &format!("{}\t{value} {min} {max}", label.as_str()), "-"),
                Node::Slider { id, rect, label, value, min, max, enabled, .. } => ln(out, "slider", Some(*id), *rect, &fl(*enabled, false),
                    &format!("{}\t{value} {min} {max}", label.as_str()), "-"),
                Node::Image { rect, label, surface, .. } => ln(out, "image", None, *rect, "", &format!("{}\t{surface}", label.as_str()), "-"),
                Node::Region { id, rect, label, selected, enabled, children, .. } => {
                    ln(out, "region", Some(*id), *rect, &fl(*enabled, *selected), label.as_str(), "-");
                    go(out, d + 1, &join(group, label.as_str()), children);
                }
                Node::Group { rect, label, children } | Node::Scoped { rect, label, children, .. } => {
                    ln(out, "group", None, *rect, "", label.as_str(), "-");
                    go(out, d + 1, &join(group, label.as_str()), children);
                }
                Node::NamedText { rect, text, .. } => ln(out, "text", None, *rect, "", &text.text, "-"),
                Node::Surface { id, rect, label, view, .. } => ln(out, "surface", Some(*id), *rect, "", &format!("{}\t{}", label.as_str(), view.surface), "-"),
            }
        }
    }
    let mut out = String::new();
    go(&mut out, 0, "", nodes);
    out
}

pub(crate) fn canvas_points<P: Program>(s: &Session<P>, id: u32, pts: &[(u32, u32)]) -> Result<Vec<(f32, f32)>, String> {
    let view = s.current_view().map_err(|e| e.to_string())?;
    let c = canvas_at(&view.nodes, id, s.layout.surfaces.as_ref()).ok_or(format!("canvas {id} is not on screen"))?;
    pts.iter().map(|&(x, y)| {
        if x >= c.w || y >= c.h { return Err(format!("pixel ({x}, {y}) is outside canvas {id} of {} x {}", c.w, c.h)); }
        Ok(((c.x + (x as f64 + 0.5) * c.pw / c.w as f64) as f32, (c.y + (y as f64 + 0.5) * c.ph / c.h as f64) as f32))
    }).collect()
}

fn action<P: Program>(s: &mut Session<P>, line: &str) -> Result<(), String> {
    let (verb, rest) = line.split_once(' ').unwrap_or((line, ""));
    let mut it = rest.split_whitespace();
    let frame = |s: &mut Session<P>, i: Vec<Input>| s.frame(i).map(|_| ()).map_err(|e| e.to_string());
    match verb {
        "screen" => {
            let (w, h): (f32, f32) = (num(it.next(), "width")?, num(it.next(), "height")?);
            frame(s, vec![Input::Screen(w, h)])?;
            frame(s, vec![])
        }
        "click" => click(s, num(it.next(), "id")?),
        "menu" => {
            let id: u32 = num(it.next(), "entry id")?;
            let view = s.current_view().map_err(|e| e.to_string())?;
            let title = view.nodes.iter().find_map(|n| match n {
                Node::MenuBar(_, menus) => menus.iter().position(|m| find_entry(&m.items, id)),
                _ => None,
            }).ok_or(format!("no menu holds entry {id}"))?;
            click(s, crate::ui::MENU_TITLE_BASE + title as u32)?;
            frame(s, vec![])?;
            click(s, id)
        }
        "text" => {
            let (id, text) = rest.split_once(' ').unwrap_or((rest, ""));
            click(s, num(Some(id), "id")?)?;
            key(s, "A", 1)?;
            frame(s, vec![Input::Text(text.to_string())])?;
            frame(s, vec![])
        }
        "number" => {
            let id: u32 = num(it.next(), "id")?;
            let v: i64 = num(it.next(), "value")?;
            click(s, id)?;
            key(s, "A", 1)?;
            frame(s, vec![Input::Text(v.to_string())])?;
            key(s, "Enter", 0)?;
            frame(s, vec![])
        }
        "canvas" => {
            let id: u32 = num(it.next(), "id")?;
            let (x, y) = canvas_points(s, id, &[(num(it.next(), "x")?, num(it.next(), "y")?)])?[0];
            frame(s, vec![Input::Move(x, y)])?;
            frame(s, vec![Input::Down(x, y)])?;
            frame(s, vec![Input::Up(x, y)])?;
            frame(s, vec![])
        }
        "stroke" => {
            let id: u32 = num(it.next(), "id")?;
            let coords: Vec<u32> = it.map(|v| v.parse().map_err(|_| format!("bad pixel {v}"))).collect::<Result<_, _>>()?;
            if coords.len() < 2 || coords.len() % 2 != 0 { return Err("stroke needs pixel pairs".into()); }
            let pixels: Vec<(u32, u32)> = coords.chunks(2).map(|p| (p[0], p[1])).collect();
            let pts = canvas_points(s, id, &pixels)?;
            let (x0, y0) = pts[0];
            frame(s, vec![Input::Move(x0, y0)])?;
            frame(s, vec![Input::Down(x0, y0)])?;
            for (x, y) in &pts[1..] { frame(s, vec![Input::Move(*x, *y)])?; }
            let (xl, yl) = *pts.last().unwrap();
            frame(s, vec![Input::Up(xl, yl)])?;
            frame(s, vec![])
        }
        "hold" => {
            let id: u32 = num(it.next(), "id")?;
            let (x, y) = s.center(id).ok_or(format!("widget {id} is not on screen"))?;
            frame(s, vec![Input::Move(x, y)])?;
            frame(s, vec![Input::Down(x, y)])
        }
        "hover" => {
            let id: u32 = num(it.next(), "id")?;
            let (x, y) = s.center(id).ok_or(format!("widget {id} is not on screen"))?;
            frame(s, vec![Input::Move(x, y)])?;
            frame(s, vec![])
        }
        "release" => {
            let (x, y) = s.pointer().ok_or("release with no pointer position")?;
            frame(s, vec![Input::Up(x, y)])?;
            frame(s, vec![])
        }
        "key" => {
            let mut mods = 0u8;
            let mut name = None;
            for w in it {
                match w { "ctrl" => mods |= 1, "shift" => mods |= 2, "alt" => mods |= 4, k => name = Some(k) }
            }
            key(s, name.ok_or("key needs a name")?, mods)
        }
        "wait" => {
            let ms: u64 = num(it.next(), "ms")?;
            let until = s.now() + ms;
            s.wait_until(until).map_err(|e| e.to_string())
        }
        "expect" => {
            let what = it.next().ok_or("expect needs selected, unselected, enabled, disabled or layout")?;
            if what == "layout" {
                let view = s.current_view().map_err(|e| e.to_string())?;
                let mut found = crate::layoutcheck::check(&view, s.screen());
                found.extend(s.text_findings(&view));
                if found.is_empty() { return Ok(()); }
                let (w, h) = s.screen();
                return Err(format!("the frame at {w}x{h} has {} layout findings:\n  {}", found.len(),
                    found.iter().map(|f| f.to_string()).collect::<Vec<_>>().join("\n  ")));
            }
            let id: u32 = num(it.next(), "id")?;
            let view = s.current_view().map_err(|e| e.to_string())?;
            let (enabled, selected) = button_state(&view.nodes, id).ok_or(format!("widget {id} is not a button on screen"))?;
            let holds = match what {
                "selected" => selected, "unselected" => !selected, "enabled" => enabled, "disabled" => !enabled,
                w => return Err(format!("unknown expectation {w}")),
            };
            if holds { Ok(()) } else {
                Err(format!("expected button {id} to be {what}, but it is {} and {}",
                            if enabled { "enabled" } else { "disabled" }, if selected { "selected" } else { "unselected" }))
            }
        }
        "frames" => {
            for _ in 0..num::<u32>(it.next(), "count")? { frame(s, vec![])?; }
            Ok(())
        }
        v => Err(format!("unknown action {v}")),
    }
}

/// Run a script; an error names the line it stopped on.
pub fn run<P: Program>(s: &mut Session<P>, script: &str) -> Result<(), String> {
    for (n, raw) in script.lines().enumerate() {
        // a comment is a line starting with `#`, or ` #` and what follows on a line that is not `text` (whose text may hold `#`)
        let t = raw.trim();
        let line = if t.starts_with('#') { "" } else if t.starts_with("text ") { t } else { t.split_once(" #").map(|(a, _)| a.trim()).unwrap_or(t) };
        if line.is_empty() { continue; }
        action(s, line).map_err(|e| format!("script line {}: {e} ({line})", n + 1))?;
    }
    Ok(())
}
