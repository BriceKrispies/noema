# Budgets: constants, adopted budgets and the summary

Owner: PERF. Subsystem index: [index.md](index.md). Detailed budgets:
[budgets-interactive.md](budgets-interactive.md) (startup, brush, viewport, sprites, timelines, MCP, browser),
[budgets-scale.md](budgets-scale.md) (generation, incremental regeneration, physics, forests, libraries,
scene editing, compilation) and [memory.md](memory.md) (memory, GPU memory, undo retention).

This file holds the numbers that the code shares with other owners (the constants of §2), the budgets
other owners asked PERF to adopt (§3), and the index of every budget (§4).

## 1. Principles

- A budget is a requirement on a percentile of a measured distribution on a named class and workload
  (ADR-1052). It is never a claimed result, and this specification records no measured result.
- Each budget is absolute. A slower measurement is a failure even when it is an improvement over an
  earlier build; the regression gate of [measurement.md](measurement.md) §6 is a separate check.
- A budget is met only on its class. A missing class is a missing measurement, not a pass.
- Where a budget is a constant of the code (§2), the constant is the only definition, and the code uses
  its name.

## 2. Shared constants

### type:BudgetConstant

- **Owner:** PERF

```rust
pub struct BudgetConstant {
    pub name: &'static str,            // identifier used in code and in this file
    pub value: u64,                    // integer value in the stated unit; floats are not budget constants
    pub unit: &'static str,            // "units", "bytes", "px", "tiles", "resamples", "ms", "count", "permille"
    pub consumed_by: &'static str,     // owner and rule that reads it
    pub defined_in: &'static str,      // crate and module that holds the one definition (eidovra-base::budgets)
}
```

The constants are defined once, in module `budgets` of `eidovra-base` (the foundation crate of the crate
graph, `architecture/crate-graph.md`). Every other crate imports them. The native render byte budget is
`RENDER_BYTE_BUDGET` of `rendering/pipeline.md` section 12 (ADR-0418); it is not restated here, so no PERF
constant holds the same value (ADR-1079).

The step bound `JOB_STEP_BUDGET_UNITS` applies to every `JobKind` variant. The list that governs it is the
closed enumeration of `architecture/effects-jobs.md` §3.2 (fourteen variants, ADR-0142); the unit of
each variant and its reference input are fixed in [techniques-incremental.md](techniques-incremental.md) §4
under ADR-1054, ADR-1068 and ADR-1070. A variant that is not in that enumeration has no step bound and no
verdict until ARCH adds it. The two variants of ADR-1087, `FlattenTiles` and `StrokeCommit`, are such variants until ARCH admits them (DEF-ARCH-R11-891); when it does, they are bound by `JOB_STEP_BUDGET_UNITS` like the others.

