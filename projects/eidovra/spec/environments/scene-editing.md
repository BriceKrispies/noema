# Scene editing: snapping, alignment, distribution and collision shapes

Owner: ENV. Decisions: ADR-1457 (snapping is a pure function of stored settings and the scene), ADR-1458 (collision shapes are edited by named operations on the stored collider).
Requirements: REQ-ENV-160 to REQ-ENV-162. The placement of one object is `scene.object_update` (`commands-scene.md`); this file adds the pure functions the viewport and MCP share to
compute that placement, and the multi-object commands that move many objects at once.

## 1. Snapping

### type:SnapSettings

- **Owner:** ENV

```rust
/// Stored in `Scene::editing` (document content; it is part of what an artist sets up for a scene and travels with it). Defaults: every mode off except `grid`.
pub struct SnapSettings {
    pub grid: bool,
    pub grid_m: f64,                   // world grid pitch in metres, in [0.0625, 64.0]; default 1.0
    pub tile_grid: Option<Id<TileLayer>>,   // snap to the cell centres of this layer's grid; wins over `grid` when Some
    pub objects: bool,                 // snap to bounds edges and centres of other objects
    pub object_radius_px: u16,         // capture radius on screen in canonical pixels, 1..=64; default 8
    pub surface: bool,                 // snap height to the terrain (the ground-snap rule of model-scene.md)
    pub angle_deg: f64,                // yaw step in degrees, in [1.0, 90.0]; 0 turns angle snap off; default 0
    pub scale_step: f64,               // scale step, in [0.01, 1.0]; 0 off; default 0
}
```

`SnapSettings` is `Scene::editing.snap`. Setting it is `cmd:scene.snap_set` (whole value, payload rules of `commands-scene.md`), one undo step.

### 1.1 The snap function

`snap_position(scene, settings, moving: &[Id<SceneObject>], p: Vec3, view: &ViewSpec) -> Snapped` is pure and total over finite `p`:

1. **Candidates** are generated in the fixed order: tile-grid cell centre (if `tile_grid` is set and the layer exists), world grid point (if `grid` and no tile grid), object features (if `objects`), surface height (if `surface`).
2. **Object features** of every non-moving, visible object `o` (and of every object not a descendant of a moving group): the 9 points of its world XZ bounds (4 corners, 4 edge midpoints, the centre) at the object's effective height, and its origin. An object feature is a candidate only if its screen distance
   to `p` is at most `object_radius_px` canonical pixels (`depth-render.md` projection of both points).
3. **Selection.** For the horizontal axes the winner is the candidate with the smallest distance in metres; equal distances (within 1e-12) go to the earlier candidate in the order of step 1 and then to the lower `ObjectKey`. A candidate on only one axis (an edge feature aligned in x only) snaps that axis only
   and `targets` records which axis.
4. **Height** snaps to the terrain surface when `surface` is set and the position is over a terrain, else it is unchanged.
5. The result is `Snapped { position: Vec3, targets: Vec<SnapTarget> }` where `SnapTarget` is `Grid`, `TileCell { layer, c, r }`, `ObjectFeature { object, feature }` or `Surface`, in the order of the axes it applied to.

`snap_yaw(settings, yaw) = round_half_even(yaw / step) * step` normalised to `[0, 2π)`; `snap_scale` likewise. With every mode off `snap_position` returns `p` unchanged with no targets.

### qry:scene.snap — Snap a position

