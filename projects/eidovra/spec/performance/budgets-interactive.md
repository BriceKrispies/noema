# Budgets: interactive responsiveness

Owner: PERF. Subsystem index: [index.md](index.md). Other budget files: [budgets.md](budgets.md),
[budgets-scale.md](budgets-scale.md), [memory.md](memory.md).

Every bound in this file is an upper bound on a percentile of a measured distribution, taken on the
classes and workloads named in the criterion. The measurement rules are in [measurement.md](measurement.md)
and the stages of the brush path are in [input-to-photon.md](input-to-photon.md). A bound is a
requirement to be measured; no value here is a measured result.

Symbols: `ms` milliseconds; `p95` the 95th percentile by nearest rank; `p99` the 99th percentile; `n`
the number of measured samples; `HW-A`, `HW-B` and `HW-C-GPU` the classes of
[hardware.md](hardware.md); `WL-*` the workloads of [workloads.md](workloads.md).

## 1. Startup (REQ-PERF-010)

### REQ-PERF-010 — Startup is bounded for an empty project and for the reference sprite
- **Statement:** The application presents its first frame within the bounds below, measured from process start (native) or navigation start (browser).
- **Priority:** must

#### AC-PERF-010.1 — Native empty project, first frame
- **Criterion:** Native start with no project open reaches the first presented frame in at most 1000 ms at p95 on `HW-A` and at most 2000 ms at p95 on `HW-B`. One run is one process launch. Each run set is n = 20 launches, preceded by one discarded launch that warms the OS cache. Verdict: the median of three run sets, each the p95 over its 20 launches (60 measured launches in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-005)
- **Class:** approximate
```test
kind := perf_regression.
workload := "WL-EMPTY".
hardware := ["HW-A", "HW-B"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 1000.0), perf.bound_at("HW-B", 95, 2000.0)].
runs := [20, 20, 20].
expect := [launches_per_run_set == 20, discarded_warmup_launches == 1].
```

#### AC-PERF-010.2 — Native open of WL-SPR-A
- **Criterion:** Opening `WL-SPR-A` from its project file to its first presented frame takes at most 3000 ms at p95 on `HW-A` and at most 6000 ms at p95 on `HW-B`. One run is one open. Verdict: the median of three run sets, each the p95 over n = 10 opens, which is the maximum of the 10 (30 opens in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-005)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := ["HW-A", "HW-B"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 3000.0), perf.bound_at("HW-B", 95, 6000.0)].
runs := [10, 10, 10].
expect := [open_source == project_file(), runs_per_set == 10].
```

#### AC-PERF-010.3 — Browser empty project, first frame
- **Criterion:** Navigation to the first presented frame with the module in the HTTP cache takes at most 3000 ms at p95 on `HW-C-GPU`. One run is one navigation. Verdict: the median of three run sets, each the p95 over n = 20 navigations (60 in total, measurement.md §2.1). Tolerance: 0 % above the bound. The uncached download is not part of this bound; its size is bounded by REQ-PERF-026.
- **Verification:** perf-regression (TEST-PERF-005)
- **Class:** approximate
```test
kind := perf_regression.
workload := "WL-EMPTY".
hardware := ["HW-C-GPU"].
percentile := 95.
threshold := [perf.bound_at("HW-C-GPU", 95, 3000.0)].
runs := [20, 20, 20].
expect := [navigations_per_run_set == 20, module_in_http_cache == true].
```

## 2. Brush responsiveness (REQ-PERF-011, REQ-PERF-012, REQ-PERF-013)

### REQ-PERF-011 — A single brush dab reaches the photon within two frames
- **Statement:** The input-to-photon latency of one 16 px round brush dab on `WL-SPR-A` at zoom 4 is bounded at p95 and p99, and each stage of the path ([input-to-photon.md](input-to-photon.md)) has its own bound. Every round dab of diameter up to `INLINE_DAB_DIAMETER_PX_MAX` (64 px) takes the same inline path and touches at most four tiles; a larger dab takes the job path of AC-PERF-011.5.
- **Priority:** must

#### AC-PERF-011.1 — End-to-end bounds on HW-A
- **Criterion:** Over n = 1000 dabs of `WL-DAB-SPR` (workloads.md §3, the pointer positions and the 16 px brush are fixed by its formula), the input-to-photon latency is at most 33.3 ms at p95 and at most 50.0 ms at p99 on `HW-A`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-006)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-DAB-SPR".
hardware := "HW-A".
percentile := [95, 99].
threshold := [perf.bound_at("HW-A", 95, 33.3), perf.bound_at("HW-A", 99, 50.0)].
runs := 1000.
expect := [dab_count == 1000].
```

