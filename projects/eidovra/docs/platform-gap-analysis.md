# Platform gap analysis: browser build and hosted web platform

Task: WG-6869. Analysis only: the spec is not changed by this document.

Two questions from the owner:

1. Can Eidovra stay a downloadable desktop app and also run well in the browser (WebAssembly, WebGPU with a WebGL fallback)?
2. Can it become a hosted platform "like Figma but for everything Eidovra can do": accounts, projects, friends and groups, and view, edit and download rights on shared work?

Reading conventions. Paths are relative to `C:/dev/eidovra/spec/` unless they start with `C:/dev/noema`. `file:N` or `file:N-M` are line numbers on master (commit 0fc0930). "Not verified" means the spec itself, or I, could not confirm it. I ran no builds and no apps.

---

## 1. Summary

**Question 1 (browser).** The spec already says yes, and says it in detail. The browser is a first-class host: `platforms/browser-host.md` specifies the wasm bundle, the WebGPU then WebGL2 order, OPFS storage, file pickers and downloads, module workers, memory budgets and failure rules. The domain results are identical on both hosts by construction (same core, canonical CPU renderer, integer-exact GPU paths), and a conformance suite compares them (`platforms/conformance.md:9-31`, `:46-66`). What is missing is not design for the browser, it is: (a) implementation (the spec has no code; the only browser code anywhere is a 20-line entry in Noema's host, section 3), (b) several numbers in the spec that contradict each other (section 4.7), and (c) a few product-shape choices that the spec forbids and a hosted product would want (embedding in other pages, network access).

**Question 2 (platform).** The spec does not cover it and in places forbids it. There is no account, login, cloud, share, presence or real-time concept anywhere (searches for these words in `spec/` find nothing relevant). The browser is specified to make no outbound requests (`platforms/browser-host.md:325-328`), the threat model gives the network "No access" (`security/threat-model.md:29`), and the page's content-security policy admits only loopback (`security/supply-chain-and-wasm.md:89`).

The good news is that the spec's data model is unusually well suited to this, much closer to git than to a file format:

- Projects are content-addressed objects and an append-only pack (`persistence/pack-format.md:9-23`), with immutable revisions in a DAG and branches as named refs (`persistence/revisions-branches.md:10-18`).
- Ids already carry a writer ("replica") namespace, so independent writers never collide (`architecture/contracts.md:247-254`).
- Every actor already binds its own branch per document (`persistence/revisions-branches.md:583-599`), three-way merge exists (`persistence/diff-merge.md:144-183`), and replay of a revision from its stored `pre_root` is a defined verification (`persistence/replay-determinism.md:7-22`).
- Permissions are data checked inside the core, scoped Host, Project, Document, Branch (`security/capabilities.md:69-82`).

So asynchronous sharing (own branch per collaborator, review and merge) fits the existing model with new boundary code and a service, not a redesign. Real-time editing in the same document does not fit as written: one undo stack per branch, one revision per command, and a single-writer runtime per process (`persistence/revisions-branches.md:599`, `architecture/runtime.md:801`). It needs an ordered-command-relay design and a redesign of undo, not a CRDT.

**Top findings**

1. Browser design exists and is thorough; no spec change is needed to claim "desktop and browser", but the spec has at least six internal contradictions on browser numbers to fix first (section 4.7), including a linker memory cap of 2 GiB against a 3 GiB main budget.
2. On WebGL2 the whole 3D viewport is presented from the CPU canonical renderer (features A, C and I fall to canonical; `rendering/gpu-capabilities.md:66-70`, `:253-266`), and wasm is built without SIMD (`platforms/build-packaging.md:53-57`). The fallback is correct but may be slow; the budgets class for it (`HW-C-GL`, `performance/hardware.md:19`) is where this will show.
3. Noema's host currently has only a stub browser entry (`web.rs`, 20 lines): no storage, no file access, no workers, and its lockfile resolves egui-wgpu 0.38.0 to wgpu 30.0.2 while Eidovra pins wgpu 31.0.1 with eframe 0.38.0 (section 3).
4. Revision identity includes the actor, replica and timestamp (`persistence/revisions-branches.md:60-100`). A revision cannot be re-attributed by a server without changing its hash. So the account-to-actor mapping must be decided before any shared history exists. This is the most one-way decision in the whole analysis.
5. The permission model fits roles well (viewer is the `reviewer` profile, editor is `author`) but the default `author` profile cannot undo or redo, because undo is a history-rewrite verb (`security/capabilities.md:303`, `:327`). A hosted editor role needs a new profile or a split of "undo my own work" from "rewrite history".
6. Real-time editing: recommended model is the server totally ordering commands in a per-project room (the single-writer inbox already is that design) and clients replaying the same ordered log, with `state_hash` comparison for desync detection. Per-actor undo needs a new design. A CRDT is not recommended.
7. Hosted MCP needs a superseding ADR (the spec says so itself, `mcp/security.md:406-411`), and agent content shared between users creates a cross-user prompt-injection path that the spec's `UntrustedText` marking (`REQ-SEC-035`) only partly covers.

**One-way decisions for the owner** are listed in section 11 with a recommendation for each. The ones that cannot be undone once data exists: how accounts map to actor ids stored in history (D1), whether the server can read project content (no end-to-end encryption, D6), the schema compatibility cut-over (D12), and the contract change that lets the core ask for network work (D3).

---

## 2. What the spec already says about the browser (inventory)

| Topic | What exists | Where |
|---|---|---|
| Hosts | Native (Windows, macOS, Linux) and browser share one core, UI and renderer architecture; only adapters differ | `platforms/index.md:20-35`, `platforms/browser-host.md:5` |
| Brief requirement | "Open and modify the same project in the native desktop application and browser application" with equivalent behaviour, history and exports | `requirements/source-brief.md:1031` |
| Bundle | `index.html`, generated glue, `.wasm`, `worker.js`, `sw.js`; no other script; each bootstrap file under 100 lines; no application logic in JavaScript | `platforms/browser-host.md:9-19`, `decisions/ADR-0002.md`, `platforms/build-packaging.md:59-76` |
| Start | Feature probe, then wasm init, then GPU probe; refuse with a typed error and hidden canvas if no GPU adapter | `platforms/browser-host.md:21-26`, `decisions/ADR-0909.md` |
| GPU order | WebGPU, else WebGL2 through wgpu's own GL backend; never a second renderer; chosen once per start | `platforms/browser-host.md:59-71`, `decisions/ADR-0902.md` |
| WebGL2 degradations | No compute, no storage buffers, no atomics, no linear interpolation, 2048 texture side; handled as `Degraded` capabilities | `platforms/capability-matrix.md:36-40`, `rendering/gpu-capabilities.md:8-25` |
| Presentation without compute | Canonical CPU output uploaded as a texture; flagged `degraded = true`; pixel-identical | `platforms/browser-host.md:73` |
| Context and device loss | Recreate up to three times, then autosave and stop with a reload instruction | `platforms/browser-host.md:81-89` |
| Memory | Per-instance budgets; refusal by a reservation helper before growth; one abort path left as residual risk | `platforms/browser-host.md:91-127` |
| Storage | OPFS pack per project, written only from a dedicated store worker; quota check before every batch; one tab per project; `persist()` requested once | `platforms/browser-host.md:129-149`, `platforms/browser-store-worker.md` |
| Files | File System Access API where present, else file input and download; 512 MiB cap; handles are session tokens, never paths | `platforms/browser-host.md:151-189` |
| Threads | 1 to 4 module workers, postMessage with transfer, canonical bytes, no SharedArrayBuffer, main-thread fallback of 4 job steps per frame | `platforms/browser-host.md:191-226`, `decisions/ADR-0005.md`, `decisions/ADR-0912.md` |
| Input | Pointer events with pressure, tilt, eraser; documented fallbacks; reserved browser chords with alternatives | `platforms/browser-host.md:228-311` |
| Offline | Service worker caches the bundle by build id; updates applied on user accept | `platforms/build-packaging.md:135-139` |
| Network | None except same-origin static files and the loopback pairing socket | `platforms/browser-host.md:325-328`, `:340-344` |
| MCP | The page cannot host MCP; it pairs with a native `eidovra-host` over loopback WebSocket | `mcp/hosting.md:8-18`, `:123-137`, `decisions/ADR-0010.md` |
| Cross-host proof | Command logs replayed on every host with a state hash and export hashes; `c13` saves on one host and edits on the other | `platforms/conformance.md:29`, `:39-44`, `:84-86` |
| Support floor | WebGPU: Chrome and Edge 113, Firefox 141 (Windows) and 145 (Apple silicon), Safari 26; everything else with WebGL2, module workers and OPFS | `decisions/ADR-0913.md` |

---

## 3. What exists on the host side today (Noema)

The spec's source of truth is Noema definitions emitted as Rust and WGSL, with a trusted hand-written runtime for egui, eframe and wgpu (`decisions/ADR-0015.md`, build order item 3 for the runtime, item 4 for WGSL). Eidovra itself has no code yet (`C:/dev/eidovra` holds spec, docs and tools). The nearest real code is Noema's `runtime/noema-host-egui`:

| Fact | Evidence |
|---|---|
| A wasm32 browser entry exists: `start(canvas_id)` builds the app and runs `eframe::WebRunner` with default `WebOptions` | `C:/dev/noema/runtime/noema-host-egui/src/web.rs:1-20` |
| It depends on egui and eframe `=0.38.0` with the `wgpu` feature; wasm-only deps are `wasm-bindgen`, `wasm-bindgen-futures`, `web-sys` (Window, Document, HtmlCanvasElement, Element) | `.../Cargo.toml:21-37` |
| The lockfile resolves `egui-wgpu 0.38.0` to `wgpu 30.0.2`, with `wgpu-core-deps-wasm` present. Eidovra pins `wgpu =31.0.1` together with `eframe =0.38.0` | `.../Cargo.lock:738-739`, `:3062-3063`, `:3118-3119`; Eidovra `platforms/technology-baseline.md:27-29` |
| The GPU backend policy (GL first on Windows, by startup measurement) is native only; there is no wasm branch | `.../src/gpu.rs:1-60` |
| File dialogs: `rfd` on Windows and macOS only; on Linux and wasm a pick is the named refusal `pick_file.no-dialog-backend`; file writes use `std::fs` | `.../src/hostio.rs:70-73`, `:35-47` |
| The only wasm test is a headless replay under Node: it replays a recorded trace and compares a transcript, with no canvas, GPU, storage or worker | `.../wasm/replay.mjs`, `.../src/lib.rs:31-60` |
| No OPFS, IndexedDB or localStorage code anywhere in the runtime or docs | search of `runtime/` and `docs/` found none |
| `docs/design/` has nothing on the browser; wasm32 appears only as a build variant (`target-contract.md:213`) and in the SECURITY note that the pinned toolchain tree lacks a wasm32 standard library and `wasm-bindgen` as tool objects | `C:/dev/noema/docs/SECURITY.md:1178-1184` |

Reading: the shape of the browser entry (eframe `WebRunner` on a canvas) is the one the Eidovra spec assumes, so the approach is validated in outline. Everything the Eidovra spec adds on top (worker pool, store worker and OPFS, file adapters, build-id handshake, memory reservation, capability report, context-loss recovery, WGSL shaders, service worker) does not exist yet. The Eidovra spec itself marks the eframe web entry points and the wgpu `webgpu` and `webgl` feature names as not verified (`platforms/technology-baseline.md:27`, `:29`, `:110`, `:112`).

---

## 4. Area 1: browser build

### 4.1 Features that degrade (WebGPU vs WebGL2)

| Feature | WebGPU | WebGL2 | Visible effect | Ref |
|---|---|---|---|---|
| Interface drawing (egui) | yes | yes | none | `browser-host.md:59-67` |
| Exact winner passes (G-buffer coverage, shadow visibility, instancing: features A, C, I) | GPU if the compute and atomics probe passes | not possible: canonical CPU output is uploaded instead | the 3D viewport is computed on the CPU; slower | `gpu-capabilities.md:66`, `:253-266` |
| Shading bands, palette lookup, composite (B, G) | GPU | GPU where they do not need the winner | none | `gpu-capabilities.md:50-56` |
| Dither, outline, blend, haze, surface edits, pixel overlay (D, E, F, H, J) | canonical (no GPU pass in version 1) | canonical | same on all hosts | `gpu-capabilities.md:50-62` |
| Largest view | texture side 8192 default | 2048 | oversize views are shown integer-downscaled, flagged degraded | `browser-host.md:75-79`, `gpu-capabilities.md:73-85` |
| Per-frame uniform data | 64 KiB | 16 KiB | none designed to be affected | `gpu-capabilities.md:78` |
| Float colour targets | not used | not used | none | `gpu-capabilities.md:15` |
| GPU previews that are not exact (perspective division, f64, transcendentals, expression nodes such as noise) | labelled approximate | labelled approximate | the GPU image is a preview; any saved, hashed or exported value is the CPU one | `contracts.md:475-500` (ADR-1561) |

Presentation of the interface itself needs a GPU adapter. A browser's own software rasterizer counts (`browser-host.md:71`, `decisions/ADR-0917.md`); with no adapter at all the page refuses to start (`decisions/ADR-0909.md`). No feature is removed on any backend; only speed changes (`contracts.md:496-500`).

**Gap.** The WebGL2 path is correct by specification but its speed is unmeasured. All three of features A, C and I fall to canonical together, so on WebGL2 every 3D view goes through the CPU renderer inside wasm that is built without SIMD (`build-packaging.md:53-57`; the reason given is the fixed reduction tree of `contracts.md` section 10.5). The budget class exists (`performance/hardware.md:19`) but I found no browser-specific frame budgets for it beyond start-up and module size (`performance/budgets-interactive.md:457-500`).

**Recommendation.** Keep the policy (correctness first, no second renderer). Measure the WebGL2 class early on the largest reference scenes. If it is too slow, the options in order of fit are: (a) parallelise canonical renders across the worker pool (already how jobs run, `contracts.md:502-515`); (b) allow wasm SIMD in the canonical path where the reduction order is provably unchanged (needs an ADR; `build-packaging.md:53-57`); (c) present a lower-resolution canonical frame while idle-refining. None needs a new renderer.

### 4.2 Determinism and "CPU canonical"

What holds on the web by construction:

- One core, f64 numerics through pinned `libm` wrappers, no hash-order dependence, explicit seeds and time (`contracts.md:51-99`, section 10).
- The canonical CPU renderer produces every export and every inspected pixel value on every host (`contracts.md:475-481`, `decisions/ADR-0004.md`).
- Exact GPU paths are integer-only and must show zero differing bytes against canonical; everything else is a labelled preview (`contracts.md:482-494`).
- Job output is byte-equal whether run in a worker or on the main thread (`platforms/browser-host.md:222-226`, `INV-PLAT-006`); fuel exhaustion points are identical on native and wasm32 (`security/resource-limits.md:226-239`).
- Conformance checks state hash and export hash on every host class (`platforms/conformance.md:39-44`, `:84-86`).

What can break it (to watch, none is a spec hole): browser-specific float behaviour in JavaScript glue (the bundle has no logic, `ADR-0002`), zlib differences (the spec calls this out as a blocking defect, `conformance.md:86`), and `Date.now()` use (restricted to metadata, `browser-host.md:338`).

**Gap.** Two conformance statements are stale against ADR-1561: `decisions/ADR-0004.md` says the GPU is "within REN's stated tolerances for continuous-geometry previews", and `implementation/dependency-graph.md:352` (G4) says "GPU output equals canonical output". Both predate the exact-or-preview rule of 2026-12-13. Update wording only.

### 4.3 Worker threads, SharedArrayBuffer, cross-origin isolation

The spec chose no shared memory: workers are separate instances of the same module that exchange canonical bytes by postMessage with transfer (`browser-host.md:208`, `decisions/ADR-0005.md`, `decisions/ADR-0912.md`). SharedArrayBuffer would need cross-origin isolation (COOP and COEP headers) and a nightly toolchain, and was rejected (`platforms/technology-baseline.md:239`; `security/supply-chain-and-wasm.md:101`, W-S4: "no cross-origin isolation headers are required and none are relied upon").

**Assessment.** This is the right choice for a hosted product. Cross-origin isolation blocks cross-origin popups and embeds (OAuth sign-in popups, third-party iframes), and would make the page harder to embed. The cost is copying: every job input is posted (once per worker, then cached by hash up to 256 MiB, `browser-host.md:199-204`), single messages are capped at 128 MiB (`:212`), and the pool is at most four workers (`:195`).

**Recommendation.** Keep no-SAB, no cross-origin isolation for version 1. Revisit only if measured copy cost dominates a reference workload. This is reversible with cost (it changes the toolchain and the hosting headers), so it is a soft decision, not one-way.

### 4.4 Memory limits

| Instance | Budget | Source |
|---|---|---|
| Main | 3 GiB application budget of 4 GiB wasm32 ceiling | `browser-host.md:97-103` |
| Each job worker (1 to 4) | 1 GiB including a 256 MiB input cache | same |
| Store worker | 1 GiB | `browser-store-worker.md:14` |
| Single file read / message / clipboard image | 512 MiB / 128 MiB / 4096 x 4096 | `browser-host.md:120-127` |
| Refusal | typed `err:platform.memory_exhausted` before growth, by a reservation helper; unreserved allocations abort | `browser-host.md:105-116` |

**Gaps.** (1) The numbers contradict each other (section 4.7). (2) Nothing addresses mobile browsers, whose memory ceilings are much lower than 3 GiB: ADR-0913 lists Safari on iOS and iPadOS in the WebGPU floor, but the host classes cover only Safari 26 on macOS (`conformance.md:46-66`). (3) The whole-pack read for open (`arrayBuffer()` of up to 512 MiB, `browser-host.md:157`) conflicts with hosted use, where projects may be large and should be opened lazily.

**Recommendation.** Declare the version 1 browser target as desktop browsers (add a host-class row and a stated phone and tablet position, even if "unsupported"). For hosted use, open by object on demand instead of whole file: the store API already has loads by purpose and a residency model (`persistence/store-api.md:1-24`, `persistence/revisions-branches.md:618-670`).

### 4.5 File pickers, downloads, storage

Files: File System Access on Chromium, upload and download elsewhere; both give the same bytes (`browser-host.md:155-168`, `conformance.md:79`). Directory export needs `showDirectoryPicker`, else the `BrowserStorage` destination is offered (`browser-host.md:172-174`). Project save as download is a stream of at most 8 MiB chunks (`persistence/store-api.md:54`). Storage: one pack file per project in OPFS, written by one worker, locked per tab (`browser-host.md:133-139`), quota checked per batch (`:136`), `storage.persist()` requested once (`:139`). OPFS failure turns the app read-only with download-on-save (`:140`).

**What changes for a hosted product.** Today OPFS is the browser's only durable store and "download" is the safety net. With a server, the server copy is the durable truth and OPFS becomes a local working replica and offline cache. Consequences: eviction and quota stop being data-loss risks; the "this project is open in another tab" rule stays (it protects the local replica); storage-eviction behaviour per browser (including Safari's) must be verified, because the spec records it only as "clearing site data deletes it" (`platforms/technology-baseline.md:178-182`).

