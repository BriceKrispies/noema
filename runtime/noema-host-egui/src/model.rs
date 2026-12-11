//! The typed UI view model and the events (plain data, no egui types).  Mirrors `Codegen.UiModel`.

use std::fmt;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ModelError {
    EmptyLabel(&'static str),
    DuplicateId(u32),
    CanvasSize { id: u32 },
}

impl fmt::Display for ModelError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ModelError::EmptyLabel(w) => write!(f, "refused:ui.label: {w} has no accessibility label"),
            ModelError::DuplicateId(id) => write!(f, "refused:ui.id: widget id {id} is used twice"),
            ModelError::CanvasSize { id } => write!(f, "refused:ui.canvas: canvas {id} pixel count is not width x height"),
        }
    }
}

/// An accessibility label: never empty.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Label(String);

impl Label {
    pub fn new(s: &str, what: &'static str) -> Result<Label, ModelError> {
        if s.is_empty() { Err(ModelError::EmptyLabel(what)) } else { Ok(Label(s.to_string())) }
    }
    pub fn as_str(&self) -> &str { &self.0 }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Widget {
    Text(String),
    Button { id: u32, label: Label, text: String },
    Number { id: u32, label: Label, value: i64, min: i64, max: i64 },
    Field { id: u32, label: Label, value: String },
    /// `pixels` are packed `0xAABBGGRR` words, row-major, `w * h` of them
    Canvas { id: u32, label: Label, w: u32, h: u32, pixels: Vec<u32> },
    Row(Vec<Widget>),
    Column(Vec<Widget>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MenuItem { pub id: u32, pub label: Label, pub enabled: bool }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Menu { pub title: Label, pub items: Vec<MenuItem> }

/// The docking tree.  `Split` axis 0 puts `a` left of `b`, 1 puts `a` above `b`; `ratio` is the permille of
/// the space `a` takes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Dock {
    Leaf { title: Label, content: Widget },
    Split { axis: u8, ratio: u32, a: Box<Dock>, b: Box<Dock> },
    Tabs { tabs: Vec<Dock>, active: u32 },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct View { pub menus: Vec<Menu>, pub dock: Dock, pub status: String }

impl View {
    /// What the runtime enforces whatever the program produced: unique interactive ids, canvas sizes.
    pub fn validate(&self) -> Result<(), ModelError> {
        let mut ids = Vec::new();
        for m in &self.menus { for i in &m.items { ids.push(i.id); } }
        fn walk(d: &Dock, ids: &mut Vec<u32>) -> Result<(), ModelError> {
            match d {
                Dock::Leaf { content, .. } => widget(content, ids),
                Dock::Split { a, b, .. } => { walk(a, ids)?; walk(b, ids) }
                Dock::Tabs { tabs, .. } => { for t in tabs { walk(t, ids)?; } Ok(()) }
            }
        }
        fn widget(w: &Widget, ids: &mut Vec<u32>) -> Result<(), ModelError> {
            match w {
                Widget::Text(_) => {}
                Widget::Button { id, .. } | Widget::Number { id, .. } | Widget::Field { id, .. } => ids.push(*id),
                Widget::Canvas { id, w, h, pixels, .. } => {
                    if pixels.len() as u64 != (*w as u64) * (*h as u64) { return Err(ModelError::CanvasSize { id: *id }); }
                    ids.push(*id)
                }
                Widget::Row(c) | Widget::Column(c) => { for x in c { widget(x, ids)?; } }
            }
            Ok(())
        }
        walk(&self.dock, &mut ids)?;
        let mut seen = std::collections::BTreeSet::new();
        for id in ids { if !seen.insert(id) { return Err(ModelError::DuplicateId(id)); } }
        Ok(())
    }
}

/// What the runtime reports to `step`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Event {
    Click(u32),
    NumberChanged(u32, i64),
    TextChanged(u32, String),
    MenuPick(u32),
    CanvasPointer { id: u32, x: u32, y: u32, down: bool },
    /// the host's: an armed wake came due
    Tick,
    /// the host's: a `store.append` completed
    StoreDone(u64),
}

impl fmt::Display for Event {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Event::Click(id) => write!(f, "click {id}"),
            Event::NumberChanged(id, v) => write!(f, "number {id} {v}"),
            Event::TextChanged(id, t) => write!(f, "text {id} {}", t.escape_default()),
            Event::MenuPick(id) => write!(f, "menu {id}"),
            Event::CanvasPointer { id, x, y, down } => write!(f, "pointer {id} {x} {y} {}", *down as u8),
            Event::Tick => write!(f, "tick"),
            Event::StoreDone(id) => write!(f, "store_done {id}"),
        }
    }
}
