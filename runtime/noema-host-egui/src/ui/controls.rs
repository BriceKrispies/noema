//! The elements of a tool UI (WG-6898, `docs/design/ui-elements.md`): `Panel`, `FaceButton`, `Tab`, `Dropdown`, `Checkbox`,
//! `Spin`, `Slider`, `Image`, `Region` and `Group`, drawn from the style's `Controls` tokens.  A child module of `ui`, so
//! it reads the helpers of the egui mapping without widening their visibility.  The host holds no colour, radius or icon
//! art here: every value comes from `Style` (the colours, `controls`, the marks' masks).

use super::*;
use crate::model::{Controls, Face, Pic, Trail};

/// Where a face's parts lie, in points: the picture, the text, the trailing mark and the whole.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FaceSize { pub pic: (f32, f32), pub text: (f32, f32), pub trail: (f32, f32), pub w: f32, pub h: f32 }

/// The intrinsic size of a face: `pad_x`, the picture, `icon_gap`, the one-line text, `text_gap`, the trailing mark, `pad_x`;
/// parts that are absent contribute nothing and no gap.  `measure` gives a text's one-line size.
pub fn face_size(measure: &dyn Fn(&m::Text) -> (f32, f32), f: &Face, c: &Controls) -> FaceSize {
    let (pw, ph) = f.pic.size();
    let pic = (pw as f32, ph as f32);
    let text = if f.show_text { measure(&f.text) } else { (0.0, 0.0) };
    let trail = match f.trail { Trail::None => (0.0, 0.0), Trail::Chevron => (c.marks.chevron.w as f32, c.marks.chevron.h as f32) };
    let mut w = 2.0 * c.pad_x as f32 + pic.0 + text.0 + trail.0;
    if pic.0 > 0.0 && text.0 > 0.0 { w += c.icon_gap as f32; }
    if trail.0 > 0.0 && (pic.0 > 0.0 || text.0 > 0.0) { w += c.text_gap as f32; }
    FaceSize { pic, text, trail, w, h: pic.1.max(text.1).max(trail.1) }
}

/// A text's one-line size by egui's fonts (the galley of `TextWrapMode::Extend`).
pub fn measure_with(ctx: &egui::Context, t: &m::Text) -> (f32, f32) {
    let g = ctx.fonts_mut(|f| f.layout_no_wrap(t.text.clone(), font_id(t.size, t.font), Color32::WHITE));
    (g.size().x.ceil(), g.size().y.ceil())
}

fn measurer(ui: &egui::Ui) -> impl Fn(&m::Text) -> (f32, f32) + '_ { move |t| measure_with(ui.ctx(), t) }

fn dim(c: Color32, enabled: bool) -> Color32 { if enabled { c } else { c.gamma_multiply(0.45) } }

/// The widget visuals of a button-like control in its state: disabled, selected (`open`), else egui's own for the response.
fn visuals_of(ui: &egui::Ui, resp: &egui::Response, enabled: bool, selected: bool) -> egui::style::WidgetVisuals {
    if !enabled { ui.style().visuals.widgets.noninteractive }
    else if selected { ui.style().visuals.widgets.open }
    else { *ui.style().interact(resp) }
}

/// Draws a face in `rr`: left aligned with `pad_x` (the chevron at the right edge) when `left`, else centred.
fn paint_face(ui: &egui::Ui, layout: &mut Layout, rr: egui::Rect, f: &Face, c: &Controls, fg: Color32, text_color: Color32,
              st: m::IconState, left: bool, offset: f32) {
    let meas = measurer(ui);
    let fs = face_size(&meas, f, c);
    let inner = fs.w - 2.0 * c.pad_x as f32;
    let x0 = if left { rr.min.x + c.pad_x as f32 } else { rr.center().x - inner / 2.0 }.floor() + offset;
    let cy = rr.center().y.floor() + offset;
    let clip = rr.intersect(ui.clip_rect());
    let mut x = x0;
    if fs.pic.0 > 0.0 {
        let r = egui::Rect::from_min_size(Pos2::new(x, (cy - fs.pic.1 / 2.0).floor()), egui::vec2(fs.pic.0, fs.pic.1));
        match &f.pic {
            Pic::Mask(_, k) => paint_mask(ui, layout, r, k, fg),
            Pic::Glyph(_, g) => paint_glyph(ui, layout, r, g, st),
            Pic::None => {}
        }
        x += fs.pic.0 + if fs.text.0 > 0.0 { c.icon_gap as f32 } else { 0.0 };
    }
    if fs.text.0 > 0.0 {
        ui.painter().with_clip_rect(clip).text(Pos2::new(x, cy), egui::Align2::LEFT_CENTER, f.text.text.as_str(),
            font_id(f.text.size, f.text.font), text_color);
        x += fs.text.0;
    }
    if fs.trail.0 > 0.0 {
        let tx = if left { rr.max.x - c.pad_x as f32 - fs.trail.0 + offset } else { x + c.text_gap as f32 };
        let r = egui::Rect::from_min_size(Pos2::new(tx.floor(), (cy - fs.trail.1 / 2.0).floor()), egui::vec2(fs.trail.0, fs.trail.1));
        paint_mask(ui, layout, r, &c.marks.chevron, fg);
    }
}

