# Boundary adapters

Owner: PLAT for §3 and §4. Index: [index.md](index.md). Effects: `architecture/effects-jobs.md`. Runtime: `architecture/runtime.md`.

A boundary adapter executes one effect family, or turns external input into commands, and contains no domain logic (contracts §2 rules 8 to 10). Each adapter is listed here with its owner, its crate, its trait, and the platforms that implement it. The runtime (`eidovra-runtime`, ARCH) calls adapters through the traits; adapters never call the core except through `apply` (ADR-0102).

## 1. Adapter list

| Adapter | Effect or input | Owner | Crate native | Crate browser | Trait |
|---|---|---|---|---|---|
| Store | `Effect::Store` | PER | `eidovra-store-fs` | `eidovra-store-opfs` | PER `StoreAdapter` |
| Jobs | `Effect::Job`, `Effect::CancelJob` | ARCH | `eidovra-jobs` (threads) | `eidovra-jobs` (workers) | `JobAdapter` (ARCH) |
| GPU | `Effect::Gpu` | REN | `eidovra-gpu` | `eidovra-gpu` | `GpuAdapter` (REN) |
| Clipboard | `Effect::Clipboard` | PLAT | `eidovra-platform-native` | `eidovra-platform-web` | `ClipboardAdapter` (§3.2) |
| Files | `Effect::PickFile`, `Effect::WriteFiles` | PLAT (write protocol: EXP) | `eidovra-platform-native` | `eidovra-platform-web` | `FileAdapter` (§3.3) |
| Timer | `Effect::Timer` | ARCH (trait), PLAT (implementation) | `eidovra-platform-native` | `eidovra-platform-web` | `TimerAdapter` (§3.4) |
| Notify | `Effect::Notify` | UI (effect), PLAT (delivery) | `eidovra-platform-native` | `eidovra-platform-web` | `NotifyAdapter` (§3.5) |
| External open | `Effect::OpenExternal` | PLAT | `eidovra-platform-native` | `eidovra-platform-web` | `ExternalAdapter` (§3.6) |
| Log | `Effect::Log` | ARCH | `eidovra-runtime` sink, file in `eidovra-platform-native` | console sink in `eidovra-platform-web` | `LogSink` (ARCH) |
| Pointer input | events to commands | UI | winit events via `eidovra-ui` | DOM events via eframe | PLAT supplies `PointerSourceInfo` (§3.1) |
| Pairing | MCP socket | MCP | `eidovra-mcp-host` | `eidovra-mcp-bridge` | MCP |

`Effect::Emit` and `Effect::Log` are executed by ARCH; they are listed because platform sinks exist.

## 2. Common rules

1. Each adapter exposes a method per effect variant it executes and never panics (contracts §5). A method that starts an effect with a result returns `Result<HandOff, EffectFailure>` and delivers its outcome as `Command::EffectResult` through the `ResultSink` it is given (§2.1). The `Err` of that return value is the effect's outcome when it is refused before any platform call.
2. Each adapter is constructed by the composition root (`eidovra-app-native`, `eidovra-app-web`, `eidovra-cli`). Constructors take the platform handles as arguments.
3. An adapter's call order follows effect list order (ADR-0106); only `Effect::Job` may be concurrent.
4. Each effect result is a command: the runtime wraps it as `Command::EffectResult` with its `EffectId`.
5. Failures use the `err:platform.*` codes in [errors.md](errors.md) or the owner's codes for store and GPU failures.
6. No adapter stores domain data. Adapter-internal tables hold only handles and tokens (for example file handles) and are discarded on restart.

### 2.1 Hand-off and result delivery

```rust
/// Given to every PLAT adapter by the composition root. Enqueues Command::EffectResult in the inbox.
pub type ResultSink = dyn Fn(EffectId, Result<EffectOutput, EffectFailure>) + Send + Sync;

/// Returned when an effect has been accepted. The outcome arrives through the ResultSink, exactly once,
/// unless the effect has no result (expects_result false, effects-jobs §1.1).
pub enum HandOff { Accepted }
```

