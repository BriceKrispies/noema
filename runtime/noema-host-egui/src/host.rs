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
    /// the `std.ui.lazy` hits and misses of the last `view` (WG-6874), for telemetry
    fn lazy_stats() -> (u64, u64) { (0, 0) }
}

/// A failure of the program's code, caught where the host called it (WG-6874, `docs/design/app-runtime.md` 7.3): the
/// definition that failed and the message.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fault { pub def: String, pub message: String }

impl Fault {
    /// The fault a panic payload stands for: the emitted `__nm_fail` unwinds with `(definition, message)`; any other
    /// panic of the program's code (a `&str` or `String` message, or something else) is a fault of definition `?`.
    pub fn of_payload(p: &(dyn std::any::Any + Send)) -> Fault {
        if let Some((d, m)) = p.downcast_ref::<(&'static str, String)>() { return Fault { def: d.to_string(), message: m.clone() }; }
        let message = if let Some(m) = p.downcast_ref::<&'static str>() { m.to_string() }
            else if let Some(m) = p.downcast_ref::<String>() { m.clone() } else { "panic".to_string() };
        Fault { def: "?".into(), message }
    }
}

/// Install, once per process, a panic hook that prints nothing for the program's own failures (the host reports
/// them) and leaves every other panic to the previous hook.
pub fn install_fault_hook() {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| {
        let prev = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |i| {
            if i.payload().downcast_ref::<(&'static str, String)>().is_none() { prev(i) }
        }));
    });
}

/// Call the program's code `f`, containing a failure: its result, or the fault.
pub fn contained<T>(f: impl FnOnce() -> T) -> Result<T, Fault> {
    std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)).map_err(|p| Fault::of_payload(&*p))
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
    /// whether `Started` has been delivered (once per run, before anything else)
    started: bool,
    /// the recorded entropy a replay delivers as `Started` (`feed_started`)
    replay_entropy: Option<u64>,
    /// where a live run's entropy comes from (the operating system; a test may fix it)
    pub entropy: fn() -> u64,
    /// time spent in the program this frame (`telemetry`; taken by the loop at the end of each frame)
    pub prof: crate::telemetry::Prof,
    /// counts the steps that ran: the state changes only in `dispatch`, which bumps it, so a frame computed at a
    /// revision and size is the frame of the current state for as long as both are unchanged
    revision: u64,
    /// the last checked frame with the revision and (rounded) size it was computed for
    view_cache: Option<(u64, i32, i32, std::rc::Rc<Frame>)>,
    /// the revision and size of the last view that faulted, so a fault is reported once, not every frame
    view_fault: Option<(u64, i32, i32)>,
    /// faults of this run, in order, as `(phase, definition, message)` (phase 0 a step, 1 a view)
    pub faults: Vec<(u8, Fault)>,
    /// the last step handled a `Fault` event: a fault now (its step's or the view after it) is not reported again
    in_fault: bool,
    /// a frame with two nodes at one address is refused (a test host, the default); a shipped build (the window) sets it
    /// false and draws such a frame without those addresses (WG-6968, owner decision Q6 d)
    pub address_strict: bool,
}

/// 64 bits from the operating system: the keys of a fresh `RandomState`, which std seeds from the system's random
/// source.  The one place the host reads randomness.
pub fn os_entropy() -> u64 {
    use std::hash::{BuildHasher, Hasher};
    std::collections::hash_map::RandomState::new().build_hasher().finish()
}

impl<P: Program> Host<P> {
    /// A host for the program's initial state.  A failure of `init` cannot be contained (there is no state to keep):
    /// the process prints the outcome line and exits 10 (`try_new` returns it instead).
    pub fn new(authority: Authority) -> Self {
        match Self::try_new(authority) {
            Ok(h) => h,
            Err(f) => {
                use std::io::Write;
                let mut o = std::io::stdout();
                let _ = write!(o, "\n{{\"outcome\":\"failed\",\"def\":{},\"message\":{}}}\n", crate::telemetry::esc(&f.def), crate::telemetry::esc(&f.message));
                let _ = o.flush();
                crate::telemetry::event("app.fault", vec![("phase", "init".into()), ("def", f.def.clone()), ("message", f.message.clone())]);
                crate::telemetry::finish();
                std::process::exit(10)
            }
        }
    }

