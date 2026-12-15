# Sprite meshes, mesh deformation of pixel art and weight painting

Owner: RIG. Index: [index.md](index.md). Skin weights and linear blend skinning are [skinning.md](skinning.md) and [data-structures.md](data-structures.md) §7; automatic weights are [generation.md](generation.md) §3; planar geometry types are GEO
([../geometry/planar.md](../geometry/planar.md)); cels and palettes are ASE and RAS; the asset render and render bindings are REN; manual pixel corrections are EDIT. The animation of source frames is ANI
([../animation/unified-timeline.md](../animation/unified-timeline.md)).

The skeleton, skin and linear blend skinning of RIG deform a `Mesh3`. Pixel art is drawn on sprites, so a sprite must also be deformable: the artist draws a character part once (or as a frame-by-frame sequence), covers it with a triangle mesh, binds the mesh to bones with weights,
and the animated skeleton bends the drawing. This file defines the **sprite mesh**, how its deformed triangles become pixels without inventing colours or blurring, and the **weight painting** commands (for sprite meshes and for `Mesh3`). It reuses the skeleton, `SkinWeights`, LBS and the retarget machinery unchanged (ADR-1307).

## 1. Terms

- **Sprite mesh** (`term:sprite-mesh`): A triangle mesh in the pixel space of a source cel, whose rest position of each vertex is the point of the cel it shows, stored on a node and skinned to the skeleton of its asset.
- **Mesh source** (`term:mesh-source`): The sprite, layer and frame (fixed or animated) whose pixels a sprite mesh shows.
- **Weight painting** (`term:weight-painting`): Editing skin weights by brush strokes whose effect is a pure function of the stroke, the mesh and the current weights.

## 2. Types

```rust
/// Payload of `Component::SpriteMesh` (DATA, requested), at most one per node; a node carries this or a `Geometry` mesh for skinning, not both.
pub struct SpriteMesh {
    pub source: MeshSource,
    pub positions: Vec<Vec2>,          // rest positions in source-cel pixel units, finite, within the cel bounds expanded by 1 px; len V in 3 ..= MAX_SPRITE_MESH_VERTICES
    pub triangles: Vec<[u32; 3]>,      // CCW in cel space, indices < V, no degenerate triangle (area below GEO_EPS_AREA is refused); len T in 1 ..= MAX_SPRITE_MESH_TRIANGLES
    pub pivot: Vec2,                   // pixel position that maps to the node's origin; default the cel centre rounded half-even
    pub pixels_per_unit: f64,          // metres per source pixel is 1 / pixels_per_unit; 1 ..= 1024, default 16
}

pub struct MeshSource {
    pub sprite: Id<Sprite>,            // a sprite of the same document (reference rule: Reject on deletion)
    pub layer: Id<Layer>,              // a plain image layer of that sprite
    pub frame: MeshFrame,
}

pub enum MeshFrame {
    Fixed(Id<Frame>),                  // the same cel for every time
    Animated,                          // the frame chosen by the active clip's SpriteFrame channel of `sprite`; frame 0 when no channel is active
}
```

The vertex of a skin (`SkinWeights::vertices[i]`) belongs to vertex `i` of the node's `SpriteMesh` when the node carries one, and of the `Geometry` `Mesh3` otherwise (data-structures.md §7.1, extended; REQ-RIG-031's vertex count rule reads the count of whichever the node holds). The skeleton lies in the node's object
space. A 2D rig uses bones in the plane `z = 0` that rotate about `Z`; nothing restricts a rig to the plane, and a `z` displacement of a vertex is ignored by rasterization (§4). A pose of the skeleton moves the mesh vertices by linear blend skinning on the vertex position
`(x / pixels_per_unit − pivot_x / pixels_per_unit, −(y − pivot_y) / pixels_per_unit, 0)` (pixel `y` grows downward, object `y` upward), and back by the inverse mapping, so the deformed position of vertex `i` in pixels is `D_i = (X_i · ppu + pivot_x, −Y_i · ppu + pivot_y)` where `(X_i, Y_i, _)` is the LBS result of skinning.md §3.

