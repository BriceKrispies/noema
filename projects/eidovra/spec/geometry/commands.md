# Geometry commands

This file defines the `geometry.*` command namespace (contracts §9.1, owner GEO). The commands change the `Geometry`
component of one node (component.md). They are the only way manual geometry editing changes project state. Every command
is applied by `transition` (contracts §4): it validates its whole payload and the resulting geometry, and either returns a
new state with its effects or returns its error with the state unchanged. Edits too large for the command path run as jobs
(§5), which use the same functions and commit the same result.

## 1. Shared rules

- **Target.** Every command takes `document: Id<Document>` and `node: Id<Node>` (DATA, `data-model/asset-node.md`; rulings-r1
  R3.6). The node is looked up inside that document, so routing never searches. A node id that is not in the document, or a
  node that does not exist, returns
  `err:node.not_found` (DATA). A node without a `Geometry` component returns `err:geometry.no_geometry`, except in `geometry.shape_set`, which gives the node its first geometry.
- **Kind.** Commands that edit triangles require a `Geometry::Mesh`; a `Shape` or planar payload returns
  `err:geometry.wrong_geometry_kind` (`kind_found` = the payload's `kind_name`). Only `geometry.shape_set` (a shape payload),
  `geometry.bake_shape` (a `Shape`), `geometry.triangulate` (a `Planar(Polygon)`) and `geometry.submit_job` (only through the
  command it wraps) accept other kinds; `geometry.set_class` requires a mesh.
- **Payload lists.** A list payload may not contain a repeated index or a repeated `(triangle, corner)` pair. A repeat returns
  `err:geometry.duplicate_index` with `index` = the position in the list of the second occurrence (`moves[i]`, `triangles[i]`,
  `corners[i]`); the policy is refusal, not merging (ADR-0318). A repeated vertex within one `NewTriangle.corners` returns
  `err:geometry.degenerate_triangle`.
- **Commit validation.** After applying the edit, the result is checked against REQ-GEO-030 to REQ-GEO-032 of `mesh3.md`
  for its declared class, and its surface list is brought to REQ-GEO-071 of `surface.md` (REQ-GEO-081 below). A failure returns
  the first error with the failing index in `CommandError.path`.
- **Limits.** A command that changes the triangle count, whose resulting mesh has more than `MAX_COMMAND_GEOMETRY_TRIANGLES` triangles (`262 144`), returns
  `err:geometry.limit_exceeded` (limit `262144`, actual = the result's triangle count, computed before any write). The same edit
  is available as a job through `geometry.submit_job` (§5); for `geometry.bake_shape` this is the job that wraps it (§3). A payload list longer than `MAX_PAYLOAD_LIST_ENTRIES` returns
  `err:geometry.limit_exceeded` with the list's length as `actual`. `geometry.vertex_move`, `geometry.set_class`, `geometry.assign_parts`, `geometry.set_corner_uv` and `geometry.set_surface` cannot change the triangle count, so the triangle limit does not apply to them.
- **Undo.** Each successful command records one revision (PER rule history-grouping). Undo moves the session cursor to the
  parent revision, which restores the previous `Geometry` value. No inverse command is stored; undo and redo are PER's
  `history` commands.
- **Vertex maps.** Commands that change the vertex count return their `VertexMap` as their `GeometryReceipt` (type below) (mesh3.md). `geometry.subdivide` returns one
  map per level (subdivision.md, ADR-0314). RIG and EDIT consume the maps to carry per-vertex data (ADR-0308).

- **Seeded meshes.** `gen.Mesh3(Seed, Case)` is the seeded mesh that the acceptance criteria of this file draw their commands over (the criteria AC-GEO-080.1, AC-GEO-081.1, AC-GEO-082.1, AC-GEO-083.3, AC-GEO-084.1 and AC-GEO-085.1 name "seeded meshes" or "seeded commands"). It is one of three families, chosen by `seed.derive(Seed, "family")`: the tetrahedron of class `Solid`, a flat grid of `Cols` by `Rows` quads in the plane `y = 0` (two triangles per quad, unit spacing, class `Surface`, normals towards `+y`), with `Cols` and `Rows` in `1..8`, and the box of `shapes.md` with sides in `1..4` m, baked with the default tessellation.

```noema gen.Mesh3
def gen.Mesh3 :: u64 -> u64 -> mesh3.
gen.Mesh3(Seed, Case) :=
    case(rand.pick(seed.derive(Seed, "family"), Case, [0, 1, 2]),
         [ 0 => geo.tetrahedron()
         , 1 => geo.grid(rand.range(seed.derive(Seed, "cols"), Case, 1, 8), rand.range(seed.derive(Seed, "rows"), Case, 1, 8))
         , 2 => geo.baked_box(rand.range(seed.derive(Seed, "sx"), Case, 1, 4), rand.range(seed.derive(Seed, "sy"), Case, 1, 4), rand.range(seed.derive(Seed, "sz"), Case, 1, 4)) ]).
```

`geo.tetrahedron`, `geo.grid` and `geo.baked_box` are the fixed meshes named in the paragraph above (the box sides are metres, `rand.range` integers, converted exactly to `f64`). The payload of each command named by the criteria is drawn over `gen.Mesh3` in the way of `gen.GeometrySubdivide` (section 3): a seeded case takes its mesh from `gen.Mesh3` and its payload from `seed.derive` sub-seeds of the same `Seed`.

```noema geo.access
def geo.node_exists :: app_state -> id(document) -> id(node) -> bool.
def geo.has_geometry :: app_state -> id(document) -> id(node) -> bool.
def geo.kind_name :: app_state -> id(document) -> id(node) -> geometry_kind_name.
def geo.geometry_of :: app_state -> id(document) -> id(node) -> geometry.
def geo.mesh_of :: app_state -> id(document) -> id(node) -> mesh3.
def geo.set_geometry :: app_state -> id(document) -> id(node) -> geometry -> app_state.
def geo.set_mesh :: app_state -> id(document) -> id(node) -> mesh3 -> app_state.
def geo.commit_error :: mesh3 -> error_or_none.
```

The accessors of the decision tables of this file and of `queries.md`: `geo.kind_name` is the `kind_name` of the node's geometry, one of `shape`, `mesh`, `polyline`, `polygon` or `mesh2` (the `kind_found` of `err:geometry.wrong_geometry_kind`); `geo.set_mesh` replaces the mesh of the node's `Geometry::Mesh` and brings the surface list to REQ-GEO-081; `geo.commit_error` is the first error of the commit validation of this section (REQ-GEO-030 to REQ-GEO-032 of `mesh3.md` for the class, and REQ-GEO-071 of `surface.md`), or `none`. Every decision table below starts with the three rows of **Target** and **Kind** (this section), numbered 1 to 3 in order, except where a command admits another kind.

### type:PartSelector

- **Owner:** GEO

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum PartSelector {
    /// Assign `part` to each listed triangle. The list has no repeats (duplicate_index).
    Triangles { triangles: Vec<u32>, part: PartId },
    /// Assign `above` to triangles whose centroid is on the normal side of `plane`, `below` otherwise (REQ-GEO-036 of mesh3.md).
    Plane { plane: Plane3, above: PartId, below: PartId },
}
```

### type:NewTriangle

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct NewTriangle {
    /// Indices into the mesh's vertices followed by `new_vertices` (index `V + k` is `new_vertices[k]`).
    pub corners: [u32; 3],
    pub part: PartId,
    pub corner_uv: [Vec2; 3],
}
```

### type:CornerUv

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CornerUv {
    pub triangle: u32,
    pub corner: u8,   // 0, 1 or 2
    pub uv: Vec2,     // each component in [0, 1]
}
```

### type:VertexMove

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct VertexMove {
    pub index: u32,
    pub position: Vec3,   // metres, node-local; components within GEO_COORD_LIMIT
}
```

### type:GeometryCommand

- **Owner:** GEO

The payload enum of the `geometry` namespace (`Command::Geometry(GeometryCommand)`, commands.md of ARCH). Variants mirror the
`cmd:` identifiers of §3 one to one.

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum GeometryCommand {
    // Every variant carries `document: Id<Document>` before `node` (§1, rulings-r1 R3.6).
    ShapeSet { document: Id<Document>, node: Id<Node>, shape: Shape },
    BakeShape { document: Id<Document>, node: Id<Node>, tessellation: Tessellation },
    VertexMove { document: Id<Document>, node: Id<Node>, moves: Vec<VertexMove> },
    TrianglesAdd { document: Id<Document>, node: Id<Node>, new_vertices: Vec<Vec3>, triangles: Vec<NewTriangle> },
    RemoveTriangles { document: Id<Document>, node: Id<Node>, triangles: Vec<u32>, class: MeshClass },
    ExtrudeTriangles { document: Id<Document>, node: Id<Node>, triangles: Vec<u32>, distance: f64 },
    Subdivide { document: Id<Document>, node: Id<Node>, levels: u8, mode: SubdivideMode },
    AssignParts { document: Id<Document>, node: Id<Node>, selector: PartSelector },
    SetCornerUv { document: Id<Document>, node: Id<Node>, corners: Vec<CornerUv> },
    SetSurface { document: Id<Document>, node: Id<Node>, surface: SurfaceParam },
    SetClass { document: Id<Document>, node: Id<Node>, class: MeshClass },
    Triangulate { document: Id<Document>, node: Id<Node> },
    SubmitJob { document: Id<Document>, node: Id<Node>, command: Box<GeometryCommand> },
}
```

### type:GeometryReceipt

- **Owner:** GEO

The value of a `geometry.*` command. It travels as `Effect::Emit(DomainEvent::Receipt)` and is `CommandReceipt::Geometry` (ARCH commands.md §4.2, requested as DEF-ARCH-R7-740).
`None` for a command whose Result is `()`; `VertexMap` for a command returning one map; `VertexMaps` for `geometry.subdivide`.
`geometry.submit_job` returns `None` and its job result is delivered by `EffectResult` (§5).

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum GeometryReceipt {
    None,
    VertexMap(VertexMap),           // triangles_add, remove_triangles, extrude_triangles (mesh3.md)
    VertexMaps(Vec<VertexMap>),     // subdivide, one per level (subdivision.md)
}
```

## 2. Requirements

### REQ-GEO-080 — Geometry commands are atomic and record one revision

- **Statement:** A `geometry.*` command either applies completely, producing one new `Geometry` value for its node, or returns
  its error with the state unchanged. A successful command records exactly one PER revision. A `Transaction` of geometry
  commands is atomic and undoes as one step (ARCH `txn.apply`).
- **Priority:** must

#### AC-GEO-080.1 — Failed commands leave the state unchanged

- **Criterion:** For 2 000 seeded commands, of which half are invalid by one injected defect, the state after an invalid command
  equals the state before it (bit-identical canonical encoding, exact), and each valid command adds exactly one revision (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.command_case,
        (holds(geo.invalid(C)) => holds(geo.canonical_state_after(C) == geo.canonical_state_before(C)))
        & (holds((\+ geo.invalid(C))) => holds(geo.revision_count_after(C) == geo.revision_count_before(C) + 1))).
evidence := sampled(gen.CommandCaseHalfInvalid, 2000).
```

### REQ-GEO-081 — Commit validation covers the whole result

- **Statement:** After applying an edit, the resulting `Mesh` satisfies REQ-GEO-030 to REQ-GEO-032 of `mesh3.md` for its class
  and its surface list satisfies REQ-GEO-071 of `surface.md`. A part that appears for the first time in the result gets a default
  `SurfaceParam` with `kind = Patch` and the extent of *Algorithm: default extent of an imported part* (surface.md). A part that no
  longer appears loses its entry. A surviving part keeps its stored `kind` and `extent_m` (surface.md REQ-GEO-071); no edit
  changes a stored kind.
- **Priority:** must

#### AC-GEO-081.1 — Surface lists follow the part assignment

- **Criterion:** For 500 seeded `assign_parts` commands, the surface list after the command equals the part ids of the triangles
  (exact), and every surviving part keeps its previous `SurfaceParam` bit-identically (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.assign_parts_case,
        holds(geo.surface_part_ids(geo.mesh_after(C)) == geo.distinct_part_ids_ascending(geo.mesh_after(C)))
        & all(P, part_id,
            holds(geo.part_survives(C, P))
            => holds(geo.surface_param_after(C, P) == geo.surface_param_before(C, P)))).
evidence := sampled(gen.AssignPartsCase, 500).
```

### REQ-GEO-082 — Topology edits return valid vertex maps

- **Statement:** Every command that changes the vertex count returns `VertexMap`s that pass REQ-GEO-038 of `mesh3.md`, with
  `old_count` equal to the vertex count before the command and `new_count` equal to the count after it (chained for
  `geometry.subdivide`, subdivision.md).
- **Priority:** must

#### AC-GEO-082.1 — Maps match the edit

- **Criterion:** For 500 seeded topology edits (triangles added, triangles removed with compaction, extrusion, subdivision),
  the returned maps pass REQ-GEO-038 (exact); a map that fails it is not returned, and the command returns
  `err:geometry.vertex_map_invalid` instead. For triangles added and triangles removed, the position of every new vertex equals
  its parents' weighted position in the input within `1e-12` (exact on those two operations). For extrusion, the position of every
  duplicate equals `v + d · m` within `1e-12` (REQ-GEO-083 step 2), and its `origin` still names its parent `v`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, geo.topology_edit,
        (holds(geo.edit_result_is_ok(E)) => holds(geo.vertex_maps_valid(geo.returned_maps(E))))
        & (holds((\+ geo.vertex_maps_valid(geo.computed_maps(E)))) => holds(geo.edit_result(E) == Err("geometry.vertex_map_invalid")))
        & all(N, u32,
            holds(geo.is_new_vertex_of_add_or_remove(E, N))
            => holds(geo.max_abs_component(v3.sub(geo.new_position(E, N), geo.weighted_parent_position(E, N))) =< 1.0e-12))
        & all(N, u32,
            holds(geo.is_extrusion_duplicate(E, N))
            => (holds(geo.max_abs_component(v3.sub(geo.new_position(E, N), v3.add(geo.parent_position(E, N), v3.scale(geo.extrusion_normal(E), geo.extrusion_distance(E))))) =< 1.0e-12)
                & holds(geo.origin_parent(E, N) == geo.parent_vertex(E, N))))).
evidence := sampled(gen.TopologyEdit, 500).
```

#### AC-GEO-082.2 — Typed receipts of the vertex-map commands

- **Criterion:** `geometry.triangles_add` on a tetrahedron (`V = 4`) adding one vertex returns `GeometryReceipt::VertexMap` with
  `old_count = 4`, `new_count = 5` and an empty `removed` list (exact). `geometry.subdivide` with `levels = 2` returns
  `GeometryReceipt::VertexMaps` with exactly two maps, whose `new_count` values equal the vertex counts after each level (exact).
  `geometry.vertex_move` returns `GeometryReceipt::None` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.receipt_variant(geo.triangles_add_receipt(geo.tetrahedron(), 1)) == "VertexMap"
            and geo.map_old_count(geo.triangles_add_receipt(geo.tetrahedron(), 1)) == 4
            and geo.map_new_count(geo.triangles_add_receipt(geo.tetrahedron(), 1)) == 5
            and geo.map_removed(geo.triangles_add_receipt(geo.tetrahedron(), 1)) == [])
    & holds(geo.receipt_variant(geo.subdivide_receipt(geo.tetrahedron(), 2)) == "VertexMaps"
            and array.len(geo.subdivide_receipt_new_counts(geo.tetrahedron(), 2)) == 2
            and geo.subdivide_receipt_new_counts(geo.tetrahedron(), 2) == [subdivision.vertices_after(4, 6, 4, 1), subdivision.vertices_after(4, 6, 4, 2)])
    & holds(geo.receipt_variant(geo.vertex_move_receipt(geo.tetrahedron(), [geo.vertex_move_fixture()])) == "None").
evidence := [concrete, concrete, concrete].
```

### REQ-GEO-083 — Extrusion of a triangle selection

- **Statement:** `geometry.extrude_triangles` with selection `S` and `distance d` (finite, non-zero, `|d| ≤ SHAPE_DIM_MAX`)
  performs the following steps in index order. (1) Let `n̄ = Σ_{t∈S} (b − a) × (c − a)` over the selected triangles in ascending
  index order; if `|n̄| < GEO_EPS_DIR · Σ_t |(b − a) × (c − a)|` return `err:geometry.degenerate_normal`; otherwise `m = n̄ / |n̄|`.
  (2) For every vertex referenced by `S`, add a duplicate at `v + d · m`. (3) Remove the triangles of `S` and add, for each selected
  triangle `(p, q, r)`, the triangle `(p', q', r')` with the same part, corner UVs and orientation, using the duplicates. (4) For
  each directed edge `p → q` of a selected triangle whose reverse `q → p` is not an edge of any selected triangle, add the wall
  triangles `(p, q, q')` and `(p, q', p')`, with the part of the selected triangle. Wall corner UVs (`(u, v)`): `p` and `p'` have
  `u = 0`, `q` and `q'` have `u = 1`; `p` and `q` have `v = 0`, `p'` and `q'` have `v = 1`. So `(p, q, q')` has UVs `(0,0), (1,0), (1,1)`
  and `(p, q', p')` has `(0,0), (1,1), (0,1)`. The `u` runs along the edge as a fraction of its length, and `v` from the selection to
  the extruded copy, both in `[0, 1]` (the part's stored extent is not changed by this command, surface.md REQ-GEO-071). (5) If `d < 0`, reverse the index order of every added triangle. (6) Remove original vertices that no triangle references
  and compact the indices. The command returns the `VertexMap`: duplicates have `origin = [(v, 1.0)]`, and vertices that are
  removed by step 6 are listed in `removed`.
- **Priority:** must

#### AC-GEO-083.1 — Extrusion of a closed-cube face is closed

- **Criterion:** Extruding the two triangles of one face of a closed cube with `d = 0.5` gives a valid `Solid` (exact), with
  signed volume `V_cube + 0.5 · face area` within `1e-12` relative (approximate), 4 wall quads (8 triangles), and a vertex count of
  `8 + 4` before compaction and `8 + 4` after (exact: no original vertex of the face is interior to it).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(geo.valid_as(geo.extruded(geo.closed_cube(), geo.cube_face_triangles(), 0.5), Solid()))
    & holds(f64.abs(mesh3.signed_volume(geo.extruded(geo.closed_cube(), geo.cube_face_triangles(), 0.5))
                    - (mesh3.signed_volume(geo.closed_cube()) + 0.5 * geo.selection_area(geo.closed_cube(), geo.cube_face_triangles())))
            =< 1.0e-12 * (mesh3.signed_volume(geo.closed_cube()) + 0.5 * geo.selection_area(geo.closed_cube(), geo.cube_face_triangles())))
    & holds(geo.wall_quad_count(geo.closed_cube(), geo.cube_face_triangles()) == 4
            and geo.wall_triangle_count(geo.closed_cube(), geo.cube_face_triangles()) == 8)
    & holds(geo.extruded_vertex_count_before_compaction(geo.closed_cube(), geo.cube_face_triangles(), 0.5) == 8 + 4
            and geo.vertex_count(geo.extruded(geo.closed_cube(), geo.cube_face_triangles(), 0.5)) == 8 + 4).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-GEO-083.2 — Extruding a zero normal is rejected

- **Criterion:** A selection of two triangles with opposite orientations returns `err:geometry.degenerate_normal`, and so does a
  selection whose area-weighted normal sum is zero within `GEO_EPS_DIR` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.extrude_outcome(geo.opposite_pair_case()) == Err("geometry.degenerate_normal"))
    & all(C, geo.extrude_case,
        (holds(geo.distance_of(C) \== 0.0 and f64.abs(geo.distance_of(C)) =< limit.geo_shape_dim_max)
         & holds(geo.extrude_normal_degenerate(geo.mesh_of(geo.state_of(C), geo.document_of(C), geo.node_of(C)), geo.triangles_of(C))))
        => holds(geo.extrude_outcome(C) == Err("geometry.degenerate_normal"))).
evidence := [concrete, universal].
```

#### AC-GEO-083.3 — Wall corner UVs are exact and in range

- **Criterion:** For 500 seeded selections with boundary edges, every wall triangle corner has `u` and `v` in `{0, 1}` (exact,
  equal to the values stated in REQ-GEO-083 step 4), so every wall corner UV lies in `[0, 1]²`, and each wall triangle's
  corner UVs are those of its listed corners (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.boundary_selection_case,
        all(W, u32, all(K, u8,
            (holds(geo.is_wall_triangle(C, W)) & holds(K < 3))
            => (holds(geo.corner_u(C, W, K) == 0.0 or geo.corner_u(C, W, K) == 1.0)
                & holds(geo.corner_v(C, W, K) == 0.0 or geo.corner_v(C, W, K) == 1.0)
                & holds(geo.corner_uv(C, W, K) == geo.step_4_corner_uv(C, W, K))
                & holds(0.0 =< geo.corner_u(C, W, K) and geo.corner_u(C, W, K) =< 1.0 and 0.0 =< geo.corner_v(C, W, K) and geo.corner_v(C, W, K) =< 1.0))))).
evidence := sampled(gen.BoundarySelectionCase, 500).
```

### REQ-GEO-084 — Changing the declared class

- **Statement:** `geometry.set_class` changes the declared `MeshClass` of a mesh without changing its triangles or positions. The
  result is commit-validated under the new class (REQ-GEO-081). Changing to `Surface` is valid whenever the mesh is valid as a
  `Surface`; changing to `Solid` requires the closed, positive-volume rules of REQ-GEO-032 of `mesh3.md`. A mesh whose surface
  is closed by `geometry.triangles_add` is therefore declared `Solid` with this command, without removing triangles. The command
  makes no change to positions, triangles, parts or surfaces other than what REQ-GEO-081 requires.
- **Priority:** must

#### AC-GEO-084.1 — Class change is exact

- **Criterion:** For 500 seeded closed meshes declared `Surface`, `set_class(Solid)` succeeds and returns the same `triangles`,
  `positions` and `parts` bit-identically (exact). For 500 seeded open meshes, `set_class(Solid)` returns `err:geometry.open_boundary`
  with `index` = the first boundary edge's first vertex and the state unchanged (exact). `set_class(Surface)` on a closed `Solid`
  succeeds for every seeded case (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.closed_surface_mesh,
        holds(geo.set_class_result(M, Solid()) == Ok(geo.with_class(M, Solid())))
        & holds(geo.triangles(geo.with_class(M, Solid())) == geo.triangles(M)
                and geo.positions(geo.with_class(M, Solid())) == geo.positions(M)
                and geo.parts(geo.with_class(M, Solid())) == geo.parts(M)))
    & all(M, geo.open_mesh,
        holds(geo.set_class_result(M, Solid()) == Err("geometry.open_boundary"))
        & holds(geo.error_index(geo.set_class_result(M, Solid())) == geo.first_boundary_edge_first_vertex(M))
        & holds(geo.state_after_set_class(M, Solid()) == geo.state_before_set_class(M)))
    & all(M, geo.closed_solid_mesh,
        holds(geo.set_class_result(M, Surface()) == Ok(geo.with_class(M, Surface())))).
evidence := [sampled(gen.ClosedSurfaceMesh, 500), sampled(gen.OpenMesh, 500), sampled(gen.ClosedSolidMesh, 500)].
```

### REQ-GEO-085 — Job forms compute the command result

- **Statement:** A job of `GeometryJob` (§5) computes the same result as the command or query it stands for, using the same pure
  function. For inputs within the command limits, the job result equals the command result bit-for-bit. A job never commits a
  result computed against a different revision (§5, `base_revision`).
- **Priority:** must

#### AC-GEO-085.1 — Job result equals command result

- **Criterion:** For 300 seeded edits (triangles added, extrusion, subdivision at one level, set_class) whose results lie within
  `MAX_COMMAND_GEOMETRY_TRIANGLES`, the committed state after `geometry.submit_job` equals the state after the direct command, bit-identically
  in canonical encoding (exact). A job whose `base_revision` is no longer the head of its branch commits nothing and ends `Failed`
  with `err:job.base_revision_stale` (ADR-0139, exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, geo.edit_within_command_limit,
        holds(geo.canonical_encoding(geo.state_after_job(E)) == geo.canonical_encoding(geo.state_after_direct_command(E))))
    & all(J, geo.job_with_stale_base_revision,
        holds(geo.state_after_job(J) == geo.state_before_job(J))
        & holds(geo.job_status(J) == Failed())
        & holds(geo.job_error(J) == Err("job.base_revision_stale"))).
evidence := [sampled(gen.EditWithinCommandLimit, 300), universal].
```

#### AC-GEO-085.2 — The Command job admits the WL-GEO-SUB subdivision

- **Criterion:** On `WL-GEO-SUB` (`workloads.md` §3: a 512 × 512 grid of 522 242 triangles, `cmd:geometry.subdivide` with `levels` = 1
  and Loop mode), the direct command returns `err:geometry.limit_exceeded`, and the `Command` job is admitted. Its result has
  2 088 968 triangles and 1 046 529 vertices. The job reports 2 088 968 units in two steps, of 1 048 576 and 1 040 392 units, and
  every step reports at most `JOB_STEP_BUDGET_UNITS` = 1 048 576 units (exact).
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-GEO-SUB".
unit := "job_step_unit".
threshold := at_most(1048576).
expect := [direct_command_result == Err("geometry.limit_exceeded"), command_job_admitted == true, result_triangles == 2088968, result_vertices == 1046529, job_units == 2088968, step_units == [1048576, 1040392], max(step_units) =< 1048576].
```

### REQ-GEO-087 — The CheckMesh job counts its work in units of each phase

- **Statement:** `GeometryJob::CheckMesh` (§5) counts every phase of Algorithm: validation (`mesh3.md`, *Counted units*). The
  triangle pass (steps V2 to V5, E and Vol) counts its work with `TriangleVisitor` (§5): each triangle index of the node's `Mesh` is
  visited exactly once, in index order, and each visit increments `visits` by one and reports one unit. The vertex-indexed phases
  V1 and R report one unit per vertex, step C reports one unit per vertex placed in the grid and one per vertex-pair test, step F
  reports one unit per vertex and incident-triangle pair (`3T` when every index is valid), and Sort reports one unit per issue.
  Step V0 reports no unit. Every step reports at most `JOB_STEP_BUDGET_UNITS` units, all of one phase, and the sum of the units
  reported over a job equals the job's counted work (DEF-PERF-R8-390, ADR-1085).
- **Priority:** must

#### AC-GEO-087.1 — Counted units on the largest grid

- **Criterion:** On `WL-GEO-CHK` (`workloads.md` §3), a grid of 1024 × 1024 vertices, with `V = 1 048 576 = MAX_MESH_VERTICES`
  and `T = 2 · 1023² = 2 093 058` triangles, the CheckMesh job reports per phase: the triangle pass 2 093 058 units in two steps
  (1 048 576 and 1 044 482); V1 1 048 576 units in one step; R 1 048 576 units in one step; C 1 048 576 placements and 0 pair
  tests, in one step; F 6 279 174 units (`3T`) in six steps (five of 1 048 576 and one of 1 036 294); Sort 0 units. The total is
  11 517 960 units. Every step reports at most `JOB_STEP_BUDGET_UNITS` = 1 048 576 units, and the visitor counter equals
  2 093 058 when the job completes (exact).
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-GEO-CHK".
unit := "job_step_unit".
threshold := at_most(1048576).
expect := [triangle_pass_step_units == [1048576, 1044482], triangle_pass_units == 2093058, v1_step_units == [1048576], r_step_units == [1048576], c_step_units == [1048576], c_pair_tests == 0, f_step_units == [1048576, 1048576, 1048576, 1048576, 1048576, 1036294], f_units == 6279174, sort_units == 0, total_units == 11517960, max(step_units) =< 1048576, visitor_counter_at_completion == 2093058].
```

#### AC-GEO-087.2 — Counter and result agree on small meshes

- **Criterion:** For 100 seeded meshes with between 1 and 4 096 triangles, all of whose indices are valid, the result of the
  CheckMesh job equals the result of `qry:geometry.check_mesh` (exact), the sum of the units reported over the job's steps equals
  `4T + 3V + P + I` (exact), where `P` is the number of vertex-pair distance tests of step C and `I` is the number of issues in the
  report, and the visitor counter equals `T` at completion (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.small_mesh_with_valid_indices,
        holds(geo.check_mesh_job_result(M) == qry:geometry.check_mesh(geo.state_with_mesh(M), geo.fixture_document(), geo.fixture_node()))
        & holds(geo.summed_job_step_units(M) == 4 * geo.triangle_count(M) + 3 * geo.vertex_count(M) + geo.pair_tests_of_step_c(M) + geo.issue_count(M))
        & holds(geo.visitor_counter_at_completion(M) == geo.triangle_count(M))).
evidence := sampled(gen.SmallMeshWithValidIndices, 100).
```

## 3. The command table

### cmd:geometry.shape_set — Replace the node's geometry with a shape

- **Satisfies:** REQ-GEO-039, REQ-GEO-040, REQ-GEO-080
- **Gating:** REQ-GEO-039, REQ-GEO-040, REQ-GEO-080
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, node: Id<Node>, shape: Shape }`.
- **Result:** `()`. The node's `Geometry` becomes `Geometry::Shape(shape)`.
- **Errors:** `err:node.not_found`, `err:geometry.parameter_out_of_range`, `err:geometry.radius_invalid`,
  `err:geometry.curve_invalid`, `err:geometry.limit_exceeded`, `err:geometry.non_finite_value`,
  `err:geometry.polygon_invalid`, `err:geometry.polygon_self_intersection`, `err:geometry.hole_not_contained`,
  `err:geometry.surface_invalid` (an extrusion scaled outline, if it is the path). The error path is the field of `shape` that failed.
- **Undo:** one revision; undo restores the previous `Geometry` value.
- **Surfaces:** UI: none in this area; the shape editor of the frontend (UI) issues it. MCP `geometry_shape_set`; CLI `eidovra geometry shape-set`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `shapes.first_error(Shape) == err:geometry.parameter_out_of_range` | `err:geometry.parameter_out_of_range` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 3 | `shapes.first_error(Shape) == err:geometry.radius_invalid` | `err:geometry.radius_invalid` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 4 | `shapes.first_error(Shape) == err:geometry.curve_invalid` | `err:geometry.curve_invalid` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 5 | `shapes.first_error(Shape) == err:geometry.limit_exceeded` | `err:geometry.limit_exceeded` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 6 | `shapes.first_error(Shape) == err:geometry.non_finite_value` | `err:geometry.non_finite_value` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 7 | `shapes.first_error(Shape) == err:geometry.polygon_invalid` | `err:geometry.polygon_invalid` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 8 | `shapes.first_error(Shape) == err:geometry.polygon_self_intersection` | `err:geometry.polygon_self_intersection` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 9 | `shapes.first_error(Shape) == err:geometry.hole_not_contained` | `err:geometry.hole_not_contained` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 10 | `shapes.first_error(Shape) == err:geometry.surface_invalid` | `err:geometry.surface_invalid` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 11 | `true` | `ok(geo.set_geometry(State, Document, Node, geo.shape_geometry(Shape)), None(), [])` | `REQ-GEO-039`, `REQ-GEO-080` |

```noema geo.shape_set
def shapes.first_error :: shape -> error_or_none.
def geo.shape_geometry :: shape -> geometry.
```

`shapes.first_error` is the error that the validation of REQ-GEO-040 (with tube.md REQ-GEO-044 and shapes.md REQ-GEO-045 and REQ-GEO-055) returns for the shape, or `none`; the error path is the field that failed. When a shape has several faults, it returns the first of them in the order of the `Errors` line of this command (rows 2 to 10), so the first failing row decides. The check runs before any state change. A node without a `Geometry` component receives the shape as its first geometry, so this command has no `no_geometry` row.

Algorithm: validate `shape` (REQ-GEO-040 of `shapes.md`) before any state change. On success, replace the component.

### cmd:geometry.bake_shape — Convert a shape into an editable triangle mesh

- **Satisfies:** REQ-GEO-041, REQ-GEO-042, REQ-GEO-043, REQ-GEO-044 (tube.md), REQ-GEO-045, REQ-GEO-048, REQ-GEO-055, REQ-GEO-073, REQ-GEO-080, REQ-GEO-081
- **Gating:** REQ-GEO-041, REQ-GEO-042, REQ-GEO-043, REQ-GEO-044, REQ-GEO-045, REQ-GEO-048, REQ-GEO-055, REQ-GEO-073, REQ-GEO-080, REQ-GEO-081
- **Effects:** none
- **Limits:** limit.geo_max_command_geometry_triangles
- **Payload:** `{ document: Id<Document>, node: Id<Node>, tessellation: Tessellation }`.
- **Result:** `()`. The node's `Geometry` becomes `Geometry::Mesh` with the tessellated mesh, its `corner_uv` and its surface list
  (table of surface.md). The shape's parameters are discarded from the component; the mesh is the stored form.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.parameter_out_of_range`
  (tessellation ranges), `err:geometry.limit_exceeded` (chord-required counts above their caps, or predicted sizes above the mesh
  limits, shapes.md REQ-GEO-041 and REQ-GEO-048; or a predicted result above `MAX_COMMAND_GEOMETRY_TRIANGLES`, whose `limit` is
  `262144` and which runs unchanged as `geometry.submit_job` wrapping this command), the errors of REQ-GEO-040 of `shapes.md`, the tube codes of tube.md REQ-GEO-044,
  and the lathe codes of shapes.md REQ-GEO-055 (for example `err:geometry.curve_invalid`, `err:geometry.radius_invalid`). Also: the codes of REQ-GEO-040 as listed for `cmd:geometry.shape_set`: `err:geometry.non_finite_value`, `err:geometry.polygon_invalid`, `err:geometry.polygon_self_intersection`, `err:geometry.hole_not_contained`, `err:geometry.surface_invalid`.
- **Undo:** one revision; undo restores the `Shape` payload.
- **Surfaces:** UI: none in this area (the frontend's "bake" action issues it); MCP `geometry_bake_shape`; CLI `eidovra geometry bake-shape`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== shape` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `\+ geo.tessellation_in_range(Tessellation)` | `err:geometry.parameter_out_of_range` | `REQ-GEO-041` |
| 5 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.parameter_out_of_range` | `err:geometry.parameter_out_of_range` | `REQ-GEO-040` |
| 6 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.radius_invalid` | `err:geometry.radius_invalid` | `REQ-GEO-044` |
| 7 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.curve_invalid` | `err:geometry.curve_invalid` | `REQ-GEO-044`, `REQ-GEO-055` |
| 8 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.non_finite_value` | `err:geometry.non_finite_value` | `REQ-GEO-040` |
| 9 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.polygon_invalid` | `err:geometry.polygon_invalid` | `REQ-GEO-045` |
| 10 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.polygon_self_intersection` | `err:geometry.polygon_self_intersection` | `REQ-GEO-045` |
| 11 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.hole_not_contained` | `err:geometry.hole_not_contained` | `REQ-GEO-045` |
| 12 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.surface_invalid` | `err:geometry.surface_invalid` | `REQ-GEO-045` |
| 13 | `shapes.first_error(geo.shape_of(State, Document, Node)) == err:geometry.limit_exceeded` | `err:geometry.limit_exceeded` | `REQ-GEO-040`, `AC-GEO-040.1` |
| 14 | `shapes.tessellation_refused(geo.shape_of(State, Document, Node), Tessellation)` | `err:geometry.limit_exceeded` | `REQ-GEO-041`, `REQ-GEO-048` |
| 15 | `shapes.predicted_triangles(geo.shape_of(State, Document, Node), Tessellation) > limit.geo_max_command_geometry_triangles` | `err:geometry.limit_exceeded` | `REQ-GEO-080`, `AC-GEO-085.1` |
| 16 | `true` | `ok(geo.set_geometry(State, Document, Node, geo.mesh_geometry(shapes.bake(geo.shape_of(State, Document, Node), Tessellation))), None(), [])` | `REQ-GEO-041`, `REQ-GEO-073`, `REQ-GEO-081` |

```noema geo.bake_shape
def geo.shape_of :: app_state -> id(document) -> id(node) -> shape.
def geo.tessellation_in_range :: tessellation -> bool.
def shapes.tessellation_refused :: shape -> tessellation -> bool.
def shapes.predicted_triangles :: shape -> tessellation -> u64.
def shapes.bake :: shape -> tessellation -> mesh_geometry.
```

`shapes.tessellation_refused` is the refusal of REQ-GEO-041 and REQ-GEO-048 (chord-required counts above their caps, predicted sizes above the mesh limits). A prediction of sizes presupposes valid dimensions, so the validity rows precede the limit rows.

Algorithm: tessellate per `shapes.md` (sphere, capsule, frustum, box, tube, extrude and lathe rules) and `tube.md`, assign `corner_uv` by the
rules of those requirements, build the surface list from the defaults table of `surface.md` (one entry per part of the table row of the
shape kind; a lathe has part `0` of kind `Periodic`, extent `(2π R, L)`), and validate the result under REQ-GEO-081.

### cmd:geometry.vertex_move — Move vertices

- **Satisfies:** REQ-GEO-031, REQ-GEO-081, REQ-GEO-080
- **Gating:** REQ-GEO-031, REQ-GEO-081, REQ-GEO-080, REQ-GEO-082
- **Effects:** none
- **Limits:** limit.geo_max_payload_list_entries, limit.geo_coord_limit
- **Payload:** `{ document: Id<Document>, node: Id<Node>, moves: [VertexMove] }`, length 1 to `MAX_PAYLOAD_LIST_ENTRIES`. Indices may not repeat (`duplicate_index`).
- **Result:** `()`. Each listed vertex takes its new position; no other data changes.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.selection_empty`
  (empty `moves`), `err:geometry.index_out_of_range` (path `moves[i].index`), `err:geometry.duplicate_index`,
  `err:geometry.non_finite_value`, `err:geometry.parameter_out_of_range` (a `position` component with `|x| > GEO_COORD_LIMIT`),
  `err:geometry.degenerate_triangle` (a moved triangle would have area at most `GEO_EPS_AREA`), `err:geometry.inconsistent_winding`
  (a move flips a triangle of a `Solid` so the volume is not positive). Also: `err:geometry.limit_exceeded` (a payload list longer than `MAX_PAYLOAD_LIST_ENTRIES`, §1).
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the viewport move tool issues it); MCP `geometry_vertex_move`; CLI `eidovra geometry vertex-move`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `array.len(Moves) == 0` | `err:geometry.selection_empty` | `REQ-GEO-031` |
| 5 | `array.len(Moves) > limit.geo_max_payload_list_entries` | `err:geometry.limit_exceeded` | `REQ-GEO-031` |
| 6 | `geo.has_repeated_index(Moves)` | `err:geometry.duplicate_index` | `REQ-GEO-031` |
| 7 | `geo.move_index_beyond(geo.mesh_of(State, Document, Node), Moves)` | `err:geometry.index_out_of_range` | `REQ-GEO-031` |
| 8 | `\+ geo.moves_finite(Moves)` | `err:geometry.non_finite_value` | `REQ-GEO-031` |
| 9 | `geo.moves_max_abs_component(Moves) > limit.geo_coord_limit` | `err:geometry.parameter_out_of_range` | `REQ-GEO-031` |
| 10 | `geo.commit_error(geo.moved_mesh(geo.mesh_of(State, Document, Node), Moves)) == err:geometry.degenerate_triangle` | `err:geometry.degenerate_triangle` | `REQ-GEO-031`, `REQ-GEO-081` |
| 11 | `geo.commit_error(geo.moved_mesh(geo.mesh_of(State, Document, Node), Moves)) == err:geometry.inconsistent_winding` | `err:geometry.inconsistent_winding` | `REQ-GEO-032`, `REQ-GEO-081` |
| 12 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.moved_mesh(geo.mesh_of(State, Document, Node), Moves)), None(), [])` | `REQ-GEO-031`, `AC-GEO-082.2` |

```noema geo.vertex_move
def geo.moved_mesh :: mesh3 -> array(vertex_move) -> mesh3.
geo.moved_mesh(Mesh, Moves) := mesh3.with_positions(Mesh, array.fold(geo.move_one, mesh3.positions(Mesh), Moves)).
def geo.move_one :: array(vec3) -> vertex_move -> array(vec3).
geo.move_one(Positions, VertexMove(I, Pos)) := array.set(Positions, I, Pos).
def geo.moves_max_abs_component :: array(vertex_move) -> f64.
```

The rows 4 to 9 are the list checks of the Algorithm (empty, payload length, duplicate, index, finiteness, coordinate limit), in that order, with the payload-length limit of section 1 as row 5; the moves apply in the listed order to a copy, and the commit validation then decides rows 10 and 11.

Algorithm: check the list (empty, payload length, duplicate, index, finiteness, coordinate limit) in that order; apply moves in the listed order to a copy; then run
commit validation (REQ-GEO-081). Coincident-vertex warnings (REQ-GEO-033 of `mesh3.md`) do not fail the command.

### cmd:geometry.triangles_add — Add triangles, optionally with new vertices

- **Satisfies:** REQ-GEO-031, REQ-GEO-032, REQ-GEO-038, REQ-GEO-080, REQ-GEO-081, REQ-GEO-082
- **Gating:** REQ-GEO-031, REQ-GEO-032, REQ-GEO-038, REQ-GEO-080, REQ-GEO-081, REQ-GEO-082, REQ-GEO-071, REQ-ARCH-168
- **Effects:** none
- **Limits:** limit.geo_max_payload_list_entries, limit.geo_coord_limit, limit.geo_max_command_geometry_triangles
- **Payload:** `{ document: Id<Document>, node: Id<Node>, new_vertices: [Vec3], triangles: [NewTriangle] }`. `triangles` has length 1 to `MAX_PAYLOAD_LIST_ENTRIES`.
- **Result:** `VertexMap` with `old_count` = V and `new_count` = V + `len(new_vertices)`, `removed` empty. Original vertices keep
  their indices with `origin = [(i, 1.0)]`. New vertices take indices `V..V+n` with `origin = []` (no inherited data: they are
  fresh vertices, and the owner of per-vertex data supplies their values, ADR-0308).
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.selection_empty`,
  `err:geometry.index_out_of_range` (path `triangles[i].corners[k]`), `err:geometry.non_finite_value`, `err:geometry.parameter_out_of_range` (a new vertex component with
  `|x| > GEO_COORD_LIMIT`), `err:geometry.uv_out_of_range`, `err:geometry.degenerate_triangle`, `err:geometry.duplicate_triangle`,
  `err:geometry.non_manifold_edge`, `err:geometry.inconsistent_winding`, `err:geometry.open_boundary` (for `Solid`),
  `err:geometry.vertex_unreferenced` (a new vertex used by no triangle), `err:geometry.limit_exceeded`.
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the viewport triangle tool issues it); MCP `geometry_triangles_add`; CLI `eidovra geometry triangles-add`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `array.len(Triangles) == 0` | `err:geometry.selection_empty` | `REQ-GEO-031` |
| 5 | `array.len(Triangles) > limit.geo_max_payload_list_entries or array.len(NewVertices) > limit.geo_max_payload_list_entries` | `err:geometry.limit_exceeded` | `REQ-GEO-031`, `REQ-GEO-080` |
| 6 | `geo.corner_beyond(geo.mesh_of(State, Document, Node), NewVertices, Triangles)` | `err:geometry.index_out_of_range` | `REQ-GEO-031` |
| 7 | `\+ geo.vertices_finite(NewVertices)` | `err:geometry.non_finite_value` | `REQ-GEO-031` |
| 8 | `geo.vertices_max_abs_component(NewVertices) > limit.geo_coord_limit` | `err:geometry.parameter_out_of_range` | `REQ-GEO-031` |
| 9 | `\+ geo.new_uvs_in_unit(Triangles)` | `err:geometry.uv_out_of_range` | `REQ-GEO-031`, `AC-GEO-031.1` |
| 10 | `geo.repeats_corner(Triangles)` | `err:geometry.degenerate_triangle` | `REQ-GEO-031` |
| 11 | `geo.triangle_count(geo.mesh_of(State, Document, Node)) + array.len(Triangles) > limit.geo_max_command_geometry_triangles` | `err:geometry.limit_exceeded` | `REQ-GEO-080`, `REQ-GEO-081` |
| 12 | `geo.commit_error(geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)) == err:geometry.degenerate_triangle` | `err:geometry.degenerate_triangle` | `REQ-GEO-031` |
| 13 | `geo.commit_error(geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)) == err:geometry.duplicate_triangle` | `err:geometry.duplicate_triangle` | `REQ-GEO-031` |
| 14 | `geo.commit_error(geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)) == err:geometry.non_manifold_edge` | `err:geometry.non_manifold_edge` | `REQ-GEO-032` |
| 15 | `geo.commit_error(geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)) == err:geometry.inconsistent_winding` | `err:geometry.inconsistent_winding` | `REQ-GEO-032` |
| 16 | `geo.commit_error(geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)) == err:geometry.open_boundary` | `err:geometry.open_boundary` | `REQ-GEO-032` |
| 17 | `geo.commit_error(geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)) == err:geometry.vertex_unreferenced` | `err:geometry.vertex_unreferenced` | `REQ-GEO-032` |
| 18 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.added_mesh(geo.mesh_of(State, Document, Node), NewVertices, Triangles)), VertexMap(geo.add_vertex_map(geo.vertex_count(geo.mesh_of(State, Document, Node)), array.len(NewVertices))), [])` | `REQ-GEO-038`, `REQ-GEO-082`, `AC-GEO-082.2` |

