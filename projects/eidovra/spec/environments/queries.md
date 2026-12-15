# Queries: scene, terrain, biome, scatter

Owner: ENV. Queries answer `query(state, request)` (contracts §4). They change no state, produce no effects and never
evaluate a job synchronously: a query that needs a tile result reads the derived store, and when the result is absent
it returns `Pending` with the job request, which the caller submits as `Effect::Job` (ARCH). Payload enums:
`SceneQuery`, `TerrainQuery`, `BiomeQuery`, `ScatterQuery`, reached from `QueryRequest` (ARCH).

```rust
pub enum QueryOutcome<T> { Ready(T), Pending { job: JobRequest } }
```

### type:ObjectOrigin

- **Owner:** ENV

```rust
/// Where a placed object comes from.
pub enum ObjectOrigin {
    Authored,                                              // a `SceneObject` of the scene
    Member { rule: Id<ScatterRule>, tile: TileIndex, candidate: u32 },   // a scatter member with no applied orphan
    Orphan { rule: Id<ScatterRule>, tile: TileIndex, candidate: u32 },   // an override at this key is an orphan (scatter.md §6.2)
}
```

### type:TerrainSample

- **Owner:** ENV

```rust
/// Terrain values at one point (`qry:terrain.sample`). Outside the footprint all three values are `None`.
pub struct TerrainSample { pub inside: bool, pub height: Option<f64>, pub slope: Option<f64>, pub layer: Option<u8> }
```

### type:BiomeEvaluation

- **Owner:** ENV

```rust
/// The biome decision at one point and the four field values it used (`qry:biome.evaluate`).
pub struct BiomeEvaluation {
    pub biome: Option<Id<Biome>>,
    pub elevation_m: f64,                       // 0.0 without terrain (model-terrain-biome §3.1)
    pub slope_rad: f64,                         // 0.0 without terrain
    pub moisture: f64,
    pub temperature: f64,
}
```

### type:OverrideStatus

- **Owner:** ENV

```rust
/// Status of a stored override (`qry:scatter.override_status`), decided by scatter.md §6.2.
pub enum OverrideStatus {
    Active,                                     // applies: the key is in F and the fingerprint matches; not hidden
    Hidden,                                     // applies: the key is in F, the fingerprint matches, and `hidden` is true
    Orphan,                                     // not applied: the key is not in F or the fingerprint differs
}
```


### Decision table vocabulary

The remaining predicates and state functions of the tables of this file are declared by signature only; each is named by the section it serves and is defined by the Algorithm or the cited section of that unit (the parameter types are given as `any` where the specification states no type name).

```noema env.queries_vocabulary
def biome.evaluation_at :: any -> any -> any -> any -> any -> any.
def derived.has_final :: any -> any -> any -> any -> bool.
def derived.has_terrain_build :: app_state -> id(terrain) -> bool.
def derived.has_tile_stage :: app_state -> id(scene) -> id(scatter_rule) -> tile_index -> tile_stage -> bool.
def env.first_missing_final :: any -> any -> any -> any.
def env.first_missing_final_for :: any -> any -> any -> any -> any.
def env.first_missing_final_job :: any -> any -> any -> any.
def env.first_missing_final_job_for :: any -> any -> any -> any -> any.
def env.generator_output_readable :: any -> any -> any -> bool.
def env.has_band :: any -> any -> bool.
def env.inspect_object :: any -> any -> any -> any -> any.
def env.instance_exists :: any -> any -> any -> bool.
def env.instance_sets :: any -> any -> any -> any -> any -> any.
def env.layer_plan :: any -> any -> any -> any -> any.
def env.not_finite :: f64 -> bool.
def env.objects_page :: any -> any -> any -> any.
def env.scene_terrain_generated :: any -> bool.
def env.selection_names_missing_band :: any -> any -> bool.
def env.the_terrain :: any -> any.
def env.the_terrain_id :: any -> any.
def env.visible_set :: any -> any -> any -> any -> any -> any -> any.
def render.view_valid :: view_spec -> bool.
def scatter.candidate_bound_violated :: any -> any -> bool.
def scatter.final_job :: any -> any -> any -> any -> any.
def scatter.override_statuses :: any -> any -> any -> any -> any.
def scatter.tile_job :: any -> any -> any -> any -> any -> any.
def scatter.tile_result :: any -> any -> any -> any -> any -> any.
def terrain.build_job :: any -> any -> any -> any -> any.
def terrain.sample_at :: any -> any -> any -> any -> any -> any -> any.
```

