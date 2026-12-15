# Spatial index, visibility culling, level of detail and instancing

Owner: ENV. Decisions: ADR-0702 (uniform grid, cell = tile), ADR-0707 (LOD never changes canonical output). Inputs:
REN `ValidProjection` and `ViewSpec` (projection.md, pipeline.md §2), GEO `Aabb3::transformed`, DATA `world_transforms`,
GRM `GrmOutput::bounds`, `incremental.md` (tiles).

## 1. SpatialIndex

### type:SpatialIndex

- **Owner:** ENV

```rust
/// Uniform grid over the scene extent. Cell size is the tile size (`ChunkConfig::tile_m`), so cell `(ix, iz)` is
/// the tile `(ix, iz)` of `incremental.md` §2. Derived value, built by `spatial_build` (§1.2) from the scene, the
/// effective `ArtDirection` and the Final tile results (§1.3); never stored.
pub struct SpatialIndex {
    pub extent: Aabb2,
    pub tile_m: TileSize,
    pub nx: u32,
    pub nz: u32,
    /// Authored objects per cell. An object is listed in every cell its world XZ bounds overlap (inclusive).
    pub authored: Vec<Vec<ObjectKey>>,          // row-major, index = iz * nx + ix; each list sorted by ObjectKey
    /// Scatter members per cell (the final placements of the tile; overrides applied).
    pub scatter: Vec<Vec<ObjectKey>>,           // same indexing; sorted by ObjectKey
    /// Each object's world bounds, keyed by ObjectKey (for exact tests).
    pub bounds: OrdMap<ObjectKey, Aabb3>,       // ordered; DATA ADR-0009 style
    /// Every object that is drawn: authored objects with `visible`, scatter members not hidden by an override.
    /// Lights are absent (§1.1). Keys are ordered by ObjectKey.
    pub placed: OrdMap<ObjectKey, PlacedObject>,
}

/// The effective values of one drawn object after overrides (model-scene §3, `ObjectOverride`).
pub struct PlacedObject {
    pub content: ObjectContent,                 // effective content (override content where set)
    pub transform: Transform,                   // effective transform, world space; authored: translation.y is the effective height (§5.1)
    pub seed: Seed,                             // effective instance seed
    pub band: SmolStr,                          // depth band of the object (depth-render.md §2)
}
```

### 1.2 Construction

```text
spatial_build(scene: &Scene, art: &ArtDirection, finals: &FinalTiles) -> Result<SpatialIndex, EnvError>
    // Pure. No error code of its own: every admission and budget failure is already in `finals` (scatter.md §4.7, §5).
    for each authored object in key order (lights excluded, §1.1):
        bounds[key] = object_bounds(obj)                      // effective height included
        placed[key] = PlacedObject { content, transform with translation.y = effective_height, seed, band }
    for each (rule, tile) in finals, members in key order:
        p = member placement (scatter.md §4.7) with the override of its key applied (scatter.md §6.2):
            hidden override: omitted; otherwise content, transform and seed replace the generated values where set
        bounds[key] = member_bounds(member, p);  placed[key] = PlacedObject { ... }
    for each key in key order: append key to every overlapped cell, in ascending cell order (iz, ix)
    sort each cell list                                        // keys are unique, so sorting is total
```

Scatter members are inserted per tile from the Final `TileResult` placements. The index is therefore a function of the scene,
`art` and the Final results, and of nothing else. Each list is sorted at the end of construction (keys are unique, so sorting is total).

### 1.3 Inputs read from the derived store

```text
FinalTiles = OrdMap<(Id<ScatterRule>, TileIndex), TileResult>     // the Final stage of every tile of every rule whose
                                                                   // rectangle meets scene.extent (scatter-set.md §2 step 1)

final_tiles(scene: &Scene, art: &ArtDirection, store: &DerivedStore) -> QueryOutcome<FinalTiles>
    for each rule of scene.scatter_rules in key order, for each tile (ix, iz) in ascending order:
        key = TileKey { rule, tile, stage: Final, hash } with hash from the inputs of incremental §4.1 (art included)
        if store has key: take the result
        else: return Pending { job } with the first missing request of that tile in the order
              Candidates, Accepted, Final (incremental §4.1); the Final request is built only when every Accepted result it reads is present
    return Ready(finals)
```