    /// A host for the program's initial state, or the fault of `init`.
    pub fn try_new(authority: Authority) -> Result<Self, Fault> {
        install_fault_hook();
        let state = contained(P::init)?;
        Ok(Host {
            state, authority, effects: Effects::default(), transcript: Vec::new(), io: Box::new(HeadlessIo::default()),
            inbox: VecDeque::new(), log: Vec::new(), replaying: false, recorded: VecDeque::new(),
            started: false, replay_entropy: None, entropy: os_entropy, prof: Default::default(), revision: 0, view_cache: None,
            view_fault: None, faults: Vec::new(), in_fault: false, address_strict: true,
        })
    }

    /// Record a fault: the transcript line (steps only: a view's fault is a function of the state and the size, not
    /// an event), telemetry, the run's list, and the `Fault` event queued for the next advance, unless the fault came
    /// while the program handled a `Fault` (a failing handler cannot loop).
    fn fault(&mut self, phase: u8, f: Fault, event: &str) {
        let what = if phase == 0 { "step" } else { "view" };
        if phase == 0 { self.transcript.push(format!("X {what} {} {}", f.def, f.message.escape_default())); }
        crate::telemetry::event("app.fault", vec![("phase", what.into()), ("def", f.def.clone()), ("message", f.message.clone()), ("event", event.to_string())]);
        if !self.in_fault {
            self.answer(Event::Fault { phase, job: 0, def: f.def.clone(), message: f.message.clone() });
        }
        self.faults.push((phase, f));
    }

    /// The entropy a replay delivers as `Started` (the trace's first input).
    pub fn feed_started(&mut self, entropy: u64) { self.replay_entropy = Some(entropy); }

    /// Whether `Started` has been delivered.
    pub fn started(&self) -> bool { self.started }

    /// Deliver `Started` if it has not been: the first event of every run, exactly once.  A live run draws the
    /// entropy (`entropy`) and logs it as the trace's input; a replay delivers the recorded value and never draws.
    pub fn ensure_started(&mut self, now: u64) {
        if self.started || !P::INPUT { return; }
        let e = if self.replaying {
            self.replay_entropy.take().expect("refused:replay.no-started: a replay starts from the trace's `started` input")
        } else {
            let e = (self.entropy)();
            self.log.push(Input::Started(e));
            e
        };
        self.started = true;
        self.dispatch(now, Event::Started(e));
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
        if !self.started { self.ensure_started(now); }
        self.transcript.push(format!("E @{now} {ev}"));
        let t = crate::telemetry::Stopwatch::start();
        let text = ev.to_string();
        self.in_fault = matches!(ev, Event::Fault { .. });
        // a step is all or nothing: a fault keeps the committed state and runs none of the step's commands
        let r = contained(|| P::step(self.state.clone(), now, ev));
        self.prof.step_ns += t.ns();
        self.prof.steps += 1;
        let cmds = match r {
            Ok((next, cmds)) => { self.state = next; self.revision += 1; cmds }
            Err(f) => { self.fault(0, f, &text); return; }
        };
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
        self.ensure_started(now);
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
        let v = contained(|| P::view(&self.state, w.round() as i32, h.round() as i32))
            .map_err(|f| ModelError::Fault { def: f.def, message: f.message })??;
        v.validate()?;
        v.check_addresses(self.address_strict)?;
        Ok(v)
    }

