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
    ("open_url", "app.open_url"),
    ("pick_file", "app.pick_file"),
    ("write_file", "app.write_file"),
    ("surface.alloc", "ui.surface"),
    ("surface.patch", "ui.surface"),
    ("surface.fill", "ui.surface"),
    ("surface.free", "ui.surface"),
];

/// The side of a surface tile in pixels: each tile is one texture of the window, uploaded only where it changed.
pub const TILE: u32 = 256;
/// The most pixels one surface may hold (a 8192 x 8192 image).
pub const SURFACE_MAX_PIXELS: u64 = 1 << 26;

/// One surface (WG-6874, docs/design/app-runtime.md 6.1): its pixels and, per tile, the rectangle `(x0, y0, x1, y1)`
/// (end exclusive) changed since the window last uploaded that tile.
#[derive(Clone, Debug, Default)]
pub struct Surf {
    pub w: u32,
    pub h: u32,
    pub px: Vec<u32>,
    pub dirty: Vec<Option<(u32, u32, u32, u32)>>,
    /// raised by every allocation: the window drops its textures of an older one
    pub gen: u64,
}

impl Surf {
    pub fn tiles_x(&self) -> u32 { self.w.div_ceil(TILE) }
    pub fn tiles_y(&self) -> u32 { self.h.div_ceil(TILE) }
    /// Mark the rectangle changed in every tile it touches.
    pub fn mark(&mut self, x: u32, y: u32, w: u32, h: u32) {
        if w == 0 || h == 0 { return; }
        let tx = self.tiles_x();
        for ty in y / TILE..=(y + h - 1) / TILE {
            for txi in x / TILE..=(x + w - 1) / TILE {
                let (bx, by) = (txi * TILE, ty * TILE);
                let r = (x.max(bx) - bx, y.max(by) - by, (x + w).min(bx + TILE) - bx, (y + h).min(by + TILE) - by);
                let d = &mut self.dirty[(ty * tx + txi) as usize];
                *d = Some(match *d { None => r, Some(o) => (o.0.min(r.0), o.1.min(r.1), o.2.max(r.2), o.3.max(r.3)) });
            }
        }
    }
}

/// The surfaces of a run, shared by the executor (which writes them) and the window (which uploads what changed).
#[derive(Debug, Default)]
pub struct SurfaceStore {
    pub map: BTreeMap<u32, Surf>,
    pub gen: u64,
    /// surface writes so far (alloc, patch, fill): the frame log's canvas revision of a frame that shows surfaces
    pub writes: u64,
}

pub type Surfaces = std::rc::Rc<std::cell::RefCell<SurfaceStore>>;