Limits: `MAX_SPRITE_MESH_VERTICES` 8,192; `MAX_SPRITE_MESH_TRIANGLES` 16,384; `RIG_MAX_STROKE_SAMPLES` 4,096.

## 3. Authoring the mesh

### cmd:rig.sprite_mesh_generate — Create a sprite mesh from a cel

- **Satisfies:** REQ-RIG-110
- **Payload:** `RigCommand::SpriteMeshGenerate` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, source: MeshSource, spec: MeshGenSpec }`, with `MeshGenSpec { cell: u32, margin: u32, alpha_threshold: u8 }` (`cell` 2 ..= 64 px, `margin` 0 ..= 16 px, `alpha_threshold` 0 ..= 254).
- **Result:** `MeshReport { vertices: u32, triangles: u32 }`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.sprite_mesh_exists` (the node already has a sprite mesh or a skinned Geometry), `err:rig.mesh_source_invalid` (the sprite, layer or frame is absent, the layer is a derived or tilemap layer, or the cel is empty), `err:rig.mesh_spec_invalid`, `err:rig.mesh_limit_exceeded`.
- **Undo:** One step removes the component.
- **Surfaces:** MCP `rig_sprite_mesh_generate`; CLI `eidovra rig mesh generate`; UI `ui:panel.anim_mesh` ("Generate").

**Algorithm (grid mesh; integer arithmetic on pixels, then exact).** Take the opaque mask of the cel (a pixel is opaque when its alpha is at least `alpha_threshold + 1`; indexed cels use the palette entry's alpha; the transparent index is never opaque), dilate it by `margin` pixels (Chebyshev). Cover the cel's bounding box with square cells of `cell`
pixels anchored at the box's top-left (the last row and column are shortened to the box). A cell is kept when any pixel of it is in the dilated mask. Vertices are the corners of kept cells, shared between neighbours, ordered by `(y, x)`; each kept cell yields two triangles split along its
main diagonal (top-left to bottom-right), `[a, b, c]` and `[a, c, d]` CCW in cel space, ordered by cell row-major then triangle. Interior holes of the mask keep their cells (a ring-shaped sprite stays a ring only through its dilated mask: cells fully outside the dilated mask are dropped). The result is a function of the cel pixels and the spec, so it is reproducible.

### cmd:rig.sprite_mesh_edit — Edit the topology and vertices of a sprite mesh

- **Satisfies:** REQ-RIG-111
- **Payload:** `RigCommand::SpriteMeshEdit` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, ops: Vec<MeshOp> }`, 1 ..= 256 ops, applied in order.
- **Result:** `MeshReport`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_sprite_mesh`, `err:rig.mesh_op_invalid` (`index`, `reason`), `err:rig.mesh_limit_exceeded`.
- **Undo:** One step restores the mesh and the skin.
- **Surfaces:** MCP `rig_sprite_mesh_edit`; CLI `eidovra rig mesh edit`; UI `ui:panel.anim_mesh` (vertex, edge and triangle tools), `ui:panel.viewport` (mesh overlay).

```rust
pub enum MeshOp {
    AddVertex   { position: Vec2 },                        // a point inside a triangle splits it into three; on an edge, splits the edge's two triangles; elsewhere refused
    MoveVertices{ vertices: Vec<u32>, delta: Vec2 },       // rest positions move; weights are unchanged
    RemoveVertex{ vertex: u32 },                           // refused unless the star of the vertex can be re-triangulated (it is interior and its link is a simple polygon): the hole is filled by ear clipping with the lowest-index ear first
    FlipEdge    { a: u32, b: u32 },                        // refused for a boundary edge or a non-convex quad
    RemoveTriangle{ triangle: u32 },
    AddTriangle { vertices: [u32; 3] },                    // CCW, not degenerate, not overlapping an existing triangle's interior
    Subdivide   { triangles: Vec<u32> },                   // each triangle is split into 4 by its edge midpoints; neighbours are split to keep the mesh conforming (one extra vertex per shared edge)
}
```