### 4.6 Startup and asset loading

Limits: wasm 16 MiB and 5 MiB gzip (`build-packaging.md:145-146`), total `dist/` 24 MiB excluding fonts and assets, fonts 4 MiB (`:147-148`); first browser frame 3000 ms on the WebGPU class (`performance/budgets.md:244`); a service worker caches the manifest files by build id (`build-packaging.md:135-139`). Fonts and sample assets are bundled; there are no network fonts (`browser-host.md:328`).

**Gaps for hosting.** (1) Nothing states serving requirements: `application/wasm` content type for streaming compile, compression (brotli or gzip), long-lived caching keyed by build id, and the security headers (the CSP is specified only for the loopback-host-served page, `security/supply-chain-and-wasm.md:64-92`, rule C2 which says an https page "has its own policy" that does not exist). (2) Project content arrives lazily from the service, which needs a progress and error state for "objects not yet loaded"; the core already refuses historic commands until inputs are loaded and the boundary retries (`persistence/store-api.md:20-24`, `persistence/revisions-branches.md:653-668`). (3) Build-skew between the page and its workers is handled (`browser-host.md:197`, `build-packaging.md:139`); the same skew between a client build and a server build is not (section 5.4).

### 4.7 Contradictions in the spec to fix first

| # | Contradiction | Refs |
|---|---|---|
| 1 | Linker memory cap 2 GiB (`--max-memory=2147483648`) against main-instance budget 3 GiB. With a 2 GiB cap the 3 GiB budget can never be reached | `security/supply-chain-and-wasm.md:99`; `platforms/browser-host.md:97-103`; `decisions/ADR-0915.md` |
| 2 | Total page ceiling: 7 GiB (ADR-0915, capability matrix) against 8 GiB (browser-host, which adds the store worker). And performance budget says 1 GiB wasm | `decisions/ADR-0915.md:1`, `platforms/capability-matrix.md:51`; `platforms/browser-host.md:103`, `:357`; `performance/budgets.md:258` |
| 3 | Module size: 16 MiB wasm and 5 MiB gzip (PLAT) against 8 MiB gzip including bootstrap assets (PERF) | `platforms/build-packaging.md:145-146`; `performance/budgets-interactive.md:464`, `performance/budgets.md:61` |
| 4 | Worker count: `clamp(hardwareConcurrency - 1, 1, 4)` (PLAT) against `min(h, 4)` (PERF acceptance criterion) | `platforms/browser-host.md:195`; `performance/budgets-interactive.md:475` |
| 5 | Pins: `wgpu =31.0.1` with `eframe =0.38.0`, but Noema's resolved graph pairs egui-wgpu 0.38.0 with wgpu 30.0.2. The pair may be unsatisfiable; unverified | `platforms/technology-baseline.md:27-29`; `C:/dev/noema/runtime/noema-host-egui/Cargo.lock:738`, `:3062-3063` |
| 6 | GPU-equals-CPU wording stale against ADR-1561 (section 4.2) | `decisions/ADR-0004.md`; `implementation/dependency-graph.md:352` |