```noema geo.triangles_add
def geo.added_mesh :: mesh3 -> array(vec3) -> array(new_triangle) -> mesh3.
def geo.add_vertex_map :: u64 -> u64 -> vertex_map.
geo.add_vertex_map(V, N) := VertexMap(V, V + N, array.concat(array.tabulate(V, geo.origin_self), array.fill(N, [])), []).
def geo.origin_self :: u64 -> array(pair).
geo.origin_self(I) := [(I, 1.0)].
```

The rows 4 to 10 are the payload checks, in the order of the Algorithm, before any mesh copy; row 11 is the result size, computed before any write (REQ-GEO-080, `errors.md`); rows 12 to 17 are the commit validation, whose first error decides. Original vertices keep `origin = [(i, 1.0)]` and new vertices have an empty origin.

Algorithm: check the payload (lengths, indices, finiteness, UV ranges, corner repeats) before any mesh copy; apply; commit validation.
A new triangle that uses an existing vertex `i` and a new vertex is valid as soon as the whole result is valid.

### cmd:geometry.remove_triangles — Remove triangles and compact vertices

- **Satisfies:** REQ-GEO-032, REQ-GEO-080, REQ-GEO-081, REQ-GEO-082
- **Gating:** REQ-GEO-032, REQ-GEO-080, REQ-GEO-081, REQ-GEO-082, REQ-ARCH-168
- **Effects:** none
- **Limits:** limit.geo_max_payload_list_entries
- **Payload:** `{ document: Id<Document>, node: Id<Node>, triangles: [u32], class: MeshClass }`. `class` is the class of the result; `Surface` allows open boundaries.
- **Result:** `VertexMap` with `removed` listing vertices no longer referenced, and the remaining vertices renumbered in ascending
  old-index order (`origin` gives each new vertex its old index with weight 1).
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.selection_empty`,
  `err:geometry.index_out_of_range`, `err:geometry.duplicate_index`, `err:geometry.open_boundary` and the other REQ-GEO-032 codes for
  `class = Solid`, `err:geometry.inconsistent_winding` (empty `Solid` result). Also: `err:geometry.limit_exceeded` (a payload list longer than `MAX_PAYLOAD_LIST_ENTRIES`, §1); `err:geometry.pinched_vertex` (a removal can split a vertex fan, REQ-GEO-032).
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the viewport delete action issues it); MCP `geometry_remove_triangles`; CLI `eidovra geometry remove-triangles`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `array.len(Triangles) == 0` | `err:geometry.selection_empty` | `REQ-GEO-032` |
| 5 | `array.len(Triangles) > limit.geo_max_payload_list_entries` | `err:geometry.limit_exceeded` | `REQ-GEO-032` |
| 6 | `geo.triangle_beyond(geo.mesh_of(State, Document, Node), Triangles)` | `err:geometry.index_out_of_range` | `REQ-GEO-032` |
| 7 | `geo.has_repeated_value(Triangles)` | `err:geometry.duplicate_index` | `REQ-GEO-032` |
| 8 | `geo.commit_error(geo.removed_mesh(geo.mesh_of(State, Document, Node), Triangles, Class)) == err:geometry.open_boundary` | `err:geometry.open_boundary` | `REQ-GEO-032` |
| 9 | `geo.commit_error(geo.removed_mesh(geo.mesh_of(State, Document, Node), Triangles, Class)) == err:geometry.pinched_vertex` | `err:geometry.pinched_vertex` | `REQ-GEO-032` |
| 10 | `geo.commit_error(geo.removed_mesh(geo.mesh_of(State, Document, Node), Triangles, Class)) == err:geometry.inconsistent_winding` | `err:geometry.inconsistent_winding` | `REQ-GEO-032` |
| 11 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.removed_mesh(geo.mesh_of(State, Document, Node), Triangles, Class)), VertexMap(geo.removal_map(geo.mesh_of(State, Document, Node), geo.removed_mesh(geo.mesh_of(State, Document, Node), Triangles, Class))), [])` | `REQ-GEO-082`, `AC-GEO-082.1` |

