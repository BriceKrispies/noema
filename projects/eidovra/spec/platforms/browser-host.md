# Browser host

Owner: PLAT. Index: [index.md](index.md). Facts and sources: [technology-baseline.md](technology-baseline.md) §4. Decisions: ADR-0002, ADR-0903, ADR-0904, ADR-0909, ADR-0911, ADR-0912, ADR-0915 (total ceiling amended by ADR-1642), ADR-0916 (pen binding), ADR-0917 (GPU presentation), ADR-1640 (WebGPU only, supported browsers, unsupported page; supersedes ADR-0902 and ADR-0913), ADR-1641 (GPU backend interface), ADR-1642 (browser numbers, one owner each).

The browser host is `eidovra-app-web` (wasm32 binary, composition root) with `eidovra-platform-web`, `eidovra-store-opfs` (PER), `eidovra-jobs` (ARCH) and `eidovra-gpu` (REN) as its boundary crates. It runs the same `eidovra-runtime`, `eidovra-ui` and functional core as the native host. Only the adapters differ.

## 1. Bootstrap

The browser build ships exactly these code files and the data files of build-packaging §3 (ADR-0002 as refined by ADR-0911):

| File | Role | Limit |
|---|---|---|
| `index.html` | Loads the generated module, hosts `<canvas id="eidovra-canvas" hidden>`, carries the build id in `<meta name="eidovra-build-id">` (build-packaging §8.1), shows the start-up error panel and the static unsupported page of ADR-1640 decision 3 | under 100 lines |
| `eidovra_app_web.js` | wasm-bindgen generated glue (generated, excluded from the line limit) | generated |
| `eidovra_app_web_bg.wasm` | the application module (generated) | generated |
| `worker.js` | Worker bootstrap: loads the same module and calls `worker_main()` (§7), or `store_worker_main()` when `self.name` is `"store"` (browser-store-worker.md §1) | under 100 lines |
| `sw.js` | Service worker for offline caching of the static files of §1 only (optional; present in version 1) | under 100 lines |

No other `.js` or `.ts` file is in the bundle. The static check `TEST-PLAT-015` enforces this. None of the bootstrap files contains application logic: they fetch, instantiate, forward messages and show a start-up error.

### 1.1 `index.html` start sequence

1. Feature probe (synchronous, before any import): `window.isSecureContext`, `typeof Worker`, `typeof WebAssembly`, `typeof navigator.storage?.getDirectory`, `typeof navigator.gpu` (WebGPU, the only graphics API of the browser build), and module-worker support, probed by constructing a worker from a `blob:` module URL that posts back. A failing probe shows the unsupported page with `err:platform.browser_unsupported` and the failed probe name (ADR-1640 decision 3). No module is initialized and no canvas is made visible.
2. `await init()` of the generated module.
3. `eidovra_app_web::start("eidovra-canvas", buildId)` (the `WebRunner` start call, §2.2), where `buildId` is the value of the `eidovra-build-id` meta element read before step 2 (§2.3). `start` first negotiates the WebGPU adapter and device (§3.1, §3.5). Only if they are found and meet the required limits does it configure the canvas (§3.6), unhide it and let the runner size it. If no adapter is found it returns `err:platform.gpu_unavailable`, and if a required limit is not met it returns `err:platform.browser_unsupported`; in both cases the canvas stays hidden with no backing store allocated and the unsupported page of ADR-1640 shows the error (ADR-0909).
4. Errors from `start` are shown in the start-up panel with the error code; the page does not reload automatically.

## 2. eframe web runner and canvas

### 2.1 Canvas and title

- One `<canvas id="eidovra-canvas">` element fills the viewport of the page: `position: fixed; inset: 0; width: 100vw; height: 100vh;`, shown only after §1.1 step 3. No other DOM element is rendered by the application; panels, menus and dialogs are egui widgets drawn into the canvas.
- Backing store size = CSS size × `devicePixelRatio`, rounded to whole device pixels, clamped to `max_texture_dimension_2d` reported by the active adapter (`limits.maxTextureDimension2D`, §3.5). Above the clamp the canvas is rendered at the clamped size and the UI scale is unchanged; the viewport renders at reduced resolution and shows the capability state `Degraded` (CAP-PLAT-CANVAS).
- There is no minimum browser window size. Below 1024 × 640 CSS pixels the shell applies the collapse order of ADR-0992, the same as the native minimum, so both hosts show the same layout at the same size.
- `document.title` is set by PLAT to the title string of native-host §2.1 (ADR-0984 decision 4): `Eidovra`, `Eidovra — <project name>` (`Untitled` when unnamed), with ` •` when unsaved changes exist. The UI view model computes the string; PLAT only assigns it.
- A `ResizeObserver` on the canvas triggers a `Command::Ui(...)` through `eidovra-ui` (the UI owner defines the command); the platform adapter itself never mutates state.
- GPU device loss is handled by §3.4. The canvas configuration on resize and on a `devicePixelRatio` change is §3.6.

### 2.2 Runner

- The browser host uses `eframe::WebRunner` (eframe 0.38.0) with `eframe::WebOptions`, whose `wgpu_options` select the backends of §3. The exact entry-point signature was **not verified** in this session (technology-baseline §3.2); `TEST-PLAT-004` pins it at build time.
- `WebOptions` sets: `wgpu_options.supported_backends` to WebGPU only (§3.1); `follow_system_theme` false (the theme is a UI preference, UI owns it); `default_theme` from preferences.

### 2.3 Entry points

| Entry point | Called by | Returns |
|---|---|---|
| `init()` | `index.html` | Module initialized |
| `start(canvas_id: &str, build_id_hex: &str)` | `index.html` | Starts the runner; errors are `JsValue` strings holding an `err:platform.*` code. `build_id_hex` is 64 lowercase hex digits, parsed into `CapabilityReport.build_id`; a value of another form is `err:platform.value_invalid` (field `build_id`) |
| `worker_main(build_id_hex: &str)` | `worker.js` | Installs the job message handler on the worker global scope, then posts `Ready` (§7.3). The only argument is the build id that `worker.js` read from its own URL (§7.1). Messages arrive by `postMessage` on the global scope (ADR-0912) |
| `store_worker_main(build_id_hex: &str)` | `worker.js` | Installs the store message handler on the global scope of the store worker, then posts `Ready` (browser-store-worker.md §2). The argument is handled as in `worker_main` (ADR-0919) |

### 2.4 Build identity delivery

The build id of a running browser module comes from the page, never from the module's own bytes (build-packaging §8.1). `index.html` reads `<meta name="eidovra-build-id">` and passes the value to `start`. `worker.js` reads the `build` query parameter of its own URL (`new URL(import.meta.url).searchParams.get("build")`), which the pool set when it created the worker (§7.1), and passes it to `worker_main` or `store_worker_main`. The module therefore receives the value through `start` or `worker_main`, and the `Ready` message carries the same bytes (TEST-PLAT-056).

## 3. GPU selection and recovery

### 3.1 Backend

The browser host has one GPU backend: the WebGPU API, through wgpu's WebGPU backend. The browser build has no WebGL, WebGL2 or GLES path (ADR-1640 decision 1). A browser that does not provide WebGPU is not supported and receives the unsupported page of ADR-1640 decision 3.

| Order | Backend | Condition | Feature set |
|---|---|---|---|
| 1 | WebGPU (wgpu WebGPU backend) | `navigator.gpu` is present, `requestAdapter()` returns an adapter, and the device created from it meets every required limit and feature of §3.5 (`REQ-PLAT-053`) | the full REN pipeline; each optional capability is used when the adapter reports it (§3.5) |
| — | none | `navigator.gpu` is absent (`err:platform.browser_unsupported`, failed check `webgpu`); or `requestAdapter()` returns `null` (`err:platform.gpu_unavailable`); or a required limit is not met (`err:platform.browser_unsupported`, failed check the limit name) | the unsupported page of ADR-1640 decision 3 names the error and the browsers of ADR-1640 decision 2. The canvas stays hidden, no backing store is allocated and no application is started (ADR-0909) |