### 4.8 What is identical, what is not, what cannot be

| Identical on desktop and web (by construction, tested) | Differs but is handled (same result, different path or speed) | Cannot be identical |
|---|---|---|
| Core transitions and queries, command set, command logs, state hash | GPU backend and speed; WebGL2 canonical presentation | Reserved browser chords (a fixed alternate keymap, `browser-host.md:259-282`) |
| Canonical renders and every export file byte | Worker pool of at most four versus native thread pool | Background-tab timer throttling (`mcp/hosting.md:271-282`) |
| Project file format (the same pack, opened on either host: `conformance.md:29`) | File access (tokens, picker or download) | Memory ceiling (3 GiB main versus OS memory) |
| History, branches, merge, undo | Storage (OPFS quota, one tab per project) versus files | Spawning processes: no MCP stdio, no external tools, no reveal in folder (`browser-host.md:330-332`, CAP-PLAT-PROCESS) |
| UI layout rules at the same window size (`ADR-0992`) | Pen: pressure, tilt, eraser depend on the browser; documented fallbacks (`browser-host.md:240-250`) | Native window features (fullscreen is gesture-bound, no maximize, no desktop pixel pick) |
| Scripts: the same Lua module bytes (`editor/pixel-editor/parity-gaps/scripting.md:26-33`) | Clipboard needs a user gesture (`browser-host.md:303-321`) | Live file watching of external linked files (the browser polls only user-granted handles, `persistence/external-changes.md:60`) |