```noema geo.remove_triangles
def geo.removed_mesh :: mesh3 -> array(u32) -> mesh_class -> mesh3.
def geo.removal_map :: mesh3 -> mesh3 -> vertex_map.
```

`geo.removal_map` renumbers the vertices that stay referenced in ascending old-index order (`origin` = the old index with weight 1) and lists the others in `removed`, ascending.

Removing triangles does not repair a mesh. Declaring the result `Surface` is a statement of the result's class, not a fix of an input defect.

### cmd:geometry.set_class — Change the declared mesh class

- **Satisfies:** REQ-GEO-084, REQ-GEO-032, REQ-GEO-080, REQ-GEO-081
- **Gating:** REQ-GEO-084, REQ-GEO-032, REQ-GEO-080, REQ-GEO-081
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, node: Id<Node>, class: MeshClass }`.
- **Result:** `()`. The node's `Mesh` keeps its triangles, positions, parts and surfaces, and its `class` becomes `class`.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.open_boundary`,
  `err:geometry.non_manifold_edge`, `err:geometry.pinched_vertex`, `err:geometry.inconsistent_winding`,
  `err:geometry.vertex_unreferenced` (the commit validation of the new class).
- **Undo:** one revision.
- **Surfaces:** UI: the mesh panel's "closed" toggle issues it; MCP `geometry_set_class`; CLI `eidovra geometry set-class`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `geo.commit_error(geo.with_class(geo.mesh_of(State, Document, Node), Class)) == err:geometry.open_boundary` | `err:geometry.open_boundary` | `REQ-GEO-084`, `AC-GEO-084.1` |
| 5 | `geo.commit_error(geo.with_class(geo.mesh_of(State, Document, Node), Class)) == err:geometry.non_manifold_edge` | `err:geometry.non_manifold_edge` | `REQ-GEO-084`, `AC-GEO-084.1` |
| 6 | `geo.commit_error(geo.with_class(geo.mesh_of(State, Document, Node), Class)) == err:geometry.pinched_vertex` | `err:geometry.pinched_vertex` | `REQ-GEO-084`, `AC-GEO-084.1` |
| 7 | `geo.commit_error(geo.with_class(geo.mesh_of(State, Document, Node), Class)) == err:geometry.inconsistent_winding` | `err:geometry.inconsistent_winding` | `REQ-GEO-084`, `AC-GEO-084.1` |
| 8 | `geo.commit_error(geo.with_class(geo.mesh_of(State, Document, Node), Class)) == err:geometry.vertex_unreferenced` | `err:geometry.vertex_unreferenced` | `REQ-GEO-084`, `AC-GEO-084.1` |
| 9 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.with_class(geo.mesh_of(State, Document, Node), Class)), None(), [])` | `REQ-GEO-084`, `AC-GEO-084.1` |

```noema geo.set_class
def geo.with_class :: mesh3 -> mesh_class -> mesh3.
```

`geo.with_class` copies the mesh with the new class and changes nothing else; the first error of the commit validation under that class (REQ-GEO-032 of `mesh3.md`, volume step included) decides.

Algorithm: copy the mesh with the new class; run REQ-GEO-032 of `mesh3.md` for that class (the validation algorithm, `Vol` step included);
on success replace the class. The result is unchanged when the command fails.

### cmd:geometry.extrude_triangles — Extrude a triangle selection along its average normal

- **Satisfies:** REQ-GEO-083, REQ-GEO-082, REQ-GEO-080, REQ-GEO-081
- **Gating:** REQ-GEO-083, REQ-GEO-082, REQ-GEO-080, REQ-GEO-081, REQ-ARCH-168
- **Effects:** none
- **Limits:** limit.geo_max_payload_list_entries, limit.geo_shape_dim_max, limit.geo_coord_limit, limit.geo_max_command_geometry_triangles
- **Payload:** `{ document: Id<Document>, node: Id<Node>, triangles: [u32], distance: f64 }`. `triangles` has length 1 to `MAX_PAYLOAD_LIST_ENTRIES` with no repeats; `distance` is finite,
  non-zero, with `|distance| ≤ SHAPE_DIM_MAX`.
- **Result:** `VertexMap` of the edit (REQ-GEO-083 step 6): duplicated vertices map to their originals, and vertices no longer
  referenced appear in `removed`.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.selection_empty`,
  `err:geometry.index_out_of_range`, `err:geometry.duplicate_index`, `err:geometry.parameter_out_of_range` (distance zero or above
  `SHAPE_DIM_MAX`), `err:geometry.non_finite_value`, `err:geometry.degenerate_normal` (zero area-weighted normal, REQ-GEO-083.2),
  `err:geometry.parameter_out_of_range` (a duplicate position beyond `GEO_COORD_LIMIT`), `err:geometry.limit_exceeded`,
  `err:geometry.inconsistent_winding` (commit validation of a `Solid` result).
