# P8 runtime port: inventory, plan and the window and input slice (WG-6286)

Parent: WG-6276 (P8, port nyn's C runtime and executors into Noema definitions). This note is the
inventory that WG-6286 requires before any port, the general interface the slice adds, and the
plan the remaining P8 milestones follow. Line numbers refer to `C:/dev/rho/executors/effect/`
(read only) and to this worktree.

## 1. Inventory of nyn's window and input executor

Source: `executors/effect/nyn_effects.c` (10,202 lines in all). The window section runs from
about line 8415 to 9310 and the input section from about 9297 to 10202. Both are `static` functions
of that one translation unit; no other nyn file calls them except through the family table.

### 1.1 Protocol served

The window family (code 3, `NYN_PROGRAM_FAMILY_WINDOW`) and the input family (code 2,
`NYN_PROGRAM_FAMILY_INPUT`) are rows of `nyn_program_families` (`nyn_effects.c:7877`). The wire
protocol is documented in `executors/effect/nyn_effects.h:1518-1576` (window) and
`nyn_effects.c:9370-9470` (input). The envelope is a `nyn_program_envelope` (family, kind,
identity, payload range); the reply or event is a `nyn_program_queue` entry.

| Family / kind | Direction | Payload | Handler |
|---|---|---|---|
| window 0 `OPEN` | command | u32 w, u32 h, UTF-8 title | `nyn_window_open` 8931 → `OPENED` (3) with u64 handle, 0 on refusal |
| window 1 `SET_TITLE` | command | u64 handle, title | `nyn_window_set_title` 8981 → `ANSWERED` (4) |
| window 2 `CLOSE` | command | u64 handle | `nyn_window_close` 9001 → `ANSWERED` (4) |
| window 8 `PRESENT_PIXELS` | command | handle, w, h, BGRA rows (inline, 64 KB cap) | `nyn_window_present` 9082 → `PRESENTED` (9) |
| window 10 `PRESENT_PIXELS_REF` | command | handle, w, h, descriptor to program storage | same, `nyn_window_present_reply` 9161 |
| window 5 `RESIZED` | event | u64 handle, client w, h | emitted from `WM_SIZE` (8722 procedure) |
| window 6 `CLOSE_REQUESTED` | event | u64 handle | `WM_CLOSE`; the window is not destroyed |
| window 7 `FOCUS` | event | u64 handle, u8 gained | `WM_SETFOCUS` / `WM_KILLFOCUS` |
| input 0x10 `CAPTURE_CURSOR` | command | u32 mask (bit 0 confine) | `nyn_input_capture` 10094 → `CAPTURE_ANSWERED` (0x12) |
| input 0x11 `SHOW_CURSOR` | command | u32 mask (bit 0 visible) | `nyn_input_show` 10120 → `SHOW_ANSWERED` (0x13) |
| input 0x14 `POINTER_CAPTURE` | command | u32 state: none 0, follow focus 1, input sink 2, captured 3 | `nyn_input_pointer_set` 10136 → `POINTER_CAPTURE_ANSWERED` (0x15) |
| input 1 `KEY` | event | u32 VK code, u8 down | `WM_INPUT` via `nyn_input_raw` 9904 |
| input 2 `MOUSE_MOVE` | event | i32 dx, i32 dy (summed per step) | `nyn_input_flush_move` 9642 |
| input 3 `MOUSE_BUTTON` | event | u8 button, u8 down | `nyn_input_button` 9656 |
| input 4 `PAD` | event | XINPUT_STATE per slot | `nyn_input_poll_pads` 9964 (program thread) |
| input 5 `WHEEL` | event | i32 delta | `nyn_input_wheel` 9682 |
| input 6 `CLIENT_PRESS` | event | u8 button | `WM_LBUTTONDOWN` and friends, client area only |
| input 7 `POINTER_AT` | event | u64 handle, i32 x, i32 y | `nyn_input_report_position` 9771 |

Replies: `WINDOW_ANSWER_*` (DONE 0, NO_SUCH_WINDOW 1, REFUSED 2) and `INPUT_ANSWER_*` (DONE 0,
NO_WINDOW 1, REFUSED 2). Window handles are `(generation << 8) | (slot + 1)`, 8 slots, titles up to
256 bytes, edges up to 16,384 pixels (`nyn_effects.c:8406-8409`). The event queue holds
`NYN_WINDOW_QUEUE_EVENTS` entries with a `NYN_WINDOW_INPUT_LIMIT` reserve and counts dropped
events (`nyn_window_dropped_events`, 8508).

Consumers outside the section: `nyn_effect_device_present.h` (Vulkan surface from the HWND, via
`nyn_window_native_of`, `nyn_window_instance_of`, `nyn_window_open_for_device`,
`nyn_window_close_for_device`), and `nyn_effect_device_present.h`'s presentation path. The Vulkan
device executor therefore depends on the window section; a Noema window executor has to offer the
same HWND and instance to it, or the device family moves with it (P8 milestone, section 4).

### 1.2 Threads

One window thread (`nyn_window_thread_main` 8818) owns every window and pumps messages all the
time. Commands reach it as `nyn_window_call` posted with `NYN_WINDOW_WM_CALL` and answered by an
event (`nyn_window_run` 8888). Input state lives on that thread (`nyn_input_*` globals from 9569).
`nyn_program_poll` (9355) runs the per-step part on the program thread.

### 1.3 Win32 calls

From the section (counts are call sites in lines 7750-10202):

- Window: `RegisterClassExW`, `CreateWindowExW` (3), `AdjustWindowRect`, `ShowWindow`,
  `DestroyWindow`, `SetWindowTextW`, `DefWindowProcW`, `GetModuleHandleW`, `LoadCursorW`,
  `PostMessageW`, `PeekMessageW`, `TranslateMessage`, `DispatchMessageW`,
  `MsgWaitForMultipleObjectsEx`, `CreateThread`, `CreateEventW`, `SetEvent`, `WaitForSingleObject`.
- Geometry and pointer: `GetClientRect` (5), `ClientToScreen` (3), `ScreenToClient` (2),
  `GetCursorPos` (2), `ClipCursor` (6), `ShowCursor` (4), `GetForegroundWindow` (4).
- Raw input: `RegisterRawInputDevices` (3), `GetRawInputData` (2), message `WM_INPUT`.
- XInput: `LoadLibraryA`, `LoadLibraryW`, `GetProcAddress` (xinput1_4.dll and fallbacks).
- Presentation: `GetDC`, `ReleaseDC` (GDI blit for `PRESENT_PIXELS`), `QueryPerformanceCounter`.
- Not used anywhere in the section: `SetProcessDpiAwareness`, `SetProcessDpiAwarenessContext`,
  `GetDpiForWindow`, `MonitorFromWindow`, `GetMonitorInfoW`, `WM_DPICHANGED`,
  `WM_ENTERSIZEMOVE` / `WM_EXITSIZEMOVE`, `WM_GETMINMAXINFO`, `SystemParametersInfoW`
  (work area), `GetWindowPlacement` / `SetWindowPlacement`. Grepping `nyn_effects.c` for DPI finds
  nothing.

### 1.4 Root causes of the reported symptoms

Each symptom is traced to the code, so the Noema design fixes the cause and not the symptom.

1. **Window opens half off-screen.** `nyn_window_open` (8931) calls `CreateWindowExW` with
   `CW_USEDEFAULT` for position and the frame-adjusted size, then `ShowWindow`. The process is
   DPI-unaware, so Windows lays the window out in virtualised pixels and scales it, and nothing
   clamps the rectangle to the monitor's work area or restores a saved placement. On a 4096x1152
   logical desktop at 125 % the cascade position and the unscaled size overrun the visible area.
2. **Snaps back when dragged.** `nyn_input_hold` (9826) re-asserts `ClipCursor` to a 16-pixel square
   at the client centre on every `nyn_input_track` call (9826 via 10056), and `nyn_input_track` runs
   on `WM_MOVE`, `WM_SIZE`, `WM_SETFOCUS` and every service step (8722, 10074). While the title bar
   is dragged the system runs a modal move loop that dispatches `WM_MOVE` but not the program's
   step, and the clip is re-asserted at the old centre each message, so the pointer and the window
   fight. Nothing handles `WM_ENTERSIZEMOVE` / `WM_EXITSIZEMOVE`, so the clip is never released for
   the duration of the drag.
3. **No release key.** Capture ends only on a program command, focus loss, or a step that finds the
   window not foreground (9854, 10074). Esc is not read anywhere, and there is no Alt+Enter.

## 2. The Noema-native host interface (general, in core)

Core (`Noema/Authority/Host.lean`, `NoemaShell/Rt.lean`, the C backend in `codegen/`) gains only
general capabilities: a windowing and input vocabulary of host effect operations under the
`host.` prefix, with the same default-deny authority as the existing console and filesystem kinds.
Nothing in it names nyn's envelope, its families or its byte layout. The nyn-specific adapter
(the envelope and reply encoding of section 1.1) lives in `plugins/nyn`.

### 2.1 Operations

Each operation is a `host.*` effect with a closed signature (`Noema.Authority.Kind.decl`). Subjects
are unscoped for now: a window is named by a handle the runtime issues, and the runtime refuses
a stale handle as a host error (the run ends with its structured outcome), not as an authority question.

| Operation | Argument | Answer | Meaning |
|---|---|---|---|
| `host.window.open` | `WindowOpen(title, width, height)` | int handle (0 refused) | create a window at a placement chosen by the policy (section 3) |
| `host.window.close` | int handle | unit | destroy the window |
| `host.window.title` | `WindowTitle(handle, title)` | unit | set the title |
| `host.window.place` | `WindowPlace(handle, x, y, width, height, style)` | unit | move and size the window to an outer rectangle the policy computed; style 0 overlapped frame, 1 borderless (WS_POPUP) |
| `host.window.info` | int handle | `WindowInfo` record of 16 integers (section 3.1) | facts the placement and DPI policy reads |
| `host.input.capture` | `InputCapture(handle, mode)` | unit | apply a pointer capture state (mode: none, confined, held) |
| `host.input.show` | bool | unit | show or hide the cursor |
| `host.input.poll` | unit | str (events, one per line, section 2.3) | drain the event stream: keys, presses, raw moves, wheel, focus, resize, close request, move/size loop begin and end, DPI change |

The event stream is text (UTF-8, one event per line) so that the kernel's `Lit` values need no
binary payload. Facts are a typed record, not text, so that policy reads fields and not strings.
Window pixels are out of slice 1 (section 8).

### 2.2 Authority

`Kind` (in `Noema/Authority/Host.lean`) gains `windowOpen | windowClose | windowTitle | windowPlace |
windowInfo | inputCapture | inputShow | inputPoll` with C-runtime kind codes 14 to 21, after the network
and tool kinds (10 to 13, refused by the backend), so that codes 0 to 9 keep their meaning (the C
backend's `kindCode`, `NoemaTests/CBackend.lean`, is the code table). Every new kind is default-denied: `authorize` denies it unless the run's
effective authority (requested, permitted and granted, `Noema/Authority/Policy.lean`) covers it. No
program constructs a policy, so a program cannot grant itself a window. The sandboxed run's manifest
lists the window kinds with the same four-way split as the others.

Window and input operations are never network-like, so `hostPlan` (`Noema/Backend/Host.lean`) decides
them exactly as it decides the filesystem kinds, and `hostPlan_none` (no request reaches the host
under empty authority) holds for them unchanged.

### 2.3 The C shim

`codegen/runtime/noema_win.c` is the one OS-facing file of the slice. It is mechanism only: it creates
and destroys windows, moves them, reads facts (monitor work area, DPI, placement, client size),
registers raw input, clips and hides the cursor when told, and turns window messages into the text
events above. It makes no placement, DPI or capture decision. It is listed in the trusted base
(`docs/SECURITY.md`, section "Windows and input"). Its size is in section 3.4.

## 3. Windows conventions as Noema policy

Policy is Noema definitions in `Noema/Host/WindowPolicy.lean` (`Noema.Host.Window.defs`), written
in the named construction vocabulary of `Noema.Build.Named`. They are type-checked, lowered and
compiled to C by Noema's backend (`NoemaTests.CBackend.emitC`), and the C runs on the same inputs
as the reference machine (section 3.5).

### 3.1 Placement (DPI and work area)

Process DPI awareness is per-monitor v2 (the shim calls `SetProcessDpiAwarenessContext` with
`DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2` on the first window). `host.window.info` gives the
monitor's work area and rectangle, its DPI, the frame size at that DPI (outer minus client, from
`AdjustWindowRectExForDpi`), and the restored windowed rectangle if one was recorded. The policy
`window.place(handle, info, width, height, mode)` returns a `WindowPlace`:

1. Physical client size = round(logical × DPI / 96); the outer size adds the frame.
2. The outer size is cut to the work area (never the full monitor, so the taskbar is kept clear).
3. Mode 0 (windowed): a restored rectangle, if one exists, is sized to the work area and clamped
   into it; otherwise the window is centred on the work area. Style 0.
4. Mode 1 (Alt+Enter, borderless fullscreen): the whole monitor rectangle, style 1.

`host.window.place` applies the result. The shim never uses `CW_USEDEFAULT`; a window is created
hidden and unplaced, so nothing is shown before the policy has placed it.

### 3.2 Pointer capture (state machine)

Capture is two pure definitions over integer codes (0 free, 1 confined to the client area, 2 held
at the centre for relative look). The program keeps the requested mode and the executor applies
the mode `window.applied` returns:

- `window.applied(requested, foreground, loop)`: the requested mode while the window is the
  foreground and no move or size loop runs, free otherwise. This is the only place the mode is
  decided per state change; it is never re-asserted per frame.
- `window.after(requested, event, arg)`: escape (1), focus lost (2) and window closed (3) end the
  request (mode 0); a request (4) sets the mode to its argument when that is 0 to 2; a client-area
  press (5) gives consent to confinement when nothing is requested.

A move or size loop is the one case the executor handles without the program: the system runs the
loop inside a message dispatch, so no program step runs during it. The executor therefore releases
the pointer on entry to a loop and re-applies the requested mode on exit (`window.applied` with
`loop` = 0 after the exit event). The request itself is kept across the loop, so a drag never
snaps back and the pointer is not left clipped to a stale position.

Alt+Enter is a placement change (`window.place` with mode 1, then mode 0 to restore), not a
capture change.

### 3.3 What the windows conventions require that nyn does not have

| Convention | nyn today | Noema policy |
|---|---|---|
| per-monitor v2 DPI | not set (grep finds no DPI call) | section 3.1, the shim sets it |
| work-area clamp, restored placement | `CW_USEDEFAULT`, no clamp | section 3.1 |
| capture by consent, released on Esc, focus loss, move/size | held every step, no Esc, no move loop | section 3.2 |
| Alt+Enter borderless fullscreen | absent | section 3.2 and 3.1 mode 1 |

### 3.4 Size (measured on this worktree)

| Artifact | Lines | Role |
|---|---|---|
| `codegen/runtime/noema_win.c` | 432 | the trusted OS shim: mechanism only (create, place, facts, cursor clip and show, raw mouse, text events) |
| `Noema/Host/WindowPolicy.lean` | 120 | policy as Noema definitions: placement (1 definition), applied and after (2) |
| `codegen/runtime/noema_rt.c`, window part | about 110 added | dispatch of kinds 14 to 21 by argument shape, and the record of the facts |
| `Noema/Authority/Host.lean`, window part | about 60 added | the eight kinds, their signatures and shapes |

nyn's section for comparison: about 880 lines of window code and about 900 of input code in
`nyn_effects.c`, most of which is the protocol adapter (M4) and the pad and trace paths.

### 3.5 Checked on the reference machine and the C output (not in the routine suite)

Run on 2026-12-06 as a one-off elaboration and sandboxed demo (not committed as tests):

| Case | Expected (owner display: 5120x1440 physical, DPI 120, work area 5120x1400, frame 20x49) | Reference and C |
|---|---|---|
| windowed 1600x900, no restored rectangle | outer 2020x1174 at (1550, 113) | equal |
| windowed 1600x900, restored (6000,100)-(7000,900) | 1000x800 at (4120, 100), clamped in | equal |
| windowed 8000x2000 | outer cut to 5120x1400 at (0, 0) | equal (reference) |
| fullscreen | monitor 5120x1440 at (0, 0), style 1 | equal (reference) |
| `window.applied` (2,1,0), (2,0,0), (2,1,1) | 2, 0, 0 | equal (reference) |
| `window.after` escape, press from free, request 2, request 7 | 0, 1, 2, 1 | equal (reference) |

The C of the first two rows was built with the pinned gcc (`-luser32`) and run in the sandbox
(`noema-sandbox-demo.exe`, 8 GiB cap): both outcome lines equal the reference. The other rows
are reference only; the coordinator adds them as one routine case with the next stack.

## 4. Port plan (P8 milestones, by dependency)

Each milestone is a child of WG-6276 and begins only when the milestone it depends on has landed.

1. **M1, interface and authority** (landed, WG-6286): the vocabulary of section 2, the C backend kind
   codes, the trusted-base row, and the capabilities manifest (`manifest/capabilities.d/WG-6286.json`).
2. **M2, the C shim and its dispatch** (landed): `codegen/runtime/noema_win.c` and the dispatch of
   kinds 14 to 21 in `codegen/runtime/noema_rt.c`. Compiled with the pinned gcc without warnings and
   run once as a sandboxed demo through the policy programs (section 3.5); no window was opened.
3. **M3, policy as Noema definitions** (placement and capture landed, section 3): the definitions
   in `Noema/Host/WindowPolicy.lean`, their reference results and C output (section 3.5). Open within
   M3: a routine reference case in the suite, the look-button consent (a button held gives confinement
   to held), and the persisted restored placement across runs (the policy has only the rectangle the
   executor recorded in this process).
4. **M4, nyn-protocol adapter in `plugins/nyn`** (done, section 9): translates the window and input
   codes of section 1.1 to the shim's calls and the events back. Depends on M2 and M3.
5. **M5, window side** (done, section 9): present pixels and the HWND and instance for the device family.
   The device family itself (Vulkan, WG-6309) is not this slice's.
6. **M6, the valley link**: the valley exe links the Noema executor for families 2 and 3. Depends on
   M4 and M5 (section 5 explains why M4 alone does not remove nyn's code from the link).
7. **M7, golden-1 gate and trace replay on the fully Noema-built exe**: the coordinator's GPU turn
   (WG-6276's acceptance criteria). Depends on M6.

## 5. How the valley links the executor, and what is still open

The valley exe is built from the C that Noema emits (`out/cemit/valley.c`, WG-6270) plus the Noema
runtime. Its link recipe is in `plugins/nyn/CEmitProbe.lean` (`gccArgsF`, the pinned gcc). The nyn
render executable is built by nyn's own toolchain and links `nyn_effects.c` whole. The window and
input section there is not a separable object: its functions are `static` in `nyn_effects.c`, and the
family table `nyn_program_families` (7877) is `static` too.

**Decided by the owner (section 6): option (b).** The Noema executor replaces all of `nyn_effects.c`
for the valley (WG-6308, WG-6309, WG-6310). Section 9 is what this slice hands to WG-6310.

**The Noema side, done (M2, M3).** The runtime text is `codegen/runtime/noema_rt.c` followed by
`codegen/runtime/noema_win.c` (one translation unit, as `NoemaTests/CBackendTest.lean` already passes
the runtime). The link adds `-luser32` (`NoemaTests/CBackend.lean`, `ldflags`). The valley link
recipe changes in the same two ways: the runtime text gains `noema_win.c`, and the link gains
`-luser32`. Nothing else in the recipe changes.

**The nyn side, not done (M4 to M6).** Linking the Noema executor for families 2 and 3 instead of
nyn's window code needs the executor to answer nyn's envelopes. Two things block that without a
change to nyn:

- nyn's window and input code is `static` in `nyn_effects.c`, with its family table, so the valley
  cannot replace it at link time (section 6);
- the valley program does not yet emit `host.window.*` or `host.input.*` requests: the nyn-protocol
  adapter (M4) translates nyn's commands to these requests and the events back.

So the slice delivers the linkable object (`noema_win.c`, compiled to `noema_win.o` in the link), the
adapter contract (section 1.1 against section 2.1), and the open decision. It does not change the
valley's link, and no windowed run is possible until M4 and the decision land.

## 6. Decision for the owner

Decided 2026-12-06: (b).

Dropping nyn's window and input code from the valley link needs one of:

- (a) a minimal seam in `nyn_effects.c` (owner-approved): the family table becomes a parameter, or
  the window and input sections move to their own file. Smallest change, touches nyn;
- (b) the Noema executor replaces all of `nyn_effects.c` for the valley, which is P8's end state and
  needs the device family too (M5).

This slice does not choose. Under (a) M6 is a one-line change in the valley link recipe plus the
seam; under (b) M6 waits for M5.

## 7. Evidence that golden-1 and trace replay are unaffected

Measured on this worktree and on the golden inputs, not assumed:

- The golden-1 inputs (`plugins/nyn/examples/render/golden1.env.json`) and the recorded RPC golden
  (`plugins/nyn/examples/rpc/render-golden.jsonl`) contain no `window` or `host.window` text
  (grep count 0 in both). The render server's grants are `readGrants := [world, spv]` and inputs
  (`plugins/nyn/NynPlugin/Render.lean:165`), with no window or input grant.
- The new kinds are appended after the existing ones. Their codes are 14 to 21. A program that does
  not perform them, or a run under the existing grants, reaches none of the new code, and
  `authorize` denies them under default-deny. The render server is headless and does not call the
  window executor; no code path of golden-1 is touched by the change.
- The trace (`NYN_HOST_TRACE`) records performed host requests. No recorded trace contains a
  window or input request, so replay of the existing traces is unchanged by construction. The
  input-side replay (WG-6271) replays nyn's recorded events, which come from nyn's executor and are
  not produced by the Noema shim.
- The full golden-1 gate and the trace replay on a Noema-built exe with windows are coordinator
  GPU turns (M7). Nothing in this slice runs them.

## 8. What this slice does not do

- No window pixel presentation (`PRESENT_PIXELS`) in the Noema executor: M5 with the device family.
- No Vulkan surface: the Vulkan family keeps nyn's executor until M5.
- No change to nyn or to `plugins/nyn` beyond what the owner's rule allows (section 6).
- The `--fly` coordinator command is written in the slice report, not run here: it needs the owner's
  display and a window session.

## 10. GPU executor: inventory and port plan (WG-6309)

Parent: WG-6276. Scope (owner correction, 2026-12-06): every Vulkan and GPU code of
`nyn_effects.c`, wherever it sits. That is the graphics-submission codes (the Vulkan handlers of the
effect table, lines 1032 to 4714 and their headers), the render family (program family 5, `nyn_effects.c`
6009 to 8260 and the render headers), and the device family (program family 11, the device command
stream). WG-6308 keeps the executor core, the file family (4), the write family (6), bulk read (55) and
timing (65); those are cited in section 9, not repeated here. Read-only inputs: `C:/dev/rho/executors/effect/`.
Line numbers are the file's unless a header is named.

### 10.1 Protocol served

Three code spaces reach the GPU. They are different protocols and are ported as three adapters.

**(a) Graphics-submission operations (effect table, codes 1 to 28, 49 to 52, 73).** Handlers in
`nyn_effect_vulkan.h` (2961 lines, the bulk) plus `nyn_effect_depth.h` (code 50) and
`nyn_effect_blit.h` (code 73). Codes 1 (`create_instance`) and 2 (`create_device`) are the instance
and device pair. Codes 19 to 28 are surface and swapchain: `create_win32_surface` (3693), surface
support, capabilities, composition, formats, present modes, `create_swapchain` (4189),
`swapchain_images` (4259), `acquire_next_image` (4353), `queue_present` (4432). The WG-6308 inventory
(section 9.2) gives each code's handler line. Code 1 is listed by the coordinator as WG-6308's
"instance" wording and is taken here, with the device pair, because the instance is created by the
same call sequence as code 2.

**(b) Render family (program family 5, `NYN_PROGRAM_FAMILY_RENDER`, `nyn_effects.h:349`).** Kinds are
`NYN_GPU_KIND_*` (`nyn_effects.h:670` to 1514). Dispatch is `nyn_program_render_scoped`
(`nyn_effects.c` 7772 to 7870), which first retires pending frames (`nyn_flight_quiesce_all`) for every
kind except in-flight, drain, retain, retained and graph-release.

| Kinds | Operation | Handler (file:line) |
|---|---|---|
| 1, 2 | open, close the device | `nyn_gpu_open` 6433, `nyn_gpu_close` 6610 (`nyn_effects.c`) |
| 20, 21, 22 | shader module create, pipeline create, object destroy | `nyn_render_shader_module` 7514, `nyn_render_pipeline` 7585, `nyn_render_destroy` 7707 |
| 30 | submit | `nyn_render_submit` (`nyn_effect_submit.h`, 658 lines) |
| 10 to 14 | buffer and image create, upload, readback, destroy | `nyn_gpu_res_*` (`nyn_effect_resource.h`, 1290 lines) |
| 40 to 49 | image readback, image clear, attach window, present, rebuild swapchain, detach | `nyn_pres_*` (`nyn_effect_present.h`, 1172 lines; attach 847, rebuild 909) |
| 50 to 53 | render graph, in-flight, drain, retain, graph release | `nyn_render_graph` (`nyn_effect_graph.h` 2698), `nyn_render_drain` (`nyn_effect_flight.h` 1282), `nyn_render_retain` / `nyn_render_retained` (`nyn_effect_retained.h`, 466), `nyn_render_graph_release` |

Replies: `NYN_GPU_KIND_*ED` (the reply kind of each command, e.g. `OPENED` 3, `FAILED` 4, `CLOSED` 5,
`CREATED` 15, `SUBMITTED` 31, `PRESENTED` 47, `RENDERED` 51, `DRAINED` 57, `RETAINED` 59 range).

**(c) Device family (program family 11, `NYN_PROGRAM_FAMILY_DEVICE`, `nyn_effects.h:369`).** Device
stream kinds (`nyn_effects.h:377` to 458). Dispatch is `nyn_program_device`
(`nyn_effect_device_stream.h:1143`). The valley's DEVICE codes named in the brief (4, 5, 7, 27, 28, 36,
37, 38) are these stream kinds:

| Code | Kind | Handler (`nyn_effect_device_stream.h`) |
|---|---|---|
| 1 | LOAD (open a recording directory) | `nyn_dv_do_load` 90 |
| 2 | RUN (replay commands on Vulkan) | `nyn_dv_do_run` 143 |
| 3 | RESET | `nyn_dv_do_reset` 173 |
| 4 | READBACK | `nyn_dv_do_readback` 216 |
| 5 | READBACK_FILE | `nyn_dv_do_readback_file` 300 |
| 6 | HASH | `nyn_dv_do_hash` 354 |
| 7 | CLOSE | `nyn_dv_do_close` 391 |
| 20 | WRITE | `nyn_dv_do_write` 510 |
| 21, 22 | OVERRIDE, OVERRIDE_CLEAR | `nyn_dv_do_override` 943, 977 |
| 23 | REWIND | `nyn_dv_do_rewind` 992 |
| 24, 25, 26 | PRESENT_OPEN, PRESENT, PRESENT_CLOSE | `nyn_dv_do_present_open` 1022, `nyn_dv_do_present` 1069, `nyn_dv_do_present_close` 1096 |
| 27 | WRITE_OWNED | `nyn_dv_do_write_owned` 525 |
| 28 | RUN_STREAM | `nyn_dv_do_run_stream` 642 |
| 36 | OPEN | `nyn_dv_do_open` 681 |
| 37 | DEFINE | `nyn_dv_do_define` 753 |
| 38 | WRITE_TEXTURE_OWNED | `nyn_dv_do_write_texture_owned` 853 |
| 39 | UPLOAD_FROM_FILE | `nyn_dv_do_upload_file` 904 |
| 41 | PROBE | `nyn_dv_do_probe` 802 |
| 44 | TAIL | `nyn_dv_do_tail` 546 |

Replies: LOADED 11, RAN 12, RESET_DONE 13, BYTES 14, FILED 15, HASHED 16, CLOSED 17, FAILED 18,
WRITTEN 30, OVERRIDDEN 31, REWOUND 32, PRESENT_OPENED 33, PRESENTED 34, PRESENT_CLOSED 35, DEFINED 40,
PROBED 42. Payloads are little-endian `u32` fields packed back to back (`nyn_effect_device_stream.h`
header comment, section 6.1 and 6.2 of `docs/map/device-stream.md` in the rho tree).

**Where the valley's codes are defined.** `CommandGate.lean` named in the brief is not present in
this worktree or in `C:/dev/rho` (`git ls-files` of both trees, 2026-12-06). The codes above come from the
constants in `nyn_effects.h`, which is the wire definition. Owner to confirm the list is the valley's
gate.

### 10.2 Size and Vulkan surface (measured, lines and distinct `vk*` entry points per file)

| Part | File | Lines | `vk*` names (distinct) | Role |
|---|---|---|---|---|
| Vulkan handlers, codes 1 to 28, 49, 51, 52 | `nyn_effect_vulkan.h` | 2961 | 89 | effect handlers, instance, device, memory, images, command buffers, fences, submit, surface, swapchain |
| Vulkan handler span in the file | `nyn_effects.c` 1032 to 4714 | about 3680 | 62 call sites | feature enablement (1768 to 1944), `make_device` (1945), `create_device` (2183), validation (1238, 1316), session (2514 to 2580) |
| depth barrier (code 50) | `nyn_effect_depth.h` | 167 | 1 | `image_barrier` |
| blit (code 73) | `nyn_effect_blit.h` | 189 | 3 | `cmd_blit_color_image` |
| render family, file body | `nyn_effects.c` 6009 to 8260 | about 2250 | 2 call sites | device open/close, shader and pipeline objects, dispatch |
| render helpers | `nyn_effect_flight.h`, `_graph.h`, `_present.h`, `_submit.h`, `_draw.h`, `_bind.h`, `_plan_run.h`, `_retained.h`, `_resource.h`, `_barrier.h`, `_counts.h`, `_residency.h` | 1317, 2703, 1172, 658, 1189, 576, 924, 466, 1290, 314, 171, 31 (total 10,811) | 3, 1, 2, 8, 1, 3, 4, 0, 0, 2, 1, 0 | flight frames, the graph (recording, validation, build, run), present, submit, draw, bind, plan, retained, resource |
| device family | `nyn_effect_device_stream.h` | 1206 | 2 | dispatch and per-kind handlers |
| device family, Vulkan | `nyn_effect_device_vk.h` 625 (98), `_make.h` 1896 (51), `_run.h` 2452 (40), `_load.h` 1298 (16), `_probe.h` 904 (13), `_present.h` 687 (24), `_define.h` 304 (1), `_data.h` 1274 (0) | 9,440 | about 130 distinct across the family | session, device make and load, run, probe, present |
| Vulkan entry-point resolution | `nyn_effects.c` 1032 to 1190, `nyn_effect_vulkan.h` | included above | the `vk*` names in `nyn_vk_proc_names` (1045) | `GetModuleHandleA`, `GetProcAddress`, `vkGetInstanceProcAddr` |

Totals for this part: about 24,000 lines of C across 24 files, about 100 distinct `vk*` entry points used
directly (the full list is in the table of `vk*` names above, derived by grep over the file and headers).

Win32 and OS calls in these parts (not Vulkan): `GetModuleHandleA`, `GetProcAddress`, `LoadLibraryA`
(validation layer and driver loading), `CreateWin32SurfaceKHR` (through `vkCreateWin32SurfaceKHR` with
the HWND from the window executor, see section 4 M5), `GetDC` and `ReleaseDC` for the device present
path, `QueryPerformanceCounter` for timing, `MultiByteToWideChar` (device stream path names).

### 10.3 Dependencies that cross the section boundary

- The graphics-submission handlers and the render and device families share `nyn_vk_proc_cache`,
  `nyn_vk_session` and the validation scope (`nyn_vk_scope_*`, 6189 to 6340). These are the executor
  foundation of WG-6308 (section 9.1: "Vulkan instance and device support" 1032 to 2681), so the GPU
  host interface must be designed with that foundation, not beside it.
- The render family's handle table (`nyn_render_table`, 6714) and the graph's resident table use the
  same handle discipline as WG-6308's handle table (507 to 955): a handle is never reused and a stale
  one names nothing. One design, shared.
- The window executor's HWND and instance (`nyn_window_native_of`, `nyn_window_instance_of`, section 1.1
  of this note) are consumed by surface creation (code 19) and by `nyn_pres_attach`. WG-6286's window
  slice has the window side; the surface side is this part.
- The device family's session (`nyn_dv_sessions`, a table of `NYN_DV_MAX_SESSIONS` = 4 entries, `nyn_effect_device_stream.h` 23 and `nyn_effect_device_data.h` 945) is an
  independent executor of recorded command streams; it does not share the render table.

### 10.4 Port plan (milestones by dependency, not durations)

Each milestone is a child of WG-6276 and begins when the one it depends on has landed. The
agreement evidence for each is listed in the milestone itself.

- **G1, pure validation and decode (no Vulkan, no OS).** Render description and bindings validators
  (`nyn_render_range_ok`, `ranges_overlap`, `stages_allowed`, `bindings_ok`, `description_ok`,
  `descriptor_type`, `vk_stages`, `attribute_word`, `nyn_render_hash` and the fingerprint, around 6721
  to 7170), the device-stream payload decode and reply words (`nyn_dv_reply_words` 46 and the
  per-kind parsers), and the graph parser (`nyn_graph_parse_*`, `nyn_effect_graph.h` 454 to 1068). As
  Noema definitions compiled by the C backend. Agreement: the same request bytes give the same reply
  bytes as nyn's functions, sandboxed, with the cases the functions themselves reject.
- **G2, the GPU host interface in core (default-deny).** New `host.gpu.*` operations for: entry-point
  resolution, instance and device create and destroy, queue submit and wait, buffer and image create,
  memory map and copy, surface and swapchain, present. Each is a closed `Kind` with its code after the
  file kinds of WG-6308, plus the C-runtime code table row. Authority is default-deny and the GPU
  grants are separate from window grants. The trusted-base row lists the Vulkan driver and loader.
- **G3, minimal Vulkan shim.** `codegen/runtime/noema_fx_vk.c`: loads the loader DLL, resolves the
  named entry points through `vkGetInstanceProcAddr` and `vkGetDeviceProcAddr`, and forwards calls.
  It makes no decision (no validation, no ordering, no state). Compiled with the pinned gcc; never
  run on the host except through the sandbox, and the coordinator runs any GPU round through
  `C:\dev\gpu-lock`.
- **G4, graphics-submission handlers (codes 1 to 28, 49 to 52, 73).** Noema definitions over G2 and G3,
  in the order of the dependency chain: instance and device (1, 2), memory and resources (3 to 9,
  49, 51, 52), command buffers and fences (10 to 17), surface and swapchain (19 to 28), barrier and
  blit (50, 73). Depends on G1 for the shared checks and on WG-6308's F2 executor core.
- **G5, render family (5).** Shader modules, pipelines, objects (20 to 22), submit (30), buffers and
  images (10 to 14), present and attach (40 to 49), the graph and retained graphs (50 to 61).
  Depends on G4 and on the window slice M5 for the surface.
- **G6, device family (11).** Session, load, run, reset, readback, hash, close, write, present, probe,
  tail, the 20 to 44 kinds. Depends on G4 and G5 (the device stream runs the same submit path).
- **G7, nyn-protocol adapter in `plugins/nyn`.** Envelope and reply encoding of section 10.1 for the
  three code spaces, and the linkable executor part. Depends on G1 to G6.
- **G8, agreement and integration.** Golden replays by the coordinator (WG-6310) on the fully
  Noema-built exe. Depends on G7.

### 10.5 What this run delivers

Only this inventory (section 10.1 to 10.4). No G1 to G8 code is landed. G1 is the next part: it needs
no GPU, no Vulkan and no authority decision, and its agreement evidence is sandboxed. It starts when
the owner confirms the valley code list in 10.1 (the missing `CommandGate.lean`), and when WG-6308's
F2 core is on the integration line, since G4 depends on it.
## 9. M4 and M5 for WG-6310 (window and input)

**Files.** The trusted shim `codegen/runtime/noema_win.c` (appended to the runtime text by
`scripts/cstage.sh`), and the nyn-protocol adapter `plugins/nyn/executor/nyn_window_input.h` and
`nyn_window_input.c` (new, `plugins/nyn` only). The adapter is one object; WG-6310 compiles it with the
pinned gcc (`-O2 -fwrapv -fno-strict-aliasing -std=gnu11`) and links it with the valley exe.

**C interface of the shim (for WG-6310 and WG-6309).** Return codes: 0 done, -1 no such window, -2 bad
argument. Handles are `(generation << 8) | (slot + 1)`, 8 slots.

- `int64_t nwin_open(const uint8_t *title, uint64_t tn, int64_t width, int64_t height)`: hidden window; 0 on failure.
- `int nwin_close(int64_t h)`, `int nwin_title(int64_t h, const uint8_t *t, uint64_t tn)`.
- `int nwin_place(int64_t h, int64_t x, int64_t y, int64_t width, int64_t height, int64_t style)`:
  style 0 overlapped, 1 popup (borderless). Records the rectangle as the saved placement.
- `int nwin_info(int64_t h, int64_t out[16])`: the input of the Noema policy `window.place`.
- `int nwin_seed(int64_t h, int64_t l, int64_t t, int64_t r, int64_t b)`: the restored rectangle, given to
  the policy as the saved placement before OPEN's placement. Per process only (see below).
- `int nwin_capture(int64_t h, int64_t mode)`: 0 free, 1 confined to the client, 2 held (centre square).
- `void nwin_show(int visible)`; `char *nwin_poll(uint64_t *n)` pumps messages and returns the events as
  text lines (the caller frees it; NULL when memory runs out).
- `int nwin_present(int64_t h, int64_t width, int64_t height, const uint8_t *pixels, uint64_t n)`: stretches
  a top-down 32-bit frame into the client (GDI `StretchDIBits`); `n` must be `width * height * 4`.
- `void *nwin_native_of(int64_t h)`: the HWND (NULL when there is no such window). WG-6309 creates its
  Vulkan surface from this HWND and `nwin_instance()`.
- `void *nwin_instance(void)`: the HINSTANCE of the process.
- `int nwin_pointer(int64_t h, int64_t *x, int64_t *y)`: the cursor in client pixels.

**Adapter contract.** `nynw_state` holds the emit callback, the placement hook, and the resolve hook.
`nynw_command(st, family, kind, identity, payload, length)` answers family 3 (OPEN, SET_TITLE, CLOSE,
PRESENT_PIXELS, PRESENT_PIXELS_REF) and family 2 (CAPTURE_CURSOR, SHOW_CURSOR, POINTER_CAPTURE), with
nyn's payload layouts (checked against `executors/effect/nyn_effects.c` in rho), and returns 0 for any
other code. `nynw_step(st)` drains the shim's events and emits, in order: the events (resized, close
requested, focus, key, client press), then the pointer position (when it changed and the pointer is not
held), then the summed move and the summed wheel. A captured pointer state applies on the next step;
leaving it releases at once.