- An effect whose outcome is a Promise in the browser (`Clipboard` reads, `PickFile`, `WriteFiles`) is started by the call and completes later. The call returns `HandOff::Accepted` as soon as the Promise is created; the adapter never waits for it. The Promise settles into one `EffectResult` for the `EffectId`, with the output or the mapping of browser-host §6.5 and §10.
- A native adapter may deliver the result through the sink before the call returns. The runtime treats both cases identically.
- Clipboard writes have no result (`expects_result` false). Their failures are reported as an `Effect::Log` record through the log sink, never as an `EffectResult`.

## 3. PLAT adapters

### 3.1 Pointer source

```rust
pub trait PointerSource {                                  // implemented by the host, consumed by eidovra-ui
    fn source_info(&self, device: PointerDeviceId) -> PointerSourceInfo;
}
```

- The host returns `PointerSourceInfo` (types.md) for every device it has seen. The UI attaches it to each `PointerSample`. The adapter performs no domain conversion beyond physical-to-logical coordinates and the pressure rules of native-host §4.3 and browser-host §8.2.

### 3.2 Clipboard

```rust
pub trait ClipboardAdapter {
    fn start(&mut self, effect: EffectId, request: ClipboardRequest, results: &ResultSink) -> Result<HandOff, EffectFailure>;
}
```

- Requests and outputs: types.md §1. A `Read` request delivers `EffectOutput::Clipboard(ClipboardOutput::Text)` or `(ClipboardOutput::Image)` through `results`. Write requests (`WriteText`, `WriteImage`, `WriteHtml`) deliver nothing: they are `expects_result` false (effects-jobs §1.1, ADR-0126), and `ClipboardOutput` has no write variant.
- Native: arboard on the UI thread (native-host §6), which may deliver before returning. Browser: `navigator.clipboard` on the main thread, Promise-based; the completion and gesture rules are browser-host §6.5 and §9.5.
- `ClipboardRequest::Read(_)` is the only reading variant and the only one that needs `host.user` at the egress check (types §1, `reads_clipboard`, AC-PLAT-036.3); the three write variants need no `host.user`.
- The adapter runs `ClipboardRequest::validate` (types §1, which covers the text limit and `ClipboardImage::validate`) before any platform call.

### 3.3 Files

```rust
pub trait FileAdapter {
    fn start_pick(&mut self, effect: EffectId, request: FilePickRequest, results: &ResultSink) -> Result<HandOff, EffectFailure>;   // Effect::PickFile
    fn start_write(&mut self, effect: EffectId, request: FileWriteRequest, results: &ResultSink) -> Result<HandOff, EffectFailure>;  // Effect::WriteFiles
    fn release(&mut self, token: FileToken);               // drops a handle; never fails
}
```

- `Open` delivers `FilePickOutput::Opened { file, bytes }` or `Cancelled`. `Save` delivers `Saved { file }` or `Cancelled`. `PickDirectory` delivers `Directory { folder }` or `Cancelled`. `start_pick` runs `FilePickRequest::validate` (types §2) before the dialog opens; a refusal is the `Err` of the call.
- `start_write` runs `FileWriteRequest::validate` (types §2) before any platform call; a refusal writes nothing. It then executes the write protocol named by the request's destination: the native protocol (staging folder, verification, rename) or the browser protocol (per file), both specified in `export/compile-pipeline.md` §8. The native file and folder replacement calls are those of native-host §5.4 and ADR-0918; the browser calls are those of browser-host §6.4. The read-back check compares the bytes read back with `bytes` of the entry (types §2, rule 4 and the read-back paragraph), so the adapter hashes nothing.
- A write delivers `EffectOutput::WriteFiles(FileWriteOutput)` (effects-jobs §2). A failure returns the EXP code (`err:export.write_failed`, `err:export.write_partial`, `err:export.destination_exists`) when the protocol produced it, else the `err:platform.*` code of errors.md.
- Byte limits: 512 MiB in each direction (REQ-PLAT-009).
- Tokens are unique per adapter instance and never reused within a session. A stale token returns `err:platform.file_handle_expired`.

