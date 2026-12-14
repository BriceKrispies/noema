# Input injection at the platform event level (WG-6850)

Status: design, reviewed before implementation.  Scope: the general egui host (`runtime/noema-host-egui`), no
application code.  Versions this is written against: eframe 0.38.0, egui-winit 0.38.0, winit 0.30.13 (vendored,
pinned in `codegen/Codegen/HostEgui.lean`).

## 1. Problem

Scripted input today (`--drive TRACE`, `script.rs`, `headless.rs`) replaces egui's `RawInput.events` per frame in
`raw_input_hook` (`src/window.rs`).  It enters after winit and after egui-winit's translation, in logical points,
quantised to whole frames.  What a person's input goes through and a test does not:

- winit's event vocabulary: physical pixels with sub-pixel positions, enter/leave, focus, modifier changes as their own
  event, keys with physical code + logical key + text + location + repeat, IME, touch with force, wheel line vs pixel
  deltas, raw device motion;
- egui-winit's translation: physical -> points with the window's scale and egui's zoom, the pointer position it keeps
  (a button event with no known cursor position is dropped), modifiers it keeps and stamps on pointer and wheel events,
  clipboard shortcuts (Ctrl+C/X/V become `Copy`/`Cut`/`Paste`), text suppressed while Ctrl is held, the Windows IME
  `Process` filter, touch-to-pointer emulation, focus resetting the modifiers;
- timing: several OS events landing in one frame, in their arrival order; egui's own clock (`RawInput.time`), which
  decides double clicks, click-vs-drag and tooltips.

The goal: tests send input in the vocabulary the app receives from the OS, through the same translation, with real
timing, recorded and replayed deterministically, headless and windowed; plus a human-like input model and
intent-level scripts.

## 2. Injection level

### 2.1 Options considered

