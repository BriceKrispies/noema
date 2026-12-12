//! The application loop's state machine: `Host` owns the state of a `Program`, feeds it events, executes the
//! commands it returns under the granted authority, and records every event, command and outcome.
//!
//! Time is an input.  `step` takes the program clock `now` (milliseconds) with every event; nothing the program
//! computes reads a clock.  The host owns the two things that depend on time: the armed wake (`timer.wake_at`,
//! reported as `Event::Tick` by `advance` once `now` reaches it) and the completion of `store.append`
//! (`Event::StoreDone` `STORE_LATENCY_MS` later).
//!
//! `open_url`, `pick_file` and `write_file` are answered as events too, never synchronously: the result (or the
//! refusal) waits in the inbox and `advance` delivers it on the next step, in order.  A result the platform gave
//! (a pick, a write) is recorded in `log`; while `replaying`, the recorded result (`recorded`) is used instead and
//! the platform is not asked: no dialog opens, and a write is compared with the recording, not performed again.

use crate::command::{execute, Authority, Command, Effects, Outcome};
use crate::hostio::{resolve_within, HeadlessIo, HostIo, PickResult, Recorded};
use crate::model::{Event, Frame, ModelError};
use crate::trace::Input;
use std::collections::VecDeque;

/// An application as three pure functions (emitted by Noema).
pub trait Program {
    type State: Clone;
    /// whether the program takes input: `false` for a view-only application (`init` and `view` only), which the
    /// host draws every frame and delivers no event to
    const INPUT: bool = true;
    fn init() -> Self::State;
    /// `w` and `h` are the logical size in points of the area the frame is drawn in
    fn view(state: &Self::State, w: i32, h: i32) -> Result<Frame, ModelError>;
    fn step(state: Self::State, now: u64, event: Event) -> (Self::State, Vec<Command>);
}

pub struct Host<P: Program> {
    pub state: P::State,
    pub authority: Authority,
    pub effects: Effects,
    /// the event/command/outcome sequence, one line each: `E @<now> <event>`, `C <command>`, `O <outcome>`
    pub transcript: Vec<String>,
    /// the platform's part of `open_url`, `pick_file` and `write_file`
    pub io: Box<dyn HostIo>,
    /// answers to platform operations, delivered by `advance` on the next step
    inbox: VecDeque<Event>,
    /// the platform results of this run, to go into the trace (`take_log`)
    log: Vec<Input>,
    /// replaying: use `recorded`, never `io`
    pub replaying: bool,
    recorded: VecDeque<Recorded>,
}

impl<P: Program> Host<P> {
    pub fn new(authority: Authority) -> Self {
        Host {
            state: P::init(), authority, effects: Effects::default(), transcript: Vec::new(), io: Box::new(HeadlessIo::default()),
            inbox: VecDeque::new(), log: Vec::new(), replaying: false, recorded: VecDeque::new(),
        }
    }

    /// Replace the platform (a window's, or a test double).
    pub fn with_io(mut self, io: Box<dyn HostIo>) -> Self { self.io = io; self }

    /// A platform result from a trace, to be used by the operation that asks for it while `replaying`.
    pub fn feed_recorded(&mut self, r: Recorded) { self.recorded.push_back(r); }

    /// The platform results since the last call, as trace inputs.
    pub fn take_log(&mut self) -> Vec<Input> { std::mem::take(&mut self.log) }

    /// Recorded results a replay has not used (empty for a faithful replay).
    pub fn unused_recorded(&self) -> usize { self.recorded.len() }

    fn answer(&mut self, e: Event) { self.inbox.push_back(e); }

