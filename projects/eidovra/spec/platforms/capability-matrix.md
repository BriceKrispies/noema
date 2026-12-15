# Platform capability matrix

Owner: PLAT. Index: [index.md](index.md). Types: [types.md](types.md) (`type:CapabilityState`, `type:CapabilityHandling`, `type:CapabilityReport`, `type:CapabilityId`). Errors: [errors.md](errors.md).

Every capability that the application relies on is a row. A row names its native implementation, its browser implementation, and the handling used when the capability is missing on a host. The handling never removes a feature (contracts §13, brief section 2): a missing capability changes the path, the speed, the fidelity or the reach of a feature, and the state is shown to the user. If a feature has no handling in its row, the feature is not shippable. One exception is stated in ADR-0909: the interactive application cannot start without a GPU adapter, and this is a refusal at start, never a silent loss.

## 1. Handling kinds

| Handling | Meaning | Visible to the user |
|---|---|---|
| `Fallback` | Same outcome by another path (for example canonical CPU rendering instead of GPU compute) | Only speed differs; Diagnostics lists the path |
| `Degraded` | Outcome kept, fidelity reduced by a stated amount (for example pen pressure fixed at 1.0) | Capability state `Degraded` with the message in the row |
| `Redirect` | Same command reached through a different UI or file path (for example download instead of a chosen location) | The dialog or menu states the path |
| `HostRequired` | Feature needs the native MCP host or another process; in the browser it is reached through pairing | The panel shows the pairing state |
| `Refuse` | Feature cannot be performed on that host; a typed error is returned and the reason is shown (never silent) | Error code and message; no partial effect |

## 2. States

`type:CapabilityState` is `Available`, `Degraded`, `Unavailable`, or `Pending`. `Pending` is used only for the probes that run before the first frame after start, and it never returns after the first frame. Every change after start is one of `Available`, `Degraded` or `Unavailable`. `Degraded` and `Unavailable` always carry a handling from §1 (INV-PLAT-002). Device loss and recreation (browser-host §3.3) moves CAP-PLAT-CONTEXT to `Degraded` with handling `Fallback` (the viewport shows the last canonical frame) and back to `Available` after a successful recreation; the GPU rows do not use `Pending` for it.

### 2.1 GPU capability probe

At start, `eidovra-gpu` sets the two GPU compute rows from the backend's reported capabilities (`type:GpuCapability`, ADR-1641) before the first frame, so they are `Available` or `Degraded` and never `Pending` after start:

1. CAP-PLAT-GPU-COMPUTE is `Available` when the backend reports `Compute` and `max_compute_workgroups_per_dimension` is at least 1 (on wgpu: the downlevel flag `COMPUTE_SHADERS`). Otherwise it is `Degraded` with handling `Fallback`.
2. CAP-PLAT-GPU-ATOMIC is `Available` when CAP-PLAT-GPU-COMPUTE is `Available`, the backend reports `StorageBuffer` with `max_storage_buffers_per_shader_stage` at least 1, and a probe module declaring a storage buffer of `atomic<u32>` and calling `atomicMax` and `atomicMin` creates a compute pipeline on that adapter without error. Otherwise it is `Degraded` with handling `Fallback`.

The two entries are the platform's report of these facts. They reach the renderer through `CapabilityReport.entries` (types.md §6), not through a new `GpuLimits` field.

### 2.2 GPU backend axis

The GPU backend is the implementation of `type:GpuBackend` (rendering/gpu-architecture.md section 9, ADR-1641) that the host runs the renderer on. The axis is the list of implementations; a second implementation is added as a row here with its own capability report, and the conformance suite runs on each row (`platforms/conformance.md` section 4, TEST-PLAT-080).

| ID | Backend | Hosts | Capabilities reported | Notes |
|---|---|---|---|---|
| GB-WGPU | wgpu, through its WebGPU backend in the browser and its DX12, Vulkan, Metal and GL backends natively | `eidovra-app-web`, `eidovra-app-native`, `eidovra-cli` | the capabilities of §2.1 as the adapter reports them | The only implementation today (ADR-1640 decision 4). Native backend choice is ADR-0906. No WebGL backend exists in the browser build. |

## 3. Matrix

