//! The egui mapping of a `std.ui.Frame`: `apply_style` maps a `std.ui.Style` onto an egui `Style` field by field,
//! `draw` draws the nodes in order at their absolute rectangles and returns the typed events the user's input
//! produced this frame.  It holds no application state and no colour of its own.

use crate::model::{self as m, Align, Event, Font, Frame, Label, MenuItem, Node};
use egui::{Color32, Pos2, Role, Sense, WidgetInfo};
use std::collections::BTreeMap;

/// Where interactive widgets were drawn last frame, by id (a scripted user or a test aims at these), and the
/// canvas textures kept between frames.  Menu titles are keyed `MENU_TITLE_BASE + index`.
#[derive(Default)]
pub struct Layout {
    pub rects: BTreeMap<u32, egui::Rect>,
    canvases: BTreeMap<u32, (u64, egui::TextureHandle)>,
    /// mask textures (white where set, clear elsewhere; tinted when drawn), by the hash of the mask
    masks: BTreeMap<u64, egui::TextureHandle>,
    /// the pressed look of the frame being drawn
    pressed: Option<m::Pressed>,
    /// the icon palette of the frame being drawn
    icons: Option<m::IconPalette>,
    /// the style last applied (the model's and egui's), rebuilt only when the frame's style changes
    style: Option<(m::Style, std::sync::Arc<egui::Style>)>,
    /// the title last reported by a frame
    pub title: Option<String>,
}

pub const MENU_TITLE_BASE: u32 = 1_000_000;

fn color(c: m::Color) -> Color32 { Color32::from_rgba_unmultiplied(c.r, c.g, c.b, c.a) }

fn rect(r: m::Rect) -> egui::Rect {
    egui::Rect::from_min_size(Pos2::new(r.x as f32, r.y as f32), egui::vec2(r.w.max(0) as f32, r.h.max(0) as f32))
}

fn stroke(width: f64, c: m::Color) -> egui::Stroke { egui::Stroke::new(width as f32, color(c)) }

