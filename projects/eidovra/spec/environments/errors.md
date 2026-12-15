# Errors: err:scene.*, err:terrain.*, err:biome.*, err:scatter.*

Owner: ENV. Each code below is a table-row definition (identifiers.md §3.2). Every code is returned as an `ErrorCode`
(ADR-0104) with a `CommandError` (architecture/contracts.md §16). Every command lists its codes in its `Errors` field;
every listed code appears in this table. Codes shared with other owners are named by their owner (DATA, ART, REN, SYN,
PER) and are not redefined here.

## 1. Rust error type

### type:EnvError

- **Owner:** ENV

```rust
/// ENV's internal error value. Each variant maps one-to-one onto a code below (or, for the two pure-function variants,
/// onto the caller's decision: a missing anchor or band returns control to the caller).
pub enum EnvError {
    Code { code: EnvCode, details: ErrorDetails },   // ARCH ErrorDetails
    AnchorNotFound,                                  // model-scene §8; no code, the vine grammar is not run
    BandNotFound,                                    // depth-render §1.1; mapped to err:scene.band_not_found by commands
}

/// The codes of this file as a closed set. `as_error_code()` gives the `err:` identifier text.
pub enum EnvCode {
    SceneNotFound, SceneNameTaken, SceneInvalidExtent, SceneOutsideExtent, SceneLodInvalid, SceneLayerInvalid,
    SceneLayerGap, SceneBandNotFound, SceneLimitExceeded, SceneLightInvalid, SceneObjectNotFound, SceneObjectLimit,
    SceneTransformInvalid, SceneInteractiveInvalid, SceneInUse, SceneClimateInvalid,
    SceneAtmosphereInvalid, SceneWindInvalid, SceneWaterLevelMismatch, SceneGroundOffsetInvalid, SceneObjectKindMismatch, SceneChunkingInvalid,
    SceneObjectIndexInvalid, SceneCameraDeltaInvalid,
    TerrainNotFound, TerrainInvalidGrid, TerrainNonFinite, TerrainOutsideExtent, TerrainLayerInvalid,
    TerrainBaseLayerInvalid, TerrainCliffLayerInvalid, TerrainSourceMismatch, TerrainElevationInvalid,
    TerrainNotAuthored, TerrainRegionOutOfGrid, TerrainSculptTooLarge, TerrainHeightsLength, TerrainHeightOutOfRange,
    BiomeNotFound, BiomeNameTaken, BiomeInvalidRange, BiomeLimitExceeded, BiomeInUse,
    ScatterNotFound, ScatterNameTaken, ScatterStreamKeyTaken, ScatterInvalidRange, ScatterDensityExceedsSpacing,
    ScatterMembersInvalid, ScatterBiomeNotFound, ScatterClusterInvalid, ScatterExclusionInvalid, ScatterExclusionSelf,
    ScatterLimitExceeded, ScatterInUse, ScatterTileOutOfExtent, ScatterOverrideEmpty, ScatterOverrideContentInvalid,
    ScatterOverrideNotFound, ScatterOrphanOverride, ScatterCandidateBudgetExceeded, ScatterPlacementLimitExceeded, ScatterKeyInvalid,
}
```

## 2. Scene codes

