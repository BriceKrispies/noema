//! The application loop's state machine: `Host` owns the state of a `Program`, feeds it events, executes the
//! commands it returns under the granted authority, and records every event, command and outcome.
//!
//! Time is an input.  `step` takes the program clock `now` (milliseconds) with every event; nothing the program
//! computes reads a clock.  The host owns the two things that depend on time: the armed wake (`timer.wake_at`,
//! reported as `Event::Tick` by `advance` once `now` reaches it) and the completion of `store.append`
//! (`Event::StoreDone` `STORE_LATENCY_MS` later).

use crate::command::{execute, Authority, Command, Effects};
use crate::model::{Event, ModelError, View};

/// An application as three pure functions (emitted by Noema).
pub trait Program {
    type State: Clone;
    fn init() -> Self::State;
    fn view(state: &Self::State) -> Result<View, ModelError>;
    fn step(state: Self::State, now: u64, event: Event) -> (Self::State, Vec<Command>);
}

pub struct Host<P: Program> {
    pub state: P::State,
    pub authority: Authority,
    pub effects: Effects,
    /// the event/command/outcome sequence, one line each: `E @<now> <event>`, `C <command>`, `O <outcome>`
    pub transcript: Vec<String>,
}

impl<P: Program> Host<P> {
    pub fn new(authority: Authority) -> Self {
        Host { state: P::init(), authority, effects: Effects::default(), transcript: Vec::new() }
    }

    pub fn dispatch(&mut self, now: u64, ev: Event) {
        self.transcript.push(format!("E @{now} {ev}"));
        let (next, cmds) = P::step(self.state.clone(), now, ev);
        self.state = next;
        for c in cmds {
            self.transcript.push(format!("C {c}"));
            let out = execute(&c, &self.authority, &mut self.effects, now);
            self.transcript.push(format!("O {out}"));
        }
    }

    /// Report what has come due at `now`: the armed wake first, then completed store appends in (due, id) order.
    pub fn advance(&mut self, now: u64) {
        if let Some(at) = self.effects.wake {
            if at <= now {
                self.effects.wake = None;
                self.dispatch(now, Event::Tick);
            }
        }
        loop {
            let next = self.effects.pending.iter().enumerate().filter(|(_, (due, _))| *due <= now).min_by_key(|(_, p)| **p).map(|(i, _)| i);
            match next {
                Some(i) => {
                    let (_, id) = self.effects.pending.remove(i);
                    self.dispatch(now, Event::StoreDone(id));
                }
                None => break,
            }
        }
    }

    /// The view of the current state, checked: a view the runtime cannot draw faithfully is refused.
    pub fn view(&self) -> Result<View, ModelError> {
        let v = P::view(&self.state)?;
        v.validate()?;
        Ok(v)
    }
}
