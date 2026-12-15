# Commands: scene and scene objects

Owner: ENV. Namespace `scene` (contracts §9.1). The payload enum is `SceneCommand`, reached from `Command::Scene`
(architecture/commands.md §1). Shared gates and rules of every ENV command are in the "Shared rules" section at the end of this file. Commands
emit effects only as follows. The `Emit` events are one `scene.changed` per command that has an edit class and, for
`cmd:scene.report_triggers` only, one `evt:scene.trigger_entered` per trigger entry it is given. The transition appends one history entry for the document of a success row of a command that changes the document (ADR-1171, decision D1).

### type:SceneCommand — Payload enum of the `scene` namespace

- **Owner:** ENV

```rust
pub enum SceneCommand {
    Create       { project: Id<Project>, document: Id<Document>, name: EnvName, extent: Aabb2, seed: Seed, chunking: ChunkConfig, lod: LodPolicy, layers: LayerPartition },
    Rename       { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, name: EnvName },
    SetExtent    { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, extent: Aabb2 },
    SetSeed      { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, seed: Seed },
    SetClimate   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, climate: Climate },
    SetAtmosphere{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, atmosphere: SceneAtmosphere },
    SetLayers    { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layers: LayerPartition },
    SetChunking  { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, chunking: ChunkConfig },
    SetLod       { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, lod: LodPolicy },
    SetWind      { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, wind: Vec<WindZone> },
    ObjectAdd    { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: SceneObjectValue },
    ObjectUpdate { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, value: SceneObjectValue },
    ObjectDelete { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject> },
    ObjectDuplicate { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, name: EnvName, offset: Vec3 },
    ObjectMove   { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, index: u32 },
    Delete       { project: Id<Project>, document: Id<Document>, scene: Id<Scene> },
    ReportTriggers { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, triggers: Vec<TriggerEntry> },
}

/// The writable fields of a `SceneObject` (everything except `id`).
pub struct SceneObjectValue {
    pub name: EnvName,
    pub kind: SceneObjectKind,                  // model-scene §3.x: a placement or a light
    pub transform: Transform,
    pub ground_snap: bool,
    pub ground_offset_m: f64,
    pub seed: Seed,
    pub visible: bool,
    pub band_override: Option<SmolStr>,
    pub collider: Option<Collider>,
    pub interactive: Option<InteractiveSpec>,
}
```

Payload rules: every field is required (DATA `commands-asset.md` and `operations.md` §1.1). `ObjectUpdate` replaces the whole value,
so the caller reads the object with `qry:scene.inspect_object` first; there is no partial update. `Vec3` in
`ObjectDuplicate::offset` is in metres.


### Decision table vocabulary

```noema env.scene_commands
def scene.vacant :: id(scene) -> scene.
scene.vacant(Sc) :=
    Scene(Sc, EnvName(""), Aabb2(Vec2(0.0, 0.0), Vec2(0.0, 0.0)), Seed(0), map.empty(), map.empty(), map.empty(), map.empty(), [], map.empty(),
          Climate(Constant(0.5), Constant(0.5)), SceneAtmosphere(map.empty(), None()), LayerPartition([]),
          ChunkConfig(M8(), 65536), LodPolicy(Exact(), [0.5, 4.0]), [], None()).

def env.scene :: app_state -> id(document) -> id(scene) -> scene.
env.scene(State, Document, Scene) :=
    case(scene.lookup(State, Document, Scene), [ Some(X) => X, None() => scene.vacant(Scene) ]).

def env.tile_m :: tile_size -> f64.
env.tile_m(M8()) := 8.0.
env.tile_m(M16()) := 16.0.
env.tile_m(M32()) := 32.0.
env.tile_m(M64()) := 64.0.
env.tile_m(M128()) := 128.0.

def env.is_lower :: u64 -> bool.
env.is_lower(B) := B >= 97 and B =< 122.

def env.is_digit :: u64 -> bool.
env.is_digit(B) := B >= 48 and B =< 57.
```

The remaining predicates and state functions of the tables of this file are declared by signature only; each is named by the section it serves and is defined by the Algorithm or the cited section of that unit (the parameter types are given as `any` where the specification states no type name).

```noema env.commands_scene_vocabulary
def env.band_override_missing :: any -> any -> bool.
def env.climate_valid :: climate -> bool.
def env.content_asset_missing :: any -> any -> any -> bool.
def env.content_instance_missing :: any -> any -> any -> bool.
def env.created_id :: any -> any -> any.
def env.duplicate_value :: any -> any -> any -> any.
def env.export_profiles_naming :: any -> any -> any.
def env.first_unknown_trigger :: any -> any -> any.
def env.ground_offset_ok :: any -> bool.
def env.haze_band_missing :: any -> any -> bool.
def env.haze_invalid :: scene_atmosphere -> bool.
def env.haze_names_missing_band :: any -> any -> bool.
def env.haze_ramp_missing :: app_state -> scene_atmosphere -> bool.
def env.ids_exhausted :: any -> any -> any -> bool.
def env.interactive_count :: any -> any.
def env.interactive_invalid :: any -> bool.
def env.is_light :: any -> bool.
def env.kind_mismatch :: app_state -> id(document) -> scene_object_value -> bool.
def env.landmark_too_small :: app_state -> id(document) -> scene_object_value -> bool.
def env.light_count :: any -> any.
def env.light_invalid :: any -> bool.
def env.name_ok :: env_name -> bool.
def env.object_added :: app_state -> replica_id -> id(document) -> id(scene) -> scene_object_value -> app_state.
def env.object_duplicated :: app_state -> replica_id -> id(document) -> id(scene) -> id(scene_object) -> env_name -> vec3 -> app_state.
def env.object_limit_exceeded :: any -> any -> bool.
def env.object_removed :: app_state -> id(document) -> id(scene) -> id(scene_object) -> app_state.
def env.object_replaced :: app_state -> id(document) -> id(scene) -> id(scene_object) -> scene_object_value -> app_state.
def env.outside_extent :: any -> any -> bool.
def env.outside_new_extent :: any -> any -> bool.
def env.override_band_missing :: any -> any -> bool.
def env.rule_violates_chunking :: any -> any -> bool.
def env.scene_created :: app_state -> replica_id -> id(document) -> env_name -> aabb2 -> seed -> chunk_config -> lod_policy -> layer_partition -> app_state.
def env.scene_name_taken :: any -> any -> any -> any -> bool.
def env.scene_removed :: app_state -> id(document) -> id(scene) -> app_state.
def env.scene_with_atmosphere :: app_state -> id(document) -> id(scene) -> scene_atmosphere -> app_state.
def env.scene_with_chunking :: app_state -> id(document) -> id(scene) -> chunk_config -> app_state.
def env.scene_with_climate :: app_state -> id(document) -> id(scene) -> climate -> app_state.
def env.scene_with_extent :: app_state -> id(document) -> id(scene) -> aabb2 -> app_state.
def env.scene_with_layers :: app_state -> id(document) -> id(scene) -> layer_partition -> app_state.
def env.scene_with_lod :: app_state -> id(document) -> id(scene) -> lod_policy -> app_state.
def env.scene_with_name :: app_state -> id(document) -> id(scene) -> env_name -> app_state.
def env.scene_with_order :: any -> any -> any -> any -> app_state.
def env.scene_with_seed :: app_state -> id(document) -> id(scene) -> seed -> app_state.
def env.scene_with_wind :: any -> any -> any -> any -> app_state.
def env.transform_ok :: any -> bool.
def env.update_class_a :: any -> any -> any -> bool.
def env.update_class_b :: any -> any -> any -> bool.
def env.water_level_mismatch :: app_state -> id(document) -> id(scene) -> scene_object_value -> bool.
```