Native = Windows, macOS and Linux as in ADR-0906. Browser = the supported browsers of ADR-1640 decision 2 (WebGPU only).

| ID | Capability | Native implementation | Browser implementation | Missing or limited handling | Owner adapter |
|---|---|---|---|---|---|
| CAP-PLAT-GPU | GPU adapter for the interface and the viewport (presentation) | wgpu on DX12, Vulkan, Metal, GL (ADR-0906); when no hardware adapter exists, a software adapter (WARP through DX12, llvmpipe or lavapipe through GL or Vulkan) on the same order (ADR-0917) | wgpu WebGPU backend only (ADR-1640, ADR-1641); a browser without a WebGPU adapter shows the unsupported page | No hardware or software adapter: `Refuse` at start with `err:platform.gpu_unavailable`; no window or canvas is created (ADR-0909, ADR-0917). A software adapter keeps the row `Available` with `GpuAdapterKind::Software`, because the integer canonical pipeline (ADR-0016) gives the same pixels. Presentation has no CPU path; the CPU fallback of contracts §13 covers feature paths only (rulings-r1 R5.2) | `eidovra-gpu` |
| CAP-PLAT-GPU-COMPUTE | Compute shaders | wgpu compute on all native backends (`DownlevelFlags::COMPUTE_SHADERS` set, §2.1) | WebGPU: available when §2.1 probes it (the backend reports `Compute`, ADR-1641) | State `Degraded` with handling `Fallback` (rulings-r1 R9.4): a host without compute shaders reports the compute-dependent features (the exact GPU visibility passes of REN: atomicMax depth, atomicMin ordinal, shading) `Degraded` and shows canonical CPU output for them, pixel-identical, so only speed differs. Display-only overlays (gizmos, grids) keep the fixed-function pipeline | `eidovra-gpu` |
| CAP-PLAT-GPU-ATOMIC | `u32` storage-buffer atomics in compute passes (`atomicMax` of the 32-bit quantized depth and `atomicMin` of the primitive ordinal, rulings-r1 R9.4, ADR-0429) | wgpu compute with `atomic<u32>` storage buffers on DX12, Vulkan, Metal and GL, available when §2.1 probes it | WebGPU: available when §2.1 probes it (the backend reports `AtomicU32` and `StorageBuffer`, ADR-1641) | State `Degraded` with handling `Fallback`: features A and C of rendering/gpu-capabilities.md have mode `Canonical`; the view is presented from its canonical output with `GpuOutput::Presented.degraded = true` and the status line of rendering/gpu-capabilities.md section 8 (browser-host §3.1). Other features keep the GPU path. Message: "Exact GPU visibility is not available on this device; the view shows canonical output for it." | `eidovra-gpu` |
| CAP-PLAT-GPU-LINEAR | Hardware linear interpolation of vertex attributes | available, not used by the canonical pipeline | absent where the backend does not report `LinearInterpolation` (ADR-1641; on wgpu the downlevel flag `LINEAR_INTERPOLATION`) | `Fallback`: the canonical pipeline interpolates attributes in 32-bit integer arithmetic on every adapter (ADR-0016, REN), so no feature depends on the hardware path; output is identical | `eidovra-gpu` |
| CAP-PLAT-CANVAS | Viewport size larger than the adapter texture limit | window surface size | canvas backing store | `Degraded`: the canvas backing store is clamped to the adapter's `max_texture_dimension_2d` (browser-host §2.1). An oversize canonical view is not drawn on the GPU: its canonical output is presented downscaled by the integer factor `k = ceil(max(width, height) / max_texture_dimension_2d)` with nearest-neighbour sampling, `degraded = true`, status line rule P2 (rendering/gpu-architecture §6); no tiling (REQ-REN-075) | `eidovra-gpu` |
| CAP-PLAT-CONTEXT | Survives GPU loss | device-lost callback | `GPUDevice.lost` (WebGPU device loss, browser-host §3.4) and wgpu device loss on native | `Degraded` with `Fallback` while recreating (last canonical frame shown); after the third failed recreation `Unavailable` with `Refuse`, autosave and error panel (ADR-0909) | `eidovra-gpu` |
| CAP-PLAT-PEN | Pen pressure | `WM_POINTER` pen packets on Windows; `NSEvent` tablet pressure on macOS; XInput2 (X11) or `zwp_tablet_v2` (Wayland) on Linux (ADR-0916) | `PointerEvent.pressure` with `pointerType == "pen"` | `Degraded`: pressure `1.0` with `PressureSource::Fallback` on a device or host without the binding (ADR-0916, rulings-r1 R5.4). Touch contacts never report pen pressure (ADR-0920 §2), so a device with touch and no pen source is Degraded. Message: "Pen pressure is not available on this device; strokes use full pressure." | `eidovra-platform-native`, `eidovra-platform-web` |
| CAP-PLAT-PEN-TILT | Pen tilt | the same pen bindings as CAP-PLAT-PEN, tilt fields (`tiltX`, `tiltY`; `NSEvent.tilt`; tilt valuators; `zwp_tablet_v2` tilt) | `PointerEvent.tiltX` and `tiltY` with `pointerType == "pen"` | `Degraded`: tilt `(0.0, 0.0)` with `TiltSource::Fallback`. Message: "Pen tilt is not available on this device; strokes use no tilt." | `eidovra-platform-native`, `eidovra-platform-web` |
| CAP-PLAT-PEN-ERASER | Pen eraser end | `PEN_FLAG_ERASER` on Windows; the eraser pointing device on macOS; the eraser tool of XInput2 or `zwp_tablet_v2` on Linux (ADR-0916) | `PointerEvent.button == 5` or `buttons` bit 32 during contact | `Degraded`: `eraser` is `false` for every sample; the eraser end paints as the tip. Message: "The pen eraser end is not reported on this device; the eraser end acts as the pen tip." | `eidovra-platform-native`, `eidovra-platform-web` |
| CAP-PLAT-POINTER | Mouse and touch input | winit events | DOM pointer events | none needed; both hosts deliver the same `PointerSample` | both |
| CAP-PLAT-POINTER-AUX | Mouse Back and Forward buttons (X1, X2) as input | winit `MouseInput` with `MouseButton::Back` and `Forward` (native-host §4.4) | DOM pointer events with `button` 3 and 4 and `preventDefault` of the five events of browser-host §8.1 | `Degraded` where the host cannot cancel the history navigation or the mouse reports no such buttons: the bindings of the keymap still work where the event arrives | both |
| CAP-PLAT-DESKTOP-PICK | Read one pixel of the desktop outside the application window, on a user gesture (`Effect::SampleDesktopPixel`) | Windows: the screen device context read of the pixel under the cursor; macOS: the display image read under the Screen Recording permission; Linux X11: `XGetImage` of the root window; Linux Wayland: the `org.freedesktop.portal.Screenshot` `PickColor` request. The platform runs the pick as one gesture (an overlay or the operating system's picker) and returns one colour or `Cancelled`; it never returns more than one pixel and never stores an image | none: a browser has no read of other applications' pixels | `Available` on a native host whose permission is granted. Where the operating system asks for a permission and it is not granted, the state is `Unavailable` with `Refuse` (`err:platform.capability_unavailable`, capability `CAP-PLAT-DESKTOP-PICK`); in the browser the state is `Unavailable` with `Refuse` always. The in-window pick (`Effect::SampleWindowPixel`) needs no capability. Use needs the preference `color.pick_desktop` (default off, `classic/part-d-preferences.md` §1.4) | `eidovra-platform-native` |
| CAP-PLAT-PINCH | Pinch zoom gesture | winit touchpad magnify gesture (native-host §4.2) | Safari `gesturechange`; other browsers deliver `wheel` with `ctrlKey` | `Fallback` on browsers without `gesturechange`: `ctrlKey` wheel zooms the viewport the same way, with the delta of `wheel` (browser-host §8.3) | `eidovra-platform-native`, `eidovra-platform-web` |
| CAP-PLAT-DPI | Display scale | winit `ScaleFactorChanged` | `devicePixelRatio` | none needed | both |
| CAP-PLAT-THREADS | Parallel jobs | native thread pool (ADR-0005) | module Web Workers (ADR-0912) | Browser, when no worker is Ready after the start timeout: `Fallback` to a main-thread run of at most 4 job steps per frame, state `Degraded` (browser-host §7.5). The output is byte-equal (INV-PLAT-006) | `eidovra-jobs` |
| CAP-PLAT-MEMORY | Memory ceiling | OS memory, no fixed budget in version 1 | browser-host §4.1 owns the numbers: 3 GiB main instance, 1 GiB per job or store worker, 8 GiB total (ADR-1642) | `Refuse`: `err:platform.memory_exhausted` before growth (browser-host §4.2) | `eidovra-platform-web`, budget helper |
| CAP-PLAT-STORE | Durable project store | `eidovra-store-fs` files | `eidovra-store-opfs` on OPFS | `Refuse` with `err:platform.storage_unavailable`; then `Redirect`: download-on-save (browser-host §5). A project already open in another tab: `err:store.locked` (PER), refused with the in-page message (browser-host §5) | `eidovra-store-fs`, `eidovra-store-opfs` (PER owns the stores) |
| CAP-PLAT-PERSIST | Storage persistence against eviction | not applicable | `navigator.storage.persist()` | `Degraded`: the Diagnostics panel shows the denial; no save is refused | `eidovra-platform-web` |
| CAP-PLAT-FILE-OPEN | Open a file chosen by the user | `rfd` open dialog | File System Access open, else file input | `Redirect` on the fallback path; same bytes delivered | `eidovra-platform-native`, `eidovra-platform-web` |
| CAP-PLAT-FILE-SAVE | Save to a chosen location | `rfd` save dialog, atomic write (native-host §5.1) | File System Access save, else download | `Redirect`: the save dialog shows "The browser chooses the download folder" | both |
| CAP-PLAT-CLIP-TEXT | Clipboard text | arboard | `navigator.clipboard.writeText` / `read` with gesture | `Refuse` on denied read with message; paste via the canvas `paste` event is the `Redirect` | both |
| CAP-PLAT-CLIP-IMAGE | Clipboard image | arboard RGBA8 | `ClipboardItem` `image/png` | `Refuse` with `err:platform.clipboard_format_unsupported`; `Redirect` to download | both |
| CAP-PLAT-CLIP-HTML | Clipboard HTML (write) | arboard `set_html` | `text/html` in `ClipboardItem` | `Degraded`: plain text only | both |
| CAP-PLAT-EXTERNAL-URL | Open an https or mailto URL | `open` crate | `window.open(url, "_blank", "noopener")` for https; a temporary anchor click for mailto; both only under the gesture rule of browser-host §9.5 (`navigator.userActivation.isActive`) | none needed; a blocked open shows the URL in the in-app area (`Redirect`) | both |
| CAP-PLAT-EXTERNAL-REVEAL | Reveal a file in its folder | `open` with the parent folder | not available | `Refuse` with `err:platform.external_unsupported`; the file is offered as a download instead (`Redirect`) | both |
| CAP-PLAT-NOTIFY | System notification | no native delivery in version 1 (native-host §8) | in-app notification area only | `Degraded`: the in-app area carries every notification, and `NotifyAdapter::deliver` makes no platform call (boundary-adapters §3.5, ADR-0920 §2) | both |
| CAP-PLAT-SCREEN-READER | Assistive technology tree | AccessKit through egui (ADR-0980): `Available` on Windows and macOS; `Degraded` on Linux until verified | Browser row `CAP-PLAT-SCREEN-READER` state `Degraded`, handling `Degraded`: eframe `web_screen_reader` (ADR-0979) stays `Degraded` until PLAT pins an eframe version with a verified AccessKit web adapter (rulings-r1 R7.11); no DOM bridge is wired. Verification record: the no-DOM-bridge claim and the `web_screen_reader` behaviour are recorded as stated and **not verified** against the pinned egui 0.38.0 and eframe 0.38.0 (technology-baseline §3.2: the eframe WebOptions page returned HTTP 404; the community bridge is documented against egui 0.36 only). TEST-PLAT-004 records the actual behaviour at build time | `Degraded` on Linux and on browsers, with the message "Screen reader support is limited on this platform. Keyboard operation is unaffected." shown in Diagnostics (REQ-UI-600, AC-UI-603.2) | `eidovra-platform-native`, `eidovra-platform-web` |
| CAP-PLAT-TIMER | Timed wake-up | `egui::Context::request_repaint_after` on the eframe runner (native-host §7) | `setTimeout`, delays rounded up to whole milliseconds (browser-host §11.3) | `Degraded` precision for playback only; the timer's own requirement covers tolerance (REQ-PLAT-018) | both |
| CAP-PLAT-FULLSCREEN | Fullscreen viewport | winit fullscreen | Fullscreen API (transient activation) | `Refuse` with `err:platform.fullscreen_refused`; native: the window is maximized instead (`Redirect`); browser: an in-app notice, canvas size unchanged (`Redirect`, browser-host §9.3) | both |
| CAP-PLAT-RESERVED-KEYS | Use of `Mod+N`, `Mod+T`, `Mod+W` and other browser chords | every chord available | reserved by the browser (browser-host §9.1) | `Redirect`: browser alternative chords | `eidovra-platform-web` (keymap profile) |
| CAP-PLAT-PROCESS | Spawn a process (MCP stdio, external tool) | native only | not available | `HostRequired`: browser pairing with the native MCP host; no process spawned by the page | `eidovra-mcp-host` |
| CAP-PLAT-MCP-LOCAL | MCP served over localhost | `eidovra-host` and `eidovra-mcp-host` listen on `127.0.0.1` (mcp/hosting.md §4) | `eidovra-mcp-bridge` WebSocket client | `HostRequired` when no host is running: the browser stays fully usable, MCP shows "not paired" | `eidovra-mcp-host`, `eidovra-mcp-bridge` |
| CAP-PLAT-FS-PATHS | Filesystem paths visible to the core | never; tokens only (native-host §5.3) | never; tokens only | not applicable: paths never reach the core on either host | both |
| CAP-PLAT-UNLOAD | Warn before losing unsaved work | window close request with confirmation | `beforeunload` while dirty (browser-host §11.5) | `Redirect`: autosave to store on the timer | both |
| CAP-PLAT-OS-FLOOR | Supported OS or browser | ADR-0906 | ADR-1640 decision 2 | `Refuse` at start with `err:platform.os_unsupported` or `err:platform.browser_unsupported`; the browser case shows the unsupported page (ADR-1640 decision 3) | both |
| CAP-PLAT-LINEAR-SHADER | Storage buffers in shaders | available | absent where the backend does not report `StorageBuffer` (ADR-1641) | `Fallback`: textures for all per-element data (REN) | `eidovra-gpu` |

## 3.1 Headless profile (`eidovra-cli`)

`PlatformProfile::Headless` has no window, no pointer, no clipboard and no notification. Each row has one headless state. Every row ID of §3 appears exactly once in `CapabilityReport.entries` for the headless profile (AC-PLAT-022.2).

| ID | Headless state | Handling and reason |
|---|---|---|
| CAP-PLAT-GPU, CAP-PLAT-GPU-COMPUTE, CAP-PLAT-GPU-ATOMIC, CAP-PLAT-GPU-LINEAR, CAP-PLAT-CANVAS, CAP-PLAT-CONTEXT, CAP-PLAT-LINEAR-SHADER | `Unavailable` | `Fallback`: canonical CPU rendering for commands that render (ADR-0004); no GPU is requested unless a command asks for it |
| CAP-PLAT-PEN, CAP-PLAT-PEN-TILT, CAP-PLAT-PEN-ERASER, CAP-PLAT-POINTER, CAP-PLAT-PINCH, CAP-PLAT-DPI, CAP-PLAT-SCREEN-READER, CAP-PLAT-FULLSCREEN, CAP-PLAT-RESERVED-KEYS, CAP-PLAT-UNLOAD | `Unavailable` | `Refuse`: no window or input device; any effect of these kinds returns `err:platform.capability_unavailable` |
| CAP-PLAT-CLIP-TEXT, CAP-PLAT-CLIP-IMAGE, CAP-PLAT-CLIP-HTML | `Unavailable` | `Refuse`: `err:platform.capability_unavailable` (no Clipboard adapter in `eidovra-cli`, boundary-adapters §5) |
| CAP-PLAT-NOTIFY | `Unavailable` | `Refuse`: `err:platform.capability_unavailable` is returned to the effect; AUTO prints the notification text in the command output |
| CAP-PLAT-FILE-OPEN | `Unavailable` | `Refuse`: `PickFile` returns `err:platform.capability_unavailable`; no dialog exists, and the CLI takes input paths from its arguments (AUTO) |
| CAP-PLAT-FILE-SAVE | `Available` | the Files adapter executes `WriteFiles` to a destination token that the CLI registers from its `--out` argument; an unregistered token returns `err:platform.file_handle_expired`; `PickDirectory` returns `err:platform.capability_unavailable` (boundary-adapters §5, ADR-0920 §4) |
| CAP-PLAT-EXTERNAL-URL, CAP-PLAT-EXTERNAL-REVEAL | `Unavailable` | `Refuse`: `err:platform.capability_unavailable` |
| CAP-PLAT-TIMER | `Available` | no PLAT timer adapter exists in this profile. The runtime loop serves a `WakeAt` itself (`recv_timeout(next_wake)`, runtime.md §6.3), so no `Effect::Timer` is refused (ADR-0920 §4) |
| CAP-PLAT-THREADS | `Available` | native thread pool |
| CAP-PLAT-MEMORY | `Available` | OS memory |
| CAP-PLAT-STORE | `Available` | `eidovra-store-fs` |
| CAP-PLAT-PERSIST | `Unavailable` | `Degraded`: browser storage does not exist on the CLI; the CLI never requests persistence, and the row reports the reason |
| CAP-PLAT-PROCESS | `Unavailable` | `HostRequired`: the CLI spawns no process for MCP; MCP runs in `eidovra-host` or in the CLI's own stdio server, which spawns nothing |
| CAP-PLAT-MCP-LOCAL | `Available` | the CLI serves MCP over stdio and localhost through `eidovra-mcp-host` (mcp/hosting.md) |
| CAP-PLAT-FS-PATHS | `Available` | not applicable: paths are not visible to the core on any profile |
| CAP-PLAT-OS-FLOOR | `Available` | ADR-0906 checked at start |


## 3.2 Native desktop report

The report of the native Windows profile (`PlatformProfile::NativeWindows`, ADR-0906) on a host that has a hardware DX12 adapter with compute shaders, restated from the Native column of section 3 and the probe of section 2.1. Every row ID of section 3 appears once, in ID order (`types.md` section 6). A row whose Native column names an implementation and states no native limitation is `Available` with an empty reason. `CAP-PLAT-GPU` is `Available` with `GpuAdapterKind::Hardware`; the two compute rows are `Available` because the DX12 adapter sets `DownlevelFlags::COMPUTE_SHADERS` and the limits of `gpu_limits.desktop` are at least 1 (section 2.1). `CAP-PLAT-NOTIFY` is `Degraded` with handling `Degraded`: version 1 has no native delivery (native-host section 8). `CAP-PLAT-PERSIST` has Native implementation "not applicable" and is `Available`. The three pen rows are `Available` because Windows delivers `WM_POINTER` pen packets (ADR-0916); a host without a pen reports the same, since the row describes the binding. `build_id` is the 32 bytes the build manifest supplies at start (`build-packaging.md` section 8.1), which this pure value cannot read, so it holds 32 zero bytes (ledger WG-6730, row 3). The rows' other choices are in ledger WG-6730, rows 4 to 6.

```noema capability_report.native_windows
def capability.available :: str -> capability_entry.
capability.available(Id) := CapabilityEntry(CapabilityId(Id), Available(), None(), "").

def capability.degraded :: str -> capability_handling -> str -> capability_entry.
capability.degraded(Id, Handling, Reason) := CapabilityEntry(CapabilityId(Id), Degraded(), Some(Handling), Reason).

def capability.no_entries :: array(capability_entry).
capability.no_entries := array.empty().

def capability.with :: array(capability_entry) -> capability_entry -> array(capability_entry).
capability.with(Entries, Entry) := array.push(Entries, Entry).

def capability.native_windows_entries :: array(capability_entry).
capability.native_windows_entries :=
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.with(
    capability.no_entries,
    capability.available("CAP-PLAT-CANVAS")),
    capability.available("CAP-PLAT-CLIP-HTML")),
    capability.available("CAP-PLAT-CLIP-IMAGE")),
    capability.available("CAP-PLAT-CLIP-TEXT")),
    capability.available("CAP-PLAT-CONTEXT")),
    capability.available("CAP-PLAT-DPI")),
    capability.available("CAP-PLAT-EXTERNAL-REVEAL")),
    capability.available("CAP-PLAT-EXTERNAL-URL")),
    capability.available("CAP-PLAT-FILE-OPEN")),
    capability.available("CAP-PLAT-FILE-SAVE")),
    capability.available("CAP-PLAT-FS-PATHS")),
    capability.available("CAP-PLAT-FULLSCREEN")),
    capability.available("CAP-PLAT-GPU")),
    capability.available("CAP-PLAT-GPU-ATOMIC")),
    capability.available("CAP-PLAT-GPU-COMPUTE")),
    capability.available("CAP-PLAT-GPU-LINEAR")),
    capability.available("CAP-PLAT-LINEAR-SHADER")),
    capability.available("CAP-PLAT-MCP-LOCAL")),
    capability.available("CAP-PLAT-MEMORY")),
    capability.degraded("CAP-PLAT-NOTIFY", Degraded(), "No native notification delivery in version 1; the in-app area carries every notification.")),
    capability.available("CAP-PLAT-OS-FLOOR")),
    capability.available("CAP-PLAT-PEN")),
    capability.available("CAP-PLAT-PEN-ERASER")),
    capability.available("CAP-PLAT-PEN-TILT")),
    capability.available("CAP-PLAT-PERSIST")),
    capability.available("CAP-PLAT-PINCH")),
    capability.available("CAP-PLAT-POINTER")),
    capability.available("CAP-PLAT-PROCESS")),
    capability.available("CAP-PLAT-RESERVED-KEYS")),
    capability.available("CAP-PLAT-SCREEN-READER")),
    capability.available("CAP-PLAT-STORE")),
    capability.available("CAP-PLAT-THREADS")),
    capability.available("CAP-PLAT-TIMER")),
    capability.available("CAP-PLAT-UNLOAD")).

def capability_report.native_windows :: capability_report.
capability_report.native_windows :=
    CapabilityReport(NativeWindows(), array.tabulate(32, I, 0), Dx12(), Hardware(), capability.native_windows_entries).
```

## 4. Rules that apply to every row

1. A row with `Refuse` names the error code in its `errors.md` entry. A refusal produces no partial effect (the command's transaction or effect list is not executed).
2. A row with `Degraded` shows its state in the Diagnostics panel and in the control that depends on it.
3. A row marked `Fallback` must have a conformance test that runs the fallback path and compares its output with the primary path within the tolerance the owner states (`conformance.md` §5).
4. The browser column never names a capability that the supported browsers of ADR-1640 decision 2 lack without giving its handling.
5. New capabilities are added as rows by a PLAT edit, with all five columns filled and a §3.1 headless state. A capability without a handling is a deficiency.

## 5. Constructor tests of the criteria

The constructors `Degraded`, `Fallback` and `None` each belong to more than one type (`CapabilityState` and `CapabilityHandling`; `PressureSource` and `TiltSource`; `Option` and `GpuBackendName`). A comparison `X == Degraded()` gives the constructor no expected type, so the criteria of `requirements.md` test them through these functions, whose parameter types fix the type of the constructor.

```noema capability.constructor_tests
def capability.state_is_degraded :: capability_state -> bool.
capability.state_is_degraded(S) := case(S, [ Degraded() => true, Pending() => false, Available() => false, Unavailable() => false ]).

def capability.handling_is_degraded :: option(capability_handling) -> bool.
capability.handling_is_degraded(H) := case(H, [ Some(X) => case(X, [ Degraded() => true, Fallback() => false, Redirect() => false, HostRequired() => false, Refuse() => false ]), None() => false ]).

def capability.has_handling :: option(capability_handling) -> bool.
capability.has_handling(H) := case(H, [ Some(_) => true, None() => false ]).

def capability.pressure_is_fallback :: pressure_source -> bool.
capability.pressure_is_fallback(P) := case(P, [ Fallback() => true, _ => false ]).

def capability.tilt_is_fallback :: tilt_source -> bool.
capability.tilt_is_fallback(T) := case(T, [ Fallback() => true, _ => false ]).
```
