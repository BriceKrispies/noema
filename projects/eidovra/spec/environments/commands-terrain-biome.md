# Commands: terrain and biome

Owner: ENV. Namespaces `terrain` and `biome` (contracts §9.1). Payload enums `TerrainCommand` and `BiomeCommand`, reached
from `Command::Terrain` and `Command::Biome` (architecture/commands.md §1). Gates and shared rules: the end of
`commands-scene.md`.

### type:TerrainCommand — Payload enum of the `terrain` namespace

- **Owner:** ENV

```rust
pub enum TerrainCommand {
    Create     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, name: EnvName, source: TerrainSourceValue, elevation: ElevationSpec, cliffs: CliffRule, layers: Vec<TerrainLayer>, water_level_m: Option<f64> },
    Update     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, value: TerrainValue },
    Delete     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain> },
    SetHeights { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, rect: SampleRect, heights: Vec<f64> },
}

/// Source of a terrain on creation. `Authored` carries the whole grid; `Generated` names a terrain-formation instance and
/// the grid parameters its plan declares (`model-terrain-biome.md` §2, ADR-0712).
pub enum TerrainSourceValue {
    Authored { grid: HeightField },
    Generated { instance: Id<GeneratorInstance>, footprint: Aabb2, size: u32 },
}

/// Writable fields of a terrain (everything except `id` and `source`).
pub struct TerrainValue {
    pub name: EnvName,
    pub elevation: ElevationSpec,
    pub cliffs: CliffRule,
    pub layers: Vec<TerrainLayer>,
    pub water_level_m: Option<f64>,
}

/// Half-open rectangle of sample indices: `[ix0, ix1) × [iz0, iz1)`.
pub struct SampleRect { pub ix0: u32, pub iz0: u32, pub ix1: u32, pub iz1: u32 }

pub enum BiomeCommand {
    Create { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, value: BiomeValue },
    Update { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, biome: Id<Biome>, value: BiomeValue },
    Delete { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, biome: Id<Biome> },
}

/// Writable fields of a biome (`model-terrain-biome.md` §3 `type:Biome`).
pub struct BiomeValue {
    pub name: EnvName,
    pub priority: u16,
    pub elevation_m: FieldRange,
    pub slope_rad: FieldRange,
    pub moisture: FieldRange,
    pub temperature: FieldRange,
}
```


### Decision table vocabulary

The remaining predicates and state functions of the tables of this file are declared by signature only; each is named by the section it serves and is defined by the Algorithm or the cited section of that unit (the parameter types are given as `any` where the specification states no type name).

```noema env.commands_terrain_biome_vocabulary
def biome.created :: app_state -> replica_id -> id(document) -> id(scene) -> biome_value -> app_state.
def biome.removed :: app_state -> id(document) -> id(scene) -> id(biome) -> app_state.
def biome.replaced :: app_state -> id(document) -> id(scene) -> id(biome) -> biome_value -> app_state.
def env.any_rule_names_biomes :: any -> bool.
def env.biome_name_taken :: any -> any -> any -> bool.
def env.elevation_ok :: elevation_spec -> bool.
def env.layer_material_missing :: any -> any -> bool.
def env.rect_cells :: any -> any.
def env.rect_empty :: sample_rect -> bool.
def env.rect_outside_grid :: any -> any -> bool.
def env.rules_naming_biome :: any -> any -> any.
def env.source_instance_missing :: app_state -> id(document) -> terrain_source_value -> bool.
def env.terrain_base_layer_ok :: any -> bool.
def env.terrain_cliff_layer_ok :: any -> any -> bool.
def env.terrain_created :: any -> any -> any -> any -> any -> any -> any -> any -> any -> any -> app_state.
def env.terrain_grid_ok :: app_state -> id(document) -> id(scene) -> terrain_source_value -> bool.
def env.terrain_inside_extent :: app_state -> id(document) -> id(scene) -> terrain_source_value -> bool.
def env.terrain_layers_ok :: any -> bool.
def env.terrain_removed :: app_state -> id(document) -> id(scene) -> id(terrain) -> app_state.
def env.terrain_replaced :: app_state -> id(document) -> id(scene) -> id(terrain) -> terrain_value -> app_state.
def env.terrain_sculpted :: any -> any -> any -> any -> any -> any -> app_state.
def env.terrain_source_mismatch :: app_state -> id(document) -> terrain_source_value -> bool.
def env.terrain_values_finite :: any -> any -> any -> any -> bool.
def env.water_level_bad :: option(f64) -> bool.
```

