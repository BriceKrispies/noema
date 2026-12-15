# ENV interfaces: consumed names, provided names, contract issues

Owner: ENV. This file is the only place where ENV names types, commands, jobs and error codes owned by another area.
Names listed under Consumes are used in `environments/` as plain Rust text (not as `type:`, `cmd:`, `qry:` or `err:`
identifiers) unless the owner has already defined them, so the validator does not report them as dangling. Names listed
under Provides are defined in ENV's own files.

## Consumes

| Owner | Name | What ENV needs |
|---|---|---|
| ARCH | `Command`, `Command::Scene`, `Command::Terrain`, `Command::Biome`, `Command::Scatter` (architecture/commands.md §1) | The four variants that wrap ENV payload enums `SceneCommand`, `TerrainCommand`, `BiomeCommand`, `ScatterCommand`. |
| ARCH | `CommandEnvelope`, `CommandError`, `ErrorCode`, `ErrorDetails`, `PathSegment`, `QueryRequest`, `QueryResult`, `QueryError` | Envelope, error and query shapes. ENV uses them unchanged. |
| ARCH | `Seed`, `StreamKey`, `Seed::derive`, `draw_u64`, `draw_unit_f64` (contracts §12, ADR-0103) | Every random draw in scatter and scene generation. The wind gust is PHY's value noise, seeded by `WindZone::seed` (interaction-physics §2.1); ENV draws nothing for it. |
| ARCH | `JobRequest`, `JobKind`, `Effect::Job`, `Step`, `Step::Continue`, `Step::Done`, `Progress` (effects-jobs.md §3) | Scatter tile candidate generation and terrain build run as jobs. **Contract issue 1** below. |
| ARCH | `DerivedKind`, `DerivedStore`, `ContentHash` keys (incremental-computation.md §1.1, §5) | Tile results and terrain samples are cached by content hash. ENV stores no dependency graph. |
| ARCH | `DomainEvent` (`Emit`) | Owned events `evt:scene.changed` (commands-scene.md, Shared rules) and `evt:scene.trigger_entered` (interaction-physics §1.1, emitted by `cmd:scene.report_triggers`) are announced to MCP subscribers. |
| ARCH | `TimeUs`, `step_index`, `step_rate`, simulation time (contracts §7.1) | Playback time of placements (`TimeUs`) and the `Tick` command. ENV does not evaluate wind over time: the wind is PHY's `WindField`, evaluated by PHY at `step_index / step_rate` (interaction-physics §2.1). |
| DATA | `Id<T>`, `IdKind` and the prefixes `scn`, `sob`, `ter`, `bio`, `sct` (prefixes.md §1) | Entity ids of ENV types. |
| DATA | `Document`, field `scenes` (project-document.md §2) | `Document::scenes: OrdMap<Id<Scene>, Scene>`. The document has no lights table: lights are `SceneObjectKind::Light` scene objects (rulings-r1 R9.1, ADR-0717). |
| DATA | `Asset`, `Node`, `AssetLocator` (derived, `build_asset_locator`, project-document.md §1 and ADR-0210), `world_transforms` (asset-node.md) | Asset placement targets and the derived locator that resolves cross-document placements (the name `asset_index` of ADR-0152 is no longer used in ENV). |
| DATA | `GeneratorInstance` (`gin`), `Document::generators` | Generated scene objects, terrains and water bodies are generator instances (SYN) of the same document. |
| DATA | `Clip` (`clp`), `Document::clips` | Animated placements (`ObjectContent::Asset::clip`). |
| DATA | `SemanticTag`, `SemanticKey`, `Provenance` (components.md) | Layer tags on objects; provenance of stored objects. |
| DATA | `DeletionPolicy`, `IdRemap`, `AssetLocator`, reference rows R17, R21, R27 to R29, R31 to R37 (references.md §2–§3) | The ENV reference fields, cited by their final row ids (§Reference rows below). Row R30 (lights) is withdrawn. |
| DATA | `ValidationReport`, `ValidationIssue`, `IssueSeverity` (validation.md §1) | Scene-level validation report shape. |
| DATA | `Name grammar` (project-document.md §4), `NameError` | Validation of `SceneName`, `EnvName`. |
| GEO | `Vec2`, `Vec3`, `Quat`, `Transform`, `Aabb2`, `Aabb3`, `Affine3`, `GeometryError` (vectors-transform.md) | Positions, footprints, placement transforms. |
| GEO | `Polygon` (planar.md) | Terrain footprint outlines when a terrain is non-rectangular (not used in v1; see ADR-0704). |
| GEO | `Mesh3` and `PhysicsBody` payloads only through GRM outputs | No ENV-owned geometry type. |
| ART | `ArtDirection`, `pixels_per_metre` (contracts §7.1; default 16.0) | Canonical pixel conversion of metres for LOD, parallax and readability. |
| ART | `Material` (`mat`), `Material` library | Terrain layer materials (row R29). |
| ART | `AtmosphericPerspective` (model.md) | Depth haze per layer band. ENV sets a band's `AtmosphericPerspective`; ART defines it. |
| ART | `ColorRamp` (`crp`), `RampId` | The haze ramp of an `AtmosphericPerspective` (row R31). |
| ART | `sample_pattern` (constraints-metrics / materials-patterns.md) | Not called by ENV. Surface patterns stay in GRM and ART. |
| ART | `feature_admitted(diameter_m: f64, ppm: f64, cfg: &DetailDensity) -> bool` (REQ-ART-014.2, rendering/art-direction/model.md; `ArtDirection.detail`, `ArtDirection.pixels_per_metre`) | Called once per candidate that reaches the final stage, at zoom 1, with no zoom parameter (scatter §4.7, ADR-0718). Its refusal is the only admission filter of scatter placements. |
| REN | `Projection`, `ValidProjection`, `ViewSpec` (projection.md, pipeline.md §2) | Depth function for layer ordering; view slab for culling; screen-size conversion for LOD; camera targets for `camera_delta_px`. |
| REN | `RenderSource::Scene { scene, time }` (pipeline.md §2) | The render source of a scene. **Contract issue 2** below: a band selection set is requested. Light objects are not gathered (pipeline.md §3). |
| ART | `LightConvention` (`ArtDirection.light`, ADR-0417) | The key light of a scene (depth-render §4). Light objects of ENV do not replace it. |
| REN | `RenderRequest`, `RenderOutput` (pipeline.md) | Export of bands and whole environments. |
| REN | `ChannelSet` (channels.md) | Colour and coverage channels of a band output (depth-render §5.3). |
| ANI | `Clip`, `TimeUs` (ANI §Clip) | Animated placements and time sampling. |
| PHY | `PhysicsBody`, `Collider` (PHY §types), `SimConfig` | Object colliders, terrain heightfield collider, interactive bodies. |
| PHY | `WindField { base_velocity, gust: GustSpec { amplitude, frequency, spatial_scale, octaves }, seed, air_density, drag_coefficient, bounds }` (PHY force fields, forces-fields §2 to §3) | ENV supplies the field from `WindZone` through `wind_field` (interaction-physics §2.1); PHY evaluates the wind and the drag. The `bounds` member (`Option<Aabb3>`, inclusive membership, forces-fields §4, REQ-PHY-063) is PHY's and exists. |
| PHY | `FieldKind::Water(WaterParams)` inside `DisplacementFieldSpec` | Water surfaces at the terrain water level (interaction-physics §5). No fluid region. |
| PHY | `SimReceipt::Stepped { step, events, triggers }` and `TriggerEntry { step, collider, body, owner_object }` (physics/commands.md, `cmd:sim.step`) | `cmd:scene.report_triggers` takes the `triggers` entries of a step and emits `evt:scene.trigger_entered` (interaction-physics §1.1, commands-scene.md). PHY emits no `scene` event. |
| PHY | `ColliderShape::Heightfield { nx, nz, cell_m, heights }` (physics/colliders.md §1, `MAX_HEIGHTFIELD_CELLS` in sim-state §8) | Terrain collision: built from `HeightField` with `nx`, `nz`, `cell_m` and `heights` = `collider_heights(&Terrain::elevation, &HeightField)` (the final heights after `ElevationSpec`, interaction-physics §3), and only when the collider predicate of interaction-physics §3 holds (`nx · nz <= MAX_HEIGHTFIELD_CELLS` and `cell_m <= 10.0`). |
| GRM | `GrmOutput`, `GrmPart`, `PartGeometry`, `HeightGrid`, `RegionKind`, `FoliageWindResponse` (flora-env/01 §6, 05 §1.1, 08 §7.1) | Generated object content, terrain heights (`HeightGrid` is the source of a generated `Terrain`), wind responses. |
| GRM | `TerrainFormationPlan` (05 §1.1) declared parameters `grid_exponent` and `extent_m`: ENV uses `size = 2^grid_exponent + 1` and the footprint side `extent_m` | **Requested** (DEF-ENV-R7-385, GRM owns acceptance). ENV checks a generated terrain against these declared values without evaluating the plan (ADR-0712, model-terrain-biome §2). |
| GRM | `WaterBodyPlan` (05 §2.1) declared parameter `level_m` (its existing name) and the grid of `WaterSource` (`Basin { grid }`, `Outline { ring }`) | **Requested** (DEF-ENV-R7-385). ENV compares `level_m` with `Terrain::water_level_m` and maps the grid to `DisplacementFieldSpec` by the rule of interaction-physics §5. |
| GRM | Output-shape guarantee of `TerrainFormationPlan`: the generated `HeightGrid` is square with `size × size` samples over the `extent_m` square, `cell_m = extent_m / (size − 1)` | **Requested** (DEF-ENV-R7-385). The guarantee is what makes the declared values sufficient for ENV's checks. |
| GRM | `AnchorSpec` resolution (flora-env 04 §2.3) | **Requested** (DEF-GRM-R2-610, from DEF-ENV-R1-500): GRM adopts ENV's frame. The anchor is resolved in the object space of the vine and then in the target's object space by `resolve_anchor` (model-scene §8), with the attachment rule per `PartGeometry` kind (Polyline first point, Point position, none for other kinds, mapped to `err:grm.anchor_unresolved`). |
| GRM | Grammar effects kinds (07): atmosphere slab, particle effect | Plans carried in generator instances placed by ENV. |
| SYN | `GeneratorInstance` evaluation, `generator.*` commands, `GenerationOutput`, `GenError` | Evaluating generated scene objects. ENV does not evaluate generators itself. |
| SYN | `noise3(f64, f64, f64) -> f64` gradient noise (ADR-0252) | Noise parameter fields (`model-terrain-biome.md` §1.1). ENV calls it with the argument order of that section; it defines none. |
| RIG | `Pose` (for animated asset placements) | Not stored by ENV. Pose evaluation is requested by REN through `RenderSource::Asset`. |
| EDIT | `OverrideLayer` (`ovl`), `Conflict` (`cfl`), `conflict.*` and `override.*` commands | Scatter overrides whose anchors are lost by a rule change become conflicts (requested, see REQ-ENV-064). |
| PER | `history.undo`, revisions, `Precondition::DocumentHead`, `project.not_found` (PER), `document.not_found` (PER) | Undo of every ENV document change (one step per command). |
| SEC | `permission` capability checks before commands reach the core | None inside ENV. |
| PERF | Memory budget and eviction policy (`EvictionPolicy`, incremental-computation.md §4); criteria AC-PERF-018.3, 018.4, 020.2, 022.1, 024.2, 025.2 | ENV maps its quantities to these criteria (`performance.md` §3). **Requested** (DEF-PERF-R2-612): ENV-only budgets for `override_set`, `bake_tile`, `terrain.set_heights`, `terrain.sample`, `biome.evaluate` and `layer_plan`. |
| REN | Authored draw order as tie input (`Scene::object_order`, ADR-0716) | **Requested** (DEF-REN-R2-613): exact depth ties between authored objects are won by the later object in `object_order` (spatial-lod §5.2). |
| EXP | Diagnostics channel for `composition_flattened = false` | **Requested** (DEF-EXP-R2-614, keyed on `composition_flattened` as depth-render §5.3 states): EXP reports a `composition_inexact` warning whose key list is the `straddling` keys of the plan, which is empty when only a parallax offset or band haze differs. |
| UI | `ui:` identifiers in `Surfaces` fields of ENV commands | Surfaces name UI elements as prose in this area; UI owns the identifiers. |
| MCP | Tool generation from `cmd:` and `qry:` entries (ADR-0010) | Tool names `scene_create`, `terrain_create`, `scatter_rule_create` and similar cases. |

