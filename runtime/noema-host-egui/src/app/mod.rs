//! Any application as a program of the host.  `em` is the root crate of the crate graph the Noema Rust target prints
//! for an application's exports `init`, `step` and `view` (`noema-emit-app`, WG-6776: `app/nm_app`, which re-exports
//! every crate of the program); this bridge is written once against the names the emitter derives from the standard
//! library's types (`Tstd_ui_Node`, `Tstd_app_Event`, ...: a type is `T` and its identifier with dots as underscores, a
//! field is `f<index>`, a constructor `C<index>`) and knows no application.  The only application-specific input is the
//! emitted crate graph and the state type below.
//!
//! With the feature `view-only` the application is `app-view/nmv_app`, which has only `init` and `view`: the host
//! draws `view(init)` every frame and delivers no event.

#[cfg(not(feature = "view-only"))]
use nm_app as em;
#[cfg(feature = "view-only")]
use nmv_app as em;

#[allow(unused_imports)]
use crate::command::{Authority, Command};
use crate::host::Program;
#[allow(unused_imports)]
use crate::model::Event;
use crate::model::{self as m, Frame, Label, ModelError, Tip};
#[allow(unused_imports)]
use std::sync::Arc;

/// The application's state type: the result of its `init` export.
pub type State = em::NmState;

thread_local! {
    /// the `std.ui.lazy` hits and misses of the last view (WG-6874)
    static LAZY: std::cell::Cell<(u64, u64)> = const { std::cell::Cell::new((0, 0)) };
}

fn label(l: &em::Tstd_ui_Label, what: &'static str) -> Result<Label, ModelError> {
    // the first byte and the rest: a label cannot be empty by construction
    let mut b = vec![l.f_0];
    b.extend_from_slice(l.f_1.as_bytes());
    Label::new(&String::from_utf8_lossy(&b), what)
}

fn tip(tip: &str, help: &str) -> Tip { Tip::new(tip, help) }

fn color(c: &em::Tstd_ui_Color) -> m::Color { m::Color { r: c.f_0, g: c.f_1, b: c.f_2, a: c.f_3 } }

fn rect(r: &em::Tstd_ui_Rect) -> m::Rect { m::Rect { x: r.f_0, y: r.f_1, w: r.f_2, h: r.f_3 } }

fn font(f: &em::Tstd_ui_Font) -> m::Font {
    use em::__nm_Tstd_ui_Font as F;
    match &*f.v { F::C0 => m::Font::Proportional, F::C1 => m::Font::Monospace, F::C2 => m::Font::Strong }
}

fn align(a: &em::Tstd_ui_Align) -> m::Align {
    use em::__nm_Tstd_ui_Align as A;
    match &*a.v { A::C0 => m::Align::Start, A::C1 => m::Align::Center, A::C2 => m::Align::End }
}

fn text(t: &em::Tstd_ui_Text) -> m::Text { m::Text { text: t.f_0.to_string(), size: t.f_1, font: font(&t.f_2), color: color(&t.f_3) } }

fn name(n: &em::Tstd_ui_Name) -> String { n.f_0.to_string() }

/// `std.ui.At` (WG-6968): the routing id and the address segment.
fn at(a: &em::Tstd_ui_At) -> m::At {
    use em::{__nm_Tstd_ui_Key as K, __nm_Tstd_ui_Role as R};
    let key = match &*a.f_1.v { K::C0 => m::Key::None, K::C1(n) => m::Key::Num(*n), K::C2(t) => m::Key::Text(t.to_string()) };
    let role = match &*a.f_2.v { R::C0 => m::AtRole::Auto, R::C1 => m::AtRole::Toggle, R::C2 => m::AtRole::Radio };
    m::At { name: name(&a.f_0), key, role }
}

fn scope(s: &em::Tstd_ui_Scope) -> m::Scope {
    use em::{__nm_Tstd_ui_Extent as E, __nm_Tstd_ui_Scope as S};
    match &*s.v {
        S::C0 => m::Scope::Panel,
        S::C1(e) => m::Scope::List(match &*e.v { E::C0 => None, E::C1(first, total) => Some((*first, *total)) }),
        S::C2 => m::Scope::Row,
        S::C3 => m::Scope::Dialog,
        S::C4 => m::Scope::Popup,
        S::C5 => m::Scope::Toolbar,
        S::C6 => m::Scope::Group,
    }
}

