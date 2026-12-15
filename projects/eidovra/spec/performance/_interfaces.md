# PERF interfaces

Owner: PERF. Subsystem index: [index.md](index.md).

PERF defines no command (`cmd:`), no query (`qry:`), no error code (`err:`) and no namespace: contracts §9.1
allocates no namespace to PERF, and a budget refusal is reported with the code of the owner whose limit it is
(for example REN's `err:render.limit_exceeded` with `limit = "memory"`, ARCH's `err:job.*`). PERF defines the
types listed under Provides, the functions `fixed_tree_reduce` and `fixed_tree_reduce_parallel`, and the statistics
of `measurement.md`.

## Consumes

| Owner | Identifier or item | What PERF needs from it |
|---|---|---|
| ARCH | `type:DerivedStore`, `type:DerivedKind`, `type:DerivedValue`, `type:EvictionPolicy` | Keys, values and eviction policy (incremental-computation.md); PERF supplies the byte constants (`budgets.md` §2) |
| ARCH | `type:JobKind`, `type:JobDef`, `type:JobState`, `type:Step`, `type:Progress`, `type:JobOutput`, `type:EffectResult` | Job protocol and the step contract in which the work units of `techniques-incremental.md` §4 are counted |
| ARCH | `JobKind::ScatterTile` and `JobKind::TerrainBuild` (ADR-1068) | Two variants that ENV requires (environments Contract issue 1) and that the step bound counts; defined by `architecture/effects-jobs.md` §3.2, whose closed list of fourteen variants governs the step bound (ADR-0142, `budgets.md` §2) |
| ARCH | `JobKind::FlattenTiles` (flatten of a touched-tile set of a stroke commit) and `JobKind::StrokeCommit` (commit of a stroke above `STROKE_INLINE_POINTS_MAX`), both as `Effect::Job` returned by `cmd:draw.stroke` (ADR-1087); not yet in the closed enumeration of `effects-jobs.md` §3.2 | `input-to-photon.md` §2 and `techniques-incremental.md` §4: the large-dab flatten and the large-stroke commit are effects of the command, so contracts §4 and §5 hold (DEF-ARCH-R11-891) |
| ARCH | `eidovra-jobs` adapter (thread pool, Web Workers) and its `JobPool` type; `eidovra-runtime` loop | Pool sizes (`parallelism.md` §4); the `JobPool` argument of `fixed_tree_reduce_parallel` (§2.1); the frame loop steps of runtime.md §6, in which the blocking-wait counter (AC-PERF-051.1) is instrumented |
| ARCH | REQ-ARCH-063 (AC-ARCH-063.2), REQ-ARCH-091, REQ-ARCH-092, TEST-ARCH-064 | Step bound and budget invariant that use PERF's constants |
| ARCH | Crate graph (`architecture/crate-graph.md`) | A tool crate (`eidovra-bench`, holding the harness) outside the functional core, which alone may read clocks (see CI-PERF-04); the module `budgets` of `eidovra-base` |
| DATA | `type:ContentHash`, `type:Id`, `eidovra-base` | Hash of canonical encodings (workload manifests, keys); host crate of the `budgets` module |
| DATA | `validate.asset` and `world_transforms` over `MAX_NODES_PER_ASSET` | Times of AC-PERF-022.4 |
| DATA | `qry:asset.list` (`data-model/operations.md`) | The listing query of AC-PERF-021.2 over `WL-LIB` |
| RAS | `type:Tile`, `type:TileCoord`, tile side 64, canonical empty tile, colour-mode sizes (ADR-0350, ADR-0351), `MAX_TILES_PER_BUFFER` (`raster/pixel-buffer.md`) | Tile arithmetic of memory.md §2, the atlas slot size and the tile count of §9 |
| RAS | Stroke-touched tiles of a transition | Counts for AC-PERF-040.1 and AC-PERF-013.2 |
| ASE | `cmd:draw.stroke`, `qry:draw.preview`, `cmd:draw.fill`, `cmd:frame.seek`, `cmd:frame.create`, `cmd:frame.set_duration`, `cmd:layer.set_properties`, `cmd:cel.create`, the stroke model (`editor/pixel-editor/tools/stroke-model.md` §§3, 4, 6, 11) and the brush body rule (ADR-0452) | Commands and the preview query of the live stroke (ADR-1062); the 50 ms stroke target (REQ-PERF-012); the stroke request bound (stroke-model §6, to be conformed to the 4 MiB command envelope of rulings R2.11, DEF-ASE-R2-765) |
| ASE | Incremental preview: `qry:draw.preview` of a new segment against the previous preview | Needed for the per-dab S2 bound on strokes longer than 1000 points (ADR-1062); not yet defined by ASE |
| RAS | `flatten(mode, layers, rect, palette)` (`raster/compositing.md` section 7) over one 64 × 64 tile rectangle | The canonical flatten of one tile (`Render` kind, `FlattenedTileKey`), the inline flatten (`input-to-photon.md` §2) and AC-PERF-050.3 |
| REN | The 64-row bands of the rasteriser (`rendering/rasterization.md` section 7) as step boundaries of the `CanonicalRender` job (`rendering/pipeline.md` section 1), run through the job adapter | A stripe of a view (`techniques-structural.md` §2, AC-PERF-042.1). PERF needs the band-step outputs to be observable by the job adapter (DEF-REN-R7-893) |
| GEO | Counted units of every `GeometryJob` form and phase (ADR-1082, ADR-1085): the triangle visitor of the `CheckMesh` triangle pass, the vertex, pair and issue counters of the other `CheckMesh` phases, the result-triangle counter of `Command`, the test counter of `Triangulate` and the node-pass counter of `BuildBvh`, on `WL-GEO-CHK`, `WL-GEO-SUB`, `WL-GEO-TRI` and `WL-GEO-BVH` | `techniques-incremental.md` §4 table of `Geometry` forms and AC-PERF-045.1 (DEF-GEO-R7-895, DEF-PERF-R8-390, DEF-GEO-R9-586) |
| REN | Work-unit counter of `CanonicalRender` (pixel-layer composite, fragment entry) | `techniques-incremental.md` §4 |
| REN | Planned byte count `P` of a render job (`rendering/pipeline.md` section 12: `B_pix` 29, `B_frag` 24, `MAX_FRAGMENT_ENTRIES`, `RENDER_BYTE_BUDGET`) and the `limit = "memory"` refusal, on the native and browser profiles (ADR-1079) | REQ-PERF-031, AC-PERF-031.1, AC-PERF-031.2. The browser threshold must be applied by REN (DEF-REN-R7-892) |
| REN | `eidovra-gpu` counters: draw submissions per frame, GPU allocations and bytes, upload bytes, atlas page creation, present and acquire timing, and the frame sampler (the timing module of `eidovra-gpu`, `measurement.md` §7, ADR-1078) | AC-PERF-011.4, AC-PERF-014.4, 025.1, 025.3, 048.1, 049.1, 050.1, `FrameSample` |
| REN | Viewport display through the tile atlas of `techniques-gpu.md` §§2–3 (ADR-1061). REN's `gpu-architecture.md` §6 whole-view preview must be amended for the interactive viewport | REQ-PERF-025, REQ-PERF-049 and REQ-PERF-050 (see CI-PERF-06) |
| REN | Compute-pass visibility of canonical features (rulings-r1 R9.4): the three passes, the two storage buffers and the `Degraded` report on a backend without compute | REQ-PERF-054 (`techniques-gpu.md` §4), AC-PERF-025.1 (`memory.md`) |
| ENV | `cmd:scatter.override_set`, `cmd:scatter.bake_tile`, `cmd:terrain.set_heights`, `qry:scene.layer_plan`, `qry:terrain.sample`, `qry:biome.evaluate` | REQ-PERF-053 (`budgets-scale.md` §9); environments/performance.md §3 cites the criteria once DEF-ENV-R3-562 lands |
| PER | `persistence/pack-format.md` AC-PER-015.3 and `persistence/history-undo.md` AC-PER-045.2 (the budgets adopted in §3 of `budgets.md`) | REQ-PERF-065, REQ-PERF-066 |
| REN | `rendering/gpu-capabilities.md` limits and fallback table; `UploadKind::Instances` (24-byte `InstanceOffset` record, `gpu-architecture.md` §10, `rasterization.md` §1.4; DEF-REN-R11-890); ADR-0416 | AC-PERF-050.1, AC-PERF-025.2, and the fallback rules of `techniques-gpu.md` §4 |
| PLAT | Presentation configuration (`present_mode = Fifo`, `desired_maximum_frame_latency = 1`, texture acquisition inside S4, ADR-1064), stated in `platforms/` (DEF-PLAT-R7-894), the event-delivery timing module (`t0`) and the browser bootstrap | AC-PERF-011.4, `input-to-photon.md` §§1, 3 |
| ENV | `type:InstanceSet` (108 B domain records), `RegenPlan` (`regen_plan`), `SpatialIndex`, `LodPolicy`, `ChunkConfig` (`TileSize`), visible-set query | Forest budgets, batches, AC-PERF-018.3 and AC-PERF-044.2, AC-PERF-041.2, AC-PERF-042.2 |
| ENV | `environments/limits.md` §6 byte figures; `TEST-ENV-029` (partial recomputation equals full) | `memory.md` §6 and AC-PERF-042.2. The terrain build figure of `memory.md` §6 (1.25 MiB) is the `WL-FOR-*` value; `limits.md` §6 (5 MiB, 5.01 MiB exact) is the maximum at `MAX_TERRAIN_SAMPLES`. Same formula, no conflict |
| ENV | Counted units of `ScatterTile` (candidate evaluated) and `TerrainBuild` (sample written), `environments/_interfaces.md` Contract issue 1 | `techniques-incremental.md` §4 and ADR-1068 |
| RIG, ANI, PER, UI, ART | Counters of the units of `RigAutoWeights` (weight pair), `AnimBake` and `CurveSimplify` (key sample, key point), `RevisionRenderDiff` and `PixelDiffCount` (pixel compared), `ArtConstraintCheck` (pixel and constraint), and the largest admitted inputs of `WL-RIG-AUTO`, `WL-ANI-BAKE` and `WL-ANI-CURVE` | `techniques-incremental.md` §4, ADR-1070; DEF-RIG-R2-760, DEF-ANI-R2-761, DEF-PER-R2-762, DEF-UI-R2-763, DEF-ART-R2-764 |
| ENV | `cmd:scene.object_add`, `cmd:scene.object_update`, `cmd:scatter.bake_tile`, the scatter rule set of `WL-FOR-*` | Scene-edit budgets (REQ-PERF-022) and the forest workloads |
| PHY | Scene A (`physics/tests.md` TEST-PHY-050), Scene B (`physics/performance.md` §4), REQ-PHY-041 (cost model), the no-parallel-iterator rule (`physics/performance.md` §5) | REQ-PERF-019, the step work unit, and the single-thread rule |
| SYN | `type:GenGraph`, `cmd:generator.instance_set_params`, the arithmetic operation class (`add`, `sub`, `min`, `max` on `Scalar`, `synthesis/language/types.md` §7), fuel classes (ADR-0254), `MAX_WORK_UNITS`, parse bound (`TEST-SYN-006`) | `WL-GEN`, REQ-PERF-017, REQ-PERF-018, and the `GeneratorEval` work unit |
| EDIT | Effective-tree composition, `cmd:bake.*`, override layers (ADR-0500, ADR-0505) | AC-PERF-022.5 and `memory.md` §4 |
| EXP | Compile job, writer of encoded bytes (work unit), default export profile | REQ-PERF-029 and the `Compile` work unit |
| ANI | `REQ-ANI-040`, `AC-ANI-040.1` (state-machine step bound) | Adopted row of `budgets.md` §3 and TEST-PERF-021 |
| PER | `type:UndoStack`, `type:Revision`, content-addressed object store, undo entries holding pre-state roots (ADR-1069), open-project path, and a read-only `ContentWalk` over the persistent graph (nodes by address, tile payloads by address) | Undo retention (`memory.md` §2.2, ADR-1069), REQ-PERF-010 and the warm-start rules |
| MCP | Headless host, `cmd:txn.apply` surface, `qry:app.status`, the localhost transport; the rule that transactions of more than 100 sub-commands run in the headless host or as a job, never in the native frame loop | REQ-PERF-028 (`WL-MCP`) and AC-PERF-014.5 |
| AUTO | CLI names of the harness entry point, the `--jobs N` option and the baseline command of ADR-1067 | `parallelism.md` §4, `measurement.md` §§1, 6.1 |
| UI | Pointer event delivery, event-to-command translation, paint step ordering, the `present` call | Stages S1 to S4 of `input-to-photon.md` §1; the stamp `t1` |
| VER | Stack gate tiers, reference runner, golden-image set and replay harness (`eidovra-conformance`), `TEST-` numbering | REQ-PERF-064, TEST-PERF-031, the stacked-round rule |
| SEC | Capability for the browser clock (`host.clock`) and the rule that tool crates hold ambient authority | `measurement.md` §7 and §13 |