## Provides

ENV defines these names. The consumers listed are the ones that use them.

| Identifier | Consumers | Content |
|---|---|---|
| `Scene`, `SceneObject`, `SceneObjectValue`, `SceneObjectKind`, `LightSpec`, `LightKind`, `ObjectContent`, `AssetRef`, `ObjectKey`, `MemberFingerprint`, `ObjectOverride`, `SceneAtmosphere`, `InstanceSet` | DATA (document field), REN, EXP, UI, MCP | `model-scene.md` (ADR-0717 for the light kinds). |
| `Terrain`, `TerrainSource`, `HeightField`, `TerrainLayer`, `LayerRole`, `CliffRule`, `ElevationSpec` | REN, PHY, EXP, UI | `model-terrain-biome.md`. |
| `Biome`, `ParamField`, `FieldRange` | UI, MCP | `model-terrain-biome.md`. |
| `ScatterRule`, `Member` (with `footprint_m`), `Spacing`, `Cluster`, `ExclusionRule`, `StreamKeyValue`, `TileIndex`, `ScatterCandidate`, `ScatterPlacement` | UI, MCP, PERF | `scatter.md` (feature admission, ADR-0718). |
| `fn member_key`, `fn member_tile` (member keys are `DerivationKey` with `ScatterRule` root, model-scene §3.x) | UI, MCP, DATA | `model-scene.md` §3.x. |
| `ChunkConfig`, `TileSize`, `tile_m`, `TileKey`, `TileResult`, `RegenPlan`, `ChangeSet`, `EditClass` | PERF, MCP | `incremental.md`. |
| `SpatialIndex`, `LodPolicy`, `LodMode`, `LodLevel`, `VisibleSet` | REN (view slab query), PERF | `spatial-lod.md`. |
| `LayerPartition`, `DepthBand`, `BandRole`, `BandSelection`, `BandSelectionSet`, `ExportPlan`, `ParallaxOffset` | REN, EXP, UI | `depth-render.md`. |
| `InteractiveSpec`, `TriggerSpec`, `WindZone`, `fn wind_field` | PHY, ANI, UI | `interaction-physics.md`. |
| `ObjectOrigin`, `ObjectInspection`, `TerrainSample`, `BiomeEvaluation`, `OverrideStatus`, `BandSummary` | MCP, UI | `queries.md`. |
| `fn assign_band`, `fn parallax_offset`, `fn camera_delta_px`, `fn export_plan`, `fn view_slab`, `fn visible_instances`, `fn lod_for`, `fn instance_sets`, `fn wind_field`, `fn colliders_in`, `fn tile_m`, `fn terrain_height`, `fn biome_at` | REN, EXP, MCP, PHY, VER | The pure functions named in the algorithms of the ENV files. |
| `fn resolve_anchor(anchor, target, target_transform) -> Result<Vec3, EnvError>`, `fn anchor_in_vine_space(world, vine_transform) -> Vec3` (`model-scene.md` §8) | GRM (vines, flora-env 04 §2.3, DEF-GRM-R2-610) | Anchor frame: the vine's object space and the target's object space with its transform applied. |
| `cmd:scene.*`, `cmd:terrain.*`, `cmd:biome.*`, `cmd:scatter.*` (including `cmd:scene.object_move`, ADR-0716) | MCP, UI, automation | `commands-scene.md`, `commands-terrain-biome.md`, `commands-scatter.md`. |
| `qry:scene.*`, `qry:terrain.sample`, `qry:biome.evaluate`, `qry:scatter.*` | MCP, UI, automation | `queries.md`. |
| `err:scene.*`, `err:terrain.*`, `err:biome.*`, `err:scatter.*` | MCP (error mapping), UI | `errors.md`. |