| Level | What it exercises | Verdict |
|---|---|---|
| A. OS (`SendInput`) | everything, including the OS input stack | not deterministic (real cursor, focus, other apps, coalescing by the OS); only a small smoke suite (section 9) |
| B. Win32 messages posted to our own window (`PostMessage WM_MOUSEMOVE...`) | winit's Windows backend | rejected: winit's `WM_MOUSEMOVE` handler calls `TrackMouseEvent(TME_LEAVE)`; with the real cursor elsewhere Windows posts `WM_MOUSELEAVE` at once, so the stream depends on where the person's cursor is; posted key messages do not update `GetKeyState`, which winit reads for modifiers; Windows only, never headless |
| C. Synthetic winit `WindowEvent`s fed to eframe's own handler | egui-winit's translation and eframe's event handling, exactly as for real input | **chosen** for everything winit lets a crate construct |
| D. egui `RawInput.events` (today's `--drive`) | nothing below egui | kept only for legacy traces |
| E. Patch the vendored eframe/egui-winit/winit | anything | rejected: the vendor directory is checksum-verified, every egui upgrade would need the patch re-done, and it would put test code into shipped crates |

### 2.2 The shim

eframe 0.38 exposes `eframe::create_native(name, options, creator, &event_loop) -> EframeWinitApplication`, which
implements winit's `ApplicationHandler<eframe::UserEvent>`.  The host builds its own `winit::event_loop::EventLoop`,
creates the eframe application with `create_native`, and runs the loop with a host-owned wrapper
`InputShim<EframeWinitApplication>` as the handler.  Every callback winit makes (`window_event`, `device_event`,
`new_events`, `user_event`, `about_to_wait`, `resumed`, `suspended`, `exiting`, `memory_warning`) goes through the shim,
which forwards it unchanged unless a mode below says otherwise.  This is the minimal point where OS input enters the
app: the shim sees exactly what winit hands eframe, and anything it hands eframe is indistinguishable from what winit
would have handed it (same types, same method, same thread, inside winit's own dispatch so eframe's event-loop context
is valid).  No eframe internals are touched: `create_native` and `ApplicationHandler` are public API (eframe's own
`external_eventloop` example uses them).

`run_native` is replaced by `create_native` + `EventLoop::run_app` in every window run, so there is one code path; with
no mode set the shim is a pass-through and the shipped app behaves exactly as before.

Rules the shim keeps (each follows from eframe 0.38's source):

- **The host builds the event loop.**  `create_native` does not call `NativeOptions::event_loop_builder` (eframe's own
  `create_event_loop` does, `native/run.rs`), so the host builds `EventLoop::<eframe::UserEvent>::with_user_event()`
  itself and re-implements what the `event_loop_builder` hook does today (the `event_loop` telemetry mark).
  `create_native` wraps the application with `run_and_return = true`, so a close ends `run_app` by `exit()`, not by
  `process::exit`; the host's after-run work (telemetry, the transcript) runs after `run_app` returns.
- **Never re-entrant.**  The shim calls the inner handler only after a previous inner call has returned, never from
  inside one (eframe's `with_event_loop_context` guard is not re-entrant), and only with the `ActiveEventLoop` of the
  callback it is in.  Injection therefore happens only inside a callback, right after the inner call of that callback.
- **The window id** an injected `WindowEvent` needs is the one the shim has seen on the first real `window_event`
  (eframe creates the window in `resumed`; there is no earlier id).  Injection starts after that event; recordings
  start at frame 0, which the shim does not consume before the window exists.
- **A frame with no events still has to start.**  Injected events wake eframe themselves (egui-winit reports
  `repaint: true`, eframe requests a redraw).  A recorded frame with no events is started by the shim calling
  `egui::Context::request_repaint()` on a clone of the context the application keeps.
- **`UserEvent` is matched exhaustively.**  `UserEvent::AccessKitActionRequest` exists only with eframe's `accesskit`
  feature, which this crate enables; the shim's `match` has no wildcard, so an upgrade that adds or removes a variant
  stops the build instead of passing an unknown variant through silently.

### 2.3 What winit does not let us construct

Two `WindowEvent` variants cannot be built outside winit:

- `KeyboardInput { event: KeyEvent, .. }`: `KeyEvent` has a `pub(crate) platform_specific` field;
- `ScaleFactorChanged { inner_size_writer, .. }`: `InnerSizeWriter::new` is `pub(crate)`.

Keys are essential, so they need their own route (section 4.3).  A scale-factor change is an OS property of the
display; it is not injected windowed (section 6).

## 3. Event model (the recording vocabulary)

The host owns a serialisable mirror of winit's input vocabulary, `platform::PEvent`, in `src/platform.rs` (no winit
dependency, so it compiles headless and on wasm32).  Positions and deltas are winit's own units: physical pixels as
`f64` with sub-pixel precision.  Each event carries `t`, integer microseconds since the session start (section 5).

| PEvent | winit source | notes |
|---|---|---|
| `cursor x y` | `CursorMoved` | physical px, f64 |
| `enter` / `leave` | `CursorEntered` / `CursorLeft` | |
| `button B down|up` | `MouseInput` | B = left right middle back forward other:N; egui-winit maps back/forward to extra buttons and drops `other` (`translate_mouse_button`), so `other` is recorded and has no effect |
| `wheel line dx dy PHASE` / `wheel pixel dx dy PHASE` | `MouseWheel` | line deltas f32, pixel deltas f64; PHASE = started moved ended cancelled (Windows only ever sends `moved`, `windows/event_loop.rs` WM_MOUSEWHEEL) |
| `motion dx dy` | `DeviceEvent::MouseMotion` | raw relative motion, f64 device counts, not pixels; delivered to `device_event`; egui-winit turns it into `Event::MouseMoved` only while the pointer is inside the window or a button is down (`on_mouse_motion`) |
| `mods BITS` | `ModifiersChanged` | the recording's own encoding shift=1 ctrl=2 alt=4 logo=8, converted to `ModifiersState` (`From<ModifiersState> for Modifiers` is public); left/right distinctions are not recorded (egui-winit reads `state()` only) |
| `key PHYS LOGICAL TEXT LOC down|up REPEAT SYNTH` | `KeyboardInput` | PHYS = winit `KeyCode` name, `unidentified` or `-`; LOGICAL = `named:Enter`, `char:TEXT` (the string may hold several chars), `dead:C` / `dead` (no char), `unidentified`, `-`; TEXT = the key's `text` field or `-` for `None`; LOC = std left right numpad; REPEAT has no effect on egui 0.38 (it computes `repeat` itself); SYNTH = winit's `is_synthetic`: a synthetic press is ignored by egui-winit, a synthetic release is not (section 4.3) |
| `ime enabled` / `ime preedit TEXT START END` / `ime commit TEXT` / `ime disabled` | `Ime` | byte ranges as winit gives them; `START END` is `- -` for winit's `None` |
| `touch ID PHASE x y FORCE` | `Touch` | FORCE `-`, `n:F` (normalized) or `c:F:MAX:ALT` (calibrated, altitude); egui-winit also emulates a primary pointer from the first touch (`on_touch`), which both translators do |
| `focus 1|0` | `Focused` | |
| `resize W H` | `Resized` | physical px; environment (section 6) |
| `scale F` | `ScaleFactorChanged` | environment (section 6) |
| `hover PATH` / `hover_cancel` / `drop PATH` | `HoveredFile` / `HoveredFileCancelled` / `DroppedFile` | the path is replayed, the file's contents are not; a replay that opens a dropped file depends on that file existing (section 10) |
| `clip TEXT` | the OS clipboard read by egui-winit when a paste shortcut is handled | not a winit event: the clipboard text a `Paste` event carried; section 4.3 |
| `theme dark|light`, `occluded 1|0` | `ThemeChanged`, `Occluded` | egui-winit stores the theme in `RawInput.system_theme` and keeps it across frames |
| `pinch D PHASE` / `rotate D PHASE` / `pan dx dy PHASE` | gesture events | winit emits these on macOS and iOS only; `DoubleTapGesture` is ignored by egui-winit and is not in the vocabulary |

String fields use the escape of section 7, and the absent value is the bare token `-`; a present string that is exactly
`-` is written `\u{2d}`, so `key ... text` of the hyphen key is not read as "no text".

Not expressible, stated rather than invented:

- **pen tilt and twist**: winit 0.30 has no pen event; pen input arrives as `Touch` with `Force` (pressure, and on iOS
  altitude); egui 0.38's `Event::Touch` carries only `force`.  Pressure is expressible (`touch ... n:F`), tilt is not
  representable anywhere below the app, so a recording cannot carry it.  When winit grows pen events the vocabulary
  gains a row.
- **touchpad pressure** (`TouchpadPressure`) and `AxisMotion`: egui-winit ignores them; recorded for completeness only
  if seen, never injected.
- **device identity**: winit's `DeviceId` is opaque; injection uses `DeviceId::dummy()`.  egui uses a device id only
  in `Event::Touch` (`TouchDeviceId(hash(device_id))`); recordings store the touch device as the dummy's id, and a
  recording of real touches normalises the device to it (one touch device per session).  The hash of the real Windows
  device id differs from the dummy's, so the live-vs-replay comparison of section 4.4 (3) normalises
  `TouchDeviceId` in both logs; every other field must match.

## 4. Translation

### 4.1 Windowed: eframe's own translation

Injected events (other than keys) are turned back into winit `WindowEvent`s / `DeviceEvent`s and passed to eframe's
`window_event` / `device_event` from inside a shim callback.  egui-winit translates them exactly as real input.

### 4.2 Headless: the mirror translator

Headless runs have no winit window (and none on wasm32), so egui-winit cannot run.  `platform::Translator` mirrors the
input half of egui-winit 0.38's `State::on_window_event` / `on_keyboard_input` / `on_mouse_motion` / `take_egui_input`:
the same state (pointer position in points, any-button-down, modifiers, touch pointer id, processed IME keys, focused),
the same arithmetic (`(x as f32) / ppp`, egui-winit casts before dividing), the same key tables
(`key_from_named_key`, `key_from_key_code`, `egui::Key::from_name` for characters), the same clipboard-shortcut and
printable-text rules.  It is a copy of public behaviour, not of eframe internals, and it is checked against the real
thing continuously (4.4).  Where egui-winit's behaviour is not a function of the event stream alone, the mirror takes
the missing input from the recording, never from the machine it runs on:

- **Operating system.**  egui-winit branches on the build target (`cfg!(windows)` for the IME `Process` filter and the
  Korean-IME range workaround, `cfg!(macos)` for focus and scroll source, `Context::os()` for `command`/`mac_cmd`, and
  `is_cut_command`'s Shift+Delete).  A recording carries `os windows|macos|linux`.  The mirror selects those branches
  with the same `cfg`s as egui-winit, so a replay on another OS than the recording's, headless or windowed, refuses
  (`refused:replay.os-mismatch`) rather than translating with the wrong branch.  Emulating each OS's branches under
  the recorded value (so a Windows trace replays headless on Linux) is a later extension; it needs the mirror's
  branches to be values instead of `cfg`s and the headless context's `set_os`.
- **Pixels per point.**  egui-winit divides by `zoom_factor() * window.scale_factor()` (`pixels_per_point`), not by
  `Context::pixels_per_point()`.  The two are equal whenever egui's own `pixels_per_point` follows the window (it
  does: `pixels_per_point = zoom_factor * native_pixels_per_point`), so the mirror divides by the context's
  `pixels_per_point()` read between frames, after the previous pass, which is when egui-winit reads it.  A recording
  stores the effective value as `ppp`; the native scale is not stored (a headless replay sets the effective value
  directly), and a windowed replay checks the effective value.
  `Ctrl`+`+`/`-`/`0` change the zoom factor through egui itself (`zoom_with_keyboard`), in both modes alike.
- **Clipboard.**  egui-winit reads the OS clipboard when it sees a paste shortcut.  The mirror reads a replay-owned
  clipboard instead: its value is set by `clip TEXT` events and by the program's own copy output (`copy_text`), so a
  paste in a replay never depends on what the machine's clipboard holds (section 4.3).
- **IME.**  `allow_ime` (set by egui's `ViewportCommand::IMEAllowed` output) and `pressed_processed_physical_keys` are
  state of the mirror, updated by the same rules as egui-winit's.

### 4.3 Keys windowed: mirror-translated, spliced in order

A key cannot reach egui-winit as a `WindowEvent`.  In a windowed drive the shim translates each injected key with the
same mirror translator (whose modifier state follows the injected `mods` events, as egui-winit's does) and splices the
resulting egui events into the frame's `RawInput.events` at the position the key had in the input order:

- for each injected key the shim first injects a *marker*: `ModifiersChanged` carrying the modifier state **the
  egui-winit instance holds at that point**, which the shim knows because the mirror tracks it by the same rules.  That
  is not always the last injected `mods`: egui-winit resets its modifiers on `Focused(false)` without emitting any
  `Event::ModifiersChanged` (`egui-winit/src/lib.rs`, the `Focused` arm), so after a `focus 0` the marker carries the
  empty state.  With that value egui-winit turns the marker into exactly one `Event::ModifiersChanged(current)` and its
  state does not change (the arm assigns alt/ctrl/shift/command/mac_cmd from the value, all derivable from it);
- the shim keeps, per frame, the list of injected `ModifiersChanged` events and which of them are markers;
- in `raw_input_hook` the host walks `raw.events`; the n-th `Event::ModifiersChanged` belongs to the n-th injected
  `ModifiersChanged`; a marker's event is replaced by the key's mirror translation (zero, one or two events: a
  clipboard shortcut gives only `Cut`/`Copy`/`Paste`; otherwise `Key`, then `Text` when printable and no command
  modifier is held).  A count that does not match stops the run with `refused:drive.marker-mismatch` (never a silent
  mis-ordering).  Nothing else in egui-winit 0.38 emits `Event::ModifiersChanged`, which the conformance check of
  4.4 (1) keeps true across upgrades;
- the hook is idempotent per frame (section 5): the walk happens once, on the first hook call of a frame, and its
  result is kept.

Real keys pressed by a person always go through egui-winit; only injected keys take this route.  Because the real
`KeyEvent`'s extra platform fields (`text_with_all_modifiers`, `key_without_modifiers`) are not read by egui-winit
0.38, nothing is lost by the mirror.

What the mirror must do for a key that egui-winit would not turn into an event, so injected and real agree:

- `SYNTH` set and `down`: ignored, as egui-winit ignores a synthetic press (winit sends these on focus gain for keys
  that are already down).  `SYNTH` set and `up` is processed like any release (winit sends synthetic releases on
  focus loss, `windows/keyboard.rs` `create_synthetic`).
- Windows IME: a key whose logical key is `Process` is dropped and its physical key remembered; the later release of
  that physical key is dropped too (`try_on_ime_processed_keyboard_input`, only with `os windows` and IME allowed).
- Paste: egui-winit emits `Event::Paste(text)` with the clipboard text and no `Key` event.  A **live recording**
  stores that text as `clip TEXT` ahead of the `key` line (the shim reads the `Paste` event out of the frame's
  `RawInput`), because the key line alone does not determine it.  A replay sets its replay-owned clipboard to that
  text before translating the key.
- A key with neither a logical nor a physical egui key emits no `Key` event, but its `text` still goes out as `Text`.

### 4.4 Equivalence checks

1. **Every windowed drive is a conformance test.**  In a drive, the shim also runs the mirror translator over every
   injected event and records its predicted egui events per frame; the hook compares them with what egui-winit
   actually produced (after key splicing).  Any difference is reported (`drive: N frames differ from the mirror`) and,
   with `--strict`, fails the run.  This proves injected-through-eframe == headless-mirror for exactly the events the
   test used.
2. **egui logs.**  `--egui-log FILE` (headless `record`/`replay`, `window`) writes each frame's final `RawInput`
   one frame per line: `events` (each with its own `modifiers`; egui 0.38's `RawInput` has no modifiers field), `time`,
   `predicted_dt`, `screen_rect`, `focused`, `system_theme`, `hovered_files`, `dropped_files` (paths), the effective
   pixels per point, the number of egui passes the frame ran, and whether the frame was a full pass.  The log
   deliberately omits the fields that describe the machine and that the hook pins or egui does not read for layout
   (`viewports` info other than `native_pixels_per_point`, `max_texture_side`, `safe_area_insets`).  Replaying the same
   recording headless and windowed must give byte-identical logs; the pass count is in the log so a difference in
   multi-pass behaviour is visible rather than hidden.
3. **Real OS vs injected.**  The OS driver (section 9) moves the real cursor and types through `SendInput` while the
   window records at the shim; the recording is then replayed injected, and the egui logs of the live run and the
   replays are compared.  For pointer events the live run's log must equal the injected replay's exactly; keys compare
   real egui-winit keys against the mirror.
4. **Upgrade detection.**  The vocabulary suite (one recording that uses every PEvent, every key-table entry the
   mirror knows, every modifier combination with each clipboard shortcut, focus loss with modifiers held, a touch
   sequence, IME enable/preedit/commit/disable) runs windowed with `--strict` and headless in the verify gate.  An
   eframe/egui-winit/winit upgrade that changes a translation, a key table, the set of events that produce
   `Event::ModifiersChanged`, the order of egui-winit's output for one input, or `create_native`/`UserEvent`
   fails that run or the build; nothing in the shim relies on an incidental behaviour the suite does not exercise.
   Behaviour that is explicitly `cfg`-selected in egui-winit (4.2, Operating system) is exercised on the OS that
   selects it only; the other branches are covered by the mirror's own unit table, which is a copy and says so.

### 4.5 Where injected input differs from what winit produces

A person's input comes with companions that a recording of only the "main" event would lack.  The human model (section
8.1) and any hand-written recording must produce them, and a live recording contains them already:

- **Enter before move, leave after.**  Windows sends `CursorEntered` then `CursorMoved` on the first `WM_MOUSEMOVE`
  (`windows/event_loop.rs`).  egui-winit ignores `CursorEntered` but `CursorLeft` clears the pointer position and
  emits `PointerGone`.  A `button` while no pointer position is known is silently dropped by egui-winit and by the
  mirror; the recording validator warns about it.  A `touch` end/cancel also clears the position.
- **Raw motion accompanies moves.**  With winit's default `DeviceEvents::WhenFocused` a real mouse move delivers
  `DeviceEvent::MouseMotion` as well, which egui turns into `Event::MouseMoved`.  The human model emits one `motion`
  per `cursor` with the integer delta of the position (device counts equal pixels at the 1:1 pointer speed the model
  assumes), ordered `motion` then `cursor`.  The relative order of the two is not defined by winit; replays keep the
  recorded order, and an app that reads `MouseMoved` against `PointerMoved` order is out of what a recording can
  vouch for across OS-level runs.
- **Modifiers before the modifier key.**  On Windows winit sends `ModifiersChanged` *before* the `KeyboardInput` of the
  key that changed them, on press and on release (`public_window_callback`, "Send new modifiers before sending key
  events"), so the modifier key's own `Key` event already carries the new state.  The human model emits `mods` then
  `key` for a modifier key, in that order, on both press and release.
- **Focus.**  On focus loss Windows sends `ModifiersChanged(empty)` then `Focused(false)` (and synthetic releases); on
  gain `ModifiersChanged` (if any key is down) then `Focused(true)` (and synthetic presses).  A hand-written
  `focus 0` is preceded by `mods 0` for the same reason; without it egui-winit's modifiers reset silently and the
  egui side gets `WindowFocused(false)` only.
- **Coalescing.**  The OS merges moves; a person's frame holds the moves that arrived since the last frame.  Replay
  keeps every recorded move; headless/windowed equality is unaffected, equality with a real OS run is by the
  `SendInput` comparison of 4.4 (3) only.
- **Keyboard layout.**  Keys come from the machine's layout and IME.  The human model types a US layout only;
  AltGr (Ctrl+Alt on Windows) and dead keys are replayable from a recording and not generated.

## 5. Clocks, frames and determinism

- **Virtual time.**  A recording's events have `t` in integer microseconds since the session start.  A replay never
  reads the wall clock.
- **Frames are explicit.**  A recording is a list of frames; each frame line carries its time
  `frame T_US` and lists the inputs egui sees in that frame in arrival order.  Replay runs exactly one host frame per
  recorded frame and sets `RawInput.time = T_US / 1e6` and the program clock `now = T_US / 1000`, headless and windowed.
- **Synthetic sessions** (human model, intents) produce timed events; they are assigned to frames on a fixed virtual
  60 Hz clock: frame k is at `T_k = floor(k * 50000 / 3)` us (0, 16666, 33333, 50000, ...), and holds the events with
  `T_{k-1} < t <= T_k`; frame 0 holds every event with `t <= 0` (there is no `T_{-1}`; events with negative `t` are
  refused).  An event exactly at `T_k` is in frame k, and a later event than the last frame's time extends the
  recording by frames until it is covered.  The program clock is `now = T_US / 1000` in integer arithmetic, which
  equals the legacy `clock_ms(k) = floor(k*50/3)` (floor of a floor), so program time is the same as before.  egui's
  time is `T_US as f64 / 1e6`, which differs from the legacy `k/60` by under a microsecond per frame; legacy frames
  keep `k/60`.
- **Recording a live window**: the shim reads one monotonic clock (`Instant` since the session start, whole
  microseconds), stamps each real event with it at arrival, and sets the frame's `RawInput.time` from the same clock
  in the hook, so event times and frame times are comparable and a frame's events all have `t <=` its `T`.  Frame
  times are strictly increasing (a tie is broken by adding 1 us).  The program clock of a live run is computed from
  the integer `T_US / 1000`, not from `time * 1000.0` as `window.rs` does today (a float product can land one
  millisecond away from the integer division).  A live run is not at 60 Hz: frame times are whatever the window
  produced, they are recorded, and the replay uses them verbatim; nothing assumes the 60 Hz grid.
- **The frame that consumed an event** is the one whose `ui` ran next, not the one whose hook ran next: a hook call is
  followed by a pass that does not run `ui` when eframe runs `PassMode::LogicOnly` (a window whose
  `RedrawRequested` is overdue by 250 ms, an invisible or minimised window; `native/run.rs`
  `check_redraw_requests`), and eframe then keeps the unconsumed input in `pending_raw_input` and prepends it to the
  next pass, calling the hook again on the merged input (`epi_integration.rs` `prepare_raw_input`).  The recorder
  therefore takes a *candidate* frame at each hook call and commits the latest candidate when `ui` starts; the events
  of a discarded candidate reappear in the next one.  The commit also reads the frame's `RawInput` fields listed
  below.
- **The hook is idempotent per frame** (windowed drive).  It is called once per pass, including logic-only passes, and
  the second call sees its own previous output as `pending_raw_input`.  The hook keeps `staged: (frame index, events,
  fields)`; when it is called for a frame whose `ui` has not yet completed, it returns the staged value unchanged and
  does not advance.  The frame counter advances in `App::output_hook`, which eframe calls once per `update` after the
  egui passes (`epi_integration.rs`), not at the end of `ui`: `ui` can run twice in one `update` (egui's
  `max_passes` is 2 and `request_discard` runs a second pass whose input has no events), and the host's program work
  must run once per host frame, in the pass the egui log marks as the last.
- **Windowed replay alignment**: the shim injects frame k+1's events right after frame k has finished (the application
  raises a shared counter in `output_hook`; the shim checks it after every callback it forwards), so they are in
  egui-winit's buffer whichever way the next pass starts: `RedrawRequested`, `RepaintNow` inside a forwarded `Resized`,
  an `request_repaint_after` timer, or a `LogicOnly` run.  Because frames are consumed by sequence and not by
  wall-clock, a pass that eframe starts early only takes the next recorded frame earlier; no frame is skipped or
  doubled.  Once the recording has no next frame the hook gives idle frames: no events, `time` held at the last
  frame's `T` (dt 0).  The host's own unconditional `request_repaint_after(30 ms)` in `ui` (`window.rs`) is therefore
  harmless to the replay, and is left out of replay runs only to stop idle spinning after the last frame.
- **Warm-up frames.**  A windowed run executes frames before frame 0 (the one-pixel-per-point stages, the size
  command, `settled >= 2`; `window.rs` `driving`), headless does not, and egui's behaviour on its first frames
  (first-frame sizing of areas and menus, animation start) depends on how many passes it has run.  A new-format
  recording carries `warm N` (default 2).  Both modes run exactly N empty full frames at time `T_0` immediately before
  frame 0, after any window-only stages; window-only stages run with the hook already overriding `time` to `T_0`
  (egui sees dt 0, never a time that goes backwards from wall-clock settle frames to `T_0 = 0`).  `Layout.rects` and
  the egui memory that survive are the same function of N in both modes only for state that depends on pass
  *content*; state that depends on the absolute pass count (`cumulative_pass_nr`) differs by the window-only stages
  and is not part of the oracle.
- **No real input during a replay.**  In drive mode the shim drops the person's input events (`CursorMoved`,
  `CursorEntered/Left`, `MouseInput`, `MouseWheel`, `KeyboardInput`, `ModifiersChanged`, `Ime`, `Touch`, `Focused`,
  `DeviceEvent::MouseMotion`, gestures, files, and `UserEvent::AccessKitActionRequest`, which a screen reader can send
  without any window event) before eframe sees them; environment events (`Resized`, `ScaleFactorChanged`,
  `RedrawRequested`, `CloseRequested`, `Occluded`, `Moved`, `Destroyed`) and `UserEvent::RequestRepaint` pass.
  `ThemeChanged` is dropped too: the theme is a recorded input (`theme`), not the machine's.  Moving the mouse over a
  replaying window cannot change it.  Dropping starts at the shim's first callback, not at the first driven frame, and
  the start of a drive is normalised: the first frame of every recording begins with the prelude `leave`, `mods`,
  `focus` and `theme` events of the recorded initial state (a live recorder writes them from the state it has tracked
  since the window opened, plus `cursor` when the pointer was inside), so egui-winit's persistent state (pointer
  position, modifiers, `focused`, `system_theme`, hovered files) is the recording's, not whatever the person did before
  the replay started.
- **`RawInput` fields other than `events`** are pinned by the hook in drive mode and read back by the recorder in live
  mode, because egui-winit fills them from the window and the machine:
  `time` (virtual, above); `predicted_dt` (left at egui's 1/60 default, which eframe never changes; checked by the
  log); `screen_rect` (from the window, in points; the recording's `screen` is the expectation and a windowed replay
  whose first driven frame has another rect refuses, `refused:replay.screen-mismatch`: a window clamped by a smaller
  monitor would otherwise hit other pixels); `focused` and `system_theme` (set from the recorded state, see the
  prelude); `viewports`: only `native_pixels_per_point` is meaningful, because egui derives its zoom from it
  (`set_pixels_per_point` sets `zoom_factor = ppp / native`) and egui-winit divides by the real
  `scale_factor()`, so it is left as the window reports it and recorded (`native F`), while the remaining
  `ViewportInfo` fields (window position, monitor size, `focused` from `has_focus()`, `occluded`, `minimized`,
  `maximized`) are cleared to defaults in the hook, so an app reading them behaves the same on any machine;
  `max_texture_side` and `safe_area_insets` come from the GPU and the platform, are not read by the host, and are
  excluded from the log; `hovered_files` and `dropped_files` are the injected ones (egui-winit clones `hovered_files`
  into every frame until a cancel or drop).
- **What else must match**: the run's entropy (`started`), the clock base (`clock_base` in the recording: today the
  window adds `clock_base_ms` to the program clock, and a replay takes it from the recording, not from the command
  line), platform results (file picks, writes) and screen size are in the recording as they are in traces today; the
  effective pixels-per-point is recorded (`ppp F`) and a windowed replay whose window has a different one, checked
  after the ppp stages of the warm-up have been applied (the zoom change takes effect at the next pass), refuses
  (`refused:replay.ppp-mismatch`) instead of hitting other pixels.  The `egui` features the host builds with must not
  include eframe's `persistence` (it is off now: `default-features = false` in `Cargo.toml`), so egui's `Memory` starts
  empty; a verify check fails if the feature appears, because a persisted memory (open collapsing headers, window
  positions, a stored zoom factor) would differ between runs.
- **egui's own state** is a function of its inputs and times; the program is pure; the transcript (events, commands,
  outcomes) is the oracle, plus the egui log.  What is not covered: GPU-dependent output (pixel values depend on the
  adapter, so screenshot comparison is per adapter), `request_repaint_after` timers (they only change when a pass runs,
  which sequence-consumption makes harmless), and accesskit (an assistive-technology client enables egui's tree
  output, which changes egui's work but not its input; the dropped `AccessKitActionRequest` is the only input path).

## 6. Environment events (resize, DPI, focus)

- **Size**: headless, `screen W H` (points) sets the drawing area, as today.  Windowed, the window is created at the
  recording's first size; a later size change in a recording is replayed windowed by asking the window for it
  (`ViewportCommand::InnerSize`) and holding the replay (idle frames, no recorded frame consumed) until the window
  reports it, for at most 60 frames, else `refused:drive.resize-timeout`.  The real `Resized` passes through.
- **Scale (DPI)**: cannot be injected windowed (`ScaleFactorChanged` is not constructible and is a property of the
  monitor).  A recording carries `ppp`; headless sets egui's pixels-per-point to it; windowed checks it.  Recordings
  meant for both should be made with `--one-pixel-per-point` (ppp 1), the mode screenshots already use.
- **Focus**: injected (`focus 1|0`).  It changes egui's `focused`, pushes `WindowFocused` and resets modifiers in
  egui-winit (silently: no `ModifiersChanged` event, section 4.5), as for a person.  The OS focus of the window is
  unaffected, and eframe's own `focused_viewport` (set from the same event by eframe's handler, only used to route raw
  mouse motion) follows the injected value because the event goes through eframe.  The `ViewportInfo.focused` field is
  cleared by the hook (section 5), so nothing reads the real focus.