## Commands

### cmd:scene.create — Create a scene

- **Satisfies:** REQ-ENV-001, REQ-ENV-002, REQ-ENV-003
- **Gating:** REQ-ENV-001, REQ-ENV-002, REQ-ENV-003, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** none
- **Limits:** limit.env_depth_bands_max, limit.env_name_max_bytes, limit.env_scene_extent_max_m, limit.env_scene_extent_min_m, limit.env_tiles_max
- **Generator:** gen.SceneCreate
- **Payload:** `{ project: Id<Project>, document: Id<Document>, name: EnvName, extent: Aabb2, seed: Seed, chunking: ChunkConfig, lod: LodPolicy, layers: LayerPartition }`
- **Result:** `Id<Scene>`, an authored id allocated by DATA (`alloc_authored::<Scene>`).
- **Errors:** `err:validate.project_not_open`, `err:document.not_found`, `err:scene.name_taken`, `err:scene.invalid_extent`, `err:scene.lod_invalid`, `err:scene.layer_invalid`, `err:scene.layer_gap`, `err:scene.limit_exceeded`, `err:validate.id_exhausted`, `err:validate.invalid_name`
- **Undo:** One undo step restores the document without the scene. Counters are not restored (REQ-DATA-028).
- **Surfaces:** MCP tool `scene_create`; CLI `eidovra scene create`; UI: `ui:menu.scene.new`; the New scene entry of the `+` menu of `ui:panel.project_explorer` (panels/project-explorer.md).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ env.name_ok(Name)` | `err:validate.invalid_name` | `REQ-ENV-001` |
| 4 | `\+ env.extent_ok(Extent)` | `err:scene.invalid_extent` | `REQ-ENV-002` |
| 5 | `env.tiles(Extent, env.tile_m(tile_m(Chunking))) > max_tiles(Chunking)` | `err:scene.limit_exceeded` | `REQ-ENV-061` |
| 6 | `\+ env.lod_valid(Lod)` | `err:scene.lod_invalid` | `REQ-ENV-077` |
| 7 | `(array.len(bands(Layers)) > limit.env_depth_bands_max) or (\+ env.layers_valid(Layers))` | `err:scene.layer_invalid` | `REQ-ENV-085` |
| 8 | `\+ env.layers_contiguous(Layers)` | `err:scene.layer_gap` | `REQ-ENV-085` |
| 9 | `env.scene_name_taken(State, Document, Name, None())` | `err:scene.name_taken` | `REQ-ENV-001` |
| 10 | `env.ids_exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-ENV-001`, `ADR-0201` |
| 11 | `true` | `ok(env.scene_created(State, Replica, Document, Name, Extent, Seed, Chunking, Lod, Layers), env.created_id(State, Replica), [])` | `REQ-ENV-001`, `REQ-ENV-003` |

The rows follow the numbered steps of the Algorithm (gates, name, extent, tiles, LOD policy, partition, name uniqueness). A row is tested only when every row above it failed to match, so the first failing step decides. `Replica` is the replica of the command envelope, as in `cmd:sprite.create`. Row 5 compares the tile count of `tile_counts` (incremental.md section 2) with the stored `max_tiles` of the payload, as step 3 states; the global bound `limit.env_tiles_max` is the upper bound of `max_tiles` itself. Step 7 (validation, REQ-ENV-004) finds no violation after the rows above, so it has no row of its own. The success row emits the history entry only, because class none has no `scene.changed` event (incremental.md section 6).

```noema scene.create_defs
def env.side_ok :: f64 -> bool.
env.side_ok(S) := S >= limit.env_scene_extent_min_m and S =< limit.env_scene_extent_max_m.

def env.extent_ok :: aabb2 -> bool.
env.extent_ok(E) :=
    aabb2.finite(E) and aabb2.min_x(E) =< aabb2.max_x(E) and aabb2.min_z(E) =< aabb2.max_z(E)
    and env.side_ok(aabb2.max_x(E) - aabb2.min_x(E)) and env.side_ok(aabb2.max_z(E) - aabb2.min_z(E)).

def env.tile_count_axis :: f64 -> f64 -> u64.
env.tile_count_axis(Side, T) := f64.ceil_to_u64(Side / T).

def env.tiles :: aabb2 -> f64 -> u64.
env.tiles(E, T) :=
    env.tile_count_axis(aabb2.max_x(E) - aabb2.min_x(E), T) * env.tile_count_axis(aabb2.max_z(E) - aabb2.min_z(E), T).
```

`env.extent_ok` is the extent rule of `limits.md` section 1 and `errors.md` (`err:scene.invalid_extent`): finite, `min <= max` componentwise, and each side `max - min` (an `f64` subtraction) within the limits. `env.tiles` is `nx * nz` with `n = ceil(side / T)` (`incremental.md` section 2), the division an `f64` division and the ceiling exact; the sides are at most `limit.env_scene_extent_max_m` and `T` is at least 8.0, so each count is at most 512. The other predicates of the table (`env.name_ok`, `env.lod_valid`, `env.layers_valid`, `env.layers_contiguous`) are defined by the section each row cites or in the unit that owns them.

```noema gen.SceneCreate
def gen.SceneExtent :: u64 -> u64 -> u64 -> aabb2.
gen.SceneExtent(Seed, Case, Class) :=
    X is u64.to_f64(rand.range(seed.derive(Seed, "x"), Case, 0, 1000)),
    Z is u64.to_f64(rand.range(seed.derive(Seed, "z"), Case, 0, 1000)),
    W is u64.to_f64(rand.range(seed.derive(Seed, "w"), Case, 8, 1024)),
    H is u64.to_f64(rand.range(seed.derive(Seed, "h"), Case, 8, 1024)),
    case(Class,
         [ 0 => Aabb2(X, Z, X + W, Z + H)
         , 1 => Aabb2(X, Z, X + 7.0, Z + H)
         , 2 => Aabb2(X, Z, X + 4097.0, Z + H)
         , 3 => Aabb2(X + W, Z + H, X, Z)
         , 4 => Aabb2(X, Z, f64.infinity(), Z + H) ]).

def gen.SceneCreate :: u64 -> u64 -> id(project) -> id(document) -> scene_create.
gen.SceneCreate(Seed, Case, Project, Document) :=
    SceneCreate(Project, Document,
        EnvName(str.lower_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.env_name_max_bytes))),
        gen.SceneExtent(Seed, Case, 0),
        rand.u64(seed.derive(Seed, "seed"), Case),
        ChunkConfig(rand.pick(seed.derive(Seed, "tile"), Case, [M8(), M16(), M32(), M64(), M128()]), limit.env_tiles_max),
        lod.default(),
        layers.default()).
