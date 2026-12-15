# Skeleton first: the shell at once, everything heavy in the background (WG-6834)

Decision record: `spec/decisions/ADR-1088.md`. Evidence: `docs/perf/long-session-inventory.md` (what grows, what
touches disk, what scales per frame) and `docs/perf/soak-2026-12-12/` (measurements). Follow-up tasks: section 7.

## 1. What the owner asked for

1. A way to see every place that can grow with use or load from disk: the inventory, plus the host telemetry and
   the soak harness that measure it on a running build (section 5).
2. The main window's skeleton appears immediately every time, and all other work runs in the background.

## 2. What the measurements say

Measured on 2026-12-12 with Eidovra master `06f6a6c` emitted into the Noema host, plus the telemetry of Noema branch
`wg-6834` (`0007502`). Headless means `noema-app record`: the program's `step`/`view` and egui layout with no GPU.
Window means `noema-app window --drive`: the real wgpu window.

| Run | Session | Program `view` per frame, p50 | Frame interval (window) |
|---|---|---|---|
| soakC | empty 16 x 16 sprite, tool clicks only | 16 ms (shell only), 35 ms with the sprite | n/a |
| soakB | 60 three-point strokes in one layer | 45 ms, flat | n/a |
| soakE | 25 documents, one stroke each | 47 ms, flat | winE: p50 48-78 ms, flat, idle frames included |
| soakD | a new layer plus a stroke every 30 frames | 17 ms, then 341 ms at about 21 layers: about +13 ms per layer | winD12: 252 ms at 13 layers, idle frames included |
| pilot64 | 64 x 64 sprite, one layer | 330-375 ms | n/a |

- The time goes into the program's `view`: the canvas is recomposed every frame, and every pixel scans every cel
  (inventory E1). Egui drawing takes 0.3 ms, validation 0.03 ms, and a step 18 ms for a stroke.
- Strokes, documents and time do not increase the per-frame cost. Layers do (cels and frames would too, by the same
  code), and so does sprite area. This growth is the "slows down after long use" the owner expects.
- Memory is not the problem in this build. Over these runs the live heap grew by 0.2 to 0.7 MB. The host
  transcript grows by about 27 bytes per line and 3 lines per event, forever. That is the only host structure still
  growing in the second half of a window run.
- The build does no disk I/O at all. Its `Store` effects are dropped at the host boundary (inventory 2.4). The spec
  does put disk on the frame path (inventory 3.2), so that has to be designed in before persistence is built.

## 3. The design

### 3.1 The skeleton

The shell is `view(init)`. `init` is pure (2 ms). The shell's `view` costs 16 ms today, and that comes down once
frame reuse and the composite fixes land. It reads no file and no store. Its fonts are the bundled defaults. The
first presented frame is this shell. Nothing may be inserted before it:

- **Moves after the first frame:** the spec's recovery probe with its full scans of candidate stores (native-host.md
  line 194; owner question Q4), the scratch-folder listing, `recent-paths.json`, `preferences.json` beyond the
  `gpu.backend` key the adapter needs, `host-config.json` for MCP, extra fonts, thumbnails, and project or document
  loads. Each one is a job or a host request. The answer comes back as an event, and the shell shows a placeholder
  or progress in the meantime, such as "Looking for recoverable work…" or a greyed recent list.
- **Before and during GPU device creation.** Of the 733 ms to the first frame, 624 ms is window plus wgpu device
  creation (WG-6833 works on the backend choice; this design does not repeat that work). The host changes in three
  stages:
  1. Create and show the window at once, with the theme's background colour as its class background. Then nothing
     white and nothing empty flashes.
  2. Create the adapter and device on another thread (wgpu device creation is `Send` on native). Meanwhile the UI
     thread runs `init`, `view(init)` and egui tessellation of the shell. The first frame then costs
     `max(device, shell)` instead of their sum, and is presented as soon as the device exists (WG-6844).
  3. Optionally, draw the shell before the device exists by rasterising the first tessellated frame in software and
     blitting it to the window. This adds a software path and a vendored dependency to the host, so it is owner
     question Q7. The recommendation is to measure stages 1 and 2 first.

### 3.2 Background work

- **Host.** Every platform operation that can block (file read and write, dialog, store open/scan/append, directory
  listing, font load) runs on a host worker. Its result is delivered as an event on a later step. The host already
  answers `write_file` and `pick_file` with events, so only where they execute changes (WG-6843). Replay keeps
  feeding the recorded results and stays deterministic, because results are inputs.
