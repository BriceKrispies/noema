//! The layout conformance of a `std.ui.Frame` (WG-6861): what a host can say about a frame without knowing the
//! application.  A frame is fully positioned by its program, so a node that cannot be drawn where it was put is a
//! defect of the program, never something the host quietly repairs.  Three findings, each naming the node by kind, id
//! and label:
//!
//! * **undersized**: a `Button`, `Number` or `Field` smaller than the minimum control size, `Style.interact_size`.
//!   The host draws the node in its own rectangle (it does not grow it to the minimum) and reports it.
//! * **overlap**: two nodes that take space (a control, a canvas, a surface or a text) share area.
//! * **overflow**: a control, canvas or text reaches outside the `Clip` it is in, or outside the window.
//!
//! Decoration (`Fill`, `Border`, `Line`, `Icon`, `GlyphIcon`) and `Hint` regions are not compared: they are meant to
//! lie under or over the nodes that take space.

use crate::model::{Frame, Node, Rect};

/// One finding: the kind of defect and the sentence that names the node.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Finding { pub kind: Kind, pub text: String }

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Kind { Undersized, Overlap, Overflow }

impl Kind {
    pub fn name(self) -> &'static str {
        match self { Kind::Undersized => "undersized", Kind::Overlap => "overlap", Kind::Overflow => "overflow" }
    }
}

impl std::fmt::Display for Finding {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result { write!(f, "{}: {}", self.kind.name(), self.text) }
}

/// What a node is called in a finding: `Button 200 "Pencil"`.
pub fn name_of(n: &Node) -> String {
    let q = |k: &str, id: u32, l: &str| format!("{k} {id} \"{l}\"");
    match n {
        Node::Button { id, label, .. } => q("Button", *id, label.as_str()),
        Node::IconButton { id, label, .. } => q("IconButton", *id, label.as_str()),
        Node::GlyphButton { id, label, .. } => q("GlyphButton", *id, label.as_str()),
        Node::Number { id, label, .. } => q("Number", *id, label.as_str()),
        Node::Field { id, label, .. } => q("Field", *id, label.as_str()),
        Node::Canvas { id, label, .. } => q("Canvas", *id, label.as_str()),
        Node::Surface { id, label, .. } => q("Surface", *id, label.as_str()),
        Node::Text { text, .. } => format!("Text \"{}\"", text.text.chars().take(40).collect::<String>()),
        _ => "node".into(),
    }
}

fn rect_text(r: Rect) -> String { format!("{}x{} at ({}, {})", r.w, r.h, r.x, r.y) }

/// The rectangle of a node that takes space, `None` for decoration and hints.
fn space_rect(n: &Node) -> Option<Rect> {
    match n {
        Node::Button { rect, .. } | Node::IconButton { rect, .. } | Node::GlyphButton { rect, .. } | Node::Number { rect, .. }
        | Node::Field { rect, .. } | Node::Canvas { rect, .. } | Node::Surface { rect, .. }
        | Node::Text { rect, .. } => Some(*rect),
        _ => None,
    }
}

fn overlap(a: Rect, b: Rect) -> bool {
    a.w > 0 && a.h > 0 && b.w > 0 && b.h > 0
        && a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
}

fn inside(inner: Rect, outer: Rect) -> bool {
    inner.x >= outer.x && inner.y >= outer.y && inner.x + inner.w <= outer.x + outer.w && inner.y + inner.h <= outer.y + outer.h
}

/// The minimum control size finding of one node, if it has one: only the nodes the host draws as a text-bearing
/// widget (`Button`, `Number`, `Field`) have a minimum; an icon or glyph button and a canvas are exactly their rectangle.
pub fn undersized(n: &Node, min: (f64, f64)) -> Option<Finding> {
    let r = match n {
        Node::Button { rect, .. } | Node::Number { rect, .. } | Node::Field { rect, .. } => *rect,
        _ => return None,
    };
    if (r.w as f64) >= min.0 && (r.h as f64) >= min.1 { return None; }
    Some(Finding { kind: Kind::Undersized, text: format!(
        "{} is {}, below the minimum control size {}x{} (Style.interact_size)", name_of(n), rect_text(r), min.0, min.1) })
}