The selected backend is reported in the capability report (`type:CapabilityReport`, PLAT) with the value `WebGpu` of `GpuBackendName`, and shown in the Diagnostics panel. The choice is made once at start. The GPU backend interface of the renderer is `type:GpuBackend` (`rendering/gpu-architecture.md` section 9, ADR-1641); the browser host supplies the WebGPU implementation of it through wgpu and no other.

The surface presentation configuration (`Fifo`, `desired_maximum_frame_latency = 1`, acquisition inside S4) is the one of native-host §3.1 (ADR-0921). The browser presents through the canvas context of §3.6, and the frame is paced by `requestAnimationFrame` through eframe's loop.

A WebGPU adapter is an adapter whatever the browser's implementation is, including a software adapter that the browser provides (ADR-0917). The browser host requests no separate software adapter. The interface has no canonical CPU presentation path, so no adapter means the unsupported page of the table above.

**Required capabilities.** The browser build requires three capabilities of the WebGPU core: `Compute`, `StorageBuffer` and `AtomicU32` (section 3.5). An adapter that reports fewer is not a supported browser and receives the unsupported page. The browser build therefore has no presentation path in which the viewport shows canonical output because a compute or atomic capability is missing: `CAP-PLAT-GPU-COMPUTE` and `CAP-PLAT-GPU-ATOMIC` are `Available` at start, or the start is refused. The features A and C of rendering/gpu-capabilities.md are therefore computed on the GPU in every browser that starts. The canonical-output presentation of rendering/gpu-capabilities.md section 8 (rules P1 to P4) remains the contract of any other backend (ADR-1641), and the browser build does not use it for these capabilities. The status line and the Diagnostics entries of the capability probe are unchanged.

### 3.2 Adapter limits and oversize views

- `eidovra-platform-web` reads the adapter's limits once at start-up, after the negotiation of §3.5, and passes them to the core as data, as `type:GpuLimits` (owned by REN, rendering/gpu-architecture §9, a core type). The composition root hands the value to the runtime together with the `CapabilityReport`, and the core receives both in its start-up input (DEF-ARCH-R7-871; ADR-0920 §10). The core never queries the adapter.
- Oversize view (rendering/gpu-architecture §6, REQ-REN-075): when `max(view.width, view.height)` exceeds `max_texture_dimension_2d`, the host does not draw the view on the GPU and does not tile it. It presents the canonical output downscaled by the integer factor `k = ceil(max(width, height) / max_texture_dimension_2d)` with nearest-neighbour sampling, reports `degraded = true`, and the status line names rule P2. The canonical output is unchanged.
- Presentation of the interface needs a GPU adapter; a software adapter is acceptable (rulings-r1 R5.2, ADR-0917), and §3.1 applies to every adapter.

### 3.3 Context

The WebGPU canvas context is not lost while the page is open. A GPU failure is a device loss (§3.4). The canvas context is configured as §3.6 states, and reconfigured on the events listed there, so a device recreation (§3.4) configures the new device on the same canvas before the first frame.

### 3.4 Device loss

- The `GPUDevice.lost` promise of the current device is awaited once per device. When it settles, the host logs its `reason` and `message` through `Effect::Log` (no payload) and posts the device-lost result `err:platform.gpu_device_lost` with `attempt` 1, 2 or 3. The reason strings are those of the W3C WebGPU specification; **not verified** in this session, and TEST-PLAT-078 records the reason each browser class reports. Uncaptured errors of the device are logged the same way and do not change the device state by themselves.
- Each recovery re-requests the adapter (§3.1 order), creates a new device, and configures the canvas for it (§3.6). A lost device is never reused: all its objects are invalid (REN section 7).
- After the third consecutive failed recreation (ADR-0909): the host performs an autosave through the store (§5), CAP-PLAT-GPU and CAP-PLAT-CONTEXT become `Unavailable` with handling `Refuse`, the canvas is hidden, and the start-up error panel shows `err:platform.gpu_device_lost` with the instruction to reload. The autosaved project is recovered on the next start. Nothing is shown as a degraded but working viewport, because no canonical CPU presentation exists (ADR-0909).
- While a recreation is in progress the viewport shows the last canonical frame, the state of CAP-PLAT-CONTEXT is `Degraded` with handling `Fallback`, and the status line reads "Reconnecting the graphics device" until the attempt settles.

### 3.5 Required and optional adapter limits (REQ-PLAT-053)

The host negotiates the adapter in two steps: `navigator.gpu.requestAdapter()`, then `adapter.requestDevice({ requiredFeatures, requiredLimits })`. Required values are fixed by this section. Every other limit or feature is optional and read from the adapter.

| Item | Kind | Value | When not met |
|---|---|---|---|
| `maxBufferSize` | required limit | at least 268435456 (256 MiB, the REN cache budget of gpu-architecture §5) | unsupported page, failed check `maxBufferSize` |
| `maxTextureDimension2D` | required limit | at least 2048 | unsupported page, failed check `maxTextureDimension2D` |
| `Compute` | required capability (WebGPU core; `maxComputeWorkgroupsPerDimension` at least 1) | present | unsupported page, failed check `compute` |
| `StorageBuffer` | required capability (WebGPU core; `maxStorageBuffersPerShaderStage` at least 1) | present | unsupported page, failed check `storageBuffer` |
| `AtomicU32` | required capability (`atomic<u32>` storage in WGSL, WebGPU core) | present | unsupported page, failed check `atomicU32` |
| `maxTextureDimension2D` above 2048 | optional limit | the adapter value; it clamps the canvas (§2.1, REQ-PLAT-031) | not needed; the clamp applies |
| `maxUniformBufferBindingSize` | optional limit | the adapter value | the renderer places frame data in textures where the value is smaller than its uniform block (REN) |
| `timestamp-query` | optional feature | present or absent | per-pass timings are `supported = false` (rendering/commands.md `qry:render.pass_timings`) |

- The values of the required rows are the minimums the renderer uses. The browser's own default values are not stated here: they are read from the adapter (`type:GpuLimits`, rendering/gpu-architecture §9) and recorded by TEST-PLAT-078 and TEST-PLAT-079 for each browser class.
- The device is requested with `requiredFeatures` empty. No optional feature is required.
- A requirement that is not met is never reduced in the request. The host does not request a lower limit to pass; it shows the unsupported page (ADR-1640 decision 3).
- The `wgpu` cargo feature `webgl` is not enabled for the browser build (ADR-1640 decision 1). Only `webgpu` is enabled.

### 3.6 Canvas configuration (REQ-PLAT-054)

- The canvas context is configured with `context.configure({ device, format, alphaMode })` after the device is created and before the first frame. `format` is the value of §3.8 and `alphaMode` is `opaque`.
- The context is configured again, before the next frame, when the canvas backing-store size changes (§2.1) and when `devicePixelRatio` changes. The change is observed with a `matchMedia` query on the device pixel ratio, and with the `ResizeObserver` of §2.1.
- The canvas is shown (§1.1 step 3) only after the first configuration. No frame is presented on an unconfigured context.
- A recreated device (§3.4) configures the same canvas again before its first frame.

### 3.7 Readback and pixel picks (REQ-PLAT-055)

- A value that the user reads (a pixel pick, a colour sample, an inspected value) comes from the canonical CPU output that the core holds. The browser host never reads a value back from the GPU for a pick, and it never calls a synchronous readback, which WebGPU does not provide on the main thread.
- A GPU result that the core needs (for example the timestamp results of `qry:render.pass_timings`) is read back with `GPUBuffer.mapAsync` on a buffer with `MAP_READ` usage. The Promise settles into one `EffectResult` for its `EffectId`, as §6.5 states. The frame loop does not wait for it.
- A `mapAsync` that does not settle keeps its effect in flight until the page unloads (§6.5). The frame loop continues in the meantime.