## Contract issues

1. **Job kinds (resolved by rulings-r1 R2.7).** `JobKind` contains `ScatterTile` (candidate generation, acceptance and final
   placements for one tile, `scatter.md` §4) and `TerrainBuild` (heightfield sampling and slope tables, `model-terrain-biome.md`
   §6), next to the other kinds of R2.7. Both are pure functions of their `ContentHash` inputs (incremental §1). ENV behaviour depends on both kinds: every scatter result, every scatter query and `err:scatter.candidate_budget_exceeded` (`architecture/effects-jobs.md` §3.2, rulings-r1 R2.7). Owner: ARCH.

2. **`RenderSource::Scene` cannot select depth bands.** Export of one layer band needs a band selection in the render
   source. ENV requests `RenderSource::Scene { scene, time, bands: BandSelectionSet }` where `BandSelectionSet` is ENV's
   `BandSelectionSet { All, One(BandSelection) }` (`depth-render.md` §5.4). REN must add the field and must treat `All` as the
   flattened render with no parallax and no band haze (ADR-0711). Severity: high. Owner: REN.

3. **Derived ids use derive-key mode (resolved by rulings-r1 R3.1 and R3.2).** Scatter members use `DerivationKey` with
   `root = ScatterRule(rule)` (`model-scene.md` §3.x, ADR-0713); ENV's `ScatterKey` is withdrawn. Derived ids are
   `blake3::derive_key("eidovra.derived-id.v1", canonical_encoding(DerivationKey))` (contracts §6.1). Member fingerprints
   (`scatter.md` §6.1) use `blake3::derive_key("eidovra.env.scatter.fingerprint.v1", ...)`. Owner: DATA (identity.md must
   state the derive-key form, R3.1).