### 6.1 A scripted live resize (WG-6865)

`noema-app window --resize-drag WxH,WxH,...[:FRAMES[:IDLE]] --telemetry=PATH` measures a window edge being dragged.  Each frame of the
drag asks the window (`ViewportCommand::InnerSize`) for the next size of an eased path through the given sizes, `FRAMES` frames per
leg; the OS resizes the real window and sends the `Resized` events it sends for a drag, so the surface is reconfigured, the frame laid
out, drawn and presented at every size.  The run is idle for `IDLE` frames at the first size, drags, idles `IDLE` frames at the last
size and closes; the telemetry windows are cut at those boundaries (`phase` 1, 2, 3 of docs/telemetry.md).  It is not a platform trace
(a recorded `resize` event is still ignored by a windowed drive, limitation 10); it uses the window's own resize path and never the
real-OS input driver.

## 7. Recording format

The trace line format is extended, not replaced.  A trace is still `grants ...` (optional first line) and `frame`
blocks; new lines:

```text
format 2
grants app.pick_file
os windows
ppp 1
screen 1920 1080
clock_base 1700000000000
warm 2
frame 0
started 1234
p 0 leave
p 0 mods 0
p 0 focus 1
p 0 theme dark
frame 16666
p 3120 enter
p 3120 cursor 812.25 433.5
p 11400 cursor 815.75 431
frame 33333
p 21800 button left down
p 25010 key KeyA char:a a std down 0 0
```

