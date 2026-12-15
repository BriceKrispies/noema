# Chunking, per-tile seeds, incremental regeneration and the edit classes

Owner: ENV. Decisions: ADR-0701 (members derived, overrides keyed), ADR-0702 (tile grid as the spatial partition),
ADR-0703 (tile neighbourhood), ADR-0708 (member fingerprint), ADR-0709 (radii bounded by the tile side), ADR-0710 (candidates
are density-independent). Rules of ARCH apply: keys are content hashes and no dependency graph is stored
(incremental-computation.md §5). This file states, per edit class, exactly which values are recomputed.

## 1. ChunkConfig

### type:ChunkConfig

- **Owner:** ENV

```rust
pub struct ChunkConfig {
    pub tile_m: TileSize,                       // side of a tile in metres
    /// Maximum number of tiles per scene; `tiles_per_side_x * tiles_per_side_z <= MAX_TILES_PER_SCENE`.
    pub max_tiles: u32,                         // = MAX_TILES_PER_SCENE (65 536), stored for transparency; may only be lowered
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TileSize { M8, M16, M32, M64, M128 }   // 8, 16, 32, 64, 128 metres

/// Side of a tile in metres. `tile_m(TileSize::M8) = 8.0`, `M16 = 16.0`, `M32 = 32.0`, `M64 = 64.0`, `M128 = 128.0`.
pub fn tile_m(size: TileSize) -> f64;
```

Default: `TileSize::M32`, `max_tiles = 65 536`. A scene of extent 4096 m needs 128 × 128 = 16 384 tiles at 32 m, within
the limit. Changing `tile_m` changes every tile key and recomputes every scatter result of the scene (class H, §5).

Tile size and rules. Every rule's `min_distance_m` and every exclusion radius must be at most `tile_m(size)`, and every
rule must satisfy the candidate bound of `scatter.md` §5 at that size (ADR-0709). `scene.set_chunking` is refused with
`err:scene.chunking_invalid` when a rule would violate either bound at the new size.

## 2. Tile geometry

### type:TileIndex

- **Owner:** ENV

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct TileIndex { pub ix: i32, pub iz: i32 }

/// Tile of a world XZ point. Half-open rectangles: `ix = floor((p.x − extent.min.x) / tile_m(size))`, same for z.
/// `None` for points outside the extent.
pub fn tile_of(extent: &Aabb2, tile_m: TileSize, p: Vec2) -> Option<TileIndex>;

/// Tile counts `(nx, nz)` with `nx = ceil((extent.max.x − extent.min.x) / tile_m(size))`, same for z.
pub fn tile_counts(extent: &Aabb2, tile_m: TileSize) -> (u32, u32);
```

Tile rectangle: `[extent.min.x + ix·T, extent.min.x + (ix+1)·T) × [extent.min.z + iz·T, extent.min.z + (iz+1)·T)`,
intersected with `extent` for candidate tests, where `T = tile_m(size)`.

```noema incremental.tile_geometry
def incremental.tile_count_axis :: f64 -> f64 -> u64.
incremental.tile_count_axis(Side, T) := f64.ceil_to_u64(Side / T).

def incremental.tile_counts :: aabb2 -> f64 -> pair(u64, u64).
incremental.tile_counts(E, T) :=
    Pair(incremental.tile_count_axis(aabb2.max_x(E) - aabb2.min_x(E), T), incremental.tile_count_axis(aabb2.max_z(E) - aabb2.min_z(E), T)).

def incremental.tile_of :: aabb2 -> f64 -> f64 -> f64 -> option(tile_index).
incremental.tile_of(E, T, Px, Pz) :=
    (   aabb2.contains(E, Px, Pz)
    ->  Nx is incremental.tile_count_axis(aabb2.max_x(E) - aabb2.min_x(E), T),
        Nz is incremental.tile_count_axis(aabb2.max_z(E) - aabb2.min_z(E), T),
        Some(TileIndex(min(f64.floor_to_i32((Px - aabb2.min_x(E)) / T), Nx - 1), min(f64.floor_to_i32((Pz - aabb2.min_z(E)) / T), Nz - 1)))
    ;   None() ).