| Name | Value | Unit | Consumed by |
|---|---|---|---|
| `JOB_STEP_BUDGET_UNITS` | 1 048 576 (2^20) | work units per `step` call | ARCH `effects-jobs.md` P2; REQ-ARCH-063 (AC-ARCH-063.2) |
| `DERIVED_BUDGET_NATIVE` | 1 073 741 824 (1 GiB) | bytes | ARCH `incremental-computation.md` §4 (`EvictionPolicy::max_bytes`, native profile) |
| `DERIVED_BUDGET_BROWSER` | 268 435 456 (256 MiB) | bytes | ARCH `incremental-computation.md` §4 (browser profile) |
| `JOB_BYTE_BUDGET_BROWSER` | 268 435 456 (256 MiB) | bytes per render on the browser profile | REN `pipeline.md` §12 (refusal with `limit = "memory"` when the planned bytes `P` exceed it; ADR-1079) |
| `UPLOAD_BYTES_PER_FRAME_MAX` | 4 194 304 (4 MiB) | bytes per frame | GPU upload scheduler ([techniques-gpu.md](techniques-gpu.md) §2) |
| `INLINE_FLATTEN_TILES_MAX` | 4 | tiles per dab | Brush path inline flatten rule ([input-to-photon.md](input-to-photon.md) §2) |
| `ATLAS_TILE_SIDE_PX` | 64 | px | Viewport tile atlas; equals the raster tile side (ADR-0350) |
| `ATLAS_PAGE_SIDE_PX` | 2048 | px | Viewport tile atlas page; the required browser `maxTextureDimension2D` ([browser-host.md](../platforms/browser-host.md) §3.5; [techniques-gpu.md](techniques-gpu.md) §3) |
| `ATLAS_PAGES_MAX` | 4 | pages | Viewport tile atlas, per view |
| `CHUNK_LEN` | 1024 | items | Fixed-tree reduction ([parallelism.md](parallelism.md) §2) |
| `BROWSER_WORKERS_MAX` | `clamp(hardwareConcurrency - 1, 1, 4)` (browser-host §7.1, owner PLAT) | workers | Browser job pool (REQ-PERF-026); the value is not restated here |
| `BENCH_WARMUP_FRAMES` | 120 | frames | Measurement harness ([measurement.md](measurement.md) §2) |
| `BENCH_MEASURED_FRAMES` | 600 | frames | Measurement harness |
| `BOOTSTRAP_RESAMPLES` | 10 000 | resamples | Measurement statistics ([measurement.md](measurement.md) §4) |
| `REGRESSION_MEDIAN_THRESHOLD` | 50 | permille (5 %) | Regression gate ([measurement.md](measurement.md) §6) |
| `TILE_STALE_FRAMES_MAX` | 4 | frames | Viewport upload order: a pending tile is uploaded within this many frames while at most 1024 tiles are pending ([techniques-gpu.md](techniques-gpu.md) §2, AC-PERF-049.3) |
| `INLINE_DAB_DIAMETER_PX_MAX` | 64 | px | Brush diameter whose dab touches at most `INLINE_FLATTEN_TILES_MAX` tiles ([input-to-photon.md](input-to-photon.md) §2, ADR-1063) |
| `UI_INLINE_TXN_COMMANDS_MAX` | 100 | commands | Largest transaction the native frame loop applies inline ([budgets-interactive.md](budgets-interactive.md) AC-PERF-014.5, ADR-1063, ADR-1087) |
| `UI_INLINE_TXN_STROKE_POINTS_MAX` | 10 000 | points | Total stroke points of one transaction the native frame loop applies inline. A transaction that contains `cmd:draw.fill` is never applied inline. [budgets-interactive.md](budgets-interactive.md) AC-PERF-014.5, ADR-1087 |
| `STROKE_INLINE_POINTS_MAX` | 10 000 | points | Largest `cmd:draw.stroke` whose commit runs inline inside the transition. A stroke above it commits as `JobKind::StrokeCommit` (ADR-1087; [techniques-incremental.md](techniques-incremental.md) §4). Verified at this value by AC-PERF-012.1 |
| `FILL_INLINE_CELLS_MAX` | 16 777 216 | cells | Largest `cmd:draw.fill` committed inline, equal to the cell count of the 4096 × 4096 `WL-LRG` canvas and to the canvas limit of ASE REQ-ASE-052. Verified at this value by AC-PERF-015.3 |
| `ROTSPRITE_MAX_CELS` | 4 | cels | Largest RotSprite transform admitted inline, number of cels (`editor/pixel-editor/transform/transform.md` AC-ASE-235.3, TEST-ASE-228, ADR-1063). The one definition is `eidovra-base::budgets::ROTSPRITE_MAX_CELS` |
| `ROTSPRITE_MAX_SIDE` | 256 | px | Largest RotSprite transform admitted inline, cel side (`editor/pixel-editor/transform/transform.md` AC-ASE-235.3, TEST-ASE-228, ADR-1063; the bound is checked in `resampling.md` §3.3). The one definition is `eidovra-base::budgets::ROTSPRITE_MAX_SIDE`; RAS `RotSpriteConfig::MAX_SOURCE_SIDE` (`raster/scaling-rotation.md` §15) is an alias declared as `= ROTSPRITE_MAX_SIDE`, never a literal (ADR-1086, DEF-RAS-R9-585) |
| `PERF_WINDOW_FRAMES` | 3600 | frames | Length of the frame-time window of `type:FrameSample` entries that the boundary sampler keeps and the performance panel reads (`frontend/panels/performance-profiling.md`, ADR-1072) |

