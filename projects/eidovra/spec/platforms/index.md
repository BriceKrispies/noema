# Native and WebAssembly platform architecture — index

Owner: PLAT (area code `PLAT`, identifier range `REQ-PLAT-001`–`999`, ADR range 0900–0949). This index covers the 20 template sections of `spec/README.md` in order. Each section names the focused document that holds the detail.

| File | Contents |
|---|---|
| [technology-baseline.md](technology-baseline.md) | Pinned toolchain and crates, verified capabilities, cited sources |
| [native-host.md](native-host.md) | Windows, macOS and Linux hosts: window, DPI, GPU backends, pen, dialogs, clipboard, timers |
| [browser-host.md](browser-host.md) | wasm32 host: bootstrap, canvas, WebGPU, memory, OPFS, file access, workers, shortcuts, fullscreen, unload |
| [browser-store-worker.md](browser-store-worker.md) | Browser store worker: creation, Ready handshake, request protocol, failure and restart rules, budget |
| [tool-pins.md](tool-pins.md) | Verification tool pins (VER tools, nightly toolchain) and the reference runner |
| [capability-matrix.md](capability-matrix.md) | Every capability, its native and browser implementation, and its missing-capability handling |
| [boundary-adapters.md](boundary-adapters.md) | Adapter list, trait signatures, composition per binary |
| [types.md](types.md) | PLAT-owned types |
| [errors.md](errors.md) | `err:platform.*` codes and the `PlatformError` enum |
| [build-packaging.md](build-packaging.md) | Cargo profiles, targets, wasm-bindgen, wasm-opt, bundle layout, native packaging, build identity |
| [requirements.md](requirements.md) | Requirements, acceptance criteria and invariants |
| [conformance.md](conformance.md) | Cross-platform conformance set, state and export hashes, host classes, fallback tolerances, TEST catalogue |
| [_interfaces.md](_interfaces.md) | Consumes, provides, contract issues |
| [embedding.md](embedding.md) | The editor as an embeddable library and a child window: C ABI, draw list, RGBA8 frame, live-canvas stream, modes 1 and 2, trust, reference embedding |
| [requirements-embedding.md](requirements-embedding.md) | Requirements REQ-PLAT-037 to REQ-PLAT-047 and the annex conformance REQ-PLAT-048 to REQ-PLAT-052 |
| [tests-embedding.md](tests-embedding.md) | TEST-PLAT-057 to TEST-PLAT-072 |
| [embedding-godot.md](embedding-godot.md) | Non-normative annex: the first engine adapter, its pin and its conformance suite |

Decisions made by this area: ADR-0900 (pins), ADR-0901 (docking), ADR-1640 (browser GPU path, WebGPU only; supersedes ADR-0902), ADR-1641 (GPU backend interface), ADR-1642 (browser numbers and the wgpu pin), ADR-0903 (browser shortcuts), ADR-0904 (browser storage and files), ADR-0905 (pen pressure, superseded in its source table by ADR-0910), ADR-0906 (native floor), ADR-0907 (browser floor, superseded by ADR-0913), ADR-0908 (worker pool, superseded by ADR-0912), ADR-0909 (GPU required to start), ADR-0910 (version 1 pen sources), ADR-0911 (bundle rule scope, refines ADR-0002), ADR-0912 (worker transport), ADR-0913 (browser floor, superseded by ADR-1640), ADR-0914 (sha2 pin), ADR-0915 (browser memory budgets), ADR-0916 (pen pressure, tilt and eraser bound per host; supersedes ADR-0910 in its source table, rulings-r1 R5.4), ADR-0917 (presentation requires a GPU adapter, a software adapter is accepted, rulings-r1 R5.2), ADR-0918 (durable replacement with `MoveFileExW` write-through on Windows), ADR-0919 (browser store worker, amends ADR-0912 with a second worker entry and a 1 GiB budget), ADR-1169 (the embedding ABI, proposed), ADR-0920 (round-7 decisions: clipboard write outputs, notification route, X11 mapping, touch, pointer time, headless profile, value limits, JSON escape, native wake, token table, pins, GpuLimits start-up input).

## 1. Purpose

PLAT defines how the one application (Rust core, wgpu, egui/eframe) is hosted on native desktops and in a browser, what each host provides, what each host lacks, and how each lack is handled without removing functionality. It also defines the build and bundle of both hosts and the conformance proof that the same command log yields the same domain result on each.

