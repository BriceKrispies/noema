# Native host

Owner: PLAT. Index: [index.md](index.md). Facts and sources: [technology-baseline.md](technology-baseline.md) §3.4, §3.5, §5. Decisions: ADR-0005, ADR-0905 (its pressure source table superseded by ADR-0910, which ADR-0916 supersedes in turn), ADR-0906, ADR-0909, ADR-0916 (pen binding per OS), ADR-0917 (GPU presentation and software adapter), ADR-0918 (durable replacement), ADR-0984, ADR-0992, ADR-0921.

The native host is `eidovra-app-native` (desktop binary, composition root) with `eidovra-platform-native`, `eidovra-store-fs` (PER), `eidovra-jobs` (ARCH), `eidovra-gpu` (REN) and `eidovra-ui` (UI). The headless binary `eidovra-cli` (AUTO) uses `eidovra-platform-native` only for its Files adapter, which executes `WriteFiles` to destinations registered from its arguments (boundary-adapters §5). It has no dialog and no external open, and it opens no window.

## 1. Scope

- Supported targets, operating-system floors and backends: ADR-0906.
- Ownership: `eidovra-platform-native` implements the adapters of [boundary-adapters.md](boundary-adapters.md) §3 for native targets. Nothing in this file adds domain behaviour.

## 2. Windowing and DPI

### 2.1 Window creation

- The event loop and window come from winit 0.30.13 through eframe's native runner (`eframe::run_native`, eframe 0.38.0). One main window per process in version 1; additional document windows are `egui_dock` window surfaces inside that window (ADR-0901, UI owns).
- Initial window: 1440 × 900 logical points, or the last saved size from preferences, clamped to the monitor's work area and never below the minimum.
- Minimum inner size: 1024 × 640 logical points, the value of the UI constants `MIN_WORKSPACE_W` and `MIN_WORKSPACE_H` (ADR-0992). The host sets it before the first frame. Below it, the shell applies the collapse order of ADR-0992; the window is never smaller than the smallest workspace layout.
- Window title, computed by the UI owner's view model from `AppState` and applied by the host every frame (ADR-0984 decision 1, window-and-chrome §2.1):
  - no project open: `Eidovra`;
  - project open: `Eidovra — <project name>`, where an empty project name is shown as `Untitled`;
  - when the project has unsaved changes, ` •` (space and bullet) is appended.
  The browser `document.title` is the same string (browser-host §2.1).
- The window is shown after the first frame is drawn, so there is no blank window at start-up.

### 2.2 DPI

- `pixels_per_point` (egui) equals the window's scale factor reported by winit (`ScaleFactorChanged.scale_factor`).
- On `ScaleFactorChanged` the adapter accepts the suggested inner size unless the UI has stored a size for the new scale; the `InnerSizeWriter` is written only with that stored size.
- Input positions from winit are physical pixels (`CursorMoved.position`). The adapter converts them to logical points by dividing by the scale factor before egui sees them. The conversion is computed in `f64` and rounded to 1/256 point for egui.
- Fractional scale factors (for example 1.25 on Windows) are supported. The raster canvas and every canonical render are independent of the scale factor (ADR-0414).

### 2.3 Pixel-art viewport

