# Resource limits and constants of ENV

Owner: ENV. Every constant used by ENV files is defined here, once. Each limit names the place that enforces it. Limits
may be lowered by a later ADR; raising one needs a superseding ADR and a schema version change (identifiers and
persisted data depend on them). Units: metre, second, count, byte.

## 1. Scene and objects

| Constant | Value | Unit | Enforced by |
|---|---|---|---|
| `MIN_SCENE_EXTENT_M` | 8.0 | m per side | `cmd:scene.create`, `cmd:scene.set_extent` |
| `MAX_SCENE_EXTENT_M` | 4096.0 | m per side | same |
| `MAX_TILES_PER_SCENE` | 65 536 | tiles | `cmd:scene.create`, `cmd:scene.set_chunking`, `cmd:scene.set_extent` |
| `MAX_SCENE_OBJECTS` | 100 000 | authored objects per scene | `cmd:scene.object_add`, `cmd:scene.object_duplicate`, `cmd:scatter.bake_tile` |
| `MAX_SCENE_OVERRIDES` | 200 000 | entries of `Scene::overrides` | `cmd:scatter.override_set`, `cmd:scatter.bake_tile` (adds one entry per final member of the tile, incremental §8) |
| `MAX_SCENE_LIGHTS` | 16 | scene objects of kind `SceneObjectKind::Light` per scene (ADR-0717) | `cmd:scene.object_add`, `cmd:scene.object_update`, `cmd:scene.object_duplicate` (`err:scene.limit_exceeded`, `details.field = "lights"`) |
| `MAX_WIND_ZONES` | 16 | zones per scene | `cmd:scene.set_wind` |
| `WIND_GUST_SPATIAL_SCALE_M` | 20.0 | m, wavelength of the base gust octave | `wind_field` (interaction-physics §2.1), fixed; PHY `GustSpec::spatial_scale` in (0.01, 10000] |
| `WIND_GUST_OCTAVES` | 2 | octaves | `wind_field`, fixed; PHY `GustSpec::octaves` in 1..=4 |
| `MIN_GUST_PERIOD_S` | 0.1 | s | `WindZone::gust_period_s` (PHY frequency limit 10 Hz) |
| `MAX_INTERACTIVE_PER_SCENE` | 4 096 | objects with `InteractiveSpec` | `cmd:scene.object_add`, `cmd:scene.object_update` |
| `MAX_GROUND_OFFSET_M` | 64.0 | m, absolute | `SceneObject::ground_offset_m` validation |
| `MIN_PLACEMENT_SCALE` | 0.01 | dimensionless | `yaw_transform`, scatter `scale` range |
| `MAX_PLACEMENT_SCALE` | 100.0 | dimensionless | same |
| `MAX_DEPTH_BANDS` | 256 | bands | `cmd:scene.set_layers` |
| `MAX_BAND_NAME_BYTES` | 32 | bytes | `DepthBand::name` |
| `MAX_INSTANCES_PER_SET` | 65 536 | instances per `InstanceSet` | `instance_sets` (spatial-lod §5.1) |
| `MAX_NAME_BYTES` | 64 | bytes | `EnvName` |

## 2. Terrain

| Constant | Value | Unit | Enforced by |
|---|---|---|---|
| `MAX_TERRAINS_PER_SCENE` | 1 | terrains | `cmd:terrain.create` |
| `MIN_CELL_M` | 0.25 | m | `HeightField::cell_m` |
| `MAX_CELL_M` | 64.0 | m | same |
| `MAX_TERRAIN_SAMPLES` | 1 050 625 | samples (`1025 × 1025`) | `cmd:terrain.create` (authored grids), `terrain_build` |
| `MAX_HEIGHT_M` | 4096.0 | m, absolute | heights, `base_m`, `water_level_m`, sculpts |
| `MAX_HEIGHT_SCALE` | 4.0 | dimensionless | `ElevationSpec::height_scale` |
| `MAX_TERRAIN_LAYERS` | 16 | layers | `Terrain::layers` |
| `MAX_SCULPT_CELLS` | 65 536 | samples per `terrain.set_heights` | `cmd:terrain.set_heights` |
| `TERRAIN_BUILD_ROWS` | 64 | rows per job step | `JobKind::TerrainBuild` (model-terrain-biome §6.2) |

## 3. Climate, biomes and parameter fields