```

The generator draws only valid payloads: the extent of class 0 has sides from 8 to 1024 m, so at the smallest tile side (8 m) the tile count is at most 128 * 128, below `limit.env_tiles_max`. `gen.SceneExtent` with the classes 1 to 4 (a side below 8 m, a side above 4096 m, `min > max`, a non-finite side) draws the refused extents of AC-ENV-002.1 for the same criterion. `str.lower_ascii(S, K, N)` is the string of `N` letters, the letter at index `i` being `97 + rand.range(seed.derive(S, i), K, 0, 25)` as a byte; `lod.default()` and `layers.default()` are the defaults of `spatial-lod.md` section 2 and `depth-render.md` section 1.3. `rand.range`, `rand.pick` and `rand.u64` are defined in `traceability/mechanical-forms.md` section 7.

Algorithm:

1. Gates (DATA operations.md §1). `name` through `EnvName::new`. `seed` is taken as given.
2. `extent` checked against `limits.md` §1: each side within `[MIN_SCENE_EXTENT_M, MAX_SCENE_EXTENT_M]` and finite. Failure: `err:scene.invalid_extent`.
3. `chunking.tile_m` is a `TileSize` (type-checked at decode); `tiles(extent, tile_m) <= chunking.max_tiles` else `err:scene.limit_exceeded` with field `tiles`.
4. `lod` validated (spatial-lod.md §2; the default policy is `LodMode::Exact` with `[0.5, 4.0]`); `layers` validated (depth-render.md §1.2).
5. The scene value is built with empty `terrains`, `biomes`, `scatter_rules`, `objects`, `object_order`, `overrides`, and `wind`; `atmosphere` is the default `SceneAtmosphere { band_haze: {}, default_haze: None }`; `climate` is `Constant(0.5)` for both fields.
6. Name uniqueness among the document's scenes is checked (`err:scene.name_taken`).
7. Inserted into `document.scenes`. Validation (`REQ-ENV-004`) must report no errors.

### cmd:scene.rename — Rename a scene

- **Satisfies:** REQ-ENV-001
- **Gating:** REQ-ENV-001, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, name: EnvName }`
- **Result:** `EnvName`, the stored name.
- **Errors:** `err:scene.not_found`, `err:scene.name_taken`, `err:validate.invalid_name`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old name.
- **Surfaces:** MCP `scene_rename`; CLI `eidovra scene rename`; UI: the Name and extent section of `ui:panel.scene_settings` (Name field, one command per Apply).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ env.name_ok(Name)` | `err:validate.invalid_name` | `REQ-ENV-001` |
| 5 | `env.scene_name_taken(State, Document, Name, Some(Scene))` | `err:scene.name_taken` | `REQ-ENV-001` |
| 6 | `true` | `ok(env.scene_with_name(State, Document, Scene, Name), Name, [])` | `REQ-ENV-001` |

Rows 4 and 5 follow the order of the `Errors` line; `env.scene_name_taken` with `Some(Scene)` ignores the scene itself, so renaming a scene to its own name is not refused for uniqueness (the check is for "another scene of the document", errors.md section 2).

### cmd:scene.set_extent — Change the scene footprint

- **Satisfies:** REQ-ENV-002, REQ-ENV-071
- **Gating:** REQ-ENV-002, REQ-ENV-071, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, extent: Aabb2 }`
- **Result:** `Aabb2`, the stored extent.
- **Errors:** `err:scene.not_found`, `err:scene.invalid_extent`, `err:scene.outside_extent` (an object or a terrain footprint would be outside the new extent; `details.objects` lists the keys), `err:scene.limit_exceeded`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old extent.
- **Surfaces:** MCP `scene_set_extent`; CLI `eidovra scene set-extent`; UI: `ui:menu.scene.extent`; the Name and extent section of `ui:panel.scene_settings` (extent fields).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ env.extent_ok(Extent)` | `err:scene.invalid_extent` | `REQ-ENV-002` |
| 5 | `env.outside_new_extent(env.scene(State, Document, Scene), Extent)` | `err:scene.outside_extent` | `REQ-ENV-071` |
| 6 | `env.tiles(Extent, env.tile_m(tile_m(chunking(env.scene(State, Document, Scene))))) > max_tiles(chunking(env.scene(State, Document, Scene)))` | `err:scene.limit_exceeded` | `REQ-ENV-061` |
| 7 | `true` | `ok(env.scene_with_extent(State, Document, Scene, Extent), Extent, [Emit(scene.changed(Document, Scene, [h]))])` | `REQ-ENV-002`, `REQ-ENV-071` |

Class H (incremental.md section 6) gives the event its class list. `env.outside_new_extent` holds when an authored object, a scatter member kept by an override, or a terrain footprint would lie outside `Extent` (errors.md `err:scene.outside_extent`); the command refuses and never clamps (REQ-ENV-071). The tile-count test of row 6 is the one of `cmd:scene.create` step 3 applied to the stored `max_tiles` (`limits.md` section 1 names `cmd:scene.set_extent` as an enforcer of `MAX_TILES_PER_SCENE`).

Refused, not clamped, when objects would be outside: moving the extent never changes an object's placement silently.

### cmd:scene.set_seed — Replace the scene seed

- **Satisfies:** REQ-ENV-003, REQ-ENV-060
- **Gating:** REQ-ENV-003, REQ-ENV-060, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-859
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, seed: Seed }`
- **Result:** `Seed`.
- **Errors:** `err:scene.not_found`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old seed.
- **Surfaces:** MCP `scene_set_seed`; CLI `eidovra scene set-seed`; UI: the Seed section of `ui:panel.scene_settings` (seed field with a "regenerate" action).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `true` | `ok(env.scene_with_seed(State, Document, Scene, Seed), Seed, [Emit(scene.changed(Document, Scene, [h]))])` | `REQ-ENV-003`, `REQ-ENV-060` |

Every scatter result of the scene is recomputed (incremental.md class H). Authored objects are unchanged.

### cmd:scene.set_climate — Replace the climate fields

- **Satisfies:** REQ-ENV-025
- **Gating:** REQ-ENV-025, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-859
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, climate: Climate }`
- **Result:** `Climate`.
- **Errors:** `err:scene.not_found`, `err:scene.climate_invalid` (a `Climate` field is not a valid `ParamField`, `details.field`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old climate.
- **Surfaces:** MCP `scene_set_climate`; CLI `eidovra scene set-climate`; UI: `ui:menu.scene.climate`; the Climate section of `ui:panel.scene_settings`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ env.climate_valid(Climate)` | `err:scene.climate_invalid` | `REQ-ENV-025` |
| 5 | `true` | `ok(env.scene_with_climate(State, Document, Scene, Climate), Climate, [Emit(scene.changed(Document, Scene, [g]))])` | `REQ-ENV-025` |

### cmd:scene.set_atmosphere — Replace the haze settings