fn item(i: &em::Tstd_ui_MenuItem) -> Result<m::MenuItem, ModelError> {
    use em::__nm_Tstd_ui_MenuItem as I;
    Ok(match &*i.v {
        I::C0(a, l, sc, enabled, checked, t, h) => m::MenuItem::Entry {
            id: a.f_3, at: at(a), label: label(l, "menu item")?, shortcut: sc.to_string(), enabled: *enabled != 0, checked: *checked != 0, tip: tip(t, h) },
        I::C1 => m::MenuItem::Separator,
        I::C2(n, l, items, t, h) => m::MenuItem::Sub { name: name(n), label: label(l, "submenu")?, items: items.iter().map(item).collect::<Result<_, _>>()?, tip: tip(t, h) },
    })
}

fn menu(mn: &em::Tstd_ui_Menu) -> Result<m::Menu, ModelError> {
    Ok(m::Menu {
        name: name(&mn.f_0), title: label(&mn.f_1, "menu")?, items: mn.f_2.iter().map(item).collect::<Result<_, _>>()?, tip: tip(&mn.f_3, &mn.f_4),
    })
}

fn mask(k: &em::Tstd_ui_Mask) -> m::Mask { m::Mask { w: k.f_0, h: k.f_1, bits: k.f_2.to_vec() } }

fn glyph(k: &em::Tstd_ui_Glyph) -> m::Glyph { m::Glyph { w: k.f_0, h: k.f_1, cells: k.f_2.to_vec() } }

fn icons(p: &em::Tstd_ui_IconPalette) -> m::IconPalette {
    m::IconPalette {
        rest: p.f_0.iter().map(color).collect(), hover: p.f_1.iter().map(color).collect(),
        pressed: p.f_2.iter().map(color).collect(), disabled: p.f_3.iter().map(color).collect(),
    }
}

fn pic(p: &em::Tstd_ui_Pic) -> m::Pic {
    use em::__nm_Tstd_ui_Pic as P;
    match &*p.v { P::C0 => m::Pic::None, P::C1(n, g) => m::Pic::Glyph(n.to_string(), glyph(g)), P::C2(n, k) => m::Pic::Mask(n.to_string(), mask(k)) }
}

fn face(f: &em::Tstd_ui_Face) -> m::Face {
    use em::__nm_Tstd_ui_Trail as T;
    m::Face { pic: pic(&f.f_0), text: text(&f.f_1), show_text: f.f_2 != 0,
              trail: match &*f.f_3.v { T::C0 => m::Trail::None, T::C1 => m::Trail::Chevron } }
}

fn tab_item(t: &em::Tstd_ui_TabItem) -> Result<m::TabItem, ModelError> {
    Ok(m::TabItem { id: t.f_0.f_3, at: at(&t.f_0), label: label(&t.f_1, "tab")?, face: face(&t.f_2), enabled: t.f_3 != 0, tip: tip(&t.f_4, &t.f_5) })
}

fn choice(o: &em::Tstd_ui_ChoiceItem) -> Result<m::Choice, ModelError> {
    Ok(m::Choice { label: label(&o.f_0, "dropdown option")?, face: face(&o.f_1), enabled: o.f_2 != 0 })
}

fn controls(c: &em::Tstd_ui_Controls) -> m::Controls {
    m::Controls {
        pad_x: c.f_0, icon_gap: c.f_1, text_gap: c.f_2, check_size: c.f_3, check_radius: c.f_4,
        check_on: color(&c.f_5), check_off_edge: color(&c.f_6), check_mark: color(&c.f_7),
        slider_track_h: c.f_8, slider_track: color(&c.f_9), slider_fill: color(&c.f_10), slider_thumb_r: c.f_11, slider_thumb: color(&c.f_12),
        tab_fill: color(&c.f_13), tab_text: color(&c.f_14), tab_active_fill: color(&c.f_15), tab_active_text: color(&c.f_16),
        tab_accent: color(&c.f_17), tab_accent_w: c.f_18, tab_radius: c.f_19,
        popup_fill: color(&c.f_20), popup_edge: color(&c.f_21), popup_edge_width: c.f_22, popup_radius: c.f_23,
        popup_hover: color(&c.f_24), popup_row_h: c.f_25,
        marks: m::Marks { chevron: mask(&c.f_26.f_0), check: mask(&c.f_26.f_1), spin_up: mask(&c.f_26.f_2), spin_down: mask(&c.f_26.f_3) },
        selected_fill: color(&c.f_27), selected_edge: color(&c.f_28),
        tab_edge: color(&c.f_29), tab_hover_fill: color(&c.f_30), tab_raise: c.f_31, tab_sep_h: c.f_32, tab_inset: c.f_33,
    }
}