```

The block states `tile_counts` and `tile_of`. The quotients are `f64` divisions, the ceiling and the floor are exact. `aabb2.contains` is inclusive at both ends, the test that `scatter.md` section 4.5 states for the scene extent; a point on the maximum edge of an extent whose side is a multiple of the tile side would get the index equal to the tile count of that axis, one past the last tile; the index is clamped to the last tile of the axis (`count - 1`), so every point of the closed extent lies in a tile.

## 3. Spatial index: the tile grid (ADR-0702)

The scene's spatial index is the tile grid itself. There is no second index structure. A loose quadtree (Ulrich's
loose octree, quadtree in 2D, where nodes overlap their neighbours by a looseness factor of 2) was considered and
rejected: it is designed for objects that move each frame (Ulrich, "Notes on spatial partitioning"), and ENV's objects
move only by command. A uniform grid answers every query ENV needs in constant time per cell and has one partition for
authored objects and derived members. The grid is defined in `spatial-lod.md` §1.

## 4. Derived values and their keys

| Value | Key (canonical encoding hashed with `blake3::hash`) | Inputs of the key |
|---|---|---|
| Terrain build (`TerrainBuildOutput`) | `TerrainBuildInput` | The full `Terrain` value and its grid. |
| Tile candidates `C_r(T)` | `TileCandidateInput` | `scene.seed`; rule `stream_key`, `min_distance_m`, `cluster` (`mean_size`, `radius_m`); the tile origin `(extent.min, tile_m)`; the tile index. Nothing else (ADR-0710). |
| Accepted set `A_r(T)` | `TileAcceptedInput` | `TileCandidateInput` hash; `density_per_m2`, `density_field`, `elevation_m`, `slope_rad`, `moisture`, `temperature`, `biomes`, `allow_submerged` of the rule; the terrain samples and layers that `terrain_height` and `terrain_slope` read inside the rectangle plus one cell on each side; the climate fields (canonical `ParamField`s); the terrain's `water_level_m`; the biome table of the scene (canonical, sorted by id). |
| Final set `F_r(T)` and placements `P_r(T)` | `TileFinalInput` | `TileAcceptedInput` hashes of `T` and of the eight neighbours, for the rule and for every exclusion target (each cached `Accepted` result holds the positions that §4.6 of `scatter.md` reads); `min_distance_m` and each exclusion radius; the rule's `members` canonical bytes (including `footprint_m`) and `scale`; `scene.seed`; the art inputs of feature admission, `pixels_per_metre` (f64 bits) and `detail` (`DetailDensity` canonical bytes). A Final result is therefore a function of its key alone. |
| Instance set | `InstanceSetInput` | Ordered `(ObjectKey, Transform, seed, ground_snap, ground_offset_m)` list of the source and the `content` value, and the key of the scene's `TerrainBuildInput` (or the marker "no terrain"). The terrain key is an input because the effective height of a ground-snapped object reads the terrain (model-scene, "Effective height"); two requests with equal keys therefore give equal instance sets after any sculpt (REQ-ENV-013). |
| Visibility set | `VisibleSetInput` | The view (`ViewSpec` canonical bytes), `LodPolicy`, the scene's `SpatialIndex` cell hashes of the view. |

Key rule: two requests with equal canonical encodings have equal keys (ARCH REQ-ARCH-014). Every key includes the
`DerivedKind` of ARCH (`JobOutput(JobKind::ScatterTile)`, `JobOutput(JobKind::TerrainBuild)`, or the ENV kinds
listed in `_interfaces.md`).

### type:TileKey

- **Owner:** ENV

```rust
pub struct TileKey { pub rule: Id<ScatterRule>, pub tile: TileIndex, pub stage: TileStage, pub hash: ContentHash }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TileStage { Candidates, Accepted, Final }