## Provides

| Consumer | PERF identifier | What is provided |
|---|---|---|
| All areas | `type:BudgetConstant` and the 22 constants of `budgets.md` §2 in `eidovra-base::budgets` | Shared numeric budgets, defined once |
| ARCH, REN, PHY, EXP, ENV | `JOB_STEP_BUDGET_UNITS`, `JOB_BYTE_BUDGET_BROWSER`, `DERIVED_BUDGET_*`, `UPLOAD_BYTES_PER_FRAME_MAX`, `INLINE_FLATTEN_TILES_MAX`, `INLINE_DAB_DIAMETER_PX_MAX`, `UI_INLINE_TXN_COMMANDS_MAX`, `UI_INLINE_TXN_STROKE_POINTS_MAX`, `STROKE_INLINE_POINTS_MAX`, `FILL_INLINE_CELLS_MAX`, `TILE_STALE_FRAMES_MAX`, `CHUNK_LEN` | Values used in owners' rules (ASE and ARCH read the three inline admission constants, ADR-1087). The native render budget is REN's `RENDER_BYTE_BUDGET` (ADR-1079) |
| All areas | `type:ReductionTree` (`pub n`, `pub chunk_len`), `fn fixed_tree_reduce(items, op)` (core, sequential) and `fn fixed_tree_reduce_parallel(items, op, pool)` (`eidovra-jobs`), with no tree argument (ADR-1065 as amended by ADR-1075) | Deterministic reduction for any core sum, and its parallel evaluator |
| REN, ASE, UI | `type:FlattenedTileKey` | Key of a flattened tile (`techniques-incremental.md` §1) |
| REN, UI | Atlas rules: page side, slot count, replacement, upload cap, ordering by age (`techniques-gpu.md` §§2–3) | Viewport implementation (ADR-1061) |
| VER, all owners | `type:ReferenceWorkload`, `type:WorkloadManifest`, `WorkloadFamily`, the catalogue of `workloads.md` §3 | Fixed inputs for tests and budgets |
| VER, AUTO | `type:RunRecord` (with `workers`), `type:BenchmarkSummary` (with `p99`), `type:Verdict`, the protocol of `measurement.md` | Run logs and gate verdicts |
| All owners with budgets | Budget table of `budgets.md` §4 and detailed files | Targets that each owner's own limits must not exceed |
| All areas | `type:HardwareClass` and the four rows of `hardware.md` §3 | Class identity of every measurement |
| All areas | `type:MemoryAccount` | Accounting of the three memory pools |
| UI, MCP | Stamps `t0` to `t4` and their definitions (`input-to-photon.md` §1) | Stamps of the brush path |
| UI | `type:FrameTimings` and `type:FrameSample` (`measurement.md` §3) and `PERF_WINDOW_FRAMES` (`budgets.md` §2) | The frame-time window of the performance panel, read from `HostSnapshot.frame_timings` (ADR-0147, `frontend/panels/performance-profiling.md`, ADR-1072) |