fn family(f: Font) -> egui::FontFamily {
    match f { Font::Proportional => egui::FontFamily::Proportional, Font::Monospace => egui::FontFamily::Monospace }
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

fn items(ui: &mut egui::Ui, is: &[MenuItem], events: &mut Vec<Event>, layout: &mut Layout) {
    for it in is {
        match it {
            MenuItem::Entry { id, label, shortcut, enabled, checked } => {
                let b = egui::Button::new(label.as_str()).shortcut_text(shortcut.as_str()).selected(*checked);
                let r = ui.add_enabled(*enabled, b);
                info(&r, Role::MenuItem, label);
                layout.rects.insert(*id, r.rect);
                if r.clicked() {
                    events.push(Event::MenuPick(*id));
                    ui.close();
                }
            }
            MenuItem::Separator => { ui.separator(); }
            MenuItem::Sub { label, items: sub } => {
                ui.menu_button(label.as_str(), |ui| items(ui, sub, events, layout));
            }
        }
    }
}

fn hash(px: &[u32]) -> u64 {
    px.iter().fold(0xcbf29ce484222325u64, |h, p| (h ^ *p as u64).wrapping_mul(0x100000001b3))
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

fn nodes(ui: &mut egui::Ui, ns: &[Node], events: &mut Vec<Event>, layout: &mut Layout) {
    for n in ns {
        match n {
            Node::Fill(r, c) => { ui.painter().rect_filled(rect(*r), 0.0, color(*c)); }
            Node::Border(r, w, c) => {
                ui.painter().rect_stroke(rect(*r), 0.0, stroke(*w, *c), egui::StrokeKind::Inside);
            }
            Node::Line { x0, y0, x1, y1, width, color: c } => {
                ui.painter().line_segment(
                    [Pos2::new(*x0 as f32, *y0 as f32), Pos2::new(*x1 as f32, *y1 as f32)], stroke(*width, *c));
            }
            Node::Text { rect: r, text, h, v } => {
                let r = rect(*r);
                let pick = |a: Align, lo: f32, hi: f32| match a {
                    Align::Start => lo, Align::Center => (lo + hi) / 2.0, Align::End => hi,
                };
                let pos = Pos2::new(pick(*h, r.min.x, r.max.x), pick(*v, r.min.y, r.max.y));
                ui.painter().text(pos, egui::Align2([align(*h), align(*v)]), text.text.as_str(),
                    font_id(text.size, text.font), color(text.color));
            }
            Node::Button { id, rect: r, label, text, enabled, selected } => {
                let rr = rect(*r);
                let look = layout.pressed.clone();
                let mut pressed = None;
                let resp = ui.put(rr, |ui: &mut egui::Ui| {
                    // egui settles a press at the start of the pass, so whether the button is held now is known before
                    // it is drawn: held, it is drawn in the pressed look (owner decision B1) under the id the button
                    // has at rest, so the press still becomes a click on release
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
                layout.rects.insert(*id, resp.rect);
                if let Some(p) = pressed {
                    paint_pressed(ui, rr, &p);
                    let o = egui::vec2(p.offset as f32, p.offset as f32);
                    let fg = ui.style().visuals.widgets.active.text_color();
                    ui.painter().with_clip_rect(rr.intersect(ui.clip_rect())).text(rr.center() + o, egui::Align2::CENTER_CENTER,
                        text.text.as_str(), font_id(text.size, text.font), fg);
                }
                if resp.clicked() { events.push(Event::Click(*id)); }
            }
            Node::Icon(r, k, c) => paint_mask(ui, layout, rect(*r), k, color(*c)),
            Node::IconButton { id, rect: r, label, mask, enabled, selected } => {
                let rr = rect(*r);
                let resp = ui.put(rr, |ui: &mut egui::Ui| {
                    ui.add_enabled_ui(*enabled, |ui| ui.allocate_exact_size(rr.size(), Sense::click()).1).inner
                });
                info(&resp, Role::Button, label);
                layout.rects.insert(*id, resp.rect);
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
                if resp.clicked() { events.push(Event::Click(*id)); }
            }
            Node::GlyphIcon(r, g, st) => paint_glyph(ui, layout, rect(*r), g, *st),
            Node::GlyphButton { id, rect: r, label, glyph, enabled, selected } => {
                let rr = rect(*r);
                let resp = ui.put(rr, |ui: &mut egui::Ui| {
                    ui.add_enabled_ui(*enabled, |ui| ui.allocate_exact_size(rr.size(), Sense::click()).1).inner
                });
                info(&resp, Role::Button, label);
                layout.rects.insert(*id, resp.rect);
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
                if resp.clicked() { events.push(Event::Click(*id)); }
            }
            Node::Number { id, rect: r, label, value, min, max } => {
                let mut v = *value;
                let resp = ui.put(rect(*r), egui::DragValue::new(&mut v).range(*min..=*max));
                resp.widget_info(|| WidgetInfo {
                    label: Some(label.as_str().to_string()),
                    ..WidgetInfo::drag_value(true, *value as f64)
                });
                layout.rects.insert(*id, resp.rect);
                if resp.changed() && v != *value { events.push(Event::NumberChanged(*id, v)); }
            }
            Node::Field { id, rect: r, label, value } => {
                let mut s = value.clone();
                let resp = ui.put(rect(*r), egui::TextEdit::singleline(&mut s).desired_width(r.w.max(0) as f32));
                resp.widget_info(|| WidgetInfo {
                    label: Some(label.as_str().to_string()),
                    ..WidgetInfo::text_edit(true, value.as_str(), value.as_str(), "")
                });
                layout.rects.insert(*id, resp.rect);
                if resp.changed() && s != *value { events.push(Event::TextChanged(*id, s)); }
            }
            Node::Canvas { id, rect: r, label, w, h, pixels } => {
                let key = hash(pixels) ^ ((*w as u64) << 32) ^ *h as u64;
                let stale = layout.canvases.get(id).map(|(k, _)| *k != key).unwrap_or(true);
                if stale {
                    let rgba: Vec<Color32> = pixels
                        .iter()
                        .map(|p| Color32::from_rgba_unmultiplied(*p as u8, (*p >> 8) as u8, (*p >> 16) as u8, (*p >> 24) as u8))
                        .collect();
                    let tex = ui.ctx().load_texture(
                        format!("noema-canvas-{id}"),
                        egui::ColorImage::new([*w as usize, *h as usize], rgba),
                        egui::TextureOptions::NEAREST,
                    );
                    layout.canvases.insert(*id, (key, tex));
                }
                let tex_id = layout.canvases[id].1.id();
                let rr = rect(*r);
                let resp = ui.put(rr, egui::Image::new((tex_id, rr.size())).sense(Sense::click_and_drag()));
                info(&resp, Role::Image, label);
                layout.rects.insert(*id, resp.rect);
                let pixel = |pos: Pos2| {
                    let fx = ((pos.x - rr.min.x) / rr.width().max(1.0) * *w as f32).floor().max(0.0);
                    let fy = ((pos.y - rr.min.y) / rr.height().max(1.0) * *h as f32).floor().max(0.0);
                    (fx.min(w.saturating_sub(1) as f32) as u32, fy.min(h.saturating_sub(1) as f32) as u32)
                };
                if resp.is_pointer_button_down_on() {
                    if let Some(pos) = resp.interact_pointer_pos() {
                        let (x, y) = pixel(pos);
                        events.push(Event::CanvasPointer { id: *id, x, y, down: true });
                    }
                } else if resp.drag_stopped() || resp.clicked() {
                    if let Some(pos) = resp.interact_pointer_pos() {
                        let (x, y) = pixel(pos);
                        events.push(Event::CanvasPointer { id: *id, x, y, down: false });
                    }
                }
            }
            Node::Clip(r, children) => {
                let rr = rect(*r);
                let mut child = ui.new_child(egui::UiBuilder::new().max_rect(rr));
                child.set_clip_rect(rr.intersect(ui.clip_rect()));
                nodes(&mut child, children, events, layout);
            }
            Node::MenuBar(r, menus) => {
                let mut child = ui.new_child(egui::UiBuilder::new().max_rect(rect(*r)));
                egui::MenuBar::new().ui(&mut child, |ui| {
                    for (i, mn) in menus.iter().enumerate() {
                        let resp = ui.menu_button(mn.title.as_str(), |ui| items(ui, &mn.items, events, layout));
                        resp.response.widget_info(|| WidgetInfo::labeled(Role::MenuItem, true, mn.title.as_str()));
                        layout.rects.insert(MENU_TITLE_BASE + i as u32, resp.response.rect);
                    }
                });
            }
        }
    }
}

/// Draw the frame over its background; return the events of this frame in node order.  The style is the caller's
/// (`apply_style`, set on the context when it changes).
pub fn draw(ui: &mut egui::Ui, frame: &Frame, layout: &mut Layout) -> Vec<Event> {
    let mut events = Vec::new();
    layout.rects.clear();
    layout.pressed = Some(frame.style.pressed.clone());
    layout.icons = Some(frame.style.icons.clone());
    if layout.style.as_ref().map(|(k, _)| k != &frame.style).unwrap_or(true) {
        let st = std::sync::Arc::new(apply_style(&frame.style));
        ui.ctx().set_global_style(st.clone());
        layout.style = Some((frame.style.clone(), st));
    }
    if let Some((_, st)) = &layout.style { ui.set_style(st.clone()); }
    egui::CentralPanel::default()
        .frame(egui::Frame::NONE.fill(color(frame.background)))
        .show(ui, |ui| nodes(ui, &frame.nodes, &mut events, layout));
    events
}

#[cfg(test)]
mod tests {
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
        let _ = ctx.run_ui(egui::RawInput::default(), |ui| {
            let mut l = Layout::default();
            l.icons = Some(dark.clone());
            let a = glyph_texture(ui, &mut l, &g, &dark, IconState::Rest);
            let b = glyph_texture(ui, &mut l, &g, &dark, IconState::Pressed);
            assert_ne!(a, b);
            assert_eq!(a, glyph_texture(ui, &mut l, &g, &dark, IconState::Rest));
        });
    }

    #[test]
    fn refuses_a_cell_outside_the_palette() {
        let g = Glyph { w: 1, h: 1, cells: vec![4] };
        assert!(crate::model::check_glyph(&g, 3).is_err());
        assert!(crate::model::check_glyph(&g, 4).is_ok());
        assert!(crate::model::check_glyph(&Glyph { w: 2, h: 1, cells: vec![1] }, 4).is_err());
    }
}