## Queries

### type:SceneQuery — Payload enum of the `scene` namespace

- **Owner:** ENV

One variant per `qry:scene.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SceneQuery {
    Get { project: Id<Project>, document: Id<Document>, scene: Id<Scene> },
    Objects { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, after: Option<Id<SceneObject>>, limit: u32 },
    InspectObject { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, key: ObjectKey },
    Visible { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, view: ViewSpec, bands: BandSelectionSet, lod: LodPolicy },
    LayerPlan { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, view: Option<ViewSpec> },
    InstanceSets { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, view: ViewSpec, band: SmolStr },
}
```

### qry:scene.get — Read a scene

- **Satisfies:** REQ-ENV-112, REQ-ENV-001
- **Gating:** REQ-ENV-112, REQ-ENV-001, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene> }`
- **Result:** `Scene` (full value, with `overrides` and `objects` as stored).
- **Errors:** `err:scene.not_found`, `err:document.not_found` (PER). Queries on a closed project still answer (ADR-0152), so no project-open check applies.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `open_document.exists(State, Document) and (\+ scene.exists(State, Document, Scene))` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-ENV-112` |
| 3 | `true` | `ok(env.scene(State, Document, Scene))` | `REQ-ENV-112`, `REQ-ENV-001` |

The `Errors` line lists `err:scene.not_found` before `err:document.not_found`; the scene row holds only for a document that exists, so the order of the `Errors` line is kept. There is no project-open row: queries on a closed project still answer (ADR-0152).

### qry:scene.objects — List authored objects

- **Satisfies:** REQ-ENV-112, REQ-ENV-005
- **Gating:** REQ-ENV-112, REQ-ENV-005, REQ-ENV-110
- **Limits:** limit.env_objects_page_max
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, after: Option<Id<SceneObject>>, limit: u32 }`, `limit` in `[1, 1000]`.
- **Result:** `Page<(Id<SceneObject>, SceneObjectValue)>`: objects in ascending id order after `after`, and `next: Option<Id<SceneObject>>`.
- **Errors:** `err:scene.not_found`, `err:scene.limit_exceeded` (`limit` out of range, `details.field = "limit"`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `Limit < 1 or Limit > limit.env_objects_page_max` | `err:scene.limit_exceeded` | `REQ-ENV-112` |
| 3 | `true` | `ok(env.objects_page(env.scene(State, Document, Scene), After, Limit))` | `REQ-ENV-005`, `REQ-ENV-112` |

`env.objects_page(Scene, After, Limit)` is the `Page`: the objects of the scene in ascending id order after `After` (all of them when `After` is `None()`), at most `Limit` of them, and `next` the id after the last one returned when more remain.

### qry:scene.inspect_object — Inspect any placed object

- **Satisfies:** REQ-ENV-112, REQ-ENV-091, REQ-ENV-011
- **Gating:** REQ-ENV-112, REQ-ENV-091, REQ-ENV-011, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, key: ObjectKey }`
- **Result:** `ObjectInspection`:

```rust
pub struct ObjectInspection {
    pub key: ObjectKey,
    pub origin: ObjectOrigin,                  // §ObjectOrigin
    pub content: ObjectContent,                // effective content (override applied; authored value otherwise)
    pub transform: Transform,                  // effective transform (override applied); translation.y is the effective height (model-scene)
    pub grounded: bool,                        // false when the effective height is the stored translation.y (model-scene, "Effective height")
    pub bounds: Option<Aabb3>,                 // None = empty bounds (spatial-lod §8)
    pub band: Option<SmolStr>,                 // None when no partition band contains the object (cannot occur on a valid partition)
    pub hidden: bool,
    pub override_: Option<ObjectOverride>,     // the stored override, if any
    pub status: Option<OverrideStatus>,        // Some for a scatter key with a stored override
    pub derived_id: Id<SceneObject>,           // derived id of a member (model-scene `type:ObjectKey`, ADR-0701), authored id otherwise
}
```