- **Versioning.**  A trace whose first line is `format 2` or `format 3` is a platform trace; any other trace is legacy.
  Format 3 (WG-6968, `docs/design/ui-addressing.md` 8) adds target lines `t T press|release|key|wheel ADDR ...`, the
  assistive line `p T access ADDR ACTION` and the header line `mute SELECTOR`; the host writes format 3, and a
  format-2 trace that holds any of them is refused at that line.  A decoder
  that meets `format`, `frame T`, `p` or `ppp` in a legacy trace, or an
  unknown `format N`, refuses with the line number, so an old binary reading a new trace fails at the first such line
  instead of misreading it.  `grants` stays the optional first line of a legacy trace; in a platform trace it is the
  line after `format`.
- **Header lines** (before the first `frame`): `os`, `ppp`, `screen` (points), `clock_base` (the program clock's base
  in ms), `warm`.  Each at
  most once; a repeated or misplaced header line is refused.  `screen` and `ppp` may also appear inside a frame to
  change the size or scale from that frame on, as `screen` does today.  `started` is the first input of frame 0 as
  today.
- `frame T` sets the frame's time in microseconds; in a platform trace every frame has a time, and times strictly
  increase.  `frame` with no time is a legacy frame (time `clock_ms(index)`, `RawInput.time = index / 60`) and cannot
  appear in a platform trace.