- **Placement hook (WG-6310 binds it).** `st->place(ctx, handle, width, height)` must run the Noema
  `window.place` on the `nwin_info` record, call `nwin_place` with the result, and return 0. Returning
  non-zero, or leaving the hook NULL, makes OPEN fail closed: the window is destroyed and the reply
  carries handle 0. A window is never shown unplaced.
- **Resolve hook (WG-6310 binds it).** `st->resolve(ctx, address, length)` maps a program storage
  descriptor to bytes for PRESENT_PIXELS_REF. NULL makes the command refused.

**Verified in this worktree.** The shim and the runtime compile warning-free with the pinned flags
(`-Wall -Wextra`). The adapter compiles warning-free. A sandboxed run of the adapter against a stub
executor (no window) gives the expected replies: OPEN places through the hook, a captured state reads back
as hold (2) after the next step, a bad state is refused, and the step emits the events in order with the
moves summed. `lake build` (all targets) and `lake exe noemaaudit` pass. `noema-primitive-test` now
carries the window policy checks (`NoemaTests/WindowPolicyCheck.lean`, folded in as the routine case);
it builds here and is run by the coordinator, not in this worktree.

**Link (WG-6310).** `ldflags` is `-Wl,--stack,...`, `-luser32`, `-lgdi32` (`NoemaTests/CBackend.lean`);
the pinned tool object lists `libgdi32.a` (`NoemaTests/PinnedGcc.lean`). The runtime text is
`noema_rt.c` followed by `noema_win.c`. The adapter object is linked next to the valley's C.