### 3.4 Timer

```rust
pub trait TimerAdapter {
    fn set(&mut self, wake: Timestamp) -> Result<(), EffectFailure>;   // replaces any pending wake
    fn cancel(&mut self);
}
```

- The adapter calls the runtime's `wake_sink` (a `Fn(Timestamp)` supplied by the composition root) when the time is reached. The wake is delivered as `Command::App(Tick { now })`.
- Resolution: native-host §7; browser-host §11.3.
- Headless profile: no `TimerAdapter` exists. The runtime loop serves a wake itself (`recv_timeout(next_wake)`, runtime.md §6.3), so `Effect::Timer` is not refused in that profile (capability-matrix §3.1).

### 3.5 Notify

```rust
pub trait NotifyAdapter {
    fn deliver(&mut self, note: Notification) -> Result<(), EffectFailure>;   // Notification: frontend/application-shell/types.md
}
```

- The argument is the UI `Notification` value of `Effect::Notify`, unchanged. The adapter makes no platform call and returns `Ok(())`: in version 1 every notification is shown by the UI in the in-app notification area (native-host §8, types §4). The adapter never fails, and it never reads `detail` or `action`. No `NotificationDelivery` or route exists (ADR-0920 §2).

### 3.6 External open

```rust
pub trait ExternalAdapter {
    fn open(&mut self, target: ExternalTarget) -> Result<(), EffectFailure>;
}
```

- Targets and scheme rules: types.md `ExternalTarget`; native-host §5.2; browser-host §9.4 for the user-activation rule. `ExternalTarget::validate` runs first: a `Url` over 2048 bytes returns `err:platform.value_too_large`, and a target outside the allow-list returns `err:platform.open_external_refused`, both before any platform call.

## 4. Adapter invariants

- An adapter executes an effect at most once. A retry is a new effect with a new `EffectId` decided by the runtime.
- An adapter's failure never leaves a half-written file: native saves follow native-host §5.4 and ADR-0918 (write a temporary file, `sync_all`, `MoveFileExW` with write-through on Windows or rename on POSIX, then a directory sync on POSIX); browser saves write all bytes and call `flush()` before any rename or `close()`, and the browser replacement rule is browser-host §5.
- An adapter never reads environment variables or random numbers for domain purposes. It reads the clock only in two cases: to convert platform time to metadata `Timestamp`, and to set `PointerSample.time_us` from the host pointer clock (ADR-0920 §5).

## 5. Composition

| Binary | Adapters constructed |
|---|---|
| `eidovra-app-native` | Store (fs), Jobs (threads), GPU (hardware, then software adapter; start refused without either, ADR-0909, ADR-0917), Clipboard, Files, Timer, Notify (in-app only in version 1), External, Log (file), Pointer source (winit events with the pen bindings of ADR-0916), MCP host (in-process, no pairing server) |
| `eidovra-app-web` | Store (OPFS, through the store worker of browser-store-worker.md), Jobs (workers, or main-thread fallback of browser-host §7.5), GPU (WebGPU only; the unsupported page without one, ADR-1640, ADR-0909, ADR-0917), Clipboard, Files, Timer, Notify (in-app), External, Log (console), Pointer source (DOM `PointerEvent` listeners, ADR-0916), MCP bridge (optional, pairs with `eidovra-host`) |
| `eidovra-headless` (crate `eidovra-cli`) | Store (fs), Jobs (threads), no GPU unless requested, Files (`WriteFiles` only, to destination tokens that the CLI registers from its `--out` argument; `PickFile` and `PickDirectory` refused), no External, no Timer (the runtime loop serves wakes), Log (stderr), MCP host (in-process over stdio and localhost, no pairing server), no window |

`eidovra-headless` has no Clipboard, Notify, External or Pointer adapter, and no dialog. An effect of those kinds in headless mode returns `err:platform.capability_unavailable` with handling `Refuse`. The `WriteFiles` destination rule is: a token that the Files adapter does not hold returns `err:platform.file_handle_expired`, and a registered folder is written with the native protocol, so `atomic` is `true` (ADR-0920 §4).