/// One stored result of a tile stage, as a derived value (ARCH DerivedValue::Bytes, canonical encoding).
pub struct TileResult {
    pub key: TileKey,
    pub candidates: Option<Vec<ScatterCandidate>>,   // Candidates stage
    pub accepted: Option<Vec<AcceptedPoint>>,        // Accepted stage: keys and positions (scatter.md §3)
    pub placements: Option<Vec<ScatterPlacement>>,   // Final stage: P_r(T), after admission, before overrides
}
```

The stage split is deliberate: `Accepted` is stored separately so that a change to a density, filter or biome recomputes
the accepted stage without its candidate generation (class G), and a change to a neighbour's `Accepted` set recomputes
only the `Final` stage of this tile.

### 4.1 ScatterTile job input

Each stage of a tile is one `JobKind::ScatterTile` request (ARCH `JobRequest`, effects-jobs.md §3.1). Its job input is the
canonical encoding of one `ScatterTileInput`; `TileKey::hash` is `blake3::hash` of that encoding, and `JobInput` is `Inline`
up to `JOB_INPUT_INLINE_MAX` and `ByHash` above it (effects-jobs.md §3.1). The encoding is the DATA encoding of each field,
in declaration order, with the variant index of the enum as its first byte.

```rust
/// Input of one ScatterTile job: one stage of one tile of one rule. Variant index 0 = Candidates, 1 = Accepted, 2 = Final.
pub enum ScatterTileInput {
    /// Exactly the key inputs of `TileCandidateInput` (§4 table): `stream_key`, `min_distance_m`, `cluster`, the tile
    /// origin (`extent`, `tile_m`), the tile index and the scene seed. No other rule field is included (ADR-0710).
    Candidates { stream_key: SmolStr, min_distance_m: f64, cluster: Option<Cluster>, tile: TileIndex, extent: Aabb2,
                 tile_m: TileSize, seed: Seed },
    /// The key inputs of `TileAcceptedInput` (§4 table): the Candidates result of the tile (`candidates`, ascending
    /// index), the accepted-set fields of the rule (`filters`), the terrain samples and layers of the rectangle plus one
    /// cell (`terrain`, `None` without a terrain), the climate fields, and the scene's biome table sorted by id.
    Accepted { candidates: Vec<ScatterCandidate>, filters: AcceptedRuleFields, tile: TileIndex,
               terrain: Option<TerrainSamples>, climate: ClimateFields, biomes: Vec<Biome> },
    /// The key inputs of `TileFinalInput` (§4 table). `own` is the tile's own Accepted result (`AcceptedPoint`, ascending
    /// candidate index); `neighbours` holds the Accepted result of every tile that §4.6 of scatter.md reads, ordered by
    /// (rule key, ix, iz). `rule` holds `min_distance_m`, the exclusion radii and targets, `members` (with `footprint_m`)
    /// and `scale`. `art` carries the admission inputs (§4.7 of scatter.md).
    Final { rule: FinalRuleFields, tile: TileIndex, own: Vec<AcceptedPoint>, neighbours: Vec<NeighbourAccepted>,
            terrain: Option<TerrainSamples>, seed: Seed, art: FeatureAdmissionInput },
}

/// The fields of a rule that decide the accepted set (§4 table). `TerrainSamples` carries the terrain's `water_level_m`.
pub struct AcceptedRuleFields {
    pub density_per_m2: f64,
    pub density_field: Option<ParamField>,
    pub elevation_m: FieldRange,
    pub slope_rad: FieldRange,
    pub moisture: FieldRange,
    pub temperature: FieldRange,
    pub biomes: Vec<Id<Biome>>,
    pub allow_submerged: bool,
}
/// The fields of a rule that decide the final set and placements (§4 table; scatter.md §1 for the types).
pub struct FinalRuleFields {
    pub min_distance_m: f64,
    pub exclusions: Vec<ExclusionRule>,
    pub members: Vec<Member>,                   // each with footprint_m
    pub scale: FieldRange,
}

/// The Accepted result of one tile that a Final stage reads (scatter.md §4.6): the tile index, the rule it belongs to
/// (`ScatterRule` key or, for an exclusion target, the target rule's key) and its `AcceptedPoint` list.
pub struct NeighbourAccepted { pub rule: Id<ScatterRule>, pub tile: TileIndex, pub accepted: Vec<AcceptedPoint> }