- **Undo:** one revision; undo restores the previous `Mesh` value.
- **Surfaces:** UI: none in this area (the viewport extrude tool issues it); MCP `geometry_extrude_triangles`; CLI `eidovra geometry extrude-triangles`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `array.len(Triangles) == 0` | `err:geometry.selection_empty` | `REQ-GEO-083` |
| 5 | `array.len(Triangles) > limit.geo_max_payload_list_entries` | `err:geometry.limit_exceeded` | `REQ-GEO-083` |
| 6 | `geo.triangle_beyond(geo.mesh_of(State, Document, Node), Triangles)` | `err:geometry.index_out_of_range` | `REQ-GEO-083` |
| 7 | `geo.has_repeated_value(Triangles)` | `err:geometry.duplicate_index` | `REQ-GEO-083` |
| 8 | `\+ num.is_finite(Distance)` | `err:geometry.non_finite_value` | `REQ-GEO-083` |
| 9 | `num.abs(Distance) == 0.0 or num.abs(Distance) > limit.geo_shape_dim_max` | `err:geometry.parameter_out_of_range` | `REQ-GEO-083` |
| 10 | `geo.extrude_normal_degenerate(geo.mesh_of(State, Document, Node), Triangles)` | `err:geometry.degenerate_normal` | `REQ-GEO-083`, `AC-GEO-083.2` |
| 11 | `geo.max_abs_component(geo.extrude_duplicates(geo.mesh_of(State, Document, Node), Triangles, Distance)) > limit.geo_coord_limit` | `err:geometry.parameter_out_of_range` | `REQ-GEO-083` |
| 12 | `geo.triangle_count(geo.extruded(geo.mesh_of(State, Document, Node), Triangles, Distance)) > limit.geo_max_command_geometry_triangles` | `err:geometry.limit_exceeded` | `REQ-GEO-080`, `REQ-GEO-081` |
| 13 | `geo.commit_error(geo.extruded(geo.mesh_of(State, Document, Node), Triangles, Distance)) == err:geometry.inconsistent_winding` | `err:geometry.inconsistent_winding` | `REQ-GEO-081`, `REQ-GEO-083` |
| 14 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.extruded(geo.mesh_of(State, Document, Node), Triangles, Distance)), VertexMap(geo.extrude_map(geo.mesh_of(State, Document, Node), Triangles)), [])` | `REQ-GEO-083`, `REQ-GEO-082` |

```noema geo.extrude_triangles
def geo.extruded :: mesh3 -> array(u32) -> f64 -> mesh3.
def geo.extrude_normal_degenerate :: mesh3 -> array(u32) -> bool.
def geo.extrude_duplicates :: mesh3 -> array(u32) -> f64 -> array(vec3).
def geo.extrude_map :: mesh3 -> array(u32) -> vertex_map.
```

`geo.extruded` is REQ-GEO-083 steps 1 to 5; `geo.extrude_normal_degenerate` is its step 1 test against `GEO_EPS_DIR`. The two `parameter_out_of_range` rows and `non_finite_value` are disjoint by their guards, so row 8 may precede row 9 without changing any outcome.

Algorithm: REQ-GEO-083 steps 1 to 6 in order, then commit validation (REQ-GEO-081).

### cmd:geometry.subdivide — Subdivide the mesh

- **Satisfies:** REQ-GEO-050, REQ-GEO-051, REQ-GEO-052, REQ-GEO-053, REQ-GEO-054, REQ-GEO-082
- **Gating:** REQ-GEO-050, REQ-GEO-051, REQ-GEO-052, REQ-GEO-053, REQ-GEO-054, REQ-GEO-082, REQ-GEO-080, REQ-GEO-081, REQ-GEO-085, REQ-ARCH-168
- **Effects:** none
- **Limits:** limit.geo_max_subdivide_levels, limit.geo_max_command_geometry_triangles
- **Generator:** gen.GeometrySubdivide
- **Payload:** `{ document: Id<Document>, node: Id<Node>, levels: u8, mode: SubdivideMode }`.
- **Result:** `Vec<VertexMap>`, one map per level (subdivision.md, *Algorithm: Loop subdivision* step 6, ADR-0314).
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.parameter_out_of_range`
  (levels outside `[1, MAX_SUBDIVIDE_LEVELS]`), `err:geometry.limit_exceeded` (predicted triangles above
  `MAX_COMMAND_GEOMETRY_TRIANGLES`, computed before any write), `err:geometry.pinched_vertex`.
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the mesh panel's subdivide action issues it); MCP `geometry_subdivide`; CLI `eidovra geometry subdivide`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `Levels < 1 or Levels > limit.geo_max_subdivide_levels` | `err:geometry.parameter_out_of_range` | `REQ-GEO-054` |
| 5 | `geo.subdivided_triangle_count(geo.mesh_of(State, Document, Node), Levels) > limit.geo_max_command_geometry_triangles` | `err:geometry.limit_exceeded` | `REQ-GEO-054`, `AC-GEO-050.1` |
| 6 | `subdivision.pinched(geo.mesh_of(State, Document, Node), Mode)` | `err:geometry.pinched_vertex` | `REQ-GEO-054` |
| 7 | `true` | `ok(geo.set_mesh(State, Document, Node, subdivision.mesh(geo.mesh_of(State, Document, Node), Levels, Mode)), VertexMaps(subdivision.level_maps(geo.mesh_of(State, Document, Node), Levels, Mode)), [])` | `REQ-GEO-050`, `REQ-GEO-082` |

