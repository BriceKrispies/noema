//! Telemetry of the exporter (WG-6711): spans, attributes, counters and gauges in the JSON Lines schema of
//! docs/telemetry.md (version 1), so one profile merges them with the Lean tools' traces of the same run.
//!
//! `--telemetry=PATH` turns it on (`--telemetry-run=ID` sets the run id of the header); both are taken out of the
//! arguments before the command reads them. Times are nanoseconds since the start of recording; `epoch_ns` in the
//! header is the wall clock at t = 0. A sampler thread writes the process gauges (working set, private bytes, CPU) and
//! flushes the file every PERIOD, so a process killed at its wall or memory limit keeps its trace up to then.
use std::fs::File;
use std::io::Write;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

// Requested bytes and calls through Rust's allocator. Never allocate, lock or
// format output from inside these callbacks. Foreign C heaps are separate.
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::AtomicU64;
struct Meter;
#[global_allocator]
static METER: Meter = Meter;
static BYTES: AtomicU64 = AtomicU64::new(0);
static CALLS: AtomicU64 = AtomicU64::new(0);

fn record_size(n: usize) {
    if ON.load(Ordering::Relaxed) {
        BYTES.fetch_add(n as u64, Ordering::Relaxed);
        CALLS.fetch_add(1, Ordering::Relaxed);
    }
}

// SAFETY: forward every operation to System with the original layout and pointer.
unsafe impl GlobalAlloc for Meter {
    unsafe fn alloc(&self, l: Layout) -> *mut u8 {
        record_size(l.size());
        unsafe { System.alloc(l) }
    }
    unsafe fn alloc_zeroed(&self, l: Layout) -> *mut u8 {
        record_size(l.size());
        unsafe { System.alloc_zeroed(l) }
    }
    unsafe fn realloc(&self, p: *mut u8, l: Layout, n: usize) -> *mut u8 {
        record_size(n);
        unsafe { System.realloc(p, l, n) }
    }
    unsafe fn dealloc(&self, p: *mut u8, l: Layout) {
        unsafe { System.dealloc(p, l) }
    }
}

const PERIOD: Duration = Duration::from_millis(100);

struct Tel {
    file: File,
    buf: String,
    t0: Instant,
    next: u64,
    sample_at: u128,
    stack: Vec<u64>,
}

static TEL: Mutex<Option<Tel>> = Mutex::new(None);
/// Read first by every call: off, nothing else is done (no lock).
static ON: AtomicBool = AtomicBool::new(false);