#### AC-PERF-011.2 — End-to-end bounds on the other classes
- **Criterion:** The same workload on `HW-B` and `HW-C-GPU` has p95 at most 50.0 ms. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-006)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-DAB-SPR".
hardware := ["HW-B", "HW-C-GPU"].
percentile := 95.
threshold := [perf.bound_at("HW-B", 95, 50.0), perf.bound_at("HW-C-GPU", 95, 50.0)].
runs := 1000.
```

#### AC-PERF-011.3 — Stage bounds on HW-A
- **Criterion:** On `HW-A`, over the same 1000 dabs, the p95 of each stage is at most: S1 event to command 0.5 ms; S2 preview query, including the inline flatten of at most `INLINE_FLATTEN_TILES_MAX` (4) touched tiles, 3.0 ms; S3 GPU upload of the touched tiles 2.0 ms; S4 paint from the start of the frame's paint step to the `present` call 8.0 ms. The stages are those of [input-to-photon.md](input-to-photon.md) §1. Tolerance: 0 % above each bound.
- **Verification:** perf-regression (TEST-PERF-006)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-DAB-SPR".
hardware := "HW-A".
percentile := 95.
threshold := [perf.stage_bound("HW-A", "S1", 0.5), perf.stage_bound("HW-A", "S2", 3.0), perf.stage_bound("HW-A", "S3", 2.0), perf.stage_bound("HW-A", "S4", 8.0)].
runs := 1000.
expect := [inline_flatten_tiles_max == limit.inline_flatten_tiles_max].
```

#### AC-PERF-011.4 — Acquire wait inside S4 on HW-A
- **Criterion:** On `HW-A`, over the same 1000 dabs, the time from the start of texture acquisition to its return, which lies inside S4, is at most 2.0 ms at p95, under the presentation configuration of ADR-1064 (`present_mode = Fifo`, `desired_maximum_frame_latency = 1`). The run header records both configuration values. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-006)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-DAB-SPR".
hardware := "HW-A".
percentile := 95.
threshold := perf.stage_bound("HW-A", "acquire_wait", 2.0).
runs := 1000.
expect := [present_mode == Fifo(), desired_maximum_frame_latency == 1].
```

#### AC-PERF-011.5 — Brush diameters above the inline limit
- **Criterion:** Each round dab of diameter 256 px at zoom 4 (`WL-DAB-LRG`, 30 dabs, each committed as a one-point stroke on release) on `HW-A` takes the job path of `input-to-photon.md` §2. The job wall time of its `JobKind::FlattenTiles` job, from `Effect::Job` submission to its `EffectResult`, is at most 50 ms at p95 over n = 30 dabs, and every frame during the job shows, for each tile, either its previous content or its new content, with zero exceptions. Verdict: the median of three run sets, each the p95 over n = 30 dabs (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-006)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-DAB-LRG".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 50.0).
runs := [30, 30, 30].
expect := [dab_diameter_px == 256, zoom == 4, job_kind == FlattenTiles(), frames_with_neither_old_nor_new_tile_content == 0].
```

### REQ-PERF-012 — A stroke of 10 000 points commits within 50 ms
- **Statement:** Committing the stroke of `WL-STK` (one `cmd:draw.stroke` with 10 000 points on a 1024 × 1024 cel) takes at most the bound below. The value is the stroke-model target of ASE (`editor/pixel-editor/tools/stroke-model.md` §11) adopted as a budget.
- **Priority:** must