Each op produces a `VertexMap` (GEO REQ-GEO-038); the skin of the node is carried through the ops of one command by the merge rule of skinning.md §5 in the same transaction (ADR-0308): a new vertex takes the weights interpolated from its triangle's three vertices (barycentric) and normalised by §4.1 of skinning.md.
After all ops the mesh must be valid (indices in range, no degenerate or overlapping triangle, every vertex referenced), else the whole command is refused and nothing changes.

### cmd:rig.sprite_mesh_set_source — Change the source of the mesh

- **Satisfies:** REQ-RIG-112
- **Payload:** `RigCommand::SpriteMeshSetSource` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, source: MeshSource, pivot: Option<Vec2> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_sprite_mesh`, `err:rig.mesh_source_invalid`.
- **Undo:** One step restores the source and pivot.
- **Surfaces:** MCP `rig_sprite_mesh_set_source`; CLI `eidovra rig mesh source`; UI `ui:panel.anim_mesh` (source fields, "Animated" toggle).

The mesh and the skin are unchanged: re-pointing a mesh at a redrawn cel of the same size keeps its weights, which is how a drawing is revised without re-rigging (the source data stays intact; the pixels shown follow the cel).
Cels that differ in size are allowed; vertices outside the new cel show transparent pixels (§4 rule R5).

## 4. From deformed triangles to pixels

`rig.rasterize_sprite_mesh(mesh, deformed: Vec<Vec2>, cel: PixelBuffer, target: (width, height, origin)) -> (PixelBuffer, coverage)` is a pure function that REN calls when it renders an asset node that carries a sprite mesh (requested of REN; the canonical renderer's quantisation boundary
rules of ADR-0016 apply to its positions: `deformed` are `f64`, the sampling below is the only quantisation). The result is **nearest-neighbour, palette-preserving and has no filtering**:

| Rule | Statement |
|---|---|
| R1 | For each target pixel `(px, py)` the sample point is its centre `q = (px + 0.5, py + 0.5)` in target pixel coordinates. |
| R2 | Triangles are tested in ascending triangle index. `q` is inside triangle `(a, b, c)` of the deformed mesh (CCW in target space after the `y`-down mapping; a clockwise triangle is a fold and is tested with its orientation reversed) when the three edge functions `e = orient(a, b, q)` are all positive, or zero on an edge that is a top edge (horizontal, with the interior below) or a left edge, so two adjacent triangles never both claim a pixel centre on their shared edge. `orient` and the `GEO_EPS_AREA` band are planar.md's. |
| R3 | The first (lowest-index) triangle that contains `q` decides; later triangles are not tested for that pixel. Folded or overlapping triangles therefore have a stable winner. |
| R4 | The barycentric coordinates `λ` of `q` in the deformed triangle give the rest point `p = Σ λ_i · rest_i`; the source pixel is `(floor(p.x), floor(p.y))`. The value is copied bit for bit: a palette index stays an index, an RGBA value stays the same RGBA value. |
| R5 | A source pixel outside the cel, or a transparent source pixel, gives the transparent value and the target pixel is not covered (coverage 0). |
| R6 | The target pixel's depth for composition is the node's depth (the mesh is planar); draw order between nodes is `Slot.draw_order` of outfits.md. |
| R7 | The output contains only values present in the source cel (INV-RIG-005), so an indexed sprite never gains a colour. |

Rule R4 uses the barycentric weights computed in the order `(λ_a, λ_b, λ_c) = (orient(q, b, c), orient(a, q, c), orient(a, b, q)) / orient(a, b, c)` with `f64` and no fused multiply-add (contracts §10), so the pixel choice is bit-identical on every platform. A deformation that maps a triangle
to a sliver smaller than a pixel simply covers no pixel centre, which is the intended pixel-art result of a strong squash; no stretch limit exists and no error is raised.

### qry:rig.sprite_mesh_deform — Deformed vertex positions for a pose

- **Satisfies:** REQ-RIG-111
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, pose: Option<Pose> }` (absent: the session pose).
- **Result:** `Vec<Vec2>`, one deformed pixel position per vertex (the `D_i` of §2).
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_sprite_mesh`, `err:rig.no_skeleton`, `err:pose.bone_not_found`.

### qry:rig.sprite_mesh_raster — The pixels of a deformed sprite mesh

- **Satisfies:** REQ-RIG-112
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, pose: Option<Pose>, frame: Option<Id<Frame>>, width: u32, height: u32, origin: Vec2 }`; `width` and `height` 1 ..= 4,096.
- **Result:** `SpriteMeshRaster { pixels: PixelBuffer, coverage: RasterMask }` in the cel's colour mode.
- **Errors:** as `qry:rig.sprite_mesh_deform`, and `err:rig.mesh_source_invalid`, `err:rig.mesh_limit_exceeded`.