`final_tiles` is the only way the derived store enters the index. Its absence is reported as `Pending`, never guessed.
The index is therefore complete or absent: a partial set of tiles never produces a partial index.

### 1.1 Object bounds

```text
content_bounds(Asset{asset, ..})     = union of node geometry bounds (GEO Aabb3) of the asset, each transformed by
                                       its world transform (DATA world_transforms) into the asset's space
content_bounds(Generated{instance})  = GrmOutput::bounds of the instance output, or the SYN generator's output
                                       bounds when the instance is not a grammar kind
object_bounds(obj)                   = None when obj.kind is Light (model-scene §3.x: no geometry, no bounds);
                                       otherwise content_bounds(placement content of obj.kind).transformed(&Transform{ translation: (x, effective_height, z), ..obj.transform }.to_affine())
                                       // effective_height of model-scene ("Effective height of a ground-snapped object")
member_bounds(member, placement)     = content_bounds(member.content).transformed(&placement.transform.to_affine())
```

`Aabb3::transformed` (GEO) gives the bounds of the eight transformed corners. Bounds are conservative: they may be
larger than the content, never smaller, so culling by bounds never removes a visible object.

### 1.2 Cell queries

```rust
/// Cells whose rectangle intersects the XZ rectangle `r`, in ascending `(iz, ix)` order.
pub fn cells_overlapping(index: &SpatialIndex, r: &Aabb2) -> Vec<(u32, u32)>;
```

The query is exact on cell rectangles (half-open, §incremental 2). Cost: `O(cells in r)`. The cell count of a 4096 m
extent at 32 m tiles is 16 384, and a view covers at most the cells of its footprint.

## 2. LodPolicy

### type:LodPolicy

- **Owner:** ENV

```rust
pub struct LodPolicy {
    /// `Exact`: every visible object is drawn at `LodLevel::Full`; culling is exact (§3). Required for canonical output.
    /// `Approximate`: objects below `thresholds_px` are drawn at the reduced level. Allowed only for the viewport
    /// (GPU preview), never for an export (ADR-0707, which applies ADR-0004). A stored `Approximate` mode is ignored by canonical
    /// output and by exports, which always use `Exact` (ADR-0711).
    pub mode: LodMode,
    /// Screen size thresholds in canonical pixels at zoom 1, ascending: `[cull_px, point_px]`.
    /// Default `[0.5, 4.0]`. Both finite, `0 < cull_px < point_px <= 1024`.
    pub thresholds_px: [f64; 2],
}

pub enum LodMode { Exact, Approximate }

pub enum LodLevel {
    Full,                                       // the content as authored
    Point,                                      // one point sample of the content's dominant colour band, size from the bounds
    Culled,                                     // not drawn
}
```

Selection (`lod_for`): `px = max(extent_x, extent_y) · pixels_per_metre` of the object's bounds projected by the view's
`ValidProjection` (REN), in canonical pixels at zoom 1. In `Exact` mode the result is `Full` for every visible object
(culling still applies). In `Approximate` mode: `px < cull_px` gives `Culled`, `px < point_px` gives `Point`, else
`Full`.

The `Point` level is a viewport proxy. It is never written to a canonical buffer (ADR-0707). It is one `PartGeometry::Point`
of the GRM envelope (flora-env 01 §6) at the bounds centre, with `size` equal to the bounds' larger horizontal extent.

```noema env.lod_policy
def env.lod_valid :: lod_policy -> bool.
env.lod_valid(P) :=
    f64.finite(array.at(thresholds_px(P), 0)) and f64.finite(array.at(thresholds_px(P), 1))
    and 0.0 < array.at(thresholds_px(P), 0)
    and array.at(thresholds_px(P), 0) < array.at(thresholds_px(P), 1)
    and array.at(thresholds_px(P), 1) =< limit.env_lod_threshold_max_px.

def env.lod_for :: lod_policy -> f64 -> lod_level.
env.lod_for(P, Px) :=
    (   mode(P) == Exact() -> Full()
    ;   Px < array.at(thresholds_px(P), 0) -> Culled()
    ;   Px < array.at(thresholds_px(P), 1) -> Point()
    ;   Full() ).
```