- **Satisfies:** REQ-ENV-088
- **Gating:** REQ-ENV-088, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, atmosphere: SceneAtmosphere }`
- **Result:** `SceneAtmosphere`.
- **Errors:** `err:scene.not_found`, `err:scene.atmosphere_invalid` (a band name not in `layers`, or an ART `AtmosphericPerspective` invalid by `err:artdir.atmosphere_invalid`), `err:artdir.ramp_not_found` (ART), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old value.
- **Surfaces:** MCP `scene_set_atmosphere`; CLI `eidovra scene set-atmosphere`; UI: the Atmosphere section of `ui:panel.scene_settings`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `env.haze_names_missing_band(Atmosphere, layers(env.scene(State, Document, Scene)))` | `err:scene.atmosphere_invalid` | `REQ-ENV-088` |
| 5 | `env.haze_invalid(Atmosphere)` | `err:artdir.atmosphere_invalid` | `REQ-ENV-088` |
| 6 | `env.haze_ramp_missing(State, Atmosphere)` | `err:artdir.ramp_not_found` | `REQ-ENV-088` |
| 7 | `true` | `ok(env.scene_with_atmosphere(State, Document, Scene, Atmosphere), Atmosphere, [Emit(scene.changed(Document, Scene, [e]))])` | `REQ-ENV-088` |

Row 4 is the band cause of `err:scene.atmosphere_invalid` (a `band_haze` key that names no band of `layers`) and row 5 the ART cause (an `AtmosphericPerspective` invalid by `err:artdir.atmosphere_invalid`). The `Errors` line puts both causes in one parenthesis; row 5 returns the ART code unchanged, as `cmd:scene.object_add` does for `err:artdir.landmark_too_small`.

### cmd:scene.set_layers — Replace the depth partition

- **Satisfies:** REQ-ENV-085, REQ-ENV-086
- **Gating:** REQ-ENV-085, REQ-ENV-086, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-861, REQ-UI-862
- **Effects:** eff:Emit
- **Limits:** limit.env_band_name_max_bytes, limit.env_depth_bands_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, layers: LayerPartition }`
- **Result:** `LayerPartition`.
- **Errors:** `err:scene.not_found`, `err:scene.layer_invalid`, `err:scene.layer_gap`, `err:scene.band_not_found` (an object `band_override` names a band that the new partition removes or renames), `err:scene.atmosphere_invalid` (a `band_haze` key names a band that the new partition removes or renames), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old partition.
- **Surfaces:** MCP `scene_set_layers`; CLI `eidovra scene set-layers`; UI: `ui:panel.depth_layers` (the band list editing).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `(array.len(bands(Layers)) > limit.env_depth_bands_max) or (\+ env.layers_valid(Layers))` | `err:scene.layer_invalid` | `REQ-ENV-085` |
| 5 | `\+ env.layers_contiguous(Layers)` | `err:scene.layer_gap` | `REQ-ENV-085` |
| 6 | `env.override_band_missing(env.scene(State, Document, Scene), Layers)` | `err:scene.band_not_found` | `REQ-ENV-086` |
| 7 | `env.haze_band_missing(env.scene(State, Document, Scene), Layers)` | `err:scene.atmosphere_invalid` | `REQ-ENV-086`, `REQ-ENV-088` |
| 8 | `true` | `ok(env.scene_with_layers(State, Document, Scene, Layers), Layers, [Emit(scene.changed(Document, Scene, [e]))])` | `REQ-ENV-085` |

Row 4 gives a partition of more than `limit.env_depth_bands_max` (256) bands `err:scene.layer_invalid`, the code of `depth-render.md` section 1.2 and of row 7 of `cmd:scene.create`; the count bound is not in `env.layers_valid` below, so it is tested in the row.

```noema scene.layers_defs
def env.band_name_tail_ok :: str -> u64 -> bool.
env.band_name_tail_ok(N, I) :=
    (   I >= str.byte_len(N) -> true
    ;   B is str.byte_at(N, I),
        (   env.is_lower(B) or env.is_digit(B) or B == 95 -> env.band_name_tail_ok(N, I + 1)
        ;   false ) ).

def env.band_name_ok :: str -> bool.
env.band_name_ok(N) :=
    str.byte_len(N) >= 1 and str.byte_len(N) =< limit.env_band_name_max_bytes
    and env.is_lower(str.byte_at(N, 0)) and env.band_name_tail_ok(N, 1).

def env.finite_bound :: option(f64) -> bool.
env.finite_bound(None()) := false.
env.finite_bound(Some(V)) := f64.finite(V).

def env.band_bounds_ok :: array(depth_band) -> u64 -> bool.
env.band_bounds_ok(Bands, I) :=
    B is array.at(Bands, I),
    (   I == 0 -> min(B) == None() ; env.finite_bound(min(B)) )
    and (   I == array.len(Bands) - 1 -> max(B) == None() ; env.finite_bound(max(B)) )
    and (   min(B) == None() or max(B) == None() or option.value(min(B)) < option.value(max(B)) ).

def env.band_ok :: array(depth_band) -> u64 -> bool.
env.band_ok(Bands, I) :=
    B is array.at(Bands, I),
    env.band_name_ok(name(B)) and env.band_bounds_ok(Bands, I)
    and f64.finite(parallax(B)) and parallax(B) >= 0.0 and parallax(B) =< 2.0.

def env.bands_ok_from :: array(depth_band) -> u64 -> bool.
env.bands_ok_from(Bands, I) :=
    (   I >= array.len(Bands) -> true
    ;   env.band_ok(Bands, I) and env.bands_ok_from(Bands, I + 1) ).

def env.layers_valid :: layer_partition -> bool.
env.layers_valid(P) :=
    array.len(bands(P)) >= 1
    and array.len(array.dedup(array.map(name, bands(P)))) == array.len(bands(P))
    and env.bands_ok_from(bands(P), 0)
    and array.any(bands(P), exported).

def env.contiguous_from :: array(depth_band) -> u64 -> bool.
env.contiguous_from(Bands, I) :=
    (   I + 1 >= array.len(Bands) -> true
    ;   max(array.at(Bands, I)) == min(array.at(Bands, I + 1)) and env.contiguous_from(Bands, I + 1) ).

def env.layers_contiguous :: layer_partition -> bool.
env.layers_contiguous(P) := env.contiguous_from(bands(P), 0).
```

The block is the rows of `depth-render.md` section 1.2 other than the count bound, which row 4 of this table tests. Contiguity is IEEE equality of the `f64` bound values, so `-0.0` and `+0.0` are one value.

Renaming and removal are one operation, a remove-and-add: a band that is still named by an object `band_override` or by a `band_haze` key is refused, and the command never rewrites those values (depth-render §7). The command rewrites nothing.

### cmd:scene.set_chunking — Replace the tile size