## 5. Weight painting

Weights are edited by strokes. A stroke is a list of samples in the node's object space (for a sprite mesh, in cel pixel units); the result is computed by the pure function below, so the interface can preview it (`qry:skin.paint_preview`) and the command applies the same function (ADR-1307).

```rust
pub struct PaintStroke {
    pub bone: Id<Bone>,                    // the bone whose weight is painted
    pub mode: PaintMode,
    pub samples: Vec<StrokeSample>,        // 1 ..= RIG_MAX_STROKE_SAMPLES, applied in order
    pub radius: f64,                       // object units (pixels for a sprite mesh); > 0, <= 1,000,000
    pub strength_permille: u32,            // 1 ..= 1000
    pub falloff: Falloff,
    pub mirror: Option<MirrorAxis>,        // paint the same stroke reflected about the node's X (or Y) plane with left/right bone mapping
    pub normalize: bool,                   // default true; false leaves the sum unnormalised and is refused when the result violates REQ-RIG-031
    pub vertices: Option<Vec<u32>>,        // restrict to these vertices (a selection); None: all
}
pub struct StrokeSample { pub position: Vec3, pub pressure_permille: u32 }       // 0 ..= 1000
pub enum PaintMode { Add, Subtract, Replace, Smooth, Erase }                       // Erase removes the bone's influence; Replace sets it to the strength
pub enum Falloff { Constant, Linear, Smooth, Sharp }
pub enum MirrorAxis { X, Y }
```

**Brush weight.** For a vertex at distance `d` from a sample (Euclidean, in the stroke's units) with `d < radius`, `u = d / radius`: `Constant`: 1; `Linear`: `1 − u`; `Smooth`: `1 − (3u² − 2u³)`; `Sharp`: `(1 − u)²`. The amount for the sample is `a = f(u) × strength_permille/1000 × pressure_permille/1000`.

**Application, per sample in order, per affected vertex in ascending vertex index.** Let `w` be the vertex's current weight of `bone` (0 when absent).

- `Add`: `w' = min(1, w + a)`. `Subtract`: `w' = max(0, w − a)`. `Replace`: `w' = w + a × (strength_target − w)` with `strength_target = strength_permille/1000`; `Erase`: `w' = w × (1 − a)` (and the entry is removed when `w'` falls below `RIG_WEIGHT_EPS`).
- `Smooth`: `w'` is `w + a × (m − w)` where `m` is the mean of the weights of `bone` on the vertex's edge neighbours (0 when absent), neighbours taken from the triangle edges in ascending index; the mean is the sum divided by the neighbour count.
- When `normalize` is true, the other influences of the vertex are rescaled so the sum is 1: with `s` the sum of the other influences before the change, each is multiplied by `(1 − w') / s` (if `s` is below `RIG_WEIGHT_EPS` and `w' < 1`, the remainder `1 − w'` goes to the vertex's heaviest other influence, or to the bone's parent when there is none). Locked bones (the session lock set of `cmd:skin.set_locks`) are not rescaled: their weights stay and the unlocked others share the remainder; if the remainder
  would be negative the vertex keeps its previous weights and is reported in `refused_vertices`.
- After the last sample, each affected vertex is cleaned by skinning.md §4.1 (influences below `RIG_WEIGHT_EPS` dropped, at most four kept by weight with ties to the lower bone id, renormalised, sorted by bone id).

Nothing else changes: unaffected vertices are byte-identical. The stroke is deterministic and order-dependent in the order stated.

### cmd:skin.paint_stroke — Apply one weight stroke

- **Satisfies:** REQ-RIG-113
- **Payload:** `SkinCommand::PaintStroke` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, stroke: PaintStroke }`.
- **Result:** `PaintReport { changed_vertices: u32, refused_vertices: Vec<u32> }`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:skin.no_skin`, `err:bone.not_found`, `err:skin.node_mismatch`, `err:skin.stroke_invalid` (`field`), `err:skin.limit_exceeded`.
- **Undo:** One step restores the weights of every changed vertex.
- **Surfaces:** MCP `skin_paint_stroke`; CLI `eidovra skin paint`; UI `ui:panel.anim_weight_paint` (stroke on release), `ui:panel.viewport` (weight overlay).