| Code | Meaning | Details fields |
|---|---|---|
| `err:scene.not_found` | The scene id is not in the document. | `scene` |
| `err:scene.name_taken` | Another scene of the document has this name. | `name` |
| `err:scene.invalid_extent` | The extent is not finite, has `min > max`, or a side is outside `[MIN_SCENE_EXTENT_M, MAX_SCENE_EXTENT_M]`. | `side`, `value` |
| `err:scene.outside_extent` | A placement, footprint or move would lie outside the scene extent. | `objects` (keys), `terrain` |
| `err:scene.lod_invalid` | An LOD policy field is out of range, not ascending, or `Approximate` was requested for an export. | `field`, `reason` |
| `err:scene.layer_invalid` | A partition violates §1.2 of `depth-render.md` (count, names, bounds, parallax, exported bands). | `field`, `band` |
| `err:scene.layer_gap` | Two adjacent bands do not share their boundary value. | `band` |
| `err:scene.band_not_found` | A named band (object `band_override` or the export plan) does not exist. | `band` |
| `err:scene.limit_exceeded` | A count or size limit of §limits is exceeded. | `field`, `limit`, `value` |
| `err:scene.light_invalid` | A scene object of kind `SceneObjectKind::Light` has a `LightSpec` field out of range, a non-finite value, or a spot half-angle outside `(0, π/2]` on a point light (model-scene §3, `MAX_SCENE_LIGHTS`, rulings-r1 R9.1, ADR-0717). The count limit is `err:scene.limit_exceeded`. | `field`, `value` |
| `err:scene.object_not_found` | The object id is not in the scene. | `object` |
| `err:scene.object_limit` | `MAX_SCENE_OBJECTS` authored objects would be exceeded. | `limit` |
| `err:scene.object_index_invalid` | `scene.object_move` names an `index` not below the number of authored objects of the scene (cmd:scene.object_move, REQ-ENV-012). | `index`, `count` |
| `err:scene.transform_invalid` | A transform is not yaw-only, has a zero or non-finite scale, or has non-finite translation. The refusal of `yaw_transform` (model-scene, for non-finite inputs or a scale outside `[MIN_PLACEMENT_SCALE, MAX_PLACEMENT_SCALE]`) is this code too. | `field` (`translation`, `yaw` or `scale` for a `yaw_transform` refusal) |
| `err:scene.interactive_invalid` | An `InteractiveSpec` violates `interaction-physics.md` §1. | `field` |
| `err:scene.trigger_unknown` | A trigger entry given to `scene.report_triggers` has no owner object, or its object is not a trigger object of the scene (`interaction-physics.md` §1.1). | `index` |
| `err:scene.in_use` | The scene is named by an export profile (DATA R21). | `referrers` |
| `err:scene.climate_invalid` | A `Climate` field is not a valid `ParamField`. | `field` |
| `err:scene.atmosphere_invalid` | A band of `SceneAtmosphere` names a missing band, or its haze is invalid. | `band` |
| `err:scene.wind_invalid` | A `WindZone` field is out of range or its direction is not unit length. | `zone`, `field` |
| `err:scene.water_level_mismatch` | A water body surface differs from the terrain water level by more than `1e-9` m. | `object` |
| `err:scene.ground_offset_invalid` | `ground_offset_m` is not finite or lies outside `[-MAX_GROUND_OFFSET_M, MAX_GROUND_OFFSET_M]` (limits §1). | `field`, `value` |
| `err:scene.object_kind_mismatch` | A fog, particle, water or formation object has a content or plan kind that its kind does not allow (REQ-ENV-093), or a generated content has a kind that no object kind accepts. | `object`, `expected`, `actual` |
| `err:scene.camera_delta_invalid` | `camera_delta_px` (depth-render §3) is given a non-finite input or a delta that does not fit in `i32`. | `field` (`reference`, `target`, `ppm` or `zoom`, or `delta` for a result that does not fit in `i32`), `value` |
| `err:scene.chunking_invalid` | `scene.set_chunking` would leave a rule with a spacing or exclusion radius above the new tile side, or with a candidate bound above `MAX_CANDIDATES_PER_TILE` at the new side (ADR-0709). | `rule`, `field`, `bound` |

## 3. Terrain codes

| Code | Meaning | Details fields |
|---|---|---|
| `err:terrain.not_found` | The terrain id is not in the scene. | `terrain` |
| `err:terrain.invalid_grid` | Grid shape, sample count, `cell_m` or the `2^k + 1` rule of a generated grid is invalid. | `nx`, `nz`, `cell_m` |
| `err:terrain.non_finite` | A height, `origin`, `base_m`, `height_scale` or threshold is NaN or infinite. | `field` |
| `err:terrain.outside_extent` | The terrain footprint is not inside the scene extent. | `footprint` |
| `err:terrain.layer_invalid` | A terrain layer violates `model-terrain-biome.md` §2 (range, slope, count, material). | `index`, `field` |
| `err:terrain.base_layer_invalid` | Layer 0 is missing, or its range fields are not `0.0`, or its role is not `Surface`. | `field` |
| `err:terrain.cliff_layer_invalid` | `cliff_layer` names a layer whose role is not `Cliff`, or names no layer. | `index` |
| `err:terrain.source_mismatch` | A generated source names an instance that is not a terrain-formation plan, or its grid shape differs. | `instance` |
| `err:terrain.elevation_invalid` | `base_m` or `height_scale` is out of range, or `water_level_m` is out of ±4096. | `field` |
| `err:terrain.not_authored` | `set_heights` was called on a generated terrain. | `terrain` |
| `err:terrain.region_out_of_grid` | A sample rectangle is empty or outside `[0, nx) × [0, nz)`. | `rect` |
| `err:terrain.sculpt_too_large` | A sculpt writes more than `MAX_SCULPT_CELLS` samples. | `cells`, `limit` |
| `err:terrain.heights_length` | `heights` does not have exactly the number of samples of `rect`. | `expected`, `actual` |
| `err:terrain.height_out_of_range` | A sculpted height has `|h| > 4096`. | `index`, `value` |

## 4. Biome codes

