# Budgets: generation, simulation, scale and compilation

Owner: PERF. Subsystem index: [index.md](index.md). Other budget files: [budgets-interactive.md](budgets-interactive.md),
[budgets.md](budgets.md), [memory.md](memory.md). Measurement rules: [measurement.md](measurement.md).

Symbols follow [budgets-interactive.md](budgets-interactive.md). `WL-*` are the workloads of
[workloads.md](workloads.md). A "job wall time" is the time from `Effect::Job` submission to the
`EffectResult` that delivers its output, measured at the boundary, with the job pool at its default size.

## 1. Generator evaluation (REQ-PERF-017)

### REQ-PERF-017 — Generator graphs evaluate, parse and edit within bounds
- **Statement:** Full evaluation of a generator graph runs as a job within a bound; source parsing and graph edits run inline within bounds that keep `transition` interactive (contracts §4).
- **Priority:** must

#### AC-PERF-017.1 — Full evaluation of WL-GEN
- **Criterion:** The job wall time of a cold full evaluation of `WL-GEN` (1000 nodes) is at most 2000 ms at p95 on `HW-A` and at most 4000 ms at p95 on `HW-B`, with the derived store empty. One run is one cold evaluation. Verdict: the median of three run sets, each the p95 over n = 20 cold runs (60 in total, measurement.md §2.1); this verdict value, on `HW-A`, is the one AC-PERF-018.2 uses (the `HW-B` bound of this criterion does not enter AC-PERF-018.2). A run whose evaluation returns a `GenError`, or whose manifest records `error_free = false` (`workloads.md` WL-GEN), is refused and yields no value. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-013)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-GEN".
hardware := ["HW-A", "HW-B"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 2000.0), perf.bound_at("HW-B", 95, 4000.0)].
runs := [20, 20, 20].
expect := [derived_store == empty(), cold_evaluation == true, gen_error_runs_refused == true, error_free_false_runs_refused == true].
```

#### AC-PERF-017.2 — Inline parse and validate
- **Criterion:** Parsing and validating the canonical text of `WL-GEN` (1000 nodes) inside one transition takes at most 50 ms at p95 on `HW-A`, the bound of the synthesis parse budget (`synthesis/_interfaces.md`, TEST-SYN-006 adopted here). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-013)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-GEN".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 50.0).
runs := 1000.
expect := [inside_one_transition == true, node_count == 1000].
```

#### AC-PERF-017.3 — Inline single-parameter edit
- **Criterion:** One `cmd:generator.instance_set_params` changing one leaf parameter of `WL-GEN` takes at most 10 ms at p95 on `HW-A` inside the transition, excluding the evaluation job of REQ-PERF-018. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-013)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-GEN".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 10.0).
expect := [changed_leaf_parameters == 1, inside_transition == true, evaluation_job_excluded == true].
```

## 2. Incremental regeneration (REQ-PERF-018)

### REQ-PERF-018 — Regeneration after an edit recomputes only what the edit affects, and does so quickly
- **Statement:** After one edit, the recomputed set is the downstream closure of the edit, and the time is a small fraction of a cold evaluation.
- **Priority:** must

#### AC-PERF-018.1 — Recomputed set equals the downstream closure
- **Criterion:** For `WL-GEN-EDIT`, the set of recomputed node keys equals the downstream closure of node `(0, 0)` in the graph of `WL-GEN-EDIT` (computed independently by a reference traversal), with zero differences; no node outside the closure is recomputed.
- **Verification:** property (TEST-PERF-029)
- **Class:** exact

```formal
statement := holds(perf.recomputed_node_keys("WL-GEN-EDIT") == perf.downstream_closure("WL-GEN-EDIT", (0, 0))).
evidence := concrete.
```

#### AC-PERF-018.2 — Time of the leaf edit
- **Criterion:** The job wall time of the evaluation after `WL-GEN-EDIT` is at most 10 % of the verdict value of AC-PERF-017.1 on `HW-A` (the median over its three `HW-A` run sets of the p95 of each run set, measurement.md §2.1; the three run sets are those recorded for AC-PERF-017.1 in the run log of the same stack verification, never a value from an earlier stack), and at most 200 ms at p95 on `HW-A`. One run set is n = 20 evaluations, each on a fresh copy of the `WL-GEN` state whose derived store holds the cold evaluation of `WL-GEN`, and the verdict is the median of three such run sets. Tolerance: 0 % above either bound.
- **Verification:** perf-regression (TEST-PERF-014)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-GEN-EDIT".
hardware := "HW-A".
percentile := 95.
threshold := [perf.share_of(bound(cold_evaluation, "AC-PERF-017.1"), 0.1), perf.bound_at("HW-A", 95, 200.0)].
runs := [20, 20, 20].
expect := [derived_store_holds == cold_evaluation_of("WL-GEN"), fresh_copy_per_evaluation == true].
```