A stroke with no affected vertex is accepted and changes nothing (`changed_vertices` 0, no undo entry is created, as for other no-op commands).

### qry:skin.paint_preview — Result of a stroke without applying it

- **Satisfies:** REQ-RIG-113
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, stroke: PaintStroke }`.
- **Result:** `Vec<(u32, Vec<SkinInfluence>)>`: the vertices that would change with their resulting influence lists, ascending by vertex.
- **Errors:** as `cmd:skin.paint_stroke`.

### type:SkinLocks

- **Owner:** RIG

```rust
/// The bones locked against weight painting in one open document: session state (`SessionState::skin_locks`), never in history, never persisted.
pub struct SkinLocks {
    pub bones: OrdMap<Id<Asset>, OrdSet<Id<Bone>>>,   // the whole lock set of each asset; absence means nothing is locked
}
```

`cmd:skin.set_locks` replaces the set of its asset with its `bones`. Vertices are not locked: the only lock the commands write is a bone lock (REQ-RIG-114).

### cmd:skin.set_locks — Lock bones against weight painting

- **Satisfies:** REQ-RIG-114
- **Payload:** `SkinCommand::SetLocks` — `{ document: Id<Document>, asset: Id<Asset>, bones: Vec<Id<Bone>> }` (the whole lock set).
- **Result:** `()`.
- **Errors:** err:document.not_found, err:document.not_open, err:asset.not_found, `err:bone.not_found`.
- **Undo:** none: session state (beside `PoseEdit`), never in history.
- **Surfaces:** MCP `skin_set_locks`; CLI `eidovra skin locks`; UI `ui:panel.anim_weight_paint` (lock toggles).

### cmd:skin.smooth_all — Smooth the weights of a vertex set

- **Satisfies:** REQ-RIG-114
- **Payload:** `SkinCommand::SmoothAll` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, vertices: Option<Vec<u32>>, iterations: u32, strength_permille: u32 }`; `iterations` 1 ..= 32.
- **Result:** `PaintReport`.
- **Errors:** as `cmd:skin.paint_stroke`, with `err:skin.stroke_invalid` for the numbers.
- **Undo:** One step restores the weights.
- **Surfaces:** MCP `skin_smooth_all`; CLI `eidovra skin smooth`; UI `ui:panel.anim_weight_paint` ("Smooth selection").

Each iteration blends every affected vertex's influence list toward the weighted mean of its edge neighbours' lists (per bone, by `strength_permille/1000`), then cleans by skinning.md §4.1; vertices are updated from the previous iteration's values (Jacobi order), so the result does not depend on vertex order.