```noema geo.subdivide
def geo.subdivided_triangle_count :: mesh3 -> u8 -> u64.
geo.subdivided_triangle_count(Mesh, Levels) := geo.triangle_count(Mesh) << (2 * Levels).
```

The prediction is `T_L = 4^L * T` (AC-GEO-050.1, block `subdivision.counts` of `subdivision.md`), exact for both modes; it is computed before any write.

```noema gen.GeometrySubdivide
def gen.GeometrySubdivide :: u64 -> u64 -> subdivide_args.
gen.GeometrySubdivide(Seed, Case) := SubdivideArgs(rand.range(seed.derive(Seed, "levels"), Case, 1, limit.geo_max_subdivide_levels), rand.pick(seed.derive(Seed, "mode"), Case, [Loop(), Midpoint()])).
```

The generator draws the `levels` and `mode` of the payload (AC-GEO-050.1: levels 1 to 4, both modes); the mesh of a case is `gen.Mesh3(Seed, Case)` of section 1 (Seeded meshes).

Example limit: one Loop level multiplies the triangle count by 4, so a mesh of at most 65 536 triangles subdivided by one level has
at most `262 144` triangles and takes the command path; larger inputs, or more levels, are refused with `limit_exceeded` and run as
`GeometryJob::Command` (§5).

