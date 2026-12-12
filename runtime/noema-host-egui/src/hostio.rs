//! What the host does outside the process for `open_url`, `pick_file` and `write_file`, and the record of it.
//!
//! The host asks a `HostIo` for the platform's part: opening a URL, a file dialog, a file write.  Every answer that a
//! replay could not reproduce (a pick's result, a write's result) is recorded as a `Recorded` and travels in the
//! input trace; replaying feeds the recorded result back and never calls the `HostIo`: no dialog opens and a write is
//! checked against the recording instead of performed again.

use std::collections::VecDeque;
use std::path::{Component, Path, PathBuf};

/// The result of a file dialog.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PickResult {
    Picked(String),
    Cancelled,
    /// the host has no file dialog (answered as `HostRefused(id, "pick_file.no-dialog-backend")`)
    NoBackend,
}

/// A result the host got from the platform, as the trace keeps it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Recorded {
    Pick { id: u64, result: PickResult },
    /// `result` is the reason code of a failure (`path-outside-grant`, `io-error`)
    Write { id: u64, path: String, contents: String, result: Result<(), String> },
}

/// The platform side of the three operations.
pub trait HostIo {
    /// Open `url` in the user's browser.  Fire and forget: a failure is not reported to the application.
    fn open_url(&mut self, url: &str) -> Result<(), String>;
    /// Ask the user for a file; `title` is the application's filter / title text.
    fn pick_file(&mut self, title: &str) -> PickResult;
    /// Write `contents` to `path` (already confined to the granted directories by the host).
    fn write_file(&mut self, path: &Path, contents: &str) -> Result<(), String> {
        if let Some(dir) = path.parent() { std::fs::create_dir_all(dir).map_err(|e| e.to_string())?; }
        std::fs::write(path, contents).map_err(|e| e.to_string())
    }
}

/// The host's own platform with no desktop: URLs are remembered (not opened), there is no file dialog.
#[derive(Debug, Default)]
pub struct HeadlessIo { pub opened: Vec<String> }

impl HostIo for HeadlessIo {
    fn open_url(&mut self, url: &str) -> Result<(), String> { self.opened.push(url.to_string()); Ok(()) }
    fn pick_file(&mut self, _title: &str) -> PickResult { PickResult::NoBackend }
}

/// A test double and headless-mode dialog: the results of the next picks are given in advance, in order; with
/// none left a pick is cancelled.  URLs are remembered, not opened.
#[derive(Debug, Default)]
pub struct ScriptedIo { pub picks: VecDeque<PickResult>, pub opened: Vec<String>, pub titles: Vec<String> }

impl ScriptedIo {
    pub fn new(picks: impl IntoIterator<Item = PickResult>) -> Self {
        ScriptedIo { picks: picks.into_iter().collect(), ..Default::default() }
    }
}

impl HostIo for ScriptedIo {
    fn open_url(&mut self, url: &str) -> Result<(), String> { self.opened.push(url.to_string()); Ok(()) }
    fn pick_file(&mut self, title: &str) -> PickResult {
        self.titles.push(title.to_string());
        self.picks.pop_front().unwrap_or(PickResult::Cancelled)
    }
}

/// The desktop: URLs go to the system's opener and a pick opens the operating system's file dialog (`rfd`: the Win32
/// common dialogs, the macOS open panel).  The dialog is modal and runs on the calling thread, the UI thread of the
/// window: the host's time is an input (`step` takes `now`), so a frame loop that waits inside the dialog loses no
/// timing; the answer is delivered as an event on the next step like every other platform result.  On a target with
/// no dialog backend compiled in (Linux; wasm) a pick is the named refusal `pick_file.no-dialog-backend`.  Replay
/// never reaches this type: `Host` feeds the recorded result and does not call the `HostIo`.
#[derive(Debug, Default)]
pub struct NativeIo;

impl HostIo for NativeIo {
    fn open_url(&mut self, url: &str) -> Result<(), String> {
        use std::process::{Command, Stdio};
        // the URL is one argument, never read by a shell
        let mut cmd = if cfg!(windows) {
            let mut c = Command::new("rundll32");
            c.args(["url.dll,FileProtocolHandler", url]);
            c
        } else if cfg!(target_os = "macos") {
            let mut c = Command::new("open");
            c.arg(url);
            c
        } else {
            let mut c = Command::new("xdg-open");
            c.arg(url);
            c
        };
        cmd.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn().map(|_| ()).map_err(|e| e.to_string())
    }
    fn pick_file(&mut self, title: &str) -> PickResult { native_pick(title) }
}