### cmd:skin.mirror_weights — Copy weights across a symmetry plane

- **Satisfies:** REQ-RIG-114
- **Payload:** `SkinCommand::MirrorWeights` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, axis: MirrorAxis, direction: MirrorDirection, tolerance: f64, confirm_lose: u32 }`, `MirrorDirection { PositiveToNegative, NegativeToPositive }`, `tolerance` in `0 < tolerance <= 1000` object units. `confirm_lose` is the number of destination-side vertices with a match whose influence lists the mirror overwrites, the count the dry run reports.
- **Result:** `MirrorReport { mirrored: u32, unmatched: Vec<u32> }`.
- **Errors:** as `cmd:skin.paint_stroke`, and `err:skin.mirror_bones_unpaired` (a bone with a side has no opposite-side bone by `(role, ordinal)`, listing the bone), `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** One undo step restores the overwritten destination-side weights.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always, because the mirror overwrites weights on the destination side; removes the influence lists of the matched destination-side vertices; the dry run reports the counts by kind (matched vertices, influence entries) and the ids in ascending order.
- **Surfaces:** MCP `skin_mirror_weights`; CLI `eidovra skin mirror`; UI `ui:panel.anim_weight_paint` ("Mirror").

For each vertex on the source side, the nearest vertex on the other side to its reflection within `tolerance` (ties to the lower index) takes its influence list with every bone replaced by its opposite-side bone (`BoneSide` Left and Right swapped, same role and ordinal; a bone without a side maps to itself); vertices on the axis (within `tolerance`) are left unchanged. Vertices on the target side with no match
within `tolerance` are listed in `unmatched` and unchanged.

### Automatic weights on a sprite mesh

`cmd:skin.auto_weights` (commands.md §4) accepts a node with a `SpriteMesh`. The geodesic falloff of generation.md §3 runs on the sprite mesh's triangle graph with positions in object units (`position / pixels_per_unit`, `y` flipped), and the vertex count rule above applies. No new command exists.

## 6. Requirements

### REQ-RIG-110 — A sprite mesh is generated deterministically from a cel

- **Statement:** `cmd:rig.sprite_mesh_generate` builds the grid mesh of §3 from the cel's opaque mask, the cell size and margin, in a fixed vertex and triangle order, valid by the rules of §2.
- **Priority:** must

#### AC-RIG-110.1 — Worked grid

- **Criterion:** For a 16 x 16 cel whose opaque pixels are the 8 x 8 square from (4, 4) to (11, 11), `cell` 8 and `margin` 0, the opaque mask's bounding box is (4, 4) to (11, 11) and holds one cell, so the mesh has 4 vertices, in `(y, x)` order (4, 4), (12, 4), (4, 12), (12, 12) as `(x, y)` points `[(4,4), (12,4), (4,12), (12,12)]`, and 2 triangles `[0, 1, 3]` and `[0, 3, 2]`.
- **Verification:** unit
- **Class:** exact

#### AC-RIG-110.2 — Valid and reproducible

- **Criterion:** For 500 generated cels (sizes 4 to 128, random opaque masks, `cell` 2 to 64, `margin` 0 to 16), the generated mesh satisfies the validity rules (indices in range, CCW, no degenerate triangle, every vertex referenced, counts within limits) and two generations are byte-identical; an empty mask is refused with `err:rig.mesh_source_invalid`.
- **Verification:** property
- **Class:** exact

### REQ-RIG-111 — Mesh edits carry the skin

- **Statement:** `cmd:rig.sprite_mesh_edit` applies its operations atomically, yields a valid mesh or changes nothing, and carries the skin through each operation by the vertex-map merge with barycentric weights for new vertices.
- **Priority:** must

#### AC-RIG-111.1 — Split carries weights

- **Criterion:** Adding a vertex at the centroid of a triangle whose vertices carry weights 1.0 on bones A, B and C splits it into three triangles and the new vertex's influences are 1/3 on each of A, B and C within 1.0e-12; a vertex with all weight on one bone stays on that bone after any `MoveVertices`.
- **Verification:** unit
- **Class:** approximate