    fn perform(&mut self, req: Command) {
        match req {
            // fire and forget: a platform failure is not reported (a replay could not reproduce it)
            Command::OpenUrl(url) => { if !self.replaying { let _ = self.io.open_url(&url); } }
            Command::PickFile { id, title } => {
                let result = if self.replaying {
                    match self.recorded.pop_front() {
                        Some(Recorded::Pick { id: rid, result }) if rid == id => result,
                        _ => { self.answer(Event::HostRefused(id, "pick_file.replay-mismatch".into())); return; }
                    }
                } else {
                    let r = self.io.pick_file(&title);
                    self.log.push(Input::Host(Recorded::Pick { id, result: r.clone() }));
                    r
                };
                self.answer(match result {
                    PickResult::Picked(p) => Event::FilePicked(id, p),
                    PickResult::Cancelled => Event::FilePickCancelled(id),
                    PickResult::NoBackend => Event::HostRefused(id, "pick_file.no-dialog-backend".into()),
                });
            }
            Command::WriteFile { id, path, contents } => {
                let result = if self.replaying {
                    match self.recorded.pop_front() {
                        Some(Recorded::Write { id: rid, path: rp, contents: rc, result }) if rid == id && rp == path && rc == contents => result,
                        _ => { self.answer(Event::HostRefused(id, "write_file.replay-mismatch".into())); return; }
                    }
                } else {
                    let r = match resolve_within(&path, self.authority.scopes("app.write_file")) {
                        Ok(real) => self.io.write_file(&real, &contents).map_err(|_| "io-error".to_string()),
                        Err(reason) => Err(reason.to_string()),
                    };
                    self.log.push(Input::Host(Recorded::Write { id, path, contents, result: r.clone() }));
                    r
                };
                self.answer(match result {
                    Ok(()) => Event::FileWritten(id),
                    Err(reason) => Event::HostRefused(id, format!("write_file.{reason}")),
                });
            }
            _ => {}
        }
    }

    pub fn dispatch(&mut self, now: u64, ev: Event) {
        if !P::INPUT { return; }
        self.transcript.push(format!("E @{now} {ev}"));
        let (next, cmds) = P::step(self.state.clone(), now, ev);
        self.state = next;
        for c in cmds {
            self.transcript.push(format!("C {c}"));
            let out = execute(&c, &self.authority, &mut self.effects, now);
            self.transcript.push(format!("O {out}"));
            if let Some(reason) = out.refusal() { self.answer(Event::HostRefused(c.request_id(), reason)); }
            if matches!(out, Outcome::Done(_)) {
                for req in std::mem::take(&mut self.effects.requests) { self.perform(req); }
            }
        }
    }

