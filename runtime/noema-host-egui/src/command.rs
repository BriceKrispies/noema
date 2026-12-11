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
];

pub const RUNTIME_ID: &str = "runtime.host-egui";

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Command {
    WindowSetTitle(String),
    ClipboardWrite(String),
    LogWrite(String),
    StorageWrite { key: String, contents: String },
}

impl Command {
    pub fn op(&self) -> &'static str {
        match self {
            Command::WindowSetTitle(_) => "window.set_title",
            Command::ClipboardWrite(_) => "clipboard.write",
            Command::LogWrite(_) => "log.write",
            Command::StorageWrite { .. } => "storage.write",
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
    /// effects the window still has to apply (`title`, `clipboard`)
    pub dirty_window: bool,
}

/// Execute one command: only if its authority is granted.
pub fn execute(c: &Command, auth: &Authority, fx: &mut Effects) -> Outcome {
    if !auth.allows(c.authority()) {
        return Outcome::Refused { op: c.op(), authority: c.authority() };
    }
    match c {
        Command::WindowSetTitle(t) => { fx.title = Some(t.clone()); fx.dirty_window = true; }
        Command::ClipboardWrite(t) => { fx.clipboard = Some(t.clone()); fx.dirty_window = true; }
        Command::LogWrite(l) => fx.log.push(l.clone()),
        Command::StorageWrite { key, contents } => { fx.storage.insert(key.clone(), contents.clone()); }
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
                    ("storage.write", "storage.write")];
        assert_eq!(OPS, &lean);
    }

    #[test]
    fn default_deny_and_grant() {
        let mut fx = Effects::default();
        let c = Command::ClipboardWrite("x".into());
        assert_eq!(execute(&c, &Authority::none(), &mut fx),
                   Outcome::Refused { op: "clipboard.write", authority: "ui.clipboard" });
        assert!(fx.clipboard.is_none());
        assert_eq!(execute(&c, &Authority::none().grant("ui.clipboard"), &mut fx), Outcome::Done("clipboard.write"));
        assert_eq!(fx.clipboard.as_deref(), Some("x"));
        assert_eq!(Outcome::Refused { op: "clipboard.write", authority: "ui.clipboard" }.to_string(),
                   "refused:runtime.host-egui:clipboard.write authority ui.clipboard not granted");
    }
}