- **Satisfies:** REQ-ENV-060, REQ-ENV-061
- **Gating:** REQ-ENV-060, REQ-ENV-061, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** limit.env_tiles_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, chunking: ChunkConfig }`
- **Result:** `ChunkConfig`.
- **Errors:** `err:scene.not_found`, `err:scene.limit_exceeded` (tiles, `details.field = "tiles"`), `err:scene.chunking_invalid` (a rule would violate its spacing, exclusion or candidate bound at the new tile size; `details.rule`, `details.field`, `details.bound`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old chunking.
- **Surfaces:** MCP `scene_set_chunking`; CLI `eidovra scene set-chunking`; UI: `ui:menu.scene.chunking`; the Chunking section of `ui:panel.scene_settings`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `env.tiles(extent(env.scene(State, Document, Scene)), env.tile_m(tile_m(Chunking))) > max_tiles(Chunking) or max_tiles(Chunking) > limit.env_tiles_max` | `err:scene.limit_exceeded` | `REQ-ENV-061` |
| 5 | `env.rule_violates_chunking(env.scene(State, Document, Scene), Chunking)` | `err:scene.chunking_invalid` | `REQ-ENV-061` |
| 6 | `true` | `ok(env.scene_with_chunking(State, Document, Scene, Chunking), Chunking, [Emit(scene.changed(Document, Scene, [h]))])` | `REQ-ENV-060`, `REQ-ENV-061` |

`env.rule_violates_chunking` holds when some rule has `min_distance_m` or an exclusion radius above the new tile side, or fails the candidate bound of `scatter.md` section 5 at the new side (`incremental.md` section 1, ADR-0709). Row 4 states `max_tiles` may only be lowered from `MAX_TILES_PER_SCENE` (`incremental.md` section 1) and the tile count must not exceed it.

### cmd:scene.set_lod — Replace the LOD policy

- **Satisfies:** REQ-ENV-077, REQ-ENV-078
- **Gating:** REQ-ENV-077, REQ-ENV-078, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, lod: LodPolicy }`
- **Result:** `LodPolicy`.
- **Errors:** `err:scene.not_found`, `err:scene.lod_invalid`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old policy.
- **Surfaces:** MCP `scene_set_lod`; CLI `eidovra scene set-lod`; UI: `ui:menu.scene.lod`; the Level of detail section of `ui:panel.scene_settings`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ env.lod_valid(Lod)` | `err:scene.lod_invalid` | `REQ-ENV-078` |
| 5 | `true` | `ok(env.scene_with_lod(State, Document, Scene, Lod), Lod, [Emit(scene.changed(Document, Scene, [visibility]))])` | `REQ-ENV-077`, `REQ-ENV-078` |

`env.lod_valid` is the validation of `spatial-lod.md` section 2 (thresholds in range and ascending); the extra refusal of `Approximate` for an export is not a property of this command. The event of row 5 has the class visibility and carries `regen.visibility_invalidated = true` with no tile class (`incremental.md` section 6).

### cmd:scene.set_wind — Replace the wind zones

- **Satisfies:** REQ-ENV-104
- **Gating:** REQ-ENV-104, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-142, REQ-UI-870
- **Effects:** none
- **Limits:** limit.env_gust_period_max_s, limit.env_gust_period_min_s, limit.env_wind_speed_max_mps, limit.env_wind_zones_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, wind: [WindZone] }`
- **Result:** `[WindZone]`, the stored zones in order.
- **Errors:** `err:scene.not_found`, `err:scene.wind_invalid`, `err:scene.limit_exceeded` (`details.field = "wind"`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the old zones.
- **Surfaces:** MCP `scene_set_wind`; CLI `eidovra scene set-wind`; UI: the Wind zones section of `ui:panel.scene_settings` (panels/scene-settings.md), the one home of the zone list; `ui:menu.scene.wind` (menus-animation-physics-scene.md §3) opens that section. The Scene settings group of `ui:panel.scene_hierarchy` shows only the zone count and opens the same section. The payload is the whole zone list, so each Apply of the section sends one envelope with the complete `wind` value. The fields, ranges, units and the value each control writes are in interaction-physics.md §2.2.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ array.all(Wind, env.wind_zone_ok)` | `err:scene.wind_invalid` | `REQ-ENV-104` |
| 5 | `array.len(Wind) > limit.env_wind_zones_max` | `err:scene.limit_exceeded` | `REQ-ENV-104` |
| 6 | `true` | `ok(env.scene_with_wind(State, Document, Scene, Wind), Wind, [])` | `REQ-ENV-104` |

Class none (incremental.md section 6): the command emits no `scene.changed` event, because wind affects simulation runs keyed by the scene hash (REQ-ENV-105).

```noema scene.wind_defs
def env.wind_zone_ok :: wind_zone -> bool.
env.wind_zone_ok(Z) :=
    abs(vec3.len(direction(Z)) - 1.0) =< 1.0e-12
    and aabb3.finite(bounds(Z)) and aabb3.min_x(bounds(Z)) =< aabb3.max_x(bounds(Z)) and aabb3.min_y(bounds(Z)) =< aabb3.max_y(bounds(Z)) and aabb3.min_z(bounds(Z)) =< aabb3.max_z(bounds(Z))
    and speed_mps(Z) >= 0.0 and speed_mps(Z) =< limit.env_wind_speed_max_mps
    and gust_amplitude(Z) >= 0.0 and gust_amplitude(Z) =< 1.0
    and gust_period_s(Z) >= limit.env_gust_period_min_s and gust_period_s(Z) =< limit.env_gust_period_max_s.
```

The block states the ranges of `type:WindZone` in `interaction-physics.md` section 2 (`|d|` within `1e-12` of 1, inclusive; speed in `[0, 60]`, amplitude in `[0, 1]`, period in `[0.1, 600]`). The `bounds` box is a GEO `Aabb3`, valid when its coordinates are finite and `min <= max` componentwise, as the block states. `vec3.len` is GEO's length.

Lights have no command of their own: a light is a scene object of kind `SceneObjectKind::Light`, added, updated, moved
and deleted by the `scene.object_*` commands below (REQ-ENV-090, ADR-0717).

### cmd:scene.object_add — Add an authored object

- **Satisfies:** REQ-ENV-005, REQ-ENV-006, REQ-ENV-007
- **Gating:** REQ-ENV-005, REQ-ENV-006, REQ-ENV-007, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-PERF-022, REQ-UI-313, REQ-UI-333, REQ-UI-741, REQ-UI-822
- **Effects:** eff:Emit
- **Limits:** limit.env_scene_objects_max
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: SceneObjectValue }`
- **Result:** `Id<SceneObject>`.
- **Errors:** `err:scene.not_found`, `err:scene.outside_extent` (the anchor lies outside the extent; for a formation object, its declared footprint does not lie inside it, REQ-ENV-094), `err:scene.object_limit`, `err:scene.transform_invalid`, `err:scene.interactive_invalid`, `err:scene.band_not_found`, `err:scene.ground_offset_invalid` (`ground_offset_m` outside `[-MAX_GROUND_OFFSET_M, MAX_GROUND_OFFSET_M]`), `err:scene.object_kind_mismatch` (a fog, particle, water or formation kind with a wrong content or plan kind, REQ-ENV-093), `err:scene.water_level_mismatch` (a water body whose declared `level_m` is not the terrain's `water_level_m` within `1e-9` m, REQ-ENV-103), `err:scene.light_invalid` (a `LightSpec` field out of range, REQ-ENV-090), `err:scene.limit_exceeded` (`MAX_INTERACTIVE_PER_SCENE`, `details.field = "interactive"`; `MAX_SCENE_LIGHTS`, `details.field = "lights"`), `err:asset.not_found` (DATA; an asset content names no asset in the project), `err:generator.instance_not_found` (SYN; a generated content names no instance of this document), `err:artdir.landmark_too_small` (ART; propagated from `landmark_admitted`, see "Landmark admission" below; `CommandError::path = scene.objects.<id>`), `err:validate.id_exhausted`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step removes the object.
- **Surfaces:** MCP `scene_object_add`; CLI `eidovra scene object add`; UI: the `+` control of the Objects group of `ui:panel.scene_hierarchy` (add the selected assets of `ui:panel.asset_browser`), and the place tool of `ui:panel.viewport`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `env.outside_extent(env.scene(State, Document, Scene), Object)` | `err:scene.outside_extent` | `REQ-ENV-005`, `REQ-ENV-094` |
| 5 | `map.size(objects(env.scene(State, Document, Scene))) >= limit.env_scene_objects_max` | `err:scene.object_limit` | `REQ-ENV-005` |
| 6 | `\+ env.transform_ok(transform(Object))` | `err:scene.transform_invalid` | `REQ-ENV-006` |
| 7 | `env.interactive_invalid(interactive(Object))` | `err:scene.interactive_invalid` | `REQ-ENV-100` |
| 8 | `env.band_override_missing(env.scene(State, Document, Scene), band_override(Object))` | `err:scene.band_not_found` | `REQ-ENV-085` |
| 9 | `\+ env.ground_offset_ok(ground_offset_m(Object))` | `err:scene.ground_offset_invalid` | `REQ-ENV-006` |
| 10 | `env.kind_mismatch(State, Document, Object)` | `err:scene.object_kind_mismatch` | `REQ-ENV-093` |
| 11 | `env.water_level_mismatch(State, Document, Scene, Object)` | `err:scene.water_level_mismatch` | `REQ-ENV-103` |
| 12 | `env.light_invalid(kind(Object))` | `err:scene.light_invalid` | `REQ-ENV-090` |
| 13 | `env.object_limit_exceeded(env.scene(State, Document, Scene), Object)` | `err:scene.limit_exceeded` | `REQ-ENV-090`, `REQ-ENV-100` |
| 14 | `env.content_asset_missing(State, Document, kind(Object))` | `err:asset.not_found` | `REQ-ENV-007` |
| 15 | `env.content_instance_missing(State, Document, kind(Object))` | `err:generator.instance_not_found` | `REQ-ENV-007` |
| 16 | `env.landmark_too_small(State, Document, Object)` | `err:artdir.landmark_too_small` | `REQ-ENV-006` |
| 17 | `env.ids_exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-ENV-005`, `ADR-0201` |
| 18 | `true` | `ok(env.object_added(State, Replica, Document, Scene, Object), env.created_id(State, Replica), [Emit(scene.changed(Document, Scene, [b]))])` | `REQ-ENV-005`, `REQ-ENV-012` |

Row 10 is REQ-ENV-093 and the code of `errors.md`: `env.kind_mismatch(State, Document, Object)` compares the GRM plan kind of the generated instance of the object's content (read from the instance's plan in the document, without evaluating a generator) with the plan kind that the object needs, and holds for an `ObjectContent::Asset` where a plan is needed. ENV has no field that names the needed kind (REQ-ENV-093: ENV defines no separate kind for these objects, and `model-scene.md` section 3.x says that the instance's plan determines the kind), and no specification text states which plan kind a band, a role or a block needs; `env.kind_mismatch` is therefore declared by its signature alone, and its body is an open specification item (AC-SCN-302.1 and AC-ENV-093.1 depend on it).

Row 11 is the rule of `interaction-physics.md` section 5 and the code of `errors.md`: an object whose generated content is a water body placed on a terrain with `water_level_m = Some(l)` is refused unless the `level_m` declared by its plan (document data, read without evaluating a generator) is within `1e-9` m of `l`; any other object, and a scene without a terrain or without a water level, never reach the row.

`env.ids_exhausted(State, Replica, 1)` and `env.created_id(State, Replica)` are the allocation of one authored id from the counter of `Replica` (`alloc.sequence` of `cmd:sprite.create`). The limit row tests `MAX_SCENE_LIGHTS` and `MAX_INTERACTIVE_PER_SCENE` as the `Errors` line states: a light kind with the scene already holding `limit.env_scene_lights_max` lights, or an `interactive` of `Some` with the scene already holding `limit.env_interactive_max` interactive objects. The new object is appended to `object_order` (REQ-ENV-012). The `Errors` line of the specification lists `err:validate.id_exhausted` after the landmark code; so do the rows.

Algorithm: gates; validate `SceneObjectValue` (model-scene `type:SceneObject`, REQ-ENV-006); `id = alloc_authored::<SceneObject>`; insert; append `id` to `Scene::object_order` (the new object is the top of the draw order, REQ-ENV-012); mark class B (incremental §6); validate. Instance set for the object's band is rebuilt (spatial-lod §4.2). A client that drops an object at a position in the list sends `scene.object_move` after this command in one transaction (scene-hierarchy.md).

#### Landmark admission

An authored object is a landmark when its kind is `SceneObjectKind::Placement(ObjectContent::Asset { asset, .. })` and the root node of `asset` carries the semantic tag `landmark`. Generated contents and lights are never landmarks. For a landmark, `cmd:scene.object_add` and `cmd:scene.object_update` compute `h = object_bounds(obj).max.y - object_bounds(obj).min.y` (spatial-lod.md §1.1, metres, with the stored scale applied) and call ART's `landmark_admitted(h, &art_direction.scale)` with the effective `ArtDirection` of the document. An `Err(LandmarkTooSmall)` is returned unchanged as `err:artdir.landmark_too_small`: ENV defines no code of its own for it, the object is not stored, and `CommandError::path` is `scene.objects.<id>` (the new id for an add) with the reason that the object is shorter than `min_environment_ratio * reference_height_m`. `cmd:scene.object_duplicate` copies the scale of an admitted source and applies no second check.

### cmd:scene.object_update — Replace an authored object

- **Satisfies:** REQ-ENV-005, REQ-ENV-007, REQ-ENV-008
- **Gating:** REQ-ENV-005, REQ-ENV-007, REQ-ENV-008, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-ENV-006, REQ-PERF-014, REQ-PERF-022, REQ-UI-332, REQ-UI-747, REQ-UI-822
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, value: SceneObjectValue }`
- **Result:** `SceneObjectValue`, the stored value.
- **Errors:** `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.outside_extent`, `err:scene.transform_invalid`, `err:scene.interactive_invalid`, `err:scene.band_not_found`, `err:scene.ground_offset_invalid`, `err:scene.object_kind_mismatch` (as in `cmd:scene.object_add`, REQ-ENV-093), `err:scene.water_level_mismatch` (a water body whose declared `level_m` is not the terrain's `water_level_m` within `1e-9` m, REQ-ENV-103), `err:scene.light_invalid`, `err:scene.limit_exceeded` (`MAX_INTERACTIVE_PER_SCENE`; `MAX_SCENE_LIGHTS` when the value turns an object into a light), `err:asset.not_found`, `err:generator.instance_not_found`, `err:artdir.landmark_too_small` (ART; as in `cmd:scene.object_add`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the previous value.
- **Surfaces:** MCP `scene_object_update`; CLI `eidovra scene object update`; UI: the Name and Eye controls of an object row of `ui:panel.scene_hierarchy`; the Properties inspector `ui:panel.properties` (object fields); the Transform inspector `ui:panel.transform` (translation, rotation, scale fields); viewport gizmos of `ui:panel.viewport` (move, rotate, scale) issue this command at pointer release.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(objects(env.scene(State, Document, Scene)), Object)` | `err:scene.object_not_found` | `REQ-ENV-005` |
| 5 | `map.get(objects(env.scene(State, Document, Scene)), Object) == Value` | `ok(State, Value, [])` | `REQ-ENV-008` |
| 6 | `env.outside_extent(env.scene(State, Document, Scene), Value)` | `err:scene.outside_extent` | `REQ-ENV-005`, `REQ-ENV-094` |
| 7 | `\+ env.transform_ok(transform(Value))` | `err:scene.transform_invalid` | `REQ-ENV-006` |
| 8 | `env.interactive_invalid(interactive(Value))` | `err:scene.interactive_invalid` | `REQ-ENV-100` |
| 9 | `env.band_override_missing(env.scene(State, Document, Scene), band_override(Value))` | `err:scene.band_not_found` | `REQ-ENV-085` |
| 10 | `\+ env.ground_offset_ok(ground_offset_m(Value))` | `err:scene.ground_offset_invalid` | `REQ-ENV-006` |
| 11 | `env.kind_mismatch(State, Document, Value)` | `err:scene.object_kind_mismatch` | `REQ-ENV-093` |
| 12 | `env.water_level_mismatch(State, Document, Scene, Value)` | `err:scene.water_level_mismatch` | `REQ-ENV-103` |
| 13 | `env.light_invalid(kind(Value))` | `err:scene.light_invalid` | `REQ-ENV-090` |
| 14 | `env.object_limit_exceeded(env.scene(State, Document, Scene), Value)` | `err:scene.limit_exceeded` | `REQ-ENV-090`, `REQ-ENV-100` |
| 15 | `env.content_asset_missing(State, Document, kind(Value))` | `err:asset.not_found` | `REQ-ENV-007` |
| 16 | `env.content_instance_missing(State, Document, kind(Value))` | `err:generator.instance_not_found` | `REQ-ENV-007` |
| 17 | `env.landmark_too_small(State, Document, Value)` | `err:artdir.landmark_too_small` | `REQ-ENV-006` |
| 18 | `env.update_class_b(env.scene(State, Document, Scene), Object, Value)` | `ok(env.object_replaced(State, Document, Scene, Object, Value), Value, [Emit(scene.changed(Document, Scene, [b]))])` | `REQ-ENV-005`, `REQ-ENV-007` |
| 19 | `env.update_class_a(env.scene(State, Document, Scene), Object, Value)` | `ok(env.object_replaced(State, Document, Scene, Object, Value), Value, [Emit(scene.changed(Document, Scene, [a]))])` | `REQ-ENV-005`, `REQ-ENV-007` |
| 20 | `true` | `ok(env.object_replaced(State, Document, Scene, Object, Value), Value, [])` | `REQ-ENV-005` |

Row 12 is the rule of `interaction-physics.md` section 5, as row 11 of `cmd:scene.object_add`: a value whose generated content is a water body placed on a terrain with `water_level_m = Some(l)` is refused unless the `level_m` declared by its plan is within `1e-9` m of `l`; any other value, and a scene without a terrain or without a water level, never reach the row. Row 11 is the kind check of row 10 of `cmd:scene.object_add`.

Row 5 is the no-op of REQ-ENV-008: a value equal to the stored value returns that value, changes nothing and emits no effect, so no revision is recorded; the no-op is decided after the lookups (rows 3 and 4) and before every validation (rows 6 to 17), so a no-op never fails validation. Rows 18 to 20 are the success rows by class (incremental.md sections 5 and 6): class B when the placement content (`kind`) or `seed` changed, including a change from or to a light; class A when only object-local fields changed; and class none (no `scene.changed` event) when only the `LightSpec` of a light changed, because no derived ENV value reads a light's parameters. `env.update_class_b` tests first, so a change of both content and a local field is class B.

Class A (incremental §5) when only object-local fields changed (transform, visibility, name, collider, interactive, ground_snap, ground_offset_m, band_override); class B when the placement content (`SceneObjectKind::Placement`) or `seed` changed. A change from or to a light is class B (the object leaves or enters its instance set, incremental §6); a change of a light's `LightSpec` alone is class none, because no derived ENV value reads a light's parameters.
An update that equals the stored value returns the stored value and records no revision (DATA §1).

### cmd:scene.object_delete — Delete an authored object

- **Satisfies:** REQ-ENV-005
- **Gating:** REQ-ENV-005, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-822
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject> }`
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:scene.not_found`, `err:scene.object_not_found`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`). No stored value names an authored object (no DATA row refers to `ObjectKey::Authored`), so no deletion is refused.
- **Undo:** One undo step restores the object at its previous position in `object_order`.
- **Surfaces:** MCP `scene_object_delete`; CLI `eidovra scene object delete`; UI: the delete action of an object row of `ui:panel.scene_hierarchy`; the Delete key in `ui:panel.viewport`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(objects(env.scene(State, Document, Scene)), Object)` | `err:scene.object_not_found` | `REQ-ENV-005` |
| 5 | `true` | `ok(env.object_removed(State, Document, Scene, Object), None(), [Emit(scene.changed(Document, Scene, [b]))])` | `REQ-ENV-005` |