### 4.9 Options and recommendation (browser)

| Option | What it is | Fit |
|---|---|---|
| A. Standalone web app on its own origin (recommended) | The spec's browser host, served over https with its own CSP; desktop stays as is | Matches the spec; smallest change |
| B. Also embeddable in third-party pages | A viewer or editor in an iframe or a JS API | Forbidden today: `frame-ancestors 'none'` (`security/supply-chain-and-wasm.md:90`, rule C3), and a JS API conflicts with ADR-0002 (no application logic in JavaScript, bootstrap under 100 lines). The spec's "embedding" documents (`platforms/embedding.md`) are about game engines hosting the native editor, not web pages |
| C. Desktop only | status quo | Contradicts the brief (`source-brief.md:26`, `:1031`) |

**Recommendation.** A for version 1. If embedding in other sites is wanted later, specify it as a separate read-only viewer entry (same wasm, a postMessage bridge of fixed message types, its own CSP), with an ADR relaxing C3 for that one page. Treat the "embedded in the browser" in the owner's question as "runs in the browser" unless the owner means third-party embedding; section 11 (D7) asks.

---

## 5. Area 2: the hosted service

### 5.1 What the spec forbids or assumes today

| Statement | Ref | What a hosted product needs instead |
|---|---|---|
| The browser makes no network requests except same-origin files and the loopback pairing socket | `platforms/browser-host.md:325-328`; `platforms/index.md:196` | Requests to the service origin, over https and a websocket |
| The network is "No access" (L7); the host listens on loopback only | `security/threat-model.md:29` | A real attacker class: remote, authenticated and anonymous |
| CSP `connect-src` is loopback only; an https page "has its own policy" which is not written | `security/supply-chain-and-wasm.md:89` | A written policy for the hosted page |
| The wasm import list is closed and compared in conformance | `security/supply-chain-and-wasm.md:98` (W-S1) | The list gains the sync and auth surface |
| Effects are a closed set of fourteen variants; none is a network effect | `architecture/contracts.md:179-198` | A new effect family (D3) |
| Tools are `openWorldHint = false` because the core has no network | `mcp/tool-generation.md:317` | Revisit for hosted tools |
| One human actor named `user`; `Human` trust holds every capability at Host scope | `security/capabilities.md:226-262` | Many human accounts with different rights |
| Permissions live in `session.permissions`, which is not persisted with the project | `architecture/contracts.md:51-60`, `security/capabilities.md:200-222` | A persisted access-control list in the service |
| No catalogue, no network fetch of extensions | `editor/pixel-editor/parity-gaps/extensions.md:289` | A policy for extensions in a shared setting |
| Audit log is host-owned; truncation of the newest records is undetected (accepted) | `security/threat-model.md:72-80` residual risks, `mcp/agent-sessions.md:235-260` | Durable, per-tenant, externally anchored audit |

None of these conflicts with the **core**: the core already has no ambient authority and everything effectful is an adapter (`contracts.md:25-47`). The conflicts are in the platform, security and MCP documents, which are the layers a hosted product extends.

### 5.2 Architecture options

| Option | Description | Strengths | Weaknesses |
|---|---|---|---|
| 1. Sync service (git-like) | Server stores objects, refs, ACL. Every client (desktop or web) keeps a full runtime and a local pack, and pushes and pulls objects and branch heads. The server verifies pushes by replay using the headless core | Offline for free; desktop and web identical; maps to pack, replicas, branches, `CopyClosure`; server does little compute | Live co-editing needs another layer; every client needs the whole core (already true) |
| 2. Server-authoritative runtime | Server runs a headless runtime per open project; clients send commands and receive state | One writer, simple permissions, real-time natural | UI reads state locally by design (`ADR-0108`), so clients still need a state replica; no offline; server cost per active project |
| 3. Hybrid (recommended) | Option 1 for durable truth and offline, plus a per-project "room": a server runtime that totally orders commands for live sessions and broadcasts them | Uses each part where it is strong; the single-writer inbox (`ADR-0102`) already is the room | Two paths to maintain; needs a defined hand-off between a room and the durable DAG |

Why option 1 is a good base: `persistence/pack-format.md:9-23` (append-only, checksummed, content-addressed records), `persistence/store-api.md:26-39` (a closed `StoreLocation` enum, so a remote location is one new variant), `persistence/import-export.md:7-24` (`CopyClosure`, the reachable-set copy primitive), `persistence/dependencies-cache-gc.md:56-130` (reachability roots and compaction, reusable for server garbage collection), `persistence/replay-determinism.md:7-22` (replay verification).

Server stack: the core is native Rust and already runs headless (`eidovra-cli`, `platforms/build-packaging.md:5-16`), so the server must be Rust and link the core crates to verify pushes, render thumbnails and run exports. Because the core is Noema-emitted, the server's verification and render code comes from the same definitions; only the service shell (HTTP, storage, auth) is hand-written trusted boundary code (consistent with `ADR-0015`).

### 5.3 Accounts and authentication

| Option | Notes |
|---|---|
| External identity providers (OpenID Connect, plus passkeys) | The service never stores passwords; fewer attack and compliance duties. Recommended |
| Own accounts with passwords | Full control, large security and abuse surface; not recommended for a first release |
| Both | Higher cost; defer |

What the spec fixes that touches identity:

- `ActorId` is an opaque validated string `[a-z0-9][a-z0-9._-]{0,63}` chosen by the caller; reserved names are `host`, `user`, `cli`, `sdk`, `cli-unauthenticated`, `bootstrap`, `bridge` (`architecture/commands.md:183-197`, `security/capabilities.md:242`).
- `ReplicaId` is a random 63-bit value, persisted per installation and per agent session (`architecture/contracts.md:247-254`, `data-model/identity.md:166-175`).
- Every revision stores `actor`, `replica`, `issued_at`; documents store `created_by` (`persistence/revisions-branches.md:60-100`, `data-model/project-document.md:320`). A revision's id derives from its object hash (`revisions-branches.md:22-43`), so these fields are permanent.

Design consequences:

1. Local projects created before sign-in carry `actor = "user"`. On upload the server cannot rewrite it. Attribution of that history must come from a service-side record (who uploaded it), not from the revisions.
2. For shared editing, clients must use their account's actor id (and a server-registered replica id) in every envelope. Otherwise the server cannot attribute a pushed revision without changing its hash. The server verifies `actor` equals the authenticated account, and that the replica belongs to that account, before accepting.
3. Because history is immutable and hashed, "delete my data" cannot remove a name from old revisions. Use opaque pseudonymous actor ids (for example a random account token, not an email or display name), keep the person-to-id mapping only in the service database, and delete that mapping on erasure.
4. Add a sign-in state to the client (session layer) and a refreshable credential held only by the boundary; the core never sees credentials (`security/audit-and-secrets.md:8-27`, rules S1 to S6, as extended).