**Input codes: nyn's code and the handler that answers it** (family 2; all handled in
`plugins/nyn/executor/nyn_window_input.c`, the OS calls in `codegen/runtime/noema_win.c`):

| nyn code | nyn name | handler |
|---|---|---|
| 0x01 | KEY (event) | shim raw keyboard `key` lines (`nwin_raw_decode`: change of state only, modifiers folded); look key and Escape in the adapter |
| 0x02 | MOUSE_MOVE (event) | shim raw mouse `move` lines, summed per step |
| 0x03 | MOUSE_BUTTON (event) | shim raw input `button N 0/1` lines (RAWMOUSE button flags 1 to 5) |
| 0x04 | PAD (event) | `nwin_pad` (XInput, loaded as nyn loads it) in `pads_step`: first poll, connection or packet change |
| 0x05 | WHEEL (event) | shim raw mouse `wheel` lines (RI_MOUSE_WHEEL, signed notches), summed per step |
| 0x06 | CLIENT_PRESS (event) | shim `press` lines (WM_LBUTTONDOWN, RBUTTON, MBUTTON, XBUTTON) |
| 0x07 | POINTER_AT (event) | `nwin_pointer` in `nynw_step`, only while `nwin_foreground` is 1 and not held |
| 0x10 | CAPTURE_CURSOR | `input_capture`: confinement bit; applied through `nwin_capture` |
| 0x11 | SHOW_CURSOR | `input_show` through `nwin_show` |
| 0x12 | CAPTURE_ANSWERED (reply) | `answer_status` |
| 0x13 | SHOW_ANSWERED (reply) | `answer_status` |
| 0x14 | POINTER_CAPTURE | `input_pointer_capture`; captured applies on the next step, leaving it at once; the raw registration follows it (`raw_step`: none removes, follow focus and captured flags 0, input sink RIDEV_INPUTSINK) |
| 0x15 | POINTER_CAPTURE_ANSWERED (reply) | `answer_status` |