| Code | Meaning | Details fields |
|---|---|---|
| `err:biome.not_found` | The biome id is not in the scene. | `biome` |
| `err:biome.name_taken` | Another biome of the scene has this name. | `name` |
| `err:biome.invalid_range` | A `FieldRange` has `min > max`, a non-finite bound, or a bound outside its field's domain; or a `ParamField` parameter is out of range. | `field`, `min`, `max` |
| `err:biome.limit_exceeded` | More than `MAX_BIOMES_PER_SCENE` biomes. | `limit` |
| `err:biome.in_use` | A scatter rule names the biome in its `biomes` list (DATA-style Reject). | `referrers` |

## 5. Scatter codes

| Code | Meaning | Details fields |
|---|---|---|
| `err:scatter.not_found` | The rule id is not in the scene. | `rule` |
| `err:scatter.name_taken` | Another rule of the scene has this name. | `name` |
| `err:scatter.stream_key_taken` | Another rule of the scene has this stream key, or an explicit key is not unique after resolution (scatter.md §1.1). | `stream_key` |
| `err:scatter.invalid_range` | A range field (`scale`, filters) is invalid, or `min_distance_m` is outside `[0.05, min(64, T)]` or fails the candidate bound (ADR-0709). For `min_distance_m` the details are `min` = 0.05 and `max` = `min(64, T)` (`T` the tile side; for a 128 m tile `max` is 64); for the candidate bound `min` is the smallest admissible spacing and `max` is `min(64, T)`. | `field`, `min`, `max` |
| `err:scatter.density_exceeds_spacing` | `density_per_m2 · π · min_distance_m² > 1`. | `density_per_m2`, `min_distance_m`, `bound` |
| `err:scatter.members_invalid` | Member count not in `1..=16`, a weight is not finite and positive, a `footprint_m` is not in `(0, MAX_SCENE_EXTENT_M]`, or a member's content is invalid. | `index`, `field` |
| `err:scatter.biome_not_found` | A biome in `biomes` is not in the scene. | `biome` |
| `err:scatter.cluster_invalid` | `mean_size` not in `[1, 64]` or `radius_m` not in `(0, 64]`. | `field` |
| `err:scatter.exclusion_invalid` | An exclusion target is missing, a radius is not in `(0, min(64, tile side)]`, or there are more than 16. | `index`, `field` |
| `err:scatter.exclusion_self` | An exclusion names the rule itself. | `rule` |
| `err:scatter.limit_exceeded` | More than 256 rules in a scene. | `limit` |
| `err:scatter.in_use` | Another rule's exclusion names this rule. | `referrers` |
| `err:scatter.tile_out_of_extent` | A tile index is outside the scene's tile grid. | `tile` |
| `err:scatter.override_empty` | An override sets no field and `hidden` is false. | `key` |
| `err:scatter.override_content_invalid` | An override's replacement content is invalid. | `field` |
| `err:scatter.override_not_found` | No override exists for the key. | `key` |
| `err:scatter.key_invalid` | The key is not a member key: its root is not `DerivationRoot::ScatterRule`, or its `node_path` is not empty, or its `semantic_key` is not `tile.{ix}.{iz}` (`member_tile` returns `None`, model-scene §3.x). | `key` |
| `err:scatter.orphan_override` | A bake was requested while an override of the tile is an orphan. | `keys` |
| `err:scatter.candidate_budget_exceeded` | Defensive: candidates exceed `MAX_CANDIDATES_PER_TILE` or attempts exceed `MAX_TILE_ATTEMPTS` in one tile. Cannot occur for a rule accepted by validation (scatter.md §5 lemma). | `tile`, `limit`, `stage` |
| `err:scatter.placement_limit_exceeded` | `scatter_set` (scatter-set.md §3) found more than `MAX_SCATTER_PLACEMENTS_PER_RULE` (1 048 576) placements of one rule over the scene extent after overrides. No partial list is returned. | `limit` (1048576), `count` |

## 5a. Codes of composition, snapping, colliders, playback, tile layers and tile rules

Added by the scene slice. The namespaces `tilelayer` and `tilerule` are new (request CR-ARCH-scene-1 adds them to `architecture/contracts.md` §16). Codes whose names already exist in sections 2 to 5 are not repeated.