#### AC-PERF-018.3 — Scatter rule edit on the forest
- **Criterion:** After changing one parameter of one scatter rule of `WL-FOR-M`, regenerating the affected tiles (the `RegenPlan` of ENV) takes at most 300 ms at p95 on `HW-A`, over n = 20 edits, each applied to a fresh copy at the same state. Verdict: the median of three run sets, each the p95 over n = 20 edits, each on a fresh copy (measurement.md §2.1, ADR-1080) (60 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-014)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 300.0).
runs := [20, 20, 20].
expect := [edits_on_fresh_copy == true, regenerated_tiles == regen_plan_of_edit()].
```

#### AC-PERF-018.4 — Cold scatter of the forest
- **Criterion:** A cold full scatter of `WL-FOR-M` (all tiles, empty derived store) takes at most 5000 ms at p95 on `HW-A`, with tile jobs running in parallel as allowed by REQ-PERF-047. One run is one cold scatter. Verdict: the median of three run sets, each the p95 over n = 10 runs, which is the maximum of the 10 (30 in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-014)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 5000.0).
runs := [10, 10, 10].
expect := [scatter_cold == true, all_tiles == true, tile_jobs_parallel == true].
```

## 3. Physics simulation (REQ-PERF-019)

PHY owns the physics model and its budgets (`physics/performance.md` §4). PERF measures them with the
workloads `WL-PHY-A` and `WL-PHY-B` and adopts them without change. The single-thread measurements use
`REF-ST`.

### REQ-PERF-019 — Physics step budgets of PHY are measured and met
- **Statement:** The PHY budgets for Scene A and Scene B are met on the classes and with the measurement rules of this subsystem.
- **Priority:** must

#### AC-PERF-019.1 — Scene A step and build
- **Criterion:** One simulation step of `WL-PHY-A` at the default configuration takes at most 1.5 ms at p95 on `REF-ST`, and its build takes at most 50 ms at p95 on `REF-ST`, over n = 200 steps and n = 20 builds. Verdict: for each bound, the median of three run sets, each the p95 over its n values (n = 200 steps, n = 20 builds; 600 steps and 60 builds in total) (measurement.md §2.1, ADR-1080). The build is a whole-run quantity; the step is an event benchmark. Tolerance: 0 % above either bound.
- **Verification:** perf-regression (TEST-PERF-015)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-PHY-A".
hardware := "REF-ST".
percentile := 95.
threshold := [perf.bound_at("REF-ST", 95, 1.5), perf.bound_at("REF-ST", 95, 50.0)].
runs := [[200, 200, 200], [20, 20, 20]].
expect := [step_runs_per_set == 200, build_runs_per_set == 20, default_configuration == true].
```

#### AC-PERF-019.2 — Inline steps of Scene A
- **Criterion:** A command advancing `WL-PHY-A` by `INLINE_STEP_LIMIT` (5) steps inline, which is the inline case of `physics/performance.md` section 4 (5 × 1.5 ms = 7.5 ms), takes at most 8 ms at p95 on `HW-A`, over n = 200 commands. Verdict: the median of three run sets, each the p95 over n = 200 commands (measurement.md §2.1). Tolerance: 0 % above the bound. A command of more than `INLINE_STEP_LIMIT` steps is not inline and runs as a job (`physics/performance.md` section 4).
- **Verification:** perf-regression (TEST-PERF-015)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-PHY-A".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 8.0).
runs := 200.
expect := [inline_steps == "INLINE_STEP_LIMIT", steps_over_limit_run_as_job == true].
```

