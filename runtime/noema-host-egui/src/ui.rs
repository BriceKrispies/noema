//! The egui mapping of a `std.ui.Frame`: `apply_style` maps a `std.ui.Style` onto an egui `Style` field by field,
//! `draw` draws the nodes in order at their absolute rectangles and returns the typed events the user's input
//! produced this frame.  It holds no application state and no colour of its own.

use crate::model::{self as m, Align, Event, Font, Frame, Label, MenuItem, Node, Tip};
use egui::{Color32, Pos2, Role, Sense, WidgetInfo};
use std::collections::BTreeMap;

pub mod controls;

/// Where interactive widgets were drawn last frame, by id (a scripted user or a test aims at these), and the
/// canvas textures kept between frames.  Menu titles are keyed `MENU_TITLE_BASE + index`.
#[derive(Default)]
pub struct Layout {
    pub rects: BTreeMap<u32, egui::Rect>,
    /// canvas textures by id, with what they hold: a revision, or the pixel hash of an unversioned canvas
    canvases: BTreeMap<String, (CanvasKey, egui::TextureHandle)>,
    /// mask textures (white where set, clear elsewhere; tinted when drawn), by the hash of the mask
    masks: BTreeMap<u64, egui::TextureHandle>,
    /// the pressed look of the frame being drawn
    pressed: Option<m::Pressed>,
    /// the icon palette of the frame being drawn
    icons: Option<m::IconPalette>,
    /// the look tokens of the elements of WG-6898 for the frame being drawn
    controls: Option<m::Controls>,
    /// the style's button padding (x, y) for the frame being drawn
    pad: Option<(f32, f32)>,
    /// the open dropdown (host state, changed only by input)
    drop: controls::DropState,
    /// the text a spin field being edited holds, by id
    drafts: BTreeMap<String, String>,
    /// the style last applied (the model's and egui's), rebuilt only when the frame's style changes
    style: Option<(m::Style, std::sync::Arc<egui::Style>)>,
    /// the title last reported by a frame
    pub title: Option<String>,
    /// canvas texture uploads (whole or partial) made since `take_uploads`, and the texels they carried (`telemetry`)
    uploads: (u32, u64),
    /// the places of this frame that have a tooltip, in drawing order (later is over earlier)
    hints: Vec<Hint>,
    /// what the tooltip is doing (`tooltips`)
    pub tip: TipState,
    /// the program clock of this frame in ms, set by the host before `draw`; the tooltip delay counts on it so a driven or
    /// replayed run shows a tip at the same frame as a live one (`None`: egui's own input time, as in `headless`)
    pub clock_ms: Option<i64>,
    /// the canvas a pointer press is held on, and the pixel last reported for it (`CanvasPointer` per sample, WG-6867)
    canvas_drag: Option<(String, (u32, u32))>,
    /// the host's surfaces (WG-6874), shared with the executor that writes them; `None` draws a surface node empty
    pub surfaces: Option<crate::command::Surfaces>,
    /// the tile textures of each surface shown, with the generation of the surface they hold
    surf_tex: BTreeMap<u32, (u64, Vec<Option<egui::TextureHandle>>)>,
    /// the checkerboard backdrop texture (2 x 2, repeated) and its two colours
    checker: Option<((Color32, Color32), egui::TextureHandle)>,
    /// the surface node a press is held on, the point last reported (thousandths of a pixel) and the buttons
    surface_drag: Option<(String, (i64, i64), u8)>,
    /// the surface node and point of the last hover report
    surface_hover: Option<(String, (i64, i64))>,
    /// the interactive nodes of the frame last drawn that are below the minimum control size, by name (`layoutcheck`,
    /// WG-6861): the host draws each in its own rectangle and reports it here and once on stderr, it does not grow it
    pub undersized: Vec<crate::layoutcheck::Finding>,
    /// the findings already written to stderr, so a node that stays undersized is reported once
    said: std::collections::BTreeSet<String>,
    /// the drawn rectangle of every addressed node of the frame last drawn, by canonical address (WG-6968)
    pub at_rects: BTreeMap<String, egui::Rect>,
    /// the addresses withheld this frame because two nodes hold them (a shipped build, owner decision Q6 d), and the
    /// frame they were computed for (its address and node count)
    pub withheld: std::collections::BTreeSet<String>,
    withheld_for: (usize, usize),
    /// the addresses of the scopes being drawn, innermost last
    scope: Vec<String>,
    /// the address of the node being drawn (its full address, and whether it is held, not withheld)
    cur: Option<(String, bool)>,
    /// the address of the node whose widget has keyboard focus, in the frame last drawn
    pub focused: Option<String>,
}

/// A place the pointer or the keyboard focus can rest on that has a tooltip (WG-6857).
struct Hint {
    key: u64,
    /// where the pointer counts as on it: its rectangle within the clip of the ui that drew it
    hit: egui::Rect,
    layer: egui::LayerId,
    label: String,
    tip: Tip,
    focused: bool,
    id: Option<egui::Id>,
}

/// The tooltip's state between frames: a function of the pointer, the input clock and the keys, so a replay of a trace
/// shows the same tooltips.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct TipState {
    /// the hint the tooltip is for
    pub target: Option<u64>,
    /// the input clock (ms) when the target was first rested on
    pub since_ms: i64,
    /// the explainer is shown instead of the tip
    pub expanded: bool,
    /// a press or a key hid it until the target changes
    pub suppressed: bool,
    /// what is drawn now: the tip or the explainer (None when nothing)
    pub shown: Option<Shown>,
    /// where it is drawn, in window points
    pub rect: Option<egui::Rect>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Shown { Tip, Explainer }

fn fnv(s: &str) -> u64 { s.bytes().fold(0xcbf29ce484222325u64, |h, b| (h ^ b as u64).wrapping_mul(0x100000001b3)) }

/// The key of a hint that has no id of its own: the hash of its label and tip, apart from every id.
fn anon_key(label: &str, tip: &Tip) -> u64 { (1u64 << 40) | (fnv(label) ^ fnv(&tip.tip).rotate_left(13) ^ fnv(&tip.help).rotate_left(29)) & 0xff_ffff_ffff }

pub const MENU_TITLE_BASE: u32 = 1_000_000;

/// What a canvas texture holds (`std.ui.Canvas`, WG-6837): the revision the program gave it, or for an unversioned
/// canvas (revision 0) the hash of its pixels and its size.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum CanvasKey { Revision(u64), Hash(u64) }

impl Layout {
    /// A layout that draws the surfaces of this store (the host's `effects.surfaces`).
    pub fn for_surfaces(s: crate::command::Surfaces) -> Layout { Layout { surfaces: Some(s), ..Layout::default() } }
    /// The canvas uploads made since the last call, as (uploads, texels).
    pub fn take_uploads(&mut self) -> (u32, u64) { std::mem::take(&mut self.uploads) }

    fn hint(&mut self, ui: &egui::Ui, key: u64, rect: egui::Rect, label: &Label, tip: &Tip, focused: bool, id: Option<egui::Id>) {
        let hit = rect.intersect(ui.clip_rect());
        self.hints.push(Hint { key, hit, layer: ui.layer_id(), label: label.as_str().to_string(), tip: tip.clone(), focused, id });
    }
    /// The size of what the layout keeps between frames (`telemetry`): widget rectangles, canvas textures by id and
    /// mask and glyph textures by content, with their texels.
    /// A `Button`, `Number` or `Field` below the minimum control size is reported by name, not enlarged.
    fn floor(&mut self, n: &Node, min: (f64, f64)) {
        if let Some(f) = crate::layoutcheck::undersized(n, min) {
            if self.said.insert(f.text.clone()) { eprintln!("noema-host: {f}"); }
            self.undersized.push(f);
        }
    }
    /// A text that does not fit its node on one line is reported by name, never wrapped or repaired (`layoutcheck`, WG-6898).
    fn text_floor(&mut self, ui: &egui::Ui, n: &Node) {
        let (Some(c), Some(pad)) = (self.controls.as_ref(), self.pad) else { return };
        let ctx = ui.ctx().clone();
        if let Some(f) = crate::layoutcheck::text_overflow(n, c, pad, &|t| controls::measure_with(&ctx, t)) {
            if self.said.insert(f.text.clone()) { eprintln!("noema-host: {f}"); }
            self.undersized.push(f);
        }
    }
    /// The address of a node drawn in the current scope, when it has one.
    fn address_of(&self, n: &Node) -> Option<String> {
        crate::address::describe(n).map(|(at, ..)| crate::address::join(self.scope.last().map(|s| s.as_str()).unwrap_or(""), &crate::address::segment(at)))
    }
    /// The address of the node being drawn, when it holds one this frame.
    fn live(&self) -> Option<&str> { self.cur.as_ref().filter(|(_, held)| *held).map(|(a, _)| a.as_str()) }
    /// The key of host state of the node `id` being drawn: its address, or `#id` for a node whose address is withheld.
    pub(crate) fn skey(&self, id: u32) -> String { self.live().map(str::to_string).unwrap_or_else(|| format!("#{id}")) }
    /// The tooltip key of the node `id` being drawn: the hash of its address, or its id when its address is withheld.
    pub(crate) fn hkey(&self, id: u32) -> u64 { self.live().map(|a| (1u64 << 62) | fnv(a) >> 2).unwrap_or(id as u64) }
    /// Record where the node `id` being drawn went: by id (the `ui:ID` targets) and by address, and give its widget the
    /// address as its accessibility author id (WG-6968, section 8).
    pub(crate) fn place(&mut self, ui: &egui::Ui, id: u32, r: egui::Rect, wid: Option<egui::Id>) {
        self.rects.insert(id, r);
        if let Some(a) = self.live().map(str::to_string) { self.place_at(ui, a, r, wid); }
    }
    /// Record where the place at address `a` went, and give its widget the address as its author id.
    pub(crate) fn place_at(&mut self, ui: &egui::Ui, a: String, r: egui::Rect, wid: Option<egui::Id>) {
        if self.withheld.contains(&a) { return; }
        if let Some(w) = wid {
            ui.ctx().accesskit_node_builder(w, |b| b.set_author_id(a.clone()));
            if ui.ctx().memory(|m| m.has_focus(w)) { self.focused = Some(a.clone()); }
        }
        self.at_rects.insert(a, r);
    }
    /// The scope prefix of the children of the node being drawn: its full address (also when withheld).
    pub(crate) fn enter(&mut self) -> bool {
        match &self.cur { Some((a, _)) => { self.scope.push(a.clone()); true } None => false }
    }
    pub(crate) fn leave(&mut self, entered: bool) { if entered { self.scope.pop(); } }
    /// The current scope prefix (`""` at the top).
    pub(crate) fn prefix(&self) -> String { self.scope.last().cloned().unwrap_or_default() }
    pub fn sizes(&self) -> crate::telemetry::Sizes {
        let texels = |t: &egui::TextureHandle| { let s = t.resolution(); (s[0] * s[1]) as u64 };
        vec![
            ("layout_rects", self.rects.len() as u64),
            ("layout_canvas_textures", self.canvases.len() as u64),
            ("layout_canvas_texels", self.canvases.values().map(|(_, t)| texels(t)).sum()),
            ("layout_icon_textures", self.masks.len() as u64),
            ("layout_icon_texels", self.masks.values().map(texels).sum()),
        ]
    }
}

fn color(c: m::Color) -> Color32 { Color32::from_rgba_unmultiplied(c.r, c.g, c.b, c.a) }

fn rect(r: m::Rect) -> egui::Rect {
    egui::Rect::from_min_size(Pos2::new(r.x as f32, r.y as f32), egui::vec2(r.w.max(0) as f32, r.h.max(0) as f32))
}

fn stroke(width: f64, c: m::Color) -> egui::Stroke { egui::Stroke::new(width as f32, color(c)) }

/// The name of the bold family `Font::Strong` draws in (`install_fonts`).
pub const STRONG_FAMILY: &str = "Strong";

/// The bold face of the proportional family, pinned in the host: Ubuntu Bold 0.83 from Canonical's official family
/// archive (`fonts/FONTS.md` records the source, the hashes and the licence).
static UBUNTU_BOLD: &[u8] = include_bytes!("../fonts/Ubuntu-B.ttf");

/// Adds the `Strong` family to a context's fonts: the bold face first, then the proportional list for glyphs it lacks.
/// Every host calls it once when it creates its context, before the first frame.
pub fn install_fonts(ctx: &egui::Context) {
    let mut defs = egui::FontDefinitions::default();
    defs.font_data.insert("Ubuntu-B".into(), std::sync::Arc::new(egui::FontData::from_static(UBUNTU_BOLD)));
    let mut fam = vec!["Ubuntu-B".to_string()];
    fam.extend(defs.families.get(&egui::FontFamily::Proportional).cloned().unwrap_or_default());
    defs.families.insert(egui::FontFamily::Name(STRONG_FAMILY.into()), fam);
    ctx.set_fonts(defs);
}

fn family(f: Font) -> egui::FontFamily {
    match f {
        Font::Proportional => egui::FontFamily::Proportional, Font::Monospace => egui::FontFamily::Monospace,
        Font::Strong => egui::FontFamily::Name(STRONG_FAMILY.into()),
    }
}

fn font_id(size: f64, f: Font) -> egui::FontId { egui::FontId::new(size as f32, family(f)) }

fn text_style_of(name: &str) -> egui::TextStyle {
    match name {
        "Small" => egui::TextStyle::Small,
        "Body" => egui::TextStyle::Body,
        "Monospace" => egui::TextStyle::Monospace,
        "Button" => egui::TextStyle::Button,
        "Heading" => egui::TextStyle::Heading,
        other => egui::TextStyle::Name(other.into()),
    }
}

fn visuals(v: &m::WidgetVisuals) -> egui::style::WidgetVisuals {
    egui::style::WidgetVisuals {
        bg_fill: color(v.bg_fill),
        weak_bg_fill: color(v.weak_bg_fill),
        bg_stroke: stroke(v.bg_stroke_width, v.bg_stroke),
        corner_radius: egui::CornerRadius::same(v.corner_radius),
        fg_stroke: stroke(v.fg_stroke_width, v.fg_stroke),
        expansion: v.expansion as f32,
    }
}

fn margin(x: f64) -> egui::Margin { egui::Margin::same(x.round().clamp(0.0, 127.0) as i8) }