| Constant | Value | Unit | Enforced by |
|---|---|---|---|
| `MAX_BIOMES_PER_SCENE` | 64 | biomes | `cmd:biome.create` |
| `MAX_NOISE_OCTAVES` | 6 | octaves | `ParamField::Noise` |
| `MAX_NOISE_WAVELENGTH_M` | 4096.0 | m | `ParamField::Noise` (minimum 1.0 m) |
| `MAX_ELEVATION_ABS_M` | 4096.0 | m | `FieldRange` on elevation, `ParamField::Elevation` |

## 4. Scatter

| Constant | Value | Unit | Enforced by |
|---|---|---|---|
| `MAX_SCATTER_RULES_PER_SCENE` | 256 | rules | `cmd:scatter.rule_create` |
| `MAX_MEMBERS_PER_RULE` | 16 | members | `ScatterRule::members` |
| `MAX_BIOMES_PER_RULE` | 64 | biome ids | `ScatterRule::biomes` |
| `MAX_EXCLUSIONS_PER_RULE` | 16 | exclusions | `ScatterRule::exclusions` |
| `MIN_SPACING_M` | 0.05 | m | `Spacing::min_distance_m` |
| `MAX_SPACING_M` | 64.0 | m, and at most the tile side `T` | `Spacing::min_distance_m`; `scatter.rule_create`/`rule_update` and `scene.set_chunking` refuse `r > T` (`err:scatter.invalid_range`, `err:scene.chunking_invalid`; ADR-0709) |
| `MAX_CANDIDATE_BOUND` | `4(T + r)² / (π r²) <= MAX_CANDIDATES_PER_TILE` | candidates per tile, a validation inequality | `scatter.rule_create`, `rule_update`, `scene.set_chunking` (scatter §5 lemma, ADR-0709) |
| `MAX_CLUSTER_MEAN` | 64.0 | members | `Cluster::mean_size` |
| `MAX_CLUSTER_RADIUS_M` | 64.0 | m | `Cluster::radius_m` |
| `MAX_CLUSTER_CHILDREN` | 127 | children per parent, draw block bound | scatter §4.4 |
| `MAX_EXCLUSION_RADIUS_M` | 64.0 | m, and at most the tile side `T` | `ExclusionRule::radius_m` (`err:scatter.exclusion_invalid`; ADR-0709) |
| `BRIDSON_K` | 30 | candidates per active point | scatter §4.2 (fixed, not a user setting) |
| `MAX_CANDIDATES_PER_TILE` | 65 536 | candidates | scatter §4.2 |
| `MAX_TILE_ATTEMPTS` | 4 000 000 | Bridson attempts per tile | scatter §4.2 |
| `MAX_PLACEMENTS_PER_TILE` | 65 536 | final placements per tile | scatter §4.7 |
| `MEMBER_KEY_MAX_BYTES` | 34 | bytes, canonical encoding of a member `DerivationKey` | incremental §9; the bound: root variant varint 1 + `Id` 16, `node_path` length 1, `semantic_key` length 1 + `tile.ix.iz` at most 12 bytes (indices at most 511: extent 4096 m, tile 8 m), `ordinal` varint at most 3 (below 2^21, candidates at most 65 536) |
| `MAX_SCATTER_PLACEMENTS_PER_RULE` | 1 048 576 | final placements of one rule over the scene extent, after overrides | `scatter_set` (scatter-set.md §3, `err:scatter.placement_limit_exceeded`); the export bound of `export/generated-sources.md` §3 |
| `TILE_SIZES_M` | `{8, 16, 32, 64, 128}` | m | `TileSize` |
| `DEFAULT_TILE_M` | 32 | m | `ChunkConfig::default` |

## 5. LOD, culling and depth