### 3.8 Texture formats (REQ-PLAT-056)

- The canvas format is the value of `navigator.gpu.getPreferredCanvasFormat()`, read once per device. The browser may return `bgra8unorm` or `rgba8unorm`.
- The renderer's colour targets are `rgba8unorm` with encoded values (rendering/gpu-architecture §12). The presentation pass copies the image to the canvas format by channel mapping only: no value is rounded, scaled or re-encoded. The presented image is a view of the canonical output, and the canonical output is unchanged.
- The format is not hard-coded in any file. A device whose preferred format is neither `bgra8unorm` nor `rgba8unorm` is not supported in version 1 and is shown the unsupported page (ADR-1640 decision 3, failed check `canvasFormat`).

### 3.9 Thread ownership (REQ-PLAT-057)

- The `GPUDevice`, the `GPUCanvasContext` and every GPU buffer and texture belong to the main thread. The canvas is not transferred to a worker, and `OffscreenCanvas` is not used. Reason: eframe's web runner draws the interface on the main thread, and the worker model has no shared memory and no message ports (ADR-0912), so a GPU object in a worker would need a second copy of every frame.
- Job workers (§7) and the store worker (browser-store-worker.md) create no GPU object. They run canonical CPU jobs and store requests only.

### 3.10 Per-browser differences (REQ-PLAT-059)

- The verified facts for the supported browsers are those of ADR-1640 decision 2 (WebGPU availability by browser version and platform). Limits, memory, the preferred canvas format and the device-lost reasons of each browser are **not verified** in this specification. Each is recorded by the conformance step of TEST-PLAT-078 and TEST-PLAT-079 for each browser class, and no limit of a browser class is assumed by the design except the required values of §3.5.
- Safari, Firefox and Chromium-based browsers run the same conformance cases (TEST-PLAT-080). A difference in a recorded value is a finding to be recorded against the class, not a change to the cases.

## 4. Memory

### 4.1 Model

wasm32 linear memory is one contiguous region per instance that only grows (technology-baseline §4.1). This section is the single owner of the browser memory numbers (ADR-1642): `security/supply-chain-and-wasm.md` W-S2 refers to the linker cap below, and `performance/` and `platforms/capability-matrix.md` refer to this table. Each instance has its own budget (ADR-0915, total amended by ADR-1642):

| Instance | Initial pages | Application budget | Hard ceiling (wasm32, `i32`) |
|---|---|---|---|
| Main | 256 (16 MiB) | 3 GiB = 49,152 pages | 65,536 pages = 4 GiB |
| Each job worker | 256 (16 MiB) | 1 GiB = 16,384 pages, including the worker input cache (§7.2) | 65,536 pages = 4 GiB |
| Store worker (ADR-0919) | 256 (16 MiB) | 1 GiB = 16,384 pages | 65,536 pages = 4 GiB |

The page total is at most 3 GiB + 4 × 1 GiB + 1 GiB = 8 GiB of linear memory in version 1 (four job workers at most, one store worker). The module's linker maximum, `--max-memory=3221225472` (3 GiB, 49,152 pages), equals the main-instance budget and is below the 4 GiB wasm32 ceiling; a worker instance of the same module is held to its 1 GiB budget by the helper of §4.2, which runs before every growth.

### 4.2 Budget helper and refusal mechanism