/// Every field of `std.ui.Style` onto the egui field of the same meaning.  The frame is validated first (five
/// widget states).
pub fn apply_style(s: &m::Style) -> egui::Style {
    let mut st = egui::Style::default();
    let v = &mut st.visuals;
    v.dark_mode = s.dark_mode;
    v.panel_fill = color(s.panel_fill);
    v.window_fill = color(s.window_fill);
    v.window_stroke = stroke(s.window_stroke_width, s.window_stroke);
    v.faint_bg_color = color(s.faint_bg);
    v.extreme_bg_color = color(s.extreme_bg);
    v.text_edit_bg_color = Some(color(s.text_edit_bg));
    v.warn_fg_color = color(s.warn_fg);
    v.error_fg_color = color(s.error_fg);
    v.hyperlink_color = color(s.hyperlink);
    v.weak_text_color = Some(color(s.weak_text));
    v.selection.bg_fill = color(s.selection_bg);
    v.selection.stroke = stroke(s.selection_stroke_width, s.selection_stroke);
    v.widgets.noninteractive = visuals(&s.widgets[0]);
    v.widgets.inactive = visuals(&s.widgets[1]);
    v.widgets.hovered = visuals(&s.widgets[2]);
    v.widgets.active = visuals(&s.widgets[3]);
    v.widgets.open = visuals(&s.widgets[4]);
    let sp = &mut st.spacing;
    sp.item_spacing = egui::vec2(s.item_spacing_x as f32, s.item_spacing_y as f32);
    sp.button_padding = egui::vec2(s.button_padding_x as f32, s.button_padding_y as f32);
    sp.menu_margin = margin(s.menu_margin);
    sp.window_margin = margin(s.window_margin);
    sp.interact_size = egui::vec2(s.interact_size_x as f32, s.interact_size_y as f32);
    sp.icon_width = s.icon_width as f32;
    sp.icon_spacing = s.icon_spacing as f32;
    sp.scroll.bar_width = s.scroll_bar_width as f32;
    st.text_styles = s.text_styles.iter().map(|t| (text_style_of(&t.name), font_id(t.size, t.font))).collect();
    st.animation_time = s.animation_time as f32;
    st
}

fn rich(t: &m::Text) -> egui::RichText {
    egui::RichText::new(t.text.as_str()).font(font_id(t.size, t.font)).color(color(t.color))
}

fn info(r: &egui::Response, role: Role, label: &Label) {
    r.widget_info(|| WidgetInfo::labeled(role, true, label.as_str()));
}

fn align(a: Align) -> egui::Align {
    match a { Align::Start => egui::Align::Min, Align::Center => egui::Align::Center, Align::End => egui::Align::Max }
}

fn items(ui: &mut egui::Ui, is: &[MenuItem], prefix: &str, events: &mut Vec<Event>, layout: &mut Layout) {
    for it in is {
        match it {
            MenuItem::Entry { id, at, label, shortcut, enabled, checked, tip } => {
                let b = egui::Button::new(label.as_str()).shortcut_text(shortcut.as_str()).selected(*checked);
                let r = ui.add_enabled(*enabled, b);
                info(&r, Role::MenuItem, label);
                layout.rects.insert(*id, r.rect);
                layout.place_at(ui, crate::address::join(prefix, &crate::address::segment(at)), r.rect, Some(r.id));
                layout.hint(ui, layout.hkey(*id), r.rect, label, tip, false, Some(r.id));
                if r.clicked() {
                    events.push(Event::MenuPick(*id));
                    ui.close();
                }
            }
            MenuItem::Separator => { ui.separator(); }
            MenuItem::Sub { name, label, items: sub, tip } => {
                let me = crate::address::join(prefix, name);
                let r = ui.menu_button(label.as_str(), |ui| items(ui, sub, &me, events, layout));
                layout.place_at(ui, me, r.response.rect, Some(r.response.id));
                layout.hint(ui, anon_key(label.as_str(), tip), r.response.rect, label, tip, false, Some(r.response.id));
            }
        }
    }
}

fn hash(px: &[u32]) -> u64 {
    px.iter().fold(0xcbf29ce484222325u64, |h, p| (h ^ *p as u64).wrapping_mul(0x100000001b3))
}

fn texel(p: u32) -> Color32 { Color32::from_rgba_unmultiplied(p as u8, (p >> 8) as u8, (p >> 16) as u8, (p >> 24) as u8) }

/// The texture of canvas `id` for this frame.  An unversioned canvas (revision 0) is uploaded whole when its pixels or
/// size differ from what the texture holds.  A versioned canvas uploads nothing while its revision is the one held; when
/// the texture holds revision `revision - 1` at the same size, only the damaged rectangle is uploaded; otherwise the
/// whole canvas (`std.ui.Canvas`, WG-6837).  The rectangle was checked against the size by `Frame::validate`.
fn canvas_texture(ui: &egui::Ui, layout: &mut Layout, id: u32, w: u32, h: u32, pixels: &[u32], revision: u64, d: m::Rect) -> egui::TextureId {
    let size = [w as usize, h as usize];
    let ck = layout.skey(id);
    let held = layout.canvases.get(&ck).map(|(k, t)| (*k, t.resolution() == size));
    let key = if revision == 0 { CanvasKey::Hash(hash(pixels) ^ ((w as u64) << 32) ^ h as u64) } else { CanvasKey::Revision(revision) };
    match held {
        Some((k, true)) if k == key => {}
        Some((CanvasKey::Revision(r), true)) if revision >= 2 && r == revision - 1 => {
            let (x, y, dw, dh) = (d.x as usize, d.y as usize, d.w as usize, d.h as usize);
            let tex = &mut layout.canvases.get_mut(&ck).expect("held").1;
            if dw > 0 && dh > 0 {
                let mut part = Vec::with_capacity(dw * dh);
                for row in y..y + dh { part.extend(pixels[row * size[0] + x..row * size[0] + x + dw].iter().map(|p| texel(*p))); }
                tex.set_partial([x, y], egui::ColorImage::new([dw, dh], part), egui::TextureOptions::NEAREST);
                layout.uploads.0 += 1;
                layout.uploads.1 += (dw * dh) as u64;
            }
            layout.canvases.get_mut(&ck).expect("held").0 = key;
        }
        _ => {
            let rgba: Vec<Color32> = pixels.iter().map(|p| texel(*p)).collect();
            let tex = ui.ctx().load_texture(format!("noema-canvas-{ck}"), egui::ColorImage::new(size, rgba), egui::TextureOptions::NEAREST);
            layout.canvases.insert(ck.clone(), (key, tex));
            layout.uploads.0 += 1;
            layout.uploads.1 += (w as u64) * (h as u64);
        }
    }
    layout.canvases[&ck].1.id()
}

/// The pointer events of a canvas this frame (WG-6867): every pointer sample the frame received while a press that
/// began on the canvas is held, not only the frame's last position, as `CanvasPointer` with `down` (the press and
/// each move to another pixel), then the release with `down` false.  A frame holds the samples the mouse reported
/// since the last one (several at a mouse's report rate); a program that draws a stroke joins consecutive samples, so
/// a slow frame no longer turns a curve into straight segments between frame positions.  Whether the press is on
/// the canvas is egui's hit test (`is_pointer_button_down_on`); the samples are the frame's own pointer events.
fn canvas_pointer(ui: &egui::Ui, layout: &mut Layout, resp: &egui::Response, id: u32, pixel: impl Fn(Pos2) -> (u32, u32),
                  events: &mut Vec<Event>) {
    let ck = layout.skey(id);
    let held = layout.canvas_drag.as_ref().filter(|(c, _)| *c == ck).map(|(_, last)| *last);
    let pressed_here = resp.is_pointer_button_down_on();
    if held.is_none() && !pressed_here && !resp.drag_stopped() && !resp.clicked() { return; }
    let mut last = held;
    // the modifiers held this frame (Shift for a line, and so on), as one sample of a frame reports them
    let mods = mods_of(ui.input(|i| i.modifiers));
    let out = |p: (u32, u32), down: bool, events: &mut Vec<Event>| events.push(Event::CanvasPointer { id, x: p.0, y: p.1, down, mods });
    let mut released = false;
    ui.input(|i| {
        for e in &i.events {
            match e {
                egui::Event::PointerButton { pos, pressed: true, .. } if last.is_none() && pressed_here => {
                    let p = pixel(*pos);
                    out(p, true, events);
                    last = Some(p);
                }
                egui::Event::PointerMoved(pos) if last.is_some() => {
                    let p = pixel(*pos);
                    if last != Some(p) { out(p, true, events); last = Some(p); }
                }
                egui::Event::PointerButton { pos, pressed: false, .. } if last.is_some() => {
                    out(pixel(*pos), false, events);
                    last = None;
                    released = true;
                }
                _ => {}
            }
        }
    });
    // a press egui saw without its event in this frame's input (held from before, or a click): report it where egui puts it
    if last.is_none() && !released && pressed_here {
        if let Some(pos) = resp.interact_pointer_pos() { let p = pixel(pos); out(p, true, events); last = Some(p); }
    }
    // a drag egui ended without a release event (the pointer left the window, focus was lost)
    if last.is_some() && !pressed_here && (resp.drag_stopped() || resp.clicked() || !ui.input(|i| i.pointer.any_down())) {
        let p = resp.interact_pointer_pos().map(&pixel).or(last).unwrap_or((0, 0));
        out(p, false, events);
        last = None;
    }
    layout.canvas_drag = last.map(|l| (ck, l));
}

/// Upload what changed of surface `sid` since the last frame (only the damaged rectangle of each tile, WG-6874,
/// docs/design/app-runtime.md 6.2) and return its size and its tiles as (texture, x, y, w, h) in surface pixels.
fn surface_tiles(ui: &egui::Ui, layout: &mut Layout, sid: u32) -> Option<(u32, u32, Vec<(egui::TextureId, u32, u32, u32, u32)>)> {
    use crate::command::TILE;
    let store = layout.surfaces.clone()?;
    let mut st = store.borrow_mut();
    let s = st.map.get_mut(&sid)?;
    let (tx, n) = (s.tiles_x(), (s.tiles_x() * s.tiles_y()) as usize);
    let held = layout.surf_tex.entry(sid).or_insert((0, Vec::new()));
    if held.0 != s.gen || held.1.len() != n { *held = (s.gen, vec![None; n]); }
    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        let (bx, by) = ((i as u32 % tx) * TILE, (i as u32 / tx) * TILE);
        let (tw, th) = (TILE.min(s.w - bx), TILE.min(s.h - by));
        let part = |x0: u32, y0: u32, x1: u32, y1: u32| {
            let mut px = Vec::with_capacity(((x1 - x0) * (y1 - y0)) as usize);
            for y in by + y0..by + y1 {
                let o = (y * s.w + bx) as usize;
                px.extend(s.px[o + x0 as usize..o + x1 as usize].iter().map(|p| texel(*p)));
            }
            egui::ColorImage::new([(x1 - x0) as usize, (y1 - y0) as usize], px)
        };
        match (&mut held.1[i], s.dirty[i]) {
            (None, _) => {
                held.1[i] = Some(ui.ctx().load_texture(format!("noema-surface-{sid}-{i}"), part(0, 0, tw, th), egui::TextureOptions::NEAREST));
            }
            (Some(t), Some((x0, y0, x1, y1))) => t.set_partial([x0 as usize, y0 as usize], part(x0, y0, x1, y1), egui::TextureOptions::NEAREST),
            (Some(_), None) => {}
        }
        s.dirty[i] = None;
        out.push((held.1[i].as_ref().expect("uploaded").id(), bx, by, tw, th));
    }
    Some((s.w, s.h, out))
}

fn button_bit(b: egui::PointerButton) -> u8 {
    match b { egui::PointerButton::Primary => 1, egui::PointerButton::Secondary => 2, egui::PointerButton::Middle => 4, _ => 8 }
}

/// The pointer events of a surface node this frame (WG-6874, docs/design/app-runtime.md 6.4): as `canvas_pointer`,
/// every sample of a held press, in thousandths of a surface pixel, with the phase, the buttons and the scale; and,
/// with `hover`, one phase-3 report a frame when the pointer moved over the node without a press.
fn surface_pointer(ui: &egui::Ui, layout: &mut Layout, resp: &egui::Response, id: u32, at: impl Fn(Pos2) -> (i64, i64),
                   scale: u32, hover: bool, events: &mut Vec<Event>) {
    let sk = layout.skey(id);
    let held = layout.surface_drag.as_ref().filter(|(s, ..)| *s == sk).map(|(_, p, b)| (*p, *b));
    let pressed_here = resp.is_pointer_button_down_on();
    let mods = mods_of(ui.input(|i| i.modifiers));
    let out = |p: (i64, i64), phase: u8, buttons: u8, events: &mut Vec<Event>| {
        events.push(Event::SurfacePointer { id, x: p.0, y: p.1, phase, buttons, mods, scale })
    };
    let mut last = held;
    let mut released = false;
    if held.is_some() || pressed_here || resp.drag_stopped() || resp.clicked() {
        ui.input(|i| {
            for e in &i.events {
                match e {
                    egui::Event::PointerButton { pos, button, pressed: true, .. } if last.is_none() && pressed_here => {
                        let (p, b) = (at(*pos), button_bit(*button));
                        out(p, 0, b, events);
                        last = Some((p, b));
                    }
                    egui::Event::PointerMoved(pos) if last.is_some() => {
                        let (p, (lp, b)) = (at(*pos), last.expect("held"));
                        if p != lp { out(p, 1, b, events); last = Some((p, b)); }
                    }
                    egui::Event::PointerButton { pos, pressed: false, .. } if last.is_some() => {
                        out(at(*pos), 2, last.expect("held").1, events);
                        last = None;
                        released = true;
                    }
                    _ => {}
                }
            }
        });
        if last.is_none() && !released && pressed_here {
            if let Some(pos) = resp.interact_pointer_pos() { let p = at(pos); out(p, 0, 1, events); last = Some((p, 1)); }
        }
        if last.is_some() && !pressed_here && (resp.drag_stopped() || resp.clicked() || !ui.input(|i| i.pointer.any_down())) {
            let (lp, b) = last.expect("held");
            out(resp.interact_pointer_pos().map(&at).unwrap_or(lp), 2, b, events);
            last = None;
        }
    }
    layout.surface_drag = last.map(|(p, b)| (sk.clone(), p, b));
    if hover && last.is_none() && !released && resp.hovered() {
        if let Some(pos) = ui.input(|i| i.pointer.hover_pos()) {
            let p = at(pos);
            if layout.surface_hover.as_ref() != Some(&(sk.clone(), p)) { out(p, 3, 0, events); layout.surface_hover = Some((sk.clone(), p)); }
        }
    }
}

/// The scale at which a `sw` x `sh` surface fits a `w` x `h` node with `margin` points free on each side (WG-6983,
/// docs/design/app-runtime.md 6.3): the fit is `min(avail_w / sw, avail_h / sh)` over the node less the margins, floored
/// to thousandths; `Exact` is that; `Steps` is the largest whole number not above it when it is 1 or more, else the largest
/// of 1/2, 1/4, 1/8, 1/16 not above it (1/16 when it is below that).  A node with no room left gives `0.0`.
pub fn fit_scale(w: i32, h: i32, sw: u32, sh: u32, snap: m::Snap, margin: u32) -> f64 {
    let free = |len: i32| (len as i64 - 2 * margin as i64).max(0);
    let thousandths = |avail: i64, s: u32| avail * 1000 / s.max(1) as i64;
    let fit = thousandths(free(w), sw).min(thousandths(free(h), sh));
    match snap {
        m::Snap::Exact => fit as f64 / 1000.0,
        m::Snap::Steps if fit >= 1000 => (fit / 1000) as f64,
        m::Snap::Steps => [500, 250, 125].iter().find(|s| fit >= **s).map_or(0.0625, |s| *s as f64 / 1000.0),
    }
}