fn icon_state(enabled: bool, selected: bool, resp: &egui::Response) -> m::IconState {
    if !enabled { m::IconState::Disabled }
    else if selected || resp.is_pointer_button_down_on() { m::IconState::Pressed }
    else if resp.hovered() { m::IconState::Hover }
    else { m::IconState::Rest }
}

fn lerp(a: Color32, b: Color32, t: f32) -> Color32 {
    let f = |x: u8, y: u8| (x as f32 + (y as f32 - x as f32) * t).round() as u8;
    Color32::from_rgba_unmultiplied(f(a.r(), b.r()), f(a.g(), b.g()), f(a.b(), b.b()), f(a.a(), b.a()))
}

/// The state an open dropdown keeps between frames (host state, changed only by input).
#[derive(Default)]
/// `open` is the host-state key of the open dropdown (its address, `Layout::skey`).
pub struct DropState { pub open: Option<String>, pub hover: usize, pub drawn: bool }

fn sense_only(ui: &mut egui::Ui, rr: egui::Rect, enabled: bool, sense: Sense) -> egui::Response {
    ui.put(rr, |ui: &mut egui::Ui| ui.add_enabled_ui(enabled, |ui| ui.allocate_exact_size(rr.size(), sense).1).inner)
}

fn corner(r: u8) -> egui::CornerRadius { egui::CornerRadius::same(r) }