fn pressed(p: &em::Tstd_ui_Pressed) -> m::Pressed {
    m::Pressed { fill: color(&p.f_0), edge_dark: color(&p.f_1), edge_light: color(&p.f_2), edge_width: p.f_3, offset: p.f_4 }
}

fn node(n: &em::Tstd_ui_Node) -> Result<m::Node, ModelError> {
    use em::__nm_Tstd_ui_Node as N;
    Ok(match &*n.v {
        N::C0(r, c) => m::Node::Fill(rect(r), color(c)),
        N::C1(r, w, c) => m::Node::Border(rect(r), *w, color(c)),
        N::C2(x0, y0, x1, y1, w, c) => m::Node::Line { x0: *x0, y0: *y0, x1: *x1, y1: *y1, width: *w, color: color(c) },
        N::C3(r, t, h, v) => m::Node::Text { rect: rect(r), text: text(t), h: align(h), v: align(v) },
        N::C4(a, r, l, t, enabled, selected, tp, hp) => m::Node::Button {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "button")?, text: text(t), enabled: *enabled != 0, selected: *selected != 0, tip: tip(tp, hp) },
        N::C5(a, r, l, v, tp, hp) => m::Node::Field { id: a.f_3, at: at(a), rect: rect(r), label: label(l, "text field")?, value: v.to_string(), tip: tip(tp, hp) },
        N::C6(a, r, l, v, min, max, tp, hp) => m::Node::Number {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "number field")?, value: *v, min: *min, max: *max, tip: tip(tp, hp) },
        N::C7(a, r, l, w, h, px, rev, d, tp, hp) => m::Node::Canvas {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "canvas")?, w: *w, h: *h, pixels: px.to_vec(), revision: *rev, damage: rect(d), tip: tip(tp, hp) },
        N::C8(r, c) => m::Node::Clip(rect(r), c.iter().map(node).collect::<Result<_, _>>()?),
        N::C9(r, ms) => m::Node::MenuBar(rect(r), ms.iter().map(menu).collect::<Result<_, _>>()?),
        N::C10(r, mk, c) => m::Node::Icon(rect(r), mask(mk), color(c)),
        N::C11(a, r, l, mk, enabled, selected, tp, hp) => m::Node::IconButton {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "icon button")?, mask: mask(mk), enabled: *enabled != 0, selected: *selected != 0, tip: tip(tp, hp) },
        N::C12(r, g, st) => m::Node::GlyphIcon(rect(r), glyph(g),
            m::IconState::from_code(*st).ok_or(ModelError::Glyph { what: "glyph state is not 0 to 3" })?),
        N::C13(a, r, l, g, enabled, selected, tp, hp) => m::Node::GlyphButton {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "glyph button")?, glyph: glyph(g), enabled: *enabled != 0, selected: *selected != 0, tip: tip(tp, hp) },
        N::C14(r, l, tp, hp) => m::Node::Hint { rect: rect(r), label: label(l, "hint")?, tip: tip(tp, hp) },
        N::C15(a, r, l, v, ov, tp, hp) => m::Node::Surface {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "surface")?, view: surface_view(v), overlay: ov.iter().map(mark).collect(), tip: tip(tp, hp) },
        N::C16(r, fill, edge, w, radius) => m::Node::Panel { rect: rect(r), fill: color(fill), edge: color(edge), edge_width: *w, radius: *radius },
        N::C17(a, r, l, f, enabled, selected, tp, hp) => m::Node::FaceButton {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "face button")?, face: face(f), enabled: *enabled != 0, selected: *selected != 0, tip: tip(tp, hp) },
        N::C29(a, r, l, f, enabled, selected, tp, hp) => m::Node::CellButton {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "cell button")?, face: face(f), enabled: *enabled != 0, selected: *selected != 0, tip: tip(tp, hp) },
        N::C18(a, r, l, f, opts, sel, enabled, tp, hp) => m::Node::Dropdown {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "dropdown")?, face: face(f), options: opts.iter().map(choice).collect::<Result<_, _>>()?,
            selected: *sel, enabled: *enabled != 0, tip: tip(tp, hp) },
        N::C19(a, r, l, checked, t, enabled, tp, hp) => m::Node::Checkbox {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "checkbox")?, checked: *checked != 0, text: text(t), enabled: *enabled != 0, tip: tip(tp, hp) },
        N::C20(a, r, l, v, min, max, step, enabled, tp, hp) => m::Node::Spin {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "spin field")?, value: *v, min: *min, max: *max, step: *step, enabled: *enabled != 0, tip: tip(tp, hp) },
        N::C21(a, r, l, v, min, max, step, enabled, tp, hp) => m::Node::Slider {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "slider")?, value: *v, min: *min, max: *max, step: *step, enabled: *enabled != 0, tip: tip(tp, hp) },
        N::C22(a, r, l, s, bd, tp, hp) => m::Node::Image {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "image")?, surface: *s, backdrop: backdrop(bd), tip: tip(tp, hp) },
        N::C23(a, r, l, f, selected, enabled, tp, hp) => m::Node::Tab {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "tab")?, face: face(f), selected: *selected != 0, enabled: *enabled != 0, tip: tip(tp, hp) },
        N::C24(a, r, l, selected, enabled, tp, hp, kids) => m::Node::Region {
            id: a.f_3, at: at(a), rect: rect(r), label: label(l, "region")?, selected: *selected != 0, enabled: *enabled != 0, tip: tip(tp, hp),
            children: kids.iter().map(node).collect::<Result<_, _>>()? },
        N::C25(r, l, kids) => m::Node::Group { rect: rect(r), label: label(l, "group")?, children: kids.iter().map(node).collect::<Result<_, _>>()? },
        N::C26(r, a, s, l, kids) => m::Node::Scoped {
            rect: rect(r), at: at(a), scope: scope(s), label: label(l, "scope")?, children: kids.iter().map(node).collect::<Result<_, _>>()? },
        N::C27(r, a, t, h, v) => m::Node::NamedText { rect: rect(r), at: at(a), text: text(t), h: align(h), v: align(v) },
        N::C28(a, r, l, tabs, sel) => m::Node::TabStrip {
            at: at(a), rect: rect(r), label: label(l, "tab strip")?, tabs: tabs.iter().map(tab_item).collect::<Result<_, _>>()?, selected: *sel },
    })
}