The block states the validation `0 < cull_px < point_px <= 1024` (both finite) and `lod_for` of section 2; `Px` is `max(extent_x, extent_y) * pixels_per_metre` of the projected bounds, which the section defines as a projection by REN's `ValidProjection`. `Exact` mode returns `Full` for every visible object.

## 3. Visibility culling (exact, both modes)

A visible set is computed for one `ViewSpec` (REN) and one band selection.

### type:VisibleSet

- **Owner:** ENV

```rust
pub struct VisibleSet {
    pub view_slab: Aabb3,                       // the world-space box the view can see (below)
    pub keys: Vec<ObjectKey>,                   // ascending
    pub lod: Vec<LodLevel>,                     // parallel to keys
    pub canonical: bool,                        // true exactly when the LodPolicy mode is Exact (queries.md qry:scene.visible)
}

/// World-space box of the view: the inverse image of the raster rectangle `[0, width) × [0, height)` over the depth
/// range `[depth_min, depth_max]` of the view (REN). Conservative: the box of the eight inverse corners.
pub fn view_slab(view: &ViewSpec, projection: &ValidProjection) -> Aabb3;   // REN inverse of ValidProjection
```

The band filter is `enum BandFilter { All, Named(SmolStr) }`. `BandSelectionSet::All` (depth-render §5.4) maps to `All`, which admits
every band, and `BandSelectionSet::One(sel)` maps to `Named(sel.band)`, which admits only the objects of that band. The parallax
and haze of `sel` are not used here. `qry:scene.visible` takes the `BandSelectionSet` and applies this mapping.

Algorithm `visible_instances(index, view, bands: BandFilter, policy)` (`visible_set` wraps it and sets `canonical = policy.mode == Exact`):

```text
slab = view_slab(view, projection)
rect = Aabb2 of slab's XZ projection (min.x, min.z, max.x, max.z)
for cell in cells_overlapping(index, rect):                      // ascending (iz, ix)
    for key in index.authored[cell] ∪ index.scatter[cell]:       // merged in key order, no duplicates
        if key already emitted: continue                          // an object spanning cells is emitted once
        b = index.bounds[key]
        if not b.intersects(slab): continue                       // inclusive test
        if !admits(bands, index.placed[key].band): continue       // All: always; Named(n): band == n (depth-render.md §2)
        emit key with lod_for(key, view, policy)
return VisibleSet sorted by key
```

Because cells are half-open and objects are listed in every overlapped cell, each object is reached in one or more cells;
the `already emitted` set gives exactly-once output. The set is an ordered set (no hash map).

Exactness: culling removes an object only when its bounds miss the slab. Its pixels cannot be inside the view, so the
canonical output is unchanged. Test `TEST-ENV-034` checks equality of the culled and unculled canonical renders.

## 4. Scene and view queries

### 4.1 Layer plan (per-band counts, for UI and export preview)

`layer_plan(scene, view: Option<&ViewSpec>)` returns, for each band of `Scene::layers`, a `BandSummary` (queries.md): the
authored and straddling object counts, and the visible-object count when a view is given and its tiles are ready. The
visible count of a band is the length of `visible_instances(index, view, BandFilter::Named(band), policy)` (§3) with `LodMode::Exact`. Culled
objects are not counted. Used by `qry:scene.layer_plan` (queries.md).

### 4.2 Consistency with edits

After any edit of class A to I (incremental §5), the spatial index is rebuilt only for the affected cells: the cells of
the old and new bounds of each changed object, and the tiles listed in `regen_plan`. Other cells keep their lists.
A full rebuild and an incremental update give equal indices (test `TEST-ENV-030`).

## 5. Instancing

### 5.1 InstanceSet

`InstanceSet` (model-scene `type:InstanceSet`) groups the visible keys of one band that share one `ObjectContent`, in key order.
Its construction is the only one of the file:

```text
instance_sets(scene: &Scene, art: &ArtDirection, finals: &FinalTiles, view: &ViewSpec, band: &SmolStr)
    -> Result<Vec<InstanceSet>, EnvError>:              // errors: err:render.invalid_view (view checked first), err:scene.band_not_found
    index   = spatial_build(scene, art, finals)                                   // §1.2
    visible = visible_instances(&index, view, BandFilter::Named(band), Exact)     // §3, LodMode::Exact
    groups  = ordered map from content (canonical bytes) to list of (key, index.placed[key].transform)
    for each (content, list) in groups, in ascending canonical bytes:
        chunk list into runs of at most MAX_INSTANCES_PER_SET (65 536), preserving key order
        emit InstanceSet { content, band, keys, transforms } per run
```

