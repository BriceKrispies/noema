# ENV: Environment and scene synthesis

Area code ENV. Owner: this directory. Covers scenes of continuously positioned assets in 2.5D space, terrain, elevation,
biomes, ecological scatter, water, geological formations, atmosphere, parallax, lighting, depth partitions into exported
layers, spatial indexing, instancing, level of detail, culling, interactive environmental objects and environmental
physics inputs. Source: brief §13 (Environment and scene synthesis), §18 (performance), §21 (environment reference
scenario). Decisions: ADR-0700 to ADR-0718 (ADR-0717 and ADR-0718 added by the r3 convergence: lights as scene objects, feature admission; ADR-0713 to ADR-0716 added by the r2 integration: derive-key member keys, nominal density, wind as PHY WindField, draw order; ADR-0708 to ADR-0712 added by the r1 fixes: member fingerprint, tile-side bound, density-independent candidates, straddling bands and camera delta, generated-terrain declared values). Binding contracts: `architecture/contracts.md` (§§3, 6, 7, 9, 10, 12, 16).

The 20 template sections of `spec/README.md` follow in order. Each section names the files that hold its content.

## 1. Purpose

ENV turns authored assets, generator outputs and ecological rules into a placed, depth-partitioned environment that
can be edited object by object, regenerated locally, indexed, culled, rendered and exported as layers. Its purpose is
that a forest of tens of thousands of members stays editable and renderable without regenerating the whole scene
when one object changes. See `model-scene.md` §1.

## 2. Scope

In scope: `Scene`, `SceneObject`, placements, terrain and its sampling, climate fields, biomes, scatter rules and their
tile generation, overrides and baking, the tile grid as spatial index, culling, LOD policy, instance sets, depth bands
and export plans, parallax offsets, scene lights (light objects, ADR-0717), haze selection, wind zones, interactive and collision
inputs, and the `scene`, `terrain`, `biome` and `scatter` commands and queries. Files: `model-scene.md`,
`model-terrain-biome.md`, `scatter.md`, `scatter-set.md`, `incremental.md`, `spatial-lod.md`, `depth-render.md`,
`interaction-physics.md`, `commands-scene.md`, `commands-terrain-biome.md`, `commands-scatter.md`, `queries.md`,
`errors.md`, `limits.md`.

## 3. Responsibilities

- Own every type, command, query and error code listed in `_interfaces.md` under Provides.
- Define the deterministic placement of scatter members from seeds (`scatter.md` §4).
- Define which derived values each edit recomputes (`incremental.md` §5).
- Define depth bands and export plans (`depth-render.md`).
- Define the bounds of objects and the exact visible set of a view (`spatial-lod.md`).

## 4. Explicit non-responsibilities

- Rendering pixels, projection, lighting and shadows (REN); haze formula (ART); palettes and materials (ART).
- Grammar algorithms for trees, rocks, terrain formations, water and fauna (GRM, flora-env and fauna directories).
- Generator evaluation (SYN). ENV reads outputs through SYN's queries.
- Physics solving, bodies, constraints, forces (PHY); animation state machines (ANI).
- Persistence and undo mechanics (PER), authored id allocation (DATA), capability checks (SEC).
- Writing canonical files (EXP).

## 5. Dependencies

Listed in `_interfaces.md` Consumes. The most important: DATA (documents, assets, ids, references R17 and R21),
REN (projection, view, render source), ART (materials, haze, key light, feature admission), GRM (plans and grids), SYN (generator instances),
PHY (colliders, force fields), ARCH (commands, jobs, derived keys, seeds), EDIT (conflicts).

## 6. Data structures

`model-scene.md` §3 (Scene, SceneObject, ObjectContent, AssetRef, ObjectKey, ObjectOverride,
SceneAtmosphere, InstanceSet, EnvName), `model-terrain-biome.md` §1 to §3 (Climate, ParamField, Terrain, HeightField,
TerrainLayer, Biome, FieldRange), `scatter.md` §1 and §3 (ScatterRule, Member, Spacing, Cluster, ExclusionRule,
ScatterCandidate, ScatterPlacement, StreamKeyValue), `incremental.md` §1 to §4 (ChunkConfig, TileSize, tile_m, TileIndex,
TileKey, TileResult, RegenPlan), `spatial-lod.md` §1 to §3 (SpatialIndex, LodPolicy, LodLevel, VisibleSet),
`depth-render.md` §1 and §5 (LayerPartition, DepthBand, BandSelection, BandSelectionSet, ExportPlan, ParallaxOffset), `interaction-physics.md` §1
and §2 (InteractiveSpec, TriggerSpec, WindZone).

