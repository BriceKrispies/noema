# Techniques: memoization, invalidation and bounded jobs

Owner: PERF. Subsystem index: [index.md](index.md). Framework and store: ARCH
([incremental-computation.md](../architecture/incremental-computation.md), [effects-jobs.md](../architecture/effects-jobs.md)).
Decision: [ADR-1054](../decisions/ADR-1054.md) for the work units and [ADR-1055](../decisions/ADR-1055.md) for the byte budgets.

ARCH defines the store, the key rule and the job protocol. This file fixes how the owners use them
for speed: what is memoized, at which granularity, how dependencies are invalidated without a dependency
graph, how a job's work is bounded in counted units, and the rule that caching never changes a result.

## 1. Keys and what is memoized

Every memoized value is keyed by the `ContentHash` of the canonical encoding of its request (ARCH
incremental-computation.md §1.1). Invalidation is therefore never explicit: a changed input has a
different key and misses. PERF fixes the granularity of the requests the owners submit.

| `DerivedKind` (ARCH) | Request granularity | Owner |
|---|---|---|
| `Render` (canonical flatten of a tile) | One raster tile of 64 × 64 pixels at zoom 1, keyed by `FlattenedTileKey` (§2), flattened by the RAS `flatten` of `raster/compositing.md` section 7 over the tile rectangle | RAS, consumed by PXL and REN |
| `Render` (canonical render of a view) | One stripe of 64 raster rows of the view (the stripe rule of [techniques-structural.md](techniques-structural.md) §3), which is one 64-row band of `rendering/rasterization.md` section 7 and one step boundary of the job (`rendering/pipeline.md` section 1) | REN |
| `Generator` | One generator instance evaluation, and one sub-request per structurally independent subgraph where SYN splits it | SYN |
| `Simulation` | One recorded run, keyed by its configuration hash and its input state hash | PHY |
| `Export` | One compiled asset, keyed by its asset content hash and export profile | EXP |
| `JobOutput(kind)` | Any other job output keyed by `cache_key` (ARCH `effects-jobs.md` §3.1) | owner of the kind |

### type:FlattenedTileKey

- **Owner:** PERF

```rust
pub struct FlattenedTileKey {
    pub inputs: ContentHash,      // canonical encoding of the cels, layers, blend and opacity that contribute to the tile
    pub tile: TileCoord,          // RAS: tile coordinate of the 64 x 64 raster tile
    pub zoom: u32,                // always 1 for canonical output (ADR-0414); a field so that the key kind is explicit
}
```

`inputs` is the hash of the contributing data only: a cel that does not overlap the tile does not change the
key. Painting one dab that touches four tiles therefore invalidates four keys and no others, which is the
property that keeps the brush path of [input-to-photon.md](input-to-photon.md) bounded.

### REQ-PERF-043 — Memoized results are independent of cache contents
- **Statement:** A request produces the same bytes whether its value is computed or read from the store, and whether or not any other entry is present or evicted.
- **Priority:** must

#### AC-PERF-043.1 — Hit equals miss
- **Criterion:** For 1000 random requests of each `DerivedKind` (flattened tiles, stripes, generator instances), the bytes from a store hit equal the bytes of a fresh computation with an empty store, with zero differences.
- **Verification:** property (TEST-PERF-028)
- **Class:** exact

```formal
statement := all(R, perf.flattened_tile_request,
        holds(perf.store_hit_bytes(R) == perf.fresh_computation_bytes(R)))
    & all(R, perf.stripe_request,
        holds(perf.store_hit_bytes(R) == perf.fresh_computation_bytes(R)))
    & all(R, perf.generator_instance_request,
        holds(perf.store_hit_bytes(R) == perf.fresh_computation_bytes(R))).
evidence := [sampled(gen.FlattenedTileRequest, 1000), sampled(gen.StripeRequest, 1000), sampled(gen.GeneratorInstanceRequest, 1000)].
```

#### AC-PERF-043.2 — Eviction changes only time
- **Criterion:** Evaluating `WL-GEN` and the forest scatter with a derived budget of 1 MiB (forcing eviction at every step) produces results equal to the results with `DERIVED_BUDGET_NATIVE`, with zero differences; the number of recomputed requests is larger, and nothing else changes.
- **Verification:** property (TEST-PERF-028)
- **Class:** exact

