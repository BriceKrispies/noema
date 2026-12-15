# PLAT interfaces

Owner: PLAT. Index: [index.md](index.md).

## Consumes

| Owner | Identifier or artefact | What PLAT needs from it |
|---|---|---|
| ARCH | `type:Effect`, `type:EffectResult`, `type:EffectOutput`, `type:EffectFailure`, `type:TimerRequest`, `type:JobKind` | Variant names and payload slots exactly as effects-jobs §1 and §2; `EffectFailure { code, message, retryable }`; the `JobKind` discriminant table used by `JobKindTag` |
| ARCH | `eidovra-runtime` `EffectRunner` and timer wake sink | A `Fn(Timestamp)` wake sink that delivers `Command::App(Tick { now })`; call order of effects (ADR-0106) |
| ARCH | `eidovra-jobs` job adapter trait | The step protocol (`step`, `Progress`, cancellation) that the worker message protocol carries |
| ARCH | `eidovra-archlint` rule set and the platform-name list of INV-PLAT-001 | Rule that platform APIs appear only in boundary crates (TEST-PLAT-014) |
| ARCH | crate-graph §4 allow-list | Rows for the crates in Contract issue C-PLAT-02, and the row for `sha2` (ADR-0914) |
| ARCH | `effects-jobs.md` §3.3 progress reporting | Progress is recorded every 16 steps on every host (browser-host §7.3, §7.5); ARCH should reference this value (C-PLAT-08) |
| DATA | `type:ErrorCode`, `type:Timestamp`, `type:ContentHash`, canonical encoding and JSON rules (ADR-0006, ADR-0202) | Types and encodings used by `WorkerMessage`, `PlatformError::code` and state hashing |
| PER | `StoreAdapter` trait; `eidovra-store-fs` and `eidovra-store-opfs` crates; OPFS layout inside `eidovra/projects/` | Store effects run by the adapters of boundary-adapters §1; OPFS quota rule use (AC-PLAT-025.1); atomic rename rule (browser-host §5) |
| REN | `type:GpuLimits`, the `type:GpuBackend` trait and `type:GpuCapability` (ADR-1641), the exactness classes and tolerances per feature (`gpu-capabilities.md`) | Backend selection result, limits passed at device creation, the fallback path for every compute, atomics or linear-interpolation feature (CAP-PLAT-GPU-COMPUTE, CAP-PLAT-GPU-ATOMIC, CAP-PLAT-GPU-LINEAR, CAP-PLAT-LINEAR-SHADER); the compute and atomics states of capability-matrix §2.1 are the facts feature modes A and C read |
| REN | feature exactness tolerance of continuous geometry preview | The per-feature exactness the backend comparison of conformance §5 uses where REN gives one |
| UI | `Command` variant for canvas and window resize; `type:DockTree`; `type:Notification` effect payload rendering; the keymap profile file format including the `browser` profile | Command sink for `ResizeObserver` and DPI changes; keymap profile data (browser-host §9.1 is the reserved list the profile must satisfy); window title and document title string from the view model (native-host §2.1, browser-host §2.1); emission of egui `ViewportCommand` values each frame for window operations (native-host §13) |
| UI | the Diagnostics panel | Display of `CapabilityReport`, pressure state notes, `gpu.backend` preference |
| MCP | pairing protocol, token rules and the `pairing.origins` allowlist (mcp/hosting.md §4); `eidovra-mcp-host` listener API | The loopback bind rule (REQ-PLAT-015) and the connection the browser opens (browser-host §11.4); MCP transports |
| SEC | capability check before an effect executes (`security/`) | Ordering: the host checks capabilities before calling any adapter (effects-jobs §8) |
| VER | conformance harness conventions, golden image directory and comparison tool | The `fixtures/conformance/` layout (conformance §2) and the golden comparison method used by TEST-PLAT-019 |
| AUTO | headless command dispatch and exit codes | Composition of `eidovra-cli` without window crates (REQ-PLAT-029) |
| EXP | determinism rules `export/compile-pipeline.md` §6, `export/raster-maps.md` §2.2 | Use of the PLAT pins for zlib (`miniz_oxide`) and SHA-256 (`sha2 =0.11.0`, ADR-0914) |
| EXP | PNG and GIF rules in `editor/pixel-editor/formats/png-gif.md` | Use of the `png` and `gif` pins; no PLAT behaviour beyond the codec pins |
| GEO | `geometry/vectors-transform.md` requirement of GEO's own f64 vector, quaternion and matrix types (rulings-r1 R1.3, ADR-0109) | No PLAT pin; the compile test TEST-PLAT-002 checks that the core links no third-party vector crate |
| SYN | `REQ-SYN-032` (wasm32 and WebGPU notes for `rasterize`) | Statement that the platform notes live in `platforms/` (already satisfied by technology-baseline §4 and browser-host §3) |