fn esc(s: &str) -> String {
    let mut o = String::with_capacity(s.len() + 2);
    o.push('"');
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

#[cfg(windows)]
mod sys {
    #[repr(C)]
    #[derive(Default)]
    pub struct Pmc {
        pub cb: u32,
        pub page_fault_count: u32,
        pub peak_working_set_size: usize,
        pub working_set_size: usize,
        pub quota_peak_paged_pool_usage: usize,
        pub quota_paged_pool_usage: usize,
        pub quota_peak_non_paged_pool_usage: usize,
        pub quota_non_paged_pool_usage: usize,
        pub pagefile_usage: usize,
        pub peak_pagefile_usage: usize,
        pub private_usage: usize,
    }
    #[repr(C)]
    #[derive(Default, Clone, Copy)]
    pub struct FileTime {
        pub lo: u32,
        pub hi: u32,
    }
    #[link(name = "kernel32")]
    extern "system" {
        pub fn GetCurrentProcess() -> isize;
        pub fn K32GetProcessMemoryInfo(p: isize, c: *mut Pmc, cb: u32) -> i32;
        pub fn GetProcessTimes(
            p: isize,
            c: *mut FileTime,
            e: *mut FileTime,
            k: *mut FileTime,
            u: *mut FileTime,
        ) -> i32;
    }
    /// (working set, private bytes, peak working set, peak private bytes, CPU ns)
    pub fn figures() -> (u64, u64, u64, u64, u64) {
        unsafe {
            let mut m = Pmc {
                cb: std::mem::size_of::<Pmc>() as u32,
                ..Default::default()
            };
            let p = GetCurrentProcess();
            K32GetProcessMemoryInfo(p, &mut m, m.cb);
            let (mut c, mut e, mut k, mut u) = (
                FileTime::default(),
                FileTime::default(),
                FileTime::default(),
                FileTime::default(),
            );
            GetProcessTimes(p, &mut c, &mut e, &mut k, &mut u);
            let ns = |f: FileTime| (((f.hi as u64) << 32) | f.lo as u64) * 100;
            (
                m.working_set_size as u64,
                m.private_usage as u64,
                m.peak_working_set_size as u64,
                m.peak_pagefile_usage as u64,
                ns(k) + ns(u),
            )
        }
    }
}
#[cfg(not(windows))]
mod sys {
    pub fn figures() -> (u64, u64, u64, u64, u64) {
        (0, 0, 0, 0, 0)
    }
}

impl Tel {
    fn t(&self) -> u128 {
        self.t0.elapsed().as_nanos()
    }
    fn gauges(&mut self, peaks: bool) {
        let (ws, pv, pws, ppv, cpu) = sys::figures();
        let t = self.t();
        self.buf.push_str(&format!(
            "{{\"k\":\"g\",\"n\":\"proc.ws_bytes\",\"v\":{ws},\"t\":{t}}}\n"
        ));
        self.buf.push_str(&format!(
            "{{\"k\":\"g\",\"n\":\"proc.private_bytes\",\"v\":{pv},\"t\":{t}}}\n"
        ));
        self.buf.push_str(&format!(
            "{{\"k\":\"g\",\"n\":\"proc.cpu_ns\",\"v\":{cpu},\"t\":{t}}}\n"
        ));
        for (name, total) in [("alloc.requested_bytes", &BYTES), ("alloc.calls", &CALLS)] {
            let v = total.load(Ordering::Relaxed);
            self.buf.push_str(&format!(
                "{{\"k\":\"g\",\"n\":\"{name}\",\"v\":{v},\"t\":{t}}}\n"
            ));
        }
        if peaks {
            self.buf.push_str(&format!(
                "{{\"k\":\"g\",\"n\":\"proc.peak_ws_bytes\",\"v\":{pws},\"t\":{t}}}\n"
            ));
            self.buf.push_str(&format!(
                "{{\"k\":\"g\",\"n\":\"proc.peak_private_bytes\",\"v\":{ppv},\"t\":{t}}}\n"
            ));
        }
    }
    fn flush(&mut self) {
        if !self.buf.is_empty() {
            let _ = self.file.write_all(self.buf.as_bytes());
            let _ = self.file.flush();
            self.buf.clear();
        }
    }
}

/// Takes the switches out of the arguments and starts recording when asked. Exits with status 2 when the file
/// cannot be created (as the Lean tools do).
/// WG-6760: a process of a run in the run journal joins the run through NOEMA_RUN_DIR (exported by the run's top-level
/// process): its trace is the next free `NN-nsyn-export.jsonl` of that folder, reserved with an exclusive create. Off when
/// NOEMA_JOURNAL=off (a sandboxed process), and without a run folder nothing is recorded unless given a path.
fn journal_file(run: &mut Option<String>) -> Option<String> {
    if std::env::var("NOEMA_JOURNAL")
        .map(|v| v == "off")
        .unwrap_or(false)
    {
        return None;
    }
    let dir = std::path::PathBuf::from(
        std::env::var("NOEMA_RUN_DIR")
            .ok()
            .filter(|d| !d.is_empty())?,
    );
    if !dir.is_dir() {
        return None;
    }
    let mut top = 0u32;
    for e in std::fs::read_dir(&dir).ok()?.flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        if name.ends_with(".jsonl") {
            if let Some(n) = name.split('-').next().and_then(|d| d.parse::<u32>().ok()) {
                top = top.max(n);
            }
        }
    }
    for i in 1..=64u32 {
        let p = dir.join(format!("{:02}-nsyn-export.jsonl", top + i));
        if std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&p)
            .is_ok()
        {
            if run.is_none() {
                *run = dir.file_name().map(|n| n.to_string_lossy().into_owned());
            }
            // the start line of this process in the run's peaks.log (its stop line is not written: the owner reads the trace)
            let name = p
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default();
            if let Ok(mut log) = std::fs::OpenOptions::new()
                .create(true)
                .append(true)
                .open(dir.join("peaks.log"))
            {
                use std::io::Write;
                let _ = writeln!(log, "{{\"file\":\"{name}\",\"clean\":false}}");
            }
            return Some(p.to_string_lossy().into_owned());
        }
    }
    None
}