## 2. Scope

- Native hosts: Windows, macOS, Linux (ADR-0906), the desktop binary `eidovra-app-native`, and the headless binary `eidovra-cli` as far as its host boundary goes.
- Browser host: `wasm32-unknown-unknown` binary `eidovra-app-web`, its bootstrap files (ADR-0002, ADR-0911), its workers (ADR-0912), its storage (ADR-0904) and its supported browsers (ADR-1640, WebGPU only).
- Platform adapters: clipboard, files, timers, notifications, external open, and the pointer-source metadata of input.
- Pins of every external technology used by the application.
- Build products, packaging, bundle layout, build identity.
- Cross-platform conformance.

Out of scope: domain behaviour (every other area), the UI layout and visuals (UI and DS), the MCP protocol (MCP), persistence formats (PER), the GPU shaders and pipelines (REN).

## 3. Responsibilities

1. Pin every external technology and record its verified capabilities and limitations (technology-baseline).
2. Own the host boundary crates' contracts: `eidovra-platform-native`, `eidovra-platform-web`, `eidovra-app-native`, `eidovra-app-web` (crate-graph §2.2).
3. Own `PlatformProfile`, `CapabilityReport`, the capability matrix and every missing-capability handling.
4. Own the adapter traits for clipboard, files, timers, notifications and external open, and the pointer-source metadata.
5. Own the `err:platform.*` codes.
6. Own the browser worker protocol and the job pool transport (ADR-0912).
7. Own the bundle, the bootstrap file rules, the build identity and the size limits.
8. Own the conformance method (state hash, export hash, host classes, tolerances).

## 4. Explicit non-responsibilities

- No domain logic. Generators, rasterization, rendering semantics, export formats, simulation and persistence formats belong to their owners. PLAT's adapters move bytes and return typed failures.
- No UI layout, theme, text or widget behaviour (UI, DS).
- No MCP transport semantics, tool naming, pairing protocol or origin allowlist (MCP, mcp/hosting.md §4). PLAT provides only the loopback bind rule and the browser-side refusal message (browser-host §11.4).
- No GPU shader or pipeline design (REN); PLAT states only which features each backend has.
- No store layout (PER); PLAT provides OPFS and filesystem roots and the quota rule.
- No CI budget or performance numbers beyond the platform limits in this area (PERF).

## 5. Dependencies

| Depends on | For |
|---|---|
| ARCH | `Effect`, `EffectResult`, `EffectFailure`, `TimerRequest`, `JobRequest`, `eidovra-runtime`, `eidovra-jobs` contract, effect ordering (ADR-0106) |
| DATA | `ErrorCode`, `Timestamp`, `ContentHash`, canonical encoding (ADR-0006) |
| PER | `StoreAdapter` trait and store crates `eidovra-store-fs`, `eidovra-store-opfs` |
| REN | `GpuAdapter`, `GpuLimits`, feature exactness classes |
| UI | `Notification` effect, command for canvas resize, keymap profile format |
| MCP | pairing and listener protocol |
| SEC | capability checks before effects execute (`security/`) |
| VER | conformance harness and golden-image rules |
| AUTO | headless binary composition |

PLAT's dependents: every area that names a platform capability (SYN, GEO, RAS, ASE, EDIT, REN, RIG, PHY, ANI, ENV, EXP, PER, MCP, UI, SEC, PERF, VER).

## 6. Data structures

Defined in [types.md](types.md) (all in the core crate `eidovra-platform-model`): `ClipboardKind`, `ClipboardRequest`, `ClipboardPayload`, `ClipboardImage`, `ClipboardOutput`, `FileToken`, `FileRef`, `FileFilter`, `FilePurpose`, `FilePickRequest`, `FilePickOutput`, `FileWriteRequest`, `FileWriteEntry`, `FileWriteOutput`, `FileWriteRecord`, `ExternalTarget`, `PointerDeviceId`, `PointerKind`, `PressureSource`, `TiltSource`, `PointerPhase`, `PointerSourceInfo`, `PointerSample`, `CapabilityState`, `CapabilityHandling`, `CapabilityId`, `CapabilityEntry`, `CapabilityReport`, `PlatformProfile`, `GpuBackendName`, `GpuAdapterKind`, `WorkerMessage`, `WorkerInput`, `JobKindTag`, `WorkerPoolConfig`.

