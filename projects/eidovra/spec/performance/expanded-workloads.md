# Workloads, budgets and resource accounts of the expanded product

Owner: PERF. Subsystem index: [index.md](index.md). Basis: [workloads.md](workloads.md) (manifest, seeds, the existing catalogue), [budgets.md](budgets.md), [budgets-interactive.md](budgets-interactive.md), [budgets-scale.md](budgets-scale.md), [memory.md](memory.md), [parallelism.md](parallelism.md), [measurement.md](measurement.md), `architecture/derived-content.md` (product keys, stale products, pinned bases), `architecture/incremental-computation.md`; `docs/design/skeleton-first.md` and `docs/perf/long-session-inventory.md` (the invariants this file keeps). Decision: ADR-1505. Requirements REQ-PERF-100 to REQ-PERF-108.

The expansion multiplies what a session holds: timelines of thousands of frames mixing drawn and generated frames, rigs with skins and many clips, procedural graphs, 3D scenes rendered to many directions, lights, scenes with tens of thousands of instances, and projects of thousands of assets. This file states the workload each claim is measured on, the budget, and the memory accounts. Every number is a budget to meet, measured by the harness of `measurement.md` on the hardware classes of `hardware.md`; none is a measurement already made.

## 1. Workload assumptions

The size of a project the product must handle, stated once:

| Quantity | Assumed maximum (must work) | Typical (must be fast) |
|---|---|---|
| Documents in a project | 2 000 | 50 |
| Assets in a project | 20 000 | 500 |
| Dependency edges (derived-content.md §8) | 2 000 000 | 20 000 |
| Layers in a sprite | 256 | 30 |
| Frames in a timeline | 5 000 | 200 |
| Cels in a sprite | 200 000 | 6 000 |
| Bones in a rig | 256 | 40 |
| Clips in a rig library | 500 | 40 |
| Skin slots with attachments | 64 slots, 512 attachments | 12 slots, 60 attachments |
| Nodes in a procedural graph | 5 000 | 150 |
| Triangles in a 3D scene | 1 000 000 | 50 000 |
| Directions in a sprite set | 64 | 8 |
| Lights in a scene | 64 | 4 |
| Scene objects in a scene (instances included) | 100 000 (ENV `MAX_SCENE_OBJECTS`) | 2 000 |
| Distinct assets instanced in one scene | 2 000 | 100 |
| Sprite size | 4 096 x 4 096 | 128 x 128 |

Where a quantity exceeds the maximum the product refuses the operation with the owner's named limit error; it never degrades silently.

## 2. Reference workloads

These rows extend the catalogue of `workloads.md` §3 (the same manifest and seed rules apply; each is built through the ordinary commands, never through a backdoor).