/// FNV-1a over the pixels: what a transcript line shows of a patch instead of its pixels.
pub fn pixels_hash(px: &[u32]) -> u64 {
    px.iter().fold(0xcbf29ce484222325u64, |h, p| p.to_le_bytes().iter().fold(h, |h, b| (h ^ *b as u64).wrapping_mul(0x100000001b3)))
}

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
    /// ask the platform to open `url`; no success event, only `Event::HostRefused` when refused.  Only `https:` URLs
    /// are allowed unless the grant of `app.open_url` names other schemes (`Authority::grant_in`).
    OpenUrl(String),
    /// ask the user for a file (`title` is a filter / title text); the host answers on the next step with
    /// `Event::FilePicked(id, path)`, `Event::FilePickCancelled(id)` or `Event::HostRefused(id, reason)`
    PickFile { id: u64, title: String },
    /// write `contents` to `path`, which must lie in a directory the grant of `app.write_file` names; the host
    /// answers with `Event::FileWritten(id)` or `Event::HostRefused(id, reason)`
    WriteFile { id: u64, path: String, contents: String },
    /// create or replace surface `id` of `w` x `h` pixels, every pixel `fill`
    SurfaceAlloc { id: u32, w: u32, h: u32, fill: u32 },
    /// replace a rectangle of surface `id` with `w * h` pixels, row major
    SurfacePatch { id: u32, x: u32, y: u32, w: u32, h: u32, pixels: std::sync::Arc<Vec<u32>> },
    /// fill a rectangle of surface `id`
    SurfaceFill { id: u32, x: u32, y: u32, w: u32, h: u32, color: u32 },
    /// drop surface `id`
    SurfaceFree(u32),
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
            Command::OpenUrl(_) => "open_url",
            Command::PickFile { .. } => "pick_file",
            Command::WriteFile { .. } => "write_file",
            Command::SurfaceAlloc { .. } => "surface.alloc",
            Command::SurfacePatch { .. } => "surface.patch",
            Command::SurfaceFill { .. } => "surface.fill",
            Command::SurfaceFree(_) => "surface.free",
        }
    }
    /// the request id the host's answer carries (`0` for an operation with no id)
    pub fn request_id(&self) -> u64 {
        match self {
            Command::PickFile { id, .. } | Command::WriteFile { id, .. } => *id,
            Command::SurfaceAlloc { id, .. } | Command::SurfacePatch { id, .. } | Command::SurfaceFill { id, .. } | Command::SurfaceFree(id) => *id as u64,
            _ => 0,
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
            Command::OpenUrl(u) => write!(f, "{} {}", self.op(), u.escape_default()),
            Command::PickFile { id, title } => write!(f, "{} {} {}", self.op(), id, title.escape_default()),
            Command::WriteFile { id, path, contents } => {
                write!(f, "{} {} {} {}", self.op(), id, path.escape_default(), contents.escape_default())
            }
            Command::SurfaceAlloc { id, w, h, fill } => write!(f, "{} {id} {w} {h} {fill:08x}", self.op()),
            Command::SurfacePatch { id, x, y, w, h, pixels } => write!(f, "{} {id} {x} {y} {w} {h} #{:016x}", self.op(), pixels_hash(pixels)),
            Command::SurfaceFill { id, x, y, w, h, color } => write!(f, "{} {id} {x} {y} {w} {h} {color:08x}", self.op()),
            Command::SurfaceFree(id) => write!(f, "{} {id}", self.op()),
        }
    }
}

/// Granted authorities.  Default: none.
#[derive(Clone, Debug, Default)]
pub struct Authority {
    granted: BTreeSet<String>,
    /// per authority, what its grant is limited to: the directories of `app.write_file`, the extra URL schemes of
    /// `app.open_url`
    scopes: BTreeMap<String, Vec<String>>,
}