## 1. Terrain commands

### cmd:terrain.create — Create the scene terrain

- **Satisfies:** REQ-ENV-020, REQ-ENV-021, REQ-ENV-022
- **Gating:** REQ-ENV-020, REQ-ENV-021, REQ-ENV-022, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-ENV-068
- **Effects:** eff:Emit
- **Limits:** limit.env_terrains_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, name: EnvName, source: TerrainSourceValue, elevation: ElevationSpec, cliffs: CliffRule, layers: [TerrainLayer], water_level_m: Option<f64> }`
- **Result:** `Id<Terrain>`.
- **Errors:** `err:scene.not_found`, `err:scene.limit_exceeded` (a second terrain; v1 allows one, `MAX_TERRAINS_PER_SCENE = 1`), `err:terrain.invalid_grid`, `err:terrain.non_finite`, `err:terrain.outside_extent`, `err:terrain.layer_invalid`, `err:terrain.base_layer_invalid`, `err:terrain.cliff_layer_invalid`, `err:terrain.source_mismatch`, `err:terrain.elevation_invalid`, `err:material.not_found` (a layer material is not in the project library, ART), `err:generator.instance_not_found`, `err:validate.id_exhausted`, `err:validate.invalid_name`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step removes the terrain.
- **Surfaces:** MCP `terrain_create`; CLI `eidovra terrain create`; UI: `ui:menu.scene.terrain` (form) is the surface of this command; `ui:panel.terrain` shows the terrain once it exists (panel-registry §1.6).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `map.size(terrains(env.scene(State, Document, Scene))) >= limit.env_terrains_max` | `err:scene.limit_exceeded` | `REQ-ENV-020` |
| 5 | `\+ env.terrain_grid_ok(State, Document, Scene, Source)` | `err:terrain.invalid_grid` | `REQ-ENV-021`, `REQ-ENV-022` |
| 6 | `\+ env.terrain_values_finite(Elevation, Cliffs, Layers, WaterLevelM)` | `err:terrain.non_finite` | `REQ-ENV-021` |
| 7 | `\+ env.terrain_inside_extent(State, Document, Scene, Source)` | `err:terrain.outside_extent` | `REQ-ENV-022` |
| 8 | `\+ env.terrain_layers_ok(Layers)` | `err:terrain.layer_invalid` | `REQ-ENV-021` |
| 9 | `\+ env.terrain_base_layer_ok(Layers)` | `err:terrain.base_layer_invalid` | `REQ-ENV-021` |
| 10 | `\+ env.terrain_cliff_layer_ok(Cliffs, Layers)` | `err:terrain.cliff_layer_invalid` | `REQ-ENV-021` |
| 11 | `env.terrain_source_mismatch(State, Document, Source)` | `err:terrain.source_mismatch` | `REQ-ENV-022` |
| 12 | `(\+ env.elevation_ok(Elevation)) or env.water_level_bad(WaterLevelM)` | `err:terrain.elevation_invalid` | `REQ-ENV-021` |
| 13 | `env.layer_material_missing(State, Layers)` | `err:material.not_found` | `REQ-ENV-021` |
| 14 | `env.source_instance_missing(State, Document, Source)` | `err:generator.instance_not_found` | `REQ-ENV-022` |
| 15 | `env.ids_exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-ENV-020`, `ADR-0201` |
| 16 | `\+ env.name_ok(Name)` | `err:validate.invalid_name` | `REQ-ENV-020` |
| 17 | `true` | `ok(env.terrain_created(State, Replica, Document, Scene, Name, Source, Elevation, Cliffs, Layers, WaterLevelM), env.created_id(State, Replica), [Emit(scene.changed(Document, Scene, [d]))])` | `REQ-ENV-020`, `REQ-ENV-021`, `REQ-ENV-022` |

The rows follow the order of the `Errors` line after the gates, so the first failing row decides. A second terrain is `err:scene.limit_exceeded` (`MAX_TERRAINS_PER_SCENE = 1`). The Algorithm says which checks belong to the source variant: for `Authored`, the grid rules of `model-terrain-biome.md` section 2; for `Generated`, the instance is a terrain-formation plan, its declared `size` and footprint equal the payload, the footprint is square and inside the extent, and `cell_m` is in range. The water level is finite and within `limit.env_height_abs_max_m` in absolute value. When a `Generated` source fails several of its checks, the first failing row of rows 5, 7 and 11 decides, in that order (`err:terrain.invalid_grid`, `err:terrain.outside_extent`, `err:terrain.source_mismatch`). A non-finite elevation or water level is `err:terrain.non_finite` (row 6), before the range check of row 12.

Algorithm: gates; validate the source. For `Authored`, the grid rules of `model-terrain-biome.md` §2. For `Generated`, the
instance is read as document data: it must be a terrain-formation plan (`err:terrain.source_mismatch` otherwise), its
declared `size` and footprint must equal the payload (`err:terrain.source_mismatch`), the footprint must be square and
inside the extent (`err:terrain.outside_extent`), and `cell_m` must be in range (`err:terrain.invalid_grid`). No generator is
evaluated and no derived value is read, so the result does not depend on the derived store (REQ-ENV-068). Then validate
`elevation` (`base_m`, `height_scale` ranges), `cliffs`, `layers`, `water_level_m` (finite, within ±4096);
`id = alloc_authored::<Terrain>`; insert into `scene.terrains`; mark class D for the whole footprint (incremental §6);
validate.

### cmd:terrain.update — Replace terrain values (not the grid)

- **Satisfies:** REQ-ENV-021, REQ-ENV-023
- **Gating:** REQ-ENV-021, REQ-ENV-023, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-146, REQ-UI-875, REQ-UI-876
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, value: TerrainValue }`
- **Result:** `TerrainValue`.
- **Errors:** `err:scene.not_found`, `err:terrain.not_found`, `err:terrain.elevation_invalid`, `err:terrain.layer_invalid`, `err:terrain.base_layer_invalid`, `err:terrain.cliff_layer_invalid`, `err:terrain.non_finite`, `err:material.not_found` (a layer material, ART), `err:validate.invalid_name`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old values.
- **Surfaces:** MCP `terrain_update`; CLI `eidovra terrain update`; UI: `ui:control.terrain.elevation`, `ui:control.terrain.cliffs`, `ui:control.terrain.layers` and `ui:control.terrain.water_level` of `ui:panel.terrain` (panel-registry §1.6); each edit sends the whole `TerrainValue`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(terrains(env.scene(State, Document, Scene)), Terrain)` | `err:terrain.not_found` | `REQ-ENV-020` |
| 5 | `(\+ env.elevation_ok(elevation(Value))) or env.water_level_bad(water_level_m(Value))` | `err:terrain.elevation_invalid` | `REQ-ENV-021` |
| 6 | `\+ env.terrain_layers_ok(layers(Value))` | `err:terrain.layer_invalid` | `REQ-ENV-021` |
| 7 | `\+ env.terrain_base_layer_ok(layers(Value))` | `err:terrain.base_layer_invalid` | `REQ-ENV-021` |
| 8 | `\+ env.terrain_cliff_layer_ok(cliffs(Value), layers(Value))` | `err:terrain.cliff_layer_invalid` | `REQ-ENV-021` |
| 9 | `\+ env.terrain_values_finite(elevation(Value), cliffs(Value), layers(Value), water_level_m(Value))` | `err:terrain.non_finite` | `REQ-ENV-021` |
| 10 | `env.layer_material_missing(State, layers(Value))` | `err:material.not_found` | `REQ-ENV-021` |
| 11 | `\+ env.name_ok(name(Value))` | `err:validate.invalid_name` | `REQ-ENV-023` |
| 12 | `elevation(map.get(terrains(env.scene(State, Document, Scene)), Terrain)) \== elevation(Value) and water_level_m(map.get(terrains(env.scene(State, Document, Scene)), Terrain)) \== water_level_m(Value)` | `ok(env.terrain_replaced(State, Document, Scene, Terrain, Value), Value, [Emit(scene.changed(Document, Scene, [d, g]))])` | `REQ-ENV-023` |
| 13 | `elevation(map.get(terrains(env.scene(State, Document, Scene)), Terrain)) \== elevation(Value)` | `ok(env.terrain_replaced(State, Document, Scene, Terrain, Value), Value, [Emit(scene.changed(Document, Scene, [d]))])` | `REQ-ENV-023` |
| 14 | `water_level_m(map.get(terrains(env.scene(State, Document, Scene)), Terrain)) \== water_level_m(Value)` | `ok(env.terrain_replaced(State, Document, Scene, Terrain, Value), Value, [Emit(scene.changed(Document, Scene, [g]))])` | `REQ-ENV-023` |
| 15 | `true` | `ok(env.terrain_replaced(State, Document, Scene, Terrain, Value), Value, [Emit(scene.changed(Document, Scene, [e]))])` | `REQ-ENV-023` |

Rows 12 to 15 are the success rows by class (`incremental.md` section 6): D over the whole footprint when `elevation` changed and G for the rules with `allow_submerged = false` when `water_level_m` changed (both apply when both changed), and E when only `layers`, `cliffs` or the name changed. The rows keep the order of the `Errors` line, which puts `err:terrain.non_finite` after the range errors.

Incremental class (incremental §6): D (whole footprint) when `elevation` changed; G for the rules with `allow_submerged = false`
when `water_level_m` changed; E when only `layers`, `cliffs` or the name changed.

### cmd:terrain.set_heights — Sculpt a rectangle of an authored grid

- **Satisfies:** REQ-ENV-024
- **Gating:** REQ-ENV-024, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-PERF-053, REQ-UI-146, REQ-UI-876
- **Effects:** eff:Emit
- **Limits:** limit.env_sculpt_cells_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, rect: SampleRect, heights: [f64] }`
- **Result:** `SampleRect`, the written rectangle.
- **Errors:** `err:scene.not_found`, `err:terrain.not_found`, `err:terrain.not_authored` (the source is `Generated`), `err:terrain.region_out_of_grid` (rect outside `[0, nx) × [0, nz)` or empty), `err:terrain.sculpt_too_large` (cells above `MAX_SCULPT_CELLS = 65 536`), `err:terrain.heights_length` (`heights.len() != cells`), `err:terrain.non_finite`, `err:terrain.height_out_of_range` (`|h| > 4096`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old samples of the rectangle.
- **Surfaces:** MCP `terrain_set_heights`; CLI `eidovra terrain set-heights`; UI: `ui:control.terrain.sculpt` (via the form, panel or submenu it opens) (toggle) and `ui:control.terrain.brush` of `ui:panel.terrain`; one sculpt stroke sends one command with a self-contained payload (panel-registry §1.6).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(terrains(env.scene(State, Document, Scene)), Terrain)` | `err:terrain.not_found` | `REQ-ENV-024` |
| 5 | `is_generated(source(map.get(terrains(env.scene(State, Document, Scene)), Terrain)))` | `err:terrain.not_authored` | `REQ-ENV-024` |
| 6 | `env.rect_empty(Rect) or env.rect_outside_grid(Rect, source(map.get(terrains(env.scene(State, Document, Scene)), Terrain)))` | `err:terrain.region_out_of_grid` | `REQ-ENV-024` |
| 7 | `env.rect_cells(Rect) > limit.env_sculpt_cells_max` | `err:terrain.sculpt_too_large` | `REQ-ENV-024` |
| 8 | `array.len(Heights) \== env.rect_cells(Rect)` | `err:terrain.heights_length` | `REQ-ENV-024` |
| 9 | `array.any(Heights, env.not_finite)` | `err:terrain.non_finite` | `REQ-ENV-024` |
| 10 | `array.any(Heights, env.abs_above_height_max)` | `err:terrain.height_out_of_range` | `REQ-ENV-024` |
| 11 | `true` | `ok(env.terrain_sculpted(State, Document, Scene, Terrain, Rect, Heights), Rect, [Emit(scene.changed(Document, Scene, [d]))])` | `REQ-ENV-024` |

An absent scene is `err:scene.not_found` (row 3), as in the other commands of the namespace; a scene that does not hold the terrain is `err:terrain.not_found` (row 4). Rows 9 and 10 test the written values, after the target and rectangle checks of rows 3 to 8; `env.abs_above_height_max(H)` is `abs(H) > limit.env_height_abs_max_m`, the rule `|h| > 4096` of the `Errors` line, and `env.rect_cells(Rect)` is `(ix1 - ix0) * (iz1 - iz0)` (half-open rectangle, `SampleRect`).

Writes only the rectangle. Class D with `R` the rectangle (incremental §5).

### cmd:terrain.delete — Delete the terrain

- **Satisfies:** REQ-ENV-020
- **Gating:** REQ-ENV-020, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-146, REQ-UI-875
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, confirm_lose: u32 }`, where `confirm_lose` is the number of authored height samples plus stored terrain fields (elevation, cliff, layer and water-level entries) that the dry run reports for the same state.
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:terrain.not_found`, `err:scene.not_found`, `err:destructive.confirm_mismatch` (details `expected`, `actual`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the terrain with its fields and its authored height samples.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always; removes the terrain, its fields and its hand-painted edits (the authored height samples); the dry run reports the counts by kind (samples, fields) and the ids in ascending order. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Surfaces:** MCP `terrain_delete`; CLI `eidovra terrain delete`; UI: `ui:control.terrain.delete` of `ui:panel.terrain` (panel-registry §1.6), whose Confirm modal shows the dry-run count before the Delete button is enabled.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `scene.exists(State, Document, Scene) and (\+ map.has(terrains(env.scene(State, Document, Scene)), Terrain))` | `err:terrain.not_found` | `REQ-ENV-020` |
| 4 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 5 | `ConfirmLose \== destructive.dry_run_count(State, Document, Scene, Terrain)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 6 | `true` | `ok(env.terrain_removed(State, Document, Scene, Terrain), None(), [Emit(scene.changed(Document, Scene, [d]))])` | `REQ-ENV-020` |

Removing the terrain is allowed. Scatter rules then see no terrain (`model-terrain-biome.md` §5), and ground-snapped objects use
their stored height (`model-scene.md`, "Effective height"). The rule set is unchanged. Class D over the whole footprint
(incremental §5).

## 2. Biome commands

### cmd:biome.create — Create a biome

- **Satisfies:** REQ-ENV-026, REQ-ENV-027
- **Gating:** REQ-ENV-026, REQ-ENV-027, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** limit.env_biomes_max, limit.env_elevation_abs_max_m
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, value: BiomeValue }`
- **Result:** `Id<Biome>`.
- **Errors:** `err:scene.not_found`, `err:biome.name_taken`, `err:biome.invalid_range`, `err:biome.limit_exceeded`, `err:validate.invalid_name`, `err:validate.id_exhausted`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step removes the biome.
- **Surfaces:** MCP `biome_create`; CLI `eidovra biome create`; UI: `ui:menu.scene.biome`; the `+ biome` control of `ui:panel.biomes` (panels/biomes.md).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `env.biome_name_taken(env.scene(State, Document, Scene), name(Value), None())` | `err:biome.name_taken` | `REQ-ENV-026` |
| 5 | `\+ biome.ranges_ok(Value)` | `err:biome.invalid_range` | `REQ-ENV-027` |
| 6 | `map.size(biomes(env.scene(State, Document, Scene))) >= limit.env_biomes_max` | `err:biome.limit_exceeded` | `REQ-ENV-027` |
| 7 | `\+ env.name_ok(name(Value))` | `err:validate.invalid_name` | `REQ-ENV-026` |
| 8 | `env.ids_exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-ENV-026`, `ADR-0201` |
| 9 | `env.any_rule_names_biomes(env.scene(State, Document, Scene))` | `ok(biome.created(State, Replica, Document, Scene, Value), env.created_id(State, Replica), [Emit(scene.changed(Document, Scene, [g]))])` | `REQ-ENV-026`, `REQ-ENV-028` |
| 10 | `true` | `ok(biome.created(State, Replica, Document, Scene, Value), env.created_id(State, Replica), [])` | `REQ-ENV-026` |

Class G applies when a rule's `biomes` list is non-empty, because `biome_at` consults the whole biome table (`incremental.md` section 6); otherwise the class is none and no `scene.changed` event is emitted. `biome.ranges_ok` is written in the block of this file.

```noema biome.validation
def biome.field_range_ok :: field_range -> f64 -> f64 -> bool.
biome.field_range_ok(R, Lo, Hi) :=
    f64.finite(field_range.min(R)) and f64.finite(field_range.max(R))
    and Lo =< field_range.min(R) and field_range.min(R) =< field_range.max(R) and field_range.max(R) =< Hi.