- **Errors:** `err:scene.not_found`, `err:scene.object_not_found` (authored key absent), `err:scatter.not_found` (a member key whose rule is absent), `err:scatter.candidate_budget_exceeded` (defensive; cannot occur for a validated rule, scatter.md §5).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `is_authored_key(Key) and (\+ map.has(objects(env.scene(State, Document, Scene)), authored_id(Key)))` | `err:scene.object_not_found` | `REQ-ENV-005` |
| 3 | `is_member_key(Key) and (\+ map.has(scatter_rules(env.scene(State, Document, Scene)), scatter.key_rule(Key)))` | `err:scatter.not_found` | `REQ-ENV-011` |
| 4 | `is_member_key(Key) and scatter.candidate_bound_violated(env.scene(State, Document, Scene), scatter.key_rule(Key))` | `err:scatter.candidate_budget_exceeded` | `REQ-ENV-052` |
| 5 | `is_member_key(Key) and (\+ derived.has_final(State, Scene, scatter.key_rule(Key), scatter.key_tile(Key)))` | `ok(Pending(scatter.final_job(State, Scene, scatter.key_rule(Key), scatter.key_tile(Key))))` | `REQ-ENV-112` |
| 6 | `true` | `ok(Ready(env.inspect_object(State, Document, Scene, Key)))` | `REQ-ENV-091`, `REQ-ENV-011` |

`err:scatter.candidate_budget_exceeded` is defensive: `scatter.candidate_bound_violated(Scene, Rule)` is the negation of the candidate bound of `scatter.md` section 5 and cannot hold for a validated rule. Row 5 is the `Pending` of the last paragraph of the section: the key is a member and the final result of its tile is not in the derived store.

Returns `Pending` when the key is a member and the tile's final result is not in the derived store.

### qry:scene.visible — Visible set of a view

- **Satisfies:** REQ-ENV-073, REQ-ENV-112, REQ-ENV-077
- **Gating:** REQ-ENV-073, REQ-ENV-112, REQ-ENV-077, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, view: ViewSpec, bands: BandSelectionSet, lod: LodPolicy }`
- **Result:** `QueryOutcome<VisibleSet>` (spatial-lod §3). `bands` maps to the band filter of spatial-lod §3 (`All` to `BandFilter::All`,
  `One(sel)` to `BandFilter::Named(sel.band)`). The `canonical` field of the set is `true` only when `lod.mode` is `Exact`; an
  `Approximate` result is viewport-only (ADR-0711). The index is built by `spatial_build` from `final_tiles` (spatial-lod §1.3): when a
  Final tile result is absent the result is `Pending { job }` with the first missing tile request of that index, and no set is built.
- **Errors:** `err:scene.not_found`, `err:scene.lod_invalid`, `err:render.invalid_view` (REN), `err:scene.band_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `\+ env.lod_valid(Lod)` | `err:scene.lod_invalid` | `REQ-ENV-077` |
| 3 | `\+ render.view_valid(View)` | `err:render.invalid_view` | `REQ-ENV-073` |
| 4 | `env.selection_names_missing_band(Bands, layers(env.scene(State, Document, Scene)))` | `err:scene.band_not_found` | `REQ-ENV-073` |
| 5 | `env.first_missing_final(State, Document, Scene) \== None()` | `ok(Pending(env.first_missing_final_job(State, Document, Scene)))` | `REQ-ENV-073`, `REQ-ENV-112` |
| 6 | `true` | `ok(Ready(env.visible_set(State, Document, Scene, View, Bands, Lod)))` | `REQ-ENV-073`, `REQ-ENV-077` |

`env.visible_set` carries `canonical` equal to `true` only when `mode(Lod)` is `Exact` (ADR-0711). The `Errors` line puts `err:scene.band_not_found` last; no text orders the validation of `View` against the band name for this query (the order of `qry:scene.instance_sets` is stated, and the rows here follow the `Errors` line).

### qry:scene.layer_plan — Per-band summary