fn backdrop(b: &em::Tstd_ui_Backdrop) -> Option<(m::Color, m::Color, u32)> {
    use em::__nm_Tstd_ui_Backdrop as B;
    match &*b.v { B::C0 => None, B::C1(a, c, n) => Some((color(a), color(c), *n)) }
}

fn surface_view(v: &em::Tstd_ui_SurfaceView) -> m::SurfaceView {
    use em::__nm_Tstd_ui_Zoom as Z;
    use em::__nm_Tstd_ui_FitSnap as FS;
    use em::__nm_Tstd_ui_Cursor as K;
    m::SurfaceView {
        surface: v.f_0,
        zoom: match &*v.f_1.v { Z::C0(sn, mg) => m::Zoom::Fit { snap: match &*sn.v { FS::C0 => m::Snap::Exact, FS::C1 => m::Snap::Steps }, margin: *mg }, Z::C1(s) => m::Zoom::Scale(*s) },
        cx: v.f_2, cy: v.f_3, layers: v.f_4.to_vec(),
        backdrop: backdrop(&v.f_5), hover: v.f_6 != 0,
        cursor: match &*v.f_7.v { K::C0 => m::Cursor::None, K::C1(mk, dx, dy) => m::Cursor::Outline(mask(mk), *dx, *dy), K::C2 => m::Cursor::Cross },
    }
}