    /// Report what has come due at `now`: the armed wake first, then answers to platform operations, then completed store appends in (due, id) order.
    pub fn advance(&mut self, now: u64) {
        if let Some(at) = self.effects.wake {
            if at <= now {
                self.effects.wake = None;
                self.dispatch(now, Event::Tick);
            }
        }
        // answers to platform operations: the ones waiting now, in order (what they cause waits for the next step)
        for e in std::mem::take(&mut self.inbox) { self.dispatch(now, e); }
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

    /// The frame of the current state, checked: a frame the runtime cannot draw faithfully is refused.
    pub fn view(&self, w: f32, h: f32) -> Result<Frame, ModelError> {
        let v = P::view(&self.state, w.round() as i32, h.round() as i32)?;
        v.validate()?;
        Ok(v)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hostio::{HostIo, ScriptedIo};
    use std::path::{Path, PathBuf};
    use std::sync::{Arc, Mutex};

    /// A program that logs every event and answers `TextChanged` with the commands its text names:
    /// `open#URL`, `pick#ID#TITLE`, `write#ID#PATH#CONTENTS`, several separated by `|`.
    struct Echo;
    impl Program for Echo {
        type State = Vec<String>;
        fn init() -> Vec<String> { Vec::new() }
        fn view(_: &Vec<String>, _: i32, _: i32) -> Result<Frame, ModelError> { unreachable!("host tests draw nothing") }
        fn step(mut s: Vec<String>, _now: u64, e: Event) -> (Vec<String>, Vec<Command>) {
            let mut cmds = Vec::new();
            if let Event::TextChanged(_, t) = &e {
                for c in t.split('|') {
                    let p: Vec<&str> = c.splitn(4, '#').collect();
                    match p[0] {
                        "open" => cmds.push(Command::OpenUrl(c[5..].to_string())),
                        "pick" => cmds.push(Command::PickFile { id: p[1].parse().unwrap(), title: p[2].to_string() }),
                        "write" => cmds.push(Command::WriteFile { id: p[1].parse().unwrap(), path: p[2].to_string(), contents: p[3].to_string() }),
                        _ => {}
                    }
                }
            }
            s.push(e.to_string());
            (s, cmds)
        }
    }

    fn say(h: &mut Host<Echo>, now: u64, t: &str) { h.dispatch(now, Event::TextChanged(0, t.into())); }
    fn answers(h: &Host<Echo>) -> Vec<String> { h.state.iter().filter(|e| !e.starts_with("text ")).cloned().collect() }

    fn scratch(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("noema-host-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }
    fn p(d: &Path, rel: &str) -> String { format!("{}/{rel}", d.to_string_lossy().replace('\\', "/")) }

    #[test]
    fn all_three_are_refused_without_a_grant_and_answered_on_the_next_step() {
        let dir = scratch("deny");
        let mut h = Host::<Echo>::new(Authority::none()).with_io(Box::new(ScriptedIo::new([PickResult::Picked("x".into())])));
        say(&mut h, 10, &format!("open#https://example.org/|pick#1#t|write#2#{}#data", p(&dir, "a.txt")));
        // nothing is answered in the same step
        assert_eq!(answers(&h), Vec::<String>::new());
        h.advance(20);
        assert_eq!(answers(&h), vec![
            "host_refused 0 open_url.authority-not-granted",
            "host_refused 1 pick_file.authority-not-granted",
            "host_refused 2 write_file.authority-not-granted"]);
        assert!(h.transcript.iter().any(|l| l == "O refused:runtime.host-egui:write_file authority app.write_file not granted"));
        assert!(!dir.join("a.txt").exists());
        assert_eq!(h.unused_recorded(), 0);
        assert!(h.take_log().is_empty(), "a refused operation asks the platform nothing");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn open_url_is_performed_under_a_grant_with_no_success_event() {
        let opened = Arc::new(Mutex::new(Vec::new()));
        struct Rec(Arc<Mutex<Vec<String>>>);
        impl HostIo for Rec {
            fn open_url(&mut self, u: &str) -> Result<(), String> { self.0.lock().unwrap().push(u.into()); Ok(()) }
            fn pick_file(&mut self, _: &str) -> PickResult { PickResult::NoBackend }
        }
        let mut h = Host::<Echo>::new(Authority::none().grant("app.open_url")).with_io(Box::new(Rec(opened.clone())));
        say(&mut h, 1, "open#https://example.org/a|open#http://example.org/b|open#javascript:alert(1)");
        h.advance(2);
        assert_eq!(*opened.lock().unwrap(), vec!["https://example.org/a".to_string()]);
        assert_eq!(answers(&h), vec!["host_refused 0 open_url.scheme-not-allowed", "host_refused 0 open_url.scheme-not-allowed"]);
        // a grant that names `http` allows it
        let mut h = Host::<Echo>::new(Authority::none().grant_in("app.open_url", "http")).with_io(Box::new(Rec(opened.clone())));
        say(&mut h, 1, "open#http://example.org/b");
        h.advance(2);
        assert_eq!(opened.lock().unwrap().len(), 2);
        assert_eq!(answers(&h), Vec::<String>::new());
    }

    #[test]
    fn pick_file_answers_picked_cancelled_and_no_backend_in_order() {
        let io = ScriptedIo::new([PickResult::Picked("dir/f.txt".into()), PickResult::Cancelled, PickResult::NoBackend]);
        let mut h = Host::<Echo>::new(Authority::none().grant("app.pick_file")).with_io(Box::new(io));
        say(&mut h, 1, "pick#1#*.txt|pick#2#*.png|pick#3#any");
        assert_eq!(answers(&h), Vec::<String>::new());
        h.advance(2);
        assert_eq!(answers(&h), vec!["file_picked 1 dir/f.txt", "file_pick_cancelled 2", "host_refused 3 pick_file.no-dialog-backend"]);
        assert_eq!(h.take_log().len(), 3, "each pick's result is recorded");
    }

    #[test]
    fn write_file_is_confined_to_the_granted_directories() {
        let root = scratch("write");
        let granted = root.join("granted");
        std::fs::create_dir_all(&granted).unwrap();
        let auth = Authority::none().grant_in("app.write_file", &granted.to_string_lossy());
        let mut h = Host::<Echo>::new(auth);
        let outside = p(&root, "outside.txt");
        say(&mut h, 1, &format!("write#1#{}#in|write#2#{}#out|write#3#{}/../outside.txt#dots|write#4#{}#new",
            p(&granted, "ok.txt"), outside, p(&granted, "x"), p(&granted, "sub/new.txt")));
        h.advance(2);
        assert_eq!(answers(&h), vec![
            "file_written 1", "host_refused 2 write_file.path-outside-grant", "host_refused 3 write_file.path-outside-grant", "file_written 4"]);
        assert_eq!(std::fs::read_to_string(granted.join("ok.txt")).unwrap(), "in");
        assert_eq!(std::fs::read_to_string(granted.join("sub/new.txt")).unwrap(), "new");
        assert!(!root.join("outside.txt").exists());
        let _ = std::fs::remove_dir_all(&root);
    }

    /// A platform that fails the test if it is asked anything.
    struct Forbidden;
    impl HostIo for Forbidden {
        fn open_url(&mut self, _: &str) -> Result<(), String> { panic!("replay opened a URL") }
        fn pick_file(&mut self, _: &str) -> PickResult { panic!("replay opened a dialog") }
        fn write_file(&mut self, _: &Path, _: &str) -> Result<(), String> { panic!("replay wrote a file") }
    }

    fn run(h: &mut Host<Echo>, script: &str) { say(h, 5, script); h.advance(25); say(h, 30, "x"); h.advance(45); }

    #[test]
    fn replay_feeds_the_recorded_results_and_performs_nothing() {
        let root = scratch("replay");
        let granted = root.join("granted");
        std::fs::create_dir_all(&granted).unwrap();
        let auth = || Authority::none().grant("app.open_url").grant("app.pick_file").grant_in("app.write_file", &granted.to_string_lossy());
        let script = format!("open#https://example.org/|pick#1#t|write#2#{}#data|write#3#{}#no", p(&granted, "a.txt"), p(&root, "b.txt"));
        let mut live = Host::<Echo>::new(auth()).with_io(Box::new(ScriptedIo::new([PickResult::Picked("picked.txt".into())])));
        run(&mut live, &script);
        let log = live.take_log();
        assert_eq!(log.len(), 2, "the pick and the one write that reached the platform; the write outside the grant never did");
        assert!(granted.join("a.txt").exists());
        std::fs::remove_file(granted.join("a.txt")).unwrap();

        let mut replay = Host::<Echo>::new(auth()).with_io(Box::new(Forbidden));
        replay.replaying = true;
        for i in &log { if let Input::Host(r) = i { replay.feed_recorded(r.clone()); } }
        run(&mut replay, &script);
        assert_eq!(replay.transcript, live.transcript);
        assert_eq!(replay.state, live.state);
        assert_eq!(replay.unused_recorded(), 0);
        assert!(!granted.join("a.txt").exists(), "the write was checked against the recording, not performed again");

        // a write that differs from the recording is refused as a mismatch
        let mut bad = Host::<Echo>::new(auth()).with_io(Box::new(Forbidden));
        bad.replaying = true;
        for i in &log { if let Input::Host(r) = i { bad.feed_recorded(r.clone()); } }
        run(&mut bad, &script.replace("#data", "#different"));
        assert!(answers(&bad).iter().any(|a| a == "host_refused 2 write_file.replay-mismatch"), "{:?}", answers(&bad));
        let _ = std::fs::remove_dir_all(&root);
    }
}