```formal
statement := all(W, perf.eviction_workload,
        holds(perf.result_under_budget(W, 1048576) == perf.result_under_budget(W, limit.derived_budget_native)
              and perf.recomputed_requests(W, 1048576) > perf.recomputed_requests(W, limit.derived_budget_native)
              and perf.observables_except_recompute_count(W, 1048576) == perf.observables_except_recompute_count(W, limit.derived_budget_native))).
evidence := exhaustive.
```

#### AC-PERF-043.3 — Keys ignore unrelated edits
- **Criterion:** After an edit to a cel that does not overlap tile `T`, the `FlattenedTileKey` of `T` is unchanged, for 1000 random edits. Zero changes.
- **Verification:** property (TEST-PERF-028)
- **Class:** exact

```formal
statement := all(C, perf.tile_edit_case,
        (holds((\+ perf.cel_overlaps_tile(C))) => holds(perf.flattened_key(perf.after_edit(C), perf.tile_of(C)) == perf.flattened_key(perf.before_edit(C), perf.tile_of(C))))).
evidence := sampled(gen.TileEditCase, 1000).
```

## 2. Invalidation by key, and the exact downstream closure

Dependencies are not stored. An owner that needs partial recomputation reports the set of requests whose
keys changed as a pure function of the old and new state (ENV's `regen_plan`, for example). The set must be
exact: it contains every request whose key changed and no request whose key did not change.

### REQ-PERF-044 — Recomputation is exactly the downstream closure of the change
- **Statement:** The set of requests recomputed after an edit equals the downstream closure of the edited inputs in the dependency structure of the owner, and no request outside that closure is recomputed.
- **Priority:** must

#### AC-PERF-044.1 — Generator closure
- **Criterion:** For 500 random single-node edits of `WL-GEN` (the edited node and its descendant set in the graph), the recomputed node set equals the descendant closure computed by a reference traversal, with zero differences.
- **Verification:** property (TEST-PERF-029)
- **Class:** exact

```formal
statement := all(E, perf.generator_node_edit,
        holds(perf.recomputed_node_keys(E) == perf.downstream_closure(E, node(E)))).
evidence := sampled(gen.GeneratorNodeEdit, 500).
```

#### AC-PERF-044.2 — Scatter closure
- **Criterion:** For 200 random scatter-rule edits on `WL-FOR-M`, the `RegenPlan` equals the set of tiles whose key changed, computed by comparing keys of the old and new state, with zero differences.
- **Verification:** property (TEST-PERF-029)
- **Class:** exact

```formal
statement := all(E, perf.scatter_rule_edit,
        holds(perf.regen_plan(E) == perf.changed_key_tiles(E))).
evidence := sampled(gen.ScatterRuleEdit, 200).
```

## 3. Dependency structure

The owners declare the dependency structure only as data the closure needs:

- A generator graph is a DAG of `GenNode` values with structural keys (ADR-0251). Its descendant closure is computed from the edges of the stored graph.
- A scatter neighbourhood is the set of tiles whose accepted sets a final set reads (ENV `scatter.md` §4.6).
- A raster tile's inputs are the cels and layers that overlap it (`FlattenedTileKey.inputs`).

No owner keeps a dependency graph in `DerivedStore`; ARCH's store holds values only (ARCH incremental-computation.md §5).

## 4. Bounded job steps

Every `JobDef` reports its work in counted units. The unit is defined per kind, and each `step` call
reports at most `JOB_STEP_BUDGET_UNITS` units (`budgets.md` §2). The governing list is the closed
`JobKind` enumeration of `architecture/effects-jobs.md` §3.2 (<!--n:variants:JobKind-->20 variants: the fourteen of ADR-0142 and the six of ADR-1510). Units
of the kinds of ADR-1054 and ADR-1068 are fixed there; the units of the other kinds are fixed by ADR-1070, and the units of `Geometry` by ADR-1082 and ADR-1085.
Pure work whose bound is a named constant is not a job at all and may run inside `transition`
(contracts §14, ADR-0471, ADR-1063).

| `JobKind` (ARCH) | One work unit is | Counted by | Reference input (`workloads.md`) |
|---|---|---|---|
| `GeneratorEval` | One fuel unit, charged by SYN under its operation class (ADR-0254) | SYN's fuel counter | `WL-GEN` |
| `CanonicalRender` | One pixel-layer composite operation, or one fragment-list entry written (REN) | REN's composite counter | `WL-CAN-VIEW`, `WL-CAN-256` |
| `SimRun` (modes `Step`, `Replay`, `Bake`) | One particle update, or one constraint projection, per PHY's cost model (`physics/performance.md` §1) | PHY's step counter | `WL-PHY-B` |
| `Compile` | One encoded byte written | EXP's writer | `WL-LIB`, `WL-ASSET-MAX` |
| `Validate` | One node or one component visited | DATA's visitor | `WL-ASSET-MAX` |
| `ScatterTile` (ADR-1068) | One scatter candidate evaluated (ENV `scatter.md` §4.2) | ENV's candidate counter | `WL-FOR-M`, `WL-FOR-L` |
| `TerrainBuild` (ADR-1068) | One terrain sample written | ENV's sample writer | terrain build of `WL-FOR-M` |
| `RigAutoWeights` (ADR-1070) | One vertex and bone pair whose geodesic falloff weight is evaluated | RIG's weight counter | `WL-RIG-AUTO` (262 144 vertices, `RIG_AUTO_WEIGHT_MAX_VERTICES`) |
| `RevisionRenderDiff` (ADR-1070) | One pixel of the two canonical renders compared | PER's diff counter | `WL-CAN-VIEW` (the pair of renders of its view) |
| `AnimBake` (ADR-1070) | One key sample evaluated at one bake time of one channel | ANI's bake counter | `WL-ANI-BAKE` (Case A: 1 024 channels of 8 192 samples with reduction; Case B: 16 channels of 65 536 samples without reduction) |
| `CurveSimplify` (ADR-1070) | One key point examined by the reduction | ANI's reduction counter | `WL-ANI-CURVE` (8 192 keys) |
| `PixelDiffCount` (ADR-1070) | One pixel of the two `RenderOutput` buffers compared | UI's comparison counter | `WL-CAN-VIEW` |
| `ArtConstraintCheck` (ADR-1070) | One pixel of the render checked against one constraint | ART's constraint counter | `WL-CAN-VIEW` |
| `Geometry` (ADR-0142, ADR-1082, ADR-1085) | One element of the phase of the `GeometryJob` form that the step runs; the element of each form and phase is in the table below | GEO's counters (the triangle visitor and the counters of ADR-1085) | `WL-GEO-CHK`, `WL-GEO-SUB`, `WL-GEO-TRI`, `WL-GEO-BVH` |
| `VfxSim` (ADR-1510) | One particle update, or one fluid cell update, per PHY's cost model (`physics/performance.md` §1) | PHY's cost counter | `WL-PHY-B` |
| `ModelImport` (ADR-1510) | One triangle read, converted and checked (GEO `model-import.md`) | GEO's triangle counter | `WL-EXP-3D` (1 000 000 triangles) |
| `LightBake` (ADR-1510) | One pixel shaded under one light (REN `material-lighting.md` §5) | REN's shading counter | `WL-EXP-LIGHT` |
| `PeakPyramid` (ADR-1510) | One PCM sample frame folded into the pyramid (ANI `markers-audio.md`) | ANI's sample counter | `WL-EXP-PEAKS` |
| `TimelapseFrame` (ADR-1510) | One pixel composited for one pinned revision (ANI `paint-timelapse.md`) | RAS's composite counter | `WL-EXP-TIMELAPSE` |
| `HashExternal` (ADR-1510) | One chunk of 64 KiB read and hashed (PER `external-changes.md` §3) | PER's chunk counter | `WL-EXP-HASH` |
| `FlattenTiles` (ADR-1087; pending ARCH admission, DEF-ARCH-R11-891) | One composited pixel of one layer in one 64 × 64 tile of the canonical flatten (RAS `flatten`, `raster/compositing.md` section 7), keyed by `FlattenedTileKey` (§1) | RAS's composite counter | `WL-DAB-LRG`: 30 dabs, at most 25 tiles each; the counted total of each dab is recorded in its manifest |
| `StrokeCommit` (ADR-1087; pending ARCH admission, DEF-ARCH-R11-891) | One stamped mask cell of one stroke point (PXL `stroke-model.md` sections 3 and 4) | PXL's stamp counter | `WL-STK-MAX`: 65 536 points; the counted total is recorded in the manifest and must not exceed the stroke bound of `stroke-model.md` section 6 |

The `Geometry` variant is one `JobKind`; its four `GeometryJob` forms (`geometry/commands.md` §5) are counted as follows (ADR-1085). A step belongs to one phase and reports that phase's units.

| Form and phase | One work unit is | Reference input and counted units |
|---|---|---|
| `CheckMesh`, triangle pass (V2 to V5, E, Vol) | One triangle visited (`TriangleVisitor`, REQ-GEO-087) | `WL-GEO-CHK`: 2 093 058 |
| `CheckMesh`, V1 and R | One vertex visited | `WL-GEO-CHK`: 1 048 576 each |
| `CheckMesh`, C | One vertex placed in the grid, or one vertex-pair distance test | `WL-GEO-CHK`: 1 048 576 placements and 0 pair tests |
| `CheckMesh`, F | One (vertex, incident triangle) pair processed | `WL-GEO-CHK`: 6 279 174 (`3T`) |
| `CheckMesh`, Sort | One issue sorted | `WL-GEO-CHK`: 0 (the mesh has no issue) |
| `CheckMesh`, V0 | No unit (constant work) | none |
| `Command` | One triangle of the result `Mesh3` written | `WL-GEO-SUB`: 2 088 968 |
| `Triangulate` | One `orient` classification, edge-crossing test or closed-triangle containment test | `WL-GEO-TRI`: initial classification at most 2^20, each later step (one ear-clipping iteration) at most 4 096 |
| `BuildBvh` | One triangle visited by one node pass (2a bounds, 2c binning, 2e median sort, 2f partition) | `WL-GEO-BVH`: each root pass is 2^20; the total is recomputed by the separate counter of AC-PERF-045.2 |

The reference input of each kind is the largest input its owner admits at the gate or at commit, or the input its row names (ADR-1070). For `RigAutoWeights` that input is one mesh of `RIG_AUTO_WEIGHT_MAX_VERTICES` (262 144 vertices, rigging/generation.md §3.2), whose counted total is 133 955 712 units (workloads.md §3). The counted total of `Geometry` on `WL-GEO-CHK` is the sum over the phases of the table above: 2 093 058 (triangle pass) + 1 048 576 (V1) + 1 048 576 (R) + 1 048 576 (C) + 6 279 174 (F) + 0 (Sort) = 11 517 960 units (workloads.md §3), in steps of at most `JOB_STEP_BUDGET_UNITS`. The figure 2 093 058 is the triangle pass only, one unit per triangle (REQ-GEO-087). The counted totals of `AnimBake` on `WL-ANI-BAKE` are 8 388 608 units in Case A and 1 048 576 units in Case B (workloads.md §3), those of `CurveSimplify` are 34 347 156 480 units on Case A and at most 33 542 145 units on `WL-ANI-CURVE`, and that of `RevisionRenderDiff` on `WL-CAN-VIEW` is 2 073 600 units per view.

### REQ-PERF-045 — Every job step is bounded in counted work
- **Statement:** For every `JobKind` and every reference input, each `step` call reports at most `JOB_STEP_BUDGET_UNITS` units, and the sum of units over a job equals the job's total work for its input.
- **Priority:** must

#### AC-PERF-045.1 — Step bound on the reference inputs
- **Criterion:** For each of the twenty `JobKind` variants of `architecture/effects-jobs.md` §3.2, on the reference input named in its row of the table of this section (`WL-GEN`, `WL-CAN-VIEW`, `WL-CAN-256`, `WL-PHY-B`, `WL-LIB`, `WL-ASSET-MAX`, `WL-FOR-M`, `WL-FOR-L`, the terrain build of `WL-FOR-M`, `WL-RIG-AUTO`, `WL-ANI-BAKE`, `WL-ANI-CURVE`, `WL-GEO-CHK`, `WL-GEO-SUB`, `WL-GEO-TRI`, `WL-GEO-BVH`, `WL-EXP-3D`, `WL-EXP-LIGHT`, `WL-EXP-PEAKS`, `WL-EXP-TIMELAPSE`, `WL-EXP-HASH`), every recorded step reports at most 1 048 576 units, zero steps over the bound. The units of `ScatterTile` and `TerrainBuild` follow ADR-1068, the units of `Geometry` follow ADR-1082 and ADR-1085 (every form and phase of the table above, each on its reference input), the units of `VfxSim`, `ModelImport`, `LightBake`, `PeakPyramid`, `TimelapseFrame` and `HashExternal` follow the rows of the table of this section (ADR-1510), and the other units follow ADR-1070. This is the criterion of AC-ARCH-063.2 with the counts of this table; the variant count is checked against the enumeration of `effects-jobs.md` §3.2, 20 of 20.
- **Verification:** perf-regression (TEST-PERF-030)
- **Class:** exact

```test
kind := counted.
workload := ["WL-GEN", "WL-CAN-VIEW", "WL-CAN-256", "WL-PHY-B", "WL-LIB", "WL-ASSET-MAX", "WL-FOR-M", "WL-FOR-L", "WL-FOR-M terrain build", "WL-RIG-AUTO", "WL-ANI-BAKE", "WL-ANI-CURVE", "WL-GEO-CHK", "WL-GEO-SUB", "WL-GEO-TRI", "WL-GEO-BVH", "WL-EXP-3D", "WL-EXP-LIGHT", "WL-EXP-PEAKS", "WL-EXP-TIMELAPSE", "WL-EXP-HASH"].
unit := "job_step_unit".
threshold := at_most(limit.job_step_budget_units).
given := [job_kinds(20)].
expect := [job_kind_variants_found == 20, steps_over_bound == 0].
```

#### AC-PERF-045.2 — Sum of units is the job total
- **Criterion:** For each `JobKind` and 100 generated inputs, the sum of the units reported by the steps equals the total work recomputed by a separate counter that visits the input once, with zero differences.
- **Verification:** property (TEST-PERF-030)
- **Class:** exact

```formal
statement := all(K, perf.job_kind, all(C, perf.job_input_case,
        holds(perf.sum_of_step_units(K, C) == perf.independent_total_units(K, C)))).
evidence := sampled_each(gen.JobInputOfKind, 100).
```

## 5. Byte budgets for memoization

- `DerivedStore` holds at most `DERIVED_BUDGET_NATIVE` (1 GiB) on native and `DERIVED_BUDGET_BROWSER` (256 MiB) in the browser (ARCH REQ-ARCH-091; the values are `budgets.md` §2).
- A single value larger than the budget is not cached; its job is still `Done` and the consumer must hold the output by hash (ARCH incremental-computation.md §2). PERF budgets are chosen so that normal workloads never reach this case: the largest reference value is a generator output of `WL-GEN`, and a canonical stripe of `WL-LRG`, both far below the budget.
- The byte size of an entry is the length of its canonical bytes (`DerivedValue::Bytes`), which makes the accounting exact and platform-independent.

## 6. Rule: optimisations preserve outputs

### REQ-PERF-052 — A speed change never changes an output
- **Statement:** A change that makes a computation faster, by caching, sharing, chunking, parallel scheduling, GPU execution or any other technique of this subsystem, leaves every golden image, every export and every canonical value identical to the value before the change.
- **Priority:** must

#### AC-PERF-052.1 — Goldens are unchanged
- **Criterion:** For every golden image of the verification suite (VER), the output of the build after a performance change equals the output before it, byte for byte, with zero differences; the golden set is run once per stack (`measurement.md` §8).
- **Verification:** replay (TEST-PERF-031)
- **Class:** exact

```test
kind := replay.
given := [golden_images("VER")].
do := [run_build_before_change(), run_build_after_change()].
expect := [byte_differences == 0].
```

#### AC-PERF-052.2 — No quality change behind a flag
- **Criterion:** A performance change that alters a visible output on any reference scene is rejected by the gate of AC-PERF-052.1, and no setting, flag or scene-specific path exists to make it pass. Zero scene-specific code paths in the diff of a performance change, checked by static search of the changed files for the scene identifiers of [workloads.md](workloads.md).
- **Verification:** static-analysis (TEST-PERF-031)
- **Class:** exact

```formal
statement := all(C, perf.performance_change,
        (holds(perf.golden_outputs(perf.build_after(C)) \== perf.golden_outputs(perf.build_before(C))) => holds(perf.gate_verdict(C) == Fail()))
        & holds(array.len(perf.workload_ids_in_diff(C)) == 0 and array.len(perf.bypass_settings(C)) == 0)).
evidence := static("static search of the changed files for the scene identifiers of workloads.md").
```

### REQ-PERF-067 — The canvas composite is kept by tile and equals the full recomposition
- **Statement:** The viewport's canvas composite is derived state of `DerivedStore` (`architecture/state-model.md` section 3.1, ADR-1089): `app.view` composes no pixel and scans no cels, a step recomposes only the 64 x 64 tiles its sprite writes marked, with each cel found through the cel index, and after every step every composite equals the full recomposition of its sprite's active frame. Its revision and damage tell the host exactly what changed (Noema `std.ui.Canvas`).
- **Priority:** must

#### AC-PERF-067.1 — The composite equals the full recomposition after every step
- **Criterion:** For every transition in the property suite of TEST-ARCH-012 (10 000 random sequences of 20 commands each from the initial state, fixed seed), the resulting state holds exactly one composite for each open document whose active selection names a sprite and a frame of it, none for any other, each with no marked tile and with the pixels of `composite.full` of that sprite and frame (`composite.consistent`, `architecture/incremental-computation.md` section 5.1). Zero violations.
- **Verification:** property (TEST-PERF-046)
- **Class:** exact

```formal
statement := all(Q, command_sequence_from_initial, all(I, u64,
        (holds(I < array.len(steps(Q))) => holds(composite.consistent(arch.state_after_step(Q, I)))))).
evidence := sampled(gen.CommandSequenceFromInitial(20), 10000).
```

#### AC-PERF-067.2 — Revision and damage describe the change
- **Criterion:** For the same sequences, between the states before and after every step, a composite whose revision is also a revision before the step has the same key and the same pixels as before, and a composite whose revision is one more than a revision before the step, at the same size, has that composite's pixels at every pixel outside its damage rectangle (`composite.damage_holds`). Every revision of a composite is at least 1. Zero violations.
- **Verification:** property (TEST-PERF-046)
- **Class:** exact

```formal
statement := all(Q, command_sequence_from_initial, all(I, u64,
        (holds(I + 1 < array.len(steps(Q)))
            => holds(composite.damage_holds(arch.state_after_step(Q, I), arch.state_after_step(Q, I + 1)))))).
evidence := sampled(gen.CommandSequenceFromInitial(20), 10000).
```

#### AC-PERF-067.3 — The view composes nothing
- **Criterion:** No definition reachable from `view.viewport` (the canvas and zoom label of `app.view`, `frontend/viewport/state.md` section 10) in the translation of the specification applies `map.values` to the cels of a sprite or calls `composite.full`, `composite.pixel` or `composite.refresh`, and no definition reachable from `app.view` calls those three; checked by a search of the reachable definitions of the translation (`tools/eidovra-spec`). Zero such definitions. The timeline's per-cell lookup (`view.timeline_cell`) is held to the same rule by WG-6838.
- **Verification:** static-analysis (TEST-PERF-046)
- **Class:** exact

```formal
statement := all(F, perf.definition_reachable_from_viewport, holds(array.len(perf.cel_scans(F)) == 0))
    & all(F, perf.definition_reachable_from_view, holds(array.len(perf.composition_calls(F)) == 0)).
evidence := [static("search of the definitions of the translation reachable from view.viewport"), static("search of the definitions of the translation reachable from app.view")].
```

#### AC-PERF-067.4 — A view of a 13-layer sprite costs no more than of a 1-layer sprite
- **Criterion:** In the soak run that adds one layer and draws one stroke every 30 frames on a 16 x 16 sprite (script `soakD` of `tools/eidovra-soak`, the harness of WG-6834, with `NOEMA_TELEMETRY`), the median `app.view` time over the frames at 13 layers is at most 1.2 times the median over the frames at 1 layer, on the machine the soak runs on.
- **Verification:** perf-regression (TEST-PERF-046)
- **Class:** approximate (ratio 1.2)

```test
kind := perf_regression.
workload := "soakD".
hardware := "soak host".
percentile := 50.
threshold := 1.2.
expect := [view_p50_at_layers(13) =< 1.2 * view_p50_at_layers(1)].
```

#### AC-PERF-067.5 — A 64 x 64 sprite is viewed in a tenth of the time before
- **Criterion:** In the soak run of a 64 x 64 sprite with one layer (script `pilot64` of `tools/eidovra-soak`), the median `app.view` time is at most 33 ms, one tenth of the 330 ms the same run measured before this change on the same machine (WG-6834).
- **Verification:** perf-regression (TEST-PERF-046)
- **Class:** approximate (33 ms)

```test
kind := perf_regression.
workload := "pilot64".
hardware := "soak host".
percentile := 50.
threshold := ms(33).
```

## 7. Invariants

### INV-PERF-006 — No hidden cache
- **Statement:** The only memoization in the application is `DerivedStore` (its content-addressed entries and its canvas composites, REQ-PERF-067) and the GPU resources of [techniques-gpu.md](techniques-gpu.md); no core crate holds a cache outside `AppState`, and no core function caches through interior mutability (contracts §2 rule 4). A `query` writes no `DerivedStore` entry; the preview tiles of a live stroke (`input-to-photon.md` §2.1) are held in the viewport preview slot of the boundary adapter, which is not a core crate, and that slot is never read by `transition` or `query`.
- **Verification:** static-analysis (TEST-PERF-031)

```formal
statement := all(M, perf.memoization_site, holds(perf.site_kind(M) == "DerivedStore" or perf.site_kind(M) == "gpu_resource"))
    & all(C, perf.core_crate, holds(array.len(perf.cache_fields_outside_app_state(C)) == 0))
    & all(F, perf.core_function,
        holds(array.len(perf.interior_mutability_cache_writes(F)) == 0)
        & (holds(perf.is_query(F)) => holds(array.len(perf.derived_store_entries_written(F)) == 0))
        & (holds(perf.is_query(F) or perf.is_transition(F)) => holds(array.len(perf.preview_slot_reads(F)) == 0))).
evidence := [static("static analysis of the memoization sites"), static("static analysis of the core crates"), static("static analysis of the core functions")].
```

## 8. Error behaviour

- A job step that would exceed `JOB_STEP_BUDGET_UNITS` is an owner bug: the step is split by the owner. The runtime never truncates a step.
- A `Failed` job delivers `JobError` (ARCH); nothing is cached for it.

## 9. Edge cases

- A request whose canonical encoding is empty (for example a tile with no contributing cel) has a valid key and caches the empty value; an empty tile is the canonical empty tile of RAS.
- A stripe that straddles an owner's chunk boundary is an owner error; stripes are aligned to multiples of 64 rows.

## 10. Platform considerations

The keys are BLAKE3 hashes of canonical bytes and the budgets are integers, so the store and the eviction order are identical on native and wasm32 (ARCH REQ-ARCH-092). The browser budget is smaller, which changes only how many entries are retained.

## 11. Security considerations

Keys are hashes of canonical bytes and contain no paths or secrets. A cached value is never trusted from a file without its content hash being recomputed (ARCH incremental-computation.md §8).

## 12. Interaction behaviour

Not applicable to users. Memoization is visible only through timings and the progressive display of an edit (the old tile is shown until the new tile arrives, [input-to-photon.md](input-to-photon.md) §4).

## 13. Testing requirements

- TEST-PERF-028 (property): memoization transparency, eviction-only-time and key locality (AC-PERF-043.1 to 043.3).
- TEST-PERF-029 (property): exact closures (AC-PERF-044.1 and 044.2).
- TEST-PERF-030 (perf-regression, property): step bounds and unit sums (AC-PERF-045.1 and 045.2).
- TEST-PERF-031 (replay, static-analysis): golden equality and the no-scene-path rule (AC-PERF-052.1, 052.2, INV-PERF-006).
- TEST-PERF-046 (property, static-analysis, perf-regression): the canvas composite (AC-PERF-067.1 to 067.5).

## 14. Acceptance criteria

AC-PERF-043.1 to 043.3, AC-PERF-044.1 and 044.2, AC-PERF-045.1 and 045.2, AC-PERF-052.1 and 052.2, AC-PERF-067.1 to 067.5.