/// Where a surface node shows surface pixel (0, 0), in points, and the points one pixel covers: the zoom (`ZoomFit`:
/// `fit_scale` of the node) with the surface point `cx, cy` (thousandths) at the centre of the node.  The window and the
/// scripts that aim at surface pixels use this one function.
pub fn surface_geometry(r: m::Rect, view: &m::SurfaceView, sw: u32, sh: u32) -> (f64, f64, f64) {
    let scale = match view.zoom {
        m::Zoom::Fit { snap, margin } => fit_scale(r.w, r.h, sw, sh, snap, margin),
        m::Zoom::Scale(k) => k as f64 / 1000.0,
    };
    let scale = if scale.is_finite() && scale > 0.0 { scale } else { 1.0 };
    let (mx, my) = (r.x as f64 + r.w as f64 / 2.0, r.y as f64 + r.h as f64 / 2.0);
    (mx - view.cx as f64 / 1000.0 * scale, my - view.cy as f64 / 1000.0 * scale, scale)
}

/// Draw a `Surface` node (WG-6874, docs/design/app-runtime.md 6.3) and report its pointer events.
fn surface_node(ui: &mut egui::Ui, layout: &mut Layout, id: u32, r: m::Rect, label: &m::Label, view: &m::SurfaceView,
                overlay: &[m::Mark], tip: &m::Tip, events: &mut Vec<Event>) {
    let rr = rect(r);
    let resp = ui.interact(rr, ui.scope_id().with(("noema-surface", id)), Sense::click_and_drag());
    info(&resp, Role::Image, label);
    layout.place(ui, id, rr, Some(resp.id));
    layout.hint(ui, layout.hkey(id), rr, label, tip, resp.has_focus(), Some(resp.id));
    let base = surface_tiles(ui, layout, view.surface);
    let (sw, sh) = base.as_ref().map(|b| (b.0, b.1)).unwrap_or((1, 1));
    let (ox, oy, scale) = surface_geometry(r, view, sw, sh);
    let milli = (scale * 1000.0).round().clamp(1.0, u32::MAX as f64) as u32;
    let pt = |x: f64, y: f64| Pos2::new((ox + x * scale) as f32, (oy + y * scale) as f32);
    let painter = ui.painter_at(rr);
    let full = egui::Rect::from_min_max(pt(0.0, 0.0), pt(sw as f64, sh as f64));
    let uv = egui::Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0));
    if let (Some((a, b, cell)), true) = (view.backdrop, base.is_some()) {
        // a 2 x 2 texture repeated: one texel per cell, the first colour at the surface's top left
        let (a, b) = (color(a), color(b));
        let tex = match &layout.checker {
            Some((k, t)) if *k == (a, b) => t.id(),
            _ => {
                let t = ui.ctx().load_texture("noema-checker", egui::ColorImage::new([2, 2], vec![a, b, b, a]), egui::TextureOptions::NEAREST_REPEAT);
                let id = t.id();
                layout.checker = Some(((a, b), t));
                id
            }
        };
        let n = 2.0 * cell as f32;
        painter.image(tex, full, egui::Rect::from_min_max(Pos2::ZERO, Pos2::new(full.width() / n, full.height() / n)), Color32::WHITE);
    }
    let clip = painter.clip_rect();
    let mut layers = vec![base];
    for l in &view.layers { layers.push(surface_tiles(ui, layout, *l)); }
    for (_, _, tiles) in layers.iter().flatten() {
        for (tex, x, y, w, h) in tiles {
            let tr = egui::Rect::from_min_max(pt(*x as f64, *y as f64), pt((*x + *w) as f64, (*y + *h) as f64));
            if tr.intersects(clip) { painter.image(*tex, tr, uv, Color32::WHITE); }
        }
    }
    let cells = |x: i64, y: i64, w: u32, h: u32, bits: &[u8], c: Color32| {
        for (k, b) in bits.iter().enumerate() {
            if *b != 1 { continue; }
            let (cx, cy) = (x + (k as u32 % w) as i64, y + (k as u32 / w) as i64);
            painter.rect_filled(egui::Rect::from_min_max(pt(cx as f64, cy as f64), pt((cx + 1) as f64, (cy + 1) as f64)), 0.0, c);
        }
        let _ = h;
    };
    for mk in overlay {
        match mk {
            m::Mark::Line { x0, y0, x1, y1, width, color: c } => {
                painter.line_segment([pt(*x0 as f64 / 1000.0, *y0 as f64 / 1000.0), pt(*x1 as f64 / 1000.0, *y1 as f64 / 1000.0)], stroke(*width, *c));
            }
            m::Mark::Rect { x, y, w, h, width, color: c } => {
                let rr2 = egui::Rect::from_min_max(pt(*x as f64 / 1000.0, *y as f64 / 1000.0), pt((*x + *w) as f64 / 1000.0, (*y + *h) as f64 / 1000.0));
                painter.rect_stroke(rr2, 0.0, stroke(*width, *c), egui::StrokeKind::Outside);
            }
            m::Mark::Cells { x, y, w, h, bits, color: c } => cells(*x as i64, *y as i64, *w, *h, bits, color(*c)),
        }
    }
    let at = |p: Pos2| (((p.x as f64 - ox) / scale * 1000.0).floor() as i64, ((p.y as f64 - oy) / scale * 1000.0).floor() as i64);
    if resp.hovered() {
        if let Some(p) = ui.input(|i| i.pointer.hover_pos()) {
            match &view.cursor {
                m::Cursor::None => {}
                m::Cursor::Cross => {
                    let s = egui::Stroke::new(1.0, Color32::WHITE);
                    painter.line_segment([p - egui::vec2(6.0, 0.0), p + egui::vec2(6.0, 0.0)], s);
                    painter.line_segment([p - egui::vec2(0.0, 6.0), p + egui::vec2(0.0, 6.0)], s);
                }
                m::Cursor::Outline(mask, dx, dy) => {
                    let (px, py) = at(p);
                    cells(px.div_euclid(1000) + *dx as i64, py.div_euclid(1000) + *dy as i64, mask.w, mask.h, &mask.bits, Color32::from_rgba_unmultiplied(255, 255, 255, 160));
                }
            }
        }
    }
    surface_pointer(ui, layout, &resp, id, at, milli, view.hover, events);
}

fn mask_texture(ui: &egui::Ui, layout: &mut Layout, k: &m::Mask) -> egui::TextureId {
    let key = k.bits.iter().fold(0xcbf29ce484222325u64 ^ ((k.w as u64) << 32) ^ k.h as u64, |h, b| (h ^ *b as u64).wrapping_mul(0x100000001b3));
    layout.masks.entry(key).or_insert_with(|| {
        let px: Vec<Color32> = k.bits.iter().map(|b| if *b == 1 { Color32::WHITE } else { Color32::TRANSPARENT }).collect();
        ui.ctx().load_texture(format!("noema-mask-{key:016x}"), egui::ColorImage::new([k.w as usize, k.h as usize], px), egui::TextureOptions::NEAREST)
    }).id()
}

/// The glyph's texture in a state: each cell one texel in its slot's colour, nearest-sampled, so each cell is a solid
/// block scaled to the rectangle with no smoothing.  Cached by the glyph and the colours it resolves to.
fn glyph_texture(ui: &egui::Ui, layout: &mut Layout, g: &m::Glyph, pal: &m::IconPalette, st: m::IconState) -> egui::TextureId {
    let px = g.pixels(pal, st);
    let key = px.iter().fold(0xcbf29ce484222325u64 ^ ((g.w as u64) << 32) ^ g.h as u64, |h, p| {
        p.iter().fold(h, |h, b| (h ^ *b as u64).wrapping_mul(0x100000001b3))
    });
    layout.masks.entry(key).or_insert_with(|| {
        let px: Vec<Color32> = px.iter().map(|p| Color32::from_rgba_unmultiplied(p[0], p[1], p[2], p[3])).collect();
        ui.ctx().load_texture(format!("noema-glyph-{key:016x}"), egui::ColorImage::new([g.w as usize, g.h as usize], px), egui::TextureOptions::NEAREST)
    }).id()
}

fn paint_glyph(ui: &egui::Ui, layout: &mut Layout, r: egui::Rect, g: &m::Glyph, st: m::IconState) {
    if g.w == 0 || g.h == 0 { return; }
    let Some(pal) = layout.icons.clone() else { return };
    let tex = glyph_texture(ui, layout, g, &pal, st);
    ui.painter().image(tex, r, uv(), Color32::WHITE);
}

fn uv() -> egui::Rect { egui::Rect::from_min_max(Pos2::ZERO, Pos2::new(1.0, 1.0)) }

/// The mask scaled to the rectangle with no smoothing: the set pixels in `tint`.
fn paint_mask(ui: &egui::Ui, layout: &mut Layout, r: egui::Rect, k: &m::Mask, tint: Color32) {
    if k.w == 0 || k.h == 0 { return; }
    let tex = mask_texture(ui, layout, k);
    ui.painter().image(tex, r, uv(), tint);
}

/// The pressed look over a button's rectangle: the fill, then the inset edge (top row and left column dark, the
/// top-right and bottom-left corners included; bottom row and right column light).  `Style.pressed`, owner decision B1.
fn paint_pressed(ui: &egui::Ui, r: egui::Rect, p: &m::Pressed) {
    let e = (p.edge_width as f32).min(r.width() / 2.0).min(r.height() / 2.0).max(0.0);
    let pt = ui.painter();
    pt.rect_filled(r, 0.0, color(p.fill));
    if e <= 0.0 { return; }
    let (x0, y0, x1, y1) = (r.min.x, r.min.y, r.max.x, r.max.y);
    let fill = |a: Pos2, b: Pos2, c| pt.rect_filled(egui::Rect::from_min_max(a, b), 0.0, color(c));
    fill(Pos2::new(x0 + e, y1 - e), Pos2::new(x1, y1), p.edge_light);
    fill(Pos2::new(x1 - e, y0 + e), Pos2::new(x1, y1 - e), p.edge_light);
    fill(Pos2::new(x0, y0), Pos2::new(x1, y0 + e), p.edge_dark);
    fill(Pos2::new(x0, y0), Pos2::new(x0 + e, y1), p.edge_dark);
}

/// A field is committed when it loses focus (Enter, Tab or a click elsewhere) and Escape was not what ended the edit.
fn committed(ui: &egui::Ui, resp: &egui::Response) -> bool {
    resp.lost_focus() && !ui.input(|i| i.key_pressed(egui::Key::Escape))
}

/// Draw nodes in order.  An addressed node is drawn in a child `Ui` whose id is salted with its address, so the egui
/// ids of its widgets (focus, press, open state) follow the node, not its position in the frame (WG-6968).
fn nodes(ui: &mut egui::Ui, ns: &[Node], events: &mut Vec<Event>, layout: &mut Layout) {
    for n in ns {
        let here = layout.address_of(n).map(|a| { let held = !layout.withheld.contains(&a); (a, held) });
        layout.cur = here.clone();
        match here {
            Some((a, true)) => {
                let mut child = ui.new_child(egui::UiBuilder::new().id_salt(&a).max_rect(ui.max_rect()));
                child.set_clip_rect(ui.clip_rect());
                node(&mut child, n, events, layout);
            }
            _ => node(ui, n, events, layout),
        }
    }
}