### cmd:scene.object_duplicate — Duplicate an authored object

- **Satisfies:** REQ-ENV-005, REQ-ENV-009
- **Gating:** REQ-ENV-005, REQ-ENV-009, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** limit.env_interactive_max, limit.env_name_max_bytes, limit.env_scene_lights_max, limit.env_scene_objects_max
- **Generator:** gen.ObjectDuplicate
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, name: EnvName, offset: Vec3 }`
- **Result:** `Id<SceneObject>`, the copy.
- **Errors:** `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.outside_extent`, `err:scene.object_limit`, `err:scene.limit_exceeded` (`MAX_INTERACTIVE_PER_SCENE` when the source is interactive, `details.field = "interactive"`; `MAX_SCENE_LIGHTS` when the source is a light, `details.field = "lights"`), `err:validate.id_exhausted`, plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step removes the copy.
- **Surfaces:** MCP `scene_object_duplicate`; CLI `eidovra scene object duplicate`; UI: the duplicate action of an object row of `ui:panel.scene_hierarchy`; Ctrl+D in `ui:panel.viewport`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(objects(env.scene(State, Document, Scene)), Object)` | `err:scene.object_not_found` | `REQ-ENV-005` |
| 5 | `env.outside_extent(env.scene(State, Document, Scene), env.duplicate_value(map.get(objects(env.scene(State, Document, Scene)), Object), Name, Offset))` | `err:scene.outside_extent` | `REQ-ENV-009` |
| 6 | `map.size(objects(env.scene(State, Document, Scene))) >= limit.env_scene_objects_max` | `err:scene.object_limit` | `REQ-ENV-005` |
| 7 | `(is_some(interactive(map.get(objects(env.scene(State, Document, Scene)), Object))) and env.interactive_count(env.scene(State, Document, Scene)) >= limit.env_interactive_max) or (env.is_light(kind(map.get(objects(env.scene(State, Document, Scene)), Object))) and env.light_count(env.scene(State, Document, Scene)) >= limit.env_scene_lights_max)` | `err:scene.limit_exceeded` | `REQ-ENV-009`, `REQ-ENV-090` |
| 8 | `env.ids_exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-ENV-009`, `ADR-0201` |
| 9 | `true` | `ok(env.object_duplicated(State, Replica, Document, Scene, Object, Name, Offset), env.created_id(State, Replica), [Emit(scene.changed(Document, Scene, [b]))])` | `REQ-ENV-009` |