| Id | Content (exact) | Size and derived quantities |
|---|---|---|
| `WL-EXP-IDLE` | `WL-SPR-A` with 256 layers (cels as `WL-SPR-A`) in the drawing workspace at zoom 4, the viewport of `WL-VIEW`, no input for 600 frames. | 256 layers, 600 idle frames. |
| `WL-EXP-TIMELINE` | One sprite 128 x 128 RGBA with 30 layers and 5 000 frames at 100 ms; layer `l` has a one-tile cel on every frame `f` with `(l + f) mod 3 == 0`; 20 layers are skeletal-bound (their cels are the baked frames of `WL-EXP-RIG` clips); 100 tags. | 5 000 frames, about 50 000 cels, 100 tags. |
| `WL-EXP-RIG` | One rig of 64 bones as `WL-RIG-AUTO`'s chain with an added twig of 24 bones; 12 skin slots with 60 attachments; 40 clips of 60 keys per channel on every bone for position, rotation and scale; one state machine of 12 states and 30 transitions. | 88 bones, 40 clips, 633 600 keys. |
| `WL-EXP-BAKE` | `WL-EXP-RIG` baked to a sprite sheet of 40 clips x 8 directions x 24 frames at 128 x 128 indexed, shaded by `WL-EXP-LIGHT`'s key light, each baked cel then given a stamp. | 7 680 cels. |
| `WL-EXP-REBAKE` | `WL-EXP-BAKE` with a pixel patch of 40 pixels drawn on each of 1 000 cels (cel `k` patches pixels from `draw_u64(s_k, j)`), then one clip's rig edited so that every one of its 192 cels changes, then re-baked with `PreserveCorrections`. | 7 680 cels, 1 000 patched, 192 re-baked, 40 000 patched pixels. |
| `WL-EXP-GRAPH` | A procedural graph of 5 000 nodes in 50 layers of 100, built as `WL-GEN` (extended in depth and width), with 20 exposed parameters, evaluated at 128 x 128. | 5 000 nodes. |
| `WL-EXP-3D` | A 3D scene of 1 000 000 triangles in 2 000 objects, one skeleton of 64 bones animated by one clip, 4 lights, rendered at 128 x 128 pixel resolution through the pixel pipeline in 8 directions and 24 frames. | 192 renders of 128 x 128. |
| `WL-EXP-LIGHT` | One scene of 64 lights over a 1 920 x 1 080 view of 200 sprites, with dynamic shadows from 40 occluders. | 64 lights, 200 sprites. |
| `WL-EXP-SCENE` | A scene of 100 000 objects drawn from 2 000 shared assets (50 instances each), with 10 % of instances carrying a per-instance override and 1 % a correction of scope `Instance`; one shared asset then recoloured. | 100 000 instances, 2 000 assets, 10 000 overrides, 1 000 corrections. |
| `WL-EXP-PROJECT` | A project of 2 000 documents and 20 000 assets with 2 000 000 dependency edges (each asset references on average 100 others through instances, variants and library entries), 10 000 of the assets unused. | 20 000 assets, 2 000 000 edges. |
| `WL-EXP-PEAKS` | One audio asset of 600 s, 48 000 Hz, 2 channels (`AudioPcm`, 57 600 000 sample frames) for the `PeakPyramid` job. | 57 600 000 sample frames. |
| `WL-EXP-TIMELAPSE` | `WL-SPR-A` with 1 000 pinned revisions, one `TimelapseFrame` job per revision at the viewport of `WL-VIEW`. | 1 000 jobs. |
| `WL-EXP-HASH` | One external file of 1 GiB for the `HashExternal` job, read in chunks of 64 KiB. | 16 384 chunks. |
| `WL-EXP-SOAK` | `WL-SPR-A` driven by 100 000 scripted commands (strokes, new layers, new frames, undo and redo, bakes, shared-asset edits) in one session, with the memory account sampled every 1 000 commands. | 100 000 commands. |

## 3. Budgets

All values are budgets on `HW-A` unless a column says otherwise; the p-value is the percentile of n runs of `measurement.md`; a budget on `HW-B` is 2 times the `HW-A` value unless stated; `HW-C` budgets are in the table of `hardware.md`.

| Claim | Workload | Budget | Requirement |
|---|---|---|---|
| An idle frame costs a constant, independent of layer count | `WL-EXP-IDLE` | p95 program view time at most 2 ms and recomposed pixel count 0 for every idle frame; equal at 30 and 256 layers within 10 % | REQ-PERF-100 |
| Painting latency does not grow with the expansion | `WL-STK` with `WL-EXP-TIMELINE` open in another tab | p95 input-to-photon unchanged within 5 % of the baseline of `input-to-photon.md` | REQ-PERF-100 |
| Scrubbing a mixed timeline | `WL-EXP-TIMELINE` | scrubbing one frame (cel or skeletal): first pixels within 16 ms at p95 for drawn frames, within 50 ms for skeletal frames whose product is cached, within 150 ms when uncached (stale frame shown meanwhile) | REQ-PERF-101 |
| Opening a large project is skeleton first | `WL-EXP-PROJECT` | the shell is presented before any project load (ADR-1088); the project explorer is usable within 500 ms of open at p95; the full dependency edge set is built in the background in at most 5 s | REQ-PERF-102 |
| Impact of a shared edit is known before it runs | `WL-EXP-SCENE` | `qry:dep.impact` for the recolour returns in at most 150 ms at p95 with `truncated = false` for 50 affected instances and in at most 1 s for the 100 000-instance case | REQ-PERF-103 |
| A shared edit propagates | `WL-EXP-SCENE` | the transition applying the recolour takes at most 100 ms at p95 (it changes one asset; the 100 000 products recompute lazily, only for visible instances first) and the first visible frame shows the new colour within 250 ms | REQ-PERF-103 |
| Re-bake merges per pixel at bulk | `WL-EXP-REBAKE` | at most 4 s for 192 cels at p95, peak job bytes at most 256 MiB, cancellable (below); contested counts exact | REQ-PERF-104 |
| Bake of a rig set | `WL-EXP-BAKE` | at most 60 s on `HW-A`, at most 120 s on `HW-B`, progress reported at least once per 250 ms, cancel effective within 200 ms | REQ-PERF-104 |
| Procedural graph edit | `WL-EXP-GRAPH` | a one-parameter edit re-evaluates only the downstream closure; at most 100 ms p95 for a parameter in the last 10 % of the graph, at most 1 s for one in the first layer; unchanged-output cut-off (ADR-1501) leaves downstream stages unevaluated | REQ-PERF-105 |
| 3D render to pixel art | `WL-EXP-3D` | one 128 x 128 render at most 40 ms at p95 on `HW-A` GPU, 8 directions x 24 frames at most 10 s in total | REQ-PERF-105 |
| Lighting preview | `WL-EXP-LIGHT` | 60 frames per second sustained at p95 frame time at most 16.6 ms on `HW-A`; at most 33 ms on `HW-B` | REQ-PERF-105 |
| Dependency queries | `WL-EXP-PROJECT` | `qry:dep.graph` of depth 3 at most 50 ms p95; reverse lookup of one asset at most 20 ms p95 (reverse index maintained incrementally) | REQ-PERF-102 |
| A long session does not slow down | `WL-EXP-SOAK` | the p95 program view time of the last 1 000 commands is at most 1.1 times that of the first 1 000; non-derived memory growth between sample 10 and the last sample is at most 5 % beyond the bounded structures of §4 | REQ-PERF-107 |