The named limits that the blocks of this area use are declared here, once each; each value is the value of the constant of the same name in the table above (forms document section 6.3).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.job_step_budget_units` | `1048576` | work units per `step` call | `REQ-PERF-027` |
| `limit.derived_budget_native` | `1073741824` | bytes | `REQ-PERF-027` |
| `limit.derived_budget_browser` | `268435456` | bytes | `REQ-PERF-027` |
| `limit.job_byte_budget_browser` | `268435456` | bytes per render on the browser profile | `REQ-PERF-027` |
| `limit.upload_bytes_per_frame_max` | `4194304` | bytes per frame | `REQ-PERF-027` |
| `limit.inline_flatten_tiles_max` | `4` | tiles per dab | `REQ-PERF-027` |
| `limit.atlas_tile_side_px` | `64` | px | `REQ-PERF-027` |
| `limit.atlas_page_side_px` | `2048` | px | `REQ-PERF-027` |
| `limit.atlas_pages_max` | `4` | pages | `REQ-PERF-027` |
| `limit.chunk_len` | `1024` | items | `REQ-PERF-027` |
| `limit.bench_warmup_frames` | `120` | frames | `REQ-PERF-027` |
| `limit.bench_measured_frames` | `600` | frames | `REQ-PERF-027` |
| `limit.bootstrap_resamples` | `10000` | resamples | `REQ-PERF-027` |
| `limit.regression_median_threshold` | `50` | permille (5 %) | `REQ-PERF-027` |
| `limit.tile_stale_frames_max` | `4` | frames | `REQ-PERF-027` |
| `limit.inline_dab_diameter_px_max` | `64` | px | `REQ-PERF-027` |
| `limit.ui_inline_txn_commands_max` | `100` | commands | `REQ-PERF-027` |
| `limit.ui_inline_txn_stroke_points_max` | `10000` | points | `REQ-PERF-027` |
| `limit.stroke_inline_points_max` | `10000` | points | `REQ-PERF-027` |
| `limit.fill_inline_cells_max` | `16777216` | cells | `REQ-PERF-027` |
| `limit.rotsprite_max_cels` | `4` | cels | `REQ-PERF-027` |
| `limit.rotsprite_max_side` | `256` | px | `REQ-PERF-027` |
| `limit.perf_window_frames` | `3600` | frames | `REQ-PERF-027` |

### REQ-PERF-027 — Budget constants have one definition and the stated values
- **Statement:** Each constant of the table of §2 is defined once in `eidovra-base::budgets` with exactly the stated value, and no other crate defines a literal with the same meaning.
- **Priority:** must

#### AC-PERF-027.1 — Values match the table
- **Criterion:** A unit test reads each constant of §2 and compares it with the value in the table. 25 of 25 constants equal.
- **Verification:** unit (TEST-PERF-020)
- **Class:** exact

```formal
statement := all(C, budget_constant, holds(perf.code_constant_value(name(C)) == value(C))).
evidence := exhaustive.
```

#### AC-PERF-027.2 — Single definition
- **Criterion:** A static search of the workspace for `const` items and associated constants (code only; tests and fixtures excluded) whose initialiser is an integer literal and whose name is one of the 25 constant names of the table or one of the alias names listed in the table (`RotSpriteConfig::MAX_SOURCE_SIDE` for `ROTSPRITE_MAX_SIDE`), outside `eidovra-base::budgets`, finds zero occurrences; each alias is declared as `= budgets::<NAME>`, which the same search checks (alias count in the table: 1 of 1 declared so). Zero occurrences.
- **Verification:** static-analysis (TEST-PERF-020)
- **Class:** exact

```formal
statement := all(D, perf.code_const_item,
        holds((\+ (perf.budget_name_or_alias(D) and perf.integer_literal_initialiser(D) and perf.module_of(D) \== budgets_module()))))
    & all(A, perf.budget_alias,
        holds(perf.alias_initialiser(A) == perf.budget_path(A)))
    & holds(array.len(perf.budget_aliases()) == 1).