`qry:scene.instance_sets` (queries.md) is this function behind `final_tiles` (§1.3): it answers `Pending` while a Final tile
result is absent and otherwise the value above. The output depends only on the scene, `art`, the Final results, the view and
the band, so it is a pure function of its inputs.

The transform of an authored object is its `transform` with `translation.y` replaced by `effective_height(obj, scene)`
(model-scene, "Effective height of a ground-snapped object"); the same value is used for its bounds (§1.1) and for
`transform` in `qry:scene.inspect_object`. A member's transform is its placement transform with the override applied
(scatter.md §6); members are always grounded, so their `translation.y` is the terrain height. Instance transforms are world
space; the renderer multiplies them with the content's own transforms through `Affine3` (GEO). AC-ENV-013.1 checks the height bit for bit.

### 5.2 Rendering equivalence

Drawing an instance set is equal to drawing its members one by one in key order. The canonical renderer performs the
per-object draw. The GPU renderer may use instanced draws; the depth resolution of REN (exact integer depth, the winner
rule of rasterization.md §3) makes the result independent of draw order except for exact depth ties. Between two authored
objects, an exact depth tie is won by the object later in `Scene::object_order` (drawn later, over the other; REQ-ENV-012),
which REN's winner rule must take as its tie input (DEF-ENV-R2-613). Between a scatter member and any other object, and
between two members, ties are decided by the winner rule on the keys. Test `TEST-ENV-031` checks the equality on the forest scenario.

### 5.3 Memory

One instance costs one `ObjectKey` (1 byte of variant and, for `Scatter`, a member key of at most `MEMBER_KEY_MAX_BYTES` = 34
bytes, limits §4) and one `Transform` (3 + 4 + 3 = 10 `f64`, 80 bytes): at most 115 bytes.
A set of 65 536 instances costs at most `65 536 · 115 = 7 536 640` bytes (7.19 MiB). `MAX_INSTANCES_PER_SET` bounds
allocation per set.

## 6. Large-forest performance strategy

| Technique | Where | Effect |
|---|---|---|
| Per-tile jobs with cached stages | `incremental.md` §4 | Edits recompute only the affected tiles and their neighbours. |
| Tile grid as spatial index | §1 | `cells_overlapping` costs proportional to the view's footprint. |
| Culling by view slab before any draw | §3 | Pixels outside the view are never computed. |
| Instancing by content and band | §5 | One draw batch per content and band on the GPU. |
| Deterministic parallel tiles | `scatter.md` §7 | Tiles are independent in the Candidates and Accepted stages, so they run in parallel. The Final stage reads only `A`, so it also runs in parallel after the Accepted stage. Reductions use the fixed order of §3. |
| Content keys | `incremental.md` §4 | Unchanged tiles are cache hits across sessions and across scenes that share a seed and rule. |
| Bounded memory per job | `scatter.md` §9 | A tile job's memory is bounded by its limits. |

The budgets for these techniques are in `performance.md`.

## 7. Errors

| Condition | Code |
|---|---|
| A `LodPolicy` threshold invalid (not ascending, not finite, out of range) | `err:scene.lod_invalid` |
| `mode = Approximate` requested for an export | `err:scene.lod_invalid` with `details.reason = "export_requires_exact"` |
| View slab not computable (degenerate projection) | `err:render.invalid_view` (REN) |

## 8. Edge cases

| Case | Behaviour |
|---|---|
| Object larger than the extent | Listed in every cell of the extent; culled by bounds only. |
| Object whose bounds are empty (a content with no geometry) | Not listed in any cell; never drawn; reported by `qry:scene.inspect_object` with `bounds = None` (queries.md `ObjectInspection`). |
| View footprint partly outside the extent | Only cells inside the extent are queried. |
| Scatter member overlapping a tile edge | Its bounds may span two cells; it is listed in both and emitted once (§3). |
| Zero-extent view (`width == 0`) | Rejected by REN (`err:render.invalid_view`); no visible set is built. |