#### AC-PERF-019.3 — Scene B step as a job
- **Criterion:** One simulation step of `WL-PHY-B` run as a job takes at most 60 ms at p95 on `HW-A` (job wall time per step), over n = 50 steps. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-015)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-PHY-B".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 60.0).
runs := 50.
expect := [run_as_job == true].
```

## 4. Large forests (REQ-PERF-020)

### REQ-PERF-020 — Picking and visibility queries on large forests are bounded
- **Statement:** Picking an object and computing the visible set in the forest workloads are bounded, and both return the brute-force answer (REQ-PERF-041).
- **Priority:** must

#### AC-PERF-020.1 — Ray pick in the large forest
- **Criterion:** A ray pick against `WL-FOR-L` (90 000 objects) takes at most 1 ms at p95 on `HW-A`, over n = 1000 rays from the seeded stream `"wl-for-l/pick"`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-016)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-L".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 1.0).
runs := 1000.
expect := [ray_stream == "wl-for-l/pick", objects == 90000].
```

#### AC-PERF-020.2 — Visible set for a view
- **Criterion:** The visible set (LOD-selected, culled) for the `WL-VIEW` camera of `WL-FOR-L` is computed in at most 2 ms at p95 on `HW-A`, over n = 600 frames. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-016)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-L".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 2.0).
runs := 600.
expect := [view == "WL-VIEW", visible_set_lod_selected_and_culled == true].
```

#### AC-PERF-020.3 — Canonical render of the forest view
- **Criterion:** The canonical render of `WL-CAN-VIEW` (job wall time) takes at most 30 000 ms at p95 on `HW-A` and at most 60 000 ms at p95 on `HW-B`, over n = 5 runs. Verdict: the median of three run sets, each the p95 over n = 5 runs (measurement.md §2.1, ADR-1080), which is the maximum of the 5 values (15 runs in total); the bound is checked per class. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-016)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-CAN-VIEW".
hardware := ["HW-A", "HW-B"].
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 30000.0), perf.bound_at("HW-B", 95, 60000.0)].
runs := [5, 5, 5].
expect := [job_kind == CanonicalRender()].
```

## 5. Asset libraries (REQ-PERF-021)

### REQ-PERF-021 — Asset libraries open, search and recompile within bounds
- **Statement:** A library of `WL-LIB` (1000 assets) opens, answers listing queries and recompiles from its caches within the bounds below.
- **Priority:** must

#### AC-PERF-021.1 — Library index open
- **Criterion:** Opening the document that holds `WL-LIB` and building its asset index takes at most 500 ms at p95 on `HW-A`, over n = 20 opens. Verdict: the median of three run sets, each the p95 over n = 20 opens (measurement.md §2.1, ADR-1080) (60 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-017)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LIB".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 500.0).
runs := [20, 20, 20].
expect := [index_built == true].
```

#### AC-PERF-021.2 — Listing and search
- **Criterion:** `qry:asset.list` (DATA, `data-model/operations.md`) over the document holding `WL-LIB`, with `(project, document)` as parameters and the 1000 `AssetSummary` rows as result in ascending id order, takes at most 100 ms at p95 on `HW-A`, over n = 200 queries. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-017)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LIB".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 100.0).
runs := 200.
expect := [query == "qry:asset.list", result_rows == 1000, row_order == ascending_id()].
```

## 6. Scene editing (REQ-PERF-022)

### REQ-PERF-022 — Scene edits are interactive; validation and composition keep their adopted bounds
- **Statement:** Single scene edits on the forest workloads are bounded inside the transition, and the data-model and edit composition bounds requested by DATA and EDIT are met.
- **Priority:** must

#### AC-PERF-022.1 — Move one object
- **Criterion:** `cmd:scene.object_update` moving one object of `WL-FOR-M` takes at most 5 ms at p95 on `HW-A` inside the transition, over n = 500 moves. Verdict: the median of three run sets, each the p95 over n = 500 moves (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-018)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 5.0).
runs := [500, 500, 500].
expect := [command == "cmd:scene.object_update", inside_transition == true].
```

#### AC-PERF-022.2 — Add one object
- **Criterion:** `cmd:scene.object_add` on `WL-FOR-M` takes at most 5 ms at p95 on `HW-A` inside the transition, over n = 500 adds. Verdict: the median of three run sets, each the p95 over n = 500 adds (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-018)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 5.0).
runs := [500, 500, 500].
expect := [command == "cmd:scene.object_add", inside_transition == true].
```