evidence := [static("static search of the workspace for const items"), static("static search of the workspace for const items"), static("static search of the workspace for const items")].
```

## 3. Adopted budgets of other owners

Other owners stated values that need a measurement and named PERF as the measuring owner. PERF adopts
each of them as follows; the adopted bound and its measurement are defined in the file named.

| Source | Budget as stated by the owner | Adopted as |
|---|---|---|
| ANI `REQ-ANI-040`, `AC-ANI-040.1` | A step on a machine with 1024 transitions and 16 conditions takes at most 1 ms on the reference machine | `REF-ST`, p95, n = 200 steps, measured by TEST-PERF-021 |
| ASE `stroke-model.md` §11 | One stroke commit of 10 000 points at most 50 ms on the reference machine | REQ-PERF-012, AC-PERF-012.1 |
| SYN `synthesis/_interfaces.md` (parse bound) | Parse within 50 ms, TEST-SYN-006 | REQ-PERF-017, AC-PERF-017.2 |
| PHY `physics/performance.md` §4 | Scene A step 1.5 ms, Scene A build 50 ms, inline 8 ms, Scene B step 60 ms | REQ-PERF-019 |
| DATA `data-model/_interfaces.md` | Times for `world_transforms` and `validate.asset` at 65 536 nodes | REQ-PERF-022, AC-PERF-022.4 |
| EDIT `editor/non-destructive/index.md` and `_interfaces.md` | Time budgets for composition and bake | REQ-PERF-022, AC-PERF-022.5; bake raster copies in [memory.md](memory.md) §4 |
| REN `rendering/_interfaces.md` | Frame budgets; memory budget before fragment allocation; job byte budget | REQ-PERF-014 and [budgets-interactive.md](budgets-interactive.md) §3; `JOB_BYTE_BUDGET_BROWSER` of §2 and `RENDER_BYTE_BUDGET`; [memory.md](memory.md) §3 |
| PER `persistence/pack-format.md` AC-PER-015.3 | Opening a pack of 1 000 000 `Object` records within 3 000 ms on HW-A, p95 of 20 runs; the refusal of `MAX_PACK_OBJECTS + 1` records stays PER's test. PERF measures the file of `WL-PACK-A`, 300 000 064 bytes (about 286 MiB), which PER's criterion now names | REQ-PERF-065, AC-PERF-065.1 (TEST-PERF-042) |
| PER `persistence/history-undo.md` AC-PER-045.2 | The History step of a two-document open with 100 undoable revisions each within 3 000 ms on HW-A, p95 of 20 runs, and the read bound `DAG_WALK_MAX` + 2 × 100 × `changes` objects per document | REQ-PERF-066, AC-PERF-066.1 and AC-PERF-066.2 (TEST-PERF-043) |
| ENV `environments/limits.md` §6 | Per-tile candidate, placement, terrain and instance memory | [memory.md](memory.md) §5 |
| ENV `environments/incremental.md` §9 | Derived-store budget of tile results | REQ-PERF-018 and DERIVED_BUDGET |
| ASE `editor/pixel-editor/selection/_interfaces.md` | Work limits of canvas-and-size §8 checked against a budget | The owner's limits stand; PERF adds no time bound for them |
| ARCH `architecture/effects-jobs.md` P2, REQ-ARCH-063 | Step work-unit bound | §2 constant and [techniques-incremental.md](techniques-incremental.md) §4 |

### REQ-PERF-065 — The pack open budget is adopted and measured on HW-A
- **Statement:** The open time of a PER pack (one verified sequential scan, `persistence/pack-format.md` §7 and ADR-0870) is bounded on the class HW-A, with the budget that PER states for it.
- **Priority:** must

#### AC-PERF-065.1 — Open of the WL-PACK-A pack
- **Criterion:** Opening the pack `WL-PACK-A` (workloads.md §3: 1 000 000 `Object` records, each of 300 bytes = 24 + 244 + 32, where the 244-byte payload is the 32-byte hash and the 212-byte `object_bytes`; a file of 300 000 000 bytes plus the 64-byte header of pack-format §2, which is 300 000 064 bytes, about 286 MiB, as recorded in its manifest) completes within 3 000 ms on `HW-A`. One run is one open with one discarded warm-up open. Verdict: the median of three run sets, each the p95 over n = 20 runs (60 opens in total, measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-042)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-PACK-A".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 3000.0).
runs := [20, 20, 20].
expect := [file_bytes == 300000064, objects == 1000000, header_bytes == 64, warm_up_opens == 1].
```

### REQ-PERF-066 — The undo-stack rebuild bound is adopted and measured on HW-A
- **Statement:** The History step of a project open, which rebuilds the undo stack of each checked-out branch (`persistence/history-undo.md` §6 and AC-PER-045.2), is bounded in time and in objects read on the class HW-A.
- **Priority:** must