Sign-in pages (redirect, callback) need minimal HTML, which touches the brief's rule "do not introduce ... a separate browser frontend" (`requirements/source-brief.md:52`) and ADR-0002. Decide whether the account site and the OAuth callback are inside the bootstrap carve-out (D7).

### 5.4 Projects, assets, versions, quotas on a server

| Item | Existing basis | What is missing |
|---|---|---|
| Project and document containers | `Project`, `Document`, registry, branch table (`persistence/revisions-branches.md:241-262`, `:381-448`) | Service-side project record: owner, members, plan, created and deleted flags |
| "Asset" | An asset is embedded in its document (`persistence/asset-history.md:6-9`, `ADR-0211`, `ADR-1468`); the catalog adds folders, tags, collections, variants and templates inside a project (`persistence/asset-catalog.md:1-20`) | There is no per-asset object to share. Sharing unit options: project, document (`GrantScope::Document`), or "copy asset to my project" |
| Cross-project reuse | `project.import` with `Copy` (fresh ids, no history) or `KeepIds` (`persistence/import-export.md:24-36`); libraries are project scope and never branch-isolated (`persistence/library-scope.md:7-20`); user-level shared libraries deferred (`tools/eidovra-spec/ledger-WG-6849-gen.md`, item gen-6) | A "library of shared assets across projects" is not designed |
| Object storage | Content-addressed BLAKE3 objects, at most 64 MiB each (`security/resource-limits.md:21-35`) | Server object store, indexes by project, garbage collection from reachability roots |
| Version history | Immutable revisions, per-asset filtered history, render comparison, restore (`persistence/asset-history.md`, `persistence/diff-merge.md:186-262`) | Retention and cost policy; the per-document ceiling is 100,000 revisions (`security/resource-limits.md:73`) |
| Quotas | Per-session ceilings on commands, fuel, derived bytes, entities, revisions (`security/resource-limits.md:66-98`) | Per-account storage, bandwidth, compute and project-count quotas; these are service policy, not core rules |
| Version skew | Reader never writes a newer major or minor; may open a newer minor read-only (`persistence/evolution.md:37-45`, ADR-1471); current schema (1, 1) (`ADR-1562`) | Server must know the schema range of each client build and refuse or downgrade pushes; shared projects make skew routine |

Notes:

- **Server dedup oracle.** Global content-addressed deduplication lets a user test whether another user's object hash exists. Keep object namespaces per project (or per tenant) and require a client to present an object it holds before the server reveals that it exists.
- **Compute on the server.** Thumbnails, exports and verification use the same pure core; derived results are content-addressed and cacheable by hash (`architecture/derived-content.md:105-143`), so identical work is shared safely across projects.
- **Garbage collection and deletion.** Compaction already keeps exactly the reachable set (`persistence/dependencies-cache-gc.md:56-130`); server "delete project" is a purge of unreachable objects plus the registry. It cannot recall copies a member already downloaded.
- **Cut-over (D12).** The ledger chose to start minor-version bookkeeping at the first released build, not at the first project shared outside the team (`tools/eidovra-spec/ledger-WG-6849-scene.md:16`, Q-PER-2, answer (a)). A hosted platform is the first sharing; confirm the cut-over before the first hosted project exists.

### 5.5 Sharing: friends, groups, roles, invites, links, revocation, transfer, audit

Almost all of sharing is service data, not core data. The core only needs to know which actor may do what in a running runtime.

| Concept | Where it lives | Notes |
|---|---|---|
| Friends list, groups | Service database | A group is a named set of accounts; grants expand to members. Nothing in the spec |
| Invite | Service: a one-time, expiring token that adds a principal to a project with a role | Reuse the spec's token model (hashed at rest, one use, expiry, states valid, expired, consumed, unknown) from `security/host-hardening.md` and `security/audit-and-secrets.md:8-27`; the numbers (15 minutes) are for pairing, and invites need their own |
| Link sharing | Service: a capability URL bound to a role and optional expiry, with a guest actor id | Default to view only; no edit link by default; always revocable |
| Revocation | Service: drop the ACL entry, close sessions and room membership, rotate tokens | Cannot recall downloaded copies (see 5.4). Say so in the product text |
| Ownership transfer | Service metadata | No revision needed. Documents keep `created_by` of the original author, unchanged |
| Audit | Service-owned, per tenant, durable, externally anchored | The spec's audit is a host-owned hash chain whose newest records can be truncated undetectably (accepted risk, `ADR-1015`); a service must not accept that. Align record types with `SecurityAuditRecord` (`security/audit-and-secrets.md:29-135`) |
| Roles | Service roles map to core grants (section 6) | Also a UI: share dialog, member list, pending invites |

Role set proposal: `owner`, `editor`, `commenter` (optional, see below), `viewer`, plus the independent right `download`.

**Commenter.** The spec has no comment or review-thread model (`data-model/annotations.md` is only the `user_authored` field attribute for prompt-injection marking). Comments would be new stored data and a new command namespace. Defer: version 1 roles are viewer, editor, owner. If wanted, model comments as project-scope tagged fields (additive, `ADR-1562`) with a `comment` namespace and a profile granting `Write(comment)` only.

**Download** splits into two rights with different risk: (1) export outputs (PNG, GIF, sheets, glTF-class, atlases: `Write(export)` plus the export root rules, `security/capabilities.md:309`), and (2) the full project pack with history (`project.export` through `CopyClosure`). Make them separate permissions. Recommend viewers get (1) only if the owner allows; (2) for editors and owners.

### 5.6 Mapping service roles to the capability model

Existing machinery: a grant is (capability, scope); scopes nest Host, Project, Document, Branch; profiles are named capability sets (`security/capabilities.md:69-82`, `:550-590`).

| Service role | Closest existing profile | What does not fit |
|---|---|---|
| viewer | `reviewer`: `Read(ns)` for all but `permission`, no writes | none; the store opens read-only (`persistence/store-api.md`) |
| editor | `author`: read all, write all namespaces except `project`, `export`, `permission`, `app`, `diag`, `job`, `embed`; no history rewrite, promote, merge, destructive confirm | `author` cannot undo or redo, because `undo` and `redo` are in `REWRITE_VERBS` and need `HistoryRewrite` (`security/capabilities.md:303`, `:327`). An editor needs a new profile with own-branch undo, without the right to rewrite shared history. Also lacks `Write(export)` (that is the `exporter` profile) |
| editor with merge rights | `author` plus `BranchMerge` and `BranchPromote` | exists as separate special rights |
| owner | `Human` trust (every capability at Host scope) | too broad for a multi-tenant server: base rights are at Host scope, so one runtime hosting two projects would give an owner of A the rights over B (`capabilities.md:251-262`) |
| guest via link | `reviewer` at Project scope as a guest actor | needs the guest actor naming and token model |

Rules in the spec that help: grants are installed only by `Host` or `Human` actors, never by an agent (G2); a child's profile cannot exceed its opener's (G8); no agent or bridge grant has Host scope (G9) (`security/grants.md:16-34`). These transfer directly to "members cannot grant rights" and "invited agents never exceed the inviting user".

**Where the check happens.** `authorize` runs inside `transition` (`capabilities.md:19-23`); the edge may refuse early with the same decision. In a hosted setup the room runtime (or the verifying server) must run `authorize` with the authenticated actor, not trust a client's local `user` authority. A client's local runtime is always the local user's authority; that is fine for local replicas, but it means authority is enforced only at the server on push or in the room.