Window family (3) codes are in `nynw_command`: OPEN, SET_TITLE, CLOSE, PRESENT_PIXELS and
PRESENT_PIXELS_REF are answered; the events RESIZED (5), CLOSE_REQUESTED (6), FOCUS (7) and
PRESENTED (9) are emitted from the shim's events.

**Closed in this round (the four gaps of the coordinator's request):** XInput pads (PAD, as nyn polls
them), raw mouse button down and up (MOUSE_BUTTON), foreground gating of POINTER_AT, and the look key
feeding `window.look` with Escape releasing the request. Keys still held when the window loses focus are
reported released after the step's events, as nyn does.

**Program decisions WG-6310 and the owner must confirm.**

- The look key has no default: `look_vkey` is 0 (no look key) until the program sets it. nyn has no look
  key (its mouse look is `pointer_capture(captured)`), and Shift is the valley's speed key in the default
  bindings, so Shift must not be the look key by default.
- Escape releases the requested capture (`window.after` event 1): the adapter clears the state and the
  confinement, so the mode returns to free.

**Matched to nyn in the final round.** Raw registration follows the pointer state per nyn's apply step
(`nwin_raw`: none removes keyboard and mouse, follow focus and captured register with flags 0, input sink with
RIDEV_INPUTSINK; a change re-registers without removing first). Keys and the wheel come from raw input, as
in nyn, not from window messages. The shim's raw decoder (`nwin_raw_decode`) is checked in a sandboxed stub
run on synthetic reports, and the registration sequence in an adapter stub run.