fn mark(k: &em::Tstd_ui_Mark) -> m::Mark {
    use em::__nm_Tstd_ui_Mark as M;
    match &*k.v {
        M::C0(x0, y0, x1, y1, w, c) => m::Mark::Line { x0: *x0, y0: *y0, x1: *x1, y1: *y1, width: *w, color: color(c) },
        M::C1(x, y, w, h, sw, c) => m::Mark::Rect { x: *x, y: *y, w: *w, h: *h, width: *sw, color: color(c) },
        M::C2(x, y, w, h, bits, c) => m::Mark::Cells { x: *x, y: *y, w: *w, h: *h, bits: bits.to_vec(), color: color(c) },
    }
}

fn widget_visuals(v: &em::Tstd_ui_WidgetVisuals) -> m::WidgetVisuals {
    m::WidgetVisuals {
        bg_fill: color(&v.f_0), weak_bg_fill: color(&v.f_1), bg_stroke_width: v.f_2, bg_stroke: color(&v.f_3),
        corner_radius: v.f_4, fg_stroke_width: v.f_5, fg_stroke: color(&v.f_6), expansion: v.f_7,
    }
}

fn tooltips(t: &em::Tstd_ui_Tooltips) -> m::Tooltips {
    m::Tooltips {
        enabled: t.f_0 != 0, delay_ms: t.f_1, expand_on_focus: t.f_2 != 0, expand_key: t.f_3.to_string(),
        tip_max_width: t.f_4, help_max_width: t.f_5, help_max_height: t.f_6,
    }
}

fn style(s: &em::Tstd_ui_Style) -> m::Style {
    m::Style {
        dark_mode: s.f_0 != 0,
        panel_fill: color(&s.f_1), window_fill: color(&s.f_2), window_stroke_width: s.f_3, window_stroke: color(&s.f_4),
        faint_bg: color(&s.f_5), extreme_bg: color(&s.f_6), text_edit_bg: color(&s.f_7), warn_fg: color(&s.f_8),
        error_fg: color(&s.f_9), hyperlink: color(&s.f_10), weak_text: color(&s.f_11), selection_bg: color(&s.f_12),
        selection_stroke_width: s.f_13, selection_stroke: color(&s.f_14),
        widgets: s.f_15.iter().map(widget_visuals).collect(),
        item_spacing_x: s.f_16, item_spacing_y: s.f_17, button_padding_x: s.f_18, button_padding_y: s.f_19,
        menu_margin: s.f_20, window_margin: s.f_21, interact_size_x: s.f_22, interact_size_y: s.f_23,
        icon_width: s.f_24, icon_spacing: s.f_25, scroll_bar_width: s.f_26,
        text_styles: s.f_27.iter().map(|t| m::TextStyle { name: t.f_0.to_string(), size: t.f_1, font: font(&t.f_2) }).collect(),
        animation_time: s.f_28,
        pressed: pressed(&s.f_29),
        icons: icons(&s.f_30),
        tooltips: tooltips(&s.f_31),
        controls: controls(&s.f_32),
    }
}

fn frame(f: &em::Tstd_ui_Frame) -> Result<Frame, ModelError> {
    Ok(Frame {
        style: style(&f.f_0), background: color(&f.f_1), nodes: f.f_2.iter().map(node).collect::<Result<_, _>>()?, title: f.f_3.to_string(),
        bindings: f.f_4.iter().map(|b| m::Binding { chord: b.f_0.to_string(), scope: b.f_1.to_string(), description: b.f_2.to_string() }).collect(),
    })
}

/// `std.app.ClickInfo` of a click (WG-6874 C15): the constructors of `MouseButton` and `ClickSource` in declaration order.
#[cfg(not(feature = "view-only"))]
fn click_info(c: crate::model::ClickInfo) -> em::Tstd_app_ClickInfo {
    use em::__nm_Tstd_ui_Key as K;
    use crate::model::{ClickSource as S, MouseButton as B};
    use em::{__nm_Tstd_app_ClickSource as CS, __nm_Tstd_app_MouseButton as MB};
    let button = match c.button { B::Primary => MB::C0, B::Secondary => MB::C1, B::Middle => MB::C2, B::Back => MB::C3, B::Forward => MB::C4 };
    let source = match c.source { S::Mouse => CS::C0, S::Pen => CS::C1, S::Touch => CS::C2, S::Keyboard => CS::C3, S::Assistive => CS::C4 };
    let key = match &c.key { m::Key::None => K::C0, m::Key::Num(n) => K::C1(*n), m::Key::Text(t) => K::C2(Arc::new(t.clone())) };
    let m = c.mods;
    em::Tstd_app_ClickInfo {
        f_0: em::Tstd_app_MouseButton { v: Arc::new(button) },
        f_1: c.count,
        f_2: em::Tstd_app_Mods { f_0: m.shift as u8, f_1: m.alt as u8, f_2: m.primary as u8, f_3: m.platform as u8 },
        f_3: em::Tstd_app_ClickSource { v: Arc::new(source) },
        f_4: em::Tstd_ui_Key { v: Arc::new(key) },
    }
}