def biome.ranges_ok :: biome_value -> bool.
biome.ranges_ok(V) :=
    biome.field_range_ok(elevation_m(V), 0.0 - limit.env_elevation_abs_max_m, limit.env_elevation_abs_max_m)
    and biome.field_range_ok(slope_rad(V), 0.0, math.pi / 2.0)
    and biome.field_range_ok(moisture(V), 0.0, 1.0)
    and biome.field_range_ok(temperature(V), 0.0, 1.0).
```

`biome.ranges_ok` is the first row of the validation summary of `model-terrain-biome.md` section 4 with the domains of `type:Biome`; comparisons are on `f64` values and `math.pi / 2.0` is the `f64` quotient of the nearest `f64` to pi by 2.0, which is exact.

Class G for every rule whose `biomes` list is non-empty, because `biome_at` (model-terrain-biome §3.1) consults the whole biome
table; no rule is affected when no rule names a biome list.

### cmd:biome.update — Replace a biome

- **Satisfies:** REQ-ENV-026, REQ-ENV-028
- **Gating:** REQ-ENV-026, REQ-ENV-028, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-811
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, biome: Id<Biome>, value: BiomeValue }`
- **Result:** `BiomeValue`.
- **Errors:** `err:scene.not_found`, `err:biome.not_found`, `err:biome.name_taken`, `err:biome.invalid_range`, `err:validate.invalid_name`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old value.
- **Surfaces:** MCP `biome_update`; CLI `eidovra biome update`; UI: the field controls of `ui:panel.biomes` (one command per field edit, panels/biomes.md).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(biomes(env.scene(State, Document, Scene)), Biome)` | `err:biome.not_found` | `REQ-ENV-026` |
| 5 | `env.biome_name_taken(env.scene(State, Document, Scene), name(Value), Some(Biome))` | `err:biome.name_taken` | `REQ-ENV-026` |
| 6 | `\+ biome.ranges_ok(Value)` | `err:biome.invalid_range` | `REQ-ENV-027` |
| 7 | `\+ env.name_ok(name(Value))` | `err:validate.invalid_name` | `REQ-ENV-026` |
| 8 | `biome.matching_fields_changed(map.get(biomes(env.scene(State, Document, Scene)), Biome), Value)` | `ok(biome.replaced(State, Document, Scene, Biome, Value), Value, [Emit(scene.changed(Document, Scene, [g]))])` | `REQ-ENV-028` |
| 9 | `true` | `ok(biome.replaced(State, Document, Scene, Biome, Value), Value, [Emit(scene.changed(Document, Scene, [e]))])` | `REQ-ENV-028` |

`biome.matching_fields_changed(Old, New)` holds when `priority`, `elevation_m`, `slope_rad`, `moisture` or `temperature` differ (dominance depends on priority, `model-terrain-biome.md` section 3.1). Row 9 is class E: the name changed and no matching field did (the class of a value that changes nothing is the same row).

```noema biome.update_defs
def biome.matching_fields_changed :: biome -> biome_value -> bool.
biome.matching_fields_changed(Old, New) :=
    priority(Old) \== priority(New) or elevation_m(Old) \== elevation_m(New) or slope_rad(Old) \== slope_rad(New)
    or moisture(Old) \== moisture(New) or temperature(Old) \== temperature(New).