4. **Lights are scene objects (resolved by rulings-r1 R9.1, ADR-0717).** `Scene` has no `lights` field and no reference
   row names a `Light`. A light is `SceneObjectKind::Light(LightSpec)` in `Scene::objects`, placed by `scene.object_*`.
   The key light is `ArtDirection.light` (ART, ADR-0417). Owner of the selection scope: UI (`SelectionScope::AllLights`).

5. **Feature admission (resolved by DEF-ENV-R2-344, ADR-0718).** Scatter placements call ART's `feature_admitted` at zoom 1
   in the final stage only; ENV passes no zoom and admits no feature per view.

## Reference rows (DATA `references.md`, final ids)

ENV's reference fields are cited by the final row ids of `data-model/references.md` (DEF-ENV-R2-130). The former
requested names R-ENV-1 to R-ENV-8 are aliases of those rows (references.md, ENV alias table); they are not used in
`environments/` text any more.

| Row | Source field in ENV | Target | Card. | Scope | Deletion | Duplication | Import |
|---|---|---|---|---|---|---|---|
| R27 (alias R-ENV-1) | `ObjectContent::Generated::instance` (`model-scene.md` §3) | `GeneratorInstance` | 1 | same document | Reject | Not copied | Remap |
| R28 (alias R-ENV-2) | `ObjectContent::Asset::clip` | `Clip` | 0..1 | same document | Nullify | Not applicable | Remap |
| R29 (alias R-ENV-3) | `TerrainLayer::material`, `Biome::ground_material` (withdrawn in ENV, model-terrain-biome §3) | `Material` | 1 | project libraries | Reject | Keep | Keep |
| R30 | Withdrawn: `Scene::lights` (rulings-r1 R9.1, ADR-0717). Lights are `SceneObjectKind::Light` objects; no ENV field names a `Light`. | none | — | — | — | — | — |
| R31 (alias R-ENV-5) | `SceneAtmosphere::band_haze` and `default_haze` (`AtmosphericPerspective::haze_ramp`) | `ColorRamp` | 1 | project libraries | Reject | Keep | Keep |
| R32 and R33 (alias R-ENV-6) | `ScatterRule::biomes`, `ExclusionRule::against`; `Member::content` of kind `Asset` | `Biome`, `ScatterRule`; `Asset` | 0..64, 0..16; 1..16 | same document; project (R17) | Reject | Remap; Not copied | Remap; Keep |
| R34 (alias R-ENV-7) | `TerrainSource::Generated::instance` | `GeneratorInstance` | 1 | same document | Reject | Not copied | Remap |
| R35 (alias R-ENV-8) | `ObjectOverride::content` | `Asset` or `GeneratorInstance` | 0..1 | project (asset, R17) or same document | Reject | Not copied | Keep for assets, Remap for instances |
| R36 | `DerivationKey` of a scatter member, `root = DerivationRoot::ScatterRule` (`model-scene.md` §3.x; rulings-r1 R3.2) | `ScatterRule` | 1 | same document | Reject | Not applicable | Remap |
| R37 | `RenderSource::Scene::scene` (REN, `depth-render.md` §5.4) | `Scene` | 1 | same document | Reject | Not copied | Remap |