#### AC-PERF-066.1 — History step time with two documents of 100 revisions
- **Criterion:** Opening `WL-OPEN-HIST` (workloads.md §3: two open documents on their checked-out branches, each with 100 undoable revisions in its first-parent chain, one changed document per revision, `limit` 100) completes the History step within 3 000 ms on `HW-A`. One run is one project open. Verdict: the median of three run sets, each the p95 over n = 20 runs (measurement.md §2.1). Tolerance: 0 % above the bound.
- **Verification:** perf-regression (TEST-PERF-043)
- **Class:** approximate

```test
kind := perf_regression.
workload := "WL-OPEN-HIST".
hardware := "HW-A".
percentile := 95.
threshold := perf.bound_at("HW-A", 95, 3000.0).
runs := [20, 20, 20].
expect := [open_documents == 2, undoable_revisions_per_document == 100, changed_documents_per_revision == 1].
```

#### AC-PERF-066.2 — Objects read by the History step
- **Criterion:** In every run of AC-PERF-066.1, the History step reads at most `DAG_WALK_MAX` + 2 × 100 × 1 `Revision` and changed-document objects per document, where `DAG_WALK_MAX` = 4 096 (`persistence/revisions-branches.md` §11). Count of runs above the bound: 0 of 20 (100 % of runs within the bound).
- **Verification:** perf-regression (TEST-PERF-043)
- **Class:** exact

```test
kind := counted.
workload := "WL-OPEN-HIST".
unit := "revision_and_changed_document_object_read_per_document".
threshold := at_most(4096 + 2 * 100 * 1).
given := [dag_walk_max(4096), step("History")].
runs := 20.
expect := [runs_above_bound == 0].
```

### REQ-PERF-030 — Adopted budgets are measured with PERF's harness
- **Statement:** Every budget listed in §3 is verified by the harness of [measurement.md](measurement.md) on the class named in its requirement, and an owner's budget is never verified by the owner's own timing code.
- **Priority:** must

#### AC-PERF-030.1 — Every adopted row has a verifying test
- **Criterion:** Twelve of the 13 rows of §3 map to at least one `TEST-PERF-` identifier or to an AC of this subsystem. The thirteenth row (the ASE selection limits, which carry no PERF bound) is exempt and is checked by AC-PERF-030.2. 12 of 12 mapped rows mapped.
- **Verification:** static-analysis (TEST-PERF-020)
- **Class:** exact

```formal
statement := holds(array.len(perf.adopted_budget_rows()) == 13)
    & holds(array.count(perf.adopted_budget_rows(), R => perf.row_is_exempt(R)) == 1)
    & all(R, perf.adopted_budget_row,
        holds(perf.row_is_exempt(R) or array.len(perf.perf_identifiers_named_by(R)) >= 1)).
evidence := [static("traceability comparison of the rows of section 3"), static("traceability comparison of the rows of section 3"), static("traceability comparison of the rows of section 3")].
```

#### AC-PERF-030.2 — The exempt row carries no PERF bound
- **Criterion:** The row for `editor/pixel-editor/selection/_interfaces.md` in §3 contains no PERF time bound, and each of the other twelve rows names at least one PERF identifier. 1 exempt row and 12 mapped rows, zero differences.
- **Verification:** static-analysis (TEST-PERF-020)
- **Class:** exact

```formal
statement := holds(array.len(perf.adopted_budget_rows()) == 13)
    & all(R, perf.adopted_budget_row,
        (holds(perf.row_is_exempt(R)) => holds(perf.row_path(R) == "editor/pixel-editor/selection/_interfaces.md" and (\+ perf.row_has_time_bound(R))))
        & (holds((\+ perf.row_is_exempt(R))) => holds(array.len(perf.perf_identifiers_named_by(R)) >= 1))).
evidence := [static("static comparison of the table of section 3 with the PERF identifiers"), static("static comparison of the table of section 3 with the PERF identifiers")].
```

## 4. Index of budgets