#[cfg(not(feature = "view-only"))]
fn event(e: Event) -> em::Tstd_app_Event {
    use em::__nm_Tstd_app_Event as E;
    let v = match e {
        Event::Click(id, c) => E::C0(id, click_info(c)),
        Event::NumberChanged(id, v) => E::C1(id, v),
        Event::TextChanged(id, t) => E::C2(id, Arc::from(t)),
        Event::MenuPick(id) => E::C3(id),
        Event::CanvasPointer { id, x, y, down, mods } => E::C4(id, x, y, down as u8, mods),
        Event::Tick => E::C5,
        Event::StoreDone(id) => E::C6(id),
        Event::FilePicked(id, p) => E::C7(id, Arc::from(p)),
        Event::FilePickCancelled(id) => E::C8(id),
        Event::FileWritten(id) => E::C9(id),
        Event::HostRefused(id, r) => E::C10(id, Arc::from(r)),
        Event::Started(e) => E::C11(e),
        Event::FieldCommitted(id, t) => E::C12(id, Arc::from(t)),
        Event::NumberCommitted(id, v) => E::C13(id, v),
        Event::Wheel { x, y, w, h, dx, dy, unit, mods } => E::C14(x, y, w, h, dx, dy, unit, mods),
        Event::Key { key, pressed, repeat, mods } => E::C15(Arc::from(key), pressed as u8, repeat as u8, mods),
        Event::Fault { phase, job, def, message } => E::C16(phase, job, Arc::from(def), Arc::from(message)),
        Event::SurfacePointer { id, x, y, phase, buttons, mods, scale } => E::C17(id, x, y, phase, buttons, mods, scale),
        Event::Toggled(id, on) => E::C18(id, on as u8),
        Event::Choice(id, i) => E::C19(id, i),
    };
    em::Tstd_app_Event { v: Arc::new(v) }
}

/// The constructors of `std.app.Command` are the declared host operations in declaration order.
#[cfg(not(feature = "view-only"))]
fn command(c: &em::Tstd_app_Command) -> Command {
    use em::__nm_Tstd_app_Command as C;
    match &*c.v {
        C::C0(t) => Command::WindowSetTitle(t.to_string()),
        C::C1(t) => Command::ClipboardWrite(t.to_string()),
        C::C2(t) => Command::LogWrite(t.to_string()),
        C::C3(k, t) => Command::StorageWrite { key: k.to_string(), contents: t.to_string() },
        C::C4(id, e) => Command::StoreAppend { id: *id, entry: e.to_string() },
        C::C5(at) => Command::TimerWakeAt(*at),
        C::C6 => Command::TimerCancel,
        C::C7 => Command::WindowClose,
        C::C8(u) => Command::OpenUrl(u.to_string()),
        C::C9(id, t) => Command::PickFile { id: *id, title: t.to_string() },
        C::C10(id, p, c) => Command::WriteFile { id: *id, path: p.to_string(), contents: c.to_string() },
        C::C11(id, w, h, fill) => Command::SurfaceAlloc { id: *id, w: *w, h: *h, fill: *fill },
        C::C12(id, x, y, w, h, px) => Command::SurfacePatch { id: *id, x: *x, y: *y, w: *w, h: *h, pixels: px.clone() },
        C::C13(id, x, y, w, h, c) => Command::SurfaceFill { id: *id, x: *x, y: *y, w: *w, h: *h, color: *c },
        C::C14(id) => Command::SurfaceFree(*id),
    }
}

pub struct AppProgram;

/// The fuel of one call of the program (`init`, `step`, `view`): every loop of the emitted code charges one unit per
/// iteration and a call that spends it faults with `loop.fuel` (WG-6874, `docs/design/app-runtime.md` 7.2).
pub const ROOT_FUEL: u64 = 1 << 28;