- **Eidovra.** The spec's job model (resumable steps, progress, cancellation; ADR-0005, effects-jobs.md) is the
  vehicle for document decode, previews, thumbnails, composites over large content and compaction. `Store` effects
  run sequentially inside `run` today (runtime.md lines 212 and 644-645). They become asynchronous with completion
  events, so the frame never waits on project open, the per-edit append and its fsync, autosave or compaction. This
  is a change to the core contract, so it is owner question Q1.

### 3.3 Per-frame work bounded by what is visible

- **The host reuses the last frame** when no step ran and the size is unchanged. `view` is a pure function of
  `(state, w, h)`, so this is exact. Idle frames then cost nothing (WG-6840).
- **No whole-document aggregates in `view`.** The canvas composite is derived when content changes, in `step` for
  small edits and in a job for large ones, following the spec's own tile model (ADR-1057: cached tiles, changed tiles
  uploaded, visible first). `view` reads the cached result. A cel is found through a `(layer, frame)` index, never
  by `map.values` plus a filter (WG-6837). The timeline and the layers panel look up visible rows by index (WG-6838).
  The jobs toast is derived from session state, not from `qry:job.list` (WG-6846).
- **The host does not hash or re-upload an unchanged canvas.** Today it hashes every canvas pixel every frame to
  decide whether to re-upload. With a revision number and a damaged rectangle on `std.ui.Canvas` (owner question Q5),
  it uploads only what changed.

### 3.4 Bounds everywhere

Every structure that grows with use has a bound or an eviction rule, in three places:

- **The state.** Inventory 3.1 lists what is unbounded today: spill blobs, the simulation event log,
  `RevisionIndex`, the undo stacks of deleted branches, `tiled_mode`, the recovery list and scratch drafts (WG-6846).
- **The host.** The transcript, log and journal are bounded in window runs (WG-6841), and the mask and glyph
  textures are evicted (WG-6842).
- **Disk.** The revision DAG has no automatic trim (owner question Q2), and spill blobs have no delete.

## 4. Invariants and how each is checked

| Invariant | Check | Where |
|---|---|---|
| **I1. The first presented frame needs no disk read and no store load.** | (a) Start-up telemetry marks: no file read between process start and the first present, apart from the executable's own load (start-up trace of the `startup-timing` work). (b) A run whose store directory is unreadable still presents the shell within the first-frame budget. (c) Spec: `app.init` and the first `view` emit no `Store`/file effect (static check over the translation). | WG-6844, WG-6847 |
| **I2. The frame path does no disk I/O and makes no blocking platform call.** | (a) A lint over `runtime/noema-host-egui/src` that refuses `std::fs`, `File`, `rfd` and process spawns outside the off-frame modules. (b) Telemetry assertion: a write that a test double delays by 2 s does not raise the frame interval p99. (c) Spec rule: no `Store`/`WriteFiles`/read effect executes inside `run`. | WG-6845, WG-6843, WG-6847 |
| **I3. Per-frame work is bounded by visible content.** | Soak thresholds (`soak.py`): (a) with the visible area fixed, `view` p50 at 13 layers is at most 1.2x `view` p50 at 1 layer (soakD shape); (b) 25 documents leave `view` flat (soakE shape, holds today); (c) an idle window calls `view` zero times after its first frame. Static check: nothing reachable from `app.view` calls `std.map.values` on content maps. | WG-6837, WG-6838, WG-6840, WG-6845 |
| **I4. Every growing structure has a bound or an eviction rule.** | (a) Spec: each collection field of the state types names a limit constant or an eviction rule; a specval rule can enforce this once WG-6846 lands. (b) Host: in a 2-minute steady or idle window soak, no `host_*`, `fx_*` or `layout_*` size grows in the second half (telemetry `growth.json`, `second_half_growth` = 0). | WG-6846, WG-6841, WG-6842, WG-6845 |
| **I5. Heavy work reports progress and can be cancelled.** | Spec: every job kind has a progress unit (effects-jobs.md, ADR-1082/1085 pattern). Shell: a placeholder or progress is drawn for every pending background result. | WG-6847 |

## 5. How to look again (the "see every place" tool)

- **Inventory:** `docs/perf/long-session-inventory.md` lists each structure with its bound, eviction and file:line,
  for the host, the build and the spec.