- `eidovra-platform-web` exposes `budget::reserve(bytes: u64) -> Result<(), PlatformError>`. It computes `current = memory.size(0) × 65,536` (the instance's linear memory size in bytes), returns `err:platform.memory_exhausted` with `requested_bytes`, `current_bytes` and `budget_bytes` when `current + bytes` (rounded up to pages) exceeds the instance budget, and otherwise returns `Ok`. It never grows memory itself.
- A `GlobalAlloc` wrapper is **not** used for refusal: `GlobalAlloc::alloc` can only signal failure with a null pointer, and cannot return a typed error. Instead, every boundary allocation whose size depends on input is preceded by `budget::reserve(n)` and performed with `Vec::try_reserve_exact`. These boundary allocations are: file reads (§6), store reads and writes (§5), clipboard decode (§10), worker message decode (§7.3), job input and output buffers, and the worker input cache (§7.2). A `try_reserve_exact` error maps to `err:platform.memory_exhausted` with the same details.
- Core-sized allocations inside the functional core are bounded by the owners' `ResourceLimits` (SYN, RAS tile limits, export limits) before they run. If the allocator fails on an allocation that is not behind `reserve` or `try_reserve_exact`, Rust aborts (`panic = "abort"`, build-packaging §2.1). That abort is the residual risk of this design and is stated here; the conformance suite runs one refused reservation end to end (TEST-PLAT-018).
- A refused allocation leaves linear memory unchanged (AC-PLAT-007.2).

### 4.3 Allocation failure

- A refused reservation returns `err:platform.memory_exhausted` with the requested and current sizes in `details`.
- Command transitions never allocate unbounded memory: the owners' limits (SYN `ResourceLimits`, RAS tile limits, export limits) apply first.
- Large imports are refused before the copy: a file over 512 MiB is refused by §6 (`err:platform.file_too_large`).

### 4.4 Limits table

| Item | Limit | Source |
|---|---|---|
| wasm linear memory budget, main instance | 3 GiB | §4.1, ADR-0915 |
| wasm linear memory budget, each worker | 1 GiB | §4.1, ADR-0915 |
| Single file read | 512 MiB | REQ-PLAT-009 |
| Single worker message | 128 MiB | REQ-PLAT-014 |
| Worker count | 1 to 4 | ADR-0912 |
| Clipboard image | 4096 × 4096 pixels (64 MiB RGBA8) | REQ-PLAT-010 |

## 5. Storage (OPFS)

The store worker, its start-up handshake, its request protocol and its failure rule are in browser-store-worker.md. The rules below apply to every store request, whichever thread carries it.

- Root: `navigator.storage.getDirectory()` → directory `eidovra/`. A saved project is one pack file `eidovra/projects/<project-text>.eidovra`, one per project, with no subdirectory per project. An unsaved project's scratch pack is `eidovra/drafts/<project-text>.eidovra`. `<project-text>` is the `Id<Project>` text form (`persistence/layouts.md` §1). PER owns the whole tree (`persistence/layouts.md` §3.1), and `eidovra-store-opfs` creates it.
- Objects are read and written in the store worker through `createSyncAccessHandle()`, because the synchronous methods exist in Workers only (technology-baseline §4.4). The main thread never touches OPFS synchronously; it sends `StoreRequest`s to the store worker, which is specified in browser-store-worker.md.
- Atomicity: a write is `write` of all bytes followed by `flush()` on the sync access handle. Replacement of a file uses `FileSystemHandle.move()` where the browser supports it (support not verified per browser; TEST-PLAT-021 records it per host class). Where `move()` is absent, the replacement is PER's rule (`persistence/layouts.md` §3.3) and compaction is refused (PER); PLAT supplies no rename. A missing rename after a crash is recovered by the PER owner's rule.
- Quota: `navigator.storage.estimate()` is read before each append batch of the store, which is the PER batch boundary (`persistence/layouts.md` §3.2), and before each whole-file replacement. A batch whose size exceeds the estimated remaining quota (`quota − usage`) returns `err:platform.storage_quota_exceeded` before any byte of that batch is written (AC-PLAT-025.1).
- Two tabs: a second `createSyncAccessHandle()` on a project file held by another tab fails. The store adapter reports `err:store.locked` (PER). The second tab shows the in-page message "This project is open in another tab. Switch to that tab to keep working on it." and opens nothing; no read-only mode is offered in version 1 (AC-PLAT-008.2).
- **Refused open.** A `ReadOnly` open of an OPFS store that the browser refuses with `NoModificationAllowedError` (on WebKit, `InvalidStateError`, which a locked file can also raise) returns `err:store.locked` with no `holder` detail, as `persistence/layouts.md` §4 requires. The same mapping applies to the writable open of the bullet above. A `getFile()` snapshot normally succeeds (`layouts.md` §3.2), so the refusal occurs only when the browser blocks the read. The refused attempt writes 0 bytes and leaves the store untouched (AC-PLAT-008.3). The in-page message stays the only user-facing result; no read-only mode is offered.
- `navigator.storage.persist()` is requested once when the user first saves; the result is stored in preferences and shown in the Diagnostics panel. Denial is not an error.
- `navigator.storage.getDirectory()` failure (private browsing modes that deny OPFS) returns `err:platform.storage_unavailable`; the application then runs read-only from the uploaded project and offers download-on-save (§6.2). It does not silently drop saves.

### 5.1 Start-up probe of recoverable projects

Before the first frame the browser host issues one `cmd:autosave.probe` (`persistence/autosave-recovery.md` §4.1, §4.2), built from the following sources in order, duplicates removed:

1. **Draft stores.** The host lists the `*.eidovra` entries of `eidovra/drafts/` (`persistence/layouts.md` §3.1) with the asynchronous `entries()` iteration of the directory handle from `navigator.storage.getDirectory()`, on the main thread; no sync access handle is used for the listing. Each name is passed as `StoreLocation::Opfs { name }`.
2. **Recent-project entries.** The recent list is UI `prefs` data, stored outside OPFS (`layouts.md` §3.1). The browser host writes each recent entry's `RecentEntry.locator` as the text `opfs:<name>` for a pack in `eidovra/projects/` (`<name>` is the file name, the `StoreLocation::Opfs.name` of `persistence/store-api.md` §2), or as `handle:<token>` for a browser handle; the shell stores the locator unchanged (DEF-UI-R7-874). Each entry in list order whose locator has the form `opfs:<name>` is passed as `StoreLocation::Opfs { name }`. An entry of the form `handle:<token>` is not passed: a `FileToken` is session-scoped (§6.1), so no handle survives a restart, and such an entry is reopened through the picker. Any other form is not passed.

The list is cut to `RECOVERY_PROBE_MAX` (64) with the cut count recorded as an `Effect::Log` record, as on native hosts (`native-host.md` §10.1). Each probe is a `ReadOnly` open through the snapshot of `getFile()`, which takes no lock. A probe refused as in §5 is reported as `autosave.probe_failed` for its location (`autosave-recovery.md` §4.1, step 2) and that location is not listed.

## 6. Files outside the project store

### 6.1 File System Access path

When `typeof window.showOpenFilePicker === "function"` and `typeof window.showSaveFilePicker === "function"`:

- Open: `showOpenFilePicker({ types, multiple: false })`, started under the gesture rule of §9.5. The returned `FileSystemFileHandle` is kept in the adapter's handle table under a `u64` token. The size is read from `File.size` of `getFile()` before any byte is read; above 512 MiB the adapter delivers `err:platform.file_too_large`. Otherwise the bytes are read with `arrayBuffer()` after the reservation of §4.2. The Promise settles as in §6.5.
- Save: the request size is checked before `showSaveFilePicker({ suggestedName, types })` opens (512 MiB limit). The bytes are written with `createWritable()`, `write()`, `close()`.
- Handles are session-scoped. A reused token after an expired handle returns `err:platform.file_handle_expired`.

### 6.2 Fallback path

- Open: a hidden `<input type="file" accept="...">` created on the user gesture. `File.size` is checked as in §6.1, then `Blob.arrayBuffer()` reads the bytes.
- Save: an `<a download>` with an object URL created from the bytes; the browser decides the location. The save dialog's preview states "The browser chooses the download folder" (REQ-PLAT-009, TEST-PLAT-013). The size is checked before the preview is shown.

### 6.3 Limits

Read and write sizes are capped at 512 MiB (REQ-PLAT-009). Files are never read by path; the browser never exposes a path.

### 6.4 Directory picks and export writes

- `FilePickRequest::PickDirectory` uses `window.showDirectoryPicker()` under the gesture rule of §9.5 when `typeof window.showDirectoryPicker === "function"`; the returned handle is kept in the handle table under a `u64` token (`FileToken`), as in §6.1.
- Without `showDirectoryPicker` the pick is delivered as `err:platform.directory_pick_unsupported` and the export destination `BrowserStorage` of EXP is offered instead (`Redirect`). This is delivered at once, through the sink, with no Promise.
- `Effect::WriteFiles` with a directory token writes each file of `FileWriteRequest` in package order through `createWritable()`, `write()`, `close()`, reads the file back with `getFile()` and `arrayBuffer()`, and compares the bytes with the entry's `bytes` (types §2, rule 4 and the read-back paragraph), following the browser write protocol of `export/compile-pipeline.md` §8. Writes are per file and not set-atomic; `FileWriteOutput.atomic` is `false`. Each step is a Promise, and the outcome is delivered once, when the last step settles (§6.5).

### 6.5 Completion of Promise-based effects

Every browser call of §6.1, §6.4 and §10 that returns a Promise is started by the adapter (boundary-adapters §2.1) and settles into exactly one `EffectResult` for its `EffectId` through the `ResultSink`. The mapping of a rejection is:

| Call | Rejection | Delivered as |
|---|---|---|
| `showOpenFilePicker`, `showSaveFilePicker`, `showDirectoryPicker` | `AbortError` (the user closed the dialog) | `FilePickOutput::Cancelled`, a success |
| the same calls | `NotAllowedError` or `SecurityError` | `err:platform.file_read_failed` (reason "refused by the browser") for an open, `err:platform.file_write_failed` (reason "refused by the browser") for a save or a directory pick; retryable |
| `createWritable`, `write`, `close` of `WriteFiles` | any | `err:platform.file_write_failed` (reason "write refused"); the entries already written are not removed by the adapter |
| `getFile`, `arrayBuffer` of a read-back | any | `err:platform.file_write_failed` (reason "read back mismatch") when the bytes differ, else `err:platform.file_read_failed` |
| `navigator.clipboard.read()` | `NotAllowedError` | `err:platform.clipboard_unavailable` (reason "refused by the browser") |
| `navigator.clipboard.read()` or `write()` / `writeText()` | any other name | `err:platform.clipboard_unavailable` with reason the DOM exception name, truncated to 128 bytes |

The adapter adds no timer: a Promise that never settles keeps its effect in flight until the page unloads, and the effect is then lost with the page. Clipboard writes have no `EffectResult`; a rejection of a write is an `Effect::Log` record with the code above (boundary-adapters §2.1).

## 7. Job pool: module workers

### 7.1 Creation

- Count: `clamp(navigator.hardwareConcurrency - 1, 1, 4)`, or 2 if `hardwareConcurrency` is absent (ADR-0912). This formula is the single owner of the browser worker count (ADR-1642): `architecture/effects-jobs.md` section 3.5 and `performance/budgets-interactive.md` refer to it and do not restate it. The store worker of §5 is not counted.
- Each worker: `new Worker("./worker.js?build=" + buildIdHex, { type: "module" })`, where `buildIdHex` is the value that `start` received (§2.4). The script is same-origin. Each worker instantiates the same module file as the main thread (`eidovra_app_web_bg.wasm`), so module code is identical (ADR-0005).
- Worker startup handshake: the worker posts `Ready { protocol: 1, build_id }` as its first message (§7.3). The pool compares `build_id` with its own and, on a difference or a protocol other than 1, terminates that worker at the moment the `Ready` is received, sends it no `Run`, and reports `err:platform.worker_protocol_mismatch` (AC-PLAT-014.2).

### 7.2 Cache

- Each worker keeps a cache of input bytes keyed by `ContentHash`, up to 256 MiB; eviction is least recently used by byte count. The cache is part of the worker's 1 GiB budget (ADR-0915). An input larger than 256 MiB is never cached.
- **Pool mirror.** The pool keeps, for each Ready worker, a mirror of that worker's cache: the same keys, byte counts and recency order. The mirror is changed by the same three events, in the same order, as the worker's cache: a `Cache` message the pool posts, a `Run` the pool posts with `Cached(hash)` (a touch), and the eviction that a `Cache` causes. Messages of one worker are delivered in post order (§7.3), so the mirror equals the worker's cache at every `Run` the pool posts. A terminated worker's mirror is discarded with it.
- **Sending.** The first time the pool sends an input of at most 256 MiB to a worker, it posts `Cache { hash, bytes }` and then `Run` with `WorkerInput::Cached(hash)`. Later sends of that hash to that worker are `Run` with `Cached(hash)` alone. An input larger than 256 MiB is sent as `Run` with `WorkerInput::Bytes`, and no `Cache` is posted for it.
- **Miss.** A `Run` with `Cached(hash)` for a hash the worker does not hold is answered by `Failed` with `err:platform.cache_miss` (types §7). The pool holds the job's input until the job is `Done` or `Failed` for good, so it resends the job to the same worker as `Run` with `Bytes`. This resend is the job's single retry of AC-PLAT-014.3; a second failure is `err:platform.worker_failed`. A miss cannot occur while the mirror and the worker agree, so a miss is reported to the log (`Effect::Log`, no payload) as a defect.

### 7.3 Message protocol

- Transport: `postMessage` on the `Worker` object (pool side) and on the worker global scope (worker side), with `type:WorkerMessage` and `WorkerInput` payloads (types.md §7) and a transfer list of the `ArrayBuffer` of every `Vec<u8>`. The receiver owns a transferred buffer afterwards. No `MessagePort`, no `MessageChannel` and no `SharedArrayBuffer` is used (ADR-0912).
- The message variants (`Ready`, `Run`, `Progress`, `Done`, `Failed`, `Cancel`, `Cache`) and the input variants are those of `type:WorkerMessage` and `WorkerInput`. The variant order there is the encoding order. The three store variants (`StoreRun`, `StoreDone`, `StoreFailed`) are used only between the main thread and the store worker (browser-store-worker.md §3).
- `protocol` is `1` in version 1; a higher or lower value is a mismatch.
- Canonical bytes: the messages are encoded with `postcard` (the canonical encoding of ADR-0006) on both ends, and a decoder rejects trailing bytes. `kind` is the `JobKind` tag from ARCH.
- `Run.step_budget` is the number of `step` calls the worker may execute before posting `Progress`; the pool sets `step_budget = 16` by default, and the same value applies on native hosts (§7.5, effects-jobs §3.3). A message whose payload exceeds 128 MiB is refused on the sender before posting (`err:platform.message_too_large`).
- A message received from a worker is decoded under the reservation of §4.2; a refusal fails the job with `err:platform.memory_exhausted`.

### 7.4 Failure

- A worker that errors or does not answer a `Ready` within 5 seconds of its start is terminated; its jobs are re-queued once on another Ready worker; a second failure of the same job posts `Failed` with `err:platform.worker_failed`. A worker's own refusal of growth (ADR-0915) is a `Failed` with `err:platform.memory_exhausted` and follows the same retry.
- A message that fails canonical decoding, or whose variant belongs to the other role, is a worker failure: the pool terminates that worker, reports `err:platform.message_decode_failed` for the job it held, and applies the retry rule above (AC-PLAT-014.8). The bytes of the message are never interpreted.
- `ErrorEvent` on a worker is logged through `Effect::Log` (ARCH) with the worker index and no payload.
- A worker that reaches `Ready` after the 5 s start timeout is terminated and not used.

### 7.5 Fallback when no worker is Ready

- When the pool has no Ready worker after the start timeout, CAP-PLAT-THREADS is `Degraded` with handling `Fallback`. Jobs then run on the main thread: each frame executes at most 4 job steps across the queued jobs, in queue order. This keeps each frame's work bounded, so the interface stays responsive as long as one step is shorter than a frame. Results are byte-equal to a worker run (INV-PLAT-006; TEST-PLAT-031 compares them).
- The fallback does not change the progress cadence: `Progress` is recorded every 16 steps in both modes (effects-jobs §3.3; conformance §3 excludes `JobRecord.progress` from the state hash).
- A later Ready worker does not change a running main-thread job; the fallback ends when the pool restarts (page reload).

## 8. Pointer input

### 8.1 Mapping

| DOM event | Core input |
|---|---|
| `pointerdown`, `pointermove`, `pointerup`, `pointercancel`, `lostpointercapture` | Two consumers. (a) egui's own pointer events, via eframe's web backend, drive the widgets. (b) `eidovra-platform-web` registers its own `PointerEvent` listeners on `eidovra-canvas` (web-sys) and produces `PointerSample` values with `phase` `Down`, `Move`, `Up` and `Cancel` (`pointerdown` → Down, `pointermove` → Move, `pointerup` → Up, `pointercancel` and `lostpointercapture` → Cancel), with pressure, tilt, eraser, `pointerType` (§8.2) and `time_us` (§8.2). Strokes use (b), because egui's `Touch` event carries neither tilt nor the eraser end. |
| `pointerdown`, `pointerup`, `mousedown`, `mouseup`, `auxclick` with `button` 3 or 4 | `PointerAuxEvent` with `button` Back (3) or Forward (4) and phase `Down` (`pointerdown`) or `Up` (`pointerup`), and `preventDefault` on all five events so that the page does not navigate the history; a host that cannot prevent it reports `CAP-PLAT-POINTER-AUX` `Degraded` |
| `wheel` | egui scroll events; `ctrlKey` is passed through |
| `gesturechange` (Safari) | `PinchInput` with `delta` = the event's `scale` relative to the previous `gesturechange` (types §5) |
| `contextmenu` | prevented on the canvas (egui uses it for its own menus) |

### 8.2 Pressure

The pen binding of the browser is ADR-0916 (rulings-r1 R5.4).

- `pointerType == "pen"` → pressure = `PointerEvent.pressure` clamped to `[0, 1]` (source `BrowserPointerEvent`); a non-finite value is rejected and the sample uses `1.0` with source `Fallback`, state `Degraded` for that event.
- `pointerType == "pen"` → tilt = (`PointerEvent.tiltX`, `PointerEvent.tiltY`) in degrees, each clamped to `[-90, 90]` (`TiltSource::BrowserPointerEvent`); a non-finite component makes the tilt `(0.0, 0.0)` with `TiltSource::Fallback` and `CAP-PLAT-PEN-TILT` `Degraded` for that event.
- `pointerType == "pen"` → eraser = `true` while the eraser end is in contact: `PointerEvent.button == 5` (the eraser button) or the `buttons` bit 32 (eraser). Otherwise `false`. A browser or device that reports no eraser state leaves `eraser == false` and `CAP-PLAT-PEN-ERASER` `Degraded`.
- `pointerType == "mouse"` → the pressure field is set to `1.0` and the source is `NoPressure`; tilt `(0.0, 0.0)` with `NoTilt`; `eraser == false`. The browser's constant `0.5` is never used as data.
- `pointerType == "touch"` → pressure `1.0` with source `Fallback` and `PointerSourceInfo.state` `Degraded`; tilt `(0.0, 0.0)` with `NoTilt`; `eraser == false` (ADR-0920 §2). A touch contact is never reported as pen pressure.
- `time_us` of every sample = `PointerEvent.timeStamp` (milliseconds since the time origin) multiplied by 1000 and rounded half to even to a whole `u64` (ADR-0920 §5).
- The browser pen binding is verified by TEST-PLAT-006 on a W-* class (pressure, tilt and eraser from recorded DOM streams). Until that test passes on a W-* class, the browser pen capabilities are reported `Degraded`.

### 8.3 Pinch

- Safari: `gesturechange` (§8.1) provides `PinchInput`.
- Other browsers: `wheel` with `ctrlKey` zooms the viewport through the same egui scroll-zoom rule. The capability CAP-PLAT-PINCH uses `Fallback`, and the output is compared by the UI tests.

## 9. Keyboard, shortcuts, fullscreen and external open

### 9.1 Reserved chords and alternatives

The browser keymap profile `browser` replaces each chord below by the alternative. The reserved list is a PLAT decision, applied conservatively: a chord marked "yes" is never bound in the browser profile, because at least one supported browser may consume it before the page sees it (the browser behaviour is recorded by TEST-PLAT-011, which records which chords reach the page in each supported browser and fails when a reserved chord is bound). The table is data in the `browser` keymap file, so users can rebind chords that are "not bound" by default.

| Default chord (ADR-0497) | Action | Reserved in browser | Browser alternative |
|---|---|---|---|
| `Mod+N` | New sprite (`cmd:sprite.create`, ADR-1156) | yes | `Mod+Alt+N`, which runs `cmd:sprite.create` (ADR-0024 item 2); New project has no default chord on either profile |
| `Mod+T` | New tab (unused) | yes | not bound |
| `Mod+W` | Close document | yes | `Mod+Alt+W` |
| `Mod+Shift+N` | New window | yes | not bound |
| `Mod+Shift+T` | Reopen closed tab | yes | not bound |
| `Mod+Shift+W` | Close window | yes | not bound |
| `Mod+Q` | Quit | yes | `Mod+Alt+Q` shows "Close this tab in the browser" |
| `Mod+Tab`, `Mod+Shift+Tab` | Next / previous tab | yes | `Mod+Alt+Right`, `Mod+Alt+Left` (next / previous document) |
| `Mod+1` … `Mod+9` | Select tab index | yes | `Mod+Alt+1` … `Mod+Alt+9` |
| `Mod+R`, `F5` | Reload | yes | not bound |
| `Mod+P` | Print | yes | `Mod+Alt+P` (export preview) |
| `Mod+S` | Save | no | `Mod+S` kept; `preventDefault` on keydown; TEST-PLAT-011 records whether any browser opens its own save dialog |
| `Mod+O` | Open | yes | `Mod+Alt+O` |
| `Mod+F` | Find | yes | `Mod+Alt+F` |
| `Mod+L`, `Mod+D`, `Mod+H`, `Mod+J` | Address bar, bookmark, history, downloads | yes | not bound |
| `F11` | Fullscreen | yes | not bound; fullscreen is the View menu item "Fullscreen" with no chord in the browser profile |
| `F12` | Developer tools | yes | not bound |
| `Mod+Shift+I`, `Mod+Shift+J`, `Mod+Shift+C` | Developer tools | yes | not bound |

- `Mod` is Ctrl on Windows and Linux and Cmd on macOS (ADR-0497).
- Alternatives that include `Alt` are subject to AltGr on some Windows layouts; a binding whose physical key produces a character under AltGr on the active layout is disabled for that layout and the menu shows the alternative marked with `(layout)`.
- Chords the table marks "not bound" have no default action in the browser. The user may bind them in preferences; the binding is then accepted and applied when the browser delivers the key.

### 9.2 Keyboard Lock

The application never calls `navigator.keyboard.lock` (ADR-0903). The API is experimental and limited in availability (technology-baseline §4.9).

### 9.3 Fullscreen and Escape

- Fullscreen: `document.documentElement.requestFullscreen()` from the View menu, started under the gesture rule of §9.5. The request is refused with `err:platform.fullscreen_refused` when `navigator.userActivation.isActive` is false or the Permissions-Policy denies it. The refusal outcome in the browser is `Redirect` to an in-app notice: "Fullscreen did not start. Choose View, then Fullscreen again, or use the browser's own full-screen command." The canvas size does not change, because the canvas already fills the page (§2.1). No maximize exists in a page (capability-matrix CAP-PLAT-FULLSCREEN).
- Escape: the application never binds Escape to a command while fullscreen is active, because browsers consume Escape to leave fullscreen. Escape keeps its in-application meaning (cancel the current tool) only when the document is not fullscreen.

### 9.4 External open

- `window.open(url, "_blank", "noopener")` for `https` URLs and a temporary anchor click for `mailto` URLs are started under the gesture rule of §9.5, so the browser does not block them as popups.
- When `navigator.userActivation.isActive` is false, or the browser blocks the call (`window.open` returns `null`), the adapter returns `err:platform.external_unsupported` with `Redirect`: the URL is shown in the in-app notification area with a Copy action (`writeText`, §10).
- Other schemes return `err:platform.open_external_refused` with no call. `RevealFile` returns `err:platform.external_unsupported` (`Redirect` to download).

### 9.5 Gesture rule for browser effects

Gesture-bound effects are: every `PickFile` (open, save, directory), every clipboard read and write (§10), `OpenExternal` for `https` and `mailto`, and fullscreen (§9.3).

1. The browser grants transient activation on `pointerup`, `click`, `keydown` and `paste`. The PLAT listeners of §8.1 and §10 receive these events and queue them as input. The frame that applies that input runs on the next animation frame, and `apply` then issues the frame's effects (runtime.md §3, rule R3).
2. The adapter starts each gesture-bound call in that frame, and first reads `navigator.userActivation.isActive`. When the flag is false the call is not made. Its outcome is the refusal of its row in errors.md: `err:platform.fullscreen_refused`, `err:platform.clipboard_unavailable`, `err:platform.file_read_failed` or `err:platform.file_write_failed` for picks, or `err:platform.external_unsupported`.
3. A call is not made from inside the listener. The listener does not know the frame's decision, and effects run after `apply` (runtime.md §3, rule R3); moving the decision into the listener would move the transition out of the core. The frame starts one animation frame after the listener, which is inside the transient-activation window that the browser grants. The length of that window belongs to the browser and is not a value of this document.
4. The window operations of native-host §13 reach the browser through the same path. The UI emits fullscreen in the frame, and the browser host runs it in that frame under rule 2. No second listener path exists for them.
5. The rule is measured by AC-PLAT-011.1 (no gesture-bound call made with the flag false) and AC-PLAT-013.1 (refusal without activation, no state change).

## 10. Clipboard

- Used only through `eidovra-platform-web` with `navigator.clipboard` (secure context, main thread). Each read and write is a gesture-bound effect of §9.5, and its Promise settles as in §6.5.
- Write image: `ClipboardItem({"image/png": blob})` where `blob` is the PNG encoding of the image (the PNG encoding rules of `editor/pixel-editor/formats/png-gif.md`, using the `png` pin). Written only inside a user gesture. Checked with `ClipboardItem.supports("image/png")` first; a browser without support returns `err:platform.clipboard_format_unsupported` and the UI offers Download (§6.2).
- Write text: `navigator.clipboard.writeText` (or `write` with `text/plain` and `text/html` when an HTML payload is requested).
- Read: `navigator.clipboard.read()` only inside a user gesture (Ctrl+V or the Paste menu item). A `NotAllowedError` returns `err:platform.clipboard_unavailable`, and the UI shows the message "Paste in this browser with Ctrl+V on the canvas or allow clipboard access".
- Image read decoding: the PNG bytes are decoded by the `png` crate in the wasm module under the reservation of §4.2. Before the full decode, the adapter reads the IHDR chunk: bytes 16 to 23 of the PNG (big-endian width and height). A width or height above 4096 returns `err:platform.clipboard_image_too_large` before decoding. The decoded pixels are normalized to straight-alpha RGBA8.
- A paste event listener on the canvas (`paste`) receives `DataTransferItem` contents when `navigator.clipboard.read()` is refused; the event's `clipboardData` is then the source. The listener reads `image/png`, then `text/plain`, with the same IHDR check. This read takes the event's own `DataTransfer` synchronously inside the listener; it is not a `navigator.clipboard` call, so §9.5 does not apply to it.
- Clipboard access is not available in Web Workers (MDN).

## 11. Network, processes, timers, pairing and unload

### 11.1 Network

- The core performs no request. The adapters make only these requests: the module, worker and static files from the origin that served the page; the loopback pairing connection of §11.4; and, in a build configured for the hosted service, `https` and `wss` requests to that one service origin (the `Sync` effect and the room connection; ADR-1602, `service/sync.md`, `collaboration/index.md`). A build without a configured service origin makes none of the last kind.
- No analytics, no update checks, no fonts from third-party hosts. Fonts are bundled by the build (`build-packaging.md` §3).

### 11.2 Processes

- The browser cannot spawn processes. Any MCP server that needs a process runs in the native host (ADR-0010). `Effect::OpenExternal` with a `RevealFile` target is unsupported in the browser (`err:platform.external_unsupported`, handled as in `capability-matrix.md`).

### 11.3 Timers and clocks

- `TimerRequest::WakeAt(ts)` maps to `setTimeout` with the delay `ceil(max(0, ts − now))` in whole milliseconds, where `now` is `performance.now()` expressed in the same epoch as `ts`. The browser may lengthen the wait, as the HTML timer rules allow; playback and autosave tolerate this (REQ-PLAT-018, AC-PLAT-018.2).
- Animation playback uses `requestAnimationFrame` through eframe's loop, not `setTimeout`.
- Elapsed time for the runtime is `performance.now()`, which does not move backwards. `Date.now()` is used only for the metadata field `issued_at` (contracts §8) and is never used for elapsed time or scheduling.

### 11.4 MCP pairing

- The browser connects to `ws://127.0.0.1:<port>` (the `eidovra-host` pairing server, ADR-0010, mcp/hosting.md §4) with a pairing token typed by the user. The connection uses `eidovra-mcp-bridge` and `web-sys` WebSocket. The page never connects to any other origin. `localhost` is not used because the host listens on `127.0.0.1` only.
- The origin allowlist (`pairing.origins`) and the token rules are the MCP owner's. When the host refuses the handshake for origin, the page shows "Pairing refused: this page's origin is not on the host's allowlist. Add it to pairing.origins in the host configuration." The origin text is shown; no path is shown.
- Verification is by the host's accepted-connection record and the pairing record, not by resource timing entries, which do not record WebSocket connections (AC-PLAT-015.1).

### 11.5 Unload

- `beforeunload` is registered only while the session has unsaved changes (the dirty flag of the document set). The handler calls `event.preventDefault()` and sets `event.returnValue`; the browser shows its own confirmation text. When the flag is clear the listener is removed.
- Autosave to OPFS (PER) runs on the timer of §11.3 so an unload normally loses no work.

## 12. Browser-only limits summary

| Item | Value |
|---|---|
| Supported browsers | ADR-1640 decision 2 (WebGPU only; desktop browsers in version 1) |
| Module worker count | 1 to 4 |
| wasm budget, main / per worker | 3 GiB / 1 GiB (8 GiB total: main, four job workers and the store worker, §4.1; owner of these numbers, ADR-1642) |
| File size | 512 MiB |
| Clipboard image | 4096 × 4096 |
| Timer granularity | 1 ms rounding; browser clamps apply |
| Canvas dimension clamp | adapter `max_texture_dimension_2d` |
| Main-thread job steps per frame (fallback) | 4 |
| Progress cadence | every 16 steps |

## 13. WebGPU host requirements

These requirements are the browser constraints of the WebGPU-only build (ADR-1640, ADR-1641). Sections 3.5 to 3.10 state their design; the criteria below are the checks. The conformance tests that run them are in `platforms/conformance.md` section 7.

### REQ-PLAT-053 — Adapter limits are negotiated before start, and an unsupported browser shows a page
- **Statement:** The browser host requests a WebGPU device with the required limits of section 3.5 and starts only when the adapter meets them. A browser that does not meet them is shown the unsupported page, and no application is started.
- **Priority:** must

#### AC-PLAT-053.1 — Required limits are checked before the device is created
- **Criterion:** The device is requested with `maxBufferSize` at least 268435456 and `maxTextureDimension2D` at least 2048, the required values of section 3.5. An adapter whose reported `maxBufferSize` is below 268435456 or whose `maxTextureDimension2D` is below 2048 gets no device; the unsupported page shows `err:platform.browser_unsupported` with the name of the failed limit, and the canvas stays hidden with no backing store allocated.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [adapter_with_limits(max_buffer_size(268435456), max_texture_2d(2048)), adapter_with_limits(max_buffer_size(134217728), max_texture_2d(2048))].
do := [start_app_on_each()].
expect := [met_device_created == true, unmet_device_created == false, unmet_result == Err("platform.browser_unsupported"), unmet_failed_check == "maxBufferSize", unmet_canvas_visible == false, unmet_backing_store_allocated == false].
```

#### AC-PLAT-053.2 — Optional limits and features are read, and absent ones are not used
- **Criterion:** Each optional limit and feature of section 3.5 is read from the adapter once at start. An optional feature the adapter does not report is recorded as absent in `CapabilityReport`, and no pipeline, query set or pass that needs it is created. The `timestamp-query` feature absent gives `supported = false` for per-pass timings and no timestamp query set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [adapter_without_timestamp_query(), adapter_with_timestamp_query()].
do := [start_app_on_each()].
expect := [timestamp_feature_without == "absent", timestamp_query_sets_without == 0, timestamp_feature_with == "present", pass_timings_supported_without == false, pass_timings_supported_with == true].
```

#### AC-PLAT-053.3 — A browser without WebGPU gets the unsupported page and no module
- **Criterion:** When `navigator.gpu` is absent, the page shows the static unsupported page with `err:platform.browser_unsupported` and the failed check `webgpu`, names the browsers and versions of ADR-1640 decision 2 with the instruction to update, and does not initialize the wasm module (`init()` is not called and no worker is created).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_without_webgpu()].
do := [open_page()].
expect := [page_shown == "unsupported", error_code == "platform.browser_unsupported", failed_check == "webgpu", named_browsers == ["Chrome 113", "Edge 113", "Firefox 141 on Windows", "Firefox 145 on macOS 26 on Apple silicon", "Firefox 147 on macOS on Apple silicon", "Safari 26 on macOS 26"], module_initialized == false, workers_created == 0].
```

### REQ-PLAT-054 — The canvas is configured after the device exists and before the first frame
- **Statement:** The canvas context is configured with the device and the preferred format after the device is created, is reconfigured before the next frame when its size or the device pixel ratio changes, and presents no frame before its first configuration.
- **Priority:** must

#### AC-PLAT-054.1 — Configuration order and reconfiguration
- **Criterion:** The first configuration happens after `requestDevice` resolves and before the first presented frame. A canvas resize and a `devicePixelRatio` change each cause exactly one reconfiguration before the next frame. No frame is presented on an unconfigured context. A recreated device configures the canvas again before its first frame.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [start_sequence_recorded(), canvas_at_css(800, 600, 1)].
do := [resize_canvas(1024, 640), change_device_pixel_ratio(2), recreate_device()].
expect := [configure_after_device_creation == true, configure_before_first_frame == true, reconfigure_on_resize == 1, reconfigure_on_dpr == 1, frames_on_unconfigured == 0, configure_after_recreation == true].
```

