# Performance of large environments: references to the global budgets

Owner: ENV (ENV's share of the measurements). PERF owns every budget value (`performance/`): this file defines no budget
number. It maps each ENV quantity to the PERF criterion that measures it and names the PERF workloads ENV is measured on.
Every ENV quantity measured here has a PERF criterion; ENV adds no budget of its own. Hardware is PERF's
(`performance/hardware.md`). The ENV tests (`TEST-ENV-082` to `TEST-ENV-084`, `TEST-ENV-094`, `TEST-ENV-095`, `TEST-ENV-121` to `TEST-ENV-126`) report the
measured values of those criteria; they do not restate them.

## 1. Workloads

| Workload | Source | Use in this area |
|---|---|---|
| `WL-FOR-M` (forest, 256 m terrain, 9000 objects, 16 field patches) | `performance/workloads.md` | Scatter regeneration (AC-PERF-018.3, AC-PERF-018.4), object edits (AC-PERF-022.1, AC-PERF-022.2), scatter member override and tile bake, terrain sculpt, layer plan, terrain and biome queries (AC-PERF-053.1 to AC-PERF-053.4) |
| `WL-FOR-L` (large forest, 90 000 objects, 64 field patches) | `performance/workloads.md` | Visible set (AC-PERF-020.2), instance buffers (AC-PERF-025.2, `performance/memory.md`) |
| `WL-VIEW` (camera of the forest workloads) | `performance/workloads.md` | The view of the visible-set, instance and layer-plan measurements |

ENV defines no workload of its own. The scatter rules of `WL-FOR-M` are PERF's. A test of this area that needs a scene
of a different shape names its own fixture in `tests/fixtures/env/`, and its result is not a budget.

## 2. Hardware and browser

The primary reference is `HW-A` (native desktop, discrete GPU) of `performance/hardware.md`. Browser measurements use
PERF's browser hardware rows (`HW-B`, `HW-C-GPU`) with their own bounds in `performance/budgets-interactive.md`.
No factor is applied by ENV or by PERF to derive one from the other.

## 3. Budget references (the values are PERF's; this file restates none)
| ENV quantity | PERF criterion that measures it | Workload |
|---|---|---|
| Regeneration of the affected tiles after one scatter-rule parameter edit (`scatter.rule_update`, `RegenPlan`) | AC-PERF-018.3 | `WL-FOR-M` |
| Cold scatter of every tile of the forest (empty derived store, `TEST-ENV-083`) | AC-PERF-018.4 | `WL-FOR-M` |
| `scene.object_update` moving one object (transform), including the spatial index and the `RegenPlan` (`TEST-ENV-084`) | AC-PERF-022.1 | `WL-FOR-M` |
| `scene.object_add` (`TEST-ENV-121`) | AC-PERF-022.2 | `WL-FOR-M` |
| `qry:scene.visible` for a view (`TEST-ENV-082`) | AC-PERF-020.2 | `WL-FOR-L`, `WL-VIEW` |
| Instance buffers of the large forest (`performance/memory.md`, AC-PERF-025.2 measures the 90 000 objects of `WL-FOR-L`) | AC-PERF-025.2 | `WL-FOR-L` |
| Derived store of all tile stages at its budget | AC-PERF-024.2 | `WL-FOR-M` |
| `cmd:scatter.override_set` of one member, inside the transition (`TEST-ENV-122`) | AC-PERF-053.1 | `WL-FOR-M` |
| `cmd:scatter.bake_tile` of the tile with the largest accepted member count, after an undo of each bake (`TEST-ENV-123`) | AC-PERF-053.1 | `WL-FOR-M` |
| `cmd:terrain.set_heights` writing a 64 × 64 rectangle, including the recomputation of the touched scatter tiles (`TEST-ENV-124`) | AC-PERF-053.2 | `WL-FOR-M` |
| `qry:scene.layer_plan` for a view, with every needed tile ready (`TEST-ENV-125`) | AC-PERF-053.3 | `WL-FOR-M`, `WL-VIEW` |
| `qry:terrain.sample` and `qry:biome.evaluate`, per call (`TEST-ENV-126`) | AC-PERF-053.4 | `WL-FOR-M` |
| Cells visited by `cells_overlapping` (`TEST-ENV-095`): visits each cell once and visits exactly the cells it returns | AC-ENV-070.2 (exact; no time budget) | the workloads of §1 |

The criteria of AC-PERF-053.1 to AC-PERF-053.4 are defined in `performance/budgets-scale.md` §9 under REQ-PERF-053 and run
on `HW-A`. A criterion that is not met is a failure of the test that measures it.

No budget changes without an ADR.

## 4. Techniques and their measured effect

| Technique | Where specified | Measured by |
|---|---|---|
| Per-tile content keys | `incremental.md` §4 | `TEST-ENV-094` (hit ratio after a one-object edit) |
| Tile-grid spatial index | `spatial-lod.md` §1 | `TEST-ENV-095` (cells visited per query, §3) |
| Culling by view slab | `spatial-lod.md` §3 | `TEST-ENV-034` (exactness) and `TEST-ENV-082` (time, AC-PERF-020.2) |
| Instancing by content and band | `spatial-lod.md` §5 | `TEST-ENV-031` (equality) and `TEST-ENV-083` (time, AC-PERF-018.4) |
| Parallel tile jobs | `scatter.md` §7 | `TEST-ENV-083` (scaling with workers) |

The test reports measured values with the workload of §1 and the hardware of §2 as metadata.

## 5. Anti-goals

- No budget is met by changing an output: no candidate is dropped to save time, no tile is skipped, and no canonical
  pixel is approximated (ADR-0707). A frame-rate change must keep the output equal within its noise floor.
- No budget is met by shared mutable state. Caches are content-addressed and results are recomputable (REQ-ENV-068).

## 6. Workloads of composition, tile layers and the catalog

Added by the scene slice. ENV, PER and EXP of this slice define these workloads here because PERF owns none for them; the request CR-PERF-scene-1 asks PERF to adopt them into `performance/workloads.md` and then own their budgets. The workload names are used by the performance-regression acceptance criteria of `tile-layers.md`, `persistence/asset-catalog.md`, `persistence/dependency-graph.md`, `persistence/asset-history.md`, `persistence/external-changes.md`, `persistence/evolution.md` and `export/scene-export.md`.

| Workload | Shape |
|---|---|
| `WL-TILE-L` | one scene with one tile layer of 4 194 304 painted cells and 15 layers of 262 144 painted cells, a kit with 12 terrains, 47-tile blob sets and 200 rules; 64 nested scenes of depth 3; the camera of `WL-VIEW` |
| `WL-CAT-L` | a project of 1 024 documents and 100 000 assets with catalog facts (8 tags each, 40 folders, 60 collections), 5 000 variants |
| `WL-DEP-L` | a project of 100 000 entities and 1 000 000 reference edges over 1 024 documents |
| `WL-HIST-L` | a branch of 10 000 revisions in which one asset changed in every 7th |
| `WL-EXT-L` | 1 000 linked files of 100 KiB each, all unchanged |

The same hardware (`HW-A`) and percentile rules as section 2 apply.