- **Satisfies:** REQ-ENV-091, REQ-ENV-112
- **Gating:** REQ-ENV-091, REQ-ENV-112, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, view: Option<ViewSpec> }`
- **Result:** `Vec<BandSummary>`, one per band in partition order:

```rust
pub struct BandSummary {
    pub name: SmolStr,
    pub role: BandRole,
    pub min: Option<f64>,
    pub max: Option<f64>,
    pub parallax: f64,
    pub exported: bool,
    pub haze: Option<AtmosphericPerspective>,
    pub authored_objects: u32,
    pub visible_objects: Option<u32>,          // Some when `view` is given and every needed tile is ready
    pub straddling_objects: u32,               // objects whose depth bounds intersect this band and another (ADR-0711)
}
```

- **Errors:** `err:scene.not_found`, `err:render.invalid_view`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `is_some(View) and (\+ render.view_valid(unwrap(View)))` | `err:render.invalid_view` | `REQ-ENV-091` |
| 3 | `true` | `ok(env.layer_plan(State, Document, Scene, View))` | `REQ-ENV-091` |

### qry:scene.instance_sets — Instance sets of a view

- **Satisfies:** REQ-ENV-074, REQ-ENV-112
- **Gating:** REQ-ENV-074, REQ-ENV-112, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, view: ViewSpec, band: SmolStr }`
- **Result:** `QueryOutcome<Vec<InstanceSet>>`: `Ready` with the sets of `spatial-lod.md` §5.1 (`instance_sets(scene, art, finals,
  view, band)`), ordered by content canonical bytes then run index; or `Pending { job }` with the first missing tile request
  (spatial-lod §1.3) when a Final tile result of the scene is absent. `art` is the effective `ArtDirection` of the scene's document;
  `finals` is `final_tiles(scene, art, store)`.
- **Validation step:** the first step of the query is REN's validation of `view` (`ViewSpec`, REN `render.invalid_view`); a
  refused view returns `err:render.invalid_view` and builds no set. The band name is checked against `Scene::layers` next
  (`err:scene.band_not_found`). Pending is reported only after both checks pass.
- **Errors:** `err:scene.not_found`, `err:scene.band_not_found`, `err:render.invalid_view`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `\+ render.view_valid(View)` | `err:render.invalid_view` | `REQ-ENV-074` |
| 3 | `\+ env.has_band(env.scene(State, Document, Scene), Band)` | `err:scene.band_not_found` | `REQ-ENV-074` |
| 4 | `env.first_missing_final(State, Document, Scene) \== None()` | `ok(Pending(env.first_missing_final_job(State, Document, Scene)))` | `REQ-ENV-074`, `REQ-ENV-112` |
| 5 | `true` | `ok(Ready(env.instance_sets(State, Document, Scene, View, Band)))` | `REQ-ENV-074` |

The Validation step of the section fixes the order: the view is validated first, then the band name against `Scene::layers`, and `Pending` is reported only after both pass.

### type:TerrainQuery — Payload enum of the `terrain` namespace

- **Owner:** ENV

One variant per `qry:terrain.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TerrainQuery {
    Sample { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, x: f64, z: f64 },
}
```

### qry:terrain.sample — Sample a terrain