## 9. Effects executor, lines 1 to 6008: inventory and port plan (WG-6308)

Parent: WG-6276. Source: `executors/effect/nyn_effects.c` (10,202 lines) and the headers it includes,
read only. Line numbers below are the file's. The brief's range is "every family before
`family render (5)` at line 6009". That boundary falls after the file family and the write family, and
the section contains no store family and no bulk-read family of its own, so the inventory is by the
file's actual contents.

### 9.1 What the section contains

| Part | Lines | What it is |
|---|---|---|
| Diagnostics and traps | 1-410 | log file helpers (105-160), `nyn_effect_die`, `trap_defect`, `trap_misuse` (250-280) |
| Frame-local procedure cache | 281-409 | `nyn_vk_proc_cache`, the lookup of Vulkan entry points by `GetModuleHandleA` and `GetProcAddress` (1129-1190) |
| Operation registry | 410-506 | `nyn_effect_row`, the handler type, the family column |
| Handle table and described payloads | 507-955 | `nyn_effect_handle_of/put`, `nyn_effect_described`, ticket words |
| Test operations (codes 74 to 81) | 956-1031 | counter, arena, handle, async begin/poll/cancel/acknowledge; built only under `NYN_EFFECTS_TEST_OPERATION` |
| Vulkan instance and device support | 1032-2681 | `nyn_vk_message`, validation scope, `create_instance` (1439), feature enablement (1768-1944), `make_device` (1945), `create_device` (2183), watch and session (2435-2580) |
| Vulkan handle answers and per-code handlers | 2682-4714 | per-code sections for codes 3 to 28 and 49 to 52, described in 9.2 |
| Bulk read, timing, blit | 4715-4740 | `nyn_effect_bulk.h` (170 lines, code 55), `nyn_effect_timing.h` (340 lines, code 65), `nyn_effect_blit.h` (189 lines, code 73) |
| Operation table | 4742-4970 | `nyn_effect_operations[]`, the code-to-row map, 74 registered rows |
| Arena schemas | 4977-5255 | `nyn_effect_arena_schemas[]`, the shape of described payloads, and the outcome contract |
| Checks and admission | 5256-5560 | `nyn_effect_check_*` (5270-5529), `stream_check.h` (136 lines, included at 5507), `nyn_effect_inspect` (5547) |
| Preparation, admission, dispatch | 5561-5731 | `nyn_effect_prepare`, `nyn_effect_admit`, `nyn_effect_dispatch` (5663-5667), `nyn_effects_submit_batch` (5725-5784) |
| Program dispatch | 5832-5955 | `nyn_program_push`, `nyn_program_reply`, the family table type, `nyn_program_test_echo` |
| The write family (family 6) | 5895-6005 | `nyn_program_write` (5956), UTF-8 validation (5909), little-endian reads |
| The file family (family 4) | 6006-6008 | `nyn_effect_file.h` (680 lines) and `nyn_effect_file_async.h` (293 lines) |