### cmd:geometry.assign_parts — Assign part identities

- **Satisfies:** REQ-GEO-036, REQ-GEO-081, REQ-GEO-080
- **Gating:** REQ-GEO-036, REQ-GEO-081, REQ-GEO-080, REQ-GEO-071
- **Effects:** none
- **Limits:** limit.geo_max_payload_list_entries, limit.geo_max_parts_per_mesh
- **Payload:** `{ document: Id<Document>, node: Id<Node>, selector: PartSelector }`.
- **Result:** `()`. Triangles take the parts of the selector; the surface list follows REQ-GEO-081.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.selection_empty`
  (empty triangle list), `err:geometry.index_out_of_range`, `err:geometry.duplicate_index`, `err:geometry.plane_invalid`,
  `err:geometry.limit_exceeded` (more than `MAX_PARTS_PER_MESH` distinct parts).
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the part tool issues it); MCP `geometry_assign_parts`; CLI `eidovra geometry assign-parts`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `geo.selector_triangles_empty(Selector)` | `err:geometry.selection_empty` | `REQ-GEO-036` |
| 5 | `geo.selector_list_length(Selector) > limit.geo_max_payload_list_entries` | `err:geometry.limit_exceeded` | `REQ-GEO-036` |
| 6 | `geo.selector_index_beyond(geo.mesh_of(State, Document, Node), Selector)` | `err:geometry.index_out_of_range` | `REQ-GEO-036` |
| 7 | `geo.selector_has_repeat(Selector)` | `err:geometry.duplicate_index` | `REQ-GEO-036` |
| 8 | `geo.selector_plane_invalid(Selector)` | `err:geometry.plane_invalid` | `REQ-GEO-036` |
| 9 | `geo.distinct_parts(geo.assigned(geo.mesh_of(State, Document, Node), Selector)) > limit.geo_max_parts_per_mesh` | `err:geometry.limit_exceeded` | `REQ-GEO-036`, `REQ-GEO-081` |
| 10 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.assigned(geo.mesh_of(State, Document, Node), Selector)), None(), [])` | `REQ-GEO-036`, `AC-GEO-081.1` |