`env.duplicate_value(Source, Name, Offset)` is the value of the copy: the source with `name` as given and `transform.translation` plus `Offset` componentwise in `f64` (REQ-ENV-009, AC-ENV-009.1); no scatter override is copied. Row 7 tests both limits that `limits.md` section 1 names for this command: the interactive count when the source is interactive, and `MAX_SCENE_LIGHTS` when the source is a light (`details.field` is `interactive` or `lights`); the `Errors` line of the command names both.

```noema gen.ObjectDuplicate
def gen.Offset :: u64 -> u64 -> f64.
gen.Offset(Seed, Case) := u64.to_f64(rand.range(Seed, Case, 0, 32000)) / 1000.0 - 16.0.

def gen.ObjectDuplicate :: u64 -> u64 -> id(project) -> id(document) -> id(scene) -> id(scene_object) -> scene_object_duplicate.
gen.ObjectDuplicate(Seed, Case, Project, Document, Scene, Object) :=
    ObjectDuplicate(Project, Document, Scene, Object,
        EnvName(str.lower_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.env_name_max_bytes))),
        Vec3(gen.Offset(seed.derive(Seed, "dx"), Case), gen.Offset(seed.derive(Seed, "dy"), Case), gen.Offset(seed.derive(Seed, "dz"), Case))).
```

The generator draws the payload for a source object that the test supplies: the offset components are in metres, `-16.0` to `16.0` in steps of `0.001`, and the name has 1 to `limit.env_name_max_bytes` letters. The "random sources" of AC-ENV-009.1 are the scenes and objects of the test, not part of the payload.

The copy has a new authored id, the same content and transform translated by `offset`, the seed of the source (an equal seed
gives an equal instance), and `name` as given. The copy is appended to `Scene::object_order`. Duplicating an object never
copies scatter overrides.

### cmd:scene.object_move — Move an authored object in the draw order