#### AC-PERF-022.3 — Transaction of 100 object updates
- **Criterion:** One `cmd:txn.apply` of 100 `cmd:scene.object_update` commands on `WL-FOR-M` takes at most 50 ms at p95 on `HW-A`, over n = 100 runs. Verdict: the median of three run sets, each the p95 over n = 100 runs (measurement.md §2.1, ADR-1080) (300 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-018)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 50.0).
runs := [100, 100, 100].
expect := [sub_commands == 100, sub_command == "cmd:scene.object_update"].
```

#### AC-PERF-022.4 — Validation of a 65 536-node asset (DATA request)
- **Criterion:** `validate.asset` of `WL-ASSET-MAX` takes at most 200 ms at p95 on `HW-A`, and the world-transform traversal of the same asset takes at most 50 ms at p95 on `HW-A`. One run is one validation, or one traversal, of the asset. Verdict for each bound: the median of three run sets, each the p95 over n = 30 runs (90 runs in total, measurement.md §2.1, ADR-1080). Tolerance: 0 % above either bound.
- **Verification:** perf-regression (TEST-PERF-018)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-ASSET-MAX".
hardware := "HW-A".
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 200.0), perf.bound_at("HW-A", 95, 50.0)].
runs := [30, 30, 30].
expect := [operations == [validate_asset(), world_transform_traversal()], nodes == 65536].
```

#### AC-PERF-022.5 — Effective tree composition (EDIT request)
- **Criterion:** Composing the effective tree of `WL-ASSET-MAX` with 1000 override entries takes at most 50 ms at p95 on `HW-A`. One run is one composition. Verdict: the median of three run sets, each the p95 over n = 30 runs (90 runs in total, measurement.md §2.1, ADR-1080). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-018)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-ASSET-MAX".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 50.0).
runs := [30, 30, 30].
expect := [override_entries == 1000, operation == effective_tree_composition()].
```

## 7. Asset compilation (REQ-PERF-029)

### REQ-PERF-029 — Asset compilation is bounded cold and warm
- **Statement:** Compilation of one asset and of a library runs as `JobKind::Compile` jobs; cold and warm timings are bounded, and a warm compile of unchanged inputs performs no job steps.
- **Priority:** must

#### AC-PERF-029.1 — One asset, cold
- **Criterion:** Compiling asset `#0` of `WL-LIB` with the default export profile, cold, takes at most 500 ms at p95 on `HW-A` (job wall time), over n = 20 runs. Verdict: the median of three run sets, each the p95 over n = 20 runs (measurement.md §2.1, ADR-1080) (60 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-019)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LIB".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 500.0).
runs := [20, 20, 20].
expect := [compiled_asset == asset(0), export_profile == default_export_profile(), cold == true, job_kind == Compile()].
```

#### AC-PERF-029.2 — Whole library, cold
- **Criterion:** Compiling all 1000 assets of `WL-LIB` cold takes at most 60 000 ms at p95 on `HW-A` (assets are independent jobs). One run is one cold compile of the library. Verdict: the median of three run sets, each the p95 over n = 5 runs, which is the maximum of the 5 (15 in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-019)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LIB".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 60000.0).
runs := [5, 5, 5].
expect := [assets_compiled == 1000, cold == true, assets_independent_jobs == true].
```