    /// The checked frame of the current state, from the cache when no step has run and the size is unchanged since it
    /// was computed (`view` is a pure function of state and size, and every step bumps the revision), else computed
    /// and cached.  Its time and count go to `prof` only when it is computed.  An error is not cached.
    pub fn view_timed(&mut self, w: f32, h: f32) -> Result<std::rc::Rc<Frame>, ModelError> {
        let (wi, hi) = (w.round() as i32, h.round() as i32);
        if let Some((r, cw, ch, f)) = &self.view_cache {
            if *r == self.revision && *cw == wi && *ch == hi { return Ok(f.clone()); }
        }
        let t = crate::telemetry::Stopwatch::start();
        let r = contained(|| P::view(&self.state, wi, hi));
        self.prof.view_ns += t.ns();
        self.prof.views += 1;
        let (hits, misses) = P::lazy_stats();
        self.prof.lazy_hits += hits;
        self.prof.lazy_misses += misses;
        let v = match r {
            Ok(v) => v?,
            Err(f) => {
                // a view that faults keeps the last frame drawn; the fault is reported once per state and size
                if self.view_fault != Some((self.revision, wi, hi)) {
                    self.view_fault = Some((self.revision, wi, hi));
                    self.fault(1, f.clone(), "");
                }
                return match &self.view_cache {
                    Some((_, _, _, last)) => Ok(last.clone()),
                    None => Err(ModelError::Fault { def: f.def, message: f.message }),
                };
            }
        };
        let t1 = crate::telemetry::Stopwatch::start();
        v.validate()?;
        v.check_addresses(self.address_strict)?;
        self.prof.validate_ns += t1.ns();
        let v = std::rc::Rc::new(v);
        self.view_cache = Some((self.revision, wi, hi, v.clone()));
        Ok(v)
    }