/// The art inputs of feature admission (scatter.md §4.7): `pixels_per_metre` as f64 bits and `DetailDensity` canonical bytes.
pub struct FeatureAdmissionInput { pub pixels_per_metre: f64, pub detail: DetailDensity }
```

Byte layout of the Final input (the largest stage; the others follow the same rules): variant byte (1), `rule` canonical bytes,
`tile` as `ix` and `iz` in `i32` (8), `own` count `u32` (4) then 50 bytes per entry (`DerivationKey` 34 bytes, position 2 × f64 = 16),
`neighbours` count `u32` (4) then per entry `rule` (16), `tile` (8), count `u32` (4) and 50 bytes per point, `terrain` flag (1)
and its samples, `seed` u64 (8), `pixels_per_metre` f64 bits (8), `detail` bytes. Lengths are bounded by `MAX_CANDIDATES_PER_TILE`,
`MAX_PLACEMENTS_PER_TILE` and `MAX_TILES_PER_SCENE` (limits.md), so the encoding has a finite maximum size.

Request order and Pending. A query or index build that needs the Final result of a tile (queries.md `qry:scatter.preview_tile`,
spatial-lod §1.3) requests the first missing stage in the order Candidates, Accepted, Final for that tile. The `Accepted` request
of a tile is issued before any `Final` request of its neighbours, and a `Final` request is built only when its own Accepted result
and every `NeighbourAccepted` result are present in the derived store. The `Pending` value names that one request.
The `Candidates` stage is complete before the `Accepted` stage reads it, and the `Accepted` stage of each neighbour is complete before the
`Final` stage reads it; a failed job leaves its key absent (errors.md).

## 5. Regeneration plan and edit classes

`RegenPlan` is the value that EDIT and PERF use to report what a command recomputes. It is computed by a pure function of
the old and new `Scene` and of the change set, with no timestamps.

### type:RegenPlan

- **Owner:** ENV

```rust
pub struct RegenPlan {
    pub terrain_builds: Vec<Id<Terrain>>,
    pub candidate_tiles: Vec<(Id<ScatterRule>, TileIndex)>,   // recomputed Candidates stage
    pub accepted_tiles: Vec<(Id<ScatterRule>, TileIndex)>,    // recomputed Accepted stage
    pub final_tiles: Vec<(Id<ScatterRule>, TileIndex)>,       // recomputed Final stage
    pub instance_sets: Vec<ObjectKey>,                        // content, transform, seed, band or visibility changed
    pub visibility_invalidated: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EditClass { A, B, C, D, E, F, G, H, I, J, K }

/// The change set of one command: the classes it triggers and the values it names.
pub struct ChangeSet {
    pub classes: Vec<EditClass>,
    pub rules: Vec<Id<ScatterRule>>,              // rules whose fields changed (classes F, G, I)
    pub objects: Vec<ObjectKey>,                  // objects or members whose instance sets change (A, B, C)
    pub terrain_rect: Option<SampleRect>,         // class D rectangle; `None` with `whole_footprint` for the whole footprint
    pub whole_footprint: bool,
}

/// Computes the plan for `old -> new` and the change set. Every class below is exhaustive for the command that names it (§6).
pub fn regen_plan(old: &Scene, new: &Scene, changed: &ChangeSet) -> RegenPlan;
```

`DEP(s)` is the set of rules `r ≠ s` whose exclusion list names `s`, or contains `AllOtherRules`, because `F_r(T)` reads
`A_s` of those rules (`scatter.md` §4.6). Whenever a class recomputes `accepted_tiles` of rule `s`, it also recomputes
`final_tiles` of every rule in `DEP(s)` over the 3 × 3 neighbourhood of each recomputed accepted tile of `s`.

Edit classes:

| Class | Edit | Recomputed | Not recomputed |
|---|---|---|---|
| A | Object-local fields of one `SceneObject`: `transform`, `visible`, `name`, `collider`, `interactive`, `ground_snap`, `ground_offset_m`, `band_override` | The instance set of the object in its old and new band; spatial-index cells of its old and new bounds; visibility. | Every tile, every terrain, every other object. |
| B | Add, delete or duplicate an authored `SceneObject`; a change of the placement content or `seed` of one object; a change from or to a light (`SceneObjectKind::Light`, ADR-0717) | The instance set of the object (old and new content); spatial-index cells. For a light there is no instance set and no cell (it has no bounds), so the only recomputation is the object list itself. | Every scatter tile. |
| C | Override set or clear (`scatter.override_set`, `scatter.override_clear`), and each hidden key of a bake | The instance set of the one member. | Any candidate, accepted or final set. |
| D | Terrain sculpt (`terrain.set_heights`) inside rectangle `R`, a change of `elevation` (whole footprint `R`), `terrain.create` and `terrain.delete` (whole footprint) | `terrain_builds` of that terrain (except `terrain.delete`); `accepted_tiles` of every tile of every rule whose tile rectangle intersects `R` expanded by one cell, and of `DEP`; `final_tiles` of the 3×3 neighbourhood of each changed accepted tile; instance sets of ground-snapped objects whose `(x, z)` lies in `R`, or of all ground-snapped objects for `terrain.create` and `terrain.delete`. | Candidate stages (terrain does not enter `C`, ADR-0710); tiles whose rectangles, expanded by one cell, miss `R`. |
| E | Terrain `layers`, `cliffs` or `name`; a biome name change; scene `layers` (depth partition); `atmosphere` | None scatter-related. For `scene.set_layers`: the instance sets of objects whose band changed. | Candidates, accepted and final sets. |
| F | Scatter rule `min_distance_m`, `cluster`, `stream_key` (candidate stage changes); `members` (including a member's `footprint_m`) or `scale` (final stage only); rule creation and deletion | For `min_distance_m`, `cluster`, `stream_key`: `candidate_tiles`, `accepted_tiles` and `final_tiles` of every tile of the rule, then `DEP`. For `members` and `scale`: `final_tiles` of every tile of the rule only. For `rule_create`: all three for the new rule, and `final_tiles` of `DEP` of the new rule in every tile. For `rule_delete`: `final_tiles` of `DEP` of the removed rule in every tile. | Other rules' candidate stages; other rules' accepted sets. |
| G | Accepted-set field of a rule: `density_per_m2`, `density_field`, `elevation_m`, `slope_rad`, `moisture`, `temperature`, `biomes`, `allow_submerged`; a climate field (`scene.set_climate`, for every rule); `terrain.water_level_m` (for rules with `allow_submerged = false`); a biome create, delete, or a change of `priority` or of a filter field (for every rule whose `biomes` list is non-empty) | `accepted_tiles` of every tile of each affected rule, then `final_tiles` of each tile and its neighbours, and `DEP`. | Candidate stages. |
| H | Scene `seed`, `ChunkConfig::tile_m`, scene `extent` | Every candidate stage of every rule, then every accepted and final stage of every rule. | Terrain builds (their key does not contain the seed, the tile size or the extent). |
| I | Exclusion radius or exclusion target of rule `r` | `final_tiles` of the 3 × 3 neighbourhood of every tile of `r`. | Candidates, accepted sets of any rule. |
| J | Art direction change (`artdir.*`, ART): `pixels_per_metre` changes the canonical-pixel meaning of LOD thresholds and parallax reference and the feature admission of scatter (ADR-0718); `detail` changes the admission; a palette or material change | `final_tiles` of every tile of every rule, only when `pixels_per_metre` or `detail` changed (the admission of §4.7 of `scatter.md`); `visibility_invalidated` when `pixels_per_metre` changed. A palette or material change recomputes nothing. | Every candidate and accepted stage; the neighbourhood set `F_r(T)` of every tile (only `P_r(T)` changes); instance sets of palette or material changes. |
| K | `scatter.bake_tile` | Class C for each hidden member key; class B for each new authored object. | Any tile stage. |

Note on H: `extent` changes the tile grid and therefore every tile key, but terrain builds do not depend on the extent, so
they are kept. The scene terrain is also independent of the tile size.

Invalidation radius of every class is at most one tile (the 3×3 neighbourhood), except class H which is the whole scene.
This holds because every spacing and exclusion radius is at most the tile side (ADR-0709). The bound is tested by
`TEST-ENV-027` and `TEST-ENV-028`.

## 6. Command-to-class mapping

| Command | Class |
|---|---|
| `scene.create`, `scene.rename`, `scene.delete` | none: a new scene has no derived values, and a rename or a deletion changes no tile (the derived values of a deleted scene are unreferenced) |
| `scene.report_triggers` | none: it changes no state (commands-scene.md), so it has no `scene.changed` event and no derived value |
| `scene.set_extent`, `scene.set_seed`, `scene.set_chunking` | H |
| `scene.set_climate` | G (every rule) |
| `scene.set_atmosphere`, `scene.set_layers` | E |
| `scene.set_lod` | `visibility_invalidated` only (view-dependent values, no tile) |
| `scene.set_wind` | none (wind affects simulation runs keyed by the scene hash, REQ-ENV-105). Light objects are edited by `scene.object_*` (class A, B or none, see §5) |
| `scene.object_add`, `scene.object_delete`, `scene.object_duplicate` | B |
| `scene.object_update` | A for object-local fields (`transform`, `visible`, `name`, `collider`, `interactive`, `ground_snap`, `ground_offset_m`, `band_override`); B when `content` or `seed` changed. Every `SceneObjectValue` field is classified here: no field is unclassified. |
| `scene.object_move` | none. The draw order (`Scene::object_order`) is an input of no ENV derived value: instance sets keep `ObjectKey` order and scatter does not read objects. Renders that use the order are keyed by the scene's content hash, which changes with the order (REQ-ENV-012). |
| `scatter.override_set`, `scatter.override_clear` | C |
| `scatter.bake_tile` | K |
| `terrain.set_heights` | D (rectangle `R`) |
| `terrain.create`, `terrain.delete` | D (whole footprint) |
| `terrain.update` | D (whole footprint) when `elevation` changed; G for rules with `allow_submerged = false` when `water_level_m` changed; E when only `layers`, `cliffs` or the name changed |
| `biome.create`, `biome.delete` | G when a rule's `biomes` list is non-empty; none otherwise |
| `biome.update` | G when `priority` or a filter field changed; E when only the name changed |
| `scatter.rule_update` | the union of the classes of the changed fields (rule diff) |
| `scatter.rule_create`, `scatter.rule_delete` | F (§5) |
| `artdir.*` (ART) | J |

## 7. Overrides and EDIT conflicts (REQ-ENV-064)

An override is a stored record keyed by the member key (`DerivationKey`, model-scene §3.x) with a `MemberFingerprint` (ADR-0708). It survives every edit
class that keeps the member's position and instance seed. It becomes an orphan (`scatter.md` §6.2) when its key leaves
`F` or when the member's fingerprint changes. ENV does not create conflicts itself. For each orphan created by a
command, the command result lists the orphan keys in the `scene.changed` event, and EDIT's `conflict.*` mechanism (`cfl`)
records one conflict per orphan, with the derived key as the conflict's anchor (EDIT defines the conflict record). This
keeps manual edits from being silently lost.

## 8. Bake of members into authored objects

`scatter.bake_tile` converts the final members of one tile into authored `SceneObject` values with `ObjectContent`
copied from the member and `transform` from the placement. Baked objects are ordinary authored objects after the
command. The overrides of the tile are consumed: their transform, content and seed values are written into the baked
objects (commands-scatter step 3) and are not kept. Then, for every key of the tile's placements `P_r(T)` (§4.7 of
`scatter.md`), `scatter.bake_tile` sets the entry of `overrides` to exactly `ObjectOverride { hidden: true, fingerprint }`
with the fingerprint of that placement: an existing entry for the key is replaced, and a key without one gets a new
entry. No other entry changes. Candidates that are not in `P_r(T)` are not visible and get no entry, so the number of
entries written is `|P_r(T)| <= MAX_PLACEMENTS_PER_TILE`. The overrides count after the bake, `Scene::overrides` less the
entries replaced plus `|P_r(T)|`, must not exceed `MAX_SCENE_OVERRIDES` (limits §1); a bake that would exceed it fails with
`err:scene.limit_exceeded` (`details.field = "overrides"`) before anything is written. The command is one undo step
(DEF-ENV-R1-019, AC-ENV-065.3).

## 9. Derived-store budget

Tile results are the bulk of ENV's derived data. Their size is bounded by the candidate and placement limits. Byte
figures are of the fixed-width accounting layouts below, not of a serialized form:

| Layout | Fields and bytes | Size |
|---|---|---|
| `ScatterCandidate` | `index` u32 (4), `position` 2 × f64 (16), `parent` flag u8 (1) and u32 (4) | 25 B |
| member key (`DerivationKey`, model-scene §3.x) | DATA encoding: root variant varint (1) and `Id` (16), `node_path` length (1), `semantic_key` length (1) and `tile.ix.iz` (12), `ordinal` varint (3) | 34 B (`MEMBER_KEY_MAX_BYTES`, limits §4) |
| `ScatterPlacement` | `key` (34), `transform` 10 × f64 (80), `instance_seed` u64 (8), `member` u8 (1), `fingerprint` (16) | 139 B |
| Instance entry | `ObjectKey` variant (1) and `Scatter` key (34), `Transform` (80) | 115 B |
| ScatterTile job input, Final stage (§4.1) | variant (1), tile (8), `own` count (4) and 50 B per point, `neighbours` count (4) and per neighbour rule (16), tile (8), count (4), 50 B per point; seed (8), `pixels_per_metre` (8) | 50 B per accepted point; neighbour lists bounded by `MAX_CANDIDATES_PER_TILE` |

Totals: candidates of one tile at most `MAX_CANDIDATES_PER_TILE · 25 B` (1 638 400 B); placements of one tile at most
`MAX_PLACEMENTS_PER_TILE · 139 B` (9 109 504 B); instances of one set at most `MAX_INSTANCES_PER_SET · 115 B` (7 536 640 B).
`limits.md` §6 states these. The derived store evicts by PERF's `EvictionPolicy` (incremental-computation.md §4); eviction
changes only speed, never a result, because every value is recomputable from its key.

## 10. Determinism of partial recomputation

Recomputing only some tiles yields the same bytes as recomputing all tiles from scratch. The proof obligation is the
neighbourhood rule (`scatter.md` §4.6): every final set reads only accepted sets whose keys are in its key, and the
accepted sets of the classes above are recomputed for every tile that their key depends on. Test `TEST-ENV-029` checks
equality of the full regeneration and the incremental regeneration over random edit sequences.

## 11. Edit classes of composition, tile layers and tile rules

Added by the scene slice. The classes extend the table of section 5 and the mapping of section 6; a command not named here keeps its class.

| Class | Edits | What is recomputed |
|---|---|---|
| L | an override entry, a custom property, a group or parent change of one object | the resolved value of that object and, for a group, its subtree; derived tiles of scatter are unchanged unless the object's transform changed |
| M | an edit of an asset, a variant base, a template or a nested scene's source | every holder of the edited entity (the reverse closure of `qry:scene.containing`), by key of the source's content hash; holders with an override on the edited property keep their value |
| N | nesting, lineage or template rebase | the holder's whole resolution; cycle and depth are checked before the change is stored |
| P | cells of one tile layer (`tilelayer.edit_cells`, `fill`, `pin_region`) | the resolved tiles of the edited cells and their 8 neighbours (the resolution window of `tile-rules.md` §4), by chunk |
| Q | a tile kit edit (`tilerule.*`) or `tilelayer.set_kit` | every chunk of every layer that uses the kit, by kit content hash; stored cells are unchanged |

Determinism of partial recomputation (section 10) holds for these classes: the result after any edit sequence equals the result of a full recomputation (REQ-ENV-135, REQ-ENV-145, REQ-ENV-155).