The viewport displays canonical output at integer zoom where possible and at fractional zoom only for display (ADR-0414). Display zoom ranges over `[0.0625, 64.0]`; the pixel-perfect integer levels are `1..=64` (rulings-r1 R5.3; the export zoom is REN's `ZoomLevel`). The native GPU path samples with nearest filtering for integer pixel content (REN). The canonical pixel pipeline is integer after the quantization boundary (ADR-0016), so the displayed pixels equal the canonical pixels on every adapter.

## 3. GPU backends

| OS | Backend order | Notes |
|---|---|---|
| Windows 10 22H2 and later, Windows 11 | DX12, then Vulkan | wgpu selects the highest feature level adapter; DX12 needs the Windows SDK runtime only |
| macOS 13 and later (Intel and Apple silicon) | Metal | No Vulkan on macOS in version 1 |
| Linux | Vulkan, then GL | GL is selected only when no Vulkan adapter is present |

- Display server on Linux: the adapter does not choose it. winit's platform default selects the display server of the session (Wayland or X11) and the adapter does not override it; the adapter never sets the winit backend selection by environment variable. The choice is reported in Diagnostics as the winit backend name.
- Backend override: the preference `gpu.backend` (`auto`, `dx12`, `vulkan`, `metal`, `gl`) is read by the adapter at start-up and passed to wgpu as `Backends`. The override is a preference (UI stores it), not an environment variable read by the core.
- Adapter selection: highest-performance adapter, then the preference `gpu.adapter` (index into the adapter list shown in Diagnostics).
- No hardware adapter on any backend of the order: the adapter requests a fallback (software) adapter on the same order with `force_fallback_adapter`. On Windows this is WARP through DX12; on Linux it is llvmpipe or lavapipe through GL or Vulkan (wgpu CI observation, checked by TEST-PLAT-030). macOS has no software adapter in version 1. The software adapter is reported as `GpuAdapterKind::Software` and keeps `CAP-PLAT-GPU` `Available` (ADR-0917, rulings-r1 R5.2).
- No adapter of either kind: the host refuses to start with `err:platform.gpu_unavailable`, shows a native message box with the code and the tried backends, and creates no window (ADR-0909, ADR-0917). `eidovra-headless` remains usable for every command that does not need presentation.
- Device creation uses the adapter's limits, clamped to the design minimums of REN. Device loss follows browser-host §3.3 and §3.4 on both hosts: recreation up to three times; after the third failure the host autosaves through the store, shows `err:platform.gpu_device_lost` in the error panel, and closes the window when the user acknowledges (ADR-0909). The saved project is recovered on the next start.

### 3.1 Presentation configuration (interactive surface)

The interactive surface of the viewport is configured by the host through `eframe::NativeOptions.wgpu_options` (`egui_wgpu::WgpuConfiguration`, egui-wgpu 0.38.0), whose `surface` field is an `egui_wgpu::SurfaceConfig` (docs.rs egui-wgpu 0.38.0, read 2026-12-08). The values below are owned by PLAT, are the same on native and browser hosts, and implement ADR-1064 (ADR-0921):

| Setting | Value | Rule |
|---|---|---|
| `present_mode` | `wgpu::PresentMode::Fifo` | The only mode wgpu guarantees on every backend; never `Immediate` or `Mailbox`, and never an `Auto*` mode, so the mode does not depend on the adapter |
| `desired_maximum_frame_latency` | `Some(1)` | A hint that wgpu clamps to the backend's supported range. The egui-wgpu default is `None`, which wgpu resolves to 2; the host always sets `Some(1)` |
| Texture acquisition | once per frame, at the start of the paint step | The swapchain texture is acquired inside stage S4 of `performance/input-to-photon.md` §1; S4 includes the acquire and ends at the return of `present` (the proxy `t4`) |

The host records the three values in the Diagnostics panel and in the run header of the performance harness (`PresentationConfig { present_mode: "Fifo", desired_maximum_frame_latency: 1 }` as text), read back from the configuration it passed, not from a constant. The rendering section that presents the surface (`rendering/gpu-architecture.md` §6) refers to this section. A different value is a new decision that amends ADR-0921 and ADR-1064. AC-PLAT-036.1 and TEST-PLAT-051 verify it.

## 4. Input devices

### 4.1 Keyboard

- Keys arrive as `egui` key events from winit. The `Mod` modifier resolves to Ctrl on Windows and Linux and Cmd (Super) on macOS (ADR-0497).
- Default keymap: the native profile of ADR-0497. No reserved chords; `Alt` combinations are bound normally.
- Hold keys (Alt, Space, Ctrl with Move) are modal and take priority over press bindings (ADR-0497 §3.1). The modal state is UI state.

### 4.2 Pointer, touch, pen and pinch

winit reports:

- `CursorMoved` (physical position, no pressure), `MouseInput` (state and button, no pressure) for mice and trackpads.
- `WindowEvent::Touch` for touch and, where the OS reports it, pen contacts. winit's page states macOS does not support touch events (technology-baseline §3.4).
- `TouchpadPressure` on Force Touch MacBooks (trackpad pressure only, not pen).
- The touchpad magnify gesture of winit, which the adapter maps to `PinchInput` (types §5): `pos` is the cursor position converted to logical points, `delta` is the gesture's multiplicative factor plus one. The winit event name and its per-OS availability are **not verified** in this session; TEST-PLAT-006 records the events delivered on each N-* host class.

Sample rule: a pointer or pinch input whose logical position is not finite is dropped with an `Effect::Log` record (types §5). A non-finite pressure is handled by §4.3.

### 4.3 Pen pressure, tilt and eraser per OS

The pen binding of each OS is ADR-0916 (rulings-r1 R5.4). Each device uses the first source of its row that is available; the sources are recorded in `type:PointerSourceInfo`.

| OS | Binding mechanism (crate, boundary) | Pressure | Tilt | Eraser end |
|---|---|---|---|---|
| Windows | `WM_POINTER` messages on the window procedure (subclassed), packet from `GetPointerPenInfo`; crate `windows` `=0.101.0` | `pressure / 1024` (`WindowsPointerPen`) | `tiltX`, `tiltY` in degrees (`WindowsPointerPen`) | pen flag `PEN_FLAG_ERASER` |
| macOS | tablet points of `NSEvent` on the window view; crate `objc2-app-kit` `=0.3.2` | `NSEvent.pressure` (`MacOsTabletPoint`) | `NSEvent.tilt` components in −1..+1, times 90 (`MacOsTabletPoint`) | `pointingDeviceType` eraser |
| Linux X11 | XInput2 valuators of the pen device; crate `x11rb` `=0.14.0` | pressure valuator, mapped by the formula below (`X11Xinput2`) | tilt valuators, mapped to degrees by the formula below (`X11Xinput2`) | eraser tool of the device |
| Linux Wayland | `zwp_tablet_v2` on the display connection winit exposes; crate `wayland-protocols` `=0.32.13` | `pressure` (`WaylandTabletV2`) | `tilt` (`WaylandTabletV2`) | tool type eraser |

- A device with no binding (no session source, or a host where the binding cannot start) is `Degraded` for the row it lacks. Its samples carry pressure `1.0` (`PressureSource::Fallback`), tilt `(0.0, 0.0)` with `TiltSource::Fallback`, and `eraser == false`. The UI states "Pen pressure is not available on this device; strokes use full pressure" (CAP-PLAT-PEN), and the tilt and eraser rows state their own messages in `capability-matrix.md`.
- Mouse and trackpad samples carry `NoPressure` and `NoTilt` with `eraser == false`; they are not Degraded.
- Touch contacts (winit `Touch`) carry `PressureSource::Fallback` with pressure `1.0`, `TiltSource::NoTilt` with tilt `(0.0, 0.0)`, and `eraser == false`. Their `PointerSourceInfo.state` is `Degraded`, because no touch pressure binding exists (ADR-0920 §2).
- **X11 valuator mapping (`X11Xinput2`).** At device discovery the adapter reads the `min` and `max` of each pressure and tilt valuator with `XIQueryDevice`, and keeps them in its own table. For a pressure valuator with value `v`: `pressure = clamp((v - min) / (max - min), 0.0, 1.0)`. For a tilt valuator with value `v`: `mid = (min + max) / 2`, `half = (max - min) / 2`, `deg = clamp(((v - mid) * 90.0) / half, -90.0, 90.0)`. Every operation is a correctly rounded IEEE 754 `f64` operation (contracts §10.2) and no result is rounded further. When a valuator is absent or `max <= min`, the device row is `Degraded` with the Fallback values of the bullet above (`PressureSource::Fallback` and `TiltSource::Fallback`). A worked value: with tilt range `[-64, 64]`, `v = 32` gives `45.0` and `v = -64` gives `-90.0` (AC-PLAT-033.3).
- Pressure values are clamped to `[0, 1]`; a non-finite pressure becomes `1.0` with source `Fallback` and an `Effect::Log` record (types §5).
- Pen contacts delivered by `WM_POINTER` are not delivered a second time by winit's touch stream.
- Every binding is verified on a physical pen by the release check of TEST-PLAT-006 (conformance §7). Until that run is recorded in the release notes, the binding of each OS is labelled unverified there; the capability state is unchanged.

### 4.4 Pointer sample

Each native pointer sample carries `phase` (`PointerPhase`), `pos` (logical points), `pressure`, `source`, `tilt` (degrees), `eraser`, `device` (`PointerDeviceId`), `kind` (`PointerKind`: `mouse`, `touch`, `pen`, `trackpad`), and `time_us` (`u64`): the value of the monotonic host pointer clock, in microseconds, read in the winit callback that receives the event. The clock read is the one input-time read of ADR-0920 §5; `time_us` is non-decreasing per device. Phases: winit `MouseInput` Pressed → `Down`, Released → `Up`; `CursorMoved` → `Move`; winit `Touch` Started → `Down`, Moved → `Move`, Ended → `Up`, Cancelled → `Cancel`; the pen messages of §4.3 with `WM_POINTERDOWN` → `Down`, in-contact `WM_POINTERUPDATE` → `Move`, `WM_POINTERUP` → `Up`, loss of capture → `Cancel`. Samples are delivered to the UI in the order the host produced them. A winit `MouseInput` with `MouseButton::Back` or `MouseButton::Forward` is not a pointer sample: it produces a `PointerAuxEvent` (`types.md` §5) with phase `Down` for Pressed and `Up` for Released.

## 5. File dialogs, saves and external open

### 5.1 Dialogs and saves

- `rfd` 0.18.0 provides the open and save dialogs. The adapter calls them on the main thread, which `rfd` requires on macOS. The calls are **synchronous and modal**: the call returns when the user closes the dialog, and while it is open the window is not redrawn and no `Tick` is delivered. The UI issues no command while a dialog is open: it pauses playback before requesting the dialog, and it keeps the request as the only outstanding effect (ADR-0106 order). The core never waits: `transition` returns before the adapter runs, and the dialog result re-enters as `Command::EffectResult`.
- Open: `rfd::FileDialog::new().add_filter(...).pick_file()` with the filters of the request (`type:FileFilter`). The returned `PathBuf` is stored in the adapter's table under a `u64` token. The size is read from metadata before any byte is read; above 512 MiB the adapter returns `err:platform.file_too_large` (types §2). The adapter then reads the bytes and returns them to the core (paths never enter the core, §5.3).
- Save: the size of the request is checked before the dialog opens (`err:platform.file_too_large` above 512 MiB). The adapter then calls `save_file()` with the suggested name and filters and, after a path is returned, writes the bytes atomically as in §5.4.
- A dialog that the user cancels returns `FilePickOutput::Cancelled` (types §2).

### 5.2 External open

- `open::that_detached(url_or_path)` opens an allowed target with the OS default handler. Allowed: `Url` targets with scheme `https` or `mailto`; `RevealFile(FileToken)` reveals the file behind the token in its folder. Any other scheme returns `err:platform.open_external_refused` with no platform call.
- The adapter never runs a program named by a target. `open` is called with URLs or with existing paths only; a `RevealFile` token is resolved through the adapter's table to a path that exists at call time.

### 5.3 Paths never enter the core

The core only sees `FileRef { display_name, token }` (`type:FileRef`). Recent-file lists in the core hold display names and opaque keys: each recent entry's `RecentEntry.locator` is the text `native:<key>`, where `<key>` is the recent key the adapter issued when the entry was added, 1 to 64 characters of `[A-Za-z0-9_-]` (the grammar of `RecentEntry.locator` in `frontend/application-shell/types.md` §4) (`frontend/application-shell/types.md`, DEF-UI-R7-874). The adapter keeps the path of each key in its own table file, `recent-paths.json` (§10.1). Reopening uses the dialog. The core never receives a path, and the probe of §10.1 passes only session tokens. This keeps paths out of project files, command logs and MCP payloads, which satisfies the replay rules and the SEC path rule (`effects-jobs.md` §8). `StoreLocation::Native { token }` values in `cmd:autosave.probe` carry the tokens that the adapter issues, as `persistence/store-api.md` §2 defines the type (ADR-0920 §9).

### 5.4 Atomic save

A native save of a file or of a preferences file (§10) follows the procedure of ADR-0918, which meets the PER durability rule (`persistence/pack-format.md` §4 and `layouts.md` §1) on every OS:

1. Create `<name>.eidovra-tmp` in the same directory and write all bytes.
2. Call `File::sync_all()` on the temporary file. `flush()` does not force data to disk and is never used for durability.
3. Replace the target:
   - Windows: `MoveFileExW(temp, target, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)` through the `windows` crate (`=0.101.0`, technology-baseline §2.2), which returns only after the move is on disk.
   - POSIX (Linux, macOS): `std::fs::rename`, then open the containing directory and call `sync_all()` on it.

A failure of save steps 1 to 3 (the numbered list above, which applies to writes only) removes the temporary file and returns `err:platform.file_write_failed`; the target is never left truncated. The export folder write of `export/compile-pipeline.md` §8 uses the same calls on its staging folder. Rulings-r1 R2.6 routes these writes through `Effect::WriteFiles` (`FileWriteRequest`, types §2).

**Read rule.** A native read of a file the host owns (`host-config.json`, `preferences.json`, `recent-paths.json`) takes these steps in order, labelled here as read steps (a) to (c) so that they are not confused with the save steps above: (a) read the size from metadata and refuse above the file's limit (65,536 bytes for `host-config.json`) before any byte is read; (b) open and read the bytes, where an open or read failure is the unreadable case; (c) decode as strict UTF-8, where invalid UTF-8 is the invalid case. Each failing case yields the file's stated safe value (an empty table for `recent-paths.json`, `false` for `mcp.allow_destructive`) and one `Effect::Log` record with the reason; the file is never written by a read, and no temporary file exists for a read, so the write failure above never applies to it.

## 6. Clipboard

### 6.1 Text

`arboard::Clipboard::set_text` and `get_text`, on the UI thread only (technology-baseline §3.5). Reads and writes return `err:platform.clipboard_unavailable` if the OS refuses access.

### 6.2 HTML

`set_html` writes HTML with a plain-text alternative. HTML is write-only in version 1 (no reader in arboard).

### 6.3 Images

- Write: `set_image` with an `ImageData` built by the adapter from the RGBA8 buffer of the request (`type:ClipboardImage`, width, height, bytes length = 4 × width × height). `ClipboardImage::validate` (types §1) runs first; a mismatch returns `err:platform.clipboard_format_unsupported`.
- Read: `get_image` returns decoded pixels; the adapter normalizes them to RGBA8 with straight alpha and rejects images above 4096 × 4096 with `err:platform.clipboard_image_too_large`.
- The pixel layout that arboard returns was **not verified** in the research session (technology-baseline §3.5); TEST-PLAT-008 checks the round trip of a known 8×8 pattern and fails the build if the layout differs.

### 6.4 Lifetime

The adapter keeps one `Clipboard` for the process on the UI thread. On Linux, the adapter keeps its clipboard object alive while the application runs so the contents remain available to other applications (arboard note on ownership).

## 7. Timers

- `TimerRequest::WakeAt(ts)` is armed through `egui::Context::request_repaint_after(delay)` on the context of the eframe runner, with `delay = ceil(max(0, ts − now))` whole milliseconds, where `now` is the monotonic clock. The eframe runner owns winit's control flow (§2.1), so the adapter never calls `ControlFlow::WaitUntil` itself (runtime.md §5 names the same mechanism). The wake resolution is the event loop's; it is verified by AC-PLAT-018.1, not assumed.
- The runtime receives `Command::App(Tick { now })` at or after the requested time (ARCH). A wake requested in the past has delay `0` and is delivered at the next frame.
- `TimerRequest::Cancel` clears the adapter's pending wake record. A repaint already requested is not withdrawn: its `Tick` carries a later or equal `now`, and the runtime's step count is monotone in `now` (contracts §8), so the late tick changes no result.
- While a synchronous dialog is open (§5.1) no wake is delivered; playback is paused before the dialog opens, so no wake is pending for it.

## 8. Notifications

- Version 1 has no native notification delivery: no notification crate or OS notification API is pinned (technology-baseline §2.2). Every `Notification` is shown by the UI in the in-app notification area, which is the only delivery channel (REQ-PLAT-027; boundary-adapters §3.5).
- Notifications are never the only channel for a result.
- A later ADR that pins a notification crate defines native delivery for each OS and its error code (ADR-0920 §2).

## 9. Headless and MCP hosting

### 9.1 Headless (`eidovra-headless`)

- The headless executable `eidovra-headless` is the only binary target of crate `eidovra-cli` (`automation/cli.md` §1; crate-graph §2.2; rulings-r1 R7.4).
- No window, no eframe, no GPU device unless the command needs rendering. A rendering command that needs the GPU uses the canonical CPU renderer (ADR-0004), so headless runs require no GPU.
- Exit codes and output formats: AUTO.

### 9.2 MCP host

- `eidovra-mcp-host` serves MCP over stdio and localhost HTTP (MCP owner defines transports). The stdio transport uses the process's own standard input and output. The host spawns no child process in version 1.
- The browser pairing server is the `eidovra-host` process, a native build of `eidovra-mcp-host` with the pairing server enabled (build-packaging §1, mcp/hosting.md §4). `eidovra-app-native` and `eidovra-cli` serve MCP in-process without the pairing server.
- The pairing listener and every MCP listener bind `127.0.0.1` only. An address other than `127.0.0.1` is refused before the socket is bound (AC-PLAT-015.2). `::1` is not used in version 1, and this matches mcp/hosting.md §4.

## 10. Filesystem and paths

- Native project storage: `eidovra-store-fs` (PER) writes the pack file or project directory under the path the user chooses, and under the application data directory for autosave (`%APPDATA%\Eidovra` on Windows, `~/Library/Application Support/Eidovra` on macOS, `$XDG_DATA_HOME/eidovra` or `~/.local/share/eidovra` on Linux).
- Preferences directory: the same root, file `preferences.json`, written with the procedure of §5.4.
- Path encoding: UTF-8 only. A path that is not valid UTF-8 on Linux is refused with `err:platform.path_not_utf8`.
- Symbolic links are followed for reads and not followed for writes of the project store.

### 10.1 Start-up probe of recoverable projects

Before the first frame the native host issues one `cmd:autosave.probe` (`persistence/autosave-recovery.md` §4.1, §4.2). It is issued again only from the Home view refresh. Its `locations` list is built by the host in this order, with duplicates removed:

1. **Scratch stores.** The host lists `<std::env::temp_dir()>/eidovra-scratch/` (`persistence/layouts.md` §3.4) with `std::fs::read_dir`, keeps each regular file whose name ends in `.eidovra`, in file-name order. The adapter issues a new session token for each file in its token table and passes `StoreLocation::Native { token }`. A missing folder is an empty listing, not an error, and the folder is never created or deleted at start.
2. **Recent-project entries.** For each entry of the recent list in list order whose `RecentEntry.locator` is `native:<key>` (`<key>` matching `[A-Za-z0-9_-]{1,64}`; the `opfs:<name>` and `handle:<token>` forms are not passed on native hosts) and whose key has a row in `recent-paths.json`, the adapter issues a session token for that row's path and the host passes `StoreLocation::Native { token }`. An entry of any other form, or with no table row, is not passed.
3. **Cap.** The list is cut to `RECOVERY_PROBE_MAX` (64, `autosave-recovery.md` §4.1) so that `err:autosave.probe_too_many` cannot occur. Scratch stores come first, so recent entries are cut first. The number of cut entries is recorded as an `Effect::Log` record (`eff:Log`).

`recent-paths.json` is the adapter's own table in the application data directory (§10). It maps each recent key to its path, is written with the §5.4 procedure, and is read only by the adapter and by this probe. A missing or unreadable table is an empty table. Tokens are session-scoped (types §2), so the tokens of one session are never stored; the table holds keys and paths only. The probe's read-only opens take no lock and write nothing, so a store held by another process is still probed.

### 10.2 Host configuration file and `mcp.allow_destructive`

- **Store.** The host configuration is the file `host-config.json` in the application data root of §10 (the same directory as `preferences.json`). It is separate from `preferences.json`: preferences are UI data that an agent session can reach through `cmd:prefs.set`, and the host configuration is read only by the adapter and is not reachable by any command, tool or effect. No `Effect` variant writes it, and the application writes it in no version-1 code path. A human edits it with a text editor; the native app's Settings shows the current value read-only (UI states the control).
- **Format.** UTF-8 JSON, one object of at most 65,536 bytes whose keys are dotted setting names. Keys of other areas (`pairing.port`, `pairing.origins`, `pairing.token_ttl` of `mcp/hosting.md` §4.2) live in the same object and are validated by their owner; PLAT validates only the file envelope and `mcp.allow_destructive`.
- **Key.** `mcp.allow_destructive`: JSON `true` or `false`; default `false` when the file, the key or the directory is absent.
- **Load path.** `eidovra-app-native`, `eidovra-cli` and `eidovra-host` (§9.2) read the file with the §5.4 read rule (metadata size check, then bytes, then strict UTF-8 decoding; an unreadable file is the `unreadable` case and invalid UTF-8 is the `invalid_json` case) once at process start and again when each new MCP connection is accepted. A value applies to the connections accepted after the read; a session in progress keeps the value it started with. The adapter hands the boolean to the MCP layer as data in the start-up input of the connection, and the core never reads the file (INV-PLAT-005).
- **Validation.** The value is `true` only when the file is valid JSON, the top-level value is an object with no duplicate key, the size is within the limit, and `mcp.allow_destructive` is the JSON literal `true`. Every other case (unreadable file, size over the limit, invalid JSON, duplicate key, a string, a number or `null` in the key) yields `false` and one `Effect::Log` record with the reason (`unreadable`, `too_large`, `invalid_json`, `duplicate_key`, `not_boolean`). No case raises an error to the caller: the safe value is the refusal. The browser host has no such file: MCP for a browser session is served by `eidovra-host` (§9.2), which applies this rule.
- **Citation.** This section is the one location of the store, key, default, load path and validation rule. `mcp/security.md` §3.2 currently names `preferences.json` as the store and must name `host-config.json` of this section (raised as DEF-MCP-R9-555). The refusal itself (`err:permission.denied`, `reason = "destructive_not_allowed"`) is MCP's. AC-PLAT-036.2 and TEST-PLAT-052 verify the load path and the validation.

### 10.3 Build manifest at start

The native process takes its `build_id` from `build-manifest.json` beside its executable, as build-packaging §8.1 defines (reason values "absent", "invalid" and "build_id mismatch"). The value is placed in `CapabilityReport.build_id` before the composition root starts any adapter. The `build-manifest.json` file is read once, at start, and never by a command.

## 11. Limits

| Item | Limit |
|---|---|
| Minimum window | 1024 × 640 logical points (ADR-0992) |
| Single file read or write | 512 MiB |
| Clipboard image | 4096 × 4096 pixels |
| Pointer and pinch inputs queued from winit to the UI | 4096 per frame |
| Worker count | from `std::thread::available_parallelism()`, clamped to 1..=8 (native job pool, ADR-0005) |
| Job step budget (`Run.step_budget`) | 16 steps per batch, the same value as the browser pool (browser-host §7.3); the default of `types.md` §7 |
| Progress cadence | `Progress` is recorded every 16 job steps on native hosts, as on browser hosts (effects-jobs §3.3; rulings-r1 R2.10) |
| Progress in the state hash | excluded: `JobRecord.progress` is session state and `state_hash` covers only the project layer (ADR-1109 §1) |
| Notification message | 512 bytes (UI bound, frontend/application-shell/types.md) |

## 12. Pointer queue overflow

- At a 1 kHz pen sample rate and a 60 Hz frame, a frame carries about 17 samples. The 4096 limit is reached only after the event loop stalls for about 4 seconds.
- When the queue is full the oldest samples are dropped. The drop is not silent: the adapter emits `Effect::Log` with the count, and the UI ends the active stroke at the last delivered sample by issuing the stroke-end command of the owner. The stroke-end command is in the command log, so a replay reproduces the stroke exactly (the drop is recorded as the stroke's end, not as a hidden gap). A test drives one overflow (TEST-PLAT-036).

## 13. Window operations

Title, fullscreen, maximize, restore and inner size are not `Effect` variants. The UI boundary (`eidovra-ui`) emits them each frame as egui `ViewportCommand` values computed from the view model (ADR-0983). They are idempotent: a frame that repeats a command changes nothing, and the host applies the commands after the frame is drawn. The native host executes them through eframe; the browser host executes fullscreen only in a frame for which `navigator.userActivation.isActive` is true (browser-host §9.5). Because they are derived from `AppState` and `UiState` on every frame, no record of them enters the command log.
