//! The egui mapping of the view model: `draw` renders a `View` into an egui `Ui` and returns the typed events
//! the user's input produced this frame.  It holds no application state.

use crate::model::{Dock, Event, Label, MenuItem, View, Widget};
use egui::{Color32, Rect, Role, Sense, WidgetInfo};
use std::collections::BTreeMap;

/// Where interactive widgets were drawn last frame, by widget id (a scripted user or a test aims at these).
/// Menu titles are keyed `MENU_TITLE_BASE + index`.
#[derive(Default, Clone, Debug)]
pub struct Layout {
    pub rects: BTreeMap<u32, Rect>,
}

pub const MENU_TITLE_BASE: u32 = 1_000_000;
/// side of one canvas pixel on screen
pub const CANVAS_SCALE: f32 = 12.0;

fn info(r: &egui::Response, role: Role, label: &Label) {
    r.widget_info(|| WidgetInfo::labeled(role, true, label.as_str()));
}

fn item(ui: &mut egui::Ui, it: &MenuItem, events: &mut Vec<Event>, layout: &mut Layout) {
    let r = ui.add_enabled(it.enabled, egui::Button::new(it.label.as_str()));
    info(&r, Role::MenuItem, &it.label);
    layout.rects.insert(it.id, r.rect);
    if r.clicked() {
        events.push(Event::MenuPick(it.id));
        ui.close();
    }
}

fn widget(ui: &mut egui::Ui, w: &Widget, events: &mut Vec<Event>, layout: &mut Layout) {
    match w {
        Widget::Text(t) => { ui.label(t.as_str()); }
        Widget::Button { id, label, text } => {
            let r = ui.button(text.as_str());
            info(&r, Role::Button, label);
            layout.rects.insert(*id, r.rect);
            if r.clicked() { events.push(Event::Click(*id)); }
        }
        Widget::Number { id, label, value, min, max } => {
            let mut v = *value;
            let r = ui.add(egui::DragValue::new(&mut v).range(*min..=*max));
            r.widget_info(|| WidgetInfo {
                label: Some(label.as_str().to_string()),
                ..WidgetInfo::drag_value(true, *value as f64)
            });
            layout.rects.insert(*id, r.rect);
            if r.changed() && v != *value { events.push(Event::NumberChanged(*id, v)); }
        }
        Widget::Field { id, label, value } => {
            let mut s = value.clone();
            let r = ui.add(egui::TextEdit::singleline(&mut s));
            r.widget_info(|| WidgetInfo {
                label: Some(label.as_str().to_string()),
                ..WidgetInfo::text_edit(true, value.as_str(), value.as_str(), "")
            });
            layout.rects.insert(*id, r.rect);
            if r.changed() && s != *value { events.push(Event::TextChanged(*id, s)); }
        }
        Widget::Canvas { id, label, w, h, pixels } => {
            let (w, h) = (*w as usize, *h as usize);
            let rgba: Vec<Color32> = pixels
                .iter()
                .map(|p| Color32::from_rgba_unmultiplied(*p as u8, (*p >> 8) as u8, (*p >> 16) as u8, (*p >> 24) as u8))
                .collect();
            let tex = ui.ctx().load_texture(
                format!("noema-canvas-{id}"),
                egui::ColorImage::new([w, h], rgba),
                egui::TextureOptions::NEAREST,
            );
            let size = egui::vec2(w as f32 * CANVAS_SCALE, h as f32 * CANVAS_SCALE);
            let r = ui.add(egui::Image::new((tex.id(), size)).sense(Sense::click_and_drag()));
            info(&r, Role::Image, label);
            layout.rects.insert(*id, r.rect);
            if r.is_pointer_button_down_on() {
                if let Some(pos) = r.interact_pointer_pos() {
                    let x = ((pos.x - r.rect.min.x) / CANVAS_SCALE).floor().max(0.0) as u32;
                    let y = ((pos.y - r.rect.min.y) / CANVAS_SCALE).floor().max(0.0) as u32;
                    events.push(Event::CanvasPointer { id: *id, x, y, down: true });
                }
            }
        }
        Widget::Row(c) => { ui.horizontal(|ui| for x in c { widget(ui, x, events, layout); }); }
        Widget::Column(c) => { ui.vertical(|ui| for x in c { widget(ui, x, events, layout); }); }
    }
}

fn dock(ui: &mut egui::Ui, d: &Dock, events: &mut Vec<Event>, layout: &mut Layout) {
    match d {
        Dock::Leaf { title, content } => {
            egui::Frame::group(ui.style()).show(ui, |ui| {
                ui.heading(title.as_str());
                widget(ui, content, events, layout);
            });
        }
        Dock::Split { axis, ratio, a, b } => {
            let full = ui.available_rect_before_wrap();
            let f = (*ratio).min(1000) as f32 / 1000.0;
            let (ra, rb) = if *axis == 0 {
                let x = full.min.x + full.width() * f;
                (Rect::from_min_max(full.min, egui::pos2(x, full.max.y)), Rect::from_min_max(egui::pos2(x, full.min.y), full.max))
            } else {
                let y = full.min.y + full.height() * f;
                (Rect::from_min_max(full.min, egui::pos2(full.max.x, y)), Rect::from_min_max(egui::pos2(full.min.x, y), full.max))
            };
            ui.scope_builder(egui::UiBuilder::new().max_rect(ra), |ui| dock(ui, a, events, layout));
            ui.scope_builder(egui::UiBuilder::new().max_rect(rb), |ui| dock(ui, b, events, layout));
            ui.allocate_rect(full, Sense::hover());
        }
        Dock::Tabs { tabs, active } => {
            ui.horizontal(|ui| {
                for (i, t) in tabs.iter().enumerate() {
                    let name = match t { Dock::Leaf { title, .. } => title.as_str().to_string(), _ => format!("tab {i}") };
                    let _ = ui.selectable_label(i as u32 == *active, name);
                }
            });
            if let Some(t) = tabs.get(*active as usize) { dock(ui, t, events, layout); }
        }
    }
}

/// Draw the view; return the events of this frame in widget order.
pub fn draw(ui: &mut egui::Ui, view: &View, layout: &mut Layout) -> Vec<Event> {
    let mut events = Vec::new();
    layout.rects.clear();
    egui::Panel::top("noema-menu").show(ui, |ui| {
        egui::MenuBar::new().ui(ui, |ui| {
            for (i, m) in view.menus.iter().enumerate() {
                let r = ui.menu_button(m.title.as_str(), |ui| {
                    for it in &m.items { item(ui, it, &mut events, layout); }
                });
                r.response.widget_info(|| WidgetInfo::labeled(Role::MenuItem, true, m.title.as_str()));
                layout.rects.insert(MENU_TITLE_BASE + i as u32, r.response.rect);
            }
        });
    });
    egui::Panel::bottom("noema-status").show(ui, |ui| { ui.label(view.status.as_str()); });
    egui::CentralPanel::default().show(ui, |ui| dock(ui, &view.dock, &mut events, layout));
    events
}
