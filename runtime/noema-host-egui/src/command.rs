//! The closed command vocabulary and its executor.  Mirrors the operations of the declaration
//! `Codegen.HostEgui.runtime`: one variant per operation, each with the authority it needs.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

/// The declared operations: (name, authority).  `NoemaTests.HostTest` and `tests::ops_match_declaration` keep
/// this list equal to the Lean declaration's.
pub const OPS: &[(&str, &str)] = &[
    ("window.set_title", "ui.window"),
    ("clipboard.write", "ui.clipboard"),
    ("log.write", "log.write"),
    ("storage.write", "storage.write"),
    ("store.append", "storage.write"),
    ("timer.wake_at", "timer"),
    ("timer.cancel", "timer"),
    ("window.close", "ui.window"),
];

/// How long after `store.append` executes the host reports `Event::StoreDone` for it (the platform's write
/// returning), in milliseconds of the program's clock.
pub const STORE_LATENCY_MS: u64 = 400;

pub const RUNTIME_ID: &str = "runtime.host-egui";

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Command {
    WindowSetTitle(String),
    ClipboardWrite(String),
    LogWrite(String),
    StorageWrite { key: String, contents: String },
    /// append `entry` to the store; the host answers with `Event::StoreDone(id)` once it completed
    StoreAppend { id: u64, entry: String },
    /// ask for `Event::Tick` once the clock reaches `at` (replaces an armed wake)
    TimerWakeAt(u64),
    TimerCancel,
    WindowClose,
}

impl Command {
    pub fn op(&self) -> &'static str {
        match self {
            Command::WindowSetTitle(_) => "window.set_title",
            Command::ClipboardWrite(_) => "clipboard.write",
            Command::LogWrite(_) => "log.write",
            Command::StorageWrite { .. } => "storage.write",
            Command::StoreAppend { .. } => "store.append",
            Command::TimerWakeAt(_) => "timer.wake_at",
            Command::TimerCancel => "timer.cancel",
            Command::WindowClose => "window.close",
        }
    }
    pub fn authority(&self) -> &'static str {
        OPS.iter().find(|(n, _)| *n == self.op()).map(|(_, a)| *a).expect("every command is declared")
    }
}

impl fmt::Display for Command {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Command::WindowSetTitle(t) | Command::ClipboardWrite(t) | Command::LogWrite(t) => {
                write!(f, "{} {}", self.op(), t.escape_default())
            }
            Command::StorageWrite { key, contents } => {
                write!(f, "{} {} {}", self.op(), key.escape_default(), contents.escape_default())
            }
            Command::StoreAppend { id, entry } => write!(f, "{} {} {}", self.op(), id, entry.escape_default()),
            Command::TimerWakeAt(at) => write!(f, "{} {}", self.op(), at),
            Command::TimerCancel | Command::WindowClose => write!(f, "{}", self.op()),
        }
    }
}

/// Granted authorities.  Default: none.
#[derive(Clone, Debug, Default)]
pub struct Authority { granted: BTreeSet<String> }

impl Authority {
    pub fn none() -> Authority { Authority::default() }
    pub fn grant(mut self, a: &str) -> Authority { self.granted.insert(a.to_string()); self }
    pub fn allows(&self, a: &str) -> bool { self.granted.contains(a) }
    pub fn granted(&self) -> impl Iterator<Item = &String> { self.granted.iter() }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Outcome {
    Done(&'static str),
    Refused { op: &'static str, authority: &'static str },
}

impl fmt::Display for Outcome {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Outcome::Done(op) => write!(f, "ok {op}"),
            // the same text `TrustedRuntime.authorize` gives in Lean
            Outcome::Refused { op, authority } => write!(f, "refused:{RUNTIME_ID}:{op} authority {authority} not granted"),
        }
    }
}

/// What executed commands leave behind.  Window effects are applied by the window or read by tests.
#[derive(Clone, Debug, Default)]
pub struct Effects {
    pub title: Option<String>,
    pub clipboard: Option<String>,
    pub log: Vec<String>,
    pub storage: BTreeMap<String, String>,
    /// the entries `store.append` wrote, in order
    pub journal: Vec<(u64, String)>,
    /// the armed wake, in ms of the program's clock
    pub wake: Option<u64>,
    /// `store.append` completions still to report: (due ms, id)
    pub pending: Vec<(u64, u64)>,
    /// `window.close` was executed
    pub close: bool,
    /// effects the window still has to apply (`title`, `clipboard`, `close`)
    pub dirty_window: bool,
}

/// Execute one command at program time `now` (ms): only if its authority is granted.
pub fn execute(c: &Command, auth: &Authority, fx: &mut Effects, now: u64) -> Outcome {
    if !auth.allows(c.authority()) {
        return Outcome::Refused { op: c.op(), authority: c.authority() };
    }
    match c {
        Command::WindowSetTitle(t) => { fx.title = Some(t.clone()); fx.dirty_window = true; }
        Command::ClipboardWrite(t) => { fx.clipboard = Some(t.clone()); fx.dirty_window = true; }
        Command::LogWrite(l) => fx.log.push(l.clone()),
        Command::StorageWrite { key, contents } => { fx.storage.insert(key.clone(), contents.clone()); }
        Command::StoreAppend { id, entry } => {
            fx.journal.push((*id, entry.clone()));
            fx.pending.push((now + STORE_LATENCY_MS, *id));
        }
        Command::TimerWakeAt(at) => fx.wake = Some(*at),
        Command::TimerCancel => fx.wake = None,
        Command::WindowClose => { fx.close = true; fx.dirty_window = true; }
    }
    Outcome::Done(c.op())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ops_match_declaration() {
        // the Lean declaration, as `rt.ops` prints it
        let lean = [("window.set_title", "ui.window"), ("clipboard.write", "ui.clipboard"), ("log.write", "log.write"),
                    ("storage.write", "storage.write"), ("store.append", "storage.write"), ("timer.wake_at", "timer"),
                    ("timer.cancel", "timer"), ("window.close", "ui.window")];
        assert_eq!(OPS, &lean);
    }

    #[test]
    fn default_deny_and_grant() {
        let mut fx = Effects::default();
        let c = Command::ClipboardWrite("x".into());
        assert_eq!(execute(&c, &Authority::none(), &mut fx, 0),
                   Outcome::Refused { op: "clipboard.write", authority: "ui.clipboard" });
        assert!(fx.clipboard.is_none());
        assert_eq!(execute(&c, &Authority::none().grant("ui.clipboard"), &mut fx, 0), Outcome::Done("clipboard.write"));
        assert_eq!(fx.clipboard.as_deref(), Some("x"));
        assert_eq!(Outcome::Refused { op: "clipboard.write", authority: "ui.clipboard" }.to_string(),
                   "refused:runtime.host-egui:clipboard.write authority ui.clipboard not granted");
    }
}