### REQ-PLAT-055 — Values the user reads come from the canonical output, and GPU readback is asynchronous
- **Statement:** A pixel pick returns the canonical CPU value and never a value read from the GPU. A GPU result that reaches the core is read back with `mapAsync` and is delivered once, as an effect result.
- **Priority:** must

#### AC-PLAT-055.1 — A pick reads the canonical output
- **Criterion:** A pixel pick on the viewport returns the canonical CPU value of that pixel. The browser host performs no synchronous GPU readback during a pick: the count of synchronous readbacks is 0 for every pick in the recorded run.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [viewport_with_canonical_view("c01"), pick_targets(["px(10,10)", "px(200,120)"])].
do := [pick_pixel("px(10,10)"), pick_pixel("px(200,120)")].
expect := [pick_source_each == "canonical", pick_value_each_equals_canonical == true, synchronous_readbacks == 0].
```

#### AC-PLAT-055.2 — A mapped readback settles once and does not block the frame
- **Criterion:** A `mapAsync` read of the timestamp buffer settles into exactly one `EffectResult` for its `EffectId`. While the mapping is pending the frame loop presents frames, so the number of frames presented before the mapping settles is at least 1.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [timestamp_buffer_mapping_pending()].
do := [present_frames(3), settle_mapping()].
expect := [effect_results_for_id == 1, frames_presented_while_pending >= 1].
```