`nyn_effect_trace.h` (1141 lines) is included at line 83 and is wholly under `NYN_DEV_TRACE`. It is
diagnostics and is not in the port.

### 9.2 Protocol: the live codes in the section

The handler for each code is the last column of its row in `nyn_effect_operations[]` (4742-4970).
Codes 18, 29 to 48, 53, 54, 56 to 64, 66 to 72 are retired and have no handler.

| Code | Operation | Handler (file) |
|---|---|---|
| 1 | graphics-submission.create_instance | `nyn_effect_vulkan_create_instance` (1439) |
| 2 | graphics-submission.create_device | `nyn_effect_vulkan_create_device` (2183) |
| 3 | graphics-submission.memory_types | `nyn_effect_vulkan_memory_types` (2737) |
| 4 | graphics-submission.create_image_2d | `nyn_effect_vulkan_create_image` (2847) |
| 5 | graphics-submission.create_buffer | `nyn_effect_vulkan_create_buffer` (2898) |
| 6 | graphics-submission.bind_image_memory | `nyn_effect_vulkan_bind_image_memory` (2973) |
| 7 | graphics-submission.bind_buffer_memory | `nyn_effect_vulkan_bind_buffer_memory` (2989) |
| 8 | graphics-submission.create_command_pool | `nyn_effect_vulkan_create_command_pool` (3038) |
| 9 | graphics-submission.allocate_command_buffer | `nyn_effect_vulkan_allocate_command_buffer` (3098) |
| 10 | graphics-submission.begin_command_buffer | `nyn_effect_vulkan_begin_command_buffer` (3141) |
| 11 | graphics-submission.cmd_color_image_barrier | `nyn_effect_vulkan_color_image_barrier` (3270) |
| 12 | graphics-submission.cmd_clear_color_image | `nyn_effect_vulkan_clear_color_image` (3326) |
| 13 | graphics-submission.cmd_copy_color_image_to_buffer | `nyn_effect_vulkan_copy_image_to_buffer` (3383) |
| 14 | graphics-submission.end_command_buffer | `nyn_effect_vulkan_end_command_buffer` (3176) |
| 15 | graphics-submission.create_fence | `nyn_effect_vulkan_create_fence` (3430) |
| 16 | graphics-submission.queue_submit | `nyn_effect_vulkan_queue_submit` (3515) |
| 17 | graphics-submission.wait_for_fence | `nyn_effect_vulkan_wait_for_fence` (3570) |
| 19 | graphics-submission.create_win32_surface | `nyn_effect_vulkan_create_win32_surface` (3693) |
| 20 | graphics-submission.surface_support | `nyn_effect_vulkan_surface_support` (3758) |
| 21 | graphics-submission.surface_capabilities | `nyn_effect_vulkan_surface_capabilities` (3838) |
| 22 | graphics-submission.surface_composition | `nyn_effect_vulkan_surface_composition` (3879) |
| 23 | graphics-submission.surface_formats | `nyn_effect_vulkan_surface_formats` (4036) |
| 24 | graphics-submission.surface_present_modes | `nyn_effect_vulkan_surface_present_modes` (4052) |
| 25 | graphics-submission.create_swapchain | `nyn_effect_vulkan_create_swapchain` (4189) |
| 26 | graphics-submission.swapchain_images | `nyn_effect_vulkan_swapchain_images` (4259) |
| 27 | graphics-submission.acquire_next_image | `nyn_effect_vulkan_acquire_next_image` (4353) |
| 28 | graphics-submission.queue_present | `nyn_effect_vulkan_queue_present` (4432) |
| 49 | graphics-submission.write_memory | `nyn_effect_vulkan_write_memory` (4536) |
| 50 | graphics-submission.cmd_image_barrier | `nyn_effect_vulkan_image_barrier` (`nyn_effect_depth.h`, 151) |
| 51 | graphics-submission.cmd_copy_buffer | `nyn_effect_vulkan_copy_buffer` (4608) |
| 52 | graphics-submission.cmd_copy_buffer_to_color_image | `nyn_effect_vulkan_copy_buffer_to_image` (4687) |
| 55 | graphics-submission.read_memory_bulk | `nyn_effect_vulkan_read_memory_bulk` (`nyn_effect_bulk.h`) |
| 65 | graphics-submission.timing_properties | `nyn_effect_vulkan_timing_properties` (`nyn_effect_timing.h`) |
| 73 | graphics-submission.cmd_blit_color_image | `nyn_effect_vulkan_cmd_blit_color_image` (`nyn_effect_blit.h`) |
| test 74 to 81 | reserved.test_* | `nyn_effect_test_*` (956-1031 and 770-942), under `NYN_EFFECTS_TEST_OPERATION` only |

Program families in the section (family numbers from `NYN_PROGRAM_FAMILY_*`):

| Family | Kinds | Handler |
|---|---|---|
| 4 file | 0 READ, 1 WRITE, 2 REPLACE, 3 CREATE_WRITE, 4 READ_REF, 5 REPLACE_REF, 6 CREATE_WRITE_REF, 7 READ_PATH_REF, 8 READ_RANGE_REF, 9 WRITE_AT_REF, 10 READ_RANGE_ASYNC | `nyn_effect_file.h`, `nyn_effect_file_async.h` |
| 6 write | WRITE (the bytes to a stream) | `nyn_program_write` (5956) |

Statuses (file): OK 0, NOT_FOUND 1, DENIED 2, DISK_FULL 3, OTHER 4 (with the OS code), BAD_PATH 5,
TOO_LARGE 6, OUT_OF_RANGE 7. Reply layout: u32 status, u32 os_error, then the bytes for a read.