## Provides

| To | What | Where |
|---|---|---|
| ARCH | `ClipboardRequest`, `ClipboardOutput`, `FilePickRequest`, `FilePickOutput`, `ExternalTarget` as effect payloads for `Effect::Clipboard`, `Effect::PickFile`, `Effect::OpenExternal` | types.md §1–§3 |
| ARCH | `PlatformError` codes as `EffectFailure.code` values | errors.md |
| ARCH | `TimerAdapter` and `NotifyAdapter`, `ExternalAdapter`, `ClipboardAdapter`, `FileAdapter` traits | boundary-adapters.md §3 |
| ARCH | `WorkerMessage`, `WorkerPoolConfig` for the job transport | types.md §7 |
| REN | `CapabilityReport.gpu_backend`, the `CAP-PLAT-GPU-COMPUTE` and `CAP-PLAT-GPU-ATOMIC` entries, limits the backend reports (browser-host §3.5), the fallback capability list | capability-matrix §2.1 and §3, browser-host §3.5
| REN | the capability rule: a feature names the capability it needs and the backend reports it (ADR-1641); no WebGL path exists (ADR-1640) | ADR-1640, ADR-1641 |
| UI | `PointerSample`, `PointerSourceInfo`, `PressureSource`, `PointerKind`; the reserved chord list of the browser profile (`NotificationDelivery` no longer exists; `NotifyAdapter` takes the UI `Notification`, ADR-0920 §2) | types.md §4–§5; browser-host §9.1 |
| UI | canvas and DPI facts for the window (`pixels_per_point`, physical to logical rule) | native-host §2.2; browser-host §2.1 |
| MCP | loopback-only listener rule, `rmcp` pin `=3.12.1`, the `tungstenite` pin | REQ-PLAT-015; technology-baseline §2.2 |
| PER | OPFS root path, quota check before save, atomic write rules, `navigator.storage.persist` request | browser-host §5; native-host §10 |
| PER | filesystem roots for native autosave and preferences | native-host §10 |
| EXP, ASE | zlib and codec pins: `miniz_oxide =0.9.1`, `png =0.18.1`, `gif =0.14.2`; SHA-256 pin `sha2 =0.11.0` | technology-baseline §2.2 |
| SYN, GEO, RAS | the libm pin `=0.2.16` for `eidovra-math` (no vector-crate pin: rulings-r1 R1.3) | technology-baseline §2.2 |
| AUTO | `eidovra-cli` host profile `Headless` and its adapter set | boundary-adapters §5 |
| VER | host classes, state and export hash definitions, fallback tolerances | conformance §3–§5 |
| SEC | the list of platform effects and their handlings (for capability checks) | capability-matrix; types.md |
| all | the `platform` error namespace and the `err:platform.*` codes | errors.md |

## Contract issues

These are conflicts or gaps that a binding document (contracts.md or an ADR) must resolve. PLAT follows the binding document as written until the issue is resolved, as the brief requires (contracts rules, §17).

Round-2 status (integration, after rulings-r1):