#### AC-PERF-029.3 — Whole library, warm, time
- **Criterion:** Recompiling `WL-LIB` with no input changed takes at most 1000 ms at p95 on `HW-A`, over n = 20 runs. Verdict: the median of three run sets, each the p95 over n = 20 runs (measurement.md §2.1, ADR-1080) (60 runs in total). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-019)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-LIB".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 1000.0).
runs := [20, 20, 20].
expect := [changed_inputs == 0].
```

#### AC-PERF-029.4 — Whole library, warm, zero job steps
- **Criterion:** Recompiling `WL-LIB` with no input changed performs zero job steps, counted by the job pool, in 20 of 20 runs.
- **Verification:** perf-regression (TEST-PERF-019)
- **Class:** exact

```test
kind := counted.
workload := "WL-LIB".
unit := "job_step".
threshold := exact(0).
given := [recompile(inputs_changed(0)), counted_by("job_pool")].
runs := 20.
expect := [runs_with_zero_job_steps == 20].
```

## 8. Notes on the scale bounds

- A bound in this file is measured on the class and workload of its criterion. A budget for a workload not listed here is not implied by these; the workload must be added to [workloads.md](workloads.md) first, with a new id.
- The forest bounds assume the scatter rule set of `WL-FOR-*`; a different rule set is a different workload.
- The cold bounds assume an empty derived store (`DERIVED_BUDGET_*` of [budgets.md](budgets.md) §2) so that no earlier result is reused.

## 9. Environment operations (REQ-PERF-053)

These criteria measure the ENV quantities that `environments/performance.md` §3 lists without a PERF criterion
(DEF-ENV-R2-612). They use the forest workloads of `workloads.md` §3 and the hardware class `HW-A` of
[hardware.md](hardware.md). The bounds are set by ADR-1072; the transition-time rule of AC-PERF-022.1 applies to
each of them.

### REQ-PERF-053 — Environment edits and queries on the forest are bounded on HW-A

- **Statement:** The scene-level operations of ENV that change or read the forest of `WL-FOR-M` complete within their bounds on `HW-A`, and the terrain and biome queries are bounded per call.
- **Priority:** must

#### AC-PERF-053.1 — Scatter member override and tile bake

- **Criterion:** `cmd:scatter.override_set` of one member of `WL-FOR-M` takes at most 5 ms at p95 inside the transition on `HW-A`, over n = 500 edits of distinct members. `cmd:scatter.bake_tile` of the tile of `WL-FOR-M` with the largest accepted member count (the manifest records the count) takes at most 50 ms at p95 inside the transition, over n = 100 bakes of that tile after an undo of each. Verdict for each bound: the median of three run sets, each the p95 over its n (500 edits; 100 bakes) (measurement.md §2.1). Tolerance: 0 % above either bound.
- **Verification:** perf-regression (TEST-PERF-045)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := [perf.bound_at("HW-A", 95, 5.0), perf.bound_at("HW-A", 95, 50.0)].
runs := [[500, 500, 500], [100, 100, 100]].
expect := [override_members_distinct == true, bake_tile == largest_accepted_member_count_tile(), bake_after_undo == true, bake_inside_transition == true].
```

#### AC-PERF-053.2 — Terrain sculpt of a 64 × 64 rectangle

- **Criterion:** `cmd:terrain.set_heights` on the 256 m terrain of `WL-FOR-M` (512 × 512 samples), writing a 64 × 64 rectangle at n = 100 positions chosen by `draw_u64` of `PERF_WORKLOAD_ROOT.derive("wl-for-m/sculpt/{k}")`, including the recomputation of every accepted set of scatter tiles that the rectangle touches, takes at most 50 ms at p95 inside the transition on `HW-A`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-045)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 50.0).
runs := 100.
expect := [terrain_samples == [512, 512], terrain_extent_m == 256, rectangle == [64, 64], positions_stream == "PERF_WORKLOAD_ROOT.derive(wl-for-m/sculpt/{k})", positions == 100, inside_transition == true].
```

#### AC-PERF-053.3 — Layer plan of a view

- **Criterion:** `qry:scene.layer_plan` of `WL-FOR-M` with a `view` of `WL-VIEW` takes at most 5 ms at p95 on `HW-A`, over n = 500 calls with every needed tile ready. Verdict: the median of three run sets, each the p95 over n = 500 calls (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-045)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 5.0).
runs := [500, 500, 500].
expect := [query == "qry:scene.layer_plan", view == "WL-VIEW", needed_tiles_ready == true].
```

#### AC-PERF-053.4 — Terrain sample and biome evaluation

- **Criterion:** `qry:terrain.sample` and `qry:biome.evaluate` on the terrain of `WL-FOR-M`, each called at 10 000 points drawn by `draw_u64` of `PERF_WORKLOAD_ROOT.derive("wl-for-m/query/{k}")` mapped to the terrain extent, take at most 0.1 ms at p95 per call on `HW-A`. Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-045)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-FOR-M".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 0.1).
runs := 10000.
expect := [queries == ["qry:terrain.sample", "qry:biome.evaluate"], points_per_query == 10000, per_call == true].
```