- `p T EVENT...` is a platform event (section 3) with its own timestamp.  Within a frame `T` is non-decreasing and at
  most the frame's time; a live recording's events satisfy this by construction, a synthetic session by the frame
  assignment rule (section 5), and the decoder refuses a violation.  For a synthetic session `T` is what assigned the
  frame and is kept for the record; replay uses the frame grouping and never the per-event time.
- strings (`TEXT`, paths) use `char::escape_default` (which escapes `\t`, `\n`, `\r`, `\\`, quotes and every non-ASCII
  char as `\u{...}`), plus `\u{20}` for a space so fields split on spaces, and `\u{2d}` for a string that is exactly
  `-` (the bare `-` is the absent value).  Floats are written in Rust's shortest round-trip form; NaN and infinity are
  refused on encode and decode.  A platform trace is encoded as UTF-8 with `\n` line ends.
- the legacy egui-level lines (`move`, `down`, `up`, `text`, `key`) stay valid inside a platform trace's frames, and
  keep their meaning (logical points, no `p` prefix, so `key` and `p T key` cannot be confused).  Within a frame,
  legacy lines are appended to `RawInput.events` after the platform events' translation, and a frame that mixes the
  two kinds replays headless and windowed with the same order because both modes apply the same rule.

**Migration rule for existing `--drive` traces**: legacy traces replay unchanged through the legacy path (egui-level,
section 2.1 D); they are not converted, because their logical-point coordinates carry no pixel or timing information to
convert from.  New recordings and synthesised sessions use platform lines only.  `noema-app record --script` keeps
writing legacy traces until its scripts are ported to intents (section 8.2); nothing that exists stops working.  Two
things do change for a legacy trace driven in a window, deliberately: the shim now drops the person's real input for
the whole run (today only the frames' events replace `raw.events` and the pointer position kept by egui-winit is
not reset), and the hook now sets `RawInput.time = index / 60` as headless already does (today a windowed legacy
replay runs egui on the wall clock, so a double click or a tooltip can differ from headless).  Legacy traces have no
`ppp`/`os`/`screen` header, so none of the mismatch refusals apply to them.