- **Satisfies:** REQ-ENV-160
- **Parameters:** `{ project, document, scene, moving: Vec<Id<SceneObject>>, position: Vec3, yaw: Option<f64>, scale: Option<Vec3> }` (the settings are the scene's stored ones)
- **Result:** `{ position: Vec3, yaw: Option<f64>, scale: Option<Vec3>, targets: Vec<SnapTarget> }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.transform_invalid`

The viewport calls it on every pointer move, so snapping at pointer release is exactly what the guide showed; an agent calls the same query to place objects on grid and on neighbours.

### cmd:scene.snap_set — Set the snap settings

- **Satisfies:** REQ-ENV-160
- **Payload:** `{ project, document, scene, snap: SnapSettings }`
- **Result:** `()`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.snap_invalid`, `err:tilelayer.not_found`
- **Undo:** One step restores the previous settings.
- **Surfaces:** MCP tool `scene_snap_set`; CLI `eidovra scene snap-set`; UI: `ui:panel.scene_align_snap`, the snap toolbar of `ui:ws.scene_composition`.

## 2. Align and distribute

### type:AlignCommand

- **Owner:** ENV

```rust
pub enum SceneEditCommand {
    ObjectAlign      { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, objects: Vec<Id<SceneObject>>, axis: Axis3, edge: AlignEdge, to: AlignTo },
    ObjectDistribute { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, objects: Vec<Id<SceneObject>>, axis: Axis3, mode: DistributeMode },
    SnapSet          { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, snap: SnapSettings },
    ColliderEdit     { project: Id<Project>, document: Id<Document>, scene: Id<Scene>, object: Id<SceneObject>, op: ColliderOp },
}

pub enum Axis3 { X, Y, Z }
/// Which feature of each object's world bounds is aligned.
pub enum AlignEdge { Min, Centre, Max, Origin }
/// The reference the features are aligned to.
pub enum AlignTo { SelectionBounds, Key(Id<SceneObject>), SceneExtent }
pub enum DistributeMode {
    /// Equal gaps between consecutive objects' bounds along the axis, keeping the first and last in place.
    EqualGaps,
    /// Equal spacing of the chosen feature (`AlignEdge::Centre` of the objects), keeping the first and last in place.
    EqualCentres,
    /// Fixed gap in metres between consecutive bounds, starting from the first object.
    FixedGap(f64),
}
```

### cmd:scene.object_align — Align objects

- **Satisfies:** REQ-ENV-161
- **Payload:** `{ project, document, scene, objects, axis, edge, to }`
- **Result:** `u32`, the number of objects moved.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.align_insufficient`, `err:scene.transform_invalid`
- **Undo:** One step restores every moved object's transform.
- **Surfaces:** MCP tool `scene_object_align`; CLI `eidovra scene object-align`; UI: `ui:panel.scene_align_snap` align buttons, the Align menu of the viewport context menu.

Rules. The bounds are the world bounds of `spatial-lod.md` §1.1 (a group's bounds are the union of its descendants'; a light and a camera have the degenerate bounds of their origin). `edge` selects `min`, `max`, the midpoint or the origin of each object's
bounds along `axis`; `to` gives the target value: `SelectionBounds` uses the min, max or midpoint of the union bounds of `objects`, `Key(o)` uses the same feature of `o` (and `o` must be in `objects`, it stays in place), `SceneExtent` the scene's extent on the axis (axis `Y` is refused with `err:scene.transform_invalid`, because the scene has no vertical extent). Each object other than the key is translated along `axis` only, by the difference; a child of a group is moved by the equivalent local delta. `objects` has at least 2 members for `SelectionBounds` and `Key`, at least 1 for `SceneExtent`
(`err:scene.align_insufficient`). Objects already aligned within 1e-12 m are not moved and not counted. Ground-snapped objects keep their snap: a Y alignment of a snapped object changes its `ground_offset_m` so the effective height equals the target.

### cmd:scene.object_distribute — Distribute objects

- **Satisfies:** REQ-ENV-161
- **Payload:** `{ project, document, scene, objects, axis, mode }`
- **Result:** `u32`, the number of objects moved.
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.align_insufficient`, `err:scene.transform_invalid`
- **Undo:** One step restores every moved object's transform.
- **Surfaces:** MCP tool `scene_object_distribute`; CLI `eidovra scene object-distribute`; UI: `ui:panel.scene_align_snap` distribute buttons.

`objects` has at least 3 members for `EqualGaps` and `EqualCentres`, at least 2 for `FixedGap`. The objects are sorted by the min of their bounds on the axis (ties by `ObjectKey`) before the rule is applied; the first and last stay in place for the equal modes. `FixedGap(g)` with `g` not finite is `err:scene.transform_invalid`.
Equal gaps may be negative when the objects overlap: the result keeps the sum of widths and gaps equal to the original total extent.

## 3. Collision shape editing

An object's collision shape is its `collider: Option<Collider>` (`model-scene.md`). A tile's shapes are `TileMeta.collision` (`tile-rules.md` §1). Both are edited by named operations so that a gizmo drag, a vertex insert or an auto-fit is one command, and so an agent
does not have to rebuild whole values.

### type:ColliderOp

- **Owner:** ENV

```rust
pub enum ColliderOp {
    /// Replace the collider by a new one of the given shape, fitted to the object's bounds.
    Create { shape: ColliderShapeKind },
    /// Remove the collider (the object becomes non-colliding).
    Remove,
    /// Replace the shape value as a whole (any valid PHY `ColliderShape`).
    SetShape(ColliderShape),
    /// Prism and ConvexHull only: insert a vertex before `index`, keeping the shape valid (convexity is checked after the edit).
    InsertVertex { index: u32, position: Vec3 },
    MoveVertex { index: u32, position: Vec3 },
    RemoveVertex { index: u32 },
    /// Set the role (Solid or Trigger), the layer bit set and the mask bit set.
    SetBehaviour { role: ColliderRole, layer: u32, mask: u32 },
    /// Fit a prism to the silhouette of the object's content in the object's current view of the sprite (the alpha mask of the resolved render at frame 0), simplified.
    AutoFit { source: FitSource, tolerance_px: f64, max_vertices: u8 },
}

pub enum ColliderShapeKind { Box, Sphere, Capsule, Prism }
pub enum FitSource { Bounds, AlphaOutline { threshold: u8 } }
```

### cmd:scene.collider_edit — Edit the collider of an object

- **Satisfies:** REQ-ENV-162
- **Payload:** `{ project, document, scene, object, op: ColliderOp }`
- **Result:** `ColliderEditResult { vertex_count: Option<u32>, valid: bool }`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`, `err:scene.object_kind_mismatch`, `err:scene.collider_invalid`, `err:scene.collider_vertex_index`, `err:scene.limit_exceeded`
- **Undo:** One step restores the previous collider value.
- **Surfaces:** MCP tool `scene_collider_edit`; CLI `eidovra scene collider-edit`; UI: the collision tool of `ui:panel.scene_collision_editor` and the viewport handles.

A vertex operation on a shape other than `Prism` or `ConvexHull` is `err:scene.collider_invalid` (details `reason = "shape_has_no_vertices"`); an index out of range is
`err:scene.collider_vertex_index`. The resulting shape must be a valid PHY `ColliderShape` (convex, counter-clockwise, 3..=32 vertices for `Prism`; `ConvexHull` 4..=`MAX_CONVEX_HULL_VERTICES`), else `err:scene.collider_invalid` and nothing changes
(the editor shows the invalid intermediate drag state locally and sends the command only at release). `AutoFit` with `AlphaOutline` traces the outer contour of the alpha mask at `threshold`, simplifies it with Douglas-Peucker at `tolerance_px` (in canonical pixels, converted to metres by `ppm`), replaces the simplification by its convex hull, and reduces it to at most
`max_vertices` (3..=32) by repeatedly removing the vertex whose removal changes the area least (ties: lowest index). It is deterministic and uses integer pixel coordinates until the final conversion. Scene objects use `collider` in object space.

### qry:scene.collider_info — The collider of an object in world space

- **Satisfies:** REQ-ENV-162
- **Parameters:** `{ project, document, scene, object }`
- **Result:** `Option<{ collider: Collider, world_vertices: Vec<Vec3>, area_m2: f64, valid: bool }>`
- **Errors:** `err:document.not_found`, `err:scene.not_found`, `err:scene.object_not_found`

Tile collision shapes are edited as part of the kit (`cmd:tilerule.kit_update`, `TileMeta.collision`); the same `ui:panel.scene_collision_editor` binds to that command when a tile is the target, and the shape edit rules (validity, vertex limits) are those of `TileShape` in `tile-rules.md` §1.

## 4. Requirements

### REQ-ENV-160 — Snapping is deterministic and shared
- **Statement:** The viewport, the CLI and MCP compute snapped placements with the same pure function of the stored settings and the scene; ties are broken by a fixed order.
- **Priority:** must

#### AC-ENV-160.1 — Snap properties
- **Criterion:** For 10000 generated scenes, settings and positions, `snap_position` is idempotent (snapping a snapped position returns it), returns the input when every mode is off, and for the grid mode returns a point whose coordinates are integer multiples of `grid_m`, within 1e-12 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, snap_case, holds(env.snap(C) == env.snap(env.snap_position_of(C))) & holds(env.snap_off_is_identity(C)) & holds(env.grid_multiples_error(C) =< 1.0e-12)).
evidence := sampled(gen.SnapCase, 10000).
```

#### AC-ENV-160.2 — Tie-break order
- **Criterion:** With a grid point and an object feature at the same distance, the grid point wins; with two object features at the same distance, the one with the lower `ObjectKey` wins; the result of `qry:scene.snap` equals the position stored by `cmd:scene.object_update` of the snapped value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_two_objects_equidistant, grid_mode_on, objects_mode_on].
do := [snap_query_between_grid_and_feature(), snap_query_between_two_features(), object_update_with_snapped_value()].
expect := [target(1) == "Grid", target(2) == "ObjectFeature(lower_key)", stored_position_equals_query_position].
```