| Constant | Value | Unit | Enforced by |
|---|---|---|---|
| `DEFAULT_LOD_THRESHOLDS_PX` | `[0.5, 4.0]` | canonical px at zoom 1 | `LodPolicy::default` |
| `MAX_LOD_THRESHOLD_PX` | 1024.0 | canonical px | `LodPolicy` validation |
| `MAX_WIND_SPEED_MPS` | 60.0 | m/s | `WindZone::speed_mps` |
| `MAX_GUST_PERIOD_S` | 600.0 | s | `WindZone::gust_period_s` |
| `MAX_TRIGGER_EVENT_BYTES` | 64 | bytes | `TriggerSpec::event` |
| `MAX_TRIGGER_HULL_VERTICES` | 32 | vertices | `TriggerSpec::volume` as a PHY `ConvexHull`: equal to PHY's `MAX_CONVEX_HULL_VERTICES` (physics/sim-state.md §8, ADR-0617), which is the authority; ENV cites it and does not set the value |
| `MAX_HEIGHTFIELD_CELLS` (PHY, cited, not redefined) | 262 144 | heightfield samples (`nx · nz`) of one terrain collider | physics/sim-state.md §8 is the authority. ENV does not define it; a terrain above it gives no collider in the sandbox input (interaction-physics §3) |

## 6. Compute and memory budgets (ENV share of PERF budgets)

| Constant | Value | Meaning |
|---|---|---|
| Tile candidate memory | `MAX_CANDIDATES_PER_TILE · 25 B` | at most 1.56 MiB per tile job (`ScatterCandidate` layout of incremental §9: index 4 B, position 16 B, parent 5 B) |
| Tile placement memory | `MAX_PLACEMENTS_PER_TILE · 139 B` | at most 8.69 MiB per tile result (`ScatterPlacement` layout of incremental §9: key 34 B (`MEMBER_KEY_MAX_BYTES`), transform 80 B, instance seed 8 B, member 1 B, fingerprint 16 B) |
| Terrain build memory | `9 · MAX_TERRAIN_SAMPLES` bytes | at most 9.02 MiB (`f64` slope and `u8` layer per sample, 9 B per sample, model-terrain-biome §6.1) |
| Instance set memory | `MAX_INSTANCES_PER_SET · 115 B` | at most 7.19 MiB per set (`InstanceSet` entry: `ObjectKey` variant 1 B and member key 34 B, transform 80 B) |

The byte figures are the layout sizes of incremental §9 (byte counts of the canonical layouts, exact); they are not
measured. Measured heap use is reported by the performance tests named in `performance.md`. The MiB values are the byte
counts divided by 2^20 and rounded to the nearest 0.01 MiB.

## 7. Limits table (names used by the decision tables)