## 4. Memory accounts

`MemoryAccount` (memory.md §1) gains one category, and the bounded structures of the expansion are listed so that growth is accounted for.

| Structure | Account | Bound | Eviction |
|---|---|---|---|
| Pinned bakes (bases of `BakeStamp`) | `non_derived_bytes` (project data) | the sum is proportional to the baked cels the user keeps; one base is stored once by content hash and shared by cels with equal pixels; indexed 8-bit tiles are 4 096 bytes | released when the last stamp referencing the base is replaced or removed; never evicted otherwise (INV-ARCH-024) |
| Derived store products | `derived_bytes` | `limit.perf_derived_store_bytes` | the policy of `incremental-computation.md` §4 |
| Thumbnails | `derived_bytes` | 64 x 64 indexed or RGBA per asset, at most 32 MiB total | LRU by `last_used_epoch` |
| GPU products | `gpu_bytes` | 60 % of the adapter's budget; 40 % reserved for the viewport and the compositor | least recently used product resource; viewport resources never |
| Dependency index | `non_derived_bytes` | at most 64 bytes per edge, so 128 MB at 2 000 000 edges | rebuilt, not evicted |
| Background job inputs and outputs | `job_peak_bytes` | declared per job before it is admitted (memory.md §3); no job without a declared peak | refused before allocation when the peak does not fit |
| Undo history | `undo_retained_bytes` | as memory.md §2, by structural sharing; a bake adds its replaced cels once, shared with the base | the undo limit |

## 5. Background computation and cancellation

1. **No compute on the frame path.** A frame never runs generator evaluation, a render, a bake or a validation. Anything above 4 ms estimated runs as a job (ARCH effects-jobs); work below it may run in the transition (ADR-0471, ADR-1063).
2. **Jobs in flight.** At most `max(1, cores - 2)` compute jobs run at once on native and at most `max(1, workers - 1)` in the browser; visible products have priority over prefetch and export, and a job for a product that is no longer visible is cancelled when its view closes.
3. **Cancellation.** A cancel takes effect between steps; the step length of every job kind is at most 50 ms on `HW-A` so that cancellation is effective in 200 ms. A cancelled job publishes nothing and the previous product stays (REQ-ARCH-210).
4. **Stale-while-revalidate.** The previous resident product is shown, marked stale, during recomputation (derived-content.md §4); the frame time does not include the recomputation.
5. **Prefetch.** After an edit the scheduler computes in this order: the visible viewport product, the products of the active timeline frame and its two neighbours, products that another visible panel reads, then thumbnails, then everything else; the order is a function of the dependency graph and the view state, so it is reproducible.
6. **Idle frames.** When no input, animation or job event arrives, the host repaints at most once per `idle_repaint_ms` (30 ms in the soak build) and reuses the last composited frame; a frame in which no source or product key changed recomposes zero pixels (REQ-PERF-100).

## 6. Requirements

### REQ-PERF-100 — Frame cost does not grow with layers, frames or session length
- **Statement:** An idle frame reuses the previous composition, and the program's view time with 256 layers is within 10 % of the time with 30 layers; painting latency with large timelines open stays within 5 % of the baseline.
- **Priority:** must