Errors: [errors.md](errors.md) §1 `PlatformError`.

Build data: `manifest.json` schema in [build-packaging.md](build-packaging.md) §3.

## 7. Public interfaces

- Adapter traits: `ClipboardAdapter`, `FileAdapter`, `TimerAdapter`, `NotifyAdapter`, `ExternalAdapter`, `PointerSource` ([boundary-adapters.md](boundary-adapters.md) §3).
- Browser entry points `init`, `start`, `worker_main` ([browser-host.md](browser-host.md) §2.3).
- Native entry points: the `eframe::run_native` call of `eidovra-app-native` and the `eidovra-cli` command dispatcher (AUTO).
- No command or query. PLAT owns no `cmd:` or `qry:` namespace (contracts §9.1). Capability reports are read through the Diagnostics panel and through MCP as the MCP owner exposes them; PLAT's contribution is `CapabilityReport`.

## 8. Functional transformations

| Transformation | Input | Output | Where |
|---|---|---|---|
| Start-up probe | host environment | `CapabilityReport` or `PlatformError` at start | native-host §2, browser-host §1.1 |
| Backend selection | preference, adapter list, probe results | `GpuBackendName` | native-host §3, browser-host §3.1 |
| Pointer conversion | physical position, scale factor, pressure source | `PointerSample` | native-host §2.2, §4; browser-host §8 |
| Key mapping | browser or native key event and profile | command chord | browser-host §9, native-host §4.1 |
| Clipboard image validation | `ClipboardImage` | `Result<(), PlatformError>` | types.md §1 |
| File request mapping | `FilePickRequest` and host | adapter call, `FilePickOutput` | boundary-adapters §3.3 |
| Worker pool sizing | `hardware_concurrency` | pool size | browser-host §7.1, types.md §7 |
| Canvas sizing | CSS size, device pixel ratio, adapter limit | backing store size | browser-host §2.1 |

## 9. Algorithms

- **Pen pressure, tilt and eraser selection**: first available source of the device's row in native-host §4.3 (ADR-0916); pressure fallback `1.0`; tilt fallback `(0.0, 0.0)`; eraser fallback `false`; pressure clamped to `[0, 1]`, tilt to `[-90, 90]`; non-finite values rejected (types.md `PointerSample::new`).
- **Physical-to-logical conversion**: `logical = physical / scale_factor`, computed in `f64`, rounded to 1/256 point for egui (native-host §2.2).
- **Worker pool size**: `clamp(hc − 1, 1, 4)` or `2` when unknown (ADR-0912).
- **Canvas backing store**: `min(round(css × dpr), max_texture_dimension_2d)` per axis.
- **State hash for conformance**: `state_hash` of ADR-1109 §1, over the `project` layer only; `derived`, `session` and `ui` are excluded (conformance §3). The definition is not restated here.
- **Build identity**: BLAKE3 of canonical `manifest.json` minus `build_id` (build-packaging §8); each host takes it from a file outside the digest set (build-packaging §8.1).

No published algorithm beyond BLAKE3 (ADR-0006), SHA-256 (export) and wgpu's own adapter selection is used. Parameters are given above.

## 10. State transitions

- **Capability state**: `Pending` → `Available` | `Degraded` | `Unavailable` once, after the start probes. `Pending` never returns after the first frame. Device loss moves CAP-PLAT-CONTEXT to `Degraded` (handling `Fallback`) and back to `Available` on recovery (capability-matrix §2).
- **GPU device**: `Ready` → `Lost` (device lost or context lost) → `Ready` (recreated), or `Failed` after three consecutive failed recreations. `Failed` is terminal until restart: the host autosaves, shows the error panel and stops presenting (ADR-0909).
- **Worker**: `Starting` → `Ready` (matching build and protocol) | `Terminated` (mismatch at `Ready`, or no `Ready` within 5 s); `Ready` → `Failed` on error; a failed worker's jobs move to other workers once. When no worker is Ready, the pool is in main-thread fallback (browser-host §7.5). The store worker follows browser-store-worker.md §2 and §5 instead.
- **Dirty flag and unload listener**: listener registered ⇔ dirty flag set (AC-PLAT-017.1).
- **File token**: `Issued` → `Released` (on `release`) or `Expired` (session end); tokens are never reissued.