impl Program for AppProgram {
    type State = State;
    #[cfg(feature = "view-only")]
    const INPUT: bool = false;
    fn init() -> State { em::__nm_guard_begin(ROOT_FUEL); em::nm_export_init() }
    fn view(s: &State, w: i32, h: i32) -> Result<Frame, ModelError> {
        em::__nm_guard_begin(ROOT_FUEL);
        let f = em::nm_export_view(s.clone(), w, h);
        // the `std.ui.lazy` entries this view did not use are dropped (WG-6874, docs/design/app-runtime.md 5.2)
        let (hits, misses, _) = em::__nm_lazy_sweep();
        LAZY.with(|l| l.set((hits, misses)));
        frame(&f)
    }
    fn lazy_stats() -> (u64, u64) { LAZY.with(|l| l.get()) }
    #[cfg(not(feature = "view-only"))]
    fn step(s: State, now: u64, e: Event) -> (State, Vec<Command>) {
        em::__nm_guard_begin(ROOT_FUEL);
        let out = em::nm_export_step(s, now, event(e));
        let cmds = out.f_1.iter().map(command).collect();
        (out.f_0, cmds)
    }
    #[cfg(feature = "view-only")]
    fn step(s: State, _now: u64, _e: Event) -> (State, Vec<Command>) { (s, Vec::new()) }
}

/// The authorities the host grants by default: the window title and close, the log, storage, the timer and surfaces.  The
/// clipboard and the application operations (`app.open_url`, `app.pick_file`, `app.write_file`) are not granted; a
/// run grants them explicitly (`noema-app --grant app.open_url`, `--grant-write DIR`).
pub fn default_authority() -> Authority {
    Authority::none().grant("ui.window").grant("log.write").grant("storage.write").grant("timer").grant("ui.surface")
}

#[cfg(all(test, not(feature = "view-only")))]
mod tests {
    use super::*;
    use crate::command::OPS;
    use em::__nm_Tstd_app_Command as C;

    fn mk(c: C) -> em::Tstd_app_Command { em::Tstd_app_Command { v: Arc::new(c) } }

    #[test]
    fn commands_follow_the_declared_operations() {
        let t: Arc<String> = Arc::new("x".into());
        let all = [
            mk(C::C0(t.clone())), mk(C::C1(t.clone())), mk(C::C2(t.clone())), mk(C::C3(t.clone(), t.clone())),
            mk(C::C4(1, t.clone())), mk(C::C5(9)), mk(C::C6), mk(C::C7), mk(C::C8(t.clone())), mk(C::C9(2, t.clone())),
            mk(C::C10(3, t.clone(), t.clone())),
            mk(C::C11(1, 4, 4, 0)), mk(C::C12(1, 0, 0, 1, 1, Arc::new(vec![0u32]))), mk(C::C13(1, 0, 0, 1, 1, 0)), mk(C::C14(1)),
        ];
        assert_eq!(all.len(), OPS.len());
        for (i, c) in all.iter().enumerate() { assert_eq!(command(c).op(), OPS[i].0, "constructor C{i}"); }
    }

    #[test]
    fn default_authority_denies_the_application_operations() {
        use crate::headless::{Session, SCREEN};
        use crate::trace::Input;
        let a = default_authority();
        assert!(!a.allows("app.open_url") && !a.allows("app.pick_file") && !a.allows("app.write_file"));
        // the demo application's buttons 6, 7 and 8 ask for the three operations
        let mut s = Session::<AppProgram>::new(a);
        s.frame(vec![Input::Screen(SCREEN.0, SCREEN.1)]).unwrap();
        s.frame(vec![]).unwrap();
        for id in [6, 7, 8] { assert!(s.click(id).unwrap(), "button {id}"); }
        s.frame(vec![]).unwrap();
        let t = s.host.transcript.join("\n");
        for r in ["open_url.authority-not-granted", "pick_file.authority-not-granted", "write_file.authority-not-granted"] {
            assert!(t.contains(&format!("host_refused ")) && t.contains(r), "{r}\n{t}");
        }
        assert!(!t.contains("O ok open_url") && !t.contains("O ok pick_file") && !t.contains("O ok write_file"));
    }
}