#### AC-PERF-100.1 — Idle frames
- **Criterion:** On `WL-EXP-IDLE`, 600 idle frames have p95 program view time at most 2 ms and 0 recomposed pixels in each; the p95 at 256 layers is at most 1.10 times that at 30 layers.
- **Verification:** perf-regression (TEST-PERF-100)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-IDLE".
hardware := "HW-A".
percentile := 95.
threshold := 2.
runs := 3.
```

### REQ-PERF-101 — Scrubbing a mixed timeline is responsive
- **Statement:** Scrubbing shows drawn frames within one frame, cached skeletal frames within 50 ms and uncached frames within 150 ms with the stale frame shown meanwhile.
- **Priority:** must

#### AC-PERF-101.1 — Scrub latency
- **Criterion:** On `WL-EXP-TIMELINE` over 300 scrub positions, p95 time to first pixels is at most 16 ms for drawn frames, 50 ms for cached skeletal frames and 150 ms for uncached skeletal frames.
- **Verification:** perf-regression (TEST-PERF-101)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-TIMELINE".
hardware := "HW-A".
percentile := 95.
threshold := 150.
runs := 3.
```

### REQ-PERF-102 — Large projects open skeleton first and answer dependency queries quickly
- **Statement:** The shell appears before project load; the explorer is usable within 500 ms; dependency edges are built in the background; graph and reverse lookups meet the stated bounds.
- **Priority:** must

#### AC-PERF-102.1 — Project open and dependency lookup
- **Criterion:** On `WL-EXP-PROJECT`, the explorer is usable within 500 ms at p95, the edge set is complete within 5 s, `qry:dep.graph` of depth 3 takes at most 50 ms at p95 and a reverse lookup at most 20 ms at p95.
- **Verification:** perf-regression (TEST-PERF-102)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-PROJECT".
hardware := "HW-A".
percentile := 95.
threshold := 500.
runs := 3.
```

### REQ-PERF-103 — A shared-asset edit reports its impact fast and propagates lazily
- **Statement:** `qry:dep.impact` returns within the stated times, the transition of a shared edit is fast, and visible instances show the change first.
- **Priority:** must

#### AC-PERF-103.1 — Impact and propagation
- **Criterion:** On `WL-EXP-SCENE`, `qry:dep.impact` takes at most 150 ms at p95 for the 50-instance case and at most 1 s for the 100 000-instance case, the recolour transition at most 100 ms at p95, and the first visible frame shows the new colour within 250 ms.
- **Verification:** perf-regression (TEST-PERF-103)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-SCENE".
hardware := "HW-A".
percentile := 95.
threshold := 250.
runs := 3.
```

### REQ-PERF-104 — Bakes are bounded, reported and cancellable
- **Statement:** Re-bake and rig-set bake meet the stated times and peak bytes, report progress at least every 250 ms and cancel within 200 ms with the document unchanged.
- **Priority:** must

#### AC-PERF-104.1 — Re-bake
- **Criterion:** On `WL-EXP-REBAKE`, the re-bake of 192 cels takes at most 4 s at p95 with peak job bytes at most 256 MiB and a contested count equal to the exact count of overlapping pixels; a cancel at 50 % leaves the document hash equal to before.
- **Verification:** perf-regression (TEST-PERF-104)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-REBAKE".
hardware := "HW-A".
percentile := 95.
threshold := 4000.
runs := 3.
```

#### AC-PERF-104.2 — Rig set bake
- **Criterion:** On `WL-EXP-BAKE`, the bake completes in at most 60 s on `HW-A` and at most 120 s on `HW-B` with at least one progress report per 250 ms, and a cancel is effective within 200 ms.
- **Verification:** perf-regression (TEST-PERF-105)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-BAKE".
hardware := "HW-A".
percentile := 95.
threshold := 60000.
runs := 3.
```

### REQ-PERF-105 — Procedural, 3D and lighting work meets interactive budgets through incremental evaluation
- **Statement:** A graph parameter edit re-evaluates only its downstream closure with cut-off; 3D pixel renders and the lighting preview meet the stated times.
- **Priority:** must

#### AC-PERF-105.1 — Graph edit
- **Criterion:** On `WL-EXP-GRAPH`, a one-parameter edit in the last 10 % of the graph takes at most 100 ms at p95, one in the first layer at most 1 s, and an edit whose output bytes are equal evaluates no downstream node.
- **Verification:** perf-regression (TEST-PERF-106)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-GRAPH".
hardware := "HW-A".
percentile := 95.
threshold := 1000.
runs := 3.
```

#### AC-PERF-105.2 — 3D and lighting
- **Criterion:** On `WL-EXP-3D` one render takes at most 40 ms at p95 and the 192 renders at most 10 s; on `WL-EXP-LIGHT` the p95 frame time is at most 16.6 ms on `HW-A` and 33 ms on `HW-B`.
- **Verification:** perf-regression (TEST-PERF-107)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-3D".
hardware := "HW-C-GPU".
percentile := 95.
threshold := 40.
runs := 3.
```