- **Satisfies:** REQ-ENV-029, REQ-ENV-112
- **Gating:** REQ-ENV-029, REQ-ENV-112, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, terrain: Id<Terrain>, x: f64, z: f64 }`
- **Result:** `QueryOutcome<TerrainSample>`: `Ready(TerrainSample)`, defined above, or `Pending { job }` with the `TerrainBuild`
  request of the terrain when it is Generated, its generator output is readable and its `TerrainBuild` result is absent from the
  derived store (model-terrain-biome §6.1). The grid of an authored terrain is read from the document and never pending.
  A Generated terrain whose generator output is not readable answers the SYN error (below), never `Pending`.
- **Errors:** `err:scene.not_found`, `err:terrain.not_found`, `err:terrain.non_finite` (a non-finite `x` or `z`, `details.field`),
  `err:generator.instance_not_found` and `err:generator.output_not_available` (a Generated terrain whose `HeightGrid` output is not
  readable by `qry:generator.output`, synthesis/commands.md; `details` as SYN defines them).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `\+ map.has(terrains(env.scene(State, Document, Scene)), Terrain)` | `err:terrain.not_found` | `REQ-ENV-029` |
| 3 | `env.not_finite(X) or env.not_finite(Z)` | `err:terrain.non_finite` | `REQ-ENV-029` |
| 4 | `is_generated(source(map.get(terrains(env.scene(State, Document, Scene)), Terrain))) and (\+ env.instance_exists(State, Document, source(map.get(terrains(env.scene(State, Document, Scene)), Terrain))))` | `err:generator.instance_not_found` | `REQ-ENV-030` |
| 5 | `is_generated(source(map.get(terrains(env.scene(State, Document, Scene)), Terrain))) and (\+ env.generator_output_readable(State, Document, source(map.get(terrains(env.scene(State, Document, Scene)), Terrain))))` | `err:generator.output_not_available` | `REQ-ENV-030` |
| 6 | `is_generated(source(map.get(terrains(env.scene(State, Document, Scene)), Terrain))) and (\+ derived.has_terrain_build(State, Terrain))` | `ok(Pending(terrain.build_job(State, Document, Scene, Terrain)))` | `REQ-ENV-029`, `REQ-ENV-112` |
| 7 | `true` | `ok(Ready(terrain.sample_at(State, Document, Scene, Terrain, X, Z)))` | `REQ-ENV-029` |

An authored terrain is read from the document and is never pending. `terrain.sample_at` is `TerrainSample` of `terrain_height`, `terrain_slope` and `terrain_layer` at `(X, Z)`, with `inside` false and all three values `None()` outside the footprint (`model-terrain-biome.md` section 2.1).

### type:BiomeQuery — Payload enum of the `biome` namespace

- **Owner:** ENV

One variant per `qry:biome.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum BiomeQuery {
    Evaluate { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, x: f64, z: f64 },
}
```

### qry:biome.evaluate — Biome at a point

- **Satisfies:** REQ-ENV-026, REQ-ENV-112
- **Gating:** REQ-ENV-026, REQ-ENV-112, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, x: f64, z: f64 }`
- **Result:** `QueryOutcome<BiomeEvaluation>` (model-terrain-biome §3.1). The grid passed to `biome_at` is the authored grid, or the
  generator output grid of a Generated terrain (model-terrain-biome §2); when that output is readable but its `TerrainBuild` result is
  absent the result is `Pending { job }` with the `TerrainBuild` request, and no value is guessed (AC-ENV-030.2).