## Contract issues

These are disagreements between contracts.md (or another area's contract) and this area's needs. PERF follows the
contract in the meantime (contracts §17 rule 7 and the document rules). Each issue asks the contract owner (the
principal architect) to decide. Where an ADR records the change, the issue is closed by that ADR.

| ID | Contract | Issue | PERF position |
|---|---|---|---|
| CI-PERF-01 | contracts §9.1 (namespaces) and §16 (errors) | PERF has no namespace and no error code, but budget refusals and gate failures need identifiers to be named in MCP and CLI surfaces. | Closed by rulings R7.5: performance gates are verification artefacts, not commands (`measurement.md` §8). PERF defines no identifier; refusals use the owner's codes. |
| CI-PERF-02 | contracts §9.2 (type ownership) | PERF's types were not listed. | ADR-1066 records the PERF row, and contracts §9.2 now carries it (the PERF row of the owner table, contracts.md line 391). Closed. |
| CI-PERF-03 | contracts §14 (jobs) and §4 (transition) | Contract §14 says expensive pure work runs as a job. The brush path needs a bounded inline flatten of at most four tiles to meet the 33.3 ms target (ADR-1058). | Closed by ADR-1063 and ADR-0471, cited by contracts §14 (rulings R2.8). |
| CI-PERF-04 | contracts §8 (time) and §2 rule 5 (ambient authority) | Measuring needs a clock. Contract §8 allows the clock only as explicit input, and the harness must read one. | Closed by rulings R7.4: `eidovra-bench` is the tool crate that may read a clock. It is registered in the crate graph as a tool crate (`architecture/crate-graph.md`), feeds nothing into domain state, and the clock is read only at the modules that REQ-PERF-063 names. |
| CI-PERF-05 | contracts §10 rule 5 (reductions) | Rayon's reduction is not specified and is non-deterministic for non-associative operations. | Closed by ADR-1065 and rulings R2.9: `fixed_tree_reduce` is the only core reduction, and contracts §10 rule 5 names it. |
| CI-PERF-07 | contracts §9.1 (namespaces) | The frame-time query (named `perf.frames` in the panel documents) is requested from PERF by `frontend/panels/performance-profiling.md` and `frontend/panels/_interfaces.md` (C-27, CR-4). Contracts §9.1 allocates no namespace to PERF, and a query may be defined only in its namespace owner's directory. | Closed by ADR-0147 without a contract change: the window is `HostSnapshot.frame_timings`, whose field type `type:FrameTimings` PERF defines (`measurement.md` §3). PERF defines no query, and the window is not in `AppState`. The panel documents still request a query, which is raised to UI as DEF-UI-R4-645 (`reviews/resolutions/r4-perf.yaml`). |
| CI-PERF-06 | `rendering/gpu-architecture.md` §§5–6 (REN, not a contract) | REN specifies a whole-view preview texture and no atlas; PERF's viewport needs the tile atlas to meet the upload bound of AC-PERF-049.1. | Closed by rulings R5.8 and ADR-1061: PERF's tile atlas is the interactive display of REN. REN's `gpu-architecture.md` §§5–6 is aligned by REN's own work (DEF-REN-R2-767 for the stale instance-record size). |

## Deficiencies raised

Round 3 (`reviews/resolutions/r3-perf.yaml`): DEF-ARCH-R3-560 (namespace of the frame-window query, CI-PERF-07), DEF-PLAT-R3-561 (tool-pins §2 reference to RUN-REF-1), DEF-ENV-R3-562 (`environments/performance.md` §3 criteria of REQ-PERF-053). Round 4 (`reviews/resolutions/r4-perf.yaml`): DEF-UI-R4-645 (the panel documents still request a PERF query for the frame window, which ADR-0147 places in `HostSnapshot.frame_timings`). Round 7 (`reviews/resolutions/r7-perf.yaml`): DEF-ARCH-R7-890 (crate-graph row of `eidovra-workloads`), DEF-ARCH-R7-891 (`JOB_BYTE_BUDGET_NATIVE` references), DEF-ARCH-R7-896 (ADR-1065 signature), DEF-REN-R7-892 (browser render threshold), DEF-REN-R7-893 (observable band steps), DEF-PLAT-R7-894 (presentation configuration), DEF-GEO-R7-895 (counted unit of `Geometry`), DEF-VER-R7-897 (run counts of whole-run verdicts, ADR-1080), DEF-MCP-R7-898 (routing of transactions above 100 sub-commands, ADR-1081). The subsystem's own deficiencies are tracked in `reviews/deficiencies/` when a review round raises them.