impl Authority {
    pub fn none() -> Authority { Authority::default() }
    pub fn grant(mut self, a: &str) -> Authority { self.granted.insert(a.to_string()); self }
    /// Grant `a` and add `scope` to what the grant covers: a directory for `app.write_file` (a write is confined to
    /// the granted directories), a URL scheme for `app.open_url` (besides `https`).
    pub fn grant_in(mut self, a: &str, scope: &str) -> Authority {
        self.granted.insert(a.to_string());
        self.scopes.entry(a.to_string()).or_default().push(scope.to_string());
        self
    }
    pub fn allows(&self, a: &str) -> bool { self.granted.contains(a) }
    /// The grants as sorted text tokens: `authority` or `authority=scope` (one per scope).  A trace records them.
    pub fn tokens(&self) -> Vec<String> {
        let mut out = Vec::new();
        for a in &self.granted {
            let sc = self.scopes(a);
            if sc.is_empty() { out.push(a.clone()); } else { for d in sc { out.push(format!("{a}={d}")); } }
        }
        out.sort();
        out
    }
    /// The authority a token list (`tokens`) names; nothing else is granted.
    pub fn from_tokens(tokens: &[String]) -> Authority {
        tokens.iter().fold(Authority::none(), |a, t| match t.split_once('=') { Some((n, d)) => a.grant_in(n, d), None => a.grant(t) })
    }
    pub fn scopes(&self, a: &str) -> &[String] { self.scopes.get(a).map(Vec::as_slice).unwrap_or(&[]) }
    /// Is `url` allowed by `app.open_url`?  Its scheme must be `https` or one the grant names, and it holds no
    /// whitespace or control character.
    pub fn url_allowed(&self, url: &str) -> bool {
        if url.chars().any(|c| c.is_whitespace() || c.is_control()) { return false; }
        let Some((scheme, rest)) = url.split_once(':') else { return false };
        let scheme = scheme.to_ascii_lowercase();
        !rest.is_empty()
            && (scheme == "https" || self.scopes("app.open_url").iter().any(|s| s.trim_end_matches(':').eq_ignore_ascii_case(&scheme)))
    }
    /// Is `path`, read lexically, inside a directory `app.write_file` names?  A `..` component is refused, and so is
    /// a path whose absoluteness differs from the directory's.  The filesystem is not read here; the host also
    /// resolves symbolic links before it writes (`hostio::resolve_within`).
    pub fn path_allowed(&self, path: &str) -> bool {
        use std::path::{Component, Path};
        let p = Path::new(path);
        if path.is_empty() || p.components().any(|c| matches!(c, Component::ParentDir)) { return false; }
        let clean = |q: &Path| -> std::path::PathBuf { q.components().filter(|c| !matches!(c, Component::CurDir)).collect() };
        let p = clean(p);
        self.scopes("app.write_file").iter().any(|d| {
            let d = clean(Path::new(d));
            !d.as_os_str().is_empty() && p != d && p.starts_with(&d)
        })
    }
    pub fn granted(&self) -> impl Iterator<Item = &String> { self.granted.iter() }
}