#### AC-PERF-012.1 — Stroke commit on HW-A and HW-B
- **Criterion:** The transition and effect preparation of `WL-STK` take at most 50 ms at p95 on `HW-A`, and at most 100 ms at p95 on `HW-B` and `HW-C-GPU`, over n = 30 commits, each commit on a freshly built workload. `WL-STK` has 10 000 points, which is `STROKE_INLINE_POINTS_MAX` (budgets.md §2), the largest stroke whose commit runs inline; this criterion therefore verifies the admitted inline maximum. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-007)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-STK".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 50.0), perf.bound_at("HW-B", 95, 100.0), perf.bound_at("HW-C-GPU", 95, 100.0)].
runs := 30.
expect := [stroke_points == limit.stroke_inline_points_max, workload_rebuilt_per_commit == true].
```

### REQ-PERF-013 — Undo and redo of one stroke are immediate
- **Statement:** Undo and redo of one stroke of the `WL-UNDO-100` history restore the state and re-upload its touched tiles within the bound.
- **Priority:** must

#### AC-PERF-013.1 — Undo and redo latency
- **Criterion:** One undo or one redo of `WL-UNDO-100` at its newest entry takes at most 20 ms at p95 on `HW-A` and at most 40 ms at p95 on `HW-B`, over n = 200 operations (alternating undo and redo). Verdict: the median of three run sets, each the p95 over n = 200 operations (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-007)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-UNDO-100".
hardware := ["HW-A", "HW-B"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 20.0), perf.bound_at("HW-B", 95, 40.0)].
runs := [200, 200, 200].
expect := [operations_alternate_undo_redo == true, operation_target == newest_entry()].
```

#### AC-PERF-013.2 — Undo is a pointer change for the state
- **Criterion:** The part of an undo that changes the project state (excluding the tile re-upload) creates no new tile payload: the number of newly allocated `Arc<Tile>` values during 200 undo and redo steps is zero. Measured by the allocation counter of the harness. Zero allocations.
- **Verification:** unit (TEST-PERF-007)
- **Class:** exact

```formal
statement := holds(perf.new_arc_tile_allocations(perf.undo_redo_steps(200)) == 0).
evidence := concrete.
```

## 3. Viewport frame time (REQ-PERF-014)

Frame time is the interval between consecutive presents measured at the boundary (`measurement.md` §3),
including egui layout, the command pump of the runtime and the GPU submission.

### REQ-PERF-014 — The viewport holds its frame budget for the reference sprite and forests
- **Statement:** The interval between presented frames of the viewport, for each reference view, is bounded at p95 by the value of its class.
- **Priority:** must

#### AC-PERF-014.1 — Sprite views at zoom 1, 4 and 8
- **Criterion:** `WL-SPR-A` at zoom 1, 4 and 8 in `WL-VIEW`, over 600 measured frames after 120 warm-up frames: p95 frame time at most 16.7 ms on `HW-A`, at most 33.3 ms on `HW-B` and `HW-C-GPU`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 16.7), perf.bound_at("HW-B", 95, 33.3), perf.bound_at("HW-C-GPU", 95, 33.3)].
runs := 600.
expect := [zoom_levels == [1, 4, 8], view == "WL-VIEW", warmup_frames == 120].
```

#### AC-PERF-014.2 — Forest M view
- **Criterion:** `WL-FOR-M` at the `WL-VIEW` camera, same frame sampling: p95 at most 16.7 ms on `HW-A`, 33.3 ms on `HW-B` and `HW-C-GPU`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 16.7), perf.bound_at("HW-B", 95, 33.3), perf.bound_at("HW-C-GPU", 95, 33.3)].
runs := 600.
expect := [view == "WL-VIEW", warmup_frames == 120].
```

