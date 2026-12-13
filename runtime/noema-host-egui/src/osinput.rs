//! The OS-level driver (docs/design/input-injection.md section 9): plays a platform trace's pointer and key events
//! through Windows `SendInput` while the window records what the OS delivered at the shim, so a live run through the
//! real OS input stack can be compared with injected replays.  A smoke test, not the test level: it moves the
//! person's real cursor and types into the foreground window.
//!
//! Only in debug builds with the `os-input` feature on Windows (`lib.rs`), and guarded at run time: it refuses unless
//! the person has not touched mouse or keyboard for `IDLE_MS`, refuses traces with logo or Alt chords and Escape, Tab
//! or Delete keys, checks before every event that the app's window is in the foreground, stops at the first input it
//! did not send, and puts the cursor back where it was.
#![allow(unsafe_code)]

use crate::platform::{Button, PEvent, Wheel};
use crate::trace::{Frames, Input};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use windows_sys::Win32::Foundation::{HWND, POINT};
use windows_sys::Win32::Graphics::Gdi::ClientToScreen;
use windows_sys::Win32::System::SystemInformation::GetTickCount;
use windows_sys::Win32::System::Threading::GetCurrentProcessId;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::*;
use windows_sys::Win32::UI::WindowsAndMessaging::*;

/// How long the person must have been idle before the driver starts.
pub const IDLE_MS: u32 = 120_000;

/// Raised by the window once it records (the driver waits for it).
pub static RECORDING: AtomicBool = AtomicBool::new(false);

/// Raised by the driver when it has stopped (the window then closes).
pub static DONE: AtomicBool = AtomicBool::new(false);

/// The virtual-key code of a winit `KeyCode` name, for the keys a smoke trace types.
fn vk(code: &str) -> Option<u16> {
    if let Some(l) = code.strip_prefix("Key") { if l.len() == 1 { return Some(l.as_bytes()[0] as u16); } }
    if let Some(d) = code.strip_prefix("Digit") { if d.len() == 1 { return Some(d.as_bytes()[0] as u16); } }
    Some(match code {
        "ShiftLeft" => VK_LSHIFT, "ShiftRight" => VK_RSHIFT, "ControlLeft" => VK_LCONTROL, "ControlRight" => VK_RCONTROL,
        "Enter" => VK_RETURN, "Space" => VK_SPACE, "Backspace" => VK_BACK,
        "Minus" => VK_OEM_MINUS, "Equal" => VK_OEM_PLUS, "Comma" => VK_OEM_COMMA, "Period" => VK_OEM_PERIOD,
        "Slash" => VK_OEM_2, "Semicolon" => VK_OEM_1, "Quote" => VK_OEM_7, "BracketLeft" => VK_OEM_4,
        "BracketRight" => VK_OEM_6, "Backslash" => VK_OEM_5, "Backquote" => VK_OEM_3,
        "ArrowLeft" => VK_LEFT, "ArrowRight" => VK_RIGHT, "ArrowUp" => VK_UP, "ArrowDown" => VK_DOWN,
        "Home" => VK_HOME, "End" => VK_END,
        _ => return None,
    })
}

/// The events the driver sends, refusing what it must not type.
fn plan(frames: &Frames) -> Result<Vec<(u64, PEvent)>, String> {
    let mut out = Vec::new();
    for f in frames {
        for i in f {
            let Input::Platform(t, e) = i else { continue };
            match e {
                PEvent::Mods(m) if m & (crate::platform::ALT | crate::platform::LOGO) != 0 =>
                    return Err("refused:os-input.chord: the trace holds an Alt or logo chord".into()),
                PEvent::Key(k) => {
                    let code = k.physical.as_deref().unwrap_or("-");
                    if matches!(code, "Escape" | "Tab" | "Delete") || vk(code).is_none() {
                        return Err(format!("refused:os-input.key: the driver does not send {code}"));
                    }
                    out.push((*t, e.clone()));
                }
                PEvent::Cursor(..) | PEvent::Button(..) | PEvent::Wheel(..) => out.push((*t, e.clone())),
                _ => {}
            }
        }
    }
    Ok(out)
}

fn idle_ms() -> u32 {
    let mut li = LASTINPUTINFO { cbSize: std::mem::size_of::<LASTINPUTINFO>() as u32, dwTime: 0 };
    unsafe {
        GetLastInputInfo(&mut li);
        GetTickCount().wrapping_sub(li.dwTime)
    }
}

fn send(i: INPUT) -> Result<(), String> {
    let n = unsafe { SendInput(1, &i, std::mem::size_of::<INPUT>() as i32) };
    if n == 1 { Ok(()) } else { Err("refused:os-input.blocked: SendInput was refused (UIPI or a secure desktop)".into()) }
}