```noema geo.assign_parts
def geo.assigned :: mesh3 -> part_selector -> mesh3.
def geo.distinct_parts :: mesh3 -> u64.
```

### cmd:geometry.set_corner_uv — Set surface-space coordinates of triangle corners

- **Satisfies:** REQ-GEO-031, REQ-GEO-080
- **Gating:** REQ-GEO-031, REQ-GEO-080
- **Effects:** none
- **Limits:** limit.geo_max_payload_list_entries
- **Payload:** `{ document: Id<Document>, node: Id<Node>, corners: [CornerUv] }`, length 1 to `MAX_PAYLOAD_LIST_ENTRIES`.
- **Result:** `()`.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.selection_empty`,
  `err:geometry.index_out_of_range` (triangle or corner), `err:geometry.duplicate_index` (a repeated `(triangle, corner)` pair),
  `err:geometry.uv_out_of_range`. Also: `err:geometry.limit_exceeded` (a payload list longer than `MAX_PAYLOAD_LIST_ENTRIES`, §1).
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the UV tool issues it); MCP `geometry_set_corner_uv`; CLI `eidovra geometry set-corner-uv`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `array.len(Corners) == 0` | `err:geometry.selection_empty` | `REQ-GEO-031` |
| 5 | `array.len(Corners) > limit.geo_max_payload_list_entries` | `err:geometry.limit_exceeded` | `REQ-GEO-031` |
| 6 | `geo.corner_uv_index_beyond(geo.mesh_of(State, Document, Node), Corners)` | `err:geometry.index_out_of_range` | `REQ-GEO-031` |
| 7 | `geo.corner_pair_repeats(Corners)` | `err:geometry.duplicate_index` | `REQ-GEO-031` |
| 8 | `\+ geo.corner_uvs_in_unit(Corners)` | `err:geometry.uv_out_of_range` | `REQ-GEO-031`, `AC-GEO-031.1` |
| 9 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.with_corner_uvs(geo.mesh_of(State, Document, Node), Corners)), None(), [])` | `REQ-GEO-031`, `REQ-GEO-080` |

```noema geo.set_corner_uv
def geo.with_corner_uvs :: mesh3 -> array(corner_uv) -> mesh3.
```

### cmd:geometry.set_surface — Set the surface parameters of a part

- **Satisfies:** REQ-GEO-070, REQ-GEO-071, REQ-GEO-080
- **Gating:** REQ-GEO-070, REQ-GEO-071, REQ-GEO-080
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, node: Id<Node>, surface: SurfaceParam }`. The part must be used by the mesh.
- **Result:** `()`. The entry of `surface.part` is replaced by `surface`.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind`, `err:geometry.surface_invalid`
  (extent not finite or not positive; the part is not used by the mesh; or `surface.kind` differs from the stored `kind`, since the
  kind is authored and changed only by tessellation, ADR-0316).
- **Undo:** one revision.
- **Surfaces:** UI: none in this area (the surface inspector issues it); MCP `geometry_set_surface`; CLI `eidovra geometry set-surface`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== mesh` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `\+ geo.extent_valid(Surface) or \+ geo.part_used(geo.mesh_of(State, Document, Node), geo.surface_part(Surface)) or geo.surface_kind(Surface) \== geo.stored_kind(geo.mesh_of(State, Document, Node), geo.surface_part(Surface))` | `err:geometry.surface_invalid` | `REQ-GEO-070`, `REQ-GEO-071` |
| 5 | `true` | `ok(geo.set_mesh(State, Document, Node, geo.with_surface(geo.mesh_of(State, Document, Node), Surface)), None(), [])` | `REQ-GEO-070`, `REQ-GEO-071` |

```noema geo.set_surface
def geo.with_surface :: mesh3 -> surface_param -> mesh3.
```

The three conditions of row 4 are the three cases that the `Errors` field lists for `err:geometry.surface_invalid`.

### cmd:geometry.submit_job — Run a large edit as a job

- **Satisfies:** REQ-GEO-085, REQ-GEO-080
- **Gating:** REQ-GEO-085, REQ-GEO-080, REQ-GEO-014, REQ-GEO-048
- **Effects:** eff:Job - the submission emits the job request and no `eff:Store`; the job's commit records the revision (REQ-GEO-085)
- **Limits:** none
- **Payload:** `{ document: Id<Document>, node: Id<Node>, command: GeometryCommand }`. `command` is any `geometry.*` command other than `submit_job` and
  `shape_set`; `bake_shape` and `triangulate` are allowed, which makes them the job forms of their over-limit results.
- **Result:** `Effect::Job(JobRequest)` whose kind is the unit variant `JobKind::Geometry` (ARCH; ADR-0142), with the canonical encoding
  of `GeometryJob::Command { document, node, command, base_revision }` (§5) as its input; when `command` is `triangulate`, the input is
  `GeometryJob::Triangulate { document, node, polygon, base_revision }` instead. The submission's receipt is `GeometryReceipt::None`.
  `base_revision` is `BaseRevision { document, branch, revision }` (ADR-0139): the actor's active branch for the document at
  submission (rulings-r1 R4.2) and that branch's head revision at submission. The `command` must name the same `document` and `node` as the submission; otherwise `err:node.not_found`. The state
  is unchanged by the submission.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.parameter_out_of_range` (`command` is `submit_job` or `shape_set`), `err:geometry.wrong_geometry_kind`. The validation of `command` runs in the
  job and its errors are returned by the job's result (§5), not by the submission.