### REQ-PLAT-056 — The canvas format is the browser's preferred format, and presentation maps channels only
- **Statement:** The canvas uses the format that `navigator.gpu.getPreferredCanvasFormat()` returns, and the presentation pass maps channels without changing a canonical value.
- **Priority:** must

#### AC-PLAT-056.1 — Presentation of known pixels is channel-exact
- **Criterion:** For each preferred format that a supported browser returns (`bgra8unorm` and `rgba8unorm`), a known canonical image of 256 by 256 pixels presented through the canvas reads back, with the channel order of that format, to the same byte values as the canonical image, and zero bytes differ. A format other than these two gives the unsupported page with failed check `canvasFormat`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_preferred_format("bgra8unorm"), browser_preferred_format("rgba8unorm"), browser_preferred_format("rgb10a2unorm"), known_canonical_image(256, 256)].
do := [present_each_format()].
expect := [bgra8_bytes_differing == 0, rgba8_bytes_differing == 0, rgb10a2_result == Err("platform.browser_unsupported"), rgb10a2_failed_check == "canvasFormat"].
```

### REQ-PLAT-057 — The GPU device and the canvas belong to the main thread
- **Statement:** No worker creates or uses a GPU object, and the canvas is not transferred to a worker.
- **Priority:** must

#### AC-PLAT-057.1 — No GPU object outside the main thread
- **Criterion:** Across the module, the worker bootstrap and the store worker, no GPU object is created, and no `OffscreenCanvas` is constructed, outside the main-thread module of `eidovra-app-web`. The count of such uses is 0 in every build.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(platform.gpu_objects_created_outside_main_thread == 0) & holds(platform.offscreen_canvas_constructed == 0).
evidence := [static("a search of the built module imports and of the worker bootstrap and store worker sources for GPU object constructors"), static("a search of the same sources for OffscreenCanvas")].
```