| Requirement | Subject | Headline bound (class) |
|---|---|---|
| REQ-PERF-010 | Startup | 1000 ms first frame, empty (HW-A); 3000 ms open of WL-SPR-A (HW-A); 3000 ms browser first frame (HW-C-GPU) |
| REQ-PERF-011 | Brush input-to-photon | p95 33.3 ms, p99 50.0 ms (HW-A) |
| REQ-PERF-012 | Stroke commit | 50 ms p95 (HW-A) |
| REQ-PERF-013 | Undo and redo of one stroke | 20 ms p95 (HW-A) |
| REQ-PERF-014 | Viewport frame interval | 16.7 ms p95 (HW-A); forest L 33.3 ms p95 (HW-A) |
| REQ-PERF-015 | Large raster | 10 ms flatten of 64 layers; 100 ms flatten of 4096² (REF-ST) |
| REQ-PERF-016 | Timelines | 5 ms seek; 16.7 ms playback p95 (HW-A) |
| REQ-PERF-017 | Generator evaluation | 2000 ms cold job (HW-A); 50 ms parse (HW-A) |
| REQ-PERF-018 | Incremental regeneration | 10 % of cold; 300 ms forest scatter edit (HW-A) |
| REQ-PERF-019 | Physics | 1.5 ms step Scene A (REF-ST); 60 ms step Scene B (HW-A) |
| REQ-PERF-020 | Large forests | 1 ms pick; 2 ms visible set (HW-A) |
| REQ-PERF-021 | Asset libraries | 500 ms index open; 100 ms search (HW-A) |
| REQ-PERF-022 | Scene editing and adopted DATA/EDIT times | 5 ms object edit (HW-A) |
| REQ-PERF-023 | Undo retention | 256 MiB native for 100 entries |
| REQ-PERF-024 | Non-derived memory | 1.5 GiB non-derived (HW-A, HW-B); 1 GiB measured target for the sum of wasm linear memories (browser; the capacity is browser-host §4.1) |
| REQ-PERF-025 | GPU memory | 128 MiB viewport; 128 MiB instance buffers |
| REQ-PERF-026 | Browser | bundle and module bounds of build-packaging §11 and worker count of browser-host §7.1 (owners); no 50 ms main-thread stall |
| REQ-PERF-028 | MCP batch | 2000 ms for 4096 sub-commands (HW-A) |
| REQ-PERF-029 | Asset compilation | 500 ms one asset; 60 000 ms library cold; 1000 ms warm |
| REQ-PERF-053 | Environment operations | 5 ms override and object edits (HW-A); 50 ms bake of one tile and 64 × 64 sculpt (HW-A); 5 ms layer plan (HW-A); 0.1 ms terrain and biome queries (HW-A) |
| REQ-PERF-054 | Exact GPU visibility passes | exact winner equality; 8 × W × H visibility bytes; no fixed-function depth for canonical features; frame budgets of REQ-PERF-014 hold with the passes active |
| REQ-PERF-065 | Pack open (adopted from PER) | 3000 ms open of the WL-PACK-A pack, 300 000 064 bytes, 1 000 000 objects (HW-A) |
| REQ-PERF-066 | Undo-stack rebuild (adopted from PER) | 3000 ms History step, two documents of 100 revisions (HW-A); reads at most DAG_WALK_MAX + 2 × 100 objects per document |

## 5. Invariants

### INV-PERF-003 — Budgets are not a source of state
- **Statement:** A budget constant, a budget check and a measurement carry no state into the functional core; a budget check is a pure comparison of a measured value and a constant, and it never changes a result.
- **Verification:** static-analysis (TEST-PERF-020)

```formal
statement := all(X, perf.budget_artefact, holds(array.len(perf.core_state_written_by(X)) == 0))
    & all(M, f64, all(K, budget_constant, holds(perf.budget_check(M, K) == (M =< value(K))))).
evidence := [static("static analysis of the budget constants, budget checks and measurements"), static("static analysis of the budget checks")].
```

## 6. Testing requirements

- TEST-PERF-020 (unit, static-analysis): the constant values, the single definition, and the no-state rule of INV-PERF-003.
- TEST-PERF-021: the ANI state-machine step budget, measured with the harness on `REF-ST`.
- TEST-PERF-042 (perf-regression): the pack open of AC-PERF-065.1.
- TEST-PERF-043 (perf-regression): the History step time and read count of AC-PERF-066.1 and AC-PERF-066.2.
- TEST-PERF-044 (unit, replay, static-analysis): the exact visibility criteria of REQ-PERF-054 (`techniques-gpu.md` §4).
- TEST-PERF-045 (perf-regression): the environment operation budgets of REQ-PERF-053 (`budgets-scale.md` §9).

## 7. Acceptance criteria

AC-PERF-027.1, AC-PERF-027.2, AC-PERF-030.1, AC-PERF-030.2, AC-PERF-065.1, AC-PERF-066.1 and AC-PERF-066.2 are defined in
this file; the budgets are defined in the three detailed files, with their criteria listed there.