- **Undo:** none (the submission changes no state; the committed result is one revision).
- **Surfaces:** UI: the viewport's "run large edit" action issues it; MCP `geometry_submit_job`; CLI `eidovra geometry submit-job`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node) or geo.command_target(Command) \== geo.target(Document, Node)` | `err:node.not_found` | `REQ-GEO-080`, `REQ-GEO-085` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.command_is_job_or_shape_set(Command)` | `err:geometry.parameter_out_of_range` | `REQ-GEO-085` |
| 4 | `\+ geo.kind_admits(geo.kind_name(State, Document, Node), Command)` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080`, `REQ-GEO-085` |
| 5 | `true` | `ok(State, None(), [Job(geo.job_request(State, Document, Node, Command))])` | `REQ-GEO-085` |

```noema geo.submit_job
def geo.command_is_job_or_shape_set :: geometry_command -> bool.
def geo.job_request :: app_state -> id(document) -> id(node) -> geometry_command -> job_request.
def geo.kind_admits :: geometry_kind_name -> geometry_command -> bool.
```

`geo.job_request` is the `JobRequest` of kind `JobKind::Geometry` with the canonical encoding of `GeometryJob::Command` (or `GeometryJob::Triangulate` for `triangulate`) and the `base_revision` of the submission. `geo.kind_admits` holds for a mesh with every wrapped command except `bake_shape`, `triangulate`, `shape_set` and `submit_job`, for a shape with `bake_shape`, and for a polygon with `triangulate`. A wrapped `submit_job` or `shape_set` is refused by row 3 with `err:geometry.parameter_out_of_range`, before the kind test, so `geo.kind_admits` need not admit them.

### cmd:geometry.triangulate — Triangulate a planar polygon node

- **Satisfies:** REQ-GEO-014, REQ-GEO-015, REQ-GEO-080
- **Gating:** REQ-GEO-014, REQ-GEO-015, REQ-GEO-080
- **Effects:** none
- **Limits:** limit.geo_triangulation_command_max
- **Payload:** `{ document: Id<Document>, node: Id<Node> }`. The node must hold `Planar(Polygon)`.
- **Result:** `()`. The node's `Geometry` becomes `Planar(Mesh2)` with the triangulation of its polygon (planar.md REQ-GEO-014); the
  polygon is discarded from the component, as `bake_shape` discards a shape.
- **Errors:** `err:node.not_found`, `err:geometry.no_geometry`, `err:geometry.wrong_geometry_kind` (`kind_found` = the kind name),
  `err:geometry.polygon_invalid`, `err:geometry.polygon_self_intersection`, `err:geometry.hole_not_contained` (planar.md REQ-GEO-011),
  `err:geometry.limit_exceeded` (limit `TRIANGULATION_COMMAND_MAX`, for a polygon above it; the same triangulation runs as
  `geometry.submit_job` wrapping this command), `err:geometry.triangulation_failed` (an internal defect, REQ-GEO-015).
- **Undo:** one revision; undo restores the previous `Geometry` value.
- **Surfaces:** UI: none in this area (the polygon tool's "triangulate" action issues it); MCP `geometry_triangulate`; CLI `eidovra geometry triangulate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ geo.node_exists(State, Document, Node)` | `err:node.not_found` | `REQ-GEO-080` |
| 2 | `\+ geo.has_geometry(State, Document, Node)` | `err:geometry.no_geometry` | `REQ-GEO-080` |
| 3 | `geo.kind_name(State, Document, Node) \== polygon` | `err:geometry.wrong_geometry_kind` | `REQ-GEO-080` |
| 4 | `planar.polygon_error(geo.polygon_of(State, Document, Node)) == err:geometry.polygon_invalid` | `err:geometry.polygon_invalid` | `REQ-GEO-011`, `REQ-GEO-014` |
| 5 | `planar.polygon_error(geo.polygon_of(State, Document, Node)) == err:geometry.polygon_self_intersection` | `err:geometry.polygon_self_intersection` | `REQ-GEO-011`, `REQ-GEO-014` |
| 6 | `planar.polygon_error(geo.polygon_of(State, Document, Node)) == err:geometry.hole_not_contained` | `err:geometry.hole_not_contained` | `REQ-GEO-011`, `REQ-GEO-014` |
| 7 | `planar.vertex_total(geo.polygon_of(State, Document, Node)) > limit.geo_triangulation_command_max` | `err:geometry.limit_exceeded` | `REQ-GEO-014` |
| 8 | `planar.triangulation_failed(geo.polygon_of(State, Document, Node))` | `err:geometry.triangulation_failed` | `REQ-GEO-015` |
| 9 | `true` | `ok(geo.set_geometry(State, Document, Node, geo.planar_mesh2(planar.triangulate(geo.polygon_of(State, Document, Node)))), None(), [])` | `REQ-GEO-014`, `REQ-GEO-015` |

```noema geo.triangulate
def geo.polygon_of :: app_state -> id(document) -> id(node) -> polygon.
def planar.polygon_error :: polygon -> error_or_none.
def planar.vertex_total :: polygon -> u64.
def geo.planar_mesh2 :: mesh2 -> geometry.
```

Algorithm: validate the polygon (planar.md REQ-GEO-011) and check its vertex count against `TRIANGULATION_COMMAND_MAX` before any
triangulation; then run triangulate (planar.md) and store the `Mesh2` as the node's `Planar` value.

## 4. Queries

The read-only geometry queries are defined in `queries.md`.

## 5. Job forms

The command path refuses results above `MAX_COMMAND_GEOMETRY_TRIANGLES`, triangulations above `TRIANGULATION_COMMAND_MAX`, and
Loop levels whose prediction exceeds the limit. Those edits run as jobs of `JobKind::Geometry` (ARCH job model, contracts §14).
`SubdivideMode` is defined in `subdivision.md`.

### type:GeometryJob

- **Owner:** GEO

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum GeometryJob {
    /// A geometry command with the revision it was computed against. The job runs the command's pure algorithm on a copy of
    /// the node's `Geometry` and returns its result (the new `Geometry` and its vertex maps, or the command's error).
    Command { document: Id<Document>, node: Id<Node>, command: GeometryCommand, base_revision: BaseRevision },
    /// Triangulation of the `Planar(Polygon)` of a node with more than `TRIANGULATION_COMMAND_MAX` vertices, up to
    /// `MAX_TRIANGULATION_VERTICES` (planar.md REQ-GEO-014), submitted as `geometry.submit_job` wrapping `geometry.triangulate`.
    /// The polygon is carried by value; the result is the `Mesh2` of that command.
    Triangulate { document: Id<Document>, node: Id<Node>, polygon: Polygon, base_revision: BaseRevision },
    /// Validation of a mesh for a large report (queries.md `check_mesh`), up to `MAX_MESH_TRIANGLES`.
    CheckMesh { document: Id<Document>, node: Id<Node> },
    /// Bounding volume hierarchy of a mesh above `QUERY_BRUTE_FORCE_MAX_TRIANGLES` (spatial.md), up to `MAX_BVH_TRIANGLES`. The result
    /// is stored in `DerivedStore` under the mesh's `ContentHash`.
    BuildBvh { document: Id<Document>, node: Id<Node> },
}
```

- **Counted work.** The triangle visitor of the `CheckMesh` pass is defined here. It is a counter of triangle visits, incremented once
  per triangle index in the triangle pass of REQ-GEO-087:

```rust
/// The counter of the CheckMesh triangle pass (REQ-GEO-087). Owned by GEO; read by the job steps and by the perf harness.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct TriangleVisitor {
    pub visits: u64,
}

impl TriangleVisitor {
    /// Records one triangle visit. Called once per triangle index, in index order.
    pub fn visit(&mut self) {
        self.visits += 1;
    }
}
```

- **Counted units.** Every form reports counted units under `JobKind::Geometry` (ADR-1082, ADR-1085). A step reports at most
  `JOB_STEP_BUDGET_UNITS` units, all of one phase, and no step crosses two phases. The units of each form are:
  - `CheckMesh`: the phases of Algorithm: validation (`mesh3.md`, *Counted units*; REQ-GEO-087);
  - `Command`: one triangle of the result `Mesh3` written, so a job reports one unit per result triangle. Results above
    `MAX_COMMAND_GEOMETRY_TRIANGLES` take this path (§3, `cmd:geometry.subdivide`);
  - `Triangulate`: one `orient` call, one edge-crossing test of step 3a, or one closed-triangle containment test of steps 3c and 4
    (`planar.md`, *Counted units*);
  - `BuildBvh`: one triangle of a node's range for each pass 2a, 2c, 2e or 2f of Algorithm: BVH construction that runs on the node
    (`spatial.md`, *Counted units*).
- **Result delivery.** The job returns its result through `EffectResult` (ARCH). The commit rule is ADR-0139 and is the same for
  `Command` and `Triangulate`: the result commits, as one transaction with one revision, only when the head of
  `base_revision.branch` in the document is `base_revision.revision`. It is a document-branch rule, not a per-node rule, so an
  edit to another node of the same document after submission also discards the result, because revisions belong to a document
  branch (contracts §15), not to a node. Otherwise the job ends `Failed` with
  `err:job.base_revision_stale` and commits nothing. A `Triangulate` job commits the node's `Planar(Mesh2)` under the same rule. A
  failed job commits nothing and returns the command's error code with its path.
- **Cancellation.** Cancelling a job before its commit changes no state. A cancelled job returns no result. A job never commits a
  partial result.
- **Size.** Each job form refuses inputs above the limits of its own algorithm before doing work (the limits of `tolerances.md` §2).
  A `Command` job is admitted when its input and its predicted result are within `MAX_MESH_TRIANGLES` and `MAX_MESH_VERTICES`
  (the limits that `subdivision.md` applies to predicted sizes). The `WL-GEO-SUB` subdivision is admitted under them (AC-GEO-085.2).
  A `bake_shape` job is admitted under the same rule, so an over-limit tube or lathe whose predicted result is at most
  `MAX_MESH_TRIANGLES` (for example a tube of 279 800 triangles, which exceeds `MAX_COMMAND_GEOMETRY_TRIANGLES`) runs as a job. A `Triangulate` job is
  admitted for `TRIANGULATION_COMMAND_MAX < N ≤ MAX_TRIANGULATION_VERTICES`.
- **Determinism.** A job runs the same pure function as its command or query, so its result is bit-identical to the command result for
  inputs under the command limits (AC-GEO-085.1).

## Invariants

### INV-GEO-080 — Geometry commands never leave an invalid mesh

- **Statement:** After any successful `geometry.*` command or committed job, the node's `Mesh` satisfies REQ-GEO-081 and its vertex maps
  satisfy REQ-GEO-038.
- **Verification:** property

```formal
statement := all(R, geo.successful_command_or_committed_job,
        holds(geo.valid_as(geo.result_mesh(R), geo.mesh_class(geo.result_mesh(R))))
        & holds(geo.surface_part_ids(geo.result_mesh(R)) == geo.distinct_part_ids_ascending(geo.result_mesh(R)))
        & holds(geo.vertex_maps_valid(geo.result_maps(R)))).
evidence := universal.
```

## Error behaviour

Each command lists its codes above. The error path points at the offending payload field (`moves[i]`, `triangles[i]`, `corners[i]`,
`new_vertices[i]`) or at the mesh index in `CommandError.path`, as `PathSegment::Index`.

## Edge cases

- A `vertex_move` that moves a vertex onto another vertex of the same triangle: the triangle becomes degenerate and is rejected.
- `remove_triangles` with every triangle: the result is an empty mesh; `Surface` accepts it, `Solid` rejects it.
- `extrude_triangles` on a selection whose boundary touches itself at one vertex: the vertex is duplicated once and the walls share it.
- `set_class(Solid)` on a mesh with a pinched vertex: rejected with `pinched_vertex`, never repaired.

## Resource constraints

- Command payloads: at most `MAX_PAYLOAD_LIST_ENTRIES` entries per list. The canonical encoding of a payload is at most 4 MiB (contracts, `txn.apply`).
- Command results are bounded by `MAX_COMMAND_GEOMETRY_TRIANGLES = 262 144` triangles; larger results are jobs (§5).

## Platform considerations

Arithmetic only; identical on all targets.

## Security considerations

Payload indices are checked before they are used (REQ-GEO-031). Payloads come from the UI, MCP and CLI, and every field is validated
by the command before state changes.

## Interaction behaviour

The commands are issued by the frontend tools and by MCP and CLI. Their UI bindings are owned by UI; this file names MCP and CLI forms.

## Testing requirements

Tests TEST-GEO-080 to TEST-GEO-085 are specified in `tests.md`.

## Explicit non-responsibilities

- Boolean operations, mesh repair by merging vertices, filling holes, fixing windings, and automatic UV unwrapping are not commands
  (ADR-0305, ADR-0313). `set_class` declares a class; it does not repair the mesh.
- Skin, socket and collider edits are other owners' commands; topology edits here return the `VertexMap`s for them.

## Decisions

REQ-GEO-084 and `cmd:geometry.set_class` (ADR-0313); the duplicate-index refusal policy and `err:geometry.duplicate_index` (ADR-0318);
the job forms of §5 and `cmd:geometry.submit_job` (ADR-0317 for the query path, ADR-0310 for triangulation); the job commit rule
of §5 is ADR-0139 (document branch head, `err:job.base_revision_stale`); `cmd:geometry.triangulate` gives the planar triangulation
a route (DEF-GEO-R11-181); `bake_shape` may be wrapped by `submit_job` (DEF-GEO-R11-182).