### REQ-PLAT-058 — Device loss is recovered three times, then the state is saved and the page says so
- **Statement:** A lost device is recreated up to three times. Before the application gives up, the project is autosaved, and the user is shown the reason and the instruction to reload.
- **Priority:** must

#### AC-PLAT-058.1 — Recreation count, autosave and visible state
- **Criterion:** After `GPUDevice.lost` settles, the host logs the reason through `Effect::Log`, posts `err:platform.gpu_device_lost` with attempt 1, 2 or 3, and recreates the device and the canvas configuration. During each attempt the viewport shows the last canonical frame and the status line reads "Reconnecting the graphics device". After the third consecutive failure the host autosaves once through the store, hides the canvas, and shows the start-up panel with `err:platform.gpu_device_lost` and the instruction to reload. The number of recreation attempts never exceeds 3 in one session.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [device_lost_each_recreation(["unknown", "destroyed", "unknown"]), project_dirty(true)].
do := [run_device_loss_sequence()].
expect := [recreation_attempts == 3, attempts_reported == [1, 2, 3], autosave_writes == 1, canvas_visible == false, panel_error == "platform.gpu_device_lost", frames_shown_as_canonical_during_attempts == true, status_during_attempt == "Reconnecting the graphics device"].
```

### REQ-PLAT-059 — Per-browser values are measured, and every browser class runs the same cases
- **Statement:** The limits, memory, formats and reason strings of each browser are recorded by the conformance run, not assumed. Each supported browser class runs the same cases as the others.
- **Priority:** must

#### AC-PLAT-059.1 — Each browser class records its measured values
- **Criterion:** For each browser class of `platforms/conformance.md` section 4 that is run, the conformance result records the browser version, the adapter identity, the reported required and optional limits, the preferred canvas format, the optional features and the `GPUDevice.lost` reason strings. A value that no official source of ADR-1640 decision 2 states is recorded as measured and is not assumed by the design beyond the required values of section 3.5.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [browser_class("W-CHROME"), browser_class("W-SAFARI"), browser_class("W-FIREFOX-WIN"), browser_class("W-FIREFOX-MAC")].
reference := "ADR-1640".
expect := [recorded_fields == ["browser_version", "adapter_identity", "limits", "preferred_canvas_format", "optional_features", "lost_reasons"], recorded_each_class == true].
```