#### AC-RIG-111.2 — Atomicity

- **Criterion:** A command of 10 operations whose 7th makes an overlapping triangle is refused with `err:rig.mesh_op_invalid` (`index` 6) and the mesh, skin and revision are unchanged; the same 10 operations with a valid 7th apply and one undo restores the original mesh and skin.
- **Verification:** integration
- **Class:** exact

### REQ-RIG-112 — Deformed triangles rasterise to source pixels only

- **Statement:** Rasterisation follows the rules R1 to R7 of §4: nearest-neighbour, first-triangle-wins, top-left edge ownership, values copied from the source cel, no new colours, identical on every platform.
- **Priority:** must

#### AC-RIG-112.1 — Identity pose reproduces the cel

- **Criterion:** For 200 generated cels and their generated meshes at the rest pose with `origin` at the cel's top-left, `qry:rig.sprite_mesh_raster` equals the cel in every pixel the mesh covers (cells kept by the mask) with zero differences and covers every opaque pixel of the cel.
- **Verification:** property
- **Class:** exact

#### AC-RIG-112.2 — Rotation by a right angle

- **Criterion:** For a generated cel and a root bone rotated 90 degrees about the pixel pivot with every vertex weighted 1.0 to it, the raster equals the cel rotated by 90 degrees about the pivot (pixel centres map to pixel centres) with zero differing pixels.
- **Verification:** property
- **Class:** exact

#### AC-RIG-112.3 — No new colours, one owner per pixel

- **Criterion:** For 500 generated poses of generated meshes, the set of values in the output is a subset of the values in the source cel (INV-RIG-005), and a pixel centre on an edge shared by two non-overlapping triangles is claimed by exactly one of them (checked by counting claims over every shared edge).
- **Verification:** property
- **Class:** exact

#### AC-RIG-112.4 — Animated source follows the frame channel

- **Criterion:** A mesh with `MeshFrame::Animated` whose clip's `SpriteFrame` channel switches from frame A to frame B at 100,000 µs rasterises the pixels of A at 99,999 µs and of B at 100,000 µs, with the same deformation, in 100 % of 100 generated cases.
- **Verification:** property
- **Class:** exact

### REQ-RIG-113 — A weight stroke is a pure function with an exact preview

- **Statement:** `cmd:skin.paint_stroke` changes exactly the vertices within the radius of a sample (and in the selection), by the formulas of §5 in sample and vertex order, leaves every other vertex byte-identical, and equals the result of `qry:skin.paint_preview`; the result satisfies REQ-RIG-031.
- **Priority:** must

#### AC-RIG-113.1 — Worked stroke

- **Criterion:** On a vertex with weights 0.5 on A and 0.5 on B, an `Add` stroke on bone A with one sample on the vertex, `Constant` falloff, strength 400 and pressure 1000 gives A 0.9 and B 0.1 within 1.0e-12 (normalised); an `Erase` stroke with strength 1000 on A removes A and gives B 1.0; a `Replace` stroke with strength 1000 gives A 1.0.
- **Verification:** numerical
- **Class:** approximate

#### AC-RIG-113.2 — Preview equals application

- **Criterion:** For 1,000 generated strokes (all modes, falloffs and mirror on or off) on generated skinned meshes, the influence lists of the vertices reported by `qry:skin.paint_preview` equal the lists stored after `cmd:skin.paint_stroke`, every other vertex is byte-identical before and after, and every stored vertex list satisfies REQ-RIG-031 (at most four influences, sum 1, sorted).
- **Verification:** property
- **Class:** exact

#### AC-RIG-113.3 — Mirror stroke

- **Criterion:** A stroke with `mirror` `X` on a left/right symmetric rig produces weights on the reflected vertices equal, with each bone replaced by its opposite, to the weights of the original side, within 1.0e-12, for 200 generated symmetric rigs.
- **Verification:** property
- **Class:** approximate