Options:

| Option | Description |
|---|---|
| A. Members as `Agent`-trust actors with profiles (recommended for version 1) | No core change. Members get explicit grants from a profile at Project scope, cannot grant, cannot use `host.*`. Owner actions that need `Human` rights (granting, history rewrite, destructive confirm) are done by the service as `Host` on the owner's authenticated request |
| B. A new trust class and connection kind for hosted members | Cleaner semantics, but touches ADR-1002, `ConnectionKind`, tables in `security/` and the MCP tool filter |

Per-runtime isolation. `REQ-ARCH-070` says one writer per process (`architecture/runtime.md:801`). Run one runtime per active project (or per room) so rights and state never mix across tenants.

### 5.7 Collaboration on one document

**Async (own branch per collaborator).** Fits now.

| Need | Existing |
|---|---|
| Each collaborator edits in isolation | An actor binds its own branch per document; every command applies to that actor's branch; no checkout needed (`persistence/revisions-branches.md:583-599`, `mcp/agent-sessions.md:174-195`) |
| No id collisions between writers | Authored ids carry replica and counter (`data-model/identity.md:166-175`) |
| Bring work together | Three-way merge by node key with a complete decision table; conflicts only at leaves or modified-versus-removed containers; ordering merged by order fields; merge result validated (`persistence/diff-merge.md:144-183`, `:264-288`) |
| Review before accepting | Diff and render comparison queries (`persistence/diff-merge.md:1-130`, `:186-262`); promote by fast-forward with an expected head (`persistence/revisions-branches.md:678-726`) |
| Who may merge or promote | `BranchMerge` and `BranchPromote` special rights |

Gaps: text fields are never merged textually (`diff-merge.md:183`); library entries are project scope and shared immediately, not isolated by branch (`persistence/library-scope.md:7-20`), so a palette edit by one member lands for everyone at once; the merge UI and notification of "branch ready" are service and UI work; merge of diverged histories is declared out of scope for agents in version 1 (`mcp/agent-sessions.md:388`) though PER defines it for humans.

**Real-time (same document, same time).** Does not fit as written. The conflicts with the model:

| Spec rule | Why it blocks live co-editing |
|---|---|
| Undo stack belongs to the bound branch (`persistence/revisions-branches.md:599`, `persistence/history-undo.md`) | Two people on one branch share one undo stack, so one person's undo reverts the other's work |
| One revision per successful top-level command (`persistence/revisions-branches.md:264-268`) | Continuous edits (dragging, brushing) must be grouped; the grouping rule is the transaction (`architecture/commands.md:663` and `architecture/transition.md:337-342`) and live granularity is not specified for sharing |
| One writer per process, all sessions interleave in one inbox (`architecture/runtime.md:801`, `mcp/agent-sessions.md:30`) | A good thing for a room (natural total order), not a blocker |
| Command ids strictly increase per actor; replay guard (`architecture/transition.md:79`) | Fine per actor; reconnects need the eviction rule (`architecture/state-model.md:550-554`) |
| Heads move by expected-head preconditions (`architecture/commands.md:204-215`) | Optimistic concurrency fails often when many editors share a branch; needs rebase semantics |

Options:

| Option | What it is | Verdict |
|---|---|---|
| R1. Branch per user, auto-merge continuously | Each user on their own branch; the server merges into a shared trunk on a short cadence | Reuses merge; heavy (a whole-document merge and revision per cycle); conflicts at leaf level show as conflicts to users |
| R2. Server-ordered command relay (recommended) | A room runtime receives commands, applies them one at a time (the existing single writer), and broadcasts accepted envelopes; clients replay the same ordered stream; client-side prediction keeps the old immutable state and re-applies on correction | Deterministic core makes lockstep replay exact; `state_hash` (`platforms/conformance.md:39-44`) gives free desync detection; no new merge algorithm. Needs per-actor undo and live grouping rules |
| R3. CRDT or operational transform | Merge field values from concurrent edits | Not recommended: validity is checked by command rules and DATA validators (`err:branch.merge_invalid`, `diff-merge.md:280-288`), derived data must stay reproducible, and revision identity is a hash over canonical encoding; field-level merging cannot guarantee those |

What R2 changes in the spec:

1. A new `history` design: per-actor selective undo on a shared branch (undo my last grouped change, applied as a new command), instead of moving a branch head. Today's undo moves heads and empties stacks (`persistence/history-undo.md`, `commands-document-activate-revert.md`).
2. Live-edit grouping: which gestures are one command (a stroke, a drag) and how intermediate states are previewed locally without a revision (session layer, not project layer).
3. Room protocol: join, snapshot by root hash, ordered envelope stream, resync. All boundary code.
4. Presence (cursors, selections, viewports): selection already exists per (actor, document) in session state (`contracts.md:51-60`); broadcasting it needs a non-revision channel that never touches the project layer.
5. Hand-off: the room periodically commits its revisions to the durable DAG, which already happens (one revision per command), so the room is a write-through cache, not a second store.

**Recommendation.** Build async first (it is nearly free and delivers sharing); design R2 live rooms as the second step, after the per-actor undo design is decided (D4).

### 5.8 MCP and agents in a hosted setting

| Fact | Ref |
|---|---|
| MCP is served by the native app, the headless CLI, or an external host process that the browser pairs with over loopback | `mcp/hosting.md:8-18`, `:123-137` |
| The OAuth authorization part of MCP is not implemented; "a remote or multi-user deployment requires a superseding ADR" | `mcp/security.md:406-411` |
| Agent sessions: own actor, own replica, own branch, grants from one profile, bounded by the opener; the human promotes by fast-forward | `mcp/agent-sessions.md:17-35`, `:172-195`, `:355-390` |
| Default agent profile holds no destructive or history-rewriting right; `trusted` is per session only and never saved | `security/capabilities.md:559-585`, `security/grants.md:16-34` (G12) |
| Content that came from users is typed `UntrustedText` for agent-visible results | `security/threat-model.md` TH-23, `REQ-SEC-035` |

What a hosted setting needs: a remote MCP endpoint on the service (https, OAuth 2.1 as in the MCP revision cited at `platforms/technology-baseline.md:230`), agent sessions created for an account and bounded by that account's role (G8 already guarantees an agent never exceeds its opener), per-session ceilings reused as rate limits (`security/resource-limits.md:66-98`), and the agent audit stored in the service. Agent work arriving on its own branch and promoted by a human is a strong fit for shared projects: collaborators review agent branches like any branch.

New risk: content written by one user (layer names, descriptions, imported file metadata) reaches another user's agent. The existing marking helps; a hosted setting should also mark **who** authored the text, and forbid `trusted` sessions on projects the account does not own.

Browser pairing to a native host stays valid for local tools; it should be optional and not the hosted path.

### 5.9 Security, privacy and abuse