## 7. Public interfaces

Commands: `commands-scene.md` (scene.*), `commands-terrain-biome.md` (terrain.*, biome.*), `commands-scatter.md`
(scatter.*). Queries: `queries.md`. Pure functions: `terrain_height`, `terrain_slope`, `terrain_layer`, `biome_at`,
`scatter_tile`, `final_tile`, `yaw_transform`, `resolve_anchor`, `assign_band`, `parallax_offset`, `export_plan`,
`cells_overlapping`, `view_slab`, `visible_instances`, `lod_for`, `instance_sets`, `colliders_in`, `regen_plan`
(named in the files where they are defined).

## 8. Functional transformations

Scene edits are pure transitions (commands). Derived values are pure functions of their keyed inputs: tile candidates
(`scatter.md` §4.2), acceptance (§4.5), final sets (§4.6), placements (§4.7), spatial index (`spatial-lod.md` §1),
visible sets (§3) and instance sets (§5). The regeneration plan maps each command to its edit class
(`incremental.md` §5, §6).

## 9. Algorithms

Bilinear height and slope sampling (`model-terrain-biome.md` §2.1), layer selection (§2.2), noise parameter fields
(§1), biome dominance (§3.1), Bridson candidate generation with `k = 30` and the `r/√2` grid (`scatter.md` §4.2),
cluster children (§4.4), neighbourhood rule (§4.6), member choice by cumulative weight (§4.7), cell queries
(`spatial-lod.md` §1.2), visible sets (§3), parallax offsets (`depth-render.md` §3), wind force (`interaction-physics.md`
§2.1).

## 10. State transitions

`model-scene.md` §4 (scene lifecycle), `commands-*.md` (per command), `incremental.md` §5 (edit classes), and
`scatter.md` §6 (override application and orphan status).

## 11. Mathematical semantics

Coordinates and units in `model-scene.md` §2 (contracts §7). Depth is the projection depth of REN (larger is nearer).
Tile membership is half-open. Yaw-only placements. Parallax offset as a rounded product. Scatter density as the
thinning probability `min(1, density · field · π r²)`, with its nominal status stated in `scatter.md` §4.3.

## 12. Invariants

INV-ENV-001 to INV-ENV-006 (model), INV-ENV-010 to INV-ENV-012 (objects and draw order), INV-ENV-020 and INV-ENV-021 (scatter), listed
in `requirements-model.md` and `requirements-scatter.md`.

## 13. Error behavior

`errors.md`. Every code is a table row with its details. Errors from tile jobs never leave partial results (`errors.md`
§6). Error codes depend only on the scene value and the limits (REQ-ENV-068).

## 14. Edge cases

Stated in place in each file: `model-terrain-biome.md` §5, `scatter.md` §8, `spatial-lod.md` §8, `depth-render.md` §7,
`interaction-physics.md` (validation), `commands-*.md` (per command).

## 15. Resource constraints

`limits.md`: every constant with its value and enforcement point. Memory per job and per result is in `limits.md` §6;
budgets are in `performance.md`.

## 16. Platform considerations

Determinism holds on native x86-64, aarch64 and wasm32 (contracts §10): only correctly rounded operations and
`eidovra-math` transcendentals are used (scatter §7, terrain §2.1). The browser build runs tile jobs in the worker pool
(ARCH ADR-0005). A backend without compute falls back to canonical output for the viewport `Approximate` LOD (ADR-0707, REN ADR-0416).

## 17. Security considerations

ENV reads asset ids and generator ids only through the project and document gates. It never reads a file
or the network. Names are validated before storage (`EnvName`). Import of scenes goes through DATA's `IdRemap` and
validation. Capability checks are SEC's, applied before commands reach the core. Wind and interactive values are data
and cannot run code.

## 18. Interaction behavior

UI elements are named in each command's `Surfaces` field as prose; UI owns the identifiers (`_interfaces.md`). Viewport
gizmos send `scene.object_update` and `scatter.override_set` at pointer release, so one drag is one undo step. Scatter
rule edits are sent from `ui:panel.scatter_rules`.