## 11. Mathematical semantics

- Scale conversion: `x_logical = x_physical / s`, `s ∈ {1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0}` among the tested values; the round trip error is at most `0.5` device pixel (AC-PLAT-004.2).
- Pressure clamp: `p' = min(max(p, 0.0), 1.0)` for finite `p`; `NaN` and infinities map to `1.0`.
- Pool size: `size(h) = min(max(h − 1, 1), 4)` for known `h`.
- Wasm pages: `pages = bytes / 65536`; budget `49152` pages; ceiling `65536` pages.
- Canvas: `w' = min(round(w_css × d), L)` with `L = max_texture_dimension_2d`.

All arithmetic on these values uses `f64` or `u64` with the saturating helpers of `eidovra-math`; no floating-point value reaches domain state (contracts §10.4).

## 12. Invariants

- INV-PLAT-001: platform APIs appear only in boundary crates and composition roots.
- INV-PLAT-002: no capability is removed silently; every Degraded or Unavailable entry has a handling.
- INV-PLAT-003: the browser keymap binds no reserved chord.
- INV-PLAT-004: each effect produces at most one platform call per adapter.
- INV-PLAT-005: handles and paths never reach core-visible values.
- INV-PLAT-006: a job's output bytes are the same on a thread and on a worker.

Definitions: [requirements.md](requirements.md) §6.

## 13. Error behaviour

Every host-facing failure is a `PlatformError` with a stable `err:platform.*` code ([errors.md](errors.md)). Start-up failures are shown in the start-up panel (browser) or a native message box (native) and never produce a partial window or canvas. Runtime failures return as `EffectResult` failures; the runtime never panics on them. Device loss and worker failure have their own recovery rules (§10).

## 14. Edge cases

- Scale factor changes while a stroke is in progress: the stroke keeps the logical coordinates it already has; new samples use the new scale (native-host §2.2).
- A pen that reports pressure `NaN` or infinity: sample uses `1.0` and source `Fallback` (types.md).
- A browser without Clipboard image support: image writes offer Download (browser-host §10).
- Hardware concurrency reported as 1: pool of 1 worker.
- No hardware GPU adapter at start: the software adapter is requested (ADR-0917); no adapter of either kind: the application does not start on either host (ADR-0909); `eidovra-headless` remains usable.
- `navigator.storage` absent (very old or restricted browser): `browser_unsupported` at start (ADR-1640).
- Private browsing with OPFS denied: `storage_unavailable`, download-on-save.
- Monitor with a scale factor above 3.0: handled by the same conversion; the canvas clamp applies.
- Pointer queue overflow (4096 samples in one frame): the drop is logged and the active stroke ends at the last delivered sample (native-host §12).
- Pinch on a browser without `gesturechange`: the `ctrlKey` wheel zooms instead (capability-matrix CAP-PLAT-PINCH).
- Linux pen with neither XInput2 nor the Wayland tablet protocol available: pressure `1.0`, tilt `(0.0, 0.0)`, eraser `false`, the three pen rows Degraded with the Diagnostics note; no error (ADR-0916).
- Save while quota is nearly full: refused before writing (AC-PLAT-025.1).
- Opening a file with a name longer than 255 bytes: display name truncated to 255 bytes at a character boundary.
- A worker that never sends `Ready`: terminated after 5 seconds, its jobs re-queued once. When no worker is Ready at all, jobs run on the main thread at 4 steps per frame (browser-host §7.5).
- Timer requested for a time already past: delivered at the next event-loop turn (browser: 0 ms timeout).

## 15. Resource constraints