fn node(ui: &mut egui::Ui, n: &Node, events: &mut Vec<Event>, layout: &mut Layout) {
    layout.text_floor(ui, n);
    if controls::draw(ui, n, events, layout) { return; }
    match n {
        Node::Fill(r, c) => { ui.painter().rect_filled(rect(*r), 0.0, color(*c)); }
        Node::Border(r, w, c) => {
            ui.painter().rect_stroke(rect(*r), 0.0, stroke(*w, *c), egui::StrokeKind::Inside);
        }
        Node::Line { x0, y0, x1, y1, width, color: c } => {
            ui.painter().line_segment(
                [Pos2::new(*x0 as f32, *y0 as f32), Pos2::new(*x1 as f32, *y1 as f32)], stroke(*width, *c));
        }
        Node::Text { rect: r, text, h, v } | Node::NamedText { rect: r, text, h, v, .. } => {
            let r = rect(*r);
            let pick = |a: Align, lo: f32, hi: f32| match a {
                Align::Start => lo, Align::Center => (lo + hi) / 2.0, Align::End => hi,
            };
            let pos = Pos2::new(pick(*h, r.min.x, r.max.x), pick(*v, r.min.y, r.max.y));
            ui.painter().text(pos, egui::Align2([align(*h), align(*v)]), text.text.as_str(),
                font_id(text.size, text.font), color(text.color));
        }
        Node::Button { id, rect: r, label, text, enabled, selected, tip, .. } => {
            layout.floor(n, (ui.spacing().interact_size.x as f64, ui.spacing().interact_size.y as f64));
            let rr = rect(*r);
            let look = layout.pressed.clone();
            let mut pressed = None;
            let resp = ui.put(rr, |ui: &mut egui::Ui| {
                // egui settles a press at the start of the pass, so whether the button is held now is known before
                // it is drawn: held, it is drawn in the pressed look (owner decision B1) under the id the button
                // has at rest, so the press still becomes a click on release
                // the node's rectangle is its size: egui's own minimum control size does not apply (`layoutcheck`)
                ui.spacing_mut().interact_size = egui::Vec2::ZERO;
                let wid = ui.next_auto_id();
                let held = *enabled && ui.is_enabled()
                    && ui.ctx().read_response(wid).is_some_and(|r| r.is_pointer_button_down_on());
                match look.filter(|_| held) {
                    Some(p) => {
                        let (_, at) = ui.allocate_space(rr.size());
                        pressed = Some(p);
                        ui.interact(at, wid, Sense::click())
                    }
                    None => ui.add_enabled(*enabled, egui::Button::new(rich(text)).selected(*selected).min_size(rr.size())),
                }
            });
            info(&resp, Role::Button, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            if let Some(p) = pressed {
                paint_pressed(ui, rr, &p);
                let o = egui::vec2(p.offset as f32, p.offset as f32);
                let fg = ui.style().visuals.widgets.active.text_color();
                ui.painter().with_clip_rect(rr.intersect(ui.clip_rect())).text(rr.center() + o, egui::Align2::CENTER_CENTER,
                    text.text.as_str(), font_id(text.size, text.font), fg);
            }
            if let Some(c) = click_info(ui, &resp) { events.push(Event::Click(*id, keyed(c, n))); }
        }
        Node::Icon(r, k, c) => paint_mask(ui, layout, rect(*r), k, color(*c)),
        Node::IconButton { id, rect: r, label, mask, enabled, selected, tip, .. } => {
            let rr = rect(*r);
            let resp = ui.put(rr, |ui: &mut egui::Ui| {
                ui.add_enabled_ui(*enabled, |ui| ui.allocate_exact_size(rr.size(), Sense::click()).1).inner
            });
            info(&resp, Role::Button, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let pressed = layout.pressed.clone().filter(|_| *enabled && resp.is_pointer_button_down_on());
            // the mask is centred at its own size (or the rectangle's, when it is smaller)
            let (mw, mh) = ((mask.w as f32).min(rr.width()), (mask.h as f32).min(rr.height()));
            let at = |o: f32| egui::Rect::from_min_size(
                Pos2::new((rr.min.x + (rr.width() - mw) / 2.0).floor() + o, (rr.min.y + (rr.height() - mh) / 2.0).floor() + o),
                egui::vec2(mw, mh));
            match pressed {
                Some(p) => {
                    paint_pressed(ui, rr, &p);
                    let fg = ui.style().visuals.widgets.active.text_color();
                    paint_mask(ui, layout, at(p.offset as f32), mask, fg);
                }
                None => {
                    // the button's own state, as egui draws a button: open (selected), hovered, inactive or disabled
                    let v = if !*enabled { ui.style().visuals.widgets.noninteractive }
                        else if *selected { ui.style().visuals.widgets.open }
                        else { *ui.style().interact(&resp) };
                    let fr = rr.expand(v.expansion);
                    ui.painter().rect(fr, v.corner_radius, v.weak_bg_fill, v.bg_stroke, egui::StrokeKind::Inside);
                    paint_mask(ui, layout, at(0.0), mask, v.text_color());
                }
            }
            if let Some(c) = click_info(ui, &resp) { events.push(Event::Click(*id, keyed(c, n))); }
        }
        Node::GlyphIcon(r, g, st) => paint_glyph(ui, layout, rect(*r), g, *st),
        Node::GlyphButton { id, rect: r, label, glyph, enabled, selected, tip, .. } => {
            let rr = rect(*r);
            let resp = ui.put(rr, |ui: &mut egui::Ui| {
                ui.add_enabled_ui(*enabled, |ui| ui.allocate_exact_size(rr.size(), Sense::click()).1).inner
            });
            info(&resp, Role::Button, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let held = *enabled && resp.is_pointer_button_down_on();
            let pressed = layout.pressed.clone().filter(|_| held);
            // the glyph is centred at its own size (or the rectangle's, when it is smaller)
            let (gw, gh) = ((glyph.w as f32).min(rr.width()), (glyph.h as f32).min(rr.height()));
            let at = |o: f32| egui::Rect::from_min_size(
                Pos2::new((rr.min.x + (rr.width() - gw) / 2.0).floor() + o, (rr.min.y + (rr.height() - gh) / 2.0).floor() + o),
                egui::vec2(gw, gh));
            // the state: disabled, else pressed (held or selected), else hover, else rest
            let st = if !*enabled { m::IconState::Disabled }
                else if held || *selected { m::IconState::Pressed }
                else if resp.hovered() { m::IconState::Hover }
                else { m::IconState::Rest };
            match pressed {
                Some(p) => {
                    paint_pressed(ui, rr, &p);
                    paint_glyph(ui, layout, at(p.offset as f32), glyph, st);
                }
                None => {
                    let v = if !*enabled { ui.style().visuals.widgets.noninteractive }
                        else if *selected { ui.style().visuals.widgets.open }
                        else { *ui.style().interact(&resp) };
                    let fr = rr.expand(v.expansion);
                    ui.painter().rect(fr, v.corner_radius, v.weak_bg_fill, v.bg_stroke, egui::StrokeKind::Inside);
                    paint_glyph(ui, layout, at(0.0), glyph, st);
                }
            }
            if let Some(c) = click_info(ui, &resp) { events.push(Event::Click(*id, keyed(c, n))); }
        }
        Node::Number { id, rect: r, label, value, min, max, tip, .. } => {
            layout.floor(n, (ui.spacing().interact_size.x as f64, ui.spacing().interact_size.y as f64));
            let mut v = *value;
            let resp = ui.put(rect(*r), |ui: &mut egui::Ui| {
                ui.spacing_mut().interact_size = egui::Vec2::ZERO;
                ui.add(egui::DragValue::new(&mut v).range(*min..=*max))
            });
            resp.widget_info(|| WidgetInfo {
                label: Some(label.as_str().to_string()),
                ..WidgetInfo::drag_value(true, *value as f64)
            });
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            if resp.changed() && v != *value { events.push(Event::NumberChanged(*id, v)); }
            if committed(ui, &resp) { events.push(Event::NumberCommitted(*id, v)); }
        }
        Node::Field { id, rect: r, label, value, tip, .. } => {
            layout.floor(n, (ui.spacing().interact_size.x as f64, ui.spacing().interact_size.y as f64));
            let mut s = value.clone();
            // A field is its whole rectangle with its text centred across it and padded by the frame's
            // `Controls.pad_x`, like a face, so the text of a field and a plain value beside it can share one
            // left line (WG-6997); egui's default draws the text at the top of a box only as high as the text.
            let pad = layout.controls.as_ref().map(|c| c.pad_x as f32);
            let resp = ui.put(rect(*r), |ui: &mut egui::Ui| {
                ui.spacing_mut().interact_size = egui::Vec2::ZERO;
                let mut te = egui::TextEdit::singleline(&mut s)
                    .desired_width(r.w.max(0) as f32)
                    .min_size(egui::vec2(r.w.max(0) as f32, r.h.max(0) as f32))
                    .vertical_align(egui::Align::Center);
                if let Some(p) = pad { te = te.margin(egui::Margin::symmetric(p as i8, 2)); }
                ui.add(te)
            });
            resp.widget_info(|| WidgetInfo {
                label: Some(label.as_str().to_string()),
                ..WidgetInfo::text_edit(true, value.as_str(), value.as_str(), "")
            });
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            if resp.changed() && s != *value { events.push(Event::TextChanged(*id, s.clone())); }
            if committed(ui, &resp) { events.push(Event::FieldCommitted(*id, s)); }
        }
        Node::Canvas { id, rect: r, label, w, h, pixels, revision, damage, tip, .. } => {
            let tex_id = canvas_texture(ui, layout, *id, *w, *h, pixels, *revision, *damage);
            let rr = rect(*r);
            let resp = ui.put(rr, egui::Image::new((tex_id, rr.size())).sense(Sense::click_and_drag()));
            info(&resp, Role::Image, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let pixel = |pos: Pos2| {
                let fx = ((pos.x - rr.min.x) / rr.width().max(1.0) * *w as f32).floor().max(0.0);
                let fy = ((pos.y - rr.min.y) / rr.height().max(1.0) * *h as f32).floor().max(0.0);
                (fx.min(w.saturating_sub(1) as f32) as u32, fy.min(h.saturating_sub(1) as f32) as u32)
            };
            canvas_pointer(ui, layout, &resp, *id, pixel, events);
        }
        Node::Surface { id, rect: r, label, view, overlay, tip, .. } => surface_node(ui, layout, *id, *r, label, view, overlay, tip, events),
        Node::Hint { rect: r, label, tip } => {
            let rr = rect(*r);
            let resp = ui.interact(rr, ui.scope_id().with(("noema-hint", anon_key(label.as_str(), tip), r.x, r.y)), Sense::hover());
            info(&resp, Role::GenericContainer, label);
            layout.hint(ui, anon_key(label.as_str(), tip) ^ ((r.x as u64) << 8) ^ ((r.y as u64) << 24) & 0xff_ffff_ffff, rr, label, tip, false, Some(resp.id));
        }
        Node::Clip(r, children) => {
            let rr = rect(*r);
            let mut child = ui.new_child(egui::UiBuilder::new().max_rect(rr));
            child.set_clip_rect(rr.intersect(ui.clip_rect()));
            nodes(&mut child, children, events, layout);
        }
        Node::Panel { .. } | Node::FaceButton { .. } | Node::CellButton { .. } | Node::Tab { .. } | Node::Dropdown { .. } | Node::Checkbox { .. }
        | Node::Spin { .. } | Node::Slider { .. } | Node::Image { .. } | Node::Region { .. } | Node::Group { .. }
        | Node::Scoped { .. } | Node::TabStrip { .. } => {}
        Node::MenuBar(r, menus) => {
            let mut child = ui.new_child(egui::UiBuilder::new().max_rect(rect(*r)));
            // The row of titles is the rectangle: egui's menu bar lays its row out at the frame's control height
            // before its own style applies, which centred shorter titles below the rectangle's top, so the row
            // takes the rectangle's height first, and nothing of it paints outside the rectangle (WG-6997).
            child.spacing_mut().interact_size.y = rect(*r).height();
            child.set_clip_rect(rect(*r).intersect(ui.clip_rect()));
            // A menu title is a control of the frame: its padding is the frame's `Controls.pad_x`, like every face,
            // and the titles are laid edge to edge, so the bar separates them by their padding and its hover and
            // open fills are each a whole title.  egui's own menu style (2 points, then the frame's item spacing)
            // ran the titles together (WG-6997).
            // A title is a box the full height of the `MenuBar` rectangle, padded by the frame's `Controls.pad_x`
            // and the frame's item spacing apart, with the frame's corner radius; a hovered title is filled with
            // `Controls.popup_hover` (the fill of a hovered menu row) and has no outline, so the application sets
            // the title row's inset by the rectangle it gives and the hover by its controls (WG-6997).
            let look = layout.controls.as_ref().map(|c| (c.pad_x as f32, color(c.popup_hover)));
            let bar_h = rect(*r).height();
            let bar = egui::MenuBar::new().style(move |s: &mut egui::Style| {
                let gap = s.spacing.item_spacing.x;
                egui::containers::menu::menu_style(s);
                if let Some((p, hover)) = look {
                    s.spacing.button_padding.x = p;
                    s.spacing.item_spacing.x = gap;
                    s.spacing.interact_size.y = bar_h;
                    let h = &mut s.visuals.widgets.hovered;
                    h.bg_fill = hover;
                    h.weak_bg_fill = hover;
                    h.bg_stroke = egui::Stroke::NONE;
                    h.expansion = 0.0;
                    s.visuals.widgets.open.expansion = 0.0;
                    s.visuals.widgets.active.expansion = 0.0;
                }
            });
            bar.ui(&mut child, |ui| {
                for (i, mn) in menus.iter().enumerate() {
                    let me = crate::address::join(&layout.prefix(), &mn.name);
                    // The title of the open menu takes the `open` widget state (the theme's open fill and text),
                    // as an open combo box does; egui's menu button would draw it in its hover state.  The button
                    // is the next widget, so its popup's id is known before it is drawn.
                    let open = egui::Popup::is_id_open(ui.ctx(), ui.next_auto_id().with("popup"));
                    let mut title = egui::Button::new(mn.title.as_str());
                    egui::class::HasClasses::set_class(&mut title, egui::ComboBox::CLASS_OPEN, open);
                    let (response, inner) = egui::containers::menu::MenuButton::from_button(title)
                        .ui(ui, |ui| items(ui, &mn.items, &me, events, layout));
                    if inner.is_some() != open { ui.ctx().request_repaint(); }   // the title's state follows its popup next frame
                    let resp = egui::InnerResponse::new(inner.map(|i| i.inner), response);
                    layout.place_at(ui, me, resp.response.rect, Some(resp.response.id));
                    resp.response.widget_info(|| WidgetInfo::labeled(Role::MenuItem, true, mn.title.as_str()));
                    layout.hint(ui, (MENU_TITLE_BASE + i as u32) as u64, resp.response.rect, &mn.title, &mn.tip, false, Some(resp.response.id));
                    layout.rects.insert(MENU_TITLE_BASE + i as u32, resp.response.rect);
                }
            });
        }
    }
}

/// The click of `resp` this frame as `Click(id, info)` carries it (WG-6874 C15), or `None` when it was not clicked.
/// The button is the one that clicked the control; the count is egui's (2 for the second click of a double click, 3 for
/// a triple); a click by no button is egui's activation of a focused control by Enter or Space, source `Keyboard`,
/// count 1; a pointer click while a touch is down is `Touch`.  egui does not tell a pen from a mouse, so this
/// host reports no `Pen` (docs/design/app-runtime.md section 13a).
pub fn click_info(ui: &egui::Ui, resp: &egui::Response) -> Option<crate::model::ClickInfo> {
    use crate::model::{ClickInfo, ClickSource, MouseButton};
    use egui::PointerButton as P;
    let (touch, m) = ui.input(|i| (i.any_touches(), i.modifiers));
    let pointer = |s| if touch { ClickSource::Touch } else { s };
    let by = [(P::Primary, MouseButton::Primary), (P::Secondary, MouseButton::Secondary), (P::Middle, MouseButton::Middle),
        (P::Extra1, MouseButton::Back), (P::Extra2, MouseButton::Forward)].into_iter().find(|(p, _)| resp.clicked_by(*p));
    let (button, count, source) = match by {
        Some((p, b)) => (b, if resp.triple_clicked_by(p) { 3 } else if resp.double_clicked_by(p) { 2 } else { 1 }, pointer(ClickSource::Mouse)),
        // egui's activation of a focused control by Enter or Space: `clicked` with no button clicked
        None if resp.clicked() => (MouseButton::Primary, 1, ClickSource::Keyboard),
        None => return None,
    };
    Some(ClickInfo { button, count, mods: click_mods(m), source, key: crate::model::Key::None })
}

/// The click with the key of the node clicked (`ClickInfo.key`, WG-6968 owner decision Q3 a1).
pub(crate) fn keyed(mut c: crate::model::ClickInfo, n: &Node) -> crate::model::ClickInfo {
    if let Some((at, ..)) = crate::address::describe(n) { c.key = at.key.clone(); }
    c
}

/// The modifiers of a click (`std.app.Mods`) from egui's: `primary` is egui's `command` (Ctrl on Windows and Linux,
/// Command on macOS); `platform` is the other of Ctrl and Command, told from which of the two `command` follows, so a
/// recorded input gives the same value on every machine.  egui does not report the Windows logo key, so `platform` is
/// false on Windows and Linux.
pub fn click_mods(m: egui::Modifiers) -> crate::model::Mods {
    let platform = if m.command == m.ctrl && m.command != m.mac_cmd { m.mac_cmd } else { m.ctrl };
    crate::model::Mods { shift: m.shift, alt: m.alt, primary: m.command, platform }
}

/// The modifier bits of `std.app.Event` (shift 1, ctrl 2, alt 4, logo 8; the logo bit is the Command key on macOS).

pub fn mods_of(m: egui::Modifiers) -> u8 { m.shift as u8 | (m.ctrl as u8) << 1 | (m.alt as u8) << 2 | (m.mac_cmd as u8) << 3 }

/// The wheel and key events of a frame's raw egui input, in arrival order (docs/design/app-wheel-key-events.md).  A wheel
/// needs a known pointer position; keys are not reported while a field had keyboard focus when the frame began
/// (`typing`).  The clipboard shortcuts egui-winit turns into `Copy`, `Cut` and `Paste` are reported as their key with
/// the command modifier.
pub fn input_events(events: &[egui::Event], pointer: Option<Pos2>, area: egui::Vec2, typing: bool, mac: bool) -> Vec<Event> {
    let milli = |v: f32| (v as f64 * 1000.0).round().clamp(i32::MIN as f64, i32::MAX as f64) as i32;
    let command = if mac { 8 } else { 2 };
    let mut out = Vec::new();
    for e in events {
        match e {
            egui::Event::MouseWheel { unit, delta, modifiers, .. } => {
                if let Some(p) = pointer {
                    let unit = match unit { egui::MouseWheelUnit::Point => 0, egui::MouseWheelUnit::Line => 1, egui::MouseWheelUnit::Page => 2 };
                    out.push(Event::Wheel { x: p.x.floor() as i32, y: p.y.floor() as i32, w: area.x.round() as i32, h: area.y.round() as i32, dx: milli(delta.x), dy: milli(delta.y),
                        unit, mods: mods_of(*modifiers) });
                }
            }
            egui::Event::Key { key, pressed, repeat, modifiers, .. } if !typing => {
                out.push(Event::Key { key: key.name().to_string(), pressed: *pressed, repeat: *repeat, mods: mods_of(*modifiers) });
            }
            egui::Event::Copy if !typing => out.push(Event::Key { key: "C".into(), pressed: true, repeat: false, mods: command }),
            egui::Event::Cut if !typing => out.push(Event::Key { key: "X".into(), pressed: true, repeat: false, mods: command }),
            egui::Event::Paste(_) if !typing => out.push(Event::Key { key: "V".into(), pressed: true, repeat: false, mods: command }),
            _ => {}
        }
    }
    out
}

/// Draw the frame over its background; return the events of this frame in node order.  The style is the caller's
/// (`apply_style`, set on the context when it changes).
pub fn draw(ui: &mut egui::Ui, frame: &Frame, layout: &mut Layout) -> Vec<Event> {
    let mut events = Vec::new();
    layout.rects.clear();
    layout.at_rects.clear();
    layout.focused = None;
    layout.scope.clear();
    layout.cur = None;
    // the addresses held twice: computed once per frame value (the host refused the frame already when it is strict)
    let key = (std::ptr::from_ref(frame) as usize, frame.nodes.len());
    if layout.withheld_for != key {
        layout.withheld_for = key;
        layout.withheld = crate::address::problems(frame).duplicates.into_iter().collect();
        for a in layout.withheld.clone() {
            if layout.said.insert(format!("address.duplicate {a}")) {
                eprintln!("noema-host: refused:ui.address.duplicate: two nodes are at {a}; drawn without the address (shipped build)");
            }
        }
    }
    layout.hints.clear();
    layout.undersized.clear();
    layout.pressed = Some(frame.style.pressed.clone());
    layout.icons = Some(frame.style.icons.clone());
    layout.controls = Some(frame.style.controls.clone());
    layout.pad = Some((frame.style.button_padding_x as f32, frame.style.button_padding_y as f32));
    layout.drop.drawn = false;
    if layout.style.as_ref().map(|(k, _)| k != &frame.style).unwrap_or(true) {
        let st = std::sync::Arc::new(apply_style(&frame.style));
        ui.ctx().set_global_style(st.clone());
        layout.style = Some((frame.style.clone(), st));
    }
    if let Some((_, st)) = &layout.style { ui.set_style(st.clone()); }
    // the keyboard is the program's: egui's own Ctrl+Plus/Minus/0 interface zoom would take those keys
    ui.ctx().options_mut(|o| o.zoom_with_keyboard = false);
    let typing = ui.ctx().egui_wants_keyboard_input() || layout.drop.open.is_some();
    let area = ui.max_rect().size();
    egui::CentralPanel::default()
        .frame(egui::Frame::NONE.fill(color(frame.background)))
        .show(ui, |ui| nodes(ui, &frame.nodes, &mut events, layout));
    // an open dropdown whose node is no longer in the frame closes
    if layout.drop.open.is_some() && !layout.drop.drawn { layout.drop.open = None; }
    let (raw, pointer, mac) = ui.input(|i| (i.events.clone(), i.pointer.latest_pos(), cfg!(target_os = "macos")));
    events.extend(input_events(&raw, pointer, area, typing, mac));
    tooltips(ui.ctx(), layout, &frame.style.tooltips);
    events
}

/// The gap between a tooltip and its target, and the padding inside it (points; `chrome.md` section 3).
const TIP_GAP: f32 = 6.0;
const TIP_PAD_X: f32 = 6.0;
const TIP_PAD_Y: f32 = 4.0;

/// What the pointer or the keyboard focus rests on this frame: the topmost hint under the pointer (drawn last, on the
/// topmost layer there), else, when keyboard focus counts, the first hint with focus.
fn target_of<'a>(ctx: &egui::Context, hints: &'a [Hint], pos: Option<Pos2>, focus: bool) -> Option<&'a Hint> {
    if let Some(p) = pos {
        let top = ctx.layer_id_at(p);
        let hit = hints.iter().rev().find(|h| {
            h.hit.contains(p) && match top { Some(l) => l == h.layer, None => h.layer.order == egui::Order::Background }
        });
        if hit.is_some() { return hit; }
    }
    if focus { hints.iter().find(|h| h.focused) } else { None }
}

/// One tooltip layout: the text of the tip or of the explainer in a box, and where it goes.
fn paint_tip(ctx: &egui::Context, style: &egui::Style, cfg: &m::Tooltips, h: &Hint, shown: Shown, pos: Option<Pos2>) -> egui::Rect {
    let painter = ctx.layer_painter(egui::LayerId::new(egui::Order::Tooltip, egui::Id::NULL.with("noema-tooltip")));
    let v = &style.visuals;
    let fg = v.widgets.noninteractive.fg_stroke.color;
    let weak = v.weak_text_color();
    let small = egui::TextStyle::Small.resolve(style);
    let body = egui::TextStyle::Body.resolve(style);
    let text = if h.tip.tip.is_empty() { h.label.as_str() } else { h.tip.tip.as_str() };
    let (head, chord) = text.split_once('\t').unwrap_or((text, ""));
    let pad = egui::vec2(TIP_PAD_X, TIP_PAD_Y);
    let fmt = |font: egui::FontId, color: Color32| egui::TextFormat { font_id: font, color, ..Default::default() };
    let galleys: Vec<std::sync::Arc<egui::Galley>> = match shown {
        Shown::Tip => {
            let mut job = egui::text::LayoutJob::default();
            job.wrap.max_width = (cfg.tip_max_width as f32 - 2.0 * pad.x).max(1.0);
            job.append(head, 0.0, fmt(small, fg));
            if !chord.is_empty() { job.append(chord, 12.0, fmt(egui::TextStyle::Small.resolve(style), weak)); }
            vec![painter.layout_job(job)]
        }
        Shown::Explainer => {
            let w = (cfg.help_max_width as f32 - 2.0 * pad.x).max(1.0);
            let mut title = egui::text::LayoutJob::default();
            title.wrap.max_width = w;
            title.append(head, 0.0, fmt(body, fg));
            if !chord.is_empty() { title.append(chord, 12.0, fmt(small.clone(), weak)); }
            let tg = painter.layout_job(title);
            let mut foot = egui::text::LayoutJob::default();
            foot.wrap.max_width = w;
            foot.append(&format!("{} or Escape closes", cfg.expand_key), 0.0, fmt(small.clone(), weak));
            let fgal = painter.layout_job(foot);
            let room = (cfg.help_max_height as f32 - 2.0 * pad.y - tg.size().y - fgal.size().y - 2.0 * TIP_GAP).max(0.0);
            let rows = (room / small.size.max(1.0) / 1.2).floor().max(1.0) as usize;
            let mut b = egui::text::LayoutJob::default();
            b.wrap.max_width = w;
            b.wrap.max_rows = rows;
            b.wrap.overflow_character = Some('\u{2026}');
            b.append(&h.tip.help, 0.0, fmt(small, fg));
            vec![tg, painter.layout_job(b), fgal]
        }
    };
    let inner_w = galleys.iter().map(|g| g.size().x).fold(0.0f32, f32::max);
    let gap_h = if shown == Shown::Explainer { 2.0 * TIP_GAP } else { 0.0 };
    let inner_h = galleys.iter().map(|g| g.size().y).sum::<f32>() + gap_h;
    let size = egui::vec2(inner_w, inner_h) + 2.0 * pad;
    // below the target, above when there is no room, clamped inside the window; a large target (a canvas) is
    // approached from the pointer instead
    let screen = ctx.content_rect();
    let big = h.hit.height() > 96.0 || h.hit.width() > 480.0;
    let anchor = match pos { Some(p) if big => egui::Rect::from_min_max(p, p + egui::vec2(0.0, 16.0)), _ => h.hit };
    let mut at = Pos2::new(anchor.center().x - size.x / 2.0, anchor.max.y + TIP_GAP);
    if at.y + size.y > screen.max.y { at.y = anchor.min.y - TIP_GAP - size.y; }
    at.x = at.x.min(screen.max.x - size.x).max(screen.min.x);
    at.y = at.y.min(screen.max.y - size.y).max(screen.min.y);
    let r = egui::Rect::from_min_size(at, size);
    painter.rect(r, 0.0, v.window_fill, v.window_stroke, egui::StrokeKind::Inside);
    let mut y = r.min.y + pad.y;
    for (i, g) in galleys.iter().enumerate() {
        painter.galley(Pos2::new(r.min.x + pad.x, y), g.clone(), fg);
        y += g.size().y;
        if shown == Shown::Explainer && i < 2 { y += TIP_GAP; }
    }
    r
}

/// The tooltip of this frame (`std.ui.Tooltips`, WG-6857): which hint is rested on, whether its tip is due, and
/// whether the expand key, Escape, a press or another key changed it.  The state is the pointer, the input clock and
/// the keys: nothing the program sees.
fn tooltips(ctx: &egui::Context, layout: &mut Layout, cfg: &m::Tooltips) {
    let hints = std::mem::take(&mut layout.hints);
    let st = &mut layout.tip;
    if !cfg.enabled {
        *st = TipState::default();
        return;
    }
    let now = layout.clock_ms.unwrap_or_else(|| ctx.input(|i| (i.time * 1000.0).round() as i64));
    let pos = ctx.input(|i| i.pointer.hover_pos());
    let pressed = ctx.input(|i| i.pointer.any_pressed());
    let keys: Vec<(egui::Key, egui::Modifiers)> = ctx.input(|i| i.events.iter().filter_map(|e| match e {
        egui::Event::Key { key, pressed: true, repeat: false, modifiers, .. } => Some((*key, *modifiers)),
        _ => None,
    }).collect());
    let chord = if cfg.expand_key.is_empty() { None } else { m::parse_chord(&cfg.expand_key) };
    let is_chord = |k: egui::Key, mods: &egui::Modifiers| chord.is_some_and(|(ck, bits)| {
        ck == k && mods.ctrl == (bits & 1 != 0) && mods.shift == (bits & 2 != 0) && mods.alt == (bits & 4 != 0)
    });
    // a press or a key other than the expand key and Escape hides what is shown; if the same frame also moves the target
    // (a Tab that moves focus), the new target starts afresh below
    if pressed || keys.iter().any(|(k, m)| *k != egui::Key::Escape && !is_chord(*k, m)) {
        st.suppressed = true;
        st.expanded = false;
    }
    let target = target_of(ctx, &hints, pos, cfg.expand_on_focus);
    let key = target.map(|h| h.key);
    if key != st.target {
        *st = TipState { target: key, since_ms: now, ..TipState::default() };
    }
    for (k, mods) in keys {
        if is_chord(k, &mods) {
            if target.is_some_and(|h| !h.tip.help.is_empty()) {
                st.expanded = !st.expanded;
                st.suppressed = false;
            }
        } else if k == egui::Key::Escape {
            if st.expanded { st.expanded = false; } else { st.suppressed = true; }
        }
    }
    st.shown = None;
    st.rect = None;
    let Some(h) = target else { return };
    let due = now - st.since_ms >= cfg.delay_ms as i64;
    if !st.suppressed && !st.expanded && !due {
        ctx.request_repaint_after(std::time::Duration::from_millis((cfg.delay_ms as i64 - (now - st.since_ms)).max(1) as u64));
    }
    if st.suppressed || !(st.expanded || due) { return; }
    let shown = if st.expanded { Shown::Explainer } else { Shown::Tip };
    st.shown = Some(shown);
    if let Some((_, style)) = &layout.style {
        layout.tip.rect = Some(paint_tip(ctx, style, cfg, h, shown, pos));
    }
    if let Some(id) = h.id {
        let d = if shown == Shown::Explainer && !h.tip.help.is_empty() { format!("{}\n{}", h.tip.tip, h.tip.help) } else { h.tip.tip.clone() };
        if !d.is_empty() { ctx.accesskit_node_builder(id, |b| b.set_description(d)); }
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::model::{Color, Glyph, IconPalette, IconState};

    fn c(r: u8, g: u8, b: u8) -> Color { Color { r, g, b, a: 255 } }

    /// A 2x2 glyph over three slots (outline, metal, accent) with a clear corner, drawn in two themes and the pressed
    /// state: the pixels are exact, one block per cell, with no blending.
    #[test]
    fn glyph_pixels_follow_theme_and_state() {
        let g = Glyph { w: 2, h: 2, cells: vec![1, 2, 0, 3] };
        let dark = IconPalette {
            rest: vec![c(10, 10, 10), c(150, 150, 160), c(120, 170, 255)],
            hover: vec![c(10, 10, 10), c(190, 190, 200), c(160, 200, 255)],
            pressed: vec![c(5, 5, 5), c(110, 110, 120), c(90, 140, 230)],
            disabled: vec![c(60, 60, 60), c(80, 80, 80), c(70, 70, 70)],
        };
        let light = IconPalette {
            rest: vec![c(30, 30, 40), c(200, 200, 210), c(20, 90, 200)],
            hover: dark.hover.clone(), pressed: vec![c(0, 0, 0), c(160, 160, 170), c(10, 60, 160)], disabled: dark.disabled.clone(),
        };
        assert_eq!(g.pixels(&dark, IconState::Rest),
            vec![[10, 10, 10, 255], [150, 150, 160, 255], [0, 0, 0, 0], [120, 170, 255, 255]]);
        assert_eq!(g.pixels(&light, IconState::Rest),
            vec![[30, 30, 40, 255], [200, 200, 210, 255], [0, 0, 0, 0], [20, 90, 200, 255]]);
        assert_eq!(g.pixels(&dark, IconState::Pressed),
            vec![[5, 5, 5, 255], [110, 110, 120, 255], [0, 0, 0, 0], [90, 140, 230, 255]]);
        // the texture the host uploads is that, texel for texel
        let ctx = egui::Context::default();
        ctx.run_ui(egui::RawInput::default(), |ui| {
            let mut l = Layout::default();
            l.icons = Some(dark.clone());
            let a = glyph_texture(ui, &mut l, &g, &dark, IconState::Rest);
            let b = glyph_texture(ui, &mut l, &g, &dark, IconState::Pressed);
            assert_ne!(a, b);
            assert_eq!(a, glyph_texture(ui, &mut l, &g, &dark, IconState::Rest));
        }).drop_without_applying_deltas();
    }

    /// A valid style for tests (the host's tests use it too).
    pub(crate) fn style() -> m::Style {
        let k = |v: u8| Color { r: v, g: v, b: v, a: 255 };
        let wv = || m::WidgetVisuals { bg_fill: k(60), weak_bg_fill: k(50), bg_stroke_width: 1.0, bg_stroke: k(90), corner_radius: 2,
            fg_stroke_width: 1.0, fg_stroke: k(200), expansion: 0.0 };
        m::Style {
            dark_mode: true, panel_fill: k(30), window_fill: k(35), window_stroke_width: 1.0, window_stroke: k(70),
            faint_bg: k(32), extreme_bg: k(20), text_edit_bg: k(22), warn_fg: k(200), error_fg: k(210), hyperlink: k(180),
            weak_text: k(150), selection_bg: k(80), selection_stroke_width: 1.0, selection_stroke: k(220),
            widgets: (0..5).map(|_| wv()).collect(),
            item_spacing_x: 4.0, item_spacing_y: 4.0, button_padding_x: 6.0, button_padding_y: 2.0, menu_margin: 8.0,
            window_margin: 6.0, interact_size_x: 24.0, interact_size_y: 24.0, icon_width: 14.0, icon_spacing: 6.0,
            scroll_bar_width: 6.0, text_styles: ["Small", "Body", "Monospace", "Button", "Heading"].iter()
                .map(|n| m::TextStyle { name: n.to_string(), size: 12.0, font: Font::Proportional }).collect(),
            animation_time: 0.0,
            pressed: m::Pressed { fill: k(40), edge_dark: k(10), edge_light: k(80), edge_width: 1.0, offset: 1 },
            icons: IconPalette { rest: vec![], hover: vec![], pressed: vec![], disabled: vec![] },
            tooltips: m::Tooltips { enabled: true, delay_ms: 500, expand_on_focus: true, expand_key: "F1".into(),
                tip_max_width: 280, help_max_width: 420, help_max_height: 360 },
            controls: controls_style(),
        }
    }

    fn mask(w: u32, h: u32) -> m::Mask { m::Mask { w, h, bits: vec![1; (w * h) as usize] } }

    /// The look tokens of the new elements, in plain values: a 14-point check box, a 4-point track, 24-point popup rows.
    pub(crate) fn controls_style() -> m::Controls {
        let k = |v: u8| Color { r: v, g: v, b: v, a: 255 };
        m::Controls {
            pad_x: 8, icon_gap: 6, text_gap: 4, check_size: 14, check_radius: 3, check_on: k(120), check_off_edge: k(90), check_mark: k(255),
            slider_track_h: 4, slider_track: k(60), slider_fill: k(120), slider_thumb_r: 6, slider_thumb: k(230),
            tab_fill: k(30), tab_text: k(150), tab_active_fill: k(70), tab_active_text: k(240), tab_accent: k(120), tab_accent_w: 2, tab_radius: 4,
            popup_fill: k(40), popup_edge: k(70), popup_edge_width: 1.0, popup_radius: 4, popup_hover: k(55), popup_row_h: 24,
            marks: m::Marks { chevron: mask(7, 4), check: mask(9, 7), spin_up: mask(7, 4), spin_down: mask(7, 4) },
            selected_fill: k(60), selected_edge: k(120),
            tab_edge: k(90), tab_hover_fill: k(50), tab_raise: 2, tab_sep_h: 16, tab_inset: 4,
        }
    }

    fn text(t: &str) -> m::Text { m::Text { text: t.into(), size: 12.0, font: Font::Proportional, color: k255() } }
    fn k255() -> Color { Color { r: 255, g: 255, b: 255, a: 255 } }
    fn face(t: &str) -> m::Face { m::Face { pic: m::Pic::None, text: text(t), show_text: true, trail: m::Trail::None } }
    fn lab(s: &str) -> m::Label { m::Label::new(s, "label").unwrap() }

    /// Draws `nodes` in a 400 x 300 window for each input in turn on one layout and returns the events of each frame.
    /// A layers panel of keyed rows, each with an unkeyed visibility toggle inside it (WG-6968), laid out for a width.
    fn layers(order: &[u64], width: i32) -> Vec<Node> {
        let rows = order.iter().enumerate().map(|(i, k)| {
            let y = 30 + 30 * i as i32;
            Node::Region { id: 100, at: m::At::keyed("layer", m::Key::Num(*k)), rect: m::Rect { x: 0, y, w: width / 3, h: 28 },
                label: lab(&format!("Layer {k}")), selected: false, enabled: true, tip: Tip::default(), children: vec![
                    Node::Button { id: 200, at: m::At { name: "visibility".into(), key: m::Key::None, role: m::AtRole::Toggle },
                        rect: m::Rect { x: 4, y: y + 2, w: 22, h: 24 }, label: lab(&format!("Hide Layer {k}")), text: text("o"),
                        enabled: true, selected: true, tip: Tip::default() }] }
        }).collect();
        vec![Node::Scoped { rect: m::Rect { x: 0, y: 0, w: width / 3, h: 300 }, at: m::At::named("layers"), scope: m::Scope::Panel,
            label: lab("Layers"), children: rows }]
    }

    /// The address table of `nodes` drawn once at `w` x `h` in the dark or light style.
    fn table(nodes: Vec<Node>, w: f32, h: f32, dark: bool) -> crate::address::Table {
        let mut st = style();
        st.dark_mode = dark;
        let f = Frame { style: st, background: k255(), title: String::new(), bindings: Vec::new(), nodes };
        let ctx = egui::Context::default();
        let mut layout = Layout::default();
        let mut raw = egui::RawInput::default();
        raw.screen_rect = Some(egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(w, h)));
        ctx.run_ui(raw, |ui| { draw(ui, &f, &mut layout); }).drop_without_applying_deltas();
        let at = layout.at_rects.clone();
        let drawn = move |a: &str| at.get(a).map(|r| crate::address::Area::new(r.min.x, r.min.y, r.width(), r.height()));
        let header = crate::address::Header { screen: (w, h), theme: if dark { "dark".into() } else { "light".into() }, ..Default::default() };
        crate::address::table_of(crate::address::places(&f), &drawn, &layout.withheld, None, header)
    }

    /// The addresses of a frame are the same at three window sizes and in two themes, and do not follow the order of the
    /// rows: a reorder moves rectangles, never addresses (WG-6968, design 5.3).
    #[test]
    fn addresses_are_stable_across_sizes_themes_and_reorder() {
        let mut dumps = Vec::new();
        for (w, h) in [(1280.0, 720.0), (1920.0, 1080.0), (1366.0, 768.0)] {
            for dark in [true, false] {
                dumps.push((format!("{w}x{h}-{dark}"), table(layers(&[9, 12, 15], w as i32), w, h, dark)));
            }
        }
        assert!(crate::address::compare(&dumps).is_empty(), "{:?}", crate::address::compare(&dumps));
        let set = |t: &crate::address::Table| t.entries.iter().map(|e| e.address.clone()).collect::<std::collections::BTreeSet<_>>();
        let a = table(layers(&[9, 12, 15], 1280), 1280.0, 720.0, true);
        let b = table(layers(&[15, 9, 12], 1280), 1280.0, 720.0, true);
        assert_eq!(set(&a), set(&b));
        assert!(set(&a).contains("layers/layer#12/visibility"), "{:?}", set(&a));
        // the row's own hit area leaves out the toggle drawn over it
        let row = a.get("layers/layer#12").unwrap();
        assert!(matches!(row.hit, crate::address::Hit::Parts(_)), "{:?}", row.hit);
    }

    /// A selector that matches two nodes is refused as ambiguous and never resolved to the first; the canonical address
    /// and a label filter each resolve to one (design 6.1).
    #[test]
    fn an_ambiguous_selector_is_refused() {
        use crate::address::{ResolveError, Selector};
        let t = table(layers(&[9, 12], 1280), 1280.0, 720.0, true);
        let sel = |s: &str| Selector::parse(s).unwrap();
        assert!(matches!(t.resolve(&sel("**/visibility")), Err(ResolveError::Ambiguous(v)) if v.len() == 2));
        assert_eq!(t.resolve(&sel("layers/layer#12/visibility")).unwrap().entry.address, "layers/layer#12/visibility");
        assert_eq!(t.resolve(&sel("layers/layer[label='Layer 9']")).unwrap().entry.address, "layers/layer#9");
        assert!(matches!(t.resolve(&sel("layers/layer#7")), Err(ResolveError::Absent { .. })));
    }

    /// Two nodes at one address: a test host refuses the frame by name; a shipped build draws it without the address
    /// and holds no host state or accessibility id for it (owner decision Q6 d).  A text key with a control character
    /// and a name not of the grammar are refused always (design 5.2).
    #[test]
    fn duplicate_addresses_are_refused_in_tests_and_withheld_in_shipped_builds() {
        let f = |nodes| Frame { style: style(), background: k255(), title: String::new(), bindings: Vec::new(), nodes };
        let dup = f(layers(&[3, 3], 600));
        assert!(matches!(dup.check_addresses(true), Err(m::ModelError::AddressDuplicate(ref a)) if a.contains(&"layers/layer#3".to_string())));
        assert!(dup.check_addresses(true).unwrap_err().to_string().starts_with("refused:ui.address.duplicate: "));
        assert!(dup.check_addresses(false).unwrap().contains(&"layers/layer#3".to_string()));
        let t = table(layers(&[3, 3], 600), 600.0, 400.0, true);
        assert!(t.get("layers/layer#3").is_none() && t.get("layers").is_some());
        let mut bad = layers(&[1], 600);
        if let Node::Scoped { at, .. } = &mut bad[0] { at.key = m::Key::Text("a\tb".into()); }
        assert!(matches!(f(bad).check_addresses(false), Err(m::ModelError::AddressKey { .. })));
        let mut bad = layers(&[1], 600);
        if let Node::Scoped { at, .. } = &mut bad[0] { at.name = "Layers".into(); }
        assert!(matches!(f(bad).check_addresses(false), Err(m::ModelError::AddressName(_))));
    }

    fn run_frames(nodes: Vec<Node>, frames: Vec<Vec<egui::Event>>) -> Vec<Vec<Event>> {
        let f = Frame { style: style(), background: Color { r: 0, g: 0, b: 0, a: 255 }, title: String::new(), bindings: Vec::new(), nodes };
        let ctx = egui::Context::default();
        let mut layout = Layout::default();
        frames.into_iter().enumerate().map(|(i, input)| {
            let mut raw = egui::RawInput::default();
            raw.screen_rect = Some(egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(400.0, 300.0)));
            raw.time = Some(i as f64 / 60.0);
            raw.events = input;
            let mut ev = Vec::new();
            ctx.run_ui(raw, |ui| { ev = draw(ui, &f, &mut layout); }).drop_without_applying_deltas();
            ev
        }).collect()
    }

    fn nothing() -> Vec<egui::Event> { vec![] }

    /// A checkbox sends the value it would take; a dropdown opens, then sends the index of the row clicked; a disabled one
    /// sends nothing (WG-6898).
    #[test]
    fn checkbox_and_dropdown_send_their_choice_and_disabled_sends_nothing() {
        let tip = Tip::default;
        let boxn = |enabled| Node::Checkbox { id: 3, at: m::At::named("n3"), rect: m::Rect { x: 10, y: 10, w: 120, h: 24 }, label: lab("Pixel-Perfect"), checked: false,
            text: text("Pixel-Perfect"), enabled, tip: tip() };
        let ev = run_frames(vec![boxn(true)], vec![nothing(), click(Pos2::new(20.0, 22.0)), nothing()]);
        assert!(ev.concat().contains(&Event::Toggled(3, true)), "{ev:?}");
        let ev = run_frames(vec![boxn(false)], vec![nothing(), click(Pos2::new(20.0, 22.0)), nothing()]);
        assert!(ev.concat().is_empty(), "{ev:?}");
        let opts = || (0..3).map(|i| m::Choice { label: lab(&format!("Opt{i}")), face: face(&format!("Opt{i}")), enabled: true }).collect::<Vec<_>>();
        let dd = Node::Dropdown { id: 4, at: m::At::named("n4"), rect: m::Rect { x: 10, y: 50, w: 100, h: 24 }, label: lab("Zoom"), face: face("Opt0"), options: opts(),
            selected: 0, enabled: true, tip: tip() };
        // frame 1 opens the list, frame 2 draws it, frame 3 clicks the third row (24-point rows from the control's bottom edge, y 74)
        let ev = run_frames(vec![dd], vec![nothing(), click(Pos2::new(30.0, 62.0)), nothing(), click(Pos2::new(30.0, 74.0 + 24.0 * 2.0 + 12.0)), nothing()]);
        assert!(ev.concat().contains(&Event::Choice(4, 2)), "{ev:?}");
    }

    /// A spin arrow steps by `step` and commits; a slider click maps its x to the value, rounded to the step (WG-6898).
    #[test]
    fn spin_arrow_and_slider_click_send_numbers() {
        let spin = Node::Spin { id: 5, at: m::At::named("n5"), rect: m::Rect { x: 10, y: 10, w: 56, h: 24 }, label: lab("Brush size"), value: 5, min: 1, max: 9, step: 2,
            enabled: true, tip: Tip::default() };
        // the up arrow is the top half of the right 13 points
        let ev = run_frames(vec![spin], vec![nothing(), click(Pos2::new(60.0, 16.0)), nothing()]).concat();
        assert!(ev.contains(&Event::NumberChanged(5, 7)) && ev.contains(&Event::NumberCommitted(5, 7)), "{ev:?}");
        let sl = || Node::Slider { id: 6, at: m::At::named("n6"), rect: m::Rect { x: 10, y: 50, w: 112, h: 24 }, label: lab("Zoom level"), value: 0, min: 0, max: 100, step: 10,
            enabled: true, tip: Tip::default() };
        // track from x = 16 to 116 (thumb radius 6): the middle, 66, is 50
        let ev = run_frames(vec![sl()], vec![nothing(), click(Pos2::new(66.0, 62.0)), nothing()]).concat();
        assert!(ev.contains(&Event::NumberChanged(6, 50)), "{ev:?}");
    }

    /// The model refuses what no host can draw: a dropdown with no options or a selection past them, a stepped control whose
    /// range or step is empty, an image whose pixels are not its size (WG-6898).
    #[test]
    fn new_nodes_are_refused_when_they_cannot_be_drawn() {
        let frame = |n| Frame { style: style(), background: Color { r: 0, g: 0, b: 0, a: 255 }, title: String::new(), bindings: Vec::new(), nodes: vec![n] };
        let r = m::Rect { x: 0, y: 0, w: 100, h: 24 };
        let dd = |options: Vec<m::Choice>, selected| Node::Dropdown { id: 1, at: m::At::named("n1"), rect: r, label: lab("Zoom"), face: face("x"), options, selected, enabled: true, tip: Tip::default() };
        let one = || vec![m::Choice { label: lab("One"), face: face("One"), enabled: true }];
        assert!(frame(dd(vec![], 0)).validate().is_err());
        assert!(frame(dd(one(), 1)).validate().is_err());
        assert!(frame(dd(one(), 0)).validate().is_ok());
        let st = |min, max, step| Node::Spin { id: 2, at: m::At::named("n2"), rect: r, label: lab("Size"), value: 1, min, max, step, enabled: true, tip: Tip::default() };
        assert!(frame(st(5, 1, 1)).validate().is_err());
        assert!(frame(st(0, 9, 0)).validate().is_err());
        assert!(frame(st(0, 9, 1)).validate().is_ok());
        let im = |cell: u32| Node::Image { id: 3, at: m::At::named("n3"), rect: r, label: lab("Thumbnail"), surface: 7, backdrop: Some((k255(), k255(), cell)), tip: Tip::default() };
        assert!(frame(im(0)).validate().is_err());
        assert!(frame(im(4)).validate().is_ok());
    }

    /// A face wider than its box is reported as `text-overflow`, by kind, id and label; one that fits is not (WG-6898).
    #[test]
    fn text_that_does_not_fit_is_reported() {
        let btn = |w, t: &str| Node::FaceButton { id: 9, at: m::At::named("n9"), rect: m::Rect { x: 0, y: 0, w, h: 24 }, label: lab("Go"), face: face(t), enabled: true, selected: false, tip: Tip::default() };
        let measure = |t: &m::Text| (t.text.len() as f32 * 7.0, 14.0);
        let fits = crate::layoutcheck::text_findings(&Frame { style: style(), background: k255(), title: String::new(), bindings: Vec::new(), nodes: vec![btn(80, "Ink")] }, &measure);
        assert!(fits.is_empty(), "{fits:?}");
        let over = crate::layoutcheck::text_findings(&Frame { style: style(), background: k255(), title: String::new(), bindings: Vec::new(), nodes: vec![btn(40, "A long label")] }, &measure);
        assert_eq!(over.len(), 1);
        assert_eq!(over[0].kind, crate::layoutcheck::Kind::TextOverflow);
    }

    /// The filled and stroked rectangles one frame painted, as `(rect, fill, stroke width)`, flattened from its shapes.
    fn painted_rects(out: &egui::FullOutput) -> Vec<(egui::Rect, Color32, f32)> {
        fn go(s: &egui::Shape, v: &mut Vec<(egui::Rect, Color32, f32)>) {
            match s {
                egui::Shape::Rect(r) => v.push((r.rect, r.fill, r.stroke.width)),
                egui::Shape::Vec(xs) => xs.iter().for_each(|x| go(x, v)),
                _ => {}
            }
        }
        let mut v = Vec::new();
        out.shapes.iter().for_each(|c| go(&c.shape, &mut v));
        v
    }

    /// The rectangles of the last of `frames` for one `CellButton` at (10, 10, 24 x 24) over a style whose hovered fill is 90
    /// and active fill is 130 (WG-7007).
    fn cell_frames(enabled: bool, selected: bool, frames: Vec<Vec<egui::Event>>) -> Vec<(egui::Rect, Color32, f32)> {
        let mut st = style();
        let k = |v: u8| Color { r: v, g: v, b: v, a: 255 };
        st.widgets[2].weak_bg_fill = k(90);
        st.widgets[3].weak_bg_fill = k(130);
        let nodes = vec![Node::CellButton { id: 5, at: m::At::named("cell"), rect: m::Rect { x: 10, y: 10, w: 24, h: 24 }, label: lab("Cell"),
            face: m::Face { pic: m::Pic::None, text: text(""), show_text: false, trail: m::Trail::None }, enabled, selected, tip: Tip::default() }];
        let f = Frame { style: st, background: Color { r: 0, g: 0, b: 0, a: 255 }, title: String::new(), bindings: Vec::new(), nodes };
        let ctx = egui::Context::default();
        let mut layout = Layout::default();
        let mut last = Vec::new();
        for (i, input) in frames.into_iter().enumerate() {
            let mut raw = egui::RawInput::default();
            raw.screen_rect = Some(egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(100.0, 100.0)));
            raw.time = Some(i as f64 / 60.0);
            raw.events = input;
            let out = ctx.run_ui(raw, |ui| { draw(ui, &f, &mut layout); });
            last = painted_rects(&out);
            out.drop_without_applying_deltas();
        }
        last
    }

    /// A `CellButton` paints nothing at rest; hovered it fills exactly its rectangle (every pixel to its edges, none outside)
    /// with the hovered fill and no stroke; held, or selected, with the active fill, a hovered selected cell keeping it; a
    /// disabled one takes no fill in any state (WG-7007).
    #[test]
    fn cell_button_fills_its_whole_rectangle_and_paints_nothing_at_rest() {
        let cell = egui::Rect::from_min_size(Pos2::new(10.0, 10.0), egui::vec2(24.0, 24.0));
        let inside = Pos2::new(22.0, 22.0);
        let k = |v: u8| Color32::from_rgb(v, v, v);
        let press = |pressed| vec![egui::Event::PointerButton { pos: inside, button: egui::PointerButton::Primary, pressed, modifiers: egui::Modifiers::NONE }];
        let panel_only = |v: &Vec<(egui::Rect, Color32, f32)>| v.iter().filter(|(r, ..)| r.size() != egui::vec2(100.0, 100.0)).cloned().collect::<Vec<_>>();
        // at rest, and with the pointer elsewhere: no rectangle of the cell at all
        assert!(panel_only(&cell_frames(true, false, vec![nothing(), nothing()])).is_empty(), "rest paints nothing");
        assert!(panel_only(&cell_frames(true, false, vec![mv(80.0, 80.0), mv(80.0, 80.0)])).is_empty());
        // hovered
        let hov = panel_only(&cell_frames(true, false, vec![mv(22.0, 22.0), nothing()]));
        assert_eq!(hov, vec![(cell, k(90), 0.0)], "hover fills the rectangle, to its edges, with the hovered fill and no stroke");
        // held
        let mut f = vec![mv(22.0, 22.0)]; f.push(press(true)); f.push(nothing());
        assert_eq!(panel_only(&cell_frames(true, false, f)), vec![(cell, k(130), 0.0)], "held fills the same rectangle with the active fill");
        // selected, at rest and hovered
        assert_eq!(panel_only(&cell_frames(true, true, vec![nothing(), nothing()])), vec![(cell, k(130), 0.0)]);
        assert_eq!(panel_only(&cell_frames(true, true, vec![mv(22.0, 22.0), nothing()])), vec![(cell, k(130), 0.0)], "a hovered selected cell keeps the active fill");
        // disabled: no fill hovered or held
        assert!(panel_only(&cell_frames(false, false, vec![mv(22.0, 22.0), nothing()])).is_empty());
        let mut f = vec![mv(22.0, 22.0)]; f.push(press(true)); f.push(nothing());
        assert!(panel_only(&cell_frames(false, false, f)).is_empty());
    }

    /// The view dump carries the icon name and the enclosing groups after the text, each after a tab (WG-6898).
    #[test]
    fn view_dump_names_the_icon_and_the_group() {
        let g = m::Glyph { w: 1, h: 1, cells: vec![1] };
        let mut f = face("Zoom in"); f.pic = m::Pic::Glyph("ui:glyph.plus".into(), g);
        let nodes = vec![Node::Group { rect: m::Rect { x: 0, y: 0, w: 100, h: 24 }, label: lab("Viewport toolbar"), children: vec![
            Node::FaceButton { id: 7, at: m::At::named("n7"), rect: m::Rect { x: 0, y: 0, w: 28, h: 24 }, label: lab("Zoom in"), face: f, enabled: true, selected: false, tip: Tip::default() }] }];
        let d = crate::script::dump_view(&nodes);
        assert_eq!(d, "group - 0 0 100 24 - Viewport toolbar\t-\t-\n  face_button 7 0 0 28 24 e Zoom in\\tZoom in\tui:glyph.plus\tViewport toolbar\n");
    }

    /// One frame of a text field (id 1) and a number field (id 2); `raw` is the input of the frame.
    fn frame_of(ctx: &egui::Context, layout: &mut Layout, text: &str, n: i64, n_frame: u32, input: Vec<egui::Event>) -> Vec<Event> {
        let f = Frame {
            style: style(), background: Color { r: 0, g: 0, b: 0, a: 255 }, title: String::new(), bindings: Vec::new(),
            nodes: vec![
                Node::Field { id: 1, at: m::At::named("n1"), rect: m::Rect { x: 10, y: 10, w: 200, h: 24 }, label: m::Label::new("t", "field").unwrap(), value: text.to_string(), tip: Tip::default() },
                Node::Number { id: 2, at: m::At::named("n2"), rect: m::Rect { x: 10, y: 50, w: 100, h: 24 }, label: m::Label::new("n", "number").unwrap(), value: n, min: 0, max: 100, tip: Tip::default() },
            ],
        };
        let mut raw = egui::RawInput::default();
        raw.screen_rect = Some(egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(400.0, 300.0)));
        raw.time = Some(n_frame as f64 / 60.0);
        raw.events = input;
        let mut ev = Vec::new();
        ctx.run_ui(raw, |ui| { ev = draw(ui, &f, layout); }).drop_without_applying_deltas();
        ev
    }

    fn click(p: Pos2) -> Vec<egui::Event> {
        let b = |pressed| egui::Event::PointerButton { pos: p, button: egui::PointerButton::Primary, pressed, modifiers: egui::Modifiers::NONE };
        vec![egui::Event::PointerMoved(p), b(true), b(false)]
    }
    fn key(k: egui::Key) -> Vec<egui::Event> {
        vec![egui::Event::Key { key: k, physical_key: None, pressed: true, repeat: false, modifiers: egui::Modifiers::NONE }]
    }

    /// A `Button`, `Number` and `Field` shorter than `Style.interact_size` are drawn in their own rectangles, not grown
    /// to the minimum, and each is reported by name (WG-6861).
    #[test]
    fn undersized_controls_are_reported_by_name_and_not_enlarged() {
        let r = |y| m::Rect { x: 10, y, w: 80, h: 18 };
        let f = Frame {
            style: style(), background: Color { r: 0, g: 0, b: 0, a: 255 }, title: String::new(), bindings: Vec::new(),
            nodes: vec![
                Node::Button { id: 5, at: m::At::named("n5"), rect: r(10), label: m::Label::new("b", "label").unwrap(),
                    text: m::Text { text: "Go".into(), size: 12.0, font: Font::Proportional, color: Color { r: 255, g: 255, b: 255, a: 255 } },
                    enabled: true, selected: false, tip: Tip::default() },
                Node::Field { id: 6, at: m::At::named("n6"), rect: r(50), label: m::Label::new("f", "label").unwrap(), value: "x".into(), tip: Tip::default() },
                Node::Number { id: 7, at: m::At::named("n7"), rect: r(90), label: m::Label::new("n", "label").unwrap(), value: 1, min: 0, max: 9, tip: Tip::default() },
                Node::Button { id: 8, at: m::At::named("n8"), rect: m::Rect { x: 10, y: 130, w: 80, h: 24 }, label: m::Label::new("o", "label").unwrap(),
                    text: m::Text { text: "Ok".into(), size: 12.0, font: Font::Proportional, color: Color { r: 255, g: 255, b: 255, a: 255 } },
                    enabled: true, selected: false, tip: Tip::default() },
            ],
        };
        let ctx = egui::Context::default();
        let mut layout = Layout::default();
        let mut raw = egui::RawInput::default();
        raw.screen_rect = Some(egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(400.0, 300.0)));
        ctx.run_ui(raw, |ui| { draw(ui, &f, &mut layout); }).drop_without_applying_deltas();
        for id in [5u32, 6, 7] {
            let got = layout.rects[&id];
            assert_eq!((got.width(), got.height()), (80.0, 18.0), "node {id} keeps its rectangle");
        }
        assert_eq!(layout.rects[&8].height(), 24.0);
        let names: Vec<&str> = layout.undersized.iter().map(|f| f.text.as_str()).collect();
        assert_eq!(names.len(), 3, "{names:?}");
        for (n, k) in names.iter().zip(["Button 5 \"b\"", "Field 6 \"f\"", "Number 7 \"n\""]) {
            assert!(n.contains(k) && n.contains("80x18") && n.contains("24x24"), "{n}");
        }
    }

    /// A wheel reaches the program with the pointer position, the delta in thousandths of its unit and the modifiers;
    /// keys reach it unless a field has the keyboard; a clipboard shortcut is its key with the command modifier.
    #[test]
    fn wheel_and_key_events_reach_the_program() {
        let ctrl = egui::Modifiers { ctrl: true, command: true, ..Default::default() };
        let wheel = |unit, d: egui::Vec2, modifiers| egui::Event::MouseWheel { unit, delta: d, phase: egui::TouchPhase::Move,
            source: egui::MouseWheelSource::Wheel, modifiers };
        let at = Pos2::new(120.75, 99.5);
        let raw = vec![egui::Event::PointerMoved(at), wheel(egui::MouseWheelUnit::Line, egui::vec2(0.0, 1.0), ctrl),
            wheel(egui::MouseWheelUnit::Point, egui::vec2(-2.5, 0.0004), egui::Modifiers::NONE)];
        let ctx = egui::Context::default();
        let mut layout = Layout::default();
        let ev = frame_of(&ctx, &mut layout, "", 0, 1, raw);
        assert_eq!(ev, vec![Event::Wheel { x: 120, y: 99, w: 400, h: 300, dx: 0, dy: 1000, unit: 1, mods: 2 },
            Event::Wheel { x: 120, y: 99, w: 400, h: 300, dx: -2500, dy: 0, unit: 0, mods: 0 }]);
        // no pointer position, no wheel
        let ctx = egui::Context::default();
        assert!(frame_of(&ctx, &mut Layout::default(), "", 0, 1, vec![wheel(egui::MouseWheelUnit::Line, egui::vec2(0.0, 1.0), ctrl)]).is_empty());
        // keys, with their modifiers and repeat, and the clipboard shortcuts
        let kev = |k, pressed, repeat, modifiers| egui::Event::Key { key: k, physical_key: None, pressed, repeat, modifiers };
        let ctx = egui::Context::default();
        let ev = frame_of(&ctx, &mut Layout::default(), "", 0, 1, vec![kev(egui::Key::Num1, true, false, ctrl),
            kev(egui::Key::Num1, true, true, ctrl), kev(egui::Key::Num1, false, false, egui::Modifiers::NONE), egui::Event::Copy]);
        assert_eq!(ev, vec![
            Event::Key { key: "1".into(), pressed: true, repeat: false, mods: 2 },
            Event::Key { key: "1".into(), pressed: true, repeat: true, mods: 2 },
            Event::Key { key: "1".into(), pressed: false, repeat: false, mods: 0 },
            Event::Key { key: "C".into(), pressed: true, repeat: false, mods: if cfg!(target_os = "macos") { 8 } else { 2 } }]);
        // a focused field owns the keyboard: its letters are not shortcuts
        let ctx = egui::Context::default();
        let mut layout = Layout::default();
        frame_of(&ctx, &mut layout, "", 0, 1, vec![]);
        frame_of(&ctx, &mut layout, "", 0, 2, click(Pos2::new(50.0, 22.0)));
        let ev = frame_of(&ctx, &mut layout, "", 0, 3, vec![kev(egui::Key::A, true, false, egui::Modifiers::NONE)]);
        assert!(!ev.iter().any(|e| matches!(e, Event::Key { .. })), "{ev:?}");
    }

    /// A text field commits on Enter, on Tab and on focus loss, with its final text, and not on Escape.
    #[test]
    fn text_field_commits_on_enter_tab_and_focus_loss_not_escape() {
        let in_field = Pos2::new(50.0, 22.0);
        let elsewhere = Pos2::new(300.0, 250.0);
        let cases: [(&str, Vec<egui::Event>, bool); 4] = [
            ("enter", key(egui::Key::Enter), true),
            ("tab", key(egui::Key::Tab), true),
            ("focus loss", click(elsewhere), true),
            ("escape", key(egui::Key::Escape), false),
        ];
        for (name, ending, commits) in cases {
            let ctx = egui::Context::default();
            let mut layout = Layout::default();
            let mut n = 0;
            let mut run = |layout: &mut Layout, text: &str, input: Vec<egui::Event>| { n += 1; frame_of(&ctx, layout, text, 7, n, input) };
            run(&mut layout, "ab", vec![]);
            run(&mut layout, "ab", click(in_field));
            run(&mut layout, "ab", vec![]);
            let typed = run(&mut layout, "ab", vec![egui::Event::Text("c".into())]);
            assert!(typed.contains(&Event::TextChanged(1, "abc".into())), "{name}: typing changes {typed:?}");
            assert!(!typed.iter().any(|e| matches!(e, Event::FieldCommitted(..))), "{name}: typing does not commit");
            let ended = run(&mut layout, "abc", ending);
            let got = ended.iter().any(|e| *e == Event::FieldCommitted(1, "abc".into()));
            assert_eq!(got, commits, "{name}: {ended:?}");
        }
    }

    /// A frame of one button (id 1, at 100,100 to 148,124), a disabled one (id 2, at 200,100) and a status segment `Hint`
    /// at the bottom right corner; `cfg` the tooltip settings.  Returns what the tooltip is doing after the frame.
    fn tip_frame(ctx: &egui::Context, layout: &mut Layout, cfg: &m::Tooltips, n: u32, input: Vec<egui::Event>) -> Option<Shown> {
        let mut st = style();
        st.tooltips = cfg.clone();
        let text = m::Text { text: "b".into(), size: 12.0, font: Font::Proportional, color: Color { r: 255, g: 255, b: 255, a: 255 } };
        let button = |id, x, enabled, tip: Tip| Node::Button { id, at: m::At::named(&format!("b{id}")), rect: m::Rect { x, y: 100, w: 48, h: 24 },
            label: m::Label::new(&format!("Button {id}"), "button").unwrap(), text: text.clone(), enabled, selected: false, tip };
        let f = Frame {
            style: st, background: Color { r: 0, g: 0, b: 0, a: 255 }, title: String::new(), bindings: Vec::new(),
            nodes: vec![
                button(1, 100, true, Tip::new("Pencil\tB", "Draws single pixels.\nHold Shift for a line.")),
                button(2, 200, false, Tip::new("Needs a selection", "")),
                Node::Hint { rect: m::Rect { x: 340, y: 280, w: 60, h: 20 }, label: m::Label::new("Zoom", "hint").unwrap(),
                    tip: Tip::new("", "Zoom of the canvas.") },
            ],
        };
        let mut raw = egui::RawInput::default();
        raw.screen_rect = Some(egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(400.0, 300.0)));
        raw.time = Some(n as f64 / 60.0);
        raw.events = input;
        ctx.run_ui(raw, |ui| { draw(ui, &f, layout); }).drop_without_applying_deltas();
        layout.tip.shown
    }

    fn cfg() -> m::Tooltips { style().tooltips }
    fn mv(x: f32, y: f32) -> Vec<egui::Event> { vec![egui::Event::PointerMoved(Pos2::new(x, y))] }

    /// Runs `frames` empty frames after `first`, returning the state after each.
    fn run_tip(c: &m::Tooltips, script: Vec<Vec<egui::Event>>) -> Vec<Option<Shown>> {
        let ctx = egui::Context::default();
        let mut l = Layout::default();
        script.into_iter().enumerate().map(|(n, ev)| tip_frame(&ctx, &mut l, c, n as u32, ev)).collect()
    }

    /// The tip appears after the delay (500 ms is frame 30 at 60 frames a second), not before, and not elsewhere.
    #[test]
    fn tip_shows_after_the_delay_and_only_on_a_target() {
        let mut script = vec![mv(120.0, 110.0)];
        script.extend((0..40).map(|_| vec![]));
        let s = run_tip(&cfg(), script);
        assert_eq!(s[29], None, "29 frames after the first is before 500 ms");
        assert_eq!(s[30], Some(Shown::Tip));
        let off = run_tip(&cfg(), std::iter::once(mv(10.0, 10.0)).chain((0..40).map(|_| vec![])).collect());
        assert!(off.iter().all(|x| x.is_none()), "no target, no tip");
    }

    /// A key tapped: pressed and released in the one frame (egui reads a second press of a key still held as a repeat).
    fn key_press(k: egui::Key) -> Vec<egui::Event> {
        let e = |pressed| egui::Event::Key { key: k, physical_key: None, pressed, repeat: false, modifiers: egui::Modifiers::NONE };
        vec![e(true), e(false)]
    }

    /// The expand key expands at once, again collapses; Escape collapses, then hides; leaving collapses; another key hides.
    #[test]
    fn expand_key_expands_collapses_and_leaving_resets() {
        let mut script = vec![mv(120.0, 110.0), key_press(egui::Key::F1), vec![], key_press(egui::Key::F1), vec![]];
        let s = run_tip(&cfg(), script.clone());
        assert_eq!(s[1], Some(Shown::Explainer), "F1 expands before the delay");
        assert_eq!(s[2], Some(Shown::Explainer));
        assert_eq!(s[3], None, "F1 again collapses; the delay has not passed so no tip either");
        script = vec![mv(120.0, 110.0), key_press(egui::Key::F1), key_press(egui::Key::Escape), key_press(egui::Key::Escape)];
        script.extend((0..40).map(|_| vec![]));
        let s = run_tip(&cfg(), script);
        assert_eq!(s[1], Some(Shown::Explainer));
        assert_eq!(s[2], None, "Escape collapses to the tip, which is not due yet");
        assert!(s[10..].iter().all(|x| x.is_none()), "the second Escape hid it until the target changes");
        let left = run_tip(&cfg(), vec![mv(120.0, 110.0), key_press(egui::Key::F1), mv(10.0, 10.0), vec![]]);
        assert_eq!(left[2], None);
        let other = run_tip(&cfg(), vec![mv(120.0, 110.0), key_press(egui::Key::F1), key_press(egui::Key::A), vec![]]);
        assert_eq!(other[2], None);
    }

    /// A target with no help has no explainer; a Hint whose tip is empty shows its label; a press hides.
    #[test]
    fn no_help_no_explainer_empty_tip_shows_the_label_and_a_press_hides() {
        let s = run_tip(&cfg(), vec![mv(220.0, 110.0), key_press(egui::Key::F1), vec![]]);
        assert!(s.iter().all(|x| x.is_none()), "disabled, no help: F1 does nothing, tip not due");
        let mut script = vec![mv(220.0, 110.0)];
        script.extend((0..40).map(|_| vec![]));
        assert_eq!(run_tip(&cfg(), script)[35], Some(Shown::Tip), "a disabled node still has its tip");
        let s = run_tip(&cfg(), vec![mv(350.0, 290.0), key_press(egui::Key::F1)]);
        assert_eq!(s[1], Some(Shown::Explainer), "a Hint region has an explainer");
        let down = vec![egui::Event::PointerButton { pos: Pos2::new(120.0, 110.0), button: egui::PointerButton::Primary, pressed: true, modifiers: egui::Modifiers::NONE }];
        let mut script = vec![mv(120.0, 110.0)];
        script.extend((0..30).map(|_| vec![]));
        script.push(down);
        script.extend((0..5).map(|_| vec![]));
        let s = run_tip(&cfg(), script);
        assert_eq!(s[30], Some(Shown::Tip));
        assert_eq!(s[31], None);
        assert_eq!(s[35], None);
    }

    /// Keyboard focus counts as a target when the setting is on, and then the key expands without a pointer.
    #[test]
    fn keyboard_focus_is_a_target_when_the_setting_is_on() {
        let mut script = vec![vec![], key_press(egui::Key::Tab), vec![]];
        script.extend((0..40).map(|_| vec![]));
        let on = run_tip(&cfg(), script.clone());
        assert_eq!(on[2], None, "focus alone waits for the delay");
        assert_eq!(on[40], Some(Shown::Tip));
        let mut with_key = script.clone();
        with_key[3] = key_press(egui::Key::F1);
        assert_eq!(run_tip(&cfg(), with_key)[3], Some(Shown::Explainer));
        let mut off = cfg();
        off.expand_on_focus = false;
        assert!(run_tip(&off, script).iter().all(|x| x.is_none()), "focus is not a target when the setting is off");
    }

    /// Off shows nothing and ignores the key; the delay is the setting's; a different key is the expand key.
    #[test]
    fn off_delay_and_rebound_key() {
        let mut off = cfg();
        off.enabled = false;
        let s = run_tip(&off, vec![mv(120.0, 110.0), key_press(egui::Key::F1), vec![]]);
        assert!(s.iter().all(|x| x.is_none()));
        // the state is a function of the input: the same frames give the same tooltips
        let again: Vec<Vec<egui::Event>> = vec![mv(120.0, 110.0), vec![], key_press(egui::Key::F1), vec![]];
        assert_eq!(run_tip(&cfg(), again.clone()), run_tip(&cfg(), again));
        let mut quick = cfg();
        quick.delay_ms = 100;
        let mut script = vec![mv(120.0, 110.0)];
        script.extend((0..10).map(|_| vec![]));
        let s = run_tip(&quick, script);
        assert_eq!(s[5], None);
        assert_eq!(s[6], Some(Shown::Tip));
        let mut rebound = cfg();
        rebound.expand_key = "H".into();
        let s = run_tip(&rebound, vec![mv(120.0, 110.0), key_press(egui::Key::F1), key_press(egui::Key::H)]);
        assert_eq!(s[1], None, "F1 is not the key now");
        assert_eq!(s[2], Some(Shown::Explainer));
        assert!(m::parse_chord("Ctrl+Shift+F1").is_some() && m::parse_chord("Ctrl+Nonsense").is_none());
    }

    /// The delay counts on the clock the host gives the layout, not on egui's own time: a driven run, whose program clock is
    /// not the wall clock, shows the tip when its own clock says the delay has passed.
    #[test]
    fn delay_counts_on_the_host_clock() {
        let ctx = egui::Context::default();
        let mut l = Layout::default();
        let c = cfg();
        let shown: Vec<Option<Shown>> = (0..8u32).map(|n| {
            l.clock_ms = Some(n as i64 * 100);
            tip_frame(&ctx, &mut l, &c, n, if n == 0 { mv(120.0, 110.0) } else { vec![] })
        }).collect();
        assert_eq!(shown[4], None, "400 ms of the host clock");
        assert_eq!(shown[5], Some(Shown::Tip), "500 ms of the host clock");
    }

    /// The tip is laid out inside the window wherever the target is: at the bottom right corner it goes above and is clamped.
    #[test]
    fn tip_is_clamped_inside_the_window() {
        let ctx = egui::Context::default();
        let mut l = Layout::default();
        let c = cfg();
        tip_frame(&ctx, &mut l, &c, 0, mv(399.0, 299.0));
        let shown = (1..40).map(|n| tip_frame(&ctx, &mut l, &c, n, vec![])).last().unwrap();
        assert_eq!(shown, Some(Shown::Tip));
        let r = l.tip.rect.expect("drawn");
        let screen = egui::Rect::from_min_size(Pos2::ZERO, egui::vec2(400.0, 300.0));
        assert!(screen.contains_rect(r), "{r:?} not inside {screen:?}");
        // the explainer is clamped too, and stays within its maximum size
        tip_frame(&ctx, &mut l, &c, 41, key_press(egui::Key::F1));
        let r = l.tip.rect.expect("drawn");
        assert!(screen.contains_rect(r) && r.width() <= 420.0 && r.height() <= 360.0, "{r:?}");
    }

    #[test]
    fn refuses_a_cell_outside_the_palette() {
        let g = Glyph { w: 1, h: 1, cells: vec![4] };
        assert!(crate::model::check_glyph(&g, 3).is_err());
        assert!(crate::model::check_glyph(&g, 4).is_ok());
        assert!(crate::model::check_glyph(&Glyph { w: 2, h: 1, cells: vec![1] }, 4).is_err());
    }

    /// WG-6983: the fitted scale of a surface node: `Steps` with a margin, `Exact` the floor in thousandths, and the 1/2..1/16
    /// steps below 1; the reported scale (`milli` of `surface_geometry`) is the snapped one.
    #[test]
    fn fit_snaps_to_steps_and_keeps_the_margin() {
        use m::Snap::{Exact, Steps};
        // 1276 x 697 free points over 64 x 64: 10.89 fits, so 10
        assert_eq!(fit_scale(1308, 729, 64, 64, Steps, 16), 10.0);
        assert_eq!(fit_scale(1308, 729, 64, 64, Exact, 0), 11.390);
        assert_eq!(fit_scale(1308, 729, 64, 64, Exact, 16), 10.890);
        assert_eq!(fit_scale(1308, 729, 64, 64, Steps, 0), 11.0);
        // exactly 1 and just under 1
        assert_eq!(fit_scale(64, 64, 64, 64, Steps, 0), 1.0);
        assert_eq!(fit_scale(63, 63, 64, 64, Steps, 0), 0.5);
        // below 1: 1/2, 1/4, 1/8, 1/16, and 1/16 when the fit is smaller still
        for (side, want) in [(40, 0.5), (32, 0.5), (31, 0.25), (16, 0.25), (15, 0.125), (8, 0.125), (7, 0.0625), (4, 0.0625), (2, 0.0625)] {
            assert_eq!(fit_scale(side, side, 64, 64, Steps, 0), want, "side {side}");
        }
        // a margin that leaves no room, and a surface of 0 pixels
        assert_eq!(fit_scale(30, 30, 64, 64, Steps, 16), 0.0625);
        assert_eq!(fit_scale(30, 30, 64, 64, Exact, 16), 0.0);
        let view = m::SurfaceView { surface: 1, zoom: m::Zoom::Fit { snap: Steps, margin: 16 }, cx: 32_000, cy: 32_000, layers: vec![],
                                    backdrop: None, hover: false, cursor: m::Cursor::None };
        let (ox, oy, scale) = surface_geometry(m::Rect { x: 0, y: 0, w: 1308, h: 729 }, &view, 64, 64);
        assert_eq!((scale, ox, oy), (10.0, 654.0 - 320.0, 364.5 - 320.0));
    }
}