- **Telemetry:** set `NOEMA_TELEMETRY=PATH` on any `noema-app` run (Noema `docs/telemetry.md`, "Host frame
  telemetry"). Each window of frames gives phase percentiles and the size of every host structure.
- **Soak:** `python tools/eidovra-soak/soak.py record|window|plot` runs a session under the 6 GB cap and a wall
  limit, then plots `frame-times.png`, `memory.png` and `sizes.png` and writes `growth.json`, which names the sizes
  still growing in the second half.
- **Missing: per-structure sizes inside the program state.** The host cannot see them. Emitted types derive only
  `Clone`, so they cannot be walked generically. Sizes of the program's own structures (cels, layers, revisions) need
  a size reflection from the Noema Rust emitter. Until then they are inferred from controlled soaks, one variable at
  a time (sessions B, C, D and E).

## 6. Questions for the owner (one-way choices; not decided here)

| # | Question | Why it is one-way | Recommendation |
|---|---|---|---|
| Q1 | Do `Store` effects become asynchronous, with a completion event, instead of running sequentially inside `run` (amends ADR-0106 and runtime.md lines 212 and 644-645)? | Changes the core contract: a command's success no longer means "durable", and the session state gains pending-store bookkeeping. | **Yes.** Apply the edit in memory at once. Durability runs as a background operation with an in-state "saving / unsaved" marker. The frame never waits. |
| Q2 | Is the revision DAG on disk trimmed by automatic background compaction (today "never automatic in version 1", dependencies-cache-gc.md lines 101-102)? | Changes what a saved project keeps. | **Yes, as a job.** Keep everything reachable from heads, checkpoints and the undo window, with a retention preference. Never on the frame path. |
| Q3 | Does the loaded-revision index evict (LRU, reload on demand) instead of refusing at 4,096 (`err:revision.limit_exceeded`)? | Core state shape and a public error. | **Evict.** A refusal that ordinary long use reaches is a failure mode, not a bound. |
| Q4 | Does the recovery probe move after the first frame (native-host.md line 194)? | Changes documented start-up behaviour. | **Yes.** Probe as a job and show recoverable drafts as a notification or Home section when it finishes. |
| Q5 | Does `std.ui.Canvas` gain a revision number and a damaged rectangle? | Public Noema interface (`std.ui`); every application that builds a canvas changes. | **Yes.** The host re-uploads only on a new revision, and only the damaged rectangle. Per-frame cost then stops depending on canvas area. |
| Q6 | Where does the cached composite live: a per-sprite entry of `DerivedStore` maintained by `step` and jobs, or a new `SessionState` field? | Core state shape. | **`DerivedStore`**, with the spec's tile model (ADR-1057). It already has a budget and LRU eviction. |
| Q7 | Does the host get a software-rendered first frame before the GPU device exists? | Adds a renderer path and a vendored dependency to Noema's host. | **Not yet.** Do stages 1 and 2 of section 3.1 first, measure, and add it only if the remaining gap is above the first-frame budget. |

## 7. Follow-up tasks (filed under WG-6834)

| Task | Offender | Repository |
|---|---|---|
| WG-6837 | E1: canvas composite out of `view`; cel lookup by index | Eidovra spec |
| WG-6838 | E2, E3: timeline and layers panel bounded by visible rows | Eidovra spec |
| WG-6839 | a fill or shape commit step up to 1 s on 16 x 16 (soak A) | Eidovra spec |
| WG-6840 | H5: host reuses the last frame when nothing changed | Noema |
| WG-6841 | H1-H3: transcript, log and journal bounded in window runs | Noema |
| WG-6842 | H4: mask and glyph texture eviction | Noema |
| WG-6843 | H6: `write_file` and `pick_file` off the UI thread | Noema |
| WG-6844 | skeleton-first start-up, device creation overlapped with the shell | Noema |
| WG-6845 | I2/I3/I4 checks: frame-path I/O lint and soak thresholds | Noema, Eidovra tools |
| WG-6846 | S5, S6: bounds or eviction for every unbounded spec structure; jobs toast without a query | Eidovra spec |
| WG-6847 | S1-S4: start-up and store effects off the frame path (after Q1 and Q4) | Eidovra spec |

Dependency order: WG-6840 and WG-6837 remove most of the measured per-frame cost, and neither depends on the
others. WG-6845 turns the invariants into checks and should land before or with them. WG-6844 is independent of the
view work and coordinates with WG-6833. WG-6847 waits on Q1 and Q4. WG-6846 waits on Q2 and Q3 for the saved-format
parts only.