The constants of sections 1 to 5 under the names that the decision tables, formula blocks and `Limits` fields of the commands and queries cite (ADR-1116). Each row states a value already given in the tables above; a name is global and its value is stated here once.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.env_band_name_max_bytes` | `32` | bytes | `REQ-ENV-085` |
| `limit.env_biomes_max` | `64` | biomes per scene | `REQ-ENV-026` |
| `limit.env_biomes_per_rule_max` | `64` | biome ids per rule | `REQ-ENV-041` |
| `limit.env_bridson_k` | `30` | candidates per active point | `REQ-ENV-045` |
| `limit.env_candidates_per_tile_max` | `65536` | candidates per tile | `REQ-ENV-052` |
| `limit.env_cluster_children_max` | `127` | children per parent | `REQ-ENV-047` |
| `limit.env_cluster_mean_max` | `64.0` | members | `REQ-ENV-047` |
| `limit.env_cluster_radius_max_m` | `64.0` | m | `REQ-ENV-047` |
| `limit.env_depth_bands_max` | `256` | bands | `REQ-ENV-085` |
| `limit.env_elevation_abs_max_m` | `4096.0` | m, absolute | `REQ-ENV-021` |
| `limit.env_exclusion_radius_max_m` | `64.0` | m | `REQ-ENV-050` |
| `limit.env_exclusions_max` | `16` | exclusions per rule | `REQ-ENV-050` |
| `limit.env_gust_period_max_s` | `600.0` | s | `REQ-ENV-104` |
| `limit.env_gust_period_min_s` | `0.1` | s | `REQ-ENV-104` |
| `limit.env_height_abs_max_m` | `4096.0` | m, absolute | `REQ-ENV-021` |
| `limit.env_interactive_max` | `4096` | objects with InteractiveSpec | `REQ-ENV-100` |
| `limit.env_lod_threshold_max_px` | `1024.0` | canonical px | `REQ-ENV-078` |
| `limit.env_member_key_max_bytes` | `34` | bytes, canonical encoding of a member `DerivationKey` | `REQ-ENV-067` |
| `limit.env_members_max` | `16` | members per rule | `REQ-ENV-051` |
| `limit.env_name_max_bytes` | `64` | bytes | `REQ-ENV-004` |
| `limit.env_placement_scale_max` | `100.0` | dimensionless | `REQ-ENV-041` |
| `limit.env_placement_scale_min` | `0.01` | dimensionless | `REQ-ENV-041` |
| `limit.env_scatter_rules_max` | `256` | rules per scene | `REQ-ENV-040` |
| `limit.env_scene_extent_max_m` | `4096.0` | m per side | `REQ-ENV-002` |
| `limit.env_scene_extent_min_m` | `8.0` | m per side | `REQ-ENV-002` |
| `limit.env_scene_lights_max` | `16` | light objects per scene | `REQ-ENV-090` |
| `limit.env_scene_objects_max` | `100000` | authored objects per scene | `REQ-ENV-005` |
| `limit.env_scene_overrides_max` | `200000` | entries of Scene::overrides | `REQ-ENV-062` |
| `limit.env_sculpt_cells_max` | `65536` | samples per terrain.set_heights | `REQ-ENV-024` |
| `limit.env_spacing_max_m` | `64.0` | m | `REQ-ENV-041` |
| `limit.env_spacing_min_m` | `0.05` | m | `REQ-ENV-041` |
| `limit.env_terrains_max` | `1` | terrains per scene | `REQ-ENV-020` |
| `limit.env_tile_attempts_max` | `4000000` | Bridson attempts per tile | `REQ-ENV-052` |
| `limit.env_tiles_max` | `65536` | tiles | `REQ-ENV-061` |
| `limit.env_wind_gust_octaves` | `2` | octaves | `REQ-ENV-104` |
| `limit.env_wind_gust_spatial_scale_m` | `20.0` | m | `REQ-ENV-104` |
| `limit.env_wind_speed_max_mps` | `60.0` | m/s | `REQ-ENV-104` |
| `limit.env_wind_zones_max` | `16` | zones per scene | `REQ-ENV-104` |

## 8. Limits of composition, tile layers, tile rules, editing and playback

Added by the scene slice. Every value is a hard bound checked by the command that creates the data (the error is `err:scene.limit_exceeded`, `err:tilelayer.limit_exceeded` or `err:tilerule.limit_exceeded` with `limit`, `value` and `max` in its details, unless the cited requirement names another code).

| Name | Value | Unit | Where |
|---|---|---|---|
| `MAX_PATH_SEGMENTS` | `8` | segments of an override path | `composition.md` §2 |
| `MAX_OVERLAY_ENTRIES` | `4096` | entries per overlay | `composition.md` §2 |
| `MAX_GROUP_DEPTH` | `16` | levels of `SceneObject.parent` | `composition.md` §3 |
| `MAX_NESTING_DEPTH` | `8` | levels of nested scenes and lineage | `composition.md` §5 |
| `MAX_RESOLVED_OBJECTS` | `1000000` | objects after resolution | `composition.md` §5 |
| `MAX_CUSTOM_PROPS` | `64` | custom properties per object or scene | `composition.md` §3 |
| `limit.env_tile_layers_max` | `64` | layers per scene | `tile-layers.md` §2 |
| `limit.env_layer_cells_max` | `4194304` | non-empty cells per layer | `tile-layers.md` §2 |
| `limit.env_layer_chunks_max` | `16384` | chunks per layer | `tile-layers.md` §2 |
| `MAX_CELL_COORD` | `32767` | absolute cell coordinate | `tile-layers.md` §2 |
| `limit.env_cell_edits_max` | `65536` | cell edits in one command | `tile-layers.md` §3 |
| `limit.env_kit_tiles_max` | `4096` | tiles per terrain set | `tile-rules.md` §1 |
| `limit.env_kit_rules_max` | `1024` | placement rules per kit | `tile-rules.md` §1 |
| `limit.env_tile_shapes_max` | `8` | collision shapes per tile | `tile-rules.md` §1 |
| `limit.env_tile_props_max` | `32` | properties per tile | `tile-rules.md` §1 |
| `MAX_SCENE_TRACKS` | `256` | tracks per timeline | `scene-playback.md` §2 |
| `limit.env_scene_markers_max` | `256` | markers per timeline | `scene-playback.md` §2 |
| `limit.env_timeline_duration_us_max` | `3600000000` | microseconds | `scene-playback.md` §2 |
| `limit.env_sequence_frames_max` | `4096` | frames of an exported sequence | `scene-playback.md` §4 |