Also cited: R17 (scene object placements naming an asset, `Reject`), R21 (export profile roots naming a scene, `Reject`),
and the `AssetLocator` (derived, `data-model/project-document.md`) that resolves `AssetRef`. Scene overrides are keyed by
`DerivationKey` whose root is `DerivationRoot::ScatterRule` (R36), not by a `ScatterKey`. The alias R-ENV-4 (withdrawn
with R30) is recorded in the row table only, so that no ENV text names a withdrawn row as live.

## Additions of the scene slice

**Provides (new).** The overlay and lineage model (`composition.md` §2: `PropPath`, `PropValue`, `OverlayEntry`, `Overlay`, `Lineage`), reused by PER for asset variants (`persistence/asset-catalog.md`); the `scene.*` commands of hierarchy, overrides, templates, snapping, colliders, cameras and timelines; the `tilelayer.*` and `tilerule.*` commands and queries; the scene pose function; the resolved-scene reader contract used by `export/scene-export.md`.

**Consumes (new).** PER: `Document::catalog`, `Document::asset_lineages` and the `txn.apply` multi-document transaction (`persistence/`); EXP: `ExportTarget::SceneImage`, `SceneSequence`, `SceneSheet`, `SceneData` and the loss categories of `export/loss-reports.md`; ANI: the clip evaluation function and the requested `ChannelTarget::SceneObject` and `PlaybackTarget::SceneTimeline` (request CR-ENV-5, CR-ENV-6); PHY: the stored collider shapes edited by `cmd:scene.collider_edit`; REN: `RenderSource::Scene` at a pose time.

**Reference rows (new).** R42 to R53 of `data-model/references.md` (declared in `composition.md` §9, `tile-layers.md` and `scene-playback.md`; named R-ENV-7 to R-ENV-18 in the slice's requests, renumbered at integration because R-ENV-7 and R-ENV-8 are aliases of R34 and R35).

**Contract issues (new).** CI-ENV-S1: `SceneObject.parent`, `SceneObject.props`, `ObjectContent::Asset.overlay`, the appended `SceneObjectKind` variants and the new `Scene` fields change stored bytes (ledger Q-ENV-1). CI-ENV-S2: the closed `PanelKind` and `SelectionTarget` enums need the appended variants named in the requests file.