| Issue | Status | Where |
|---|---|---|
| C-PLAT-01 glam in the core | resolved by rulings-r1 R1.3: `glam` removed from technology-baseline §2.2 and TEST-PLAT-002; GEO defines its own types (ADR-0109) | technology-baseline §2.2, conformance §7 |
| C-PLAT-02 allow-list rows | partly open: `windows` and `objc2-app-kit` have ADR-0120 rows; `x11rb` and `wayland-protocols` need ARCH rows (DEF-ARCH-R2-700); `sha2`, `rmcp`, `png`, `gif`, `miniz_oxide`, `schemars` rows are ARCH's | technology-baseline §2.2 |
| C-PLAT-03 rmcp | MCP's citation, not PLAT's; PLAT pins `=3.12.1` | technology-baseline §2.2 |
| C-PLAT-04 `err:platform.*` registration | resolved by rulings-r1 R7.8 and contracts §16 | errors.md |
| C-PLAT-05 eidovra-math owner | open; the `libm` pin is unchanged; ownership is ARCH's or MATH's | technology-baseline §2.2 |
| C-PLAT-06 capability states in the UI | open for UI: UI consumes `CapabilityReport` (types §6) and the new fields `gpu_adapter`, `TiltSource` and the pen rows | types §6, capability-matrix §3 |
| C-PLAT-07 GPU presentation and rename durability | resolved: rulings-r1 R5.2 and contracts §13 (amended), ADR-0917; Windows write-through by ADR-0918 | native-host §3, §5.4; browser-host §3.1 |
| C-PLAT-08 progress cadence | resolved by rulings-r1 R2.10: 16 steps on every host, progress excluded from the hash (ADR-1109) | native-host §11, browser-host §7.5, conformance §3 |

New consumption and provision, round 2:

| Direction | Owner | Item | Where |
|---|---|---|---|
| Consumes | ARCH | `Effect::WriteFiles(FileWriteRequest)` and `EffectOutput::WriteFiles(FileWriteOutput)` (effects-jobs §1, §2; contracts §5) | types §2 |
| Consumes | EXP | the write protocol of `export/compile-pipeline.md` §8 (staging folder, verification, rename order), executed by PLAT's `FileAdapter::write` | boundary-adapters §3.3 |
| Consumes | ARCH | the core crate `eidovra-platform-model` as the placement of every type of types.md (rulings-r1 R1.1) | types.md header |
| Consumes | ARCH | allow-list rows for `x11rb` and `wayland-protocols` (DEF-ARCH-R2-700) | technology-baseline §2.2 |
| Provides | UI | `PointerSample` with `phase`, `tilt`, `eraser`; `PointerPhase`; `TiltSource`; `GpuAdapterKind` in `CapabilityReport` | types §5, §6 |
| Provides | ARCH | `FileWriteRequest`, `FileWriteOutput` as the payloads of `Effect::WriteFiles` and `EffectOutput::WriteFiles` | types §2 |
| Provides | EXP | `FilePickRequest::PickDirectory` and `FilePickOutput::Directory`, the folder token of `ExportDestination::Directory` | types §2 |
| Provides | PER | `windows` and POSIX durable-replacement calls of ADR-0918 for the pack-format §4 rules | native-host §5.4 |

### C-PLAT-01 — glam in the core (resolved by rulings-r1 R1.3)

- **Resolution:** GEO defines its own `f64` vector, quaternion and matrix types (ADR-0109). No vector crate is in any class, the core or the runtime. The `glam` pin was removed from technology-baseline §2.2 and the allow-list request is withdrawn. Contracts §10.3 is amended by R1.3 to drop the glam reference.
- **Effect here:** PLAT holds no `glam` pin and no clippy list for it. TEST-PLAT-002 (conformance §7) checks that `eidovra-geometry` compiles against GEO's own types only.

### C-PLAT-02 — crates missing from the allow-list