- **Satisfies:** REQ-ENV-012
- **Gating:** REQ-ENV-012, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-333, REQ-UI-822
- **Effects:** none
- **Limits:** none
- **Generator:** gen.ObjectMove
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, index: u32 }`, where `index` is the object's new position
  in `Scene::object_order` after the move, `0 <= index < len`.
- **Result:** `u32`, the stored index.
- **Errors:** `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_index_invalid` (`index` not below the number of objects, `details.index`, `details.count`), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the previous order.
- **Surfaces:** MCP `scene_object_move`; CLI `eidovra scene object move`; UI: drag of an object row of `ui:panel.scene_hierarchy` and Alt+Up / Alt+Down in that panel (`frontend/panels/scene-hierarchy.md`). A multi-object reorder is a `cmd:txn.apply` of several moves, which is one undo step.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `\+ map.has(objects(env.scene(State, Document, Scene)), Object)` | `err:scene.object_not_found` | `REQ-ENV-012` |
| 5 | `Index >= array.len(object_order(env.scene(State, Document, Scene)))` | `err:scene.object_index_invalid` | `REQ-ENV-012` |
| 6 | `true` | `ok(env.scene_with_order(State, Document, Scene, array.move(object_order(env.scene(State, Document, Scene)), Object, Index)), Index, [])` | `REQ-ENV-012` |

`array.move(Order, Object, Index)` removes `Object` from `Order` and inserts it at `Index`; the others keep their relative order (Algorithm). Class none: no `scene.changed` event.

```noema gen.ObjectMove
def gen.ObjectMove :: u64 -> u64 -> id(project) -> id(document) -> id(scene) -> id(scene_object) -> u64 -> scene_object_move.
gen.ObjectMove(Seed, Case, Project, Document, Scene, Object, Count) :=
    ObjectMove(Project, Document, Scene, Object, rand.range(seed.derive(Seed, "index"), Case, 0, Count - 1)).
```

The generator draws a valid move for a scene with `Count` objects (`Count >= 1`): the index is in `0..Count - 1`. The refused case of AC-ENV-012.2 (an index not below `Count`) is a table of explicit values, not generated.

Algorithm: gates; remove `object` from `object_order`; insert it at `index`. The other objects keep their relative order, so
they move by one position each when they lie between the old and the new position. Class none (incremental §6): the order
is an input of no derived ENV value. Validation (INV-ENV-012) must report no errors.

### cmd:scene.delete — Delete a scene

- **Satisfies:** REQ-ENV-001
- **Gating:** REQ-ENV-001, REQ-ENV-004, REQ-ENV-010, REQ-ENV-110, REQ-UI-860
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene> }`
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:scene.not_found`, `err:scene.in_use` (`details.referrers` lists export profiles that name the scene, R21), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** One undo step restores the scene with all its objects, rules, terrains, biomes and overrides.
- **Surfaces:** MCP `scene_delete`; CLI `eidovra scene delete`; UI: `ui:menu.scene.delete`; the Delete scene section of `ui:panel.scene_settings` (confirmation naming the scene).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `env.export_profiles_naming(State, Scene) \== []` | `err:scene.in_use` | `REQ-ENV-001` |
| 5 | `true` | `ok(env.scene_removed(State, Document, Scene), None(), [])` | `REQ-ENV-001` |

### cmd:scene.report_triggers — Announce the trigger entries of a sandbox step

- **Satisfies:** REQ-ENV-101
- **Gating:** REQ-ENV-101, REQ-ENV-004, REQ-ENV-110
- **Effects:** eff:Emit
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, triggers: [TriggerEntry] }`. `TriggerEntry` is PHY's (`physics/commands.md`, `cmd:sim.step`):
  the `triggers` list of `SimReceipt::Stepped`, in event order, from one step run. Each entry has `owner_object` set.
- **Result:** `CommandReceipt::None`.
- **Errors:** `err:scene.not_found`, `err:scene.trigger_unknown` (`details.index`, the first entry that fails), plus the gates (`err:validate.project_not_open`, `err:document.not_found`).
- **Undo:** None. The command changes no state, so the undo step of the shared rules does not apply to it.
- **Surfaces:** MCP `scene_report_triggers`; CLI `eidovra scene report-triggers`; UI: none. The sandbox host issues it after
  each `cmd:sim.step` run it reports on (the sim controls and the headless run); no control of its own.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-ARCH-160` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 3 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 4 | `env.first_unknown_trigger(env.scene(State, Document, Scene), Triggers) \== None()` | `err:scene.trigger_unknown` | `REQ-ENV-101` |
| 5 | `true` | `ok(State, None(), [Emit(scene.trigger_entered_each(Scene, Triggers))])` | `REQ-ENV-101` |

The single element `Emit(scene.trigger_entered_each(Scene, Triggers))` of the success row stands for the sequence of one `Emit` of `evt:scene.trigger_entered` per entry, in entry order, as step 3 of the Algorithm states (the number of effects is the number of entries, which a literal list cannot show); the command changes no state and records no revision, so no history entry is written.

Algorithm (pure, one transition). (1) The gates run and `scene` is looked up. (2) For each entry in order, `owner_object`
must be `Some`, name a `SceneObject` of `scene`, and that object must have `interactive: Some(InteractiveSpec)` with
`trigger: Some(TriggerSpec)`; the first entry that fails returns `err:scene.trigger_unknown` with its index, and no event is
emitted. (3) For each entry in order, one `Effect::Emit` of `evt:scene.trigger_entered` with `scene`, `object` set to
`owner_object`, and `event` set to the object's `TriggerSpec::event`. The entries' `step`, `collider` and `body` fields are
not part of the event: they are the PHY run's record and stay there. The events announce the step; they never change scene
state (ARCH INV-ARCH-011), so a caller that does not issue this command for a step announces no trigger for that step.

## Shared rules

- Every mutating ENV command applies, in order: DATA gates (project open, document exists), payload ingestion (names,
  ranges, ids), the command's algorithm, validation of the scene (`REQ-ENV-004`), then the result. A failure at any step
  returns its error and changes nothing (contracts §4).
- The rows of a command's decision table follow the order of its `Errors` line after the gates (the rows that name the project and the document): the first failing row decides, so each command has one error for a given input.
- Each ENV command that changes the document is one undo step (PER revision); the transition appends the one history entry of the step after success (ADR-1171, decision D1).
- The incremental plan of each command is the class in `incremental.md` §6. One owned event `evt:scene.changed` (below) is emitted per command that has an edit class, as `Effect::Emit` (ARCH). It carries no derived data.

| Event | Payload | Emitted by |
|---|---|---|
| `evt:scene.changed` | `DetailValue::Map` with `scene` (`DetailValue::Id`), `classes` (`List` of `Text`, the edit classes of incremental §5 that the command triggered), `regen` (`Map` of the fields of `RegenPlan`, incremental §5: `terrain_builds` as `List` of `Id`; `candidate_tiles`, `accepted_tiles` and `final_tiles` as `List` of `Map { rule: Id, ix: Int, iz: Int }`; `instance_sets` as `List` of `Map` with the object's `authored` `Id` or the member's `rule`, `ix`, `iz`, `candidate`; `visibility_invalidated` as `Bool`) and `orphans` (`List` of `Map { rule: Id, ix: Int, iz: Int, candidate: Int }`, the member keys of the orphans the command created, in key order) | every ENV command whose class is not none (incremental §6); one event per command |
- No ENV command reads a clock, a random source or a derived cache. Scene commands never evaluate a generator or a tile.