fn mouse(dx: i32, dy: i32, data: u32, flags: u32) -> INPUT {
    let mut i = INPUT { r#type: INPUT_MOUSE, ..Default::default() };
    i.Anonymous.mi = MOUSEINPUT { dx, dy, mouseData: data, dwFlags: flags, time: 0, dwExtraInfo: 0 };
    i
}

fn key(vk: u16, up: bool) -> INPUT {
    let scan = unsafe { MapVirtualKeyW(vk as u32, MAPVK_VK_TO_VSC) } as u16;
    let mut i = INPUT { r#type: INPUT_KEYBOARD, ..Default::default() };
    let mut flags = KEYEVENTF_SCANCODE;
    if up { flags |= KEYEVENTF_KEYUP; }
    if matches!(vk, VK_LEFT | VK_RIGHT | VK_UP | VK_DOWN | VK_HOME | VK_END | VK_RCONTROL) { flags |= KEYEVENTF_EXTENDEDKEY; }
    i.Anonymous.ki = KEYBDINPUT { wVk: 0, wScan: scan, dwFlags: flags, time: 0, dwExtraInfo: 0 };
    i
}

/// Play `frames` through the OS on a thread; the result says what was sent or why the driver stopped.
pub fn spawn(frames: Frames) -> std::thread::JoinHandle<Result<String, String>> {
    std::thread::spawn(move || {
        let r = drive(frames);
        std::thread::sleep(Duration::from_millis(300));
        DONE.store(true, Ordering::SeqCst);
        r
    })
}

fn drive(frames: Frames) -> Result<String, String> {
    {
        let events = plan(&frames)?;
        let idle = idle_ms();
        if idle < IDLE_MS {
            return Err(format!("refused:os-input.not-idle: the person used mouse or keyboard {} s ago (the driver waits for {} s)", idle / 1000, IDLE_MS / 1000));
        }
        let t_wait = Instant::now();
        while !RECORDING.load(Ordering::SeqCst) {
            if t_wait.elapsed() > Duration::from_secs(60) { return Err("refused:os-input.no-window: the window did not start recording".into()); }
            std::thread::sleep(Duration::from_millis(50));
        }
        std::thread::sleep(Duration::from_millis(300));
        let hwnd: HWND = unsafe { GetForegroundWindow() };
        let mut pid = 0u32;
        unsafe { GetWindowThreadProcessId(hwnd, &mut pid) };
        if pid != unsafe { GetCurrentProcessId() } { return Err("refused:os-input.not-foreground: the app's window is not in the foreground".into()); }
        let mut saved = POINT { x: 0, y: 0 };
        unsafe { GetCursorPos(&mut saved) };
        let mut origin = POINT { x: 0, y: 0 };
        unsafe { ClientToScreen(hwnd, &mut origin) };
        let (vx, vy, vw, vh) = unsafe {
            (GetSystemMetrics(SM_XVIRTUALSCREEN), GetSystemMetrics(SM_YVIRTUALSCREEN), GetSystemMetrics(SM_CXVIRTUALSCREEN).max(1), GetSystemMetrics(SM_CYVIRTUALSCREEN).max(1))
        };
        let t0 = events.first().map(|e| e.0).unwrap_or(0);
        let start = Instant::now();
        let mut held_buttons: Vec<Button> = Vec::new();
        let mut held_keys: Vec<u16> = Vec::new();
        let mut sent = 0usize;
        let mut last_sent = unsafe { GetTickCount() };
        let mut result = Ok(());
        for (t, e) in &events {
            let due = start + Duration::from_micros(t - t0);
            if let Some(d) = due.checked_duration_since(Instant::now()) { std::thread::sleep(d); }
            if unsafe { GetForegroundWindow() } != hwnd { result = Err("stopped: the app's window lost the foreground".to_string()); break; }
            // input the driver did not send: the person is back
            let mut li = LASTINPUTINFO { cbSize: std::mem::size_of::<LASTINPUTINFO>() as u32, dwTime: 0 };
            unsafe { GetLastInputInfo(&mut li) };
            if li.dwTime.wrapping_sub(last_sent) as i32 > 50 { result = Err("stopped: input the driver did not send".to_string()); break; }
            let r = match e {
                PEvent::Cursor(x, y) => {
                    let sx = origin.x as f64 + x - vx as f64;
                    let sy = origin.y as f64 + y - vy as f64;
                    let nx = (sx * 65535.0 / (vw - 1) as f64).round() as i32;
                    let ny = (sy * 65535.0 / (vh - 1) as f64).round() as i32;
                    send(mouse(nx, ny, 0, MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK))
                }
                PEvent::Button(b, down) => {
                    let f = match (b, down) {
                        (Button::Left, true) => MOUSEEVENTF_LEFTDOWN, (Button::Left, false) => MOUSEEVENTF_LEFTUP,
                        (Button::Right, true) => MOUSEEVENTF_RIGHTDOWN, (Button::Right, false) => MOUSEEVENTF_RIGHTUP,
                        (Button::Middle, true) => MOUSEEVENTF_MIDDLEDOWN, (Button::Middle, false) => MOUSEEVENTF_MIDDLEUP,
                        _ => continue,
                    };
                    if *down { held_buttons.push(*b) } else { held_buttons.retain(|x| x != b) }
                    send(mouse(0, 0, 0, f))
                }
                PEvent::Wheel(Wheel::Line(_, y), _) => send(mouse(0, 0, ((*y * 120.0) as i32) as u32, MOUSEEVENTF_WHEEL)),
                PEvent::Key(k) => {
                    let v = vk(k.physical.as_deref().unwrap_or("")).unwrap_or(0);
                    if k.pressed { held_keys.push(v) } else { held_keys.retain(|x| *x != v) }
                    send(key(v, !k.pressed))
                }
                _ => Ok(()),
            };
            if let Err(e) = r { result = Err(e); break; }
            last_sent = unsafe { GetTickCount() };
            sent += 1;
        }
        // let go of anything still held, then put the cursor back
        for v in held_keys { let _ = send(key(v, true)); }
        for b in held_buttons {
            let f = match b { Button::Left => MOUSEEVENTF_LEFTUP, Button::Right => MOUSEEVENTF_RIGHTUP, _ => MOUSEEVENTF_MIDDLEUP };
            let _ = send(mouse(0, 0, 0, f));
        }
        unsafe { SetCursorPos(saved.x, saved.y) };
        result.map(|_| format!("sent {sent} of {} events through the OS in {:.1} s", events.len(), start.elapsed().as_secs_f64()))
    }
}