## 8. Human-input model and intents

### 8.1 Human model (`src/human.rs`, pure, seeded)

A `Human` has a seeded PRNG (splitmix64; same seed, same session), a cursor position (physical px) and a clock (us).
Everything it does produces timed `PEvent`s.

- **Pointer paths**: duration from Fitts' law, `MT = a + b * log2(D / W + 1)` (a = 120 ms, b = 150 ms, W the target's
  smaller side), with +/-15 % seeded jitter.  The path is a cubic Bezier from start to an aim point with control points
  pushed sideways by a seeded fraction of D (curved trajectories, alternating side).  The velocity profile is
  minimum-jerk (`s(u) = 10u^3 - 15u^4 + 6u^5`), sampled at the mouse's report rate (125 Hz, 8 ms) with sub-pixel
  positions and a small seeded tremor (sigma 0.3 px).  Moves longer than 300 px overshoot by 3-8 % of D along the
  direction of travel and correct with a short second sub-movement (150-250 ms).  The aim point is drawn around the
  target's centre (sigma 1/6 of the side, clamped 2 px inside the rectangle).
- **Clicks**: hover dwell 80-250 ms before pressing; press duration 60-130 ms; double-click interval 90-180 ms (inside
  egui's 0.3 s); a 0-1 px drift between press and release is allowed only if it stays inside egui's click tolerance.
- **Drags**: press, hold 80-150 ms, path as above at a slower speed (b x 1.6), release after 60-120 ms still.
- **Typing**: per character a US-layout key event pair (physical code, logical key, text), Shift pressed and released
  around shifted characters with its own `mods` events; key hold 50-110 ms, inter-key interval 90-220 ms, longer after
  spaces.  Shortcuts (`ctrl+A`) press the modifier first, release it last.  For a modifier key the `mods` event comes
  before the key's own `key` event, on press and release (section 4.5).  A shifted character's `text` is the shifted
  character; with Ctrl or Command held `text` is `-` (a real layout reports control characters or none, and egui-winit
  suppresses text under a command modifier anyway).  A `key` with `repeat 1` is never generated (egui ignores it).
- **Pointer companions**: `enter` before the first `cursor` of a session and after a `leave`; one `motion` per `cursor`
  (section 4.5); `leave` when a path ends outside the window; no `button` before a `cursor` is known.
- **Wheel**: line notches 1.0 per event, phase `moved`, 40-90 ms apart.

### 8.2 Intent scripts (`src/intent.rs`)

One intent per line, resolved against the application's own layout (`ui::Layout.rects`, the rectangle every widget id
was drawn at in the current frame) at the moment the intent starts, as a person aims at what is on screen:

