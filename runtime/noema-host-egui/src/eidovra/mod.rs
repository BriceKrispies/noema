//! The first Eidovra slice as a program of the host: `emitted` is the Rust the Noema Rust target prints for
//! `init`, `step` and `view` of the store definitions `eid.impl.app.*` (`noema-emit-app`, written next to its
//! `interface.txt`); `bridge` here is the only hand-written code between it and the runtime's plain types.
//!
//! The emitted names are positional (`f0`, `C3`) and stable: a type is `T` and its identifier, a field is its
//! index, a constructor is its index.  `interface.txt` lists the command constructors with the host operation
//! each one is; `tests::commands_follow_the_declared_operations` checks this file against the same order.

#[forbid(unsafe_code)]
#[path = "emitted.rs"]
pub mod emitted;

use crate::command::{Authority, Command};
use crate::host::Program;
use crate::model::{Dock, Event, Label, Menu, MenuItem, ModelError, View, Widget};
use emitted as em;

type ECommand = em::Teid_impl_Command;
type EWidget = em::Teid_impl_Widget;
type EDock = em::Teid_impl_Dock;

fn label(l: &em::Teid_impl_Label, what: &'static str) -> Result<Label, ModelError> {
    // the first byte and the rest: a label cannot be empty by construction
    let mut b = vec![l.f0];
    b.extend_from_slice(l.f1.as_bytes());
    Label::new(&String::from_utf8_lossy(&b), what)
}

fn widget(w: &EWidget) -> Result<Widget, ModelError> {
    use em::__nm_Teid_impl_Widget as W;
    Ok(match &*w.v {
        W::C0(t) => Widget::Text(t.to_string()),
        W::C1(id, l, t) => Widget::Button { id: *id, label: label(l, "button")?, text: t.to_string() },
        W::C2(id, l, v, min, max) => Widget::Number { id: *id, label: label(l, "number field")?, value: *v, min: *min, max: *max },
        W::C3(id, l, v) => Widget::Field { id: *id, label: label(l, "text field")?, value: v.to_string() },
        W::C4(id, l, w, h, px) => Widget::Canvas { id: *id, label: label(l, "canvas")?, w: *w, h: *h, pixels: px.to_vec() },
        W::C5(c) => Widget::Row(c.iter().map(widget).collect::<Result<_, _>>()?),
        W::C6(c) => Widget::Column(c.iter().map(widget).collect::<Result<_, _>>()?),
    })
}

fn dock(d: &EDock) -> Result<Dock, ModelError> {
    use em::__nm_Teid_impl_Dock as D;
    Ok(match &*d.v {
        D::C0(l, w) => Dock::Leaf { title: label(l, "panel")?, content: widget(w)? },
        D::C1(axis, ratio, a, b) => Dock::Split { axis: *axis, ratio: *ratio, a: Box::new(dock(a)?), b: Box::new(dock(b)?) },
        D::C2(t, active) => Dock::Tabs { tabs: t.iter().map(dock).collect::<Result<_, _>>()?, active: *active },
    })
}

fn menu(m: &em::Teid_impl_Menu) -> Result<Menu, ModelError> {
    Ok(Menu {
        title: label(&m.f0, "menu")?,
        items: m
            .f1
            .iter()
            .map(|i| Ok(MenuItem { id: i.f0, label: label(&i.f1, "menu item")?, enabled: i.f2 != 0 }))
            .collect::<Result<_, ModelError>>()?,
    })
}

fn event(e: Event) -> em::Teid_impl_Event {
    use em::__nm_Teid_impl_Event as E;
    let v = match e {
        Event::Click(id) => E::C0(id),
        Event::NumberChanged(id, v) => E::C1(id, v),
        Event::TextChanged(id, t) => E::C2(id, t.into()),
        Event::MenuPick(id) => E::C3(id),
        Event::CanvasPointer { id, x, y, down } => E::C4(id, x, y, down as u8),
        Event::Tick => E::C5,
        Event::StoreDone(id) => E::C6(id),
    };
    em::Teid_impl_Event { v: std::sync::Arc::new(v) }
}

/// The constructors of the store's `Command` type are the declared host operations in declaration order.
fn command(c: &ECommand) -> Command {
    use em::__nm_Teid_impl_Command as C;
    match &*c.v {
        C::C0(t) => Command::WindowSetTitle(t.to_string()),
        C::C1(t) => Command::ClipboardWrite(t.to_string()),
        C::C2(t) => Command::LogWrite(t.to_string()),
        C::C3(k, t) => Command::StorageWrite { key: k.to_string(), contents: t.to_string() },
        C::C4(id, e) => Command::StoreAppend { id: *id, entry: e.to_string() },
        C::C5(at) => Command::TimerWakeAt(*at),
        C::C6 => Command::TimerCancel,
        C::C7 => Command::WindowClose,
    }
}

pub struct EidovraProgram;

impl Program for EidovraProgram {
    type State = em::Teid_impl_AppState;
    fn init() -> Self::State { em::nm_export_init() }
    fn view(s: &Self::State) -> Result<View, ModelError> {
        let v = em::nm_export_view(s.clone());
        Ok(View { menus: v.f0.iter().map(menu).collect::<Result<_, _>>()?, dock: dock(&v.f1)?, status: v.f2.to_string() })
    }
    fn step(s: Self::State, now: u64, e: Event) -> (Self::State, Vec<Command>) {
        let out = em::nm_export_step(s, now, event(e));
        let cmds = out.f1.iter().map(command).collect();
        (out.f0, cmds)
    }
}

/// The authorities the app's host grants: the window title and close, the log, the store and the timer.  The
/// clipboard is not (and the slice never asks for it).
pub fn default_authority() -> Authority {
    Authority::none().grant("ui.window").grant("log.write").grant("storage.write").grant("timer")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::command::OPS;
    use em::__nm_Teid_impl_Command as C;
    use std::sync::Arc;

    fn mk(c: C) -> ECommand { ECommand { v: Arc::new(c) } }

    #[test]
    fn commands_follow_the_declared_operations() {
        let t: Arc<str> = "x".into();
        let all = [
            mk(C::C0(t.clone())), mk(C::C1(t.clone())), mk(C::C2(t.clone())), mk(C::C3(t.clone(), t.clone())),
            mk(C::C4(1, t.clone())), mk(C::C5(9)), mk(C::C6), mk(C::C7),
        ];
        assert_eq!(all.len(), OPS.len());
        for (i, c) in all.iter().enumerate() { assert_eq!(command(c).op(), OPS[i].0, "constructor C{i}"); }
    }
}