pub fn init(args: Vec<String>) -> Vec<String> {
    let mut path: Option<String> = None;
    let mut run: Option<String> = None;
    let mut rest = Vec::new();
    for a in args {
        if let Some(p) = a.strip_prefix("--telemetry=") {
            path = Some(p.to_string());
        } else if let Some(r) = a.strip_prefix("--telemetry-run=") {
            run = Some(r.to_string());
        } else {
            rest.push(a);
        }
    }
    let target = path.or_else(|| journal_file(&mut run));
    if let Some(p) = target {
        let mut file = File::create(&p).unwrap_or_else(|e| {
            eprintln!("nsyn-export: --telemetry: cannot write {p}: {e}");
            std::process::exit(2)
        });
        let epoch = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let runf = run
            .map(|r| format!(",\"run\":{}", esc(&r)))
            .unwrap_or_default();
        let _ = writeln!(
            file,
            "{{\"schema\":\"noema-telemetry\",\"version\":1,\"unit\":\"ns\",\"clock\":\"Instant\",\"pid\":{},\"epoch_ns\":{epoch},\"process\":\"nsyn-export\"{runf}}}",
            std::process::id()
        );
        let mut t = Tel {
            file,
            buf: String::new(),
            t0: Instant::now(),
            next: 1,
            sample_at: if std::env::var("NOEMA_SAMPLE_MS").as_deref() == Ok("0") {
                u128::MAX
            } else {
                0
            },
            stack: Vec::new(),
        };
        t.gauges(false);
        t.flush();
        *TEL.lock().unwrap() = Some(t);
        ON.store(true, Ordering::Release);
        std::thread::spawn(|| loop {
            std::thread::sleep(PERIOD);
            if let Some(t) = TEL.lock().unwrap().as_mut() {
                t.gauges(false);
                t.flush();
            } else {
                return;
            }
        });
    }
    rest
}

/// Ends recording: the last gauges with the peaks, then the file is flushed and closed.
pub fn finish() {
    ON.store(false, Ordering::Release);
    if let Some(mut t) = TEL.lock().unwrap().take() {
        while let Some(id) = t.stack.pop() {
            let tt = t.t();
            t.buf.push_str(&format!(
                "{{\"k\":\"e\",\"id\":{id},\"t\":{tt},\"tid\":1}}\n"
            ));
        }
        t.gauges(true);
        t.flush();
    }
}

pub fn begin(name: &str) -> u64 {
    if !ON.load(Ordering::Relaxed) {
        return 0;
    }
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return 0 };
    if t.t() >= t.sample_at {
        let at = t.t();
        t.sample_at = at + 500_000_000;
        // Cooperative samples are biased to boundaries. Do not add to CPU samples.
        let trace = std::backtrace::Backtrace::force_capture().to_string();
        let frames: Vec<_> = trace
            .lines()
            .filter_map(|line| {
                let (index, label) = line.trim().split_once(": ")?;
                index.parse::<u32>().ok()?;
                Some(esc(label))
            })
            .take(16)
            .collect();
        if !frames.is_empty() {
            t.buf.push_str(&format!(
                "{{\"k\":\"stack\",\"n\":\"boundary\",\"tid\":1,\"t\":{at},\"frames\":[{}]}}\n",
                frames.join(",")
            ));
        }
    }
    let id = t.next;
    t.next += 1;
    let p = t.stack.last().copied().unwrap_or(0);
    t.stack.push(id);
    let tt = t.t();
    t.buf.push_str(&format!(
        "{{\"k\":\"b\",\"id\":{id},\"p\":{p},\"n\":{},\"t\":{tt},\"tid\":1}}\n",
        esc(name)
    ));
    id
}