#### AC-PERF-014.3 — Forest L view
- **Criterion:** `WL-FOR-L` at the `WL-VIEW` camera, same frame sampling: p95 at most 33.3 ms on `HW-A`, 50.0 ms on `HW-B` and `HW-C-GPU`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-L".
hardware := ["HW-A", "HW-B", "HW-C-GPU"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 33.3), perf.bound_at("HW-B", 95, 50.0), perf.bound_at("HW-C-GPU", 95, 50.0)].
runs := 600.
expect := [view == "WL-VIEW", warmup_frames == 120].
```

#### AC-PERF-014.4 — Draw-call count
- **Criterion:** On `WL-FOR-L` at the `WL-VIEW` camera, the number of GPU draw submissions per frame is at most 512 for every frame of the 600 measured frames. Zero frames above the bound. Instanced batches count as one submission (REQ-PERF-048 batching rule).
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** exact

```test
kind := counted.
workload := "WL-FOR-L".
unit := "gpu_draw_submission_per_frame".
threshold := at_most(512).
given := [camera("WL-VIEW"), measured_frames(600), instanced_batch_counts_as(1)].
runs := 600.
expect := [frames_above_bound == 0].
```

#### AC-PERF-014.5 — Native inline commands and frame stalls
- **Criterion:** On `HW-A`, with the native frame loop running `WL-SPR-A` at zoom 4: (a) zero presented frames during the 1000 dabs of AC-PERF-011.1 have an interval above 50.0 ms; (b) each inline command applied in the frame loop leaves the frame interval of the frame that applies it at most its own bound, with zero exceptions, the statistic being the single frame of each application and not a percentile. The admitted inline set is exactly the following, and the frame interval is verified on its worst member of each kind: (i) a single stroke commit of at most `STROKE_INLINE_POINTS_MAX` (10 000) points, verified by AC-PERF-012.1 (bound 50.0 ms); (ii) a single whole-canvas fill of at most `FILL_INLINE_CELLS_MAX` (16 777 216) cells, verified by AC-PERF-015.3 (bound 200.0 ms); (iii) a transaction of at most `UI_INLINE_TXN_COMMANDS_MAX` (100) sub-commands, with at most `UI_INLINE_TXN_STROKE_POINTS_MAX` (10 000) stroke points in total and no `cmd:draw.fill`, verified on its two worst cases: the 100-update scene transaction of AC-PERF-022.3 (bound 50.0 ms, 100 `cmd:scene.object_update`) and 100 `cmd:draw.stroke` commands of 100 points each (10 000 points in total, bound 50.0 ms). Every other command or transaction is not applied in the frame loop (ADR-1087). (c) the runtime trace records zero transactions applied in the native frame loop over the MCP test set that exceed `UI_INLINE_TXN_COMMANDS_MAX` sub-commands or `UI_INLINE_TXN_STROKE_POINTS_MAX` stroke points, or that contain `cmd:draw.fill`. The set-duration transaction of AC-PERF-016.4 has 200 sub-commands, so it is not applied in the frame loop and it is not a clause (b) command: it runs in the headless host (ADR-1081, `performance/_interfaces.md` Consumes, MCP).
- **Verification:** perf-regression (TEST-PERF-008)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := "HW-A".
percentile := 100.
threshold := [perf.bound_at("HW-A", 100, 50.0), bound(inline_stroke_commit, "AC-PERF-012.1"), bound(inline_fill_commit, "AC-PERF-015.3"), bound(inline_scene_transaction, "AC-PERF-022.3"), perf.bound_at("HW-A", 100, 50.0)].
runs := 1000.
expect := [zoom == 4, inline_stroke_points_max == limit.stroke_inline_points_max, inline_fill_cells_max == limit.fill_inline_cells_max, inline_txn_commands_max == limit.ui_inline_txn_commands_max, inline_txn_stroke_points_max == limit.ui_inline_txn_stroke_points_max, fill_in_inline_transaction == false, frame_loop_transactions_over_limit == 0].
```

## 4. Large sprite documents (REQ-PERF-015)

### REQ-PERF-015 — Large raster documents stay interactive for canonical and viewport work
- **Statement:** Canonical composites and whole-canvas operations on the large raster workloads are bounded.
- **Priority:** must

#### AC-PERF-015.1 — Canonical flatten of a 64-layer frame
- **Criterion:** The canonical flatten of `WL-CAN-256` (one frame, 256 × 256, 64 layers) takes at most 10 ms at p95 on `REF-ST`, over n = 100 runs. Verdict: the median of three run sets, each the p95 over n = 100 runs (measurement.md §2.1, ADR-1080) (300 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-009)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-CAN-256".
hardware := "REF-ST".
percentile := 95.
threshold := perf.bound_at("REF-ST", 95, 10.0).
runs := [100, 100, 100].
```

#### AC-PERF-015.2 — Canonical flatten of a 4096 × 4096 layer
- **Criterion:** The canonical flatten of `WL-LRG` at zoom 1 takes at most 100 ms at p95 on `REF-ST`, over n = 30 runs. Verdict: the median of three run sets, each the p95 over n = 30 runs (measurement.md §2.1, ADR-1080) (90 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-009)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LRG".
hardware := "REF-ST".
percentile := 95.
threshold := perf.bound_at("REF-ST", 95, 100.0).
runs := [30, 30, 30].
expect := [zoom == 1].
```