```text
seed 42
screen 1920 1080
click ui:107                 # move there (human path), dwell, click
double-click ui:21003
menu 1002                    # click the menu title that holds entry 1002, then the entry
drag ui:300 ui:301
stroke canvas:60000 3,4 20,4 20,20   # press on canvas pixel (3,4), human path through the pixels, release
type #FF8800                 # the rest of the line, typed with the human cadence
key ctrl+A                   # a chord; `key Enter`
scroll ui:400 0 -3           # wheel notches over a widget
move ui:107                  # move without clicking
wait 400                     # idle time, frames still run
```

The intent runner owns the `Human` and a headless `Session`; it runs frames until the virtual clock passes each event,
so a target is resolved from the frame actually on screen when the intent starts.  An unknown id stops the script with
its line number.  The output is an ordinary recording (section 7), which replays headless and windowed.

## 9. OS-level driver (optional smoke suite)

`src/osinput.rs`, Windows only, behind the cargo feature `os-input` (off by default, never in the shipped feature set)
*and* compiled only with `debug_assertions`: a release build cannot contain it even with the feature on (the module is
`cfg(all(windows, feature = "os-input", debug_assertions))` and the CLI flag is absent otherwise).  It replays a
recording's pointer and key events with `SendInput` (absolute normalised coordinates of the window's client area,
`KEYEVENTF_SCANCODE` keys) while the window records at the shim.

Its limits, which is why it is a smoke test and not the test level:

- it moves the person's real cursor and types into the foreground window: it refuses to start unless the user has been
  idle for 120 s (`GetLastInputInfo`), refuses each key unless the app's window is in the foreground, stops at the
  first unexpected input, and restores the cursor afterwards; runs are a few seconds.  "Unexpected input" is
  detected by `GetLastInputInfo` moving more than 50 ms past the driver's own last `SendInput`; low-level hooks that
  read the `injected` flag would be exact and are the stronger option.  The foreground check and the `SendInput` call are not atomic, so a window that takes
  focus between them receives the key; to bound the damage the driver refuses any recording that holds a `logo`
  modifier, an Alt chord, or `Tab`/`Delete`/`Escape` keys, and any key it has no virtual-key code for, checks the foreground window before every single event (not every frame), and sends keys one event per call;
- not deterministic: the OS coalesces moves, chooses frame boundaries, applies pointer acceleration settings to
  relative moves (absolute moves avoid it), and other windows can take focus;
- it needs an interactive desktop (no service session, no headless CI).
- absolute `SendInput` moves are not a real mouse: Windows reports them to raw input as absolute normalised
  coordinates, so winit's `DeviceEvent::MouseMotion` (egui's `Event::MouseMoved`) carries values such as
  `[1754 27234]` where a real mouse gives small relative counts.  The recorder keeps them as they arrived and the
  replays reproduce them, so the comparison still holds; an app that reads raw motion sees different numbers than
  it would from a hand on a mouse.  Relative moves would fix that at the cost of pointer acceleration.

Usage: `noema-app window --record OUT --os-drive TRACE` (debug build, `--features os-input`).  The window opens at
the trace header's `screen` (and one pixel per point when its `ppp` is 1) so the trace's pixels land where they were
aimed; `--os-drive` without `--record` is refused.  The comparison is the live run's egui log (from its second line:
the first is the frame before the recording starts, open point 9) against `replay OUT` with `--egui-log`, field by
field except `t`/`dt` (the live run's clock is the OS's).

The recorder's prelude takes `system_theme` from the first recorded frame when no theme event has been seen yet:
eframe sets it when it creates the window, not through an event.

## 10. Security of the injection surface

- Injection takes input only from a file named on the command line by the person who starts the app (`--drive`), the
  same authority they already have over the app; there is no IPC, socket or environment variable that injects.  A
  recording cannot grant itself authority: its `grants` header is checked against the command line's grants, as today.
- Recording (`--record`) writes the person's keystrokes, including text typed into fields, and the clipboard text of
  every paste (`clip`), to a file they named; the help text says so.  Nothing records without the flag.  The recording
  is created exclusively (an existing file is not overwritten) and, where the platform has per-user file modes, owner
  only.  The egui log, the screenshots and the transcript of a recorded run carry the same content (typed text,
  pasted text, file paths, `write` contents) and are covered by the same warning.  The shim cannot tell a password
  field from another text field; see section 13 for redaction.
- A recording is an input script, not data: `drop`, `hover` and `pick` lines name paths, and `write` lines carry file
  contents.  A replay applies them with the authority of the command line, never the recording's: a path an app
  opens after a `drop` goes through the same grants as any other open, and a recording's `grants` header is checked
  against the command line's grants as before.  Recordings are replayed only from files the person names; a
  recording from another person is run only after reading it.