struct Item<'a> { node: &'a Node, rect: Rect, clip: Option<Rect> }

fn collect<'a>(ns: &'a [Node], clip: Option<Rect>, out: &mut Vec<Item<'a>>) {
    for n in ns {
        match n {
            Node::Clip(r, children) => {
                let eff = match clip {
                    Some(c) => {
                        let (x0, y0) = (r.x.max(c.x), r.y.max(c.y));
                        let (x1, y1) = ((r.x + r.w).min(c.x + c.w), (r.y + r.h).min(c.y + c.h));
                        Rect { x: x0, y: y0, w: (x1 - x0).max(0), h: (y1 - y0).max(0) }
                    }
                    None => *r,
                };
                collect(children, Some(eff), out);
            }
            other => if let Some(rect) = space_rect(other) { out.push(Item { node: other, rect, clip }); },
        }
    }
}

/// Every finding of a frame drawn in a window of `screen` points, in a stable order.
pub fn check(frame: &Frame, screen: (f32, f32)) -> Vec<Finding> {
    let min = (frame.style.interact_size_x, frame.style.interact_size_y);
    let window = Rect { x: 0, y: 0, w: screen.0 as i32, h: screen.1 as i32 };
    let mut items = Vec::new();
    collect(&frame.nodes, None, &mut items);
    let mut out = Vec::new();
    for it in &items {
        if let Some(f) = undersized(it.node, min) { out.push(f); }
        let bound = it.clip.unwrap_or(window);
        if !inside(it.rect, bound) {
            let what = if it.clip.is_some() { "its clip" } else { "the window" };
            out.push(Finding { kind: Kind::Overflow, text: format!("{} is {}, outside {} {}", name_of(it.node), rect_text(it.rect), what, rect_text(bound)) });
        }
    }
    for (i, a) in items.iter().enumerate() {
        for b in &items[i + 1..] {
            if overlap(a.rect, b.rect) {
                out.push(Finding { kind: Kind::Overlap, text: format!("{} ({}) and {} ({}) share area",
                    name_of(a.node), rect_text(a.rect), name_of(b.node), rect_text(b.rect)) });
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{Label, Tip};

    fn button(id: u32, x: i32, y: i32, w: i32, h: i32) -> Node {
        Node::Button { id, rect: Rect { x, y, w, h }, label: Label::new(&format!("B{id}"), "l").unwrap(),
            text: crate::model::Text { text: "t".into(), size: 12.0, font: crate::model::Font::Proportional,
                color: crate::model::Color { r: 0, g: 0, b: 0, a: 255 } },
            enabled: true, selected: false, tip: Tip::default() }
    }

    #[test]
    fn undersized_names_the_node_and_the_minimum() {
        let f = undersized(&button(7, 0, 0, 80, 20), (24.0, 24.0)).unwrap();
        assert_eq!(f.kind, Kind::Undersized);
        assert!(f.text.contains("Button 7 \"B7\"") && f.text.contains("80x20") && f.text.contains("24x24"), "{}", f.text);
        assert!(undersized(&button(7, 0, 0, 80, 24), (24.0, 24.0)).is_none());
    }

    fn frame(nodes: Vec<Node>) -> Frame {
        let k = |v: u8| crate::model::Color { r: v, g: v, b: v, a: 255 };
        Frame { style: crate::ui::tests::style(), background: k(0), nodes, title: String::new() }
    }

    #[test]
    fn overlap_and_overflow_are_found_inside_clips() {
        let clip = Node::Clip(Rect { x: 0, y: 0, w: 100, h: 100 }, vec![button(1, 0, 0, 50, 30), button(2, 40, 0, 50, 30), button(3, 80, 40, 40, 30)]);
        let found = check(&frame(vec![clip]), (200.0, 200.0));
        let kinds: Vec<Kind> = found.iter().map(|f| f.kind).collect();
        assert_eq!(kinds, vec![Kind::Overflow, Kind::Overlap], "{found:?}");
        assert!(found.iter().any(|f| f.kind == Kind::Overlap && f.text.contains("Button 1") && f.text.contains("Button 2")));
        assert!(found.iter().any(|f| f.kind == Kind::Overflow && f.text.contains("Button 3") && f.text.contains("its clip")));
    }
}