| Code | Meaning | Details fields |
|---|---|---|
| `err:scene.cycle` | A nested scene, a derived scene or a variant would make the composition graph cyclic. | `path` |
| `err:scene.nesting_too_deep` | The nesting or lineage depth exceeds `MAX_NESTING_DEPTH` (8). | `depth`, `limit` |
| `err:scene.invalid_group` | A group operation is refused: members of different parents, a group inside itself, or an empty group. | `reason` |
| `err:scene.override_path_invalid` | An override path does not name a property of the holder's override schema. | `path`, `reason` |
| `err:scene.override_value_invalid` | An override value has the wrong type or is outside the property's range. | `path`, `reason` |
| `err:scene.override_not_found` | The holder has no override entry at the path. | `path` |
| `err:scene.promote_refused` | The override cannot be promoted: the source is a library entry, or the path does not exist in the source. | `path`, `reason` |
| `err:scene.property_invalid` | A custom property name or value violates the limits of `composition.md` §3. | `name`, `reason` |
| `err:scene.not_derived` | The scene is not derived from a template or has no template. | `scene` |
| `err:scene.align_insufficient` | Align or distribute has too few objects. | `needed`, `given` |
| `err:scene.snap_invalid` | A snap setting is outside its range. | `field`, `reason` |
| `err:scene.collider_invalid` | A collider edit would make the shape invalid. | `reason` |
| `err:scene.collider_vertex_index` | A vertex index is outside the collider. | `index`, `count` |
| `err:scene.camera_invalid` | A camera value or the active camera choice is invalid. | `field`, `reason` |
| `err:scene.timeline_invalid` | A timeline field, key or marker violates its rules. | `field`, `reason` |
| `err:scene.track_not_found` | The track id is not in the timeline. | `track` |
| `err:scene.track_clip_missing` | A clip track names a clip that does not exist. | `clip` |
| `err:tilelayer.not_found` | The tile layer id is not in the scene. | `layer` |
| `err:tilelayer.grid_invalid` | A grid configuration value is outside its range or unsupported. | `field`, `reason` |
| `err:tilelayer.kit_not_found` | The tile kit does not exist. | `kit` |
| `err:tilelayer.kit_grid_mismatch` | The kit's grid kind or tile size differs from the layer's. | `layer`, `kit` |
| `err:tilelayer.value_invalid` | A cell value or property value is invalid. | `field`, `reason` |
| `err:tilelayer.cell_out_of_range` | A cell coordinate is outside the representable range. | `col`, `row` |
| `err:tilelayer.duplicate_cell` | The same cell appears twice in one edit. | `col`, `row` |
| `err:tilelayer.unresolved_cells` | Cells have no resolvable tile (reported by queries that require resolution). | `count`, `first` |
| `err:tilelayer.limit_exceeded` | A layer, chunk, cell or edit-size limit is exceeded. | `limit`, `value`, `max` |
| `err:tilerule.kit_not_found` | The tile kit id does not exist. | `kit` |
| `err:tilerule.kit_in_use` | A layer uses the kit. | `layers` |
| `err:tilerule.name_taken` | Another kit has the name. | `name` |
| `err:tilerule.limit_exceeded` | A kit limit is exceeded. | `limit`, `value`, `max` |
| `err:tilerule.tileset_not_found` | A tileset of the kit does not exist. | `tileset` |
| `err:tilerule.tileset_range` | A tile index is outside its tileset. | `tileset`, `index` |
| `err:tilerule.terrain_invalid` | A terrain type violates its rules (name, priority, duplicate). | `terrain`, `reason` |
| `err:tilerule.set_invalid` | A terrain set violates its rules (kind, coverage, duplicate pattern). | `set`, `reason` |
| `err:tilerule.rule_invalid` | A placement rule violates its rules. | `rule`, `reason` |
| `err:tilerule.weight_invalid` | A weight is zero, negative or above its limit. | `tile`, `weight` |
| `err:tilerule.tile_meta_invalid` | A tile's metadata is invalid (labels, flips, symmetry). | `tile`, `reason` |
| `err:tilerule.layer_kit_mismatch` | The kit does not match the layer's grid. | `layer`, `kit` |

## 6. Rules

- An error from a tile job leaves the derived store unchanged for that tile. The error is returned as
  `Command::EffectResult` with a typed failure (contracts §5), and no partially computed tile is stored.
- Error codes never depend on the derived store: they are decided from the scene value and the limits, so they are
  the same with an empty cache (REQ-ENV-068).
- `details` values are typed per code as listed; they serialize to JSON with the rules of ADR-0202.
- Two pure-function outcomes are not ENV codes. `EnvError::AnchorNotFound` (model-scene §8) is the unmatched vine
  anchor: the vine grammar is not run, and the generator that runs it reports `err:grm.anchor_unresolved` with
  `{anchor_key}`, a code of the GRM error table (`synthesis/grammars/flora-env/01-common-model.md`) (REQ-ENV-014, TEST-ENV-110). `EnvError::BandNotFound` (depth-render §1.1) is
  reported by commands as `err:scene.band_not_found`. A terrain whose grid fails the collider predicate of
  interaction-physics §3 (`nx · nz` above `MAX_HEIGHTFIELD_CELLS`, or `cell_m` above 10 m) receives no terrain collider
  in the sandbox input. ENV never passes PHY a grid PHY refuses, so no PHY code arises from it, and ENV defines no code
  for the omission.