### 9.3 OS and Vulkan surface

| Area | Calls |
|---|---|
| File (`nyn_effect_file.h`) | `_wfopen`, `fread`, `fwrite`, `fseek`, `ftell`, `fflush`, `fclose`, `ferror`, `_wremove`, `MoveFileExW` (atomic replace), `_wmkdir` (create-write), `GetLastError` |
| File async (`nyn_effect_file_async.h`) | `CreateThread` (reader thread), `SleepConditionVariableSRW` and the matching wake call, `_wfopen`, `fread`, `fclose`, `free` |
| Write family | `_wfopen`-style stream selection via `fcntl.h` and `io.h`; UTF-8 validation is pure |
| Vulkan | `GetModuleHandleA` and `GetProcAddress` (`NYN_VK_GET_PROC_ADDRESS`), about 70 `vk*` entry points named in `nyn_effect_vulkan.h`, the validation-layer message callback (1238, 1316), `vkCreateWin32SurfaceKHR` family |
| Console and logging | `WideCharToMultiByte` (dllimport, line 100), the `nyn_open_log_wide` log files (105-160) |

### 9.4 Milestone split (dependency order, not durations)

1. **F1, file and write families (program families 4 and 6).** General host interface in core: a file
   host kind per operation (read, write, replace, create-write, ranged read, ranged write, async read)
   with default-deny authority (see section 2.2 for the pattern). The C shim `codegen/runtime/noema_fx_file.c`
   holds the OS calls (`_wfopen`, `MoveFileExW`, `_wmkdir`, the reader thread). The status mapping and
   payload layout are Noema definitions. The nyn adapter in `plugins/nyn` maps the program envelope and
   the reply layout. Agreement: the same request bytes produce the same reply bytes as `nyn_effect_file.h`.
2. **F2, the executor core (checks, admission, dispatch, handle table, arena schemas).** Needed by any
   effect code. Depends on the program-envelope model from F1's adapter.
3. **F3, Vulkan graphics-submission (codes 1 to 28, 49 to 52, 55, 65, 73).** About 4,700 lines of C
   across lines 1032 to 4714 plus `nyn_effect_vulkan.h`, `nyn_effect_depth.h`, `nyn_effect_bulk.h`, `nyn_effect_timing.h`,
   `nyn_effect_blit.h`. It needs a Vulkan host interface (entry-point resolution, validation scope, the
   Win32 surface) in core and a shim in `codegen/runtime`. Depends on F2.
   **Overlap:** codes 2 (create_device, 2183) and 19 to 28 (surface and swapchain) are the device and
   present side that WG-6309 covers. The owner must decide which task owns them before F3 starts.

### 9.5 What WG-6308 delivers in this run

Only 9.1 to 9.4 (this inventory). No F1 to F3 code is landed: F1 is the smallest complete part, and its
agreement evidence needs nyn's file code built under the sandbox, which was not run here. F1 is the next
part to take.

## 11. Graphics-submission handlers as Noema definitions (WG-6398)

Codes 1 to 17, 19 to 28, 49 to 52 and 73 of the operations table (code 18 is retired) are handled by Noema
definitions and registered with the executor core through `noema_fx_register_operation`.

* **Where the logic is.** `plugins/nyn/NynPlugin/FxGpuSubOps.lean` (the action vocabulary, byte
  builders), `FxGpuSubBodies.lean` (one body per code from 3 on), `FxGpuSubInstance.lean` (codes 1 and 2),
  `FxGpuSubmit.lean` (the session: instance, loader, messenger and counters; the entry
  `NynPlugin.FxGpu.Sub.submit`), `FxGpuEntry.lean` (selector 16 of `fx.run`).  The executable
  `noema-fxgpuemit` emits the C of the executor with this selector.
* **Replay design.** A handler is a step function.  Its input is the 96-byte request, the handle table's
  value for each payload word, and the log of what its earlier actions answered; its answer is the next
  action (a Vulkan call with its blobs, out buffers and fixups; a probe; a counter reset or read; a copy) or
  the end (failure, `native_code`, words, handle puts).  Every decision, every structure handed to Vulkan and
  every answered word is Noema.
* **What is C.**  `plugins/nyn/runtime/noema_fx_submit.c` performs one action at a time and appends the
  answer to the log.  It decides nothing.  Vulkan is entered only through `codegen/runtime/noema_fx_vk.c`
  (the generated switch `noema_fx_vk_call.inc` casts the arguments).  The shim's debug-messenger forwarders
  now resolve through the instance, and a features2 forwarder was added.
* **Agreement without a GPU.**  `scripts/gxagree.py` builds nyn's executor and the Noema build over one
  deterministic stand-in for the Vulkan loader (`plugins/nyn/harness/gx_stub.h`, commands generated by
  `plugins/nyn/scripts/gxgen.py`), runs seeded batches sandboxed, and compares the log of every Vulkan
  command entered (arguments and structure bytes), every result record, the handle table and the mapped
  bytes.  No Vulkan instance or device is created.
* **Not done.**  The render family (program family 5, kinds 1 to 61) is not ported: it keeps process-wide
  device, resource, swapchain and graph state and is about 11 thousand lines of C across
  `nyn_effects.c` 6009 to 8260 and the render headers.  Its pure validators are in `FxGpuRender.lean` and
  `FxGpuGraph.lean` (WG-6309).

## 12. Device family (program family 11): logic in Noema, Vulkan in a C machine (WG-6397)

Scope: command kinds 4 READBACK, 5 READBACK_FILE, 7 CLOSE, 27 WRITE_OWNED, 28 RUN_STREAM, 36 OPEN, 37 DEFINE,
38 WRITE_TEXTURE_OWNED, and the 17 valley stream opcodes; effect codes 55 `read_memory_bulk` and 65
`timing_properties`. Not in scope (answered as nyn answers an unknown kind, or refused with a stated reason):
kinds 1 LOAD, 2 RUN, 3 RESET, 6 HASH, 20 WRITE, 21..26 override, rewind, present, 39 UPLOAD_FROM_FILE, 41 PROBE, 44 TAIL,
and `NYN_DS_OPEN_FLIGHT` (frames in flight).

### 12.1 Division of labour

* Noema definitions (`plugins/nyn/NynPlugin/FxDev*.lean`, ingested Lean, compiled by the Noema C backend): the
  payload gates, every decode, every validation, the session record (`Sess`: resource and pipeline tables, define
  stage, usable flag, pending-write flag, staging bookkeeping), the run executor (state machine of passes, pipeline,
  bind groups, dirty mask, immediates, barriers) and every reply and failure word.
* The C machine (`plugins/nyn/runtime/noema_fx_device.c`): mechanism only. It owns the Vulkan objects of a session
  (instance, device, queue, memory blocks, buffers, images, views, samplers, layouts, pipelines, descriptor sets,
  command buffer, fence, staging) in tables indexed exactly as the Noema tables are, and executes a PLAN, a flat
  word array, op by op. It decides nothing about what a command means. It reaches Vulkan only through
  `noema_vkXxx(cache, ...)` of `codegen/runtime/noema_fx_vk.c`.
* The glue (`plugins/nyn/runtime/noema_fx_device_glue.c`): registers family 11, moves payload bytes into the Noema
  program and the plan into the machine, builds the reply from what the Noema step returns.

### 12.2 One program, one entry value

The program's entry value is `fx.Entry`, a record of closures (`nrt_lib_proj(entry, i)`): 0 `fx.run` (file and write
families, unchanged), 1 `devInit`, 2 `devPrepare`, 3 `devStep`, 4 `devFinish`. The device closures take and return
`Array Nat` (one element per byte or word) and a `Sess` record that C keeps as a rooted value
(`nrt_root`) between calls and passes back on the next call. Choice made after prototyping both risks: a mixed
snapshot (NExpr definitions plus ingested Lean) checks, lowers and compiles (`noema-fxdevemit`), and an
`Array Nat` call through `nrt_lib_apply` returns correctly with the entry rooted.

Sans-IO protocol of one command:

1. `devPrepare sess cmd` answers the files the command needs read first (paths as byte arrays; for DEFINE of the
   pipelines table: the manifest and the shader files), possibly none.