| Area | Existing | Gap for hosted |
|---|---|---|
| Hostile project files | Untrusted data: parsers total, fuzzed, bounded before allocation, decoded-output budget, deterministic fuel; loaded data never executes (`security/untrusted-input.md:56-65`, `security/resource-limits.md:21-141`, TH-08 to TH-10) | Server parses these for verification, thumbnails and export: run in sandboxed workers with CPU, memory, wall-time and output caps per tenant (the spec has fuel, not wall time or tenancy) |
| Hostile pushed history | Replay from `pre_root` verifies a revision (`persistence/replay-determinism.md:7-22`) | Define a bound on verification cost per push; refuse histories that exceed `DAG_WALK_MAX` (4,096) style bounds without a batch path |
| Scripts in a shared context | Lua 5.4 in wasm, fresh instance per run, no process, files only inside the scripts folder, a run holds at most its actor's authority, `network:<host>` is a granted WebSocket (`editor/pixel-editor/parity-gaps/scripting.md:26-66`); extensions installed from a local file only, no catalogue (`extensions.md:289`); extensions live in the user store, not in the project (`extensions.md:289-295`) | Keep scripts client-side only; never run a collaborator's script on a server or in a room; do not auto-install anything from a shared project; deny the `network:` capability class in the hosted browser (the CSP would block it anyway); a script's commands are authorized as the running user |
| Uploads | Size and shape limits (`resource-limits.md:21-55`) | Content moderation and takedown for link-shared public content; malware scanning of imported archives (version 1 accepts no archive input per ADR-1020 except extension packages, `threat-model.md` TH-08) |
| Rate limits | Per-session ceilings for commands, fuel, derived bytes (`resource-limits.md:66-98`); edge deadlines | Per-account and per-IP limits on sign-in, invites, link creation, push size and frequency, room joins, MCP calls |
| Transport | Loopback only, no TLS (loopback eavesdropping accepted, ADR-1005) | https everywhere, HSTS, tokens never in URLs except single-use invite and share links (the spec forbids secrets in URLs, `audit-and-secrets.md` rule S5, so link sharing needs an explicit exception and a design: fragment tokens, short expiry for invites) |
| Cross-tenant | Single user | One runtime per project; per-project object namespaces; no shared mutable state across tenants |
| Secrets | Inventory and redaction rules (`audit-and-secrets.md:8-27`, `:182-221`) | Add the new credentials (session, refresh, invite, share, agent tokens) to the inventory |
| Privacy | none | Data residency, retention, deletion on request (see D1 and D11), logs of access to shared content |
| Clickjacking | `frame-ancestors 'none'` on the page | Keep for the editor; relax only for a viewer entry if D7 asks for it |

### 5.10 Offline use and sync

Existing: autosave, crash recovery, and a recoverable-project probe at start in the browser (`persistence/autosave-recovery.md`, `platforms/browser-host.md:142-149`); replicas allocate ids with no coordination; branches and merge exist. With option 1 or 3:

- A local pack (desktop file or OPFS) is a full replica. Work made offline is pushed later as ordinary revisions on the member's branch.
- Sync is "send me objects I lack, here are objects you lack, here are my branch heads", driven by hashes. The `RefUpdate` record type and branch heads are already separate from objects (`persistence/pack-format.md:128-150`, `persistence/revisions-branches.md:381-420`).
- Conflicts surface only when branches are merged, at the same granularity as local merges.
- Download-and-edit-locally for a shared project is allowed by design, which also means revocation cannot recall it.

New boundary pieces: a sync adapter, a remote `StoreLocation`, conflict and "behind" UI states, offline indicators, and resumable large transfers (objects up to 64 MiB, projects larger).

### 5.11 Export and download formats

Everything below exists in the spec and works the same on both hosts:

| Output | Basis |
|---|---|
| Project pack (whole project, history, branches) | `persistence/import-export.md:7-24`, `persistence/pack-format.md` |
| Sprite and image outputs (PNG, GIF, sprite sheet JSON, atlases) | `export/` (`atlas-sheet.md`, `multi-atlas.md`, `raster-maps.md`), conformance logs `c01`, `c03` |
| Scene and asset exports, engine formats, runtime format | `export/scene-export.md`, `export/rig-physics-scene.md`, `export/runtime-format.md`, `export/engine-interop.md` |
| pixel editor compatible import and export | `editor/pixel-editor/formats/` |

Gaps: server-side export needs a blob-based sink instead of an export root on a disk (`BlobSink` exists, `architecture/runtime.md:35-50`); engine sync and file watchers write to a folder, which the browser can only do with a directory picker (`platforms/browser-host.md:172-174`) and a hosted service cannot do at all (keep that feature desktop-only and say so); exports must record which project revision they came from so a download is reproducible.

---

## 6. Work, in dependency order

No durations. Each item lists what it needs. Items on the same level can proceed in parallel.

**Level 0: decisions and spec repairs (no code dependency)**
- 0.1 Owner decisions D1, D2, D3, D5, D6, D7, D12 (section 11).
- 0.2 Fix the six contradictions of section 4.7, including the memory cap versus budget and the pins.
- 0.3 Verify the "not verified" browser facts (wgpu web feature names, eframe `WebRunner` signature, per-browser OPFS `move()` and eviction, module worker support) through the spec's own tests `TEST-PLAT-004`, `TEST-PLAT-021`.

**Level 1: the browser build (needs Noema chain of `decisions/ADR-0015.md`: Rust emitter, trusted runtime, WGSL target)**
- 1.1 Browser host crates: `eidovra-platform-web`, `eidovra-store-opfs` with the store worker, job worker pool, memory reservation, capability report (spec work package WP-39, `implementation/dependency-graph.md:221`). Needs 0.2, 0.3.
- 1.2 WGSL shader emission for the browser path (ADR-0015 build order item 4).
- 1.3 Conformance on the required browser class: replay logs `c01` to `c13` on W-CHROME (`platforms/conformance.md:9-31`, `:46-66`). Needs 1.1, 1.2.
- 1.4 WebGL2 performance measurement on `HW-C-GL`; decide the SIMD and parallel-render options of 4.1. Needs 1.3.
- 1.5 Serving and packaging for production hosting (headers, compression, caching, service worker updates). Needs 1.1.

**Level 2: service foundations (needs level 0 decisions; can start in parallel with level 1 for the server half)**
- 2.1 Identity: account to actor and replica registration; pseudonymous actor ids (D1, D5).
- 2.2 Core contract: a network or sync effect family and a remote `StoreLocation`; amend `contracts.md` section 5, `store-api.md`, PLAT section 11.1, SEC L7, W-S1 (D3).
- 2.3 Hosted page security policy: written CSP, token model for sessions, invite and share tokens; amend the secrets inventory (section 5.9).
- 2.4 Server object store, ref table, per-project namespaces, verify-by-replay in a sandbox, schema-skew policy, quotas. Needs 2.1, 2.2.
- 2.5 Service ACL, roles and invites; the new `editor` profile with own-branch undo; role to grant mapping (section 5.6). Needs 2.1.
- 2.6 Audit: durable, per tenant, externally anchored. Needs 2.5.

**Level 3: user-visible platform (needs level 2 and a working client)**
- 3.1 Sign-in and project list screens, share dialog, member and invite management, link sharing and revocation (UI work in egui, plus the account pages of D7).
- 3.2 Push and pull sync in the desktop and web clients; offline and "behind" states (section 5.10). Needs 2.2, 2.4.
- 3.3 Async collaboration: branch per member, review (diff and render compare), merge and promote, notifications. Needs 2.5, 3.2.
- 3.4 Server-side exports and thumbnails with a blob sink (section 5.11). Needs 2.4.

**Level 4: live editing (needs the D4 decision and level 3)**
- 4.1 Per-actor undo design and live-edit grouping (spec work in `persistence/history-undo.md` and the interaction model).
- 4.2 Room runtime, ordered command stream, resync, desync detection by state hash.
- 4.3 Presence channel.
- 4.4 Hosted MCP: superseding ADR, remote endpoint with OAuth, agent sessions bounded by role, agent audit in the service. Needs 2.5, 2.6; independent of 4.1 to 4.3.

**Level 5: later**
- Commenter role and comment data; shared cross-project libraries; embeddable viewer (D7); mobile browsers (D8); SIMD or other web performance work from 1.4.

---

## 7. Things the spec does not say that this analysis assumed (to confirm)

