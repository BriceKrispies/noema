//! The host's model of `std.ui` and `std.app` (`Noema/Lib/Stdlib/Ui.lean`): plain data, no egui types, fields in
//! the order of the standard library's declarations.  The bridge (`app`) builds these from the emitted `Tstd_ui_*`
//! values; `ui` draws them.  Nothing here names an application.

use std::fmt;

pub use crate::address::Key;

/// Why the host will not draw a frame.  A frame it cannot draw faithfully is refused by name, never drawn partly.
#[derive(Clone, Debug, PartialEq)]
pub enum ModelError {
    EmptyLabel(&'static str),
    /// two or more nodes at one address (WG-6968; a test host refuses the frame, a shipped build draws it without them)
    AddressDuplicate(Vec<String>),
    /// a name that is not lower-case kebab of 1 to 48 characters (a frame built outside the language)
    AddressName(String),
    /// a text key that is empty or holds a control character
    AddressKey { segment: String, what: &'static str },
    CanvasSize { id: u32 },
    /// a canvas whose damaged rectangle does not lie inside its `w` x `h` pixels
    CanvasDamage { id: u32 },
    Surface { id: u32, what: &'static str },
    WidgetStates(usize),
    BadNumber(&'static str),
    EmptyTextStyleName,
    NumberRange { id: u32 },
    /// a mask whose byte count is not `w * h` or that holds a byte other than 0 and 1
    Mask { what: &'static str },
    Glyph { what: &'static str },
    /// a dropdown with no options, or whose `selected` is not one of them (WG-6898)
    Dropdown { id: u32 },
    /// a tab strip whose selected index is not one of its tabs
    TabStrip,
    /// a spin field or slider with `min` above `max` or a `step` that is not above 0
    Stepped { id: u32 },
    /// an image whose pixel count is not `w * h`
    Image { id: u32 },
    /// an expand key that is not an egui key name with optional `Ctrl+`, `Shift+` and `Alt+` prefixes
    ExpandKey(String),
    /// the program's `view` failed and there is no earlier frame to keep (WG-6874)
    Fault { def: String, message: String },
}

impl fmt::Display for ModelError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ModelError::EmptyLabel(w) => write!(f, "refused:ui.label: {w} has no accessibility label"),
            ModelError::AddressDuplicate(a) => write!(f, "refused:ui.address.duplicate: two nodes are at {}", a.join(", ")),
            ModelError::AddressName(n) => write!(f, "refused:ui.address.name-form: {n:?} is not a name (a..z first, then a..z, 0..9 and -, at most 48)"),
            ModelError::AddressKey { segment, what } => write!(f, "refused:ui.address.key-form: {segment}: {what}"),
            ModelError::CanvasSize { id } => write!(f, "refused:ui.canvas: canvas {id} pixel count is not width x height"),
            ModelError::CanvasDamage { id } => write!(f, "refused:ui.canvas: canvas {id} damage rectangle is not inside the canvas"),
            ModelError::Surface { id, what } => write!(f, "refused:ui.surface: surface node {id}: {what}"),
            ModelError::WidgetStates(n) => write!(f, "refused:ui.style.widgets: {n} widget states, expected 5"),
            ModelError::BadNumber(w) => write!(f, "refused:ui.number: {w} is not a finite non-negative number"),
            ModelError::EmptyTextStyleName => write!(f, "refused:ui.style.text_styles: a text style has no name"),
            ModelError::NumberRange { id } => write!(f, "refused:ui.number: number field {id} has min above max"),
            ModelError::Glyph { what } => write!(f, "refused:ui.glyph: {what}"),
            ModelError::ExpandKey(k) => write!(f, "refused:ui.tooltips: expand key `{k}` is not a key name with optional Ctrl+, Shift+ and Alt+ prefixes"),
            ModelError::Fault { def, message } => write!(f, "fault:view: {def}: {message}"),
            ModelError::TabStrip => write!(f, "refused:ui.tab_strip: the selected index of a tab strip is not one of its tabs"),
            ModelError::Dropdown { id } => write!(f, "refused:ui.dropdown: dropdown {id} has no options or its selected index is not one of them"),
            ModelError::Stepped { id } => write!(f, "refused:ui.number: control {id} has min above max or a step that is not above 0"),
            ModelError::Image { id } => write!(f, "refused:ui.image: image {id} has a checkerboard cell of 0 points"),
            ModelError::Mask { what } => write!(f, "refused:ui.mask: {what} mask is not w x h bytes of 0 and 1"),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Color { pub r: u8, pub g: u8, pub b: u8, pub a: u8 }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Rect { pub x: i32, pub y: i32, pub w: i32, pub h: i32 }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Font { Proportional, Monospace, Strong }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Align { Start, Center, End }

/// An accessibility label: never empty.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Label(String);

impl Label {
    pub fn new(s: &str, what: &'static str) -> Result<Label, ModelError> {
        if s.is_empty() { Err(ModelError::EmptyLabel(what)) } else { Ok(Label(s.to_string())) }
    }
    pub fn as_str(&self) -> &str { &self.0 }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Text { pub text: String, pub size: f64, pub font: Font, pub color: Color }

/// The short and the long help of a node (`std.ui`, WG-6857): both empty when the program has nothing to say.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Tip { pub tip: String, pub help: String }

impl Tip {
    pub fn new(tip: &str, help: &str) -> Tip { Tip { tip: tip.to_string(), help: help.to_string() } }
}

/// How a button behaves where its constructor does not say (`std.ui.Role`, WG-6968).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum AtRole { #[default] Auto, Toggle, Radio }

/// A node's address segment (`std.ui.At` without its routing id, which the node carries as `id`): its name, its key
/// and its role (WG-6968, docs/design/ui-addressing.md).
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash)]
pub struct At { pub name: String, pub key: Key, pub role: AtRole }

impl At {
    /// a named, unkeyed segment of the role `Auto`
    pub fn named(name: &str) -> At { At { name: name.to_string(), key: Key::None, role: AtRole::Auto } }
    /// a named segment with a key
    pub fn keyed(name: &str, key: Key) -> At { At { name: name.to_string(), key, role: AtRole::Auto } }
}

/// Which kind of scope a `Scoped` node is (`std.ui.Scope`); a list says which of its items the frame holds
/// (`Window(first, total)`, `None` for all of them).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scope { Panel, List(Option<(u32, u32)>), Row, Dialog, Popup, Toolbar, Group }

/// A key binding the program declares (`std.app.Binding`, owner decision Q12): the chord, the selector of the node it
/// applies to (empty for the whole window) and what it does.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Binding { pub chord: String, pub scope: String, pub description: String }

#[derive(Clone, Debug, PartialEq)]
pub enum MenuItem {
    Entry { id: u32, at: At, label: Label, shortcut: String, enabled: bool, checked: bool, tip: Tip },
    Separator,
    Sub { name: String, label: Label, items: Vec<MenuItem>, tip: Tip },
}

#[derive(Clone, Debug, PartialEq)]
pub struct Menu { pub name: String, pub title: Label, pub items: Vec<MenuItem>, pub tip: Tip }

/// A single-colour mask: `w * h` bytes, row-major from the top left, each 0 (clear) or 1 (set).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Mask { pub w: u32, pub h: u32, pub bits: Vec<u8> }

impl Mask {
    fn validate(&self, what: &'static str) -> Result<(), ModelError> {
        if self.bits.len() as u64 != self.w as u64 * self.h as u64 || self.bits.iter().any(|b| *b > 1) {
            return Err(ModelError::Mask { what });
        }
        Ok(())
    }
}

/// A palette-indexed colour icon: `w * h` cells, row-major from the top left; cell 0 is transparent, cell `k` is slot
/// `k` of the icon palette (`palette[k - 1]`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Glyph { pub w: u32, pub h: u32, pub cells: Vec<u8> }

/// The colour of each icon slot in each button state; the four vectors have the same length (the slot count).
#[derive(Clone, Debug, PartialEq)]
pub struct IconPalette { pub rest: Vec<Color>, pub hover: Vec<Color>, pub pressed: Vec<Color>, pub disabled: Vec<Color> }

/// The state a glyph is drawn in.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IconState { Rest, Hover, Pressed, Disabled }

impl IconState {
    pub fn from_code(c: u8) -> Option<IconState> {
        match c { 0 => Some(IconState::Rest), 1 => Some(IconState::Hover), 2 => Some(IconState::Pressed), 3 => Some(IconState::Disabled), _ => None }
    }
}

impl IconPalette {
    pub fn slots(&self, s: IconState) -> &[Color] {
        match s { IconState::Rest => &self.rest, IconState::Hover => &self.hover, IconState::Pressed => &self.pressed, IconState::Disabled => &self.disabled }
    }
    fn validate(&self) -> Result<(), ModelError> {
        let n = self.rest.len();
        if self.hover.len() != n || self.pressed.len() != n || self.disabled.len() != n {
            return Err(ModelError::Glyph { what: "icon palette states differ in length" });
        }
        Ok(())
    }
}

impl Glyph {
    fn validate(&self, slots: usize, what: &'static str) -> Result<(), ModelError> {
        if self.cells.len() as u64 != self.w as u64 * self.h as u64 || self.cells.iter().any(|c| *c as usize > slots) {
            return Err(ModelError::Glyph { what });
        }
        Ok(())
    }

    /// The pixels of the glyph in a state: `w * h` straight-alpha RGBA, one per cell, row-major (transparent for cell 0).
    pub fn pixels(&self, pal: &IconPalette, s: IconState) -> Vec<[u8; 4]> {
        let slots = pal.slots(s);
        self.cells.iter().map(|k| match *k {
            0 => [0, 0, 0, 0],
            k => { let c = slots[k as usize - 1]; [c.r, c.g, c.b, c.a] }
        }).collect()
    }
}

/// Whether a glyph is well formed for a palette of `slots` slots (the host's check, public for tests).
pub fn check_glyph(g: &Glyph, slots: usize) -> Result<(), ModelError> { g.validate(slots, "glyph is not w x h cells within the palette") }

/// The picture of a face: nothing, a colour glyph or a mask, each with the icon's name (for the view dump and the checks,
/// never for drawing).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Pic { None, Glyph(String, Glyph), Mask(String, Mask) }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Trail { None, Chevron }

/// What a button, tab, dropdown or option shows: an optional picture, a text drawn on one line (`show_text`), a trailing mark.
#[derive(Clone, Debug, PartialEq)]
pub struct Face { pub pic: Pic, pub text: Text, pub show_text: bool, pub trail: Trail }

/// One tab of a `TabStrip`.
#[derive(Clone, Debug, PartialEq)]
pub struct TabItem { pub id: u32, pub at: At, pub label: Label, pub face: Face, pub enabled: bool, pub tip: Tip }

/// One row of a dropdown's list.
#[derive(Clone, Debug, PartialEq)]
pub struct Choice { pub label: Label, pub face: Face, pub enabled: bool }

impl Pic {
    pub fn name(&self) -> &str { match self { Pic::None => "-", Pic::Glyph(n, _) | Pic::Mask(n, _) => n } }
    /// the picture's size in points (one point per cell), `(0, 0)` for none
    pub fn size(&self) -> (u32, u32) { match self { Pic::None => (0, 0), Pic::Glyph(_, g) => (g.w, g.h), Pic::Mask(_, k) => (k.w, k.h) } }
}

/// The marks the host draws on a dropdown, a checkbox and a spin field.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Marks { pub chevron: Mask, pub check: Mask, pub spin_up: Mask, pub spin_down: Mask }

/// The look tokens of the elements of WG-6898 (`std.ui.Controls`).
#[derive(Clone, Debug, PartialEq)]
pub struct Controls {
    pub pad_x: i32, pub icon_gap: i32, pub text_gap: i32,
    pub check_size: i32, pub check_radius: u8, pub check_on: Color, pub check_off_edge: Color, pub check_mark: Color,
    pub slider_track_h: i32, pub slider_track: Color, pub slider_fill: Color, pub slider_thumb_r: i32, pub slider_thumb: Color,
    pub tab_fill: Color, pub tab_text: Color, pub tab_active_fill: Color, pub tab_active_text: Color,
    /// The accent bar along the top of a selected tab and its width in points.
    pub tab_accent: Color, pub tab_accent_w: i32, pub tab_radius: u8,
    pub popup_fill: Color, pub popup_edge: Color, pub popup_edge_width: f64, pub popup_radius: u8, pub popup_hover: Color, pub popup_row_h: i32,
    pub marks: Marks,
    /// The fill and the outline of a selected `FaceButton` (a chosen tool, a toggled-on button).
    pub selected_fill: Color, pub selected_edge: Color,
    /// A tab strip: the 1-point edge (a selected tab's top and sides, the strip line, a separator), the fill of a hovered
    /// tab, how far a selected tab stands above the others, the separator's height and the inset of the first tab.
    pub tab_edge: Color, pub tab_hover_fill: Color, pub tab_raise: i32, pub tab_sep_h: i32, pub tab_inset: i32,
}

/// The look of a `Button` or `IconButton` while the primary pointer button is held on it.
#[derive(Clone, Debug, PartialEq)]
pub struct Pressed { pub fill: Color, pub edge_dark: Color, pub edge_light: Color, pub edge_width: f64, pub offset: i32 }

#[derive(Clone, Debug, PartialEq)]
pub enum Node {
    Fill(Rect, Color),
    Border(Rect, f64, Color),
    Line { x0: i32, y0: i32, x1: i32, y1: i32, width: f64, color: Color },
    Text { rect: Rect, text: Text, h: Align, v: Align },
    Button { id: u32, at: At, rect: Rect, label: Label, text: Text, enabled: bool, selected: bool, tip: Tip },
    Field { id: u32, at: At, rect: Rect, label: Label, value: String, tip: Tip },
    Number { id: u32, at: At, rect: Rect, label: Label, value: i64, min: i64, max: i64, tip: Tip },
    /// `pixels` are packed `0xAABBGGRR` words, row-major, `w * h` of them.  `revision` 0 is unversioned (the host
    /// compares the pixels); another revision promises the same pixels for the same `id` and revision, and `damage`
    /// (canvas pixels) is the only part that differs from revision `revision - 1` of the same `id`.
    Canvas { id: u32, at: At, rect: Rect, label: Label, w: u32, h: u32, pixels: Vec<u32>, revision: u64, damage: Rect, tip: Tip },
    Clip(Rect, Vec<Node>),
    MenuBar(Rect, Vec<Menu>),
    /// the set pixels of the mask in the colour, scaled to the rectangle with no smoothing
    Icon(Rect, Mask, Color),
    /// a button whose content is the mask, tinted with the text colour of the state it is drawn in
    IconButton { id: u32, at: At, rect: Rect, label: Label, mask: Mask, enabled: bool, selected: bool, tip: Tip },
    /// a colour icon in a named state, each cell scaled to the rectangle with no smoothing
    GlyphIcon(Rect, Glyph, IconState),
    /// a button whose content is a colour icon in the state the host knows (disabled, pressed or selected, hover, rest)
    GlyphButton { id: u32, at: At, rect: Rect, label: Label, glyph: Glyph, enabled: bool, selected: bool, tip: Tip },
    /// a region that is not a control but has a tooltip and an explainer (a status-bar segment, a list row, an overlay)
    Hint { rect: Rect, label: Label, tip: Tip },
    /// a host surface shown in the rectangle (WG-6874, docs/design/app-runtime.md 6.3): its pixels are the host's,
    /// written by the surface commands; the node says only how to show it
    Surface { id: u32, at: At, rect: Rect, label: Label, view: SurfaceView, overlay: Vec<Mark>, tip: Tip },
    /// a filled, bordered rectangle with rounded corners
    Panel { rect: Rect, fill: Color, edge: Color, edge_width: f64, radius: u8 },
    /// a button whose content is a face
    FaceButton { id: u32, at: At, rect: Rect, label: Label, face: Face, enabled: bool, selected: bool, tip: Tip },
    /// A `FaceButton` for a cell of a grid: painted with no frame, its whole rectangle filled on hover, press or `selected`.
    CellButton { id: u32, at: At, rect: Rect, label: Label, face: Face, enabled: bool, selected: bool, tip: Tip },
    /// the closed face and a host-drawn popup of options; `Choice(id, index)` when one is picked
    Dropdown { id: u32, at: At, rect: Rect, label: Label, face: Face, options: Vec<Choice>, selected: u32, enabled: bool, tip: Tip },
    /// a box and a text; `Toggled(id, on)` with the value the click would give
    Checkbox { id: u32, at: At, rect: Rect, label: Label, checked: bool, text: Text, enabled: bool, tip: Tip },
    /// a number field with up and down arrows
    Spin { id: u32, at: At, rect: Rect, label: Label, value: i64, min: i64, max: i64, step: i64, enabled: bool, tip: Tip },
    /// a track filled to the value, with a round thumb
    Slider { id: u32, at: At, rect: Rect, label: Label, value: i64, min: i64, max: i64, step: i64, enabled: bool, tip: Tip },
    /// the host surface `surface` whole, fitted into the rectangle and centred, over the backdrop (a checkerboard of two
    /// colours in `cell`-point squares, or nothing); sends nothing (WG-6874: an image's pixels are never carried by the view)
    Image { id: u32, at: At, rect: Rect, label: Label, surface: u32, backdrop: Option<(Color, Color, u32)>, tip: Tip },
    /// a tab: a face drawn as a tab of a strip
    Tab { id: u32, at: At, rect: Rect, label: Label, face: Face, selected: bool, enabled: bool, tip: Tip },
    /// a clickable area around `children`: `Click(id)` for a press that no control inside took
    Region { id: u32, at: At, rect: Rect, label: Label, selected: bool, enabled: bool, tip: Tip, children: Vec<Node> },
    /// a named region: draws its children, sends nothing
    Group { rect: Rect, label: Label, children: Vec<Node> },
    /// an addressed scope (WG-6968): draws its children, sends nothing; its segment is the prefix of theirs
    Scoped { rect: Rect, at: At, scope: Scope, label: Label, children: Vec<Node> },
    /// an addressed text (WG-6968): drawn as `Text`, found by its address
    NamedText { rect: Rect, at: At, text: Text, h: Align, v: Align },
    /// a strip of tabs the host lays out (WG-7037): each tab as wide as its face, shrunk, then icon-only, then listed in an
    /// overflow menu when they do not fit, the selected one always on the strip; `Click(tab id)` for a tab or a menu row
    TabStrip { at: At, rect: Rect, label: Label, tabs: Vec<TabItem>, selected: u32 },
}

/// How a fitted scale is rounded (`std.ui.FitSnap`): `Exact` is the floor in thousandths; `Steps` is the largest whole
/// number when the fit is 1 or more, else the largest of 1/2, 1/4, 1/8, 1/16 not above it (1/16 when the fit is less).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Snap { Exact, Steps }

/// How a surface is shown (`std.ui.Zoom`): fitted to the node with `margin` points kept free on each side, snapped by
/// `snap`; or a scale in thousandths of a point per pixel.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Zoom { Fit { snap: Snap, margin: u32 }, Scale(u32) }

/// An overlay in surface coordinates (`std.ui.Mark`): `Line` and `Rect` in thousandths of a pixel, `Cells` whole pixels.
#[derive(Clone, Debug, PartialEq)]
pub enum Mark {
    Line { x0: i64, y0: i64, x1: i64, y1: i64, width: f64, color: Color },
    Rect { x: i64, y: i64, w: i64, h: i64, width: f64, color: Color },
    Cells { x: i32, y: i32, w: u32, h: u32, bits: Vec<u8>, color: Color },
}

/// What the host draws at the pointer over a surface (`std.ui.Cursor`).
#[derive(Clone, Debug, PartialEq)]
pub enum Cursor { None, Outline(Mask, i32, i32), Cross }

/// `std.ui.SurfaceView`: the surface, its zoom, the surface point (thousandths) at the node's centre, the surfaces
/// drawn over it, the backdrop (`std.ui.Backdrop`: none, or a checkerboard of two colours and a cell size in points,
/// the first colour at the surface's top left), whether hover is reported, the cursor.
#[derive(Clone, Debug, PartialEq)]
pub struct SurfaceView { pub surface: u32, pub zoom: Zoom, pub cx: i64, pub cy: i64, pub layers: Vec<u32>, pub backdrop: Option<(Color, Color, u32)>, pub hover: bool, pub cursor: Cursor }

#[derive(Clone, Debug, PartialEq)]
pub struct WidgetVisuals {
    pub bg_fill: Color, pub weak_bg_fill: Color, pub bg_stroke_width: f64, pub bg_stroke: Color,
    pub corner_radius: u8, pub fg_stroke_width: f64, pub fg_stroke: Color, pub expansion: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct TextStyle { pub name: String, pub size: f64, pub font: Font }

/// Tooltip settings (`std.ui.Tooltips`): on or off, the delay, whether keyboard focus counts like hover, the key that
/// expands a tooltip to the explainer, and the sizes.
#[derive(Clone, Debug, PartialEq)]
pub struct Tooltips {
    pub enabled: bool, pub delay_ms: u32, pub expand_on_focus: bool, pub expand_key: String,
    pub tip_max_width: u32, pub help_max_width: u32, pub help_max_height: u32,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Style {
    pub dark_mode: bool,
    pub panel_fill: Color, pub window_fill: Color, pub window_stroke_width: f64, pub window_stroke: Color,
    pub faint_bg: Color, pub extreme_bg: Color, pub text_edit_bg: Color, pub warn_fg: Color, pub error_fg: Color,
    pub hyperlink: Color, pub weak_text: Color, pub selection_bg: Color,
    pub selection_stroke_width: f64, pub selection_stroke: Color,
    /// `noninteractive`, `inactive`, `hovered`, `active`, `open`
    pub widgets: Vec<WidgetVisuals>,
    pub item_spacing_x: f64, pub item_spacing_y: f64, pub button_padding_x: f64, pub button_padding_y: f64,
    pub menu_margin: f64, pub window_margin: f64, pub interact_size_x: f64, pub interact_size_y: f64,
    pub icon_width: f64, pub icon_spacing: f64, pub scroll_bar_width: f64,
    pub text_styles: Vec<TextStyle>,
    pub animation_time: f64,
    pub pressed: Pressed,
    pub icons: IconPalette,
    pub tooltips: Tooltips,
    pub controls: Controls,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Frame { pub style: Style, pub background: Color, pub nodes: Vec<Node>, pub title: String, pub bindings: Vec<Binding> }

/// A key chord: `[Ctrl+][Shift+][Alt+]Key` with an egui key name (`F1`, `Escape`, `A`, ...) as the key.  The result is
/// the key and the modifier bits of `trace::modifiers` (bit 0 Ctrl, bit 1 Shift, bit 2 Alt).
pub fn parse_chord(s: &str) -> Option<(egui::Key, u8)> {
    let mut bits = 0u8;
    let mut rest = s;
    loop {
        if let Some(r) = rest.strip_prefix("Ctrl+") { bits |= 1; rest = r; }
        else if let Some(r) = rest.strip_prefix("Shift+") { bits |= 2; rest = r; }
        else if let Some(r) = rest.strip_prefix("Alt+") { bits |= 4; rest = r; }
        else { break; }
    }
    egui::Key::from_name(rest).map(|k| (k, bits))
}

fn finite(x: f64, what: &'static str) -> Result<(), ModelError> {
    if x.is_finite() && x >= 0.0 { Ok(()) } else { Err(ModelError::BadNumber(what)) }
}

impl Style {
    fn validate(&self) -> Result<(), ModelError> {
        if self.widgets.len() != 5 { return Err(ModelError::WidgetStates(self.widgets.len())); }
        for w in &self.widgets {
            finite(w.bg_stroke_width, "widget bg_stroke_width")?;
            finite(w.fg_stroke_width, "widget fg_stroke_width")?;
            finite(w.expansion.abs(), "widget expansion")?;
        }
        for (v, n) in [
            (self.window_stroke_width, "window_stroke_width"), (self.selection_stroke_width, "selection_stroke_width"),
            (self.item_spacing_x, "item_spacing_x"), (self.item_spacing_y, "item_spacing_y"),
            (self.button_padding_x, "button_padding_x"), (self.button_padding_y, "button_padding_y"),
            (self.menu_margin, "menu_margin"), (self.window_margin, "window_margin"),
            (self.interact_size_x, "interact_size_x"), (self.interact_size_y, "interact_size_y"),
            (self.icon_width, "icon_width"), (self.icon_spacing, "icon_spacing"),
            (self.scroll_bar_width, "scroll_bar_width"), (self.animation_time, "animation_time"),
            (self.pressed.edge_width, "pressed edge_width"),
        ] { finite(v, n)?; }
        self.icons.validate()?;
        let c = &self.controls;
        for (k, n) in [(&c.marks.chevron, "chevron"), (&c.marks.check, "check"), (&c.marks.spin_up, "spin_up"), (&c.marks.spin_down, "spin_down")] {
            k.validate(n)?;
        }
        finite(c.popup_edge_width, "popup_edge_width")?;
        for (v, n) in [(c.pad_x, "pad_x"), (c.icon_gap, "icon_gap"), (c.text_gap, "text_gap"), (c.check_size, "check_size"),
            (c.slider_track_h, "slider_track_h"), (c.slider_thumb_r, "slider_thumb_r"), (c.tab_accent_w, "tab_accent_w"), (c.tab_raise, "tab_raise"), (c.tab_sep_h, "tab_sep_h"), (c.tab_inset, "tab_inset"),
            (c.popup_row_h, "popup_row_h")] { if v < 0 { return Err(ModelError::BadNumber(n)); } }
        if !self.tooltips.expand_key.is_empty() && parse_chord(&self.tooltips.expand_key).is_none() {
            return Err(ModelError::ExpandKey(self.tooltips.expand_key.clone()));
        }
        for t in &self.text_styles {
            if t.name.is_empty() { return Err(ModelError::EmptyTextStyleName); }
            finite(t.size, "text style size")?;
        }
        Ok(())
    }
}

impl Frame {
    /// What the host enforces whatever the program produced: finite sizes, unique interactive ids (widgets and
    /// menu entries share one namespace), canvas sizes, the five widget states.
    pub fn validate(&self) -> Result<(), ModelError> {
        self.style.validate()?;
        let mut ids = Vec::new();
        fn text(t: &Text) -> Result<(), ModelError> { finite(t.size, "text size") }
        fn items(is: &[MenuItem], ids: &mut Vec<u32>) {
            for i in is {
                match i {
                    MenuItem::Entry { id, .. } => ids.push(*id),
                    MenuItem::Separator => {}
                    MenuItem::Sub { items: s, .. } => items(s, ids),
                }
            }
        }
        fn face(f: &Face, slots: usize) -> Result<(), ModelError> {
            text(&f.text)?;
            match &f.pic {
                Pic::None => Ok(()),
                Pic::Glyph(_, g) => g.validate(slots, "face glyph is not w x h cells within the palette"),
                Pic::Mask(_, k) => k.validate("face"),
            }
        }
        fn walk(ns: &[Node], ids: &mut Vec<u32>, slots: usize) -> Result<(), ModelError> {
            for n in ns {
                match n {
                    Node::Panel { edge_width, .. } => finite(*edge_width, "panel edge width")?,
                    Node::FaceButton { id, face: f, .. } | Node::CellButton { id, face: f, .. } | Node::Tab { id, face: f, .. } => { face(f, slots)?; ids.push(*id) }
                    Node::Dropdown { id, face: f, options, selected, .. } => {
                        face(f, slots)?;
                        if options.is_empty() || *selected as usize >= options.len() { return Err(ModelError::Dropdown { id: *id }); }
                        for o in options { face(&o.face, slots)?; }
                        ids.push(*id)
                    }
                    Node::Checkbox { id, text: t, .. } => { text(t)?; ids.push(*id) }
                    Node::Spin { id, min, max, step, .. } | Node::Slider { id, min, max, step, .. } => {
                        if min > max || *step <= 0 { return Err(ModelError::Stepped { id: *id }); }
                        ids.push(*id)
                    }
                    Node::Image { id, backdrop, .. } => {
                        if matches!(backdrop, Some((_, _, 0))) { return Err(ModelError::Image { id: *id }); }
                    }
                    Node::Region { id, children, .. } => { ids.push(*id); walk(children, ids, slots)? }
                    Node::Group { children, .. } | Node::Scoped { children, .. } => walk(children, ids, slots)?,
                    Node::Fill(..) => {}
                    Node::Border(_, w, _) => finite(*w, "border width")?,
                    Node::Line { width, .. } => finite(*width, "line width")?,
                    Node::Text { text: t, .. } | Node::NamedText { text: t, .. } => text(t)?,
                    Node::Button { id, text: t, .. } => { text(t)?; ids.push(*id) }
                    Node::TabStrip { tabs, selected, .. } => {
                        for t in tabs { face(&t.face, slots)?; ids.push(t.id) }
                        if (*selected as usize) >= tabs.len() && !tabs.is_empty() { return Err(ModelError::TabStrip); }
                    }
                    Node::Hint { .. } => {}
                    Node::Field { id, .. } => ids.push(*id),
                    Node::Number { id, min, max, .. } => {
                        if min > max { return Err(ModelError::NumberRange { id: *id }); }
                        ids.push(*id)
                    }
                    Node::Canvas { id, w, h, pixels, damage: d, .. } => {
                        if pixels.len() as u64 != (*w as u64) * (*h as u64) { return Err(ModelError::CanvasSize { id: *id }); }
                        let inside = |o: i32, n: i32, size: u32| o >= 0 && n >= 0 && (o as i64) + (n as i64) <= size as i64;
                        if !(inside(d.x, d.w, *w) && inside(d.y, d.h, *h)) { return Err(ModelError::CanvasDamage { id: *id }); }
                        ids.push(*id)
                    }
                    Node::Clip(_, c) => walk(c, ids, slots)?,
                    Node::MenuBar(_, ms) => { for m in ms { items(&m.items, ids); } }
                    Node::Icon(_, mask, _) => mask.validate("icon")?,
                    Node::IconButton { id, mask, .. } => { mask.validate("icon button")?; ids.push(*id) }
                    Node::GlyphIcon(_, g, _) => g.validate(slots, "glyph is not w x h cells within the palette")?,
                    Node::GlyphButton { id, glyph, .. } => {
                        glyph.validate(slots, "glyph is not w x h cells within the palette")?; ids.push(*id)
                    }
                    Node::Surface { id, view, overlay, .. } => {
                        if let Zoom::Scale(0) = view.zoom { return Err(ModelError::Surface { id: *id, what: "zoom scale is 0" }); }
                        if let Some((_, _, 0)) = view.backdrop { return Err(ModelError::Surface { id: *id, what: "checker cell is 0" }); }
                        if let Cursor::Outline(m, ..) = &view.cursor { m.validate("surface cursor")?; }
                        for k in overlay {
                            match k {
                                Mark::Line { width, .. } | Mark::Rect { width, .. } => finite(*width, "mark width")?,
                                Mark::Cells { w, h, bits, .. } => {
                                    if bits.len() as u64 != (*w as u64) * (*h as u64) || bits.iter().any(|b| *b > 1) {
                                        return Err(ModelError::Surface { id: *id, what: "cells mark is not w x h bytes 0 or 1" });
                                    }
                                }
                            }
                        }
                        ids.push(*id)
                    }
                }
            }
            Ok(())
        }
        walk(&self.nodes, &mut ids, self.style.icons.rest.len())?;
        // ids are routing only and may repeat (WG-6968); addresses may not
        let _ = ids;
        Ok(())
    }

    /// The address check of a frame (WG-6968, docs/design/ui-addressing.md 5.2): a malformed name or text key is always
    /// refused; two nodes at one address are refused when `strict` (a test host), else the addresses held twice are
    /// returned and drawn without (a shipped build: no accessibility id, no host state; reported once).
    pub fn check_addresses(&self, strict: bool) -> Result<Vec<String>, ModelError> {
        let p = crate::address::problems(self);
        if let Some(n) = p.name { return Err(ModelError::AddressName(n)); }
        if let Some((segment, what)) = p.key { return Err(ModelError::AddressKey { segment, what }); }
        if strict && !p.duplicates.is_empty() { return Err(ModelError::AddressDuplicate(p.duplicates)); }
        Ok(p.duplicates)
    }
}

/// The button of a click (`std.app.MouseButton`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum MouseButton { #[default] Primary, Secondary, Middle, Back, Forward }

/// What made a click (`std.app.ClickSource`): `Keyboard` is Enter or Space on a focused control.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ClickSource { #[default] Mouse, Pen, Touch, Keyboard, Assistive }

/// The modifiers held at a click (`std.app.Mods`): `primary` is Ctrl on Windows and Linux and Command on macOS,
/// `platform` the other of the two.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Mods { pub shift: bool, pub alt: bool, pub primary: bool, pub platform: bool }

/// How a control was clicked (`std.app.ClickInfo`, WG-6874 C15, docs/design/app-runtime.md section 13a).
/// `key` is the key of the clicked node (WG-6968, owner decision Q3 a1).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClickInfo { pub button: MouseButton, pub count: u8, pub mods: Mods, pub source: ClickSource, pub key: Key }

impl Default for ClickInfo {
    /// a plain single primary click of the mouse
    fn default() -> Self { ClickInfo { button: MouseButton::Primary, count: 1, mods: Mods::default(), source: ClickSource::Mouse, key: Key::None } }
}

/// The fields of a click that are not the default, each as ` name value`, so a plain click is `click ID` in a transcript.
impl fmt::Display for ClickInfo {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let b = match self.button { MouseButton::Primary => "", MouseButton::Secondary => "secondary", MouseButton::Middle => "middle",
            MouseButton::Back => "back", MouseButton::Forward => "forward" };
        if !b.is_empty() { write!(f, " button {b}")?; }
        if self.count != 1 { write!(f, " count {}", self.count)?; }
        let m = &self.mods;
        let names: Vec<&str> = [(m.shift, "shift"), (m.alt, "alt"), (m.primary, "primary"), (m.platform, "platform")]
            .iter().filter(|(on, _)| *on).map(|(_, n)| *n).collect();
        if !names.is_empty() { write!(f, " mods {}", names.join("+"))?; }
        let src = match self.source { ClickSource::Mouse => "", ClickSource::Pen => "pen", ClickSource::Touch => "touch", ClickSource::Keyboard => "keyboard",
            ClickSource::Assistive => "assistive" };
        if !src.is_empty() { write!(f, " source {src}")?; }
        match &self.key {
            Key::None => {}
            k => write!(f, " key {}", crate::address::format_key(k))?,
        }
        Ok(())
    }
}

/// What the host reports to `step` (`std.app.Event`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Event {
    /// a click of the control `id` (WG-6874 C15): the button, the click count, the modifiers held and the source
    Click(u32, ClickInfo),
    NumberChanged(u32, i64),
    TextChanged(u32, String),
    MenuPick(u32),
    CanvasPointer { id: u32, x: u32, y: u32, down: bool, mods: u8 },
    /// the host's: an armed wake came due
    Tick,
    /// the host's: a `store.append` completed
    StoreDone(u64),
    /// the host's: the file `PickFile(id, _)` asked for
    FilePicked(u64, String),
    /// the host's: the user closed the dialog of `PickFile(id, _)` without a file
    FilePickCancelled(u64),
    /// the host's: `WriteFile(id, _, _)` wrote its file
    FileWritten(u64),
    /// the host's: an operation was refused, with its reason code `<op>.<reason>` (the request id, `0` for `open_url`)
    HostRefused(u64, String),
    /// the host's: the first event of every run, once, before any other event and the first frame; 64 bits the host
    /// drew from the operating system (a replay delivers the recorded value)
    Started(u64),
    /// the host's: a text field was committed (Enter, Tab or focus loss, not Escape) with its final text
    FieldCommitted(u32, String),
    /// the host's: a number field was committed (Enter, Tab or focus loss, not Escape) with its final value
    NumberCommitted(u32, i64),
    /// the host's: one wheel delta at the pointer (points, floored), in thousandths of `unit` (0 points, 1 lines, 2 pages)
    Wheel { x: i32, y: i32, w: i32, h: i32, dx: i32, dy: i32, unit: u8, mods: u8 },
    /// the host's: one key press, repeat or release, by egui's key name (docs/design/app-wheel-key-events.md)
    Key { key: String, pressed: bool, repeat: bool, mods: u8 },
    /// the host's: the program's own code failed and was contained (WG-6874, docs/design/app-runtime.md 7.3): the
    /// phase (0 step, 1 view, 2 done, 3 command), the job (phase 2, else 0), the definition and the message
    Fault { phase: u8, job: u64, def: String, message: String },
    /// the host's: a pointer sample on a `Surface` node (WG-6874): the position in thousandths of a surface pixel
    /// (floor), the phase (0 press, 1 move while pressed, 2 release, 3 hover), the buttons held (primary 1, secondary 2,
    /// middle 4), the modifiers and the scale in use (thousandths of a point per pixel)
    SurfacePointer { id: u32, x: i64, y: i64, phase: u8, buttons: u8, mods: u8, scale: u32 },
    /// a checkbox was clicked: the value it would have
    Toggled(u32, bool),
    /// a dropdown option was picked
    Choice(u32, u32),
}

impl fmt::Display for Event {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Event::Click(id, c) => write!(f, "click {id}{c}"),
            Event::NumberChanged(id, v) => write!(f, "number {id} {v}"),
            Event::TextChanged(id, t) => write!(f, "text {id} {}", t.escape_default()),
            Event::MenuPick(id) => write!(f, "menu {id}"),
            Event::CanvasPointer { id, x, y, down, mods } => write!(f, "pointer {id} {x} {y} {} {mods}", *down as u8),
            Event::Tick => write!(f, "tick"),
            Event::StoreDone(id) => write!(f, "store_done {id}"),
            Event::FilePicked(id, p) => write!(f, "file_picked {id} {}", p.escape_default()),
            Event::FilePickCancelled(id) => write!(f, "file_pick_cancelled {id}"),
            Event::FileWritten(id) => write!(f, "file_written {id}"),
            Event::HostRefused(id, r) => write!(f, "host_refused {id} {}", r.escape_default()),
            Event::Started(e) => write!(f, "started {e}"),
            Event::FieldCommitted(id, t) => write!(f, "field_committed {id} {}", t.escape_default()),
            Event::NumberCommitted(id, v) => write!(f, "number_committed {id} {v}"),
            Event::Wheel { x, y, w, h, dx, dy, unit, mods } => write!(f, "wheel {x} {y} {w} {h} {dx} {dy} {unit} {mods}"),
            Event::Key { key, pressed, repeat, mods } => write!(f, "key {key} {} {} {mods}", *pressed as u8, *repeat as u8),
            Event::Fault { phase, job, def, message } => write!(f, "fault {phase} {job} {def} {}", message.escape_default()),
            Event::SurfacePointer { id, x, y, phase, buttons, mods, scale } => write!(f, "surface_pointer {id} {x} {y} {phase} {buttons} {mods} {scale}"),
            Event::Toggled(id, on) => write!(f, "toggled {id} {}", *on as u8),
            Event::Choice(id, i) => write!(f, "choice {id} {i}"),
        }
    }
}