#### AC-PERF-015.3 — Whole-canvas fill
- **Criterion:** `cmd:draw.fill` covering the whole of `WL-LRG` commits (transition and effect preparation) in at most 200 ms at p95 on `HW-A`, over n = 30 commits. `WL-LRG` has 4096 × 4096 = 16 777 216 cells, which is `FILL_INLINE_CELLS_MAX` (budgets.md §2), the largest fill committed inline, so this criterion verifies the admitted inline maximum. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-009)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LRG".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 200.0).
runs := 30.
expect := [fill_covers == whole_canvas(), fill_cells == limit.fill_inline_cells_max].
```

#### AC-PERF-015.4 — Export composite of a 200-frame timeline
- **Criterion:** Compositing all 200 frames of `WL-SPR-A` to canonical frames takes at most 4000 ms at p95 on `HW-A` with the job pool (frames are independent jobs). One run is one composite of the 200 frames. Verdict: the median of three run sets, each the p95 over n = 10 runs, which is the maximum of the 10 (30 in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-009)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 4000.0).
runs := [10, 10, 10].
expect := [frames_composited == 200, composite_executor == JobPool()].
```

## 5. Large timelines (REQ-PERF-016)

### REQ-PERF-016 — Timeline navigation and editing on 200 frames are immediate
- **Statement:** Frame navigation and frame-structure commands on the 200-frame, 64-layer timeline of `WL-SPR-A` are bounded, and playback keeps the 60 Hz budget.
- **Priority:** must

#### AC-PERF-016.1 — Seek
- **Criterion:** `cmd:frame.seek` to frame `draw_u64(s, k) mod 200` of `WL-SPR-A` for seek `k`, with `s = PERF_WORKLOAD_ROOT.derive("perf.seek")`, followed by the viewport update takes at most 5 ms at p95 on `HW-A`, over n = 500 seeks. Verdict: the median of three run sets, each the p95 over n = 500 seeks (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-010)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 5.0).
runs := [500, 500, 500].
expect := [seek_targets == array.tabulate(500, K => draw_u64(seed.derive("PERF_WORKLOAD_ROOT", "perf.seek"), K) rem 200), viewport_updated == true].
```

#### AC-PERF-016.2 — Playback at 60 Hz
- **Criterion:** Playback of `WL-SPR-A` at speed 1000 permille for 600 frames presents frames whose interval has p95 at most 16.7 ms on `HW-A`, and at most 3 of the 600 frames miss their scheduled presentation (0.5 %). A frame misses its scheduled presentation when its `present` call starts more than one frame interval (16.7 ms at 60 Hz) after the start of the refresh slot assigned to it; the slots start at the first measured frame. Tolerance: 0 % above either bound.
- **Verification:** perf-regression (TEST-PERF-010)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 16.7).
runs := 600.
expect := [playback_speed == 1000, missed_frames =< 3].
```

#### AC-PERF-016.3 — Insert a frame
- **Criterion:** `cmd:frame.create` at index 100 (the middle, frame count / 2) of `WL-SPR-A` takes at most 10 ms at p95 on `HW-A` (transition and effect preparation), over n = 200 inserts into fresh copies. Verdict: the median of three run sets, each the p95 over n = 200 inserts (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-010)
- **Class:** approximate
```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := "HW-A".
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 10.0)].
runs := [200, 200, 200].
expect := [command == "cmd:frame.create", insert_index == 100, inserts_into_fresh_copies == 200].
```

#### AC-PERF-016.4 — Set the duration of every frame
- **Criterion:** One `cmd:txn.apply` setting `cmd:frame.set_duration` on all 200 frames takes at most 20 ms at p95 on `HW-A`, measured through the headless host with no viewport (AC-PERF-014.5(c)). One run is one application on a fresh copy of `WL-SPR-A`. Verdict: the median of three run sets, each the p95 over n = 100 runs (300 in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-010)
- **Class:** approximate
- **Note:** Playback advances the playhead by `Command::App(AppCommand::Tick { now })` values that the timer effect supplies (contracts §8, rulings R2.5). The playhead is session state; the frame shown is a function of the playhead and the document only, never of the tick's wall-clock value. The timing of the presentation is measured here, and no output depends on it.

```test
kind := perf_regression.
workload := "WL-SPR-A".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 20.0).
runs := [100, 100, 100].
expect := [transaction_sub_commands == 200, host == Headless(), fresh_copy_per_run == true].
```

## 6. Batch operations over MCP (REQ-PERF-028)