- **Conflict:** crate-graph §4 names no row for `miniz_oxide`, `png`, `gif`, `schemars`, `rmcp`, `arboard`, `rfd`, `open`, `egui_dock`, `winit`. Under crate-graph §4 any unlisted crate is forbidden in every class.
- **Requested resolution:** rows added by ARCH ADR with the classes given in technology-baseline §2.2 "Used by". `rmcp`, `schemars`, `png`, `gif`, `miniz_oxide` are core or tool; `arboard`, `rfd`, `open`, `egui_dock`, `winit` are boundary only.
- **Also needed:** `sha2` (ADR-0914). The platform-binding crates for pen pressure on Windows and macOS are not needed in version 1 (ADR-0910); a later ADR that pins them requests their rows.

### C-PLAT-03 — rmcp version in mcp/protocol.md

- **Conflict:** `mcp/protocol.md` line 19 cites `rmcp` 3.6.0 as the latest crate version and an `rmcp-v3.9.0` release. crates.io on 2026-12-07 gives 3.12.1 as the newest stable crate, with `rust_version` 1.88 (technology-baseline §2.2).
- **Requested resolution:** MCP changes its citation to the pin `=3.12.1`, or PLAT's pin is revised by a new ADR if MCP has a reason to stay on another version.

### C-PLAT-04 — contract for `err:platform.*`

- **Gap:** contracts §9.1 lists command and query namespaces only; it does not say where error namespaces are registered. PLAT uses the `platform` error namespace for its codes (errors.md). ARCH's `err:app.*` and the `err:validate.*` codes are used elsewhere.
- **Requested resolution:** contracts §16 or ARCH's error registry lists `platform` as a namespace owned by PLAT.

### C-PLAT-05 — eidovra-math wrapper ownership

- **Gap:** contracts §10.3 names the `eidovra-math` wrapper and GEO assumes it provides `eidovra_math::trig` with `sin`, `cos`, `acos`, `pow` (geometry/_interfaces.md item 5). No owner is named for the wrapper's functions. PLAT pins `libm =0.2.16` only.
- **Requested resolution:** ARCH or MATH names the owner of the wrapper module; PLAT's pin is the dependency it uses.

### C-PLAT-06 — capability states in the UI

- **Gap:** the Diagnostics panel and the tool options must show `Degraded` states (capability-matrix §4 rule 2), but UI's specification is not yet written against the `CapabilityEntry` type.
- **Requested resolution:** UI consumes `CapabilityReport` as defined in types.md §6.

### C-PLAT-07 — GPU presentation and rename durability

- **Conflict:** contracts §13 says that when a GPU capability is missing the feature falls back to canonical CPU output. The interface is drawn by egui through wgpu on both hosts (ADR-0983, ADR-0001), so there is no presentation path without a GPU device. The contract text presumes one.
- **Effect here:** ADR-0909 refuses to start without a GPU adapter and, after three failed recreations, autosaves and stops presenting. Canonical CPU rendering remains the authority for export, headless runs and replay.
- **Requested resolution:** contracts §13 (or ARCH and REN) confirms that presentation requires a GPU device and that the CPU fallback is for feature paths, not for the interface.
- **Second part:** PER (`persistence/pack-format.md` §4) requires `MOVEFILE_WRITE_THROUGH` for Windows renames. No Windows binding crate is pinned, so the native adapter uses `std::fs::rename` (native-host §5.4). PER should confirm that its recovery rule is sufficient on Windows without write-through.

### C-PLAT-08 — progress cadence

- **Gap:** `effects-jobs.md` §3.3 does not state how often progress is recorded. PLAT fixes 16 steps per batch on both hosts (browser-host §7.3, native-host §11 by `Run.step_budget`), and excludes `JobRecord.progress` from the conformance state hash (conformance §3).
- **Requested resolution:** ARCH references the cadence in effects-jobs §3.3.

## Verification handoff to VER

- Test catalogue: conformance §7 (TEST-PLAT-001 to TEST-PLAT-042).
- The conformance log set (conformance §2.1) is produced by the owners' tools; VER owns its fixture directory policy.
- The browser harness (`eidovra-conformance`) and the native harness are tools; their ownership is VER's.
