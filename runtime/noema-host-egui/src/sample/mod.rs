//! The sample application: `emitted` is the Rust the Noema Rust target prints for the code-model module
//! `NoemaTests.HostSample` (state, `init`, `step`, `view`, the view-model types and the `Command` sum);
//! `bridge` is the only hand-written code between it and the runtime's plain types.

#[forbid(unsafe_code)]
#[path = "emitted.rs"]
pub mod emitted;

use crate::command::Command;
use crate::host::Program;
use crate::model::{Dock, Event, Label, Menu, MenuItem, ModelError, View, Widget};
use std::sync::Arc;

use emitted as em;

fn text(v: &Arc<Vec<u8>>) -> String { String::from_utf8_lossy(v).into_owned() }

fn bytes(s: &str) -> Arc<Vec<u8>> { Arc::new(s.as_bytes().to_vec()) }

fn label(l: &em::Label, what: &'static str) -> Result<Label, ModelError> {
    if l.first == 0 { return Err(ModelError::EmptyLabel(what)); }
    let mut b = vec![l.first];
    b.extend(l.rest.iter());
    Label::new(&String::from_utf8_lossy(&b), what)
}

fn widget(w: &em::Widget) -> Result<Widget, ModelError> {
    use em::__nm_Widget as W;
    Ok(match &*w.v {
        W::Text(t) => Widget::Text(text(t)),
        W::Button(id, l, t) => Widget::Button { id: *id, label: label(l, "button")?, text: text(t) },
        W::Number(id, l, v, min, max) => Widget::Number { id: *id, label: label(l, "number field")?, value: *v, min: *min, max: *max },
        W::Field(id, l, v) => Widget::Field { id: *id, label: label(l, "text field")?, value: text(v) },
        W::Canvas(id, l, w, h, px) => Widget::Canvas { id: *id, label: label(l, "canvas")?, w: *w, h: *h, pixels: px.to_vec() },
        W::Row(c) => Widget::Row(c.iter().map(widget).collect::<Result<_, _>>()?),
        W::Column(c) => Widget::Column(c.iter().map(widget).collect::<Result<_, _>>()?),
    })
}

fn dock(d: &em::Dock) -> Result<Dock, ModelError> {
    use em::__nm_Dock as D;
    Ok(match &*d.v {
        D::Leaf(l, w) => Dock::Leaf { title: label(l, "panel")?, content: widget(w)? },
        D::Split(axis, ratio, a, b) => Dock::Split { axis: *axis, ratio: *ratio, a: Box::new(dock(a)?), b: Box::new(dock(b)?) },
        D::Tabs(t, active) => Dock::Tabs { tabs: t.iter().map(dock).collect::<Result<_, _>>()?, active: *active },
    })
}

fn menu(m: &em::Menu) -> Result<Menu, ModelError> {
    Ok(Menu {
        title: label(&m.title, "menu")?,
        items: m
            .items
            .iter()
            .map(|i| Ok(MenuItem { id: i.id, label: label(&i.label, "menu item")?, enabled: i.enabled != 0 }))
            .collect::<Result<_, ModelError>>()?,
    })
}

fn event(e: Event) -> em::Event {
    use em::__nm_Event as E;
    let v = match e {
        Event::Click(id) => E::Click(id),
        Event::NumberChanged(id, v) => E::NumberChanged(id, v),
        Event::TextChanged(id, t) => E::TextChanged(id, bytes(&t)),
        Event::MenuPick(id) => E::MenuPick(id),
        Event::CanvasPointer { id, x, y, down } => E::CanvasPointer(id, x, y, down as u8),
        Event::Tick => E::Tick,
        Event::StoreDone(id) => E::StoreDone(id),
    };
    em::Event { v: Arc::new(v) }
}

fn command(c: &em::Command) -> Command {
    use em::__nm_Command as C;
    match &*c.v {
        C::WindowSetTitle(t) => Command::WindowSetTitle(text(t)),
        C::ClipboardWrite(t) => Command::ClipboardWrite(text(t)),
        C::LogWrite(l) => Command::LogWrite(text(l)),
        C::StorageWrite(k, c) => Command::StorageWrite { key: text(k), contents: text(c) },
        C::StoreAppend(id, e) => Command::StoreAppend { id: *id, entry: text(e) },
        C::TimerWakeAt(at) => Command::TimerWakeAt(*at),
        C::TimerCancel => Command::TimerCancel,
        C::WindowClose => Command::WindowClose,
    }
}

pub struct SampleProgram;

impl Program for SampleProgram {
    type State = em::State;
    fn init() -> em::State { em::init() }
    fn view(s: &em::State) -> Result<View, ModelError> {
        let v = em::view(s.clone());
        Ok(View { menus: v.menus.iter().map(menu).collect::<Result<_, _>>()?, dock: dock(&v.dock)?, status: text(&v.status) })
    }
    fn step(s: em::State, _now: u64, e: Event) -> (em::State, Vec<Command>) {
        let r = em::step(s, event(e));
        let cmds = r.commands.iter().map(command).collect();
        (r.state, cmds)
    }
}

/// The authorities the sample's host grants: the window title and the log.  Clipboard and storage are not.
pub fn default_authority() -> crate::command::Authority {
    crate::command::Authority::none().grant("ui.window").grant("log.write")
}