## 19. Testing requirements

`tests.md`: every AC and INV has a `TEST-ENV-NNN` with its method. Performance tests `TEST-ENV-082` to `TEST-ENV-084` and `TEST-ENV-094` to `TEST-ENV-095`
measure `performance.md`. Golden tests use the reference scenes of the forest workload.

## 20. Acceptance criteria

Every requirement of the area has its acceptance criteria in `requirements-model.md`, `requirements-terrain-biome.md`,
`requirements-scatter.md`, `requirements-incremental.md`, `requirements-spatial-lod.md`, `requirements-depth-render.md`
(which includes interaction, surfaces and queries) and the performance section of `requirements-spatial-lod.md`.

## Files

| File | Content |
|---|---|
| `_interfaces.md` | Consumes, Provides, contract issues, requested reference rows |
| `model-scene.md` | Scene model, objects, keys, MemberFingerprint, overrides, atmosphere, instance sets, effective height, anchor resolution |
| `model-terrain-biome.md` | Climate, terrain, sampling, layers, biomes, terrain build job |
| `scatter.md` | Rules, tiles, Bridson generation, density-independent candidates, clusters, filters, submerged rule, neighbourhood rule, placement, fingerprints, orphan rule, overrides |
| `incremental.md` | Chunking, tile geometry, tile_m, derived keys, edit classes A to K (ChangeSet, EditClass), regeneration plan, bake, orphan reporting, byte layouts |
| `spatial-lod.md` | Tile-grid spatial index, bounds, culling, LOD, instancing, large-forest strategy |
| `canonical-fixture.md` | ENV-owned JSON values of the forest scene (Climate, SceneAtmosphere, LayerPartition, ChunkConfig, LodPolicy, Terrain) for `domain/examples.md` section 4.3 |
| `depth-render.md` | Depth bands, parallax, camera_delta_px, light objects, haze, straddling bands, export plan, band selection set |
| `interaction-physics.md` | Interactive objects, trigger, wind_field (PHY WindField), collision, water level and surface_m, simulation inputs |
| `commands-scene.md` | `scene.*` commands and the shared rules |
| `commands-terrain-biome.md` | `terrain.*` and `biome.*` commands |
| `commands-scatter.md` | `scatter.*` commands |
| `queries.md` | `qry:scene.*`, `qry:terrain.sample`, `qry:biome.evaluate`, `qry:scatter.*`; ObjectOrigin, TerrainSample, BiomeEvaluation, OverrideStatus |
| `errors.md` | `err:scene.*`, `err:terrain.*`, `err:biome.*`, `err:scatter.*` |
| `limits.md` | Every ENV constant, the spacing and candidate bounds, and the byte layouts behind the budgets |
| `performance.md` | Reference workloads, hardware assumptions, budgets |
| `requirements-model.md` | REQ-ENV-001 to 014, INV-ENV-001 to 006, 010 to 012 |
| `requirements-terrain-biome.md` | REQ-ENV-020 to 029 |
| `requirements-scatter.md` | REQ-ENV-040 to 052, INV-ENV-020, 021 (AC-ENV-046.3 added) |
| `requirements-incremental.md` | REQ-ENV-060 to 068 |
| `requirements-spatial-lod.md` | REQ-ENV-070 to 079, 120 to 122 |
| `requirements-depth-render.md` | REQ-ENV-085 to 094, 100 to 106, 110 to 112 |
| `tests.md` | TEST-ENV-NNN |
| `references.md` | External facts and citations |

## Files added by the scene slice

| File | Content |
|---|---|
| `composition.md` | One overlay and lineage model; groups, instances, nested scenes; templates; resolution order; REQ-ENV-130 to 136 |
| `tile-layers.md` | Grid kinds, sparse tile layers, cell conversion, layer commands; REQ-ENV-140 to 146 |
| `tile-rules.md` | Tile kits, terrain sets, pattern rules, weighted variants, seeded draws; REQ-ENV-150 to 156 |
| `scene-editing.md` | Snapping, align and distribute, collision editing; REQ-ENV-160 to 162 |
| `scene-playback.md` | Cameras, scene timeline, tracks, markers, pose and rendering contract; REQ-ENV-170 to 174 |