### REQ-ENV-161 — Alignment and distribution
- **Statement:** Align and distribute change translations only along the chosen axis, use the world bounds, are one undo step, and leave the first and last objects of an equal distribution in place.
- **Priority:** must

#### AC-ENV-161.1 — Align postconditions
- **Criterion:** For 10000 generated selections, after `scene.object_align` with `SelectionBounds` every object's chosen feature lies on the target within 1e-9 m, objects move only along the axis, and the other two coordinates are unchanged.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(A, align_case, holds(env.align_feature_error(A) =< 1.0e-9) & holds(env.other_axes_unchanged(A))).
evidence := sampled(gen.AlignCase, 10000).
```

#### AC-ENV-161.2 — Distribute postconditions
- **Criterion:** For 10000 generated selections of 3 to 40 objects, `EqualGaps` leaves the first and last unchanged and makes all consecutive gaps equal within 1e-9 m; `EqualCentres` makes all consecutive centre differences equal within 1e-9 m; `FixedGap(g)` makes every gap equal to `g` within 1e-9 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(D, distribute_case, holds(env.distribute_gap_error(D) =< 1.0e-9) & holds(env.first_last_unchanged_if_equal_mode(D))).
evidence := sampled(gen.DistributeCase, 10000).
```

#### AC-ENV-161.3 — Insufficient selections
- **Criterion:** Aligning to a key with 1 object, distributing 2 objects with `EqualGaps` and aligning axis `Y` to the scene extent return `err:scene.align_insufficient`, `err:scene.align_insufficient` and `err:scene.transform_invalid`, and the scene is unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene_with_objects(5)].
do := [align_to_key(1), distribute_equal_gaps(2), align_to_scene_extent_axis_y()].
expect := [error_codes == ["scene.align_insufficient", "scene.align_insufficient", "scene.transform_invalid"], scene_unchanged].
```

### REQ-ENV-162 — Collision shape editing
- **Statement:** A scene object's collider is edited by named operations that keep it a valid PHY shape; an invalid result is refused with no change; auto-fit is deterministic.
- **Priority:** must

#### AC-ENV-162.1 — Vertex operations keep validity
- **Criterion:** For 10000 generated prisms and sequences of 1 to 8 vertex operations, every accepted result is a valid prism (convex, counter-clockwise, 3 to 32 vertices) and every refused operation leaves the collider unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, collider_op_case, holds(env.accepted_results_valid(S)) & holds(env.refused_leave_unchanged(S))).
evidence := sampled(gen.ColliderOpCase, 10000).
```