/// Draws one of the elements of WG-6898; `false` when the node is not one of them.
pub(super) fn draw(ui: &mut egui::Ui, n: &Node, events: &mut Vec<Event>, layout: &mut Layout) -> bool {
    let Some(c) = layout.controls.clone() else { return false };
    match n {
        Node::Panel { rect: r, fill, edge, edge_width, radius } => {
            ui.painter().rect(rect(*r), corner(*radius), color(*fill), stroke(*edge_width, *edge), egui::StrokeKind::Inside);
        }
        Node::FaceButton { id, rect: r, label, face, enabled, selected, tip, .. } => {
            let rr = rect(*r);
            let resp = sense_only(ui, rr, *enabled, Sense::click());
            info(&resp, Role::Button, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let held = layout.pressed.clone().filter(|_| *enabled && resp.is_pointer_button_down_on());
            let st = icon_state(*enabled, *selected, &resp);
            match held {
                Some(p) => {
                    paint_pressed(ui, rr, &p);
                    let fg = ui.style().visuals.widgets.active.text_color();
                    paint_face(ui, layout, rr, face, &c, fg, fg, st, false, p.offset as f32);
                }
                None => {
                    let v = visuals_of(ui, &resp, *enabled, *selected);
                    if *selected && *enabled {
                        ui.painter().rect(rr, v.corner_radius, color(c.selected_fill), stroke(1.0, c.selected_edge), egui::StrokeKind::Inside);
                    } else {
                        ui.painter().rect(rr.expand(v.expansion), v.corner_radius, v.weak_bg_fill, v.bg_stroke, egui::StrokeKind::Inside);
                    }
                    let txt = if *enabled { color(face.text.color) } else { v.text_color() };
                    paint_face(ui, layout, rr, face, &c, v.text_color(), txt, st, false, 0.0);
                }
            }
            if let Some(c) = click_info(ui, &resp) { events.push(Event::Click(*id, keyed(c, n))); }
        }
        Node::Tab { id, rect: r, label, face, selected, enabled, tip, .. } => {
            let rr = rect(*r);
            let resp = sense_only(ui, rr, *enabled, Sense::click());
            info(&resp, Role::Tab, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let (base, fg) = if *selected { (color(c.tab_active_fill), color(c.tab_active_text)) } else { (color(c.tab_fill), color(c.tab_text)) };
            let fill = if !*selected && *enabled && resp.hovered() { lerp(base, color(c.tab_active_fill), 0.4) } else { base };
            let top = egui::CornerRadius { nw: c.tab_radius, ne: c.tab_radius, sw: 0, se: 0 };
            ui.painter().rect_filled(rr, top, dim(fill, *enabled));
            paint_face(ui, layout, rr, face, &c, dim(fg, *enabled), dim(fg, *enabled), icon_state(*enabled, *selected, &resp), false, 0.0);
            if *selected && c.tab_underline_w > 0 {
                let u = egui::Rect::from_min_max(Pos2::new(rr.min.x, rr.max.y - c.tab_underline_w as f32), rr.max);
                ui.painter().rect_filled(u, 0.0, color(c.tab_underline));
            }
            if let Some(c) = click_info(ui, &resp) { events.push(Event::Click(*id, keyed(c, n))); }
        }
        Node::Dropdown { id, rect: r, label, face, options, selected, enabled, tip, .. } => {
            let rr = rect(*r);
            let resp = sense_only(ui, rr, *enabled, Sense::click());
            info(&resp, Role::ComboBox, label);
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let key = layout.skey(*id);
            let is_open = layout.drop.open.as_ref() == Some(&key);
            let v = visuals_of(ui, &resp, *enabled, is_open);
            ui.painter().rect(rr.expand(v.expansion), v.corner_radius, v.weak_bg_fill, v.bg_stroke, egui::StrokeKind::Inside);
            let txt = if *enabled { color(face.text.color) } else { v.text_color() };
            paint_face(ui, layout, rr, face, &c, v.text_color(), txt, icon_state(*enabled, false, &resp), true, 0.0);
            let alt_down = resp.has_focus() && ui.input(|i| i.modifiers.alt && i.key_pressed(egui::Key::ArrowDown));
            if *enabled && (resp.clicked() || alt_down) && !is_open {
                layout.drop = DropState { open: Some(key.clone()), hover: *selected as usize, drawn: true };
            } else if resp.clicked() && is_open {
                layout.drop.open = None;
            }
            if layout.drop.open.as_ref() == Some(&key) {
                layout.drop.drawn = true;
                let base = layout.live().map(str::to_string);
                popup(ui, layout, &c, *id, base, rr, options, *selected as usize, events);
            }
        }
        Node::Checkbox { id, rect: r, label, checked, text, enabled, tip, .. } => {
            let rr = rect(*r);
            let resp = sense_only(ui, rr, *enabled, Sense::click());
            resp.widget_info(|| WidgetInfo::selected(Role::CheckBox, *enabled, *checked, label.as_str()));
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let size = c.check_size as f32;
            let bx = egui::Rect::from_min_size(Pos2::new(rr.min.x, (rr.center().y - size / 2.0).floor()), egui::vec2(size, size));
            let hot = *enabled && resp.hovered();
            if *checked {
                let fill = dim(if hot { lerp(color(c.check_on), Color32::WHITE, 0.12) } else { color(c.check_on) }, *enabled);
                ui.painter().rect_filled(bx, corner(c.check_radius), fill);
                let mk = &c.marks.check;
                let (mw, mh) = (mk.w as f32, mk.h as f32);
                let at = egui::Rect::from_min_size(Pos2::new((bx.center().x - mw / 2.0).floor(), (bx.center().y - mh / 2.0).floor()), egui::vec2(mw, mh));
                paint_mask(ui, layout, at, mk, dim(color(c.check_mark), *enabled));
            } else {
                ui.painter().rect_stroke(bx, corner(c.check_radius), egui::Stroke::new(1.0, dim(color(c.check_off_edge), *enabled)), egui::StrokeKind::Inside);
            }
            let fg = if *enabled { color(text.color) } else { ui.style().visuals.widgets.noninteractive.text_color() };
            ui.painter().with_clip_rect(rr.intersect(ui.clip_rect())).text(Pos2::new(bx.max.x + c.text_gap as f32, rr.center().y.floor()),
                egui::Align2::LEFT_CENTER, text.text.as_str(), font_id(text.size, text.font), fg);
            if resp.clicked() { events.push(Event::Toggled(*id, !*checked)); }
        }
        Node::Spin { id, rect: r, label, value, min, max, step, enabled, tip, .. } => spin(ui, layout, &c, (*id, r, label, tip), (*value, *min, *max, *step, *enabled), events),
        Node::Slider { id, rect: r, label, value, min, max, step, enabled, tip, .. } => {
            let rr = rect(*r);
            let resp = sense_only(ui, rr, *enabled, Sense::click_and_drag());
            resp.widget_info(|| WidgetInfo::slider(*enabled, *value as f64, label.as_str()));
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            let tr = c.slider_thumb_r as f32;
            let (x0, x1) = (rr.min.x + tr, (rr.max.x - tr).max(rr.min.x + tr));
            let span = (*max - *min).max(1) as f64;
            let frac = |v: i64| ((v - *min) as f64 / span).clamp(0.0, 1.0) as f32;
            let at = |x: f32| -> i64 {
                let t = if x1 > x0 { ((x - x0) / (x1 - x0)).clamp(0.0, 1.0) as f64 } else { 0.0 };
                let raw = *min as f64 + t * span;
                let k = ((raw - *min as f64) / *step as f64).round() as i64;
                (*min + k * *step).clamp(*min, *max)
            };
            let mut shown = *value;
            let mut changed = None;
            if *enabled {
                if let (Some(p), true) = (resp.interact_pointer_pos(), resp.is_pointer_button_down_on() || resp.clicked() || resp.drag_stopped()) {
                    let v = at(p.x);
                    if v != *value { changed = Some(v); }
                    shown = v;
                }
                if resp.has_focus() {
                    let key = |k| ui.input(|i| i.key_pressed(k));
                    let v = if key(egui::Key::ArrowRight) || key(egui::Key::ArrowUp) { Some((*value + *step).min(*max)) }
                        else if key(egui::Key::ArrowLeft) || key(egui::Key::ArrowDown) { Some((*value - *step).max(*min)) }
                        else if key(egui::Key::Home) { Some(*min) } else if key(egui::Key::End) { Some(*max) } else { None };
                    if let Some(v) = v { if v != *value { changed = Some(v); } shown = v; events_commit(events, *id, changed, true); changed = None; }
                }
            }
            if let Some(v) = changed { events.push(Event::NumberChanged(*id, v)); }
            if *enabled && (resp.drag_stopped() || resp.clicked()) { events.push(Event::NumberCommitted(*id, shown)); }
            let cy = rr.center().y;
            let th = c.slider_track_h as f32;
            let track = egui::Rect::from_min_max(Pos2::new(rr.min.x + tr, cy - th / 2.0), Pos2::new(rr.max.x - tr, cy + th / 2.0));
            let rad = corner((th / 2.0) as u8);
            ui.painter().rect_filled(track, rad, dim(color(c.slider_track), *enabled));
            let tx = x0 + frac(shown) * (x1 - x0);
            ui.painter().rect_filled(egui::Rect::from_min_max(track.min, Pos2::new(tx, track.max.y)), rad, dim(color(c.slider_fill), *enabled));
            ui.painter().circle_filled(Pos2::new(tx, cy), tr, dim(color(c.slider_thumb), *enabled));
        }
        Node::Image { id, rect: r, label, surface, backdrop, tip, .. } => {
            // the pixels are the host surface's (WG-6874): the view names the surface, the surface commands write it
            let rr = rect(*r);
            let resp = ui.interact(rr, ui.scope_id().with(("noema-image", *id)), Sense::hover());
            info(&resp, Role::Image, label);
            layout.hint(ui, anon_key(label.as_str(), tip) ^ ((r.x as u64) << 8) ^ ((r.y as u64) << 24) & 0xff_ffff_ffff, rr, label, tip, false, Some(resp.id));
            let Some((w, h, tiles)) = surface_tiles(ui, layout, *surface) else { return true };
            if w == 0 || h == 0 || rr.width() <= 0.0 || rr.height() <= 0.0 { return true; }
            let scale = (rr.width() / w as f32).min(rr.height() / h as f32);
            let fit = egui::Rect::from_center_size(rr.center(), egui::vec2((w as f32 * scale).floor(), (h as f32 * scale).floor()));
            let cl = ui.painter().with_clip_rect(fit.intersect(ui.clip_rect()));
            if let Some((a, b, cell)) = backdrop {
                let cs = *cell as f32;
                let (nx, ny) = (((fit.width() / cs).ceil() as i32).max(0), ((fit.height() / cs).ceil() as i32).max(0));
                cl.rect_filled(fit, 0.0, color(*a));
                for j in 0..ny { for i in 0..nx { if (i + j) % 2 == 1 {
                    cl.rect_filled(egui::Rect::from_min_size(Pos2::new(fit.min.x + i as f32 * cs, fit.min.y + j as f32 * cs), egui::vec2(cs, cs)), 0.0, color(*b));
                } } }
            }
            let (sx, sy) = (fit.width() / w as f32, fit.height() / h as f32);
            for (tex, x, y, tw, th) in tiles {
                let tr = egui::Rect::from_min_size(Pos2::new(fit.min.x + x as f32 * sx, fit.min.y + y as f32 * sy), egui::vec2(tw as f32 * sx, th as f32 * sy));
                cl.image(tex, tr, uv(), Color32::WHITE);
            }
        }
        Node::Region { id, rect: r, label, selected, enabled, tip, children, .. } => {
            let rr = rect(*r);
            let resp = sense_only(ui, rr, *enabled, Sense::click());
            resp.widget_info(|| WidgetInfo::selected(Role::ListItem, *enabled, *selected, label.as_str()));
            layout.place(ui, *id, resp.rect, Some(resp.id));
            layout.hint(ui, layout.hkey(*id), resp.rect, label, tip, resp.has_focus(), Some(resp.id));
            if let Some(c) = click_info(ui, &resp) { events.push(Event::Click(*id, keyed(c, n))); }
            let entered = layout.enter();
            nodes(ui, children, events, layout);
            layout.leave(entered);
        }
        Node::Group { rect: r, label, children } => {
            let rr = rect(*r);
            let resp = ui.interact(rr, ui.scope_id().with(("noema-group", r.x, r.y, r.w, r.h, label.as_str())), Sense::hover());
            info(&resp, Role::Group, label);
            nodes(ui, children, events, layout);
        }
        Node::Scoped { rect: r, at, label, children, .. } => {
            let rr = rect(*r);
            let resp = ui.interact(rr, ui.scope_id().with(("noema-scope", at.name.as_str(), &at.key)), Sense::hover());
            info(&resp, Role::Group, label);
            if let Some(a) = layout.live().map(str::to_string) { layout.place_at(ui, a, rr, Some(resp.id)); }
            let entered = layout.enter();
            nodes(ui, children, events, layout);
            layout.leave(entered);
        }
        _ => return false,
    }
    true
}

fn events_commit(events: &mut Vec<Event>, id: u32, changed: Option<i64>, commit: bool) {
    if let Some(v) = changed { events.push(Event::NumberChanged(id, v)); if commit { events.push(Event::NumberCommitted(id, v)); } }
}

/// The spin field: a text field with an up and a down arrow at its right inside it.
fn spin(ui: &mut egui::Ui, layout: &mut Layout, c: &Controls, node: (u32, &m::Rect, &Label, &Tip), vals: (i64, i64, i64, i64, bool), events: &mut Vec<Event>) {
    let (id, r, label, tip) = node;
    let (value, min, max, step, enabled) = vals;
    let rr = rect(*r);
    let aw = (c.marks.spin_up.w.max(c.marks.spin_down.w) as f32 + 6.0).min(rr.width() / 2.0);
    let text_r = egui::Rect::from_min_max(rr.min, Pos2::new(rr.max.x - aw, rr.max.y));
    let up_r = egui::Rect::from_min_max(Pos2::new(rr.max.x - aw, rr.min.y), Pos2::new(rr.max.x, rr.center().y.floor()));
    let dn_r = egui::Rect::from_min_max(Pos2::new(rr.max.x - aw, rr.center().y.floor()), rr.max);
    let dkey = layout.skey(id);
    let mut s = layout.drafts.get(&dkey).cloned().unwrap_or_else(|| value.to_string());
    let resp = ui.put(text_r, |ui: &mut egui::Ui| {
        ui.spacing_mut().interact_size = egui::Vec2::ZERO;
        ui.add_enabled(enabled, egui::TextEdit::singleline(&mut s).desired_width(text_r.width()).align(egui::Align2::RIGHT_CENTER))
    });
    resp.widget_info(|| WidgetInfo { label: Some(label.as_str().to_string()), ..WidgetInfo::drag_value(enabled, value as f64) });
    layout.place(ui, id, rr, Some(resp.id));
    layout.hint(ui, layout.hkey(id), rr, label, tip, resp.has_focus(), Some(resp.id));
    let clamp = |v: i64| v.clamp(min, max);
    let mut sent = None;
    if resp.has_focus() {
        layout.drafts.insert(dkey.clone(), s.clone());
        let key = |k| ui.input(|i| i.key_pressed(k));
        let wheel = if resp.hovered() { ui.input(|i| i.smooth_scroll_delta.y) } else { 0.0 };
        let dir = if key(egui::Key::ArrowUp) || wheel > 0.0 { 1 } else if key(egui::Key::ArrowDown) || wheel < 0.0 { -1 } else { 0 };
        if dir != 0 {
            let v = clamp(value + dir * step);
            if v != value { events.push(Event::NumberChanged(id, v)); }
            layout.drafts.insert(dkey.clone(), v.to_string());
            sent = Some(v);
        } else if resp.changed() {
            if let Ok(v) = s.trim().parse::<i64>() { let v = clamp(v); if v != value { events.push(Event::NumberChanged(id, v)); } }
        }
    }
    if resp.lost_focus() {
        let esc = ui.input(|i| i.key_pressed(egui::Key::Escape));
        let draft = layout.drafts.remove(&dkey);
        if !esc {
            if let Some(v) = draft.and_then(|d| d.trim().parse::<i64>().ok()).map(clamp).or(sent) { events.push(Event::NumberCommitted(id, v)); }
        }
    }
    // the arrows
    let fg = ui.style().visuals.widgets.inactive.text_color();
    for (ar, mark, d) in [(up_r, &c.marks.spin_up, 1i64), (dn_r, &c.marks.spin_down, -1i64)] {
        let ar_resp = sense_only(ui, ar, enabled, Sense::click());
        let tint = dim(if ar_resp.hovered() { ui.style().visuals.widgets.hovered.text_color() } else { fg }, enabled);
        let (mw, mh) = (mark.w as f32, mark.h as f32);
        let at = egui::Rect::from_min_size(Pos2::new((ar.center().x - mw / 2.0).floor(), (ar.center().y - mh / 2.0).floor()), egui::vec2(mw, mh));
        paint_mask(ui, layout, at, mark, tint);
        if ar_resp.clicked() {
            let v = clamp(value + d * step);
            if v != value { events.push(Event::NumberChanged(id, v)); events.push(Event::NumberCommitted(id, v)); }
        }
    }
}

/// The popup of an open dropdown: below the control (above when there is no room), clamped inside the window.
fn popup(ui: &mut egui::Ui, layout: &mut Layout, c: &Controls, id: u32, base: Option<String>, ctrl: egui::Rect, options: &[m::Choice], selected: usize, events: &mut Vec<Event>) {
    let meas = measurer(ui);
    let row_h = (c.popup_row_h as f32).max(1.0);
    let wide = options.iter().map(|o| face_size(&meas, &o.face, c).w).fold(0.0f32, f32::max);
    let check_w = c.marks.check.w as f32 + c.pad_x as f32;
    let w = ctrl.width().max(wide + check_w);
    let h = row_h * options.len() as f32 + 2.0 * c.popup_edge_width as f32;
    let screen = ui.ctx().content_rect();
    let below = ctrl.max.y + 2.0;
    let y = if below + h <= screen.max.y || ctrl.min.y - 2.0 - h < screen.min.y { below } else { ctrl.min.y - 2.0 - h };
    let x = ctrl.min.x.min(screen.max.x - w).max(screen.min.x);
    let area = egui::Rect::from_min_size(Pos2::new(x, y), egui::vec2(w, h));
    // keys: the popup takes them while it is open
    let (down, up, home, end, enter, esc) = ui.input_mut(|i| {
        use egui::{Key, Modifiers};
        (i.consume_key(Modifiers::NONE, Key::ArrowDown), i.consume_key(Modifiers::NONE, Key::ArrowUp), i.consume_key(Modifiers::NONE, Key::Home),
         i.consume_key(Modifiers::NONE, Key::End), i.consume_key(Modifiers::NONE, Key::Enter), i.consume_key(Modifiers::NONE, Key::Escape))
    });
    let n = options.len();
    let enabled_at = |i: usize| options[i].enabled;
    let step = |from: usize, d: i64| -> usize {
        let mut i = from as i64;
        for _ in 0..n { i = (i + d).rem_euclid(n as i64); if enabled_at(i as usize) { return i as usize; } }
        from
    };
    if down { layout.drop.hover = step(layout.drop.hover, 1); }
    if up { layout.drop.hover = step(layout.drop.hover, -1); }
    if home { layout.drop.hover = step(n - 1, 1); }
    if end { layout.drop.hover = step(0, -1); }
    let mut pick = if enter && layout.drop.hover < n && enabled_at(layout.drop.hover) { Some(layout.drop.hover) } else { None };
    let mut close = esc;
    egui::Area::new(egui::Id::NULL.with(("noema-dropdown", id))).order(egui::Order::Foreground).fixed_pos(area.min).show(ui.ctx(), |ui| {
        let (_, _) = ui.allocate_exact_size(area.size(), Sense::hover());
        ui.painter().rect(area, corner(c.popup_radius), color(c.popup_fill), stroke(c.popup_edge_width, c.popup_edge), egui::StrokeKind::Inside);
        let inset = c.popup_edge_width as f32;
        for (i, o) in options.iter().enumerate() {
            let rr = egui::Rect::from_min_size(Pos2::new(area.min.x + inset, area.min.y + inset + i as f32 * row_h), egui::vec2(area.width() - 2.0 * inset, row_h));
            let resp = ui.interact(rr, ui.scope_id().with(("row", i)), if o.enabled { Sense::click() } else { Sense::hover() });
            resp.widget_info(|| WidgetInfo::selected(Role::ListItem, o.enabled, i == selected, o.label.as_str()));
            if let Some(b) = &base { layout.place_at(ui, crate::address::join(b, &format!("~option#{i}")), rr, Some(resp.id)); }
            if o.enabled && resp.hovered() && ui.input(|i| i.pointer.delta() != egui::Vec2::ZERO) { layout.drop.hover = i; }
            if i == layout.drop.hover { ui.painter().rect_filled(rr, corner(c.popup_radius), color(c.popup_hover)); }
            let fg = ui.style().visuals.widgets.inactive.text_color();
            let txt = if o.enabled { color(o.face.text.color) } else { ui.style().visuals.widgets.noninteractive.text_color() };
            let st = if o.enabled { m::IconState::Rest } else { m::IconState::Disabled };
            paint_face(ui, layout, rr, &o.face, c, dim(fg, o.enabled), txt, st, true, 0.0);
            if i == selected {
                let mk = &c.marks.check;
                let at = egui::Rect::from_min_size(Pos2::new((rr.max.x - c.pad_x as f32 - mk.w as f32).floor(), (rr.center().y - mk.h as f32 / 2.0).floor()),
                    egui::vec2(mk.w as f32, mk.h as f32));
                paint_mask(ui, layout, at, mk, fg);
            }
            if resp.clicked() { pick = Some(i); }
        }
    });
    if let Some(p) = pick { events.push(Event::Choice(id, p as u32)); close = true; }
    // a press elsewhere closes it, and is not taken by the control behind it this frame
    if ui.input(|i| i.pointer.any_pressed()) {
        if let Some(p) = ui.input(|i| i.pointer.interact_pos()) { if !area.contains(p) && !ctrl.contains(p) { close = true; } }
    }
    if close { layout.drop.open = None; }
}
