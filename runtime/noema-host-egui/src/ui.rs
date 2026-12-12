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
                let b = egui::Button::new(rich(text)).selected(*selected).min_size(rect(*r).size());
                let resp = ui.put(rect(*r), |ui: &mut egui::Ui| ui.add_enabled(*enabled, b));
                info(&resp, Role::Button, label);
                layout.rects.insert(*id, resp.rect);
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
