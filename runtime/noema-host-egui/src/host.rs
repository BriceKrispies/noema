//! The application loop's state machine: `Host` owns the state of a `Program`, feeds it events, executes the
//! commands it returns under the granted authority, and records every event, command and outcome.

use crate::command::{execute, Authority, Command, Effects};
use crate::model::{Event, ModelError, View};

/// An application as three pure functions (emitted by Noema).
pub trait Program {
    type State: Clone;
    fn init() -> Self::State;
    fn view(state: &Self::State) -> Result<View, ModelError>;
    fn step(state: Self::State, event: Event) -> (Self::State, Vec<Command>);
}

pub struct Host<P: Program> {
    pub state: P::State,
    pub authority: Authority,
    pub effects: Effects,
    /// the event/command/outcome sequence, one line each: `E <event>`, `C <command>`, `O <outcome>`
    pub transcript: Vec<String>,
}

impl<P: Program> Host<P> {
    pub fn new(authority: Authority) -> Self {
        Host { state: P::init(), authority, effects: Effects::default(), transcript: Vec::new() }
    }

    pub fn dispatch(&mut self, ev: Event) {
        self.transcript.push(format!("E {ev}"));
        let (next, cmds) = P::step(self.state.clone(), ev);
        self.state = next;
        for c in cmds {
            self.transcript.push(format!("C {c}"));
            let out = execute(&c, &self.authority, &mut self.effects);
            self.transcript.push(format!("O {out}"));
        }
    }

    /// The view of the current state, checked: a view the runtime cannot draw faithfully is refused.
    pub fn view(&self) -> Result<View, ModelError> {
        let v = P::view(&self.state)?;
        v.validate()?;
        Ok(v)
    }
}