/// The authority a replay runs under.  A trace records the grants it ran under (`recorded`).  With none named on the
/// command line (`cli` is `None`) the recorded grants are used; if the command line names grants they must be the
/// recorded ones, and any difference is refused by name, never replayed under other authority.  A trace with no
/// record of its grants is replayed under `cli` (or `default`).
pub fn replay_authority(recorded: Option<&[String]>, cli: Option<&Authority>, default: &Authority) -> Result<Authority, String> {
    match (recorded, cli) {
        (Some(r), None) => Ok(Authority::from_tokens(r)),
        (Some(r), Some(c)) => {
            let mut want = r.to_vec();
            want.sort();
            if c.tokens() == want { Ok(c.clone()) } else {
                Err(format!("refused:grants-differ: the trace ran under [{}], the command line grants [{}]", want.join(" "), c.tokens().join(" ")))
            }
        }
        (None, Some(c)) => Ok(c.clone()),
        (None, None) => Ok(default.clone()),
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Outcome {
    Done(&'static str),
    Refused { op: &'static str, authority: &'static str },
    /// the authority is granted but the request is outside what the grant covers
    Denied { op: &'static str, reason: &'static str },
}

impl Outcome {
    /// The reason code of the `Event::HostRefused` a refusal gives the application: `<op>.<reason>`.
    pub fn refusal(&self) -> Option<String> {
        match self {
            Outcome::Done(_) => None,
            Outcome::Refused { op, .. } => Some(format!("{op}.authority-not-granted")),
            Outcome::Denied { op, reason } => Some(format!("{op}.{reason}")),
        }
    }
}

impl fmt::Display for Outcome {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Outcome::Done(op) => write!(f, "ok {op}"),
            // the same text `TrustedRuntime.authorize` gives in Lean
            Outcome::Refused { op, authority } => write!(f, "refused:{RUNTIME_ID}:{op} authority {authority} not granted"),
            Outcome::Denied { op, reason } => write!(f, "refused:{RUNTIME_ID}:{op} {reason}"),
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
    /// requests the host still has to perform (`open_url`, `pick_file`, `write_file`), in order
    pub requests: Vec<Command>,
    /// the surfaces the surface commands write (shared with the window, which uploads their changed tiles)
    pub surfaces: Surfaces,
}

/// Execute one command at program time `now` (ms): only if its authority is granted.
pub fn execute(c: &Command, auth: &Authority, fx: &mut Effects, now: u64) -> Outcome {
    if !auth.allows(c.authority()) {
        return Outcome::Refused { op: c.op(), authority: c.authority() };
    }
    match c {
        Command::OpenUrl(u) if !auth.url_allowed(u) => return Outcome::Denied { op: c.op(), reason: "scheme-not-allowed" },
        Command::WriteFile { path, .. } if !auth.path_allowed(path) => {
            return Outcome::Denied { op: c.op(), reason: "path-outside-grant" }
        }
        _ => {}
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
        Command::OpenUrl(_) | Command::PickFile { .. } | Command::WriteFile { .. } => fx.requests.push(c.clone()),
        Command::SurfaceAlloc { .. } | Command::SurfacePatch { .. } | Command::SurfaceFill { .. } | Command::SurfaceFree(_) => {
            if let Err(reason) = surface(c, &mut fx.surfaces.borrow_mut()) { return Outcome::Denied { op: c.op(), reason }; }
        }
    }
    Outcome::Done(c.op())
}

/// Run one surface command on the store, or the reason it is refused (nothing changes then).
fn surface(c: &Command, st: &mut SurfaceStore) -> Result<(), &'static str> {
    let inside = |s: &Surf, x: u32, y: u32, w: u32, h: u32| (x as u64) + (w as u64) <= s.w as u64 && (y as u64) + (h as u64) <= s.h as u64;
    match c {
        Command::SurfaceAlloc { id, w, h, fill } => {
            if *w == 0 || *h == 0 { return Err("zero-size"); }
            if (*w as u64) * (*h as u64) > SURFACE_MAX_PIXELS { return Err("too-large"); }
            st.gen += 1;
            let mut s = Surf { w: *w, h: *h, px: vec![*fill; (*w as usize) * (*h as usize)], dirty: Vec::new(), gen: st.gen };
            s.dirty = vec![None; (s.tiles_x() * s.tiles_y()) as usize];
            s.mark(0, 0, *w, *h);
            st.map.insert(*id, s);
        }
        Command::SurfacePatch { id, x, y, w, h, pixels } => {
            let s = st.map.get_mut(id).ok_or("unknown-id")?;
            if !inside(s, *x, *y, *w, *h) { return Err("outside"); }
            if pixels.len() as u64 != (*w as u64) * (*h as u64) { return Err("pixel-count"); }
            let sw = s.w as usize;
            for row in 0..*h as usize {
                let o = (*y as usize + row) * sw + *x as usize;
                s.px[o..o + *w as usize].copy_from_slice(&pixels[row * *w as usize..(row + 1) * *w as usize]);
            }
            s.mark(*x, *y, *w, *h);
        }
        Command::SurfaceFill { id, x, y, w, h, color } => {
            let s = st.map.get_mut(id).ok_or("unknown-id")?;
            if !inside(s, *x, *y, *w, *h) { return Err("outside"); }
            let sw = s.w as usize;
            for row in 0..*h as usize {
                let o = (*y as usize + row) * sw + *x as usize;
                s.px[o..o + *w as usize].fill(*color);
            }
            s.mark(*x, *y, *w, *h);
        }
        Command::SurfaceFree(id) => { st.map.remove(id).ok_or("unknown-id")?; }
        _ => return Ok(()),
    }
    st.writes += 1;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ops_match_declaration() {
        // the Lean declaration, as `rt.ops` prints it
        let lean = [("window.set_title", "ui.window"), ("clipboard.write", "ui.clipboard"), ("log.write", "log.write"),
                    ("storage.write", "storage.write"), ("store.append", "storage.write"), ("timer.wake_at", "timer"),
                    ("timer.cancel", "timer"), ("window.close", "ui.window"), ("open_url", "app.open_url"),
                    ("pick_file", "app.pick_file"), ("write_file", "app.write_file"), ("surface.alloc", "ui.surface"),
                    ("surface.patch", "ui.surface"), ("surface.fill", "ui.surface"), ("surface.free", "ui.surface")];
        assert_eq!(OPS, &lean);
    }

    #[test]
    fn surfaces_patch_fill_and_refuse() {
        let auth = Authority::none().grant("ui.surface");
        let mut fx = Effects::default();
        let run = |c: Command, fx: &mut Effects| execute(&c, &auth, fx, 0);
        assert_eq!(run(Command::SurfaceAlloc { id: 1, w: 300, h: 2, fill: 7 }, &mut fx), Outcome::Done("surface.alloc"));
        {
            let st = fx.surfaces.borrow();
            let s = &st.map[&1];
            assert_eq!((s.tiles_x(), s.tiles_y(), s.px.len()), (2, 1, 600));
            assert_eq!(s.dirty, vec![Some((0, 0, 256, 2)), Some((0, 0, 44, 2))]);
        }
        fx.surfaces.borrow_mut().map.get_mut(&1).unwrap().dirty = vec![None, None];
        let px = std::sync::Arc::new(vec![1, 2, 3, 4]);
        assert_eq!(run(Command::SurfacePatch { id: 1, x: 255, y: 0, w: 2, h: 2, pixels: px }, &mut fx), Outcome::Done("surface.patch"));
        {
            let st = fx.surfaces.borrow();
            let s = &st.map[&1];
            assert_eq!((s.px[255], s.px[256], s.px[555], s.px[556]), (1, 2, 3, 4));
            assert_eq!(s.dirty, vec![Some((255, 0, 256, 2)), Some((0, 0, 1, 2))]);
        }
        assert_eq!(run(Command::SurfaceFill { id: 1, x: 299, y: 1, w: 1, h: 1, color: 9 }, &mut fx), Outcome::Done("surface.fill"));
        assert_eq!(fx.surfaces.borrow().map[&1].px[599], 9);
        let bad = |c: Command, fx: &mut Effects| run(c, fx).refusal().unwrap();
        assert_eq!(bad(Command::SurfaceFill { id: 1, x: 299, y: 1, w: 2, h: 1, color: 0 }, &mut fx), "surface.fill.outside");
        assert_eq!(bad(Command::SurfacePatch { id: 1, x: 0, y: 0, w: 2, h: 1, pixels: std::sync::Arc::new(vec![0]) }, &mut fx), "surface.patch.pixel-count");
        assert_eq!(bad(Command::SurfacePatch { id: 2, x: 0, y: 0, w: 0, h: 0, pixels: std::sync::Arc::new(vec![]) }, &mut fx), "surface.patch.unknown-id");
        assert_eq!(bad(Command::SurfaceAlloc { id: 2, w: 0, h: 1, fill: 0 }, &mut fx), "surface.alloc.zero-size");
        assert_eq!(run(Command::SurfaceFree(1), &mut fx), Outcome::Done("surface.free"));
        assert!(fx.surfaces.borrow().map.is_empty());
        assert_eq!(execute(&Command::SurfaceFree(1), &Authority::none(), &mut fx, 0).refusal().unwrap(), "surface.free.authority-not-granted");
        let line = format!("{}", Command::SurfacePatch { id: 1, x: 0, y: 0, w: 1, h: 1, pixels: std::sync::Arc::new(vec![0]) });
        assert!(line.starts_with("surface.patch 1 0 0 1 1 #"), "{line}");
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

    fn all_three() -> [Command; 3] {
        [Command::OpenUrl("https://example.org/".into()),
         Command::PickFile { id: 1, title: "*.txt".into() },
         Command::WriteFile { id: 2, path: "files/a.txt".into(), contents: "x".into() }]
    }

    #[test]
    fn app_operations_default_deny() {
        for c in all_three() {
            let mut fx = Effects::default();
            let o = execute(&c, &Authority::none(), &mut fx, 0);
            assert!(matches!(o, Outcome::Refused { .. }), "{}", c.op());
            assert_eq!(o.refusal().unwrap(), format!("{}.authority-not-granted", c.op()));
            assert!(fx.requests.is_empty());
        }
    }

    #[test]
    fn app_operations_run_under_grant() {
        let auth = Authority::none().grant("app.open_url").grant("app.pick_file").grant_in("app.write_file", "files");
        for c in all_three() {
            let mut fx = Effects::default();
            assert_eq!(execute(&c, &auth, &mut fx, 0), Outcome::Done(c.op()));
            assert_eq!(fx.requests, vec![c.clone()]);
        }
    }

    #[test]
    fn open_url_allows_only_https_unless_granted() {
        let auth = Authority::none().grant("app.open_url");
        for (u, ok) in [("https://a.b/c", true), ("HTTPS://a.b", true), ("http://a.b", false), ("file:///etc/passwd", false),
                        ("javascript:alert(1)", false), ("a.b", false), ("https://a b", false), ("https:", false)] {
            assert_eq!(auth.url_allowed(u), ok, "{u}");
        }
        let more = Authority::none().grant_in("app.open_url", "http");
        assert!(more.url_allowed("http://a.b") && more.url_allowed("https://a.b") && !more.url_allowed("file:///x"));
        let mut fx = Effects::default();
        assert_eq!(execute(&Command::OpenUrl("http://a.b".into()), &auth, &mut fx, 0).refusal().unwrap(), "open_url.scheme-not-allowed");
    }

    #[test]
    fn write_file_is_confined_to_the_granted_directories() {
        let auth = Authority::none().grant_in("app.write_file", "files").grant_in("app.write_file", "./other/dir");
        for (p, ok) in [("files/a.txt", true), ("./files/sub/a.txt", true), ("other/dir/x", true), ("files", false), ("files/../secret", false),
                        ("../files/a", false), ("elsewhere/a.txt", false), ("filesx/a.txt", false), ("/files/a.txt", false), ("", false)] {
            assert_eq!(auth.path_allowed(p), ok, "{p}");
        }
        let mut fx = Effects::default();
        let c = Command::WriteFile { id: 5, path: "files/../secret".into(), contents: "x".into() };
        let o = execute(&c, &auth, &mut fx, 0);
        assert_eq!(o.refusal().unwrap(), "write_file.path-outside-grant");
        assert!(fx.requests.is_empty());
        // granted without a directory: nothing is writable
        assert!(!Authority::none().grant("app.write_file").path_allowed("files/a.txt"));
    }

    #[test]
    fn tokens_round_trip_and_replay_refuses_other_grants() {
        let a = Authority::none().grant("timer").grant("app.open_url").grant_in("app.write_file", "d").grant_in("app.write_file", "e");
        assert_eq!(a.tokens(), vec!["app.open_url", "app.write_file=d", "app.write_file=e", "timer"]);
        assert_eq!(Authority::from_tokens(&a.tokens()).tokens(), a.tokens());
        let rec = a.tokens();
        let default = Authority::none().grant("timer");
        // no grants named: the recorded ones
        assert_eq!(replay_authority(Some(&rec), None, &default).unwrap().tokens(), rec);
        // the same grants named: accepted
        assert!(replay_authority(Some(&rec), Some(&a), &default).is_ok());
        // different grants named (fewer, more, another scope): refused by name
        for other in [Authority::none().grant("timer"), a.clone().grant("app.pick_file"), Authority::none().grant("timer").grant("app.open_url").grant_in("app.write_file", "x")] {
            let e = replay_authority(Some(&rec), Some(&other), &default).unwrap_err();
            assert!(e.starts_with("refused:grants-differ:"), "{e}");
        }
        // no record: the command line's, else the default
        assert_eq!(replay_authority(None, None, &default).unwrap().tokens(), default.tokens());
    }
}