| Resource | Limit | Where defined |
|---|---|---|
| Browser wasm memory | initial 256 pages (16 MiB); main budget 3 GiB (49,152 pages); each worker 1 GiB (16,384 pages); total 7 GiB; ceiling 4 GiB per instance | browser-host §4, ADR-0915 |
| File read or write | 512 MiB | REQ-PLAT-009 |
| Clipboard image | 4096 × 4096 pixels, RGBA8 | types.md §1 |
| Clipboard text | 1 MiB per write | types.md §1 |
| Worker message payload | 128 MiB | REQ-PLAT-014 |
| Worker count | browser 1..4; native 1..8 | ADR-0912, native-host §11 |
| Worker input cache | 256 MiB per worker (browser) | browser-host §7.2 |
| Worker startup timeout | 5 s | browser-host §7.4 |
| Timer granularity | native event loop; browser whole milliseconds, browser clamps apply | native-host §7, browser-host §11.3 |
| Canvas texture dimension | adapter `maxTextureDimension2D` (required minimum 2048, browser-host §3.5) | browser-host §2.1 |
| Bundle | wasm 16 MiB, gzip 5 MiB, total 24 MiB, fonts 4 MiB | build-packaging §11 |
| Native executable | 60 MiB per target | build-packaging §11 |
| Notification message | 512 bytes (UI bound); detail 2048 bytes | types.md §4 |
| Pointer samples queued per frame | 4096 (overflow handling in native-host §12) | native-host §11 |

## 16. Platform considerations

- Windows, macOS, Linux and the browser are compared in [capability-matrix.md](capability-matrix.md). The per-host detail is in [native-host.md](native-host.md) and [browser-host.md](browser-host.md).
- Browser WebGPU facts and supported browsers: [technology-baseline.md](technology-baseline.md) §4.2, ADR-1640.
- Pen pressure, tilt and eraser per OS: native-host §4.3 and ADR-0916 (which supersedes the source table of ADR-0910).

## 17. Security considerations

- No browser path can reach the file system except through user-activated pickers (File System Access, file input, download). No path is exposed (INV-PLAT-005).
- The browser performs no network request except to its serving origin and the loopback pairing socket (REQ-PLAT-015). No third-party origin is loaded at run time.
- The native MCP listener and the pairing listener bind loopback `127.0.0.1` only (REQ-PLAT-015).
- The browser pairing origin allowlist (`pairing.origins`) is MCP's rule (mcp/hosting.md §4); the browser shows the refusal message of browser-host §11.4.
- External open is restricted to `https` and `mailto` (REQ-PLAT-019); no program is run from a target.
- The browser cannot spawn processes (REQ-PLAT-016); MCP that needs a process runs in the native host.
- Secrets: the pairing token is generated by the host and typed by the user; PLAT stores no credentials. The token is never written to the OPFS store or to logs.
- Platform file imports are bounded in size before parsing (512 MiB) to limit denial of service.
- Worker messages are validated for size before posting and decoded with the canonical decoder, which rejects trailing bytes.
- The bootstrap files contain no application logic and no third-party script (ADR-0002).

## 18. Interaction behaviour

- Keyboard: browser chord alternatives and reserved-chord handling ([browser-host.md](browser-host.md) §9.1); native keys with `Mod` mapping ([native-host.md](native-host.md) §4.1).
- Window title and document title: native-host §2.1 and browser-host §2.1, one string from the UI view model.
- Pointer: physical-to-logical conversion, pressure per source (native-host §4.3, browser-host §8).
- Fullscreen: transient activation required; Escape never bound while fullscreen (browser-host §9.3).
- Clipboard: gesture-bound in the browser; paste events read the canvas `paste` data when the Clipboard API read is refused (browser-host §10).
- Unload: `beforeunload` only while dirty (browser-host §11.5).
- Dialogs: synchronous and modal on native; the UI pauses playback and issues no command while a dialog is open (native-host §5.1).
- Focus and window state for native windows follow winit's events; the UI owner states focus behaviour (UI).

## 19. Testing requirements

The conformance set of logs, the state and export hashes, the host classes and the fallback tolerances are in [conformance.md](conformance.md). Every test is listed with its `Verifies` links in conformance §7. Every requirement has at least one test.

## 20. Acceptance criteria

The acceptance criteria are defined with their requirements in [requirements.md](requirements.md). The criteria of this index are those of REQ-PLAT-001 to REQ-PLAT-035.

## Terms

- **Platform capability** (`term:platform-capability`): A feature of a host that the application relies on, with a row in the capability matrix and a state (Available, Degraded, Unavailable, Pending).
- **Capability handling** (`term:capability-handling`): The defined behaviour when a platform capability is missing: Fallback, Degraded, Redirect, HostRequired or Refuse. Never a silent removal.
- **Platform profile** (`term:platform-profile`): The host class of a running process (native Windows, native macOS, native Linux, browser, headless), reported in `CapabilityReport`.