### REQ-RIG-114 — Locks, smoothing and mirroring are explicit and deterministic

- **Statement:** Locked bones keep their weights under painting; `cmd:skin.smooth_all` is order-independent; `cmd:skin.mirror_weights` pairs bones by role, side and ordinal and refuses unpaired sided bones.
- **Priority:** should

#### AC-RIG-114.1 — Lock

- **Criterion:** With bone L locked, a stroke on bone A over vertices where L has weight leaves L's weight unchanged on every vertex, or reports the vertex in `refused_vertices` with its weights unchanged when the remainder would be negative.
- **Verification:** property
- **Class:** exact

#### AC-RIG-114.2 — Smooth is Jacobi

- **Criterion:** For 200 generated meshes, `cmd:skin.smooth_all` with `iterations` 3 gives the same weights for every permutation of the mesh's vertex numbering (after mapping back), within 1.0e-12.
- **Verification:** property
- **Class:** approximate

#### AC-RIG-114.3 — Mirror pairing

- **Criterion:** `cmd:skin.mirror_weights` on a skeleton with `upper_arm_l` and no `upper_arm_r` is refused with `err:skin.mirror_bones_unpaired` listing `upper_arm_l` and changes nothing; with both bones every vertex within tolerance of a reflected partner is mirrored and the others are listed in `unmatched`. A `confirm_lose` that differs from the dry-run count is refused with `err:destructive.confirm_mismatch` and changes nothing.
- **Verification:** unit
- **Class:** exact

### INV-RIG-005 — Sprite mesh output uses only source values

- **Statement:** For every sprite mesh, pose and cel, the pixel values of `rig.rasterize_sprite_mesh` are a subset of the pixel values of the source cel plus the transparent value, and in an indexed sprite every output index is a valid palette index.
- **Verification:** property

### TEST-RIG-110 — Sprite mesh generation and edit
- **Verifies:** AC-RIG-110.1, AC-RIG-110.2, AC-RIG-111.1, AC-RIG-111.2
- **Method:** property

### TEST-RIG-112 — Sprite mesh raster
- **Verifies:** AC-RIG-112.1, AC-RIG-112.2, AC-RIG-112.3, AC-RIG-112.4, INV-RIG-005
- **Method:** property

### TEST-RIG-113 — Weight painting
- **Verifies:** AC-RIG-113.1, AC-RIG-113.2, AC-RIG-113.3, AC-RIG-114.1, AC-RIG-114.2, AC-RIG-114.3
- **Method:** property

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:rig.sprite_mesh_exists` | The node already has a sprite mesh or a skinned geometry. | `node` | REQ-RIG-110 |
| `err:rig.no_sprite_mesh` | The node has no sprite mesh. | `node` | REQ-RIG-111 |
| `err:rig.mesh_source_invalid` | The source sprite, layer or frame is absent, the layer is not a plain image layer, or the cel is empty. | `reason` | REQ-RIG-110 |
| `err:rig.mesh_spec_invalid` | A generation parameter is out of range. | `field` | REQ-RIG-110 |
| `err:rig.mesh_op_invalid` | A mesh operation is invalid; none is applied. | `index`, `reason` | REQ-RIG-111 |
| `err:rig.mesh_limit_exceeded` | The mesh would exceed `MAX_SPRITE_MESH_VERTICES` or `MAX_SPRITE_MESH_TRIANGLES`. | `limit` | REQ-RIG-110 |
| `err:skin.stroke_invalid` | A stroke field is out of range or not finite. | `field` | REQ-RIG-113 |
| `err:skin.limit_exceeded` | The stroke has more than `RIG_MAX_STROKE_SAMPLES` samples. | `limit` | REQ-RIG-113 |
| `err:skin.mirror_bones_unpaired` | A bone with a side has no opposite-side bone by role and ordinal. | `bones` | REQ-RIG-114 |