pub fn end(id: u64) {
    if id == 0 || !ON.load(Ordering::Relaxed) {
        return;
    }
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return };
    if let Some(i) = t.stack.iter().rposition(|&x| x == id) {
        t.stack.remove(i);
    }
    let tt = t.t();
    t.buf.push_str(&format!(
        "{{\"k\":\"e\",\"id\":{id},\"t\":{tt},\"tid\":1}}\n"
    ));
}

/// A reader is independent of the parser's foreground span stack. Record
/// actual start and end on its lane, without holding the mutex across IO.
pub fn reader<T>(tid: usize, path: &str, f: impl FnOnce() -> T) -> T {
    if !ON.load(Ordering::Relaxed) {
        return f();
    }
    let id = {
        let mut g = TEL.lock().unwrap();
        let t = g.as_mut().unwrap();
        let id = t.next;
        t.next += 1;
        let at = t.t();
        t.buf.push_str(&format!(
            "{{\"k\":\"b\",\"id\":{id},\"p\":0,\"n\":\"nsyn.read\",\"t\":{at},\"tid\":{tid}}}\n\
             {{\"k\":\"a\",\"id\":{id},\"n\":\"path\",\"s\":{},\"tid\":{tid}}}\n",
            esc(path)
        ));
        id
    };
    let result = f();
    if let Some(t) = TEL.lock().unwrap().as_mut() {
        let at = t.t();
        t.buf.push_str(&format!(
            "{{\"k\":\"e\",\"id\":{id},\"t\":{at},\"tid\":{tid}}}\n"
        ));
    }
    result
}

/// A stage: a span with the memory gauges at its begin and end.
pub fn stage<T>(name: &str, f: impl FnOnce() -> T) -> T {
    if !ON.load(Ordering::Relaxed) {
        return f();
    }
    let id = begin(name);
    if let Some(t) = TEL.lock().unwrap().as_mut() {
        t.gauges(false);
    }
    let r = f();
    if let Some(t) = TEL.lock().unwrap().as_mut() {
        t.gauges(false);
    }
    end(id);
    r
}

pub fn attr_str(key: &str, v: &str) {
    if !ON.load(Ordering::Relaxed) {
        return;
    }
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return };
    if let Some(&id) = t.stack.last() {
        t.buf.push_str(&format!(
            "{{\"k\":\"a\",\"id\":{id},\"n\":{},\"s\":{},\"tid\":1}}\n",
            esc(key),
            esc(v)
        ));
    }
}

pub fn attr_num(key: &str, v: u64) {
    if !ON.load(Ordering::Relaxed) {
        return;
    }
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return };
    if let Some(&id) = t.stack.last() {
        t.buf.push_str(&format!(
            "{{\"k\":\"a\",\"id\":{id},\"n\":{},\"v\":{v},\"tid\":1}}\n",
            esc(key)
        ));
    }
}

pub fn count(name: &str, v: u64) {
    if !ON.load(Ordering::Relaxed) {
        return;
    }
    let mut g = TEL.lock().unwrap();
    let Some(t) = g.as_mut() else { return };
    let tt = t.t();
    t.buf.push_str(&format!(
        "{{\"k\":\"c\",\"n\":{},\"v\":{v},\"t\":{tt},\"tid\":1}}\n",
        esc(name)
    ));
}

/// A span without the memory gauges (a piece of a file's work).
pub fn stage_quiet<T>(name: &str, f: impl FnOnce() -> T) -> T {
    let id = begin(name);
    let r = f();
    end(id);
    r
}