- Whether a project's total size has a ceiling; objects are capped at 64 MiB but the whole project is not (`security/resource-limits.md:21-35`).
- Whether live interaction (drag, brush) is committed as one command per gesture or preview-then-commit; I found grouping by transaction (`commands.md:663`) but no sharing-oriented statement.
- Browser storage eviction behaviour per browser (listed as not verified in `platforms/technology-baseline.md:178-182`).
- Whether Eidovra's pin pair (wgpu 31, eframe 0.38) resolves; the evidence (Noema lockfile) says eframe 0.38 uses wgpu 30. Not verified by a build.
- Mobile browser support: unspecified (section 4.4).

---

## 8. Appendix: citations for the main claims

| Claim | Where |
|---|---|
| Browser is a first-class host with the same core | `platforms/index.md:14-35`, `platforms/browser-host.md:5` |
| Brief requires native and browser on the same projects | `requirements/source-brief.md:26`, `:1031` |
| WebGPU then WebGL2, once per start | `platforms/browser-host.md:59-69` |
| Interface cannot be drawn without a GPU adapter | `decisions/ADR-0909.md`, `platforms/browser-host.md:71`, `:79` |
| Canonical CPU is authoritative; exact or preview rule | `architecture/contracts.md:475-500`, `decisions/ADR-0004.md`, `decisions/ADR-0016.md` |
| No SharedArrayBuffer, no cross-origin isolation | `platforms/browser-host.md:208`, `platforms/technology-baseline.md:239`, `security/supply-chain-and-wasm.md:101` |
| Memory budgets | `platforms/browser-host.md:93-127`, `decisions/ADR-0915.md` |
| OPFS store worker, quota, one tab | `platforms/browser-host.md:129-149`, `platforms/browser-store-worker.md` |
| Revision fields include actor, replica, timestamp | `persistence/revisions-branches.md:60-100` |
| Per-actor branch binding, undo is per branch | `persistence/revisions-branches.md:583-599` |
| Merge table, leaf conflicts, no text merge | `persistence/diff-merge.md:144-183` |
| Replica ids and id allocation | `architecture/contracts.md:247-254`, `data-model/identity.md:166-175` |
| Single writer, one inbox | `architecture/runtime.md:801`, `decisions/ADR-0102.md`, `mcp/agent-sessions.md:30` |
| Capabilities, scopes, profiles, rewrite verbs | `security/capabilities.md:69-82`, `:226-262`, `:301-332`, `:550-590` |
| Hosted MCP requires a superseding ADR | `mcp/security.md:406-411` |
| Threat model: network "No access" | `security/threat-model.md:18-30` |
| CSP loopback only | `security/supply-chain-and-wasm.md:64-92` |
| Scripting model | `editor/pixel-editor/parity-gaps/scripting.md:26-66` |
| Noema browser entry | `C:/dev/noema/runtime/noema-host-egui/src/web.rs:1-20` |

---

## 9. Dependencies between the owner's two questions

Question 1 does not depend on question 2. Doing the browser build first is the correct order: the hosted platform's web client is that build, and the server half of question 2 (levels 2 and 3 of section 6) can proceed in parallel once the identity and contract decisions are made.

## 10. What I did not do

I did not build or run anything, did not modify the spec, and did not read every area in full: `animation/`, `physics/`, `rigging/`, `synthesis/`, `environments/` and `editor/` other than the scripting, extensions and format entries were searched for the topics above, not read. The expansion ledgers (`tools/eidovra-spec/ledger-WG-6849-*.md`) contain no platform, account or sharing decisions; the two entries relevant here are Q-PER-2 (schema cut-over, `ledger-WG-6849-scene.md:16`) and gen-6 (library exchange, `ledger-WG-6849-gen.md:27`).

---

## 11. One-way decisions for the owner

Ordered by how hard each is to undo. "One-way" means data or contracts exist afterwards that make reversal expensive or impossible.

| ID | Decision | Why one-way | Options | Recommendation |
|---|---|---|---|---|
| D1 | How accounts map to `ActorId` and `ReplicaId` in stored history | Revisions are hashed and immutable; the actor is part of the hash (`persistence/revisions-branches.md:60-100`). Wrong choice leaks identity forever or blocks erasure | (a) email or display name as actor id; (b) opaque pseudonymous id per account, mapping held only in the service; (c) per-project pseudonyms | (b). Also rule that clients must use their account actor and a server-registered replica for shared work; uploaded local history keeps `user` and is attributed by the service's upload record |
| D2 | Authority model: who holds the truth | Shapes every contract and the storage layout | Sync service; server-run runtime; hybrid (section 5.2) | Hybrid: durable DAG on the server as truth, live rooms as ordered write-through |
| D3 | Add a network or sync effect family to the core contract | The effect set is closed and every adapter, test and tool follows it (`architecture/contracts.md:179-198`) | (a) a new effect family and a remote `StoreLocation`; (b) keep the core unchanged and run sync entirely outside the runtime, feeding results in as commands | (a), minimal: a store-like effect with typed failures, the same pattern as `Effect::Store`; keep credentials outside the core |
| D6 | Can the server read project content | End-to-end encryption forbids server-side verification, thumbnails, exports, search, merge help and abuse handling | (a) server-readable, encrypted at rest; (b) end-to-end encrypted | (a). State it plainly in the product terms. End-to-end encryption would remove most of the platform's value |
| D12 | Schema compatibility cut-over | After shared projects exist, every later schema change must migrate data in the wild (`tools/eidovra-spec/ledger-WG-6849-scene.md:16`, Q-PER-2) | cut over at first release (current answer); cut over at first shared project | Cut over before the first hosted project exists, i.e. treat hosted launch as the first shared file |
| D4 | Real-time model, and the meaning of undo on a shared branch | Decides what revisions and undo mean in stored history | Ordered command relay; CRDT or operational transform; branch per user with auto-merge | Ordered command relay (R2), with per-actor selective undo as new commands. Decide before any live-editing code; async needs no decision |
| D5 | Identity providers | Account ids and recovery flows persist | External OpenID Connect and passkeys; own passwords | External first; no password store |
| D7 | Browser product shape and the "no separate frontend" rule | Changes ADR-0002, CSP rule C3, and the brief's rule at `requirements/source-brief.md:52` | Standalone app only; add a separate read-only embeddable viewer; allow account and callback pages as bootstrap-class HTML | Standalone editor now; allow a minimal static account and callback carve-out written into ADR-0002; defer the embeddable viewer, specified later as its own entry |
| D8 | Browser support floor: desktop only or including phones and tablets | Memory budgets, touch and pen paths, test classes | Desktop browsers v1; add mobile later | Desktop v1; state mobile as unsupported until a class and budgets exist |
| D9 | Sharing unit | Defines ACL granularity and URLs | Project; project and document; per asset | Project and document (matches `GrantScope`); per-asset sharing is "copy asset into my project" because assets are embedded in documents (`persistence/asset-history.md:6-9`) |
| D10 | Download rights model | Once downloaded, content cannot be recalled | One download right; two (exports vs full project with history) | Two rights; document that revocation does not recall copies |
| D11 | Deletion and retention semantics | History is hash-linked and shared by reference | Hard purge of unreachable objects on delete; soft delete with grace; per-plan history retention | Soft delete with a grace period then purge of unreachable objects; keep history by default within the per-document revision ceiling |
| D13 | Real-time to be in scope at all for version 1 | Drives the undo redesign | Async collaboration only; async plus live rooms | Async first; live rooms next, after D4 |

Not one-way (can be changed later at cost): keeping no SharedArrayBuffer (4.3), the exact quota numbers, the commenter role, the shape of the friends and groups UI, which agent profiles hosted users may choose, WebGL2 performance work (4.1).