#### AC-ENV-162.2 — Auto-fit determinism
- **Criterion:** `AutoFit` with `AlphaOutline` on the fixture sprite at threshold 128, tolerance 1.0 px and 12 maximum vertices yields the prism stored as golden, byte for byte, on native and wasm32, and the prism contains the opaque pixels' hull within the tolerance.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [fixture("collider_autofit_sprite"), op(auto_fit(alpha_outline(128), 1.0, 12))].
golden := stored_golden_image(criterion("AC-ENV-162.2")).
tolerance := exact.
expect := [prism_equals_golden, hull_contained_within_tolerance].
```

#### AC-ENV-162.3 — Edit undo
- **Criterion:** One `history.undo` after each of 6 collider operations restores the collider value byte for byte.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [scene_with_object_with_prism_collider].
forward := [insert_vertex(), move_vertex(), remove_vertex(), set_behaviour(), set_shape_box(), remove()].
backward := [undo_each_step()].
expect := [bytes_equal(collider_after_each_undo, collider_before_each_step)].
```

## 5. Tests

### TEST-ENV-160 — Snapping suite
- **Verifies:** AC-ENV-160.1, AC-ENV-160.2
- **Method:** property tests over generated scenes; an integration test of the tie-break and the query equals command position.

### TEST-ENV-161 — Align and distribute suite
- **Verifies:** AC-ENV-161.1, AC-ENV-161.2, AC-ENV-161.3
- **Method:** property tests of the postconditions; an integration test of the refusals.

### TEST-ENV-162 — Collision editing suite
- **Verifies:** AC-ENV-162.1, AC-ENV-162.2, AC-ENV-162.3
- **Method:** property test of vertex operations; golden test of auto-fit; round-trip test of undo.