#[cfg(any(windows, target_os = "macos"))]
fn native_pick(title: &str) -> PickResult {
    let mut dialog = rfd::FileDialog::new();
    if !title.is_empty() { dialog = dialog.set_title(title); }
    match dialog.pick_file() {
        Some(p) => PickResult::Picked(p.to_string_lossy().into_owned()),
        None => PickResult::Cancelled,
    }
}

#[cfg(not(any(windows, target_os = "macos")))]
fn native_pick(_title: &str) -> PickResult { PickResult::NoBackend }

/// `path` as the filesystem sees it: absolute, with every symbolic link on the way followed.  The nearest existing
/// ancestor is resolved and the rest (which holds no `..`) appended, so a path that does not exist yet resolves.
fn resolve(path: &str) -> Result<PathBuf, &'static str> {
    let p = Path::new(path);
    if p.components().any(|c| matches!(c, Component::ParentDir)) { return Err("path-outside-grant"); }
    let abs = std::path::absolute(p).map_err(|_| "path-outside-grant")?;
    let mut rest: Vec<std::ffi::OsString> = Vec::new();
    let mut base = abs.as_path();
    let resolved = loop {
        match std::fs::canonicalize(base) {
            Ok(r) => break r,
            Err(_) => match (base.parent(), base.file_name()) {
                (Some(parent), Some(name)) => { rest.push(name.to_os_string()); base = parent; }
                _ => return Err("path-outside-grant"),
            },
        }
    };
    Ok(rest.iter().rev().fold(resolved, |acc, c| acc.join(c)))
}

/// Resolve `path` against the filesystem and confirm it lies in one of `dirs` (a directory need not exist yet,
/// it is resolved the same way).  A path that escapes through a symbolic link, or names a directory itself, is
/// refused.  Returns the resolved path.
pub fn resolve_within(path: &str, dirs: &[String]) -> Result<PathBuf, &'static str> {
    let full = resolve(path)?;
    for d in dirs {
        let Ok(dir) = resolve(d) else { continue };
        if full != dir && full.starts_with(&dir) { return Ok(full); }
    }
    Err("path-outside-grant")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scratch(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("noema-hostio-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&d);
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn resolve_within_confines() {
        let root = scratch("confine");
        let granted = root.join("granted");
        std::fs::create_dir_all(&granted).unwrap();
        let g = granted.to_string_lossy().to_string();
        let dirs = vec![g.clone()];
        assert!(resolve_within(&format!("{g}/a.txt"), &dirs).is_ok());
        assert!(resolve_within(&format!("{g}/new/deeper/a.txt"), &dirs).is_ok());
        assert_eq!(resolve_within(&format!("{g}/../out.txt"), &dirs), Err("path-outside-grant"));
        assert_eq!(resolve_within(&root.join("out.txt").to_string_lossy(), &dirs), Err("path-outside-grant"));
        assert_eq!(resolve_within(&g, &dirs), Err("path-outside-grant"));
        // a directory that does not exist yet still confines: it is resolved like a path
        let missing = vec![format!("{g}/missing")];
        assert!(resolve_within(&format!("{g}/missing/a.txt"), &missing).is_ok());
        assert_eq!(resolve_within(&format!("{g}/a.txt"), &missing), Err("path-outside-grant"));
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn resolve_within_refuses_an_escape_through_a_link() {
        let root = scratch("link");
        let granted = root.join("granted");
        let outside = root.join("outside");
        std::fs::create_dir_all(&granted).unwrap();
        std::fs::create_dir_all(&outside).unwrap();
        let link = granted.join("link");
        #[cfg(unix)]
        let made = std::os::unix::fs::symlink(&outside, &link).is_ok();
        #[cfg(windows)]
        let made = std::os::windows::fs::symlink_dir(&outside, &link).is_ok();
        #[cfg(not(any(unix, windows)))]
        let made = false;
        if made {
            let dirs = vec![granted.to_string_lossy().to_string()];
            assert_eq!(resolve_within(&format!("{}/link/x.txt", granted.display()), &dirs), Err("path-outside-grant"));
            assert_eq!(resolve_within(&format!("{}/link", granted.display()), &dirs), Err("path-outside-grant"));
        } else {
            eprintln!("symbolic links cannot be made here; the link case is skipped");
        }
        let _ = std::fs::remove_dir_all(&root);
    }
}