2. C reads them (a missing file is passed as an empty array: Noema refuses with nyn's reason) and calls
   `devStep sess cmd files`, which returns `Out { sess, reply, plan, tail }`. `reply` is the finished reply (a
   command kind and its payload words) when the command needs no machine; else `plan` is a machine plan and
   `tail` the reply to give on success.
3. C runs the plan on the machine. On success it replies with `tail`. On the first failing op it calls
   `devFinish sess cmd (reason, native, index)` which returns the failure reply and the session to keep.

### 12.3 The machine plan

A plan is `[sid, op, op, ...]`; an op is `[code, phase, index, n, a1 .. an]`. Every value is a natural number below
2^63. `phase` and `index` are what the failure reply names unless the machine overrides `index` (it returns
`(reason, native, index)` of the failing op; reasons are nyn's numbers, `NynPlugin.FxDev.r*`). Structure images
(`image(T)`): the fields of the Lean structure in declaration order, `Nat` as one word, `Array T` as a count then its
elements, nested structures inline (`FxDevData.lean`).

| code | name | args | effect (nyn function) |
|---|---|---|---|
| 1 | MAKE_DEVICE | width height flags spvLen spv[] blobsLen blobs[] | `nyn_dv_open`: device with every supported soft feature, machinery, blobs file |
| 2 | CHECK_FEATURES | needed | refuse unsupported_feature unless `needed` is within the device's features (`nyn_dv_define_features`) |
| 3 | CHECK_PUSH | size | refuse unsupported_feature (index = layout id) when `size` exceeds the push-constant limit |
| 4 | CLOSE_SESSION | | `nyn_dv_session_destroy` |
| 5 | FLUSH_WRITES | | `nyn_dv_flush_writes` |
| 10 | CREATE_RESOURCES | image(Buf[]) image(Tex[]) image(Smp[]) | `nyn_dv_create_resources` and the zero restore |
| 11 | CREATE_LAYOUTS | image(Bgl[]) image(Playout[]) | `nyn_dv_create_layouts` |
| 12 | CREATE_PIPELINES | image(Pipe[]) entries[] | `nyn_dv_create_pipelines` (C reads `.spv` files by name from the session's spv directory) |
| 13 | CREATE_GROUPS | image(Pg[]) | `nyn_dv_create_groups` |
| 20 | WRITE_HOST | buffer offset address length | `nyn_dv_write_bytes` |
| 21 | WRITE_TEXTURE_HOST | texture mip ox oy oz sx sy sz bpr rpi address length | `nyn_dv_write_texture_owned` |
| 30 | WINDOW_BEGIN | stagingBytes | staging ensure, command buffer begin, timestamp |
| 31 | WINDOW_END | | timestamp, `nyn_dv_cb_submit` (submit and wait) |
| 32 | WINDOW_ABORT | renderingOpen | `nyn_dv_abort` |
| 40 | R_WRITE_BLOB | buffer offset blobOffset size | staged copy from the blobs file |
| 41 | R_WRITE_TEXTURE | texture mip ox oy oz sx sy sz aspect bpr rpi blobOffset span | texel copy from the blobs file |
| 42 | R_COPY_B2B | src dst srcOffset dstOffset size | |
| 43 | R_COPY_BT | toImage buffer texture offset bpr rpi mip ox oy oz sx sy sz aspect | `nyn_dv_op_copy_buffer_texture` |
| 44 | R_COPY_T2T | src dst srcMip dstMip sox soy soz dox doy doz sx sy sz srcAspect dstAspect | |
| 45 | R_CLEAR_BUFFER | buffer offset size | |
| 46 | R_CLEAR_TEXTURE | texture baseMip levels baseLayer layers | |
| 47 | R_BARRIER | n (texture from to)* | full barrier, plus image layout transitions |
| 48 | R_BEGIN_RENDERING | resume record | the open pass's attachments (view keys), viewport, scissor |
| 49 | R_END_RENDERING | | |
| 50 | R_BIND_PIPELINE | kind index | |
| 51 | R_BIND_SET | bindPoint layout set group dynN dyn[] | |
| 52 | R_PUSH | layout offset n bytes[] | |
| 53 | R_BIND_INDEX | buffer offset format | |
| 54 | R_DISPATCH | x y z | |
| 55 | R_DISPATCH_INDIRECT | buffer offset | |
| 56 | R_DRAW | indexed v0 v1 v2 v3 v4 | |
| 57 | R_DRAW_INDIRECT | indexed buffer offset | |
| 60 | READ_BACK | resource aspect mip layer from to | into the machine's result bytes |
| 61 | READ_BACK_FILE | resource aspect mip layer pathLen path[] | whole subresource written to a file |

After a plan the machine's result is `noema_dev_result` = `(ok, phase, reason, index, native, gpuNs)` and, for 60,
the bytes (`noema_dev_bytes`). `phase` is the failing op's `phase` field, unchanged. A failing plan leaves its session
usable for the next plan (a half-recorded command buffer is ended and dropped by the next op that records). A plan
`[sid, CLOSE_SESSION]` destroys whatever the session holds and answers ok, also for a session whose MAKE_DEVICE failed
halfway; an op for a session that was not made is refused `unknown_session`, an op that names a table index out of
range is refused `bad_state` (never a crash).

Conventions the machine fixes (the table above leaves them open). All are in `noema_fx_device.c`.

| subject | convention |
|---|---|
| byte strings | a path or entry name is `len` then one byte per word; MAKE_DEVICE's `blobs` of length 0 means no blobs file |
| indices | `Playout.sets` and `Pipe.layout` are table indices (0-based); `Pg.bglId`, sampler ids and R_BIND_PIPELINE `index` are 1-based ids; resource ids are the Noema ids (buffers and textures share one id space, 1-based) |
| CREATE_PIPELINES `entries[]` | for each pipeline in table order, for each stage slot (1 for compute, 2 otherwise): a length then the entry-point name bytes (length 0 for no module); Noema scans the SPIR-V, C reads the files by name |
| pipeline layouts | made by CREATE_PIPELINES (their push-constant stages are the union of the entries' visibility and the using pipelines' stages); CREATE_LAYOUTS makes the descriptor set layouts |
| R_BEGIN_RENDERING `record` | `resume colorCount hasDepth width height layers`, then `colorCount` colour records `resource format dimension aspect baseMip mipCount baseLayer layerCount loadOp storeOp clear0 clear1 clear2 clear3` (resource 0 = absent slot, still 14 words; loadOp, storeOp Vulkan values; clears f32 bit patterns), then if `hasDepth` `resource format dimension aspect baseMip mipCount baseLayer layerCount loadOp storeOp readOnly clearDepth`; viewport flipped, scissor the render area |
| R_PUSH | `bytes[]` one byte per word |
| R_BIND_SET | `layout` is the pipeline layout's table index, `group` the group id (1-based) |
| WRITE_HOST | `address` is a host address of `length` readable bytes; the copy is recorded and left open (FLUSH_WRITES, a window or a read back submits it) |
| texture copies | the rows are staged tight; `bpr` 0 and `rpi` 0 mean tight; 3-D textures use depth, 2-D arrays use layers |

### 12.4 Codes 55 and 65, and the session they open

`noema_fx_device_glue.c` holds `read_memory_bulk` (55) and `timing_properties` (65) with nyn's checks and result
words (`nyn_effect_bulk.h`, `nyn_effect_timing.h`): the instance of handle slot word 0 (zero is not-found), the loader
module, a debug messenger created by severity and type words (word 7 packed for 55, words 3 and 4 for 65; failure to
create one answers unsupported) and the four-figure tally appended to the result. They reach Vulkan only through
`noema_vkXxx`. Their Vulkan cache is the glue's own static one, cleared per call: the executor core holds one
registered cache (`noema_fx_register_cache`) and the graphics-submission handlers (WG-6398) use it, so these two
neither register one nor depend on it. The session is private to the glue (`dv_session_open`), not a shared interface.

### 12.5 The one executor object

`noema-fxdevemit bundle REPO OUT.c` writes one translation unit: `noema_rt.c` (library mode), `noema_win.c`,
`noema_fx_file.c`, the C of the Noema program (`fx.Entry`: fx.run with the graphics-submission selector, `devInit`,
`devPrepare`, `devStep`, `devFinish`, `window.placeArr`), `noema_fx_nyn.c` (core), `noema_fx_vk.c` (shim),
`noema_fx_vk_more.c`, `noema_fx_submit.c`, `noema_fx_device.c` (machine), `nyn_window_input.c` and
`noema_fx_device_glue.c`; nyn's headers are inlined from the read-only nyn tree. Compile it with the pinned gcc:
`gcc -c -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11 -w exec.c -o exec.o`
(`noema-fxdev gcc exec.c exec.o -c ...`). The object replaces `nyn_effects-release.o` in the valley link:
`noema-nyn-build --nmir FILE --out DIR --effects exec.o --libs kernel32,gdi32,user32`
(`nyn_runtime-release.o` stays). Registration is by constructors in the glue: family 11, families 2 and 3, the
per-step hook (`noema_fx_register_step`, a core capability: a part appends events to the step's queue before its
replies are handed over), operations 55 and 65.

Checks that need no GPU: `scripts/devsmoke.sh TRACE_DIR` extracts the family-11 commands and recorded replies of a
nyn host trace (`scripts/devtrace.py`), replays them through the Noema logic and the glue with a machine that
touches no Vulkan (`plugins/nyn/harness/dev_stub.c`) and compares the replies word for word.
