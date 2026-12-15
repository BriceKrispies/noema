# Long-session inventory: what grows with use, what touches disk, what scales per frame (WG-6834)

The owner's concern (2026-12-12): Eidovra may slow down after someone uses it for a long time, as state, references and
disk loads accumulate. This document lists every place that can grow with use or touch disk, in three layers:

1. **Noema's host** (`runtime/noema-host-egui`, Noema master `1a03885`): the trusted runtime that runs any emitted
   application. Line numbers are of master `1a03885`.
2. **The running Eidovra build**: the translated definitions of Eidovra master `06f6a6c` as emitted into
   `noema-apphex2.exe`. What the specification states is not always what the build does yet; this layer is what a
   user meets today. References are to the translated `.nl` files (`<spec path>.nl`, one per spec file, in the
   translation output of that build) and to the spec file they come from.
3. **The specification** (`spec/`): every structure the spec says grows, its stated bound and eviction, and every
   disk access, for the build the spec describes.

The soak measurement that checks the layers against a running build is in section 5; the design that follows from
it is `docs/design/skeleton-first.md` and `spec/decisions/ADR-1088.md`.

Terms: **frame path** is work done inside one frame of the window loop (the host's `ui` callback: `advance`, the
program's `view`, egui drawing, the program's `step` for this frame's input). Anything on it delays the frame.
**Bound** is a stated maximum; **eviction** is what removes entries.

## 1. Noema host (`runtime/noema-host-egui`)

The host calls the program's `view` **every frame** (`window.rs:101`, repaint at least every 30 ms, `window.rs:146`),
and `step` once per event (`host.rs:154`). Everything below runs on the UI thread: the host has no worker thread.

### 1.1 Structures that grow

| Structure | Where | What adds | Bound | Eviction | Notes |
|---|---|---|---|---|---|
| `Host::transcript: Vec<String>` | `host.rs:37`, pushes at `host.rs:153`, `157`, `159` | three lines per event: `E`, `C`, `O` (each event and each command the step returns) | **unbounded** | **none** | Kept in the window too, where nothing reads it (only `record`/`replay` write it out). Grows for the whole life of a window. **Offender H1.** |
| `Effects::log: Vec<String>` | `command.rs:216`, push `command.rs:247` | each `log.write` command | **unbounded** | **none** | Never written anywhere: the window keeps the lines in memory only. **Offender H2.** |
| `Effects::journal: Vec<(u64, String)>` | `command.rs:220`, push `command.rs:250` | each `store.append` | **unbounded** | **none** | The "store" is an in-memory vector: nothing is persisted, nothing is read back. **Offender H3** (the day an app appends per edit). |
| `Effects::storage: BTreeMap<String, String>` | `command.rs:217`, insert `command.rs:248` | `storage.write` | bounded by distinct keys | overwrite by key | In memory only. |
| `Effects::pending: Vec<(u64, u64)>` | `command.rs:223`, push `command.rs:251` | `store.append` | drained after 400 ms (`host.rs:178-187`) | yes | Linear scan per frame over pending entries (`host.rs:179`): O(pending), small. |
| `Effects::requests` | `command.rs:229`, push `command.rs:256` | `open_url`, `pick_file`, `write_file` | drained in the same dispatch (`host.rs:162`) | yes | |
| `Host::inbox` | `host.rs:41`, push `host.rs:104` | platform answers, refusals | drained each `advance` (`host.rs:177`) | yes | |
| `Host::log: Vec<Input>` | `host.rs:43`, pushes `85`, `118`, `138` | entropy, picks, writes | drained every frame (`window.rs:114`, `headless.rs:75`) | yes | |
| `Session::trace` (headless only) | `headless.rs:27`, push `headless.rs:71` | every frame | unbounded by design: it **is** the recording | written at the end | Not in the window. |
| `Layout::rects: BTreeMap<u32, Rect>` | `ui.rs:13` | every interactive widget drawn | cleared every frame (`ui.rs:400`) | yes | |
| `Layout::canvases: BTreeMap<u32, (hash, TextureHandle)>` | `ui.rs:14`, insert `ui.rs:352` | a canvas node, by widget id | one per distinct canvas id ever drawn | replaced when its pixels change; **never removed** when a canvas leaves the screen | A hidden canvas keeps its GPU texture. Bounded by ids (Eidovra draws one canvas, id 60000), so not a long-session leak today. |
| `Layout::masks: BTreeMap<u64, TextureHandle>` (masks and glyphs) | `ui.rs:16`, inserts `ui.rs:143`, `156` | every distinct mask, and every distinct (glyph, palette colours, state) | **unbounded** (keyed by content hash) | **none** | Grows with every theme or icon palette the user ever shows, and with any program that generates mask content (a preview drawn as a mask). **Offender H4.** |
| `Layout::style` | `ui.rs:22` | style changes | one | replaced | |
| egui `Context` textures, font atlas, memory (`IdTypeMap`) | egui | widgets, text sizes | atlas grows with glyph sizes used; memory with widget ids | egui drops unused galleys per frame; atlas never shrinks | Measured by telemetry (`egui_textures`, `egui_texels`, `egui_memory_entries`). |

### 1.2 Per-frame cost that scales with something other than what is visible

| Site | Cost per frame | Why it grows | Notes |
|---|---|---|---|
| `Host::view` calls the program's `view` every frame (`window.rs:101`, `host.rs:191-195`) | the whole view function | whatever the program's view does (section 2.3) | The host has no "unchanged state, reuse the frame" path: a frame is rebuilt from scratch even when nothing changed. **Offender H5.** |
| `app::frame` conversion (`src/app/mod.rs`, `node`) | copies every node, every mask's bits (`mask`), every glyph's cells, and the whole canvas pixel array (`px.to_vec()`) | canvas area, node count | O(canvas pixels) copy per frame. |
| `Frame::validate` (`model.rs:231`) | walks every node, every menu item, checks ids for duplicates | node count | Bounded by what is drawn. |
| canvas hash (`ui.rs:137`, `ui.rs:340`) | FNV over every canvas pixel, every frame, to decide whether to re-upload | canvas area | O(canvas pixels) per frame even when unchanged. |
| canvas re-upload (`ui.rs:342-352`) | a full texture upload when any pixel changed | canvas area | A one-pixel stroke re-uploads the whole canvas. |
| mask and glyph texture keys (`ui.rs:142`, `152-155`) | builds the glyph's pixels and hashes them, every frame, for every glyph drawn | glyph count on screen | Bounded by what is drawn; a cost, not a leak. |
| `Host::dispatch` clones the program state for `step` (`host.rs:154`) | `State::clone` | cheap: emitted types are `Arc`-shared | |

### 1.3 Disk and platform access

| Operation | Where | Read/write | On the frame path? |
|---|---|---|---|
| `write_file` (`std::fs::create_dir_all` + `std::fs::write`) | `hostio.rs:35-38`, called from `host.rs:135` inside `dispatch` | write, whole contents | **yes**: synchronous, inside the frame that handled the event. **Offender H6.** |
| `pick_file` (`rfd::FileDialog::pick_file`) | `hostio.rs:101-108`, from `host.rs:117` | modal OS dialog (reads directories) | **yes**: blocks the UI thread until the user answers (the host's comment at `hostio.rs:69-74` accepts this because time is an input; frames stop while it is open). |
| `resolve_within` (`std::fs::canonicalize`) | `hostio.rs:113-130` | metadata reads | yes, inside `write_file` |
| `open_url` (spawns `rundll32`/`open`/`xdg-open`) | `hostio.rs:79-96` | process spawn | yes (spawn only, does not wait) |
| screenshot write | `window.rs:133` | write | no: in egui's screenshot callback, once |
| `--preload` / `--drive` trace read | `bin/noema-app.rs` (window args) | read | before the window opens (start-up) |
| `store.append`, `storage.write`, `log.write` | `command.rs:247-251` | none: in memory | n/a (and so never persisted; see H2, H3) |
| fonts | egui `default_fonts` feature, compiled in | none at run time | registered at context creation |

### 1.4 Start-up path (host)

Measured on 2026-12-12 (Noema branch `startup-timing`, warm, p50; backend choice is WG-6833): launch to first usable frame
733 ms, of which window and wgpu device creation 624 ms and `app.init` 2 ms. Before the first frame the host does,
in order: parse arguments, `Host::new` (runs the program's `init`, `host.rs:65`), `eframe::run_native` (window,
surface, adapter, device: the 624 ms), then the first `ui` call (`advance`, which delivers `Started`, then `view`).
No disk read happens on this path except an optional `--preload`/`--drive` trace. Nothing can be shown before the
device exists in the current design; see the design document for how to change that.

## 2. The running Eidovra build (translated definitions)

What `noema-apphex2.exe` actually keeps and does. Analysis by reachability from `$app.step` (`architecture/runtime.nl`,
line 343) and `$app.view` (`frontend/application-shell/view-models.nl`, line 280).

### 2.1 State shape

`AppWindow` (`view-models.nl:27`) = `app: AppState`, `transient: UiTransient`, `replica`, `next_command`.
`AppState` (`architecture/state-model.nl:3`) = `ProjectState`, `SessionState`, `UiState`, `DerivedStore`. The content
lives in `ProjectState.projects -> Project.documents -> Document.sprites -> Sprite` (`editor/pixel-editor/structure/types.nl:3`):
`frames`, `layers`, `cels` maps, `frame_order` and `root_layers` arrays, a palette array; each `Cel` holds a
`PixelBuffer` of tiles (`raster/pixel-buffer.nl:11`).

### 2.2 What grows on `step`

| Structure | Added by | Removed by | Bounded? |
|---|---|---|---|
| `Sprite.cels`, cel tile maps | `cmd:draw.stroke` / `cmd:draw.fill` commit (`editor/.../stroke-model.nl:395`, `411`; `raster/pixel-buffer.nl:88`, `156`) | nothing on the reachable path | by layers x frames, tiles by canvas area |
| `Sprite.layers`, `root_layers` / `children` | `cmd:layer.create` (`layers.nl:139-155`) | layer delete (not routed) | **no cap found** |
| `project.documents`, `session.documents`, branch table, `heads`, `RevisionIndex` | `cmd:document.create` (`persistence/commands-project-document.nl:156`), `cmd:project.new` (`:80`) | nothing on the reachable path (close is not routed) | spec caps (64 open documents, 4,096 loaded revisions) are **not enforced** on the reachable path |
| `session.last_command_per_actor` | every event (`runtime.nl:243`) | never | by actor count (one interactive actor) |
| `transient.form` | form fields (`view-models.nl:400`) | `form_drop` (`:404`) | ids 50000-50099 |
| current stroke points | every pointer move (`runtime.nl:295`, `std.array.concat`: O(n^2) per stroke) | on release (`:335`) | `limit.stroke_points_max` = 65,536 |
| selection set | `cmd:selection.set` | deselect | by content |

**Not recorded at all in this build** (no constructor or insert site is reachable): undo/redo history
(`UndoEntry`/`UndoStack`; `cmd.history.undo.when.3` is a hole, `persistence/commands-history-revision-branch.nl:179`),
command receipts, the diagnostics ring, closed documents, the recovery list, job records, in-flight and cancelled
effects, the derived cache entries, recent files and recent commands, agent sessions. So today's build has no history
growth; the spec's history structures (section 3) are the growth to design for, not to measure.

### 2.3 Per-frame cost in `view` (the dominant offender)

1. **The canvas is recomposed from scratch every frame, and each pixel scans every cel of the sprite.**
   `view.canvas_pixels` (`frontend/viewport/state.nl:164`) tabulates **sprite width x height** (not the viewport);
   each pixel runs `view.canvas_pixel` (`:160`), a fold over `root_layers` with `view.layer_over` (`:156`); for each
   leaf layer `view.cel_at` (`:144`) calls `std.map.values(cels)` (an array of **every cel of every frame and layer**)
   and filters it. Cost per frame: `W x H x layers x (C + tile lookup + blend)` with `C` the total cel count, plus
   one allocation of the cel array per pixel per layer. Nothing is cached. Emitted Rust:
   `k_eid_impl_view_canvas_pixels_*` in `nm_eid_cmd_cyc_13` rebuilds a fresh `Arc<Vec<u32>>` every call. Grows with
   layers, frames, cels and sprite size. **Offender E1.**
2. **Timeline cells scan all cels.** `view.timeline_cell` (`frontend/.../animation-timeline.nl:36`) per visible cell
   calls `view.layer_at` from the root (`layer-hierarchy.nl:40`) and `std.map.values(cels)` + `view.cel_find`
   (`animation-timeline.nl:8`): O(visible cells x (C + L)). **Offender E2.**
3. **Layers panel walks the whole tree per visible row.** `view.layers_rows` (`layer-hierarchy.nl:44`) recurses
   over all layers (`layer_list_size`, `:28`); each visible row calls `layer_at` from the root:
   O(visible rows x L). **Offender E3.**
4. `view.with_drafts` (`view-models.nl:276`) maps over every node of the frame: bounded by what is drawn.
5. Menus, palette (`palettes.nl:36`, O(1) count), document lookups (`view-models.nl:196`, `200`): bounded.

On `step`: each tick runs the tick subscribers' fold three times (`architecture/commands.nl:194`, `198`, `206`, `210`),
O(playbacks + sim sessions + pending evaluations); each stroke commit rebuilds the whole cel buffer
(`stroke-model.nl:331`, `335`), O(cel area) per commit.

### 2.4 Store and disk in this build

`$app.effect_commands` (`runtime.nl:59`) turns only `Clipboard`, `Timer` and `Log` effects into host commands; `Store`,
`Job`, `WriteFiles`, `PickFile`, `Notify`, `Emit` and the rest map to nothing. So **the running build never reads or
writes disk**. The one store request it builds is at `cmd:project.new` (`commands-project-document.nl:259`, built by
`store_request.create` at `:92`): a whole-project `Create` (project body, root, revision bytes, ref update,
checkpoint), dropped at the boundary. `Log` lines (sim tick errors, `runtime.nl:115`) reach `Effects::log` (H2).

## 3. The specification

Stated bounds and eviction for each structure the spec says grows. `file:line` are in `spec/`.

### 3.1 Growing structures

| Structure | Defined at | What adds | Stated bound | Eviction | Gap |
|---|---|---|---|---|---|
| `SessionState.documents` | architecture/state-model.md:53-80, S9 :212 | open, new, reopen | 256 (invariant, state-model.md:212); commands refuse at 64 (persistence/commands-project-document.md:37, :497) | `document.close` (S10, :213) | two numbers for one bound |
| `SessionState.open_projects` | state-model.md:54, S20 :223 | `project.new`, `project.open` | `MAX_PROJECTS_PER_STATE` = 64 (data-model/limits.md:53) | `project.close` | |
| Undo stacks (`PersistenceSession.undo`, `UndoCursor.stacks`) | persistence/revisions-branches.md:768-777; history-undo.md:52-53 | every undoable revision | `limit` entries per stack, default 100, 1..=1000 (history-undo.md:57-59, 68, 148) | oldest dropped past `limit` (:148); on close moved to `closed_undo` | **no rule drops the stack of a deleted branch** (history-undo.md:52, 359-360) |
| Redo vectors | history-undo.md:67-69 | undo | only the combined `limit` | cleared by a new edit in linear mode (:137) | |
| `closed_undo`, `closed_documents` | revisions-branches.md:775; state-model.md:65, S16 :219 | close with retention | 16 records (closed-documents.md:28-29) | expiry on tick (S17, :220), 17th close, `project.close` | |
| Branch heads | revisions-branches.md:770 | `branch.create`, parked `history/` branches | 256 per document, 8,192 per project (:753-754) | `branch.delete` only | parked branches stay until deleted |
| Revision DAG in the store (disk) | revisions-branches.md:73-83 | every undoable command (persistence/layouts.md:59-67) | **no total**; per revision 1,025 changes, 16 MiB command bytes (:111, :136) | only explicit `project.compact` (dependencies-cache-gc.md:75-77, 99-102: "never automatic in version 1") | **grows on disk with every edit, no automatic trim** |
| `RevisionIndex` (loaded revisions) | revisions-branches.md:779-782 | `branch.load`, `load_history`, `revision.load` | 4,096 per project (:631, :756) | **none: refusal at the cap** (`err:revision.limit_exceeded`, commands-history-revision-branch.md:546) | a long session hits a refusal instead of an eviction |
| `ResidentValues` | revisions-branches.md:784-786 | branch load | 64 per project (:629) | `branch.unload` | |
| Branch bindings | revisions-branches.md:771 | checkout | indirect (actors x documents) | close, `evict_actor` (state-model.md:544) | |
| `last_command_per_actor` | state-model.md:72 | every command | 1,024 actors (`err:app.actor_limit`, transition.md:376) | `evict_actor` via `agent.open` | |
| `agent_sessions` | state-model.md:73 | `agent.open` | 64 (mcp/agent-sessions.md:105) | oldest closed record; idle sweep 4 h | |
| Selection sets | state-model.md:62 | selection commands | 4,096 items per set (:284); number of sets not stated | close, `evict_actor` | |
| `tiled_mode` | state-model.md:67, S18 :221 | tiled-mode commands | not stated | **not stated on sprite delete** | |
| `jobs` | state-model.md:73, S4 :207 | every `Effect::Job` | 4,096 records (effects-jobs.md:535); 64 active per actor (:711) | oldest finished first (transition.md:200) | |
| Job output spill blobs (boundary blob store, disk) | ADR-0113; runtime.md:37-45; effects-jobs.md:586-587 | any job output over 1 MiB (effects-jobs.md:537) | **not stated** | **none: `BlobSink` has only `put`** | **unbounded on disk** |
| `effects_in_flight` | state-model.md:69, S9 | effect-producing commands | 4,096 (:212) | result arrival | |
| `cancelled_effects` | state-model.md:71 | cancellation | 1,024 | FIFO | |
| `timers` | state-model.md:74, S5 :208 | `app.timer_set` | 256 | refusal at cap | |
| `DiagRing` | architecture/diagnostics.md:57-63 | diagnostics | 1,024 | oldest dropped, `dropped` counted | |
| `DerivedStore.entries` | state-model.md:557-570 | job results | 1 GiB native, 256 MiB browser (incremental-computation.md:201-202) | LRU by `(last_used_epoch, key)` (:159-190), pinned while a job holds them | |
| Derived cache pack (disk) | persistence/dependencies-cache-gc.md:133-150 | derived outputs | 256 MiB (:150) | oldest at insertion (:177) | |
| Viewport tile pages (GPU) | ADR-1057 | tile draws | 4 pages x 16 MiB | least recently drawn | |
| `HostSnapshot.frame_timings` | runtime.md:725-726; performance/measurement.md:91-92 | every frame | 3,600 frames | window | |
| `SimSession.event_log` | physics/commands.md:99 | every sim step | 4,096 per step (sim-state.md:402); **no session total** | cleared on init/reset/stop | **unbounded in a long run** |
| Sim recording | physics/commands.md:98 | recording steps | 512 MiB (sim-state.md:403) | stop | |
| `ProjectRoot.pins` | data-model/project-document.md:29 | `sim.pin_baked` | 4,096 (ADR-0875) | not stated | |
| `RecoveryList` | state-model.md:75, S19 :222 | `autosave.probe` | 64 per probe | **removal between probes not stated** | |
| Recent files, recent commands | frontend/application-shell/types.md:47, 336 | open/save, palette | 16, 16 | MRU truncation | |
| Notifications, closed panels, modal stack, presets | commands-queries.md:86-100; docking.md:254 | UI | 64, 64, 4, 32 | capped | |
| Scratch drafts (disk) | persistence/layouts.md:162-169 | each never-saved project | **not stated** (origin quota only) | save-as, close with discard, discard recovery; never at start-up | |
| Audit log (disk) | security/audit-and-secrets.md:163-164 | each agent command | 8 x 16 MiB | rotation | |

### 3.2 Disk and store access in the spec

| Operation | Spec | R/W | When | Frame path? |
|---|---|---|---|---|
| Recovery probe: `Open ReadOnly` + full `Scan` of every candidate store (scratch drafts, recent projects) | platforms/native-host.md:194-196; persistence/autosave-recovery.md:162-167; pack-format.md:319 | read, whole files | **"before the first frame"** (native-host.md:194) | `Store` is a sequential effect run inside `run` (architecture/runtime.md:212, 644-645): **on the frame path**, and before the first frame. **Offender S1.** |
| Scratch folder listing, `recent-paths.json` | native-host.md:196, 200; layouts.md:168 | read | start-up | same |
| `host-config.json`, `build-manifest.json`, `preferences.json` (`gpu.backend`) | native-host.md:46, 202-213 | read | process start | not stated |
| Project open: `Open ReadWrite` + `Scan` + `History` | commands-project-document.md:197; pack-format.md:317-319 | read, whole pack in 8 MiB chunks | `project.open`, `autosave.recover` | sequential `Store` effect: **frame path** (budget 3,000 ms for 1,000,000 objects, performance/budgets.md:265). **Offender S2.** |
| Branch and revision loads | store-api.md:113, 238-239; revisions-branches.md:620-633 | read | `branch.load`, history rounds of 256 objects | `Store` effect (transitions never wait, store-api.md:18) |
| Command append (tmp, fsync, rename, commit) | store-api.md:144; layouts.md:59-67 | write | **every undoable command** | `Store` effect, sequential: **frame path, with an fsync per edit**. **Offender S3.** |
| Autosave | autosave-recovery.md:22-37 | write | timer, default 60 s per open project | same |
| Save | store-api.md:91, 235 | write | `project.save` | same |
| Compaction (whole store rewrite) | dependencies-cache-gc.md:99-110; layouts.md:134-142 | read + write, whole store | explicit command only | `Store` effect, no job: **frame path**. **Offender S4.** |
| Derived cache read/write | store-api.md:147; dependencies-cache-gc.md:133-180 | read/write | job lookups, inserts | `Store` effect |
| Spill blobs `BlobSink::put` / `BlobSource::get` | ADR-0113; runtime.md:42-45 | write/read | job outputs over 1 MiB; job inputs | adapter thread not stated |
| Audit append | store-requests-io.md:64-68 | write | each agent command, synchronous on apply | **frame path** for agent commands |
| Export (`WriteFiles`), preferences write | store-requests-io.md:20-35; native-host.md:124-137 | write | export, `prefs.set` | sequential effect: frame path |
| Fonts | design-system/egui-mapping.md:63, 467 | none: bundled | registered once at start | no I/O |

### 3.3 Per-frame cost that scales with total state, in the spec

1. Layers panel row count walks the whole layer tree every frame (frontend/.../layer-hierarchy.md:275-282, 308-310).
2. Timeline cell lookup scans all cels per visible cell (animation-timeline.md:297-299, 334-346) and walks the layer
   tree per cell (:335-336); `view.frame_index` is a linear search (:293-295).
3. The jobs progress toast is derived from `qry:job.list` every frame (dialogs-notifications-progress.md:158-161),
   over up to 4,096 records, which also contradicts "the frame never calls `query`" (runtime.md:717).
4. The command palette scores the whole registry per evaluation (command-palette.md:40-83; 1,500 entries in
   WL-UI-PALETTE-SEARCH).
5. The canvas: the spec's viewport draws cached tiles and uploads at most 4 MiB of changed tiles per frame, visible
   first (ADR-1057). The **build** does not (section 2.3, E1): the composite in `view.canvas_pixels` is the
   translation's stand-in, recomputed per frame. The spec's own rule is the right one; the view stand-in is the
   offender.

### 3.4 Start-up in the spec

`RuntimeStartup` read once by the composition root (runtime.md:117-127; ADR-0094), `AppState::initial` pure
(runtime.md:129-137), `app.init`, fonts registered once (egui-mapping.md:63), window shown after the first frame
(native-host.md:24). Before the first frame the spec also places the **recovery probe** with its full scans and the
scratch listing (native-host.md:194-196), and leaves the preference load time unstated. First-frame budget: 1,000 ms
p95 on HW-A for an empty start (performance/budgets-interactive.md:22; budgets.md:244).

## 4. Offenders, ranked

| Key | Offender | Layer | Kind | Evidence |
|---|---|---|---|---|
| E1 | canvas recomposed every frame, every pixel scanning all cels | build view | per-frame time grows with layers x frames x sprite area | section 2.3; soak (section 5) |
| H5 | host rebuilds the whole frame every frame with no reuse of an unchanged view | host | per-frame time = full view cost even when idle | section 1.2 |
| E2, E3 | timeline and layers panel walk all cels / all layers per visible row | build view and spec | per-frame time grows with C, L | sections 2.3, 3.3 |
| H1 | transcript kept in the window, three lines per event | host | memory grows per event, forever | section 1.1; soak |
| S3 | per-edit store append with fsync as a sequential effect | spec | disk on the frame path per edit | section 3.2 |
| S1, S2, S4 | recovery probe before the first frame; project open and compaction as sequential store effects | spec | whole-file reads/writes on the frame path, before the shell | section 3.2 |
| H6 | `write_file` and `pick_file` synchronous in the frame | host | disk / modal on the frame path | section 1.3 |
| H4 | mask/glyph texture cache never evicts | host | GPU and heap memory grow with distinct icons | section 1.1 |
| H2, H3 | `log.write` and `store.append` kept in memory, never persisted or trimmed | host | memory grows per entry | section 1.1 |
| S5 | revision DAG on disk has no automatic trim; `RevisionIndex` refuses at 4,096 instead of evicting; spill blobs have no delete; sim event log has no session total; deleted branches keep their undo stacks | spec | disk and memory growth | section 3.1 |
| S6 | jobs toast queries the job table every frame | spec | per-frame work grows with jobs | section 3.3 |

## 5. Soak measurement

Harness: `tools/eidovra-soak/soak.py`. It generates or takes a host script of Eidovra's own interface, runs one
`noema-app` process in a job object (6 GB cap, wall limit about 2 minutes), and refuses to start while another
app, cargo, rustc, lake or lean process is running. It samples working set and private bytes every 250 ms, and
reads the host telemetry (Noema branch `wg-6834` `0007502`, `NOEMA_TELEMETRY`: phase percentiles and host structure
sizes for each window of 30 or 60 frames). Then it plots `frame-times.png`, `memory.png` and `sizes.png` and writes
`growth.json`, which lists each size still growing in the second half of the run and each phase's slope. App:
Eidovra master `06f6a6c` emitted into that host. All runs are on this machine, 2026-12-12. Each run's directory
under `docs/perf/soak-2026-12-12/` holds its script, telemetry, run report, plots and `growth.json`. The summary
plot is `docs/perf/soak-2026-12-12/summary-view-vs-frames.png`.

**Routed and not routed.** The session reaches File > New project, File > New sprite (each makes another open
document), the tool strip (pencil, line, rectangle, fill), the palette swatches and the Hex field (`cmd:palette.edit`),
the Layers panel's New layer (`app.layer_new`) and Settings > Theme. It cannot reach the following, because they are
not routed in the build: undo and redo (Edit 2001/2002 are not in `menu.route`, and `cmd:history.undo` holds a hole),
open, save and close (project and document), frame add and remove, and layer delete.

**Thousands of strokes did not fit.** The program's frame cost in this build (sections 2.3 and 5.1) allows about
40 random strokes on a 16 x 16 sprite in 2 minutes (soakA, killed at the wall limit), and fewer at 64 x 64. The
growth was therefore isolated with controlled sessions that each change one variable.

### 5.1 Results

`view` is the program's view plus conversion, per frame, p50 per window. "Interval" is wall time between window frames.

| Run | Session (16 x 16 unless stated) | Frames / wall | `view` p50 first -> last | Window interval | Memory |
|---|---|---|---|---|---|
| `soakC` | empty sprite, only tool clicks | 540 / 19 s, complete | 16 -> 36 ms, flat after the sprite appears | n/a | heap 797 -> 861 KB |
| `soakB` | 60 three-point pencil strokes in one layer | 420 / 22 s, complete | 16 -> 46 ms, flat after the first cel | n/a | heap 797 -> 865 KB |
| `soakE` | 25 documents (New sprite), one stroke each | 1,830 / 90 s, complete | 16 -> 45 ms, flat | n/a | heap 799 -> 1,461 KB (+about 27 KB per document) |
| `soakD` | a new layer and a stroke every 30 frames | 630 / 115 s, wall limit | **17 -> 342 ms, about +13 ms per layer** | n/a | heap 798 -> 1,066 KB |
| `soakA` | generated mix: random pencil, line, rect, fill, swatches, layer every 25 | 780 / 117 s, wall limit | 46 -> 94 ms; **step max 70 -> 1,000 ms** | n/a | heap 837 -> 1,052 KB |
| `pilot64` | 64 x 64 sprite, one layer, generated mix | 240 / 120 s, wall limit | **330 -> 375 ms** (5-6 million allocations per frame) | n/a | heap 0.7 -> 1.2 MB |
| `winE` | soakE's trace through the real window | 2,160 / 128 s | 17 -> 46 ms | p50 48-78 ms, p99 85 ms; idle frames after the trace cost the same | working set about 200 MB, private 411 -> 417 MB (GPU driver) |
| `winD12` | 13 layers of soakD through the real window | 510 / 78 s | **16 -> 221 ms** | **p50 252 ms, p99 273 ms (4 frames/s), idle included** | working set 87-174 MB |

What grows and what does not:

- **Grows: per-frame `view` with the number of layers** (soakD, winD12; plot `soakD/frame-times.png`,
  `winD12/frame-times.png`). It also grows with sprite area (pilot64 against soakB: 16 times the pixels, 7 to 8
  times the time). The cause is E1 (section 2.3): the canvas is recomposed every frame from all layers, and each
  pixel scans all cels.
- **Does not grow** with the number of strokes on a layer (soakB), the number of open documents (soakE) or elapsed
  time (winE: flat for 2 minutes).
- **Idle frames cost the full view** (winE and winD12 after their traces end): H5.
- **Step:** a pencil commit takes about 18 ms (soakB). Soak A's mix reaches about 1 s per step and stays there.
  The command kind behind it is not yet attributed (WG-6839).
- **Host structures still growing in the second half of a run** (`growth.json`, `sizes_that_grow`): only the
  transcript (`host_transcript_lines`, `host_transcript_bytes`: 3 lines and about 80 bytes per event), plus the
  headless session's own trace, which is by design. Mask and glyph textures stayed at 0 to 2 in these sessions, and
  the canvas texture at one. The icon cache (H4) is unbounded by construction but did not grow here.
- **Memory** grew by 0.2 to 0.7 MB of heap per run. This build keeps no undo history and writes nothing to disk, so
  the accumulation the owner worried about is per-frame time, not memory. Undo, revisions and the store will add the
  spec's structures (section 3.1) when they are routed, and their bounds have to be in place by then (WG-6846).

### 5.2 Gaps in the measurement

- The program state cannot be measured per structure: emitted types derive only `Clone`, so the host cannot walk
  them. Sizes of cels, layers and revisions were inferred from controlled sessions instead. A size reflection
  emitted by Noema's Rust target would close this gap.
- Undo/redo, open/save/close and frame add/remove are not routed, so they were not exercised.
- Headless `record` spends extra time between frames: each scripted action reads one extra view to aim. That time is
  excluded from the phase figures and included in the `interval`, so headless intervals are not user-visible frame
  times. Use the window runs for those.

## 6. Offenders and their follow-up tasks

| Offender | Task |
|---|---|
| E1 canvas composite per frame | WG-6837 |
| E2, E3 timeline and layers panel | WG-6838 |
| slow fill or shape commit step (soakA) | WG-6839 |
| H5 no frame reuse | WG-6840 |
| H1-H3 transcript, log, journal | WG-6841 |
| H4 icon texture cache | WG-6842 |
| H6 synchronous `write_file`/`pick_file` | WG-6843 |
| start-up: device creation before anything is shown | WG-6844 |
| checks for the invariants | WG-6845 |
| S5, S6 unbounded spec structures, jobs toast query | WG-6846 |
| S1-S4 store and start-up disk on the frame path | WG-6847 |