```

Class G for every rule with a non-empty `biomes` list when `priority` or a filter field (`elevation_m`, `slope_rad`,
`moisture`, `temperature`) changed, because dominance depends on priority (model-terrain-biome §3.1). Class E when only
the name changed.

### cmd:biome.delete — Delete a biome

- **Satisfies:** REQ-ENV-026
- **Gating:** REQ-ENV-026, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, biome: Id<Biome> }`
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:scene.not_found`, `err:biome.not_found`, `err:biome.in_use` (`details.referrers`: scatter rules whose `biomes` list names the biome, DATA-style `Reject`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the biome.
- **Surfaces:** MCP `biome_delete`; CLI `eidovra biome delete`; UI: the `del` control of `ui:panel.biomes` (after confirmation).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(biomes(env.scene(State, Document, Scene)), Biome)` | `err:biome.not_found` | `REQ-ENV-026` |
| 5 | `env.rules_naming_biome(env.scene(State, Document, Scene), Biome) \== []` | `err:biome.in_use` | `REQ-ENV-026` |
| 6 | `env.any_rule_names_biomes(env.scene(State, Document, Scene))` | `ok(biome.removed(State, Document, Scene, Biome), None(), [Emit(scene.changed(Document, Scene, [g]))])` | `REQ-ENV-026`, `REQ-ENV-028` |
| 7 | `true` | `ok(biome.removed(State, Document, Scene, Biome), None(), [])` | `REQ-ENV-026` |

Class G applies when a rule's `biomes` list is non-empty (the biome table changes), as for `cmd:biome.create`; otherwise class none and the history entry only.

Class G for every rule with a non-empty `biomes` list (the biome table changes), as for `biome.create`.

## 3. Queries

Queries of these namespaces are in `queries.md`: `qry:terrain.sample` and `qry:biome.evaluate`.

## 4. Requirements anchors

Each command above satisfies the requirements named in its `Satisfies` field (`requirements-terrain-biome.md`, and the
model and interaction files). Field-level validation shared by every command is `REQ-ENV-004`.
