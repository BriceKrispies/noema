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