#### AC-PLAT-059.2 — The same cases run on every backend and browser class
- **Criterion:** The conformance cases of `platforms/conformance.md` section 7 run on every backend of the set in `platforms/capability-matrix.md` section 2.2 and on every browser class of section 4 that is run. Each run yields the same state hash and the same export hashes as the reference run on the canonical CPU path (conformance section 3 and section 6). Viewport images are compared with the canonical output by the rule of ADR-1561.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [backend_set("capability-matrix 2.2"), browser_class_set("conformance 4"), conformance_cases("TEST-PLAT-080")].
reference := "canonical-cpu".
expect := [state_hash_each_run_equal_reference == true, export_hashes_each_run_equal_reference == true, exact_gpu_paths_equal_canonical == true].
```

### REQ-PLAT-060 — WebGPU is the only browser GPU path
- **Statement:** The browser build uses the WebGPU API as its only GPU API. A browser without it is unsupported, and no WebGL code, setting or feature exists in the browser build.
- **Priority:** must

#### AC-PLAT-060.1 — Selection has one outcome
- **Criterion:** With `navigator.gpu` present and an adapter returned, the report's `gpu_backend` is `WebGpu`. With `navigator.gpu` absent, no WebGL context is created and the unsupported page is shown. No backend other than `WebGpu` is reported in any run.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_with_webgpu_adapter(), browser_without_webgpu()].
do := [start_app_on_each()].
expect := [report_gpu_backend_webgpu == WebGpu(), webgl_contexts_created == 0, unsupported_page_shown_without_webgpu == true, backends_reported_other_than_webgpu == 0].
```

#### AC-PLAT-060.2 — The browser build has no WebGL feature and no WebGL code
- **Criterion:** The dependency graph of the browser build enables the wgpu cargo feature `webgpu` and does not enable the feature `webgl`. No source file of the browser build names a WebGL or WebGL2 API, and every WGSL module of `eidovra-gpu` and of the egui renderer in the pinned eframe build declares the capabilities its entry points need (section 3.5, ADR-1641). The count of violations is 0.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(platform.browser_feature_enabled("webgpu") == true) & holds(platform.browser_feature_enabled("webgl") == false) & holds(platform.webgl_names_in_browser_sources == 0) & holds(platform.wgsl_entry_points_without_capability_declaration == 0).
evidence := [static("cargo metadata of the browser build: feature webgpu enabled (TEST-PLAT-003)"), static("cargo metadata of the browser build: feature webgl absent (TEST-PLAT-003)"), static("a search of the browser sources for WebGL and WebGL2 names (TEST-PLAT-081)"), static("a check of the WGSL entry points against their capability declarations (TEST-PLAT-081)")].
```