- **Errors:** `err:scene.not_found`, `err:terrain.non_finite`, `err:generator.instance_not_found`, `err:generator.output_not_available`
  (as for `qry:terrain.sample`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `env.not_finite(X) or env.not_finite(Z)` | `err:terrain.non_finite` | `REQ-ENV-026` |
| 3 | `is_generated(source(env.the_terrain(env.scene(State, Document, Scene)))) and (\+ env.instance_exists(State, Document, source(env.the_terrain(env.scene(State, Document, Scene)))))` | `err:generator.instance_not_found` | `REQ-ENV-030` |
| 4 | `is_generated(source(env.the_terrain(env.scene(State, Document, Scene)))) and (\+ env.generator_output_readable(State, Document, source(env.the_terrain(env.scene(State, Document, Scene)))))` | `err:generator.output_not_available` | `REQ-ENV-030` |
| 5 | `env.scene_terrain_generated(env.scene(State, Document, Scene)) and (\+ derived.has_terrain_build(State, env.the_terrain_id(env.scene(State, Document, Scene))))` | `ok(Pending(terrain.build_job(State, Document, Scene, env.the_terrain_id(env.scene(State, Document, Scene)))))` | `AC-ENV-030.2`, `REQ-ENV-112` |
| 6 | `true` | `ok(Ready(biome.evaluation_at(State, Document, Scene, X, Z)))` | `REQ-ENV-026`, `REQ-ENV-030` |

The terrain is the scene's one terrain (`MAX_TERRAINS_PER_SCENE = 1`); a scene without a terrain evaluates with elevation `0.0` and slope `0.0` (`model-terrain-biome.md` section 3.1). `biome.evaluation_at` is `BiomeEvaluation` with the four field values and the result of `biome_at`.

### type:ScatterQuery — Payload enum of the `scatter` namespace

- **Owner:** ENV

One variant per `qry:scatter.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ScatterQuery {
    PreviewTile { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, tile: TileIndex, stage: TileStage },
    OverrideStatus { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Option<Id<ScatterRule>> },
}
```

### qry:scatter.preview_tile — Tile result for inspection

- **Satisfies:** REQ-ENV-045, REQ-ENV-112
- **Gating:** REQ-ENV-045, REQ-ENV-112, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Id<ScatterRule>, tile: TileIndex, stage: TileStage }`
- **Result:** `TileResult` (incremental §4) for the stage, or `Pending` with the `ScatterTile` job request. For the `Final` stage the placements carry their `MemberFingerprint` (scatter.md §3, §6.1), which the caller supplies to `scatter.override_set`.
- **Errors:** `err:scene.not_found`, `err:scatter.not_found`, `err:scatter.tile_out_of_extent`, `err:scatter.candidate_budget_exceeded` (defensive, scatter.md §5).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `\+ map.has(scatter_rules(env.scene(State, Document, Scene)), Rule)` | `err:scatter.not_found` | `REQ-ENV-045` |
| 3 | `\+ scatter.tile_in_extent(env.scene(State, Document, Scene), Tile)` | `err:scatter.tile_out_of_extent` | `REQ-ENV-045` |
| 4 | `scatter.candidate_bound_violated(env.scene(State, Document, Scene), Rule)` | `err:scatter.candidate_budget_exceeded` | `REQ-ENV-052` |
| 5 | `\+ derived.has_tile_stage(State, Scene, Rule, Tile, Stage)` | `ok(Pending(scatter.tile_job(State, Scene, Rule, Tile, Stage)))` | `REQ-ENV-045`, `REQ-ENV-112` |
| 6 | `true` | `ok(Ready(scatter.tile_result(State, Scene, Rule, Tile, Stage)))` | `REQ-ENV-045` |

A missing scene is `err:scene.not_found` (row 1), as in the other queries of the namespace; a scene that holds no such rule is `err:scatter.not_found` (row 2). For the `Final` stage the placements carry their `MemberFingerprint`.

The result is the same value the renderer and export use; there is no separate preview computation (ADR-0003).

### qry:scatter.override_status — Status of stored overrides

- **Satisfies:** REQ-ENV-064, REQ-ENV-112
- **Gating:** REQ-ENV-064, REQ-ENV-112, REQ-ENV-110
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, scene: Id<Scene>, rule: Option<Id<ScatterRule>> }`
- **Result:** `Vec<(DerivationKey, OverrideStatus)>` in key order.
- **Errors:** `err:scene.not_found`, `err:scatter.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ scene.exists(State, Document, Scene)` | `err:scene.not_found` | `REQ-ENV-001` |
| 2 | `is_some(Rule) and (\+ map.has(scatter_rules(env.scene(State, Document, Scene)), unwrap(Rule)))` | `err:scatter.not_found` | `REQ-ENV-064` |
| 3 | `env.first_missing_final_for(State, Document, Scene, Rule) \== None()` | `ok(Pending(env.first_missing_final_job_for(State, Document, Scene, Rule)))` | `REQ-ENV-064`, `REQ-ENV-112` |
| 4 | `true` | `ok(Ready(scatter.override_statuses(State, Document, Scene, Rule)))` | `REQ-ENV-064` |

A key whose tile result is absent makes the whole answer `Pending`, never a guess (section text). `Orphan` is decided by the single orphan rule of `scatter.md` section 6.2.

`Orphan` is decided by the single orphan rule of scatter.md §6.2 (absence from `F` of the tile, or a fingerprint mismatch).
A key whose tile result is absent is reported as `Pending` for the whole query, never guessed.

## Query rules

- Queries never write `overrides`, never allocate ids, and never change the revision. Test `TEST-ENV-044` checks that the
  document's `ContentHash` is unchanged after every query of this file.
- A query returns `Pending` instead of blocking. Completed jobs re-enter as `Command::EffectResult` and are stored under
  their keys (ARCH §14); a repeated query then returns `Ready`.
- Query error codes are the codes of the command set (errors.md); a query never invents a code.

## Limits

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.env_objects_page_max` | `1000` | objects per page | `REQ-ENV-112` |