    /// The size of every structure the host keeps that grows with use (`telemetry`): the transcript, the effects'
    /// log, storage, store journal and pending completions, and the platform queues.
    pub fn sizes(&self) -> crate::telemetry::Sizes {
        let fx = &self.effects;
        vec![
            ("host_transcript_lines", self.transcript.len() as u64),
            ("host_transcript_bytes", self.transcript.iter().map(|l| l.len() as u64).sum()),
            ("fx_log_entries", fx.log.len() as u64),
            ("fx_log_bytes", fx.log.iter().map(|l| l.len() as u64).sum()),
            ("fx_storage_keys", fx.storage.len() as u64),
            ("fx_storage_bytes", fx.storage.iter().map(|(k, v)| (k.len() + v.len()) as u64).sum()),
            ("fx_journal_entries", fx.journal.len() as u64),
            ("fx_journal_bytes", fx.journal.iter().map(|(_, e)| e.len() as u64).sum()),
            ("fx_pending", fx.pending.len() as u64),
            ("fx_requests", fx.requests.len() as u64),
            ("host_inbox", self.inbox.len() as u64),
            ("host_platform_log", self.log.len() as u64),
            ("host_recorded", self.recorded.len() as u64),
        ]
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
    fn answers(h: &Host<Echo>) -> Vec<String> {
        h.state.iter().filter(|e| !e.starts_with("text ") && !e.starts_with("started ")).cloned().collect()
    }
    /// the platform results of the log, without the run's entropy
    fn platform(log: Vec<Input>) -> Vec<Input> { log.into_iter().filter(|i| !matches!(i, Input::Started(_))).collect() }
    fn feed(h: &mut Host<Echo>, log: &[Input]) {
        for i in log {
            match i { Input::Host(r) => h.feed_recorded(r.clone()), Input::Started(e) => h.feed_started(*e), _ => {} }
        }
    }

    fn scratch(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("noema-host-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }
    fn p(d: &Path, rel: &str) -> String { format!("{}/{rel}", d.to_string_lossy().replace('\\', "/")) }

    /// A program that counts clicks, asks for the log on each, and fails (as the emitted `__nm_fail` does) on a click
    /// of id 13, after asking for a command; its view fails when the count is 2.
    struct Faulty;
    impl Program for Faulty {
        type State = u32;
        fn init() -> u32 { 0 }
        fn view(s: &u32, _: i32, _: i32) -> Result<Frame, ModelError> {
            if *s == 2 { std::panic::panic_any::<(&'static str, String)>(("app.view", "view of two".into())) }
            Ok(Frame { style: crate::ui::tests::style(), background: crate::model::Color { r: 0, g: 0, b: 0, a: 255 }, nodes: Vec::new(), title: format!("n{s}"), bindings: Vec::new() })
        }
        fn step(s: u32, _now: u64, e: Event) -> (u32, Vec<Command>) {
            let cmds = vec![Command::LogWrite(format!("click at {s}"))];
            if let Event::Click(13, _) = e { std::panic::panic_any::<(&'static str, String)>(("app.step", "unreachable".into())) }
            if let Event::Fault { message, .. } = &e { if message == "loop" { std::panic::panic_any::<(&'static str, String)>(("app.on_fault", "again".into())) } }
            (if matches!(e, Event::Click(..)) { s + 1 } else { s }, cmds)
        }
    }

    #[test]
    fn a_failing_step_is_contained_and_the_app_keeps_running() {
        let mut h = Host::<Faulty>::new(Authority::none().grant("log.write"));
        h.dispatch(1, Event::Click(1, crate::model::ClickInfo::default()));
        assert_eq!(h.state, 1);
        // `Started` and the click each asked for a log line
        let ran = |h: &Host<Faulty>| h.transcript.iter().filter(|l| l.starts_with("C ")).count();
        let before = ran(&h);
        h.dispatch(2, Event::Click(13, crate::model::ClickInfo::default()));
        // the state is the committed one and none of the failing step's commands ran
        assert_eq!(h.state, 1);
        assert_eq!(ran(&h), before);
        assert_eq!(h.transcript.last().map(String::as_str), Some("X step app.step unreachable"));
        assert_eq!(h.faults, vec![(0, Fault { def: "app.step".into(), message: "unreachable".into() })]);
        // the next event is handled as usual
        h.dispatch(3, Event::Click(1, crate::model::ClickInfo::default()));
        assert_eq!(h.state, 2);
        assert_eq!(ran(&h), before + 1);
        // the program is told on the next advance
        h.advance(4);
        assert!(h.transcript.iter().any(|l| l == "E @4 fault 0 0 app.step unreachable"), "{:?}", h.transcript);
        assert_eq!(h.state, 2);
    }

    #[test]
    fn a_fault_while_handling_a_fault_is_not_reported_again() {
        let mut h = Host::<Faulty>::new(Authority::none().grant("log.write"));
        h.dispatch(1, Event::Click(13, crate::model::ClickInfo::default()));
        h.advance(2);
        assert!(h.transcript.iter().any(|l| l == "E @2 fault 0 0 app.step unreachable"));
        // Faulty fails on a Fault whose message is "loop": recorded, not queued again
        h.dispatch(3, Event::Fault { phase: 0, job: 0, def: "x".into(), message: "loop".into() });
        let before = h.transcript.len();
        h.advance(4);
        assert_eq!(h.transcript.len(), before, "no Fault event follows a failing Fault handler");
        assert_eq!(h.faults.len(), 2);
    }

    #[test]
    fn a_failing_view_keeps_the_last_frame_and_is_reported_once() {
        let mut h = Host::<Faulty>::new(Authority::none().grant("log.write"));
        h.dispatch(1, Event::Click(1, crate::model::ClickInfo::default()));
        assert_eq!(h.view_timed(100.0, 100.0).unwrap().title, "n1");
        h.dispatch(2, Event::Click(1, crate::model::ClickInfo::default()));
        assert_eq!(h.view_timed(100.0, 100.0).unwrap().title, "n1");
        assert_eq!(h.view_timed(100.0, 100.0).unwrap().title, "n1");
        assert_eq!(h.faults.len(), 1);
        assert!(!h.transcript.iter().any(|l| l.starts_with("X ")), "a view fault is not an event of the transcript");
        h.dispatch(3, Event::Click(1, crate::model::ClickInfo::default()));
        assert_eq!(h.view_timed(100.0, 100.0).unwrap().title, "n3");
        // with no earlier frame the fault is the view's error
        let mut h2 = Host::<Faulty>::new(Authority::none());
        h2.state = 2;
        assert!(matches!(h2.view_timed(10.0, 10.0), Err(ModelError::Fault { .. })));
    }

    #[test]
    fn a_failing_init_is_returned_by_try_new() {
        struct BadInit;
        impl Program for BadInit {
            type State = ();
            fn init() { std::panic::panic_any::<(&'static str, String)>(("app.init", "hole".into())) }
            fn view(_: &(), _: i32, _: i32) -> Result<Frame, ModelError> { unreachable!() }
            fn step(_: (), _: u64, _: Event) -> ((), Vec<Command>) { ((), Vec::new()) }
        }
        assert_eq!(Host::<BadInit>::try_new(Authority::none()).err(), Some(Fault { def: "app.init".into(), message: "hole".into() }));
        assert_eq!(contained(|| -> u8 { panic!("plain") }).err().map(|f| f.def), Some("?".to_string()));
    }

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
        assert!(platform(h.take_log()).is_empty(), "a refused operation asks the platform nothing");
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
        assert_eq!(platform(h.take_log()).len(), 3, "each pick's result is recorded");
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
        assert_eq!(platform(log.clone()).len(), 2, "the pick and the one write that reached the platform; the write outside the grant never did");
        assert!(matches!(log.first(), Some(Input::Started(_))), "the run's entropy is its first input");
        assert!(granted.join("a.txt").exists());
        std::fs::remove_file(granted.join("a.txt")).unwrap();

        let mut replay = Host::<Echo>::new(auth()).with_io(Box::new(Forbidden));
        replay.replaying = true;
        feed(&mut replay, &log);
        run(&mut replay, &script);
        assert_eq!(replay.transcript, live.transcript);
        assert_eq!(replay.state, live.state);
        assert_eq!(replay.unused_recorded(), 0);
        assert!(!granted.join("a.txt").exists(), "the write was checked against the recording, not performed again");

        // a write that differs from the recording is refused as a mismatch
        let mut bad = Host::<Echo>::new(auth()).with_io(Box::new(Forbidden));
        bad.replaying = true;
        feed(&mut bad, &log);
        run(&mut bad, &script.replace("#data", "#different"));
        assert!(answers(&bad).iter().any(|a| a == "host_refused 2 write_file.replay-mismatch"), "{:?}", answers(&bad));
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn started_is_delivered_exactly_once_before_any_other_event_and_the_first_frame() {
        let mut h = Host::<Echo>::new(Authority::none());
        h.entropy = || 0xDEAD_BEEF_0123_4567;
        // the first frame: `advance` runs before the frame is drawn, and starts the run
        h.advance(0);
        assert_eq!(h.state, vec!["started 16045690981116495207".to_string()]);
        say(&mut h, 5, "x");
        h.advance(10);
        say(&mut h, 20, "y");
        assert_eq!(h.state.iter().filter(|e| e.starts_with("started ")).count(), 1);
        assert_eq!(h.transcript.first().map(String::as_str), Some("E @0 started 16045690981116495207"));
        assert_eq!(h.take_log(), vec![Input::Started(0xDEAD_BEEF_0123_4567)]);
        // an event reported before any frame still comes after `Started`
        let mut h = Host::<Echo>::new(Authority::none());
        h.entropy = || 7;
        say(&mut h, 1, "z");
        assert_eq!(h.state, vec!["started 7".to_string(), "text 0 z".to_string()]);
    }

    #[test]
    fn replay_refuses_a_trace_whose_first_input_is_not_started() {
        use crate::headless::Session;
        let mut s = Session::<Echo>::new(Authority::none());
        let e = s.replay(&vec![vec![Input::Move(1.0, 1.0)], vec![Input::Started(3)]]).unwrap_err();
        assert!(e.starts_with("refused:replay.no-started"), "{e}");
        assert!(s.host.transcript.is_empty(), "no event was delivered");
        assert!(Session::<Echo>::new(Authority::none()).replay(&vec![]).is_err(), "an empty trace has no `started` either");
    }
}