- The OS driver is not in release builds (section 9).  Feature unification can switch `os-input` on through another
  crate of the workspace, and a profile can set `debug-assertions = true` in release, so the two cfgs are a
  convenience; the check that counts is a verify step that runs `noema-app --help` and a string search over the
  installed release binary for the driver's flag and strings, and fails when either is present.
- In drive mode real input is dropped (section 5): a replaying window cannot be steered by another user's input either,
  including input that arrives as a `UserEvent` through accessibility (`AccessKitActionRequest`).

## 11. Headless vs windowed

| | headless | windowed |
|---|---|---|
| translation | mirror translator | egui-winit (keys: mirror, spliced) |
| clock | recorded frame times | recorded frame times (raw.time and program clock overwritten) |
| frames | one per recorded frame after `warm N` | one per recorded frame after window-only stages and `warm N`; idempotent hook, frame counted in `output_hook` |
| size / ppp / os | from the recording | window created at the recording's size; ppp, screen rect and os checked |
| clipboard | replay-owned, from `clip` and the program's copies | same (keys are mirrored); real keys read the OS clipboard only outside a drive |
| real input | none | dropped from the first callback, including accessibility actions |
| oracle | transcript + egui log | transcript + egui log + mirror conformance |

## 12. What is built (dependency order)

1. `platform.rs`: `PEvent`, line encoding, `Translator` (mirror).  Unblocks everything.
2. Trace extension (`frame T`, `p ...`, `ppp`), headless `Session` translating platform events; egui log.
3. Window shim (`create_native` + `InputShim`), recorder, drive with key splicing and conformance logging.
4. `human.rs` and `intent.rs`; `noema-app record --intent FILE`.
5. `osinput.rs` (feature-gated) and its CLI flag.
6. Demonstration on Eidovra: an intent script; recorded headless; replayed headless and windowed; logs and transcripts
   compared.

## 13. Open points from review

Problems the review found that this design does not fully close, with the options.

1. **egui's absolute pass count differs between modes.**  A windowed run executes window-only stages (scale and size
   commands, section 5 "Warm-up frames") that headless does not, so `cumulative_pass_nr` and anything keyed on it differ;
   state that depends only on pass content is aligned by the common `warm N` frames.  Options: (a) accept, the egui
   log and transcript are the oracle (chosen here); (b) give the headless session the same stage frames (empty frames
   at `T_0`) so the counts match, at the cost of the headless session knowing how many stages a window needs, which
   can vary with the window's native scale; (c) make the host's own code never read the pass counter, and lint for it.
2. **Multi-pass frames and the host's per-pass work.**  Decided for platform runs (recording and platform drive):
   the window advances the program once per frame (first pass), draws every pass, and dispatches the typed events of
   the last pass from `output_hook`, after all passes, which is exactly what a headless frame does (advance, then
   `run_ui`, then dispatch the last pass's events).  Plain and legacy-driven windows keep their per-pass behaviour.
   The analysis that led there:  `App::ui` can run twice per `update` (egui `max_passes` 2); the
   host's `advance`, `view` and `dispatch` today run in every call.  Events are in pass 0's input only, so a click
   dispatched in pass 0 whose pass is discarded is seen once, but `advance(now)` runs twice.  Options: (a) the host
   runs the program only in the last pass (it learns that from `ctx.will_discard()`), (b) force `max_passes = 1`
   in replay runs, which changes egui's sizing behaviour against live runs, (c) keep as is and rely on the log's pass
   count to expose differences.
3. **Layout-dependent intents across modes.**  An intent recorded headless aims at `Layout.rects` of the headless
   frame; text layout and rects equal the windowed ones only while fonts, ppp and `warm` match, which section 5
   enforces for ppp and screen but not for fonts (egui's default fonts are compiled in, so equal; a user font set
   would not be).  Option: record a hash of `Layout.rects` per frame in the egui log and fail the replay at the first
   differing frame.
4. **Keys are mirrored, not translated by egui-winit, in a windowed drive.**  Conformance (4.4 (1)) compares the mirror
   with egui-winit only for events the test used, and egui-winit cannot be fed a `KeyEvent` at all.  A mirror error on a
   key the suite does not cover would show in both modes alike and go unnoticed.  Options: (a) the vocabulary suite
   covers every key table entry (stated in 4.4 (4)); (b) vendor-free route to build a `KeyEvent` does not exist in winit
   0.30; ask upstream for a public constructor and replace the splice when it lands; (c) on Windows only, post real
   `WM_KEYDOWN` through `SendMessage` to the window, which still depends on the cursor-independent subset of winit's key
   handling and reads `GetKeyState`, so it is rejected for the same reason as option B of 2.1.
5. **Secrets in recordings.**  The shim cannot tell a password field.  Options: (a) a host-side hook: a widget id the
   program marks as secret makes the recorder write `key ... -` with the text replaced by a fixed placeholder for as long
   as that widget has focus, and the recording then replays a different string (so it is not byte-faithful for
   that field); (b) no redaction, a prominent warning and a refusal to record into a path inside a git work tree;
   (c) encrypt the recording.  Chosen for now: warning plus exclusive owner-only creation (section 10).
6. **Real `DeviceEvent::MouseMotion` order against `CursorMoved`.**  winit does not define it, and egui's
   `MouseMoved` order against `PointerMoved` is read by few widgets.  The design keeps the recorded order for live
   recordings and picks `motion` then `cursor` for synthetic ones; if an application is found that depends on the
   other order, the human model gets a per-recording setting.
7. **`noema-app record --script` stays legacy.**  Its egui-level traces carry none of the platform information, so
   they cannot be replayed through the conformance and OS-comparison checks; they go away only when the scripts are
   ported to intents, which is a separate change per script.
8. **macOS and Linux windowed replays.**  The mirror's `cfg` branches for those platforms can only be exercised on
   them (4.4 (4)); no CI for them exists here, so the `os macos|linux` translations are covered by the mirror's unit
   table alone until such a runner is available.
9. **A live recording's first frame.**  The prelude (section 5) describes the state egui-winit already had when
   recording began; the live frame 0 did not receive those events, the replay's frame 0 does.  The egui logs of a
   live run and of its replay are therefore compared from frame 1 on; every later frame must match.
10. **Size and scale changes inside a recording.**  Headless applies a `screen` or `ppp` line inside a frame; a
   windowed drive does not yet resize the window (section 6's `InnerSize` request and hold) and ignores `resize`
   events, so a recording that changes size replays only headless until that is built.