### REQ-PERF-106 — Memory is bounded by named accounts and a job is admitted only with a declared peak
- **Statement:** Every structure of §4 has its bound, a job without a declared peak is refused, a job whose peak does not fit is refused before allocation, and the GPU product pool never exceeds 60 % of the adapter budget.
- **Priority:** must

#### AC-PERF-106.1 — Admission
- **Criterion:** For 200 generated jobs, a job with no declared peak is refused with the owner's limit error before it allocates (as AC-PERF-031.1), a job whose declared peak exceeds the available bytes is refused before any allocation, and the GPU product pool at the end of a 10 minute mixed run is at most 0.6 of the adapter budget.
- **Verification:** integration (TEST-PERF-108)
- **Class:** exact

```test
kind := integration.
given := [jobs(200), mixed_run_minutes(10)].
do := [submit_each_job, run_mixed_workload, read_gpu_pool].
expect := [undeclared_refused == true, oversize_refused_before_allocation == true, gpu_pool_fraction_at_most == 0.6].
```

### REQ-PERF-107 — A long session does not slow down or grow without bound
- **Statement:** Over 100 000 commands the p95 program view time and the non-derived memory stay within the stated growth.
- **Priority:** must

#### AC-PERF-107.1 — Soak
- **Criterion:** On `WL-EXP-SOAK`, the p95 program view time of the last 1 000 commands is at most 1.10 times that of the first 1 000, and the non-derived memory at the last sample is at most 1.05 times that at sample 10 beyond the bounded structures of §4.
- **Verification:** perf-regression (TEST-PERF-109)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-EXP-SOAK".
hardware := "HW-A".
percentile := 95.
threshold := 110.
runs := 3.
```

### REQ-PERF-108 — Background work never blocks the frame and is prioritized by visibility
- **Statement:** No frame runs compute above 4 ms estimated; jobs in flight respect the cap; visible products are scheduled before prefetch; a closed view cancels its jobs.
- **Priority:** must

#### AC-PERF-108.1 — Priority and cap
- **Criterion:** During 60 s of mixed editing on `WL-EXP-TIMELINE`, the number of jobs in flight never exceeds the cap, no frame exceeds 16.6 ms at p99, jobs for visible products start before jobs for prefetch in 100 % of contested starts, and closing a view cancels its pending jobs within 200 ms.
- **Verification:** integration (TEST-PERF-110)
- **Class:** exact

```test
kind := integration.
given := [workload("WL-EXP-TIMELINE"), mixed_editing_seconds(60)].
do := [run_mixed_editing, sample_jobs_and_frames, close_a_view].
expect := [jobs_in_flight_at_most_cap == true, p99_frame_ms_at_most == 16.6, visible_before_prefetch == true, cancel_within_ms == 200].
```

## 7. Tests

### TEST-PERF-100 — Idle frame cost
- **Verifies:** AC-PERF-100.1
- **Method:** perf-regression

### TEST-PERF-101 — Mixed timeline scrubbing
- **Verifies:** AC-PERF-101.1
- **Method:** perf-regression

### TEST-PERF-102 — Large project open and dependency lookup
- **Verifies:** AC-PERF-102.1
- **Method:** perf-regression

### TEST-PERF-103 — Shared edit impact and propagation
- **Verifies:** AC-PERF-103.1
- **Method:** perf-regression

### TEST-PERF-104 — Re-bake at bulk
- **Verifies:** AC-PERF-104.1
- **Method:** perf-regression

### TEST-PERF-105 — Rig set bake
- **Verifies:** AC-PERF-104.2
- **Method:** perf-regression

### TEST-PERF-106 — Graph edit
- **Verifies:** AC-PERF-105.1
- **Method:** perf-regression

### TEST-PERF-107 — 3D render and lighting preview
- **Verifies:** AC-PERF-105.2
- **Method:** perf-regression

### TEST-PERF-108 — Job admission and GPU pool
- **Verifies:** AC-PERF-106.1
- **Method:** integration

### TEST-PERF-109 — Soak
- **Verifies:** AC-PERF-107.1
- **Method:** perf-regression

### TEST-PERF-110 — Background priority and cap
- **Verifies:** AC-PERF-108.1
- **Method:** integration