### REQ-PERF-028 — MCP batch throughput is bounded
- **Statement:** A transaction of the largest permitted size and the transport of its payload complete within the bounds below on the native host, with no GPU work in the measured path.
- **Priority:** must

#### AC-PERF-028.1 — Transaction of 4096 sub-commands
- **Criterion:** `WL-MCP` applied as one `cmd:txn.apply` through the headless host (no viewport) takes at most 2000 ms at p95 on `HW-A`. One run is one application on a fresh copy of `WL-SPR-A`. Verdict: the median of three run sets, each the p95 over n = 10 runs, which is the maximum of the 10 (30 in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-011)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-MCP".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 2000.0).
runs := [10, 10, 10].
expect := [host == Headless(), fresh_copy_per_run == true].
```

#### AC-PERF-028.2 — Payload decode
- **Criterion:** Decoding and validating the canonical JSON envelope of `WL-MCP` (at most `MAX_COMMAND_PAYLOAD_BYTES`) takes at most 100 ms at p95 on `HW-A`, over n = 50 decodes. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-011)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-MCP".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 100.0).
runs := 50.
expect := [payload_bytes =< "MAX_COMMAND_PAYLOAD_BYTES"].
```

#### AC-PERF-028.3 — Query round trip
- **Criterion:** A `qry:app.status` request over the native localhost MCP transport, measured from request send to response receipt by the client, takes at most 5 ms at p95 on `HW-A`, over n = 1000 requests. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-011)
- **Class:** approximate
```test
kind := perf_regression.
workload := "WL-EMPTY".
hardware := "HW-A".
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 5.0)].
runs := 1000.
expect := [request == "qry:app.status", transport == "native_localhost_mcp"].
```

## 7. Browser execution (REQ-PERF-026)

### REQ-PERF-026 — The browser build is bounded in transfer size, worker count and main-thread stalls
- **Statement:** The browser build keeps its download, worker pool and main-thread work within the bounds below.
- **Priority:** must

#### AC-PERF-026.1 — Module transfer size
- **Criterion:** The code bundle of the release browser build (the wasm module and the bootstrap code files, excluding fonts), after gzip compression at level 9, is within `limit.browser_bundle_gzip_max_bytes` of `platforms/build-packaging.md` section 11 (owner PLAT, ADR-1642). Exact byte count of the served bundle.
- **Verification:** perf-regression (TEST-PERF-012)
- **Class:** exact
```test
kind := counted.
workload := "WL-BUNDLE".
unit := "gzip_byte".
threshold := at_most(limit.browser_bundle_gzip_max_bytes).
```

#### AC-PERF-026.2 — Worker pool size
- **Criterion:** The number of job workers created on a browser with `hardwareConcurrency = h` is `clamp(h - 1, 1, 4)` as `platforms/browser-host.md` section 7.1 states (owner of the formula, ADR-1642), for h in 1 to 32. Zero mismatches over the 32 values.
- **Verification:** unit (TEST-PERF-012)
- **Class:** exact

```formal
statement := all(H, perf.concurrency_value,
        holds(perf.worker_count(H) == min(max(H - 1, 1), 4))).
evidence := exhaustive.
```

#### AC-PERF-026.3 — No main-thread stall during a brush session
- **Criterion:** During the 1000-dab session on `WL-SPR-A` in `HW-C-GPU`, the count of frames whose main-thread update, measured between consecutive frame-boundary timestamps from `performance.now` (100 µs resolution), exceeds 50.0 ms is zero, over every frame presented during the session. The frame count of the session is recorded in the run record.
- **Verification:** perf-regression (TEST-PERF-012)
- **Class:** exact

```test
kind := perf_regression.
workload := "WL-DAB-SPR".
hardware := "HW-C-GPU".
percentile := 100.
threshold := perf.bound_at("HW-A", 100, 50.0).
runs := 1000.
expect := [main_thread_update_resolution_us == 100, frames_over_threshold == 0, frame_count_recorded == true].
```

## 8. Traceability notes

- The brush bounds in REQ-PERF-011 are the bounds of the stage model of `input-to-photon.md`. A change to a stage bound changes the end-to-end bound only through that file; the end-to-end figure is not an independent number.
- REQ-PERF-014 and REQ-PERF-011 share the frame clock of `measurement.md` §3, so their results are comparable.
- The browser bounds in REQ-PERF-010 and REQ-PERF-026 are verified on the browser classes only; native bounds never apply to the browser by default.
