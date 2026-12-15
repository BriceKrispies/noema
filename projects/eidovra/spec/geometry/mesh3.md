# Volumetric geometry: Mesh3

`Mesh3` is the authoritative volumetric triangle form of an asset geometry: an indexed triangle mesh in
node object space, with per-triangle part identities and per-corner surface-space UVs. Shapes
(`shapes.md`, `tube.md`) are tessellated into `Mesh3` when a consumer needs triangles; manual edits
(`commands.md`) operate on `Mesh3` directly. Skin influences are not part of `Mesh3`: RIG's `SkinWeights`
component is indexed by the same vertex indices (ADR-0308).

## Storage model

Vertices are shared across triangles. Surface-space UVs are stored per triangle corner, not per vertex, so
a vertex can carry different UV values in different triangles. A vertex on a periodic seam is welded once
(one position), and the corner UV carries the unwrapped coordinate (ADR-0303).

Normals are not stored. They are derived by `Mesh3::vertex_normals` (Algorithm: vertex normals) and are never
part of the canonical encoding, because a stored normal would be a second copy of data the positions already
define (contracts §3.1).

## Definitions

### type:PartId

- **Owner:** GEO

Identity of a part of an asset, used to route a triangle to a render layer, a material and a segmentation role.
Part ids are assigned by the author or by a generator; they are stable across regeneration only through derived
ids (DATA).

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct PartId(pub u16);

pub const MAX_PARTS_PER_MESH: usize = 4_096;
```

`Hash` is used only for set membership; it never influences an observable order (contracts §2.7).

### type:MeshClass

- **Owner:** GEO

Declared topological class of a mesh. It selects the validation rules of REQ-GEO-032.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MeshClass {
    /// Orientable 2-manifold with boundary allowed. Used for open shells and cards.
    Surface,
    /// Closed, orientable 2-manifold with positive enclosed volume. Used for volumetric solids.
    Solid,
}
```

### type:Mesh3

- **Owner:** GEO

Indexed triangle mesh in object space.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Mesh3 {
    pub class: MeshClass,
    pub positions: Vec<Vec3>,              // len V, finite, |coord| <= GEO_COORD_LIMIT
    pub triangles: Vec<[u32; 3]>,          // len T, index < V, counter-clockwise seen from outside
    pub parts: Vec<PartId>,                // len T
    pub corner_uv: Option<Vec<[Vec2; 3]>>, // len T when present; surface-space (u, v) per corner, in [0, 1]
}

pub const MAX_MESH_VERTICES: usize = 1_048_576;
pub const MAX_MESH_TRIANGLES: usize = 2_097_152;
```

Orientation: a triangle `(a, b, c)` is counter-clockwise seen from outside when `(b − a) × (c − a)` points away
from the enclosed volume (outward normal). For a `Surface`, the winding defines the front side: the normal
`(b − a) × (c − a)` of each triangle points to the front, and REQ-GEO-032 requires adjacent triangles to agree on it.

### type:Plane3

- **Owner:** GEO

Plane `{ x : n · x = offset }` with a unit normal, in the owning space's metres.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Plane3 {
    pub normal: Vec3,   // |normal| = 1 within GEO_EPS_UNIT
    pub offset: f64,    // metres; |offset| <= GEO_COORD_LIMIT
}
```

Signed distance of a point `p` from the plane: `n · p − offset`.

### type:VertexMap

- **Owner:** GEO

Describes how the vertices of a mesh after one topology-changing level (subdivision level, triangle addition or
removal, extrusion) derive from the vertices before it. Every single-level operation in `geometry` that changes the
vertex count returns one. A multi-level subdivision returns one `VertexMap` per level (subdivision.md, ADR-0314).
RIG and EDIT consume the maps to carry per-vertex data (skin influences, override anchors) to the new vertices
(ADR-0308).

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct VertexMap {
    pub old_count: u32,
    pub new_count: u32,
    /// Indexed by new vertex index. Each entry lists 0 to 2 parents as `(old index, weight)` sorted by
    /// ascending old index with no duplicates. Weights are finite, in [0, 1], and sum to 1. An empty entry marks a
    /// fresh vertex with no inherited data; its owner supplies the values (ADR-0308).
    pub origin: Vec<Vec<(u32, f64)>>,
    /// Old vertex indices that no longer exist, sorted ascending, without duplicates.
    pub removed: Vec<u32>,
}
```

Operations that keep an original vertex in place give it `origin = [(old, 1.0)]`. A new edge vertex produced by
splitting an edge `{a, b}` has `origin = [(min(a,b), ½), (max(a,b), ½)]`, unless its operation states other weights
(extrusion duplicates have `[(old, 1.0)]`). Because a single level has at most two parents per vertex, the bound is
`0` to `2` parents for a single level. A multi-level operation returns one such map per level (ADR-0314); the composed parent
count of a vertex after `L` levels can reach `2^L` and is never stored, so no map exceeds the single-level bound.

### type:MeshIssue

- **Owner:** GEO

One violation found by validation. `code` is a `GeometryCode` (errors.md); `index` is the first offending vertex,
triangle, corner or edge index, as stated by that code's row in errors.md.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct MeshIssue {
    pub code: GeometryCode,
    pub index: u32,
}
```

### type:MeshReport

- **Owner:** GEO

Result of `qry:geometry.check_mesh` (queries.md). Issues are sorted by `(code, index)` so the report is deterministic.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct MeshReport {
    pub class_checked: MeshClass,
    pub issues: Vec<MeshIssue>,        // empty when valid
    pub vertex_count: u32,
    pub triangle_count: u32,
    pub boundary_edge_count: u32,      // edges with exactly one incident triangle
    pub signed_volume: f64,            // m^3; positive for a correctly oriented Solid
    pub surface_area: f64,             // m^2
    pub coincident_vertex_pairs: u32,  // warning only; see REQ-GEO-033
}
```

## Requirements

### REQ-GEO-030 — Mesh3 representation and attribute lengths

- **Statement:** A `Mesh3` stores exactly the fields of `type:Mesh3`. `parts.len() == triangles.len()`;
  `corner_uv`, when present, has length `T`. Counts do not exceed `MAX_MESH_VERTICES`, `MAX_MESH_TRIANGLES`
  or `MAX_PARTS_PER_MESH` distinct part ids. A payload position with a non-finite component, or outside `GEO_COORD_LIMIT`,
  is refused at construction (AC-GEO-030.3).
- **Priority:** must

#### AC-GEO-030.1 — Attribute length mismatch is rejected

- **Criterion:** For each attribute (`parts`, `corner_uv`) a mesh whose length differs by one from the required length
  is rejected with `err:geometry.attribute_length_mismatch` and no other error. Verified on the corpus of AC-GEO-016.1
  extended with the two attribute cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(A, geo.mesh_attribute, all(D, geo.length_offset,
        holds(geo.mesh_error_codes(geo.mesh_with_attribute_length_off_by_one(A, D)) == ["geometry.attribute_length_mismatch"]))).
evidence := exhaustive.
```

#### AC-GEO-030.2 — Count limits are inclusive

- **Criterion:** A mesh with exactly `MAX_MESH_VERTICES` vertices and `MAX_MESH_TRIANGLES` triangles is accepted; one more
  vertex or triangle returns `err:geometry.limit_exceeded`. A mesh with `MAX_PARTS_PER_MESH + 1` distinct part ids returns
  `err:geometry.limit_exceeded`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.mesh_result(geo.mesh_with_counts(limit.geo_max_mesh_vertices, limit.geo_max_mesh_triangles)) == Ok())
    & holds(geo.mesh_result(geo.mesh_with_counts(limit.geo_max_mesh_vertices + 1, limit.geo_max_mesh_triangles)) == Err("geometry.limit_exceeded"))
    & holds(geo.mesh_result(geo.mesh_with_counts(limit.geo_max_mesh_vertices, limit.geo_max_mesh_triangles + 1)) == Err("geometry.limit_exceeded"))
    & holds(geo.mesh_result(geo.mesh_with_distinct_part_count(limit.geo_max_parts_per_mesh + 1)) == Err("geometry.limit_exceeded")).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-GEO-030.3 — Payload positions are finite at construction

- **Criterion:** A payload mesh whose positions contain a NaN component at index 5, and no other fault, returns
  `err:geometry.non_finite_value` with path index 5 and no other error. The same payload with `+∞` at index 5 gives the same
  result. A payload with `positions[5] = (1e7, 0, 0)` and no non-finite component returns `err:geometry.parameter_out_of_range`
  with index 5, which is the coordinate-limit rule of REQ-GEO-035 applied at construction (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.payload_error_codes(geo.payload_mesh_with_position_5(v3.make(geo.nan(), 0.0, 0.0))) == ["geometry.non_finite_value"]
                and geo.payload_error_index(geo.payload_mesh_with_position_5(v3.make(geo.nan(), 0.0, 0.0))) == 5)
    & holds(geo.payload_error_codes(geo.payload_mesh_with_position_5(v3.make(geo.inf(), 0.0, 0.0))) == ["geometry.non_finite_value"]
            and geo.payload_error_index(geo.payload_mesh_with_position_5(v3.make(geo.inf(), 0.0, 0.0))) == 5)
    & holds(geo.payload_error_codes(geo.payload_mesh_with_position_5(v3.make(1.0e7, 0.0, 0.0))) == ["geometry.parameter_out_of_range"]
            and geo.payload_error_index(geo.payload_mesh_with_position_5(v3.make(1.0e7, 0.0, 0.0))) == 5).
evidence := [concrete, concrete, concrete].
```

### REQ-GEO-031 — Index, winding and degeneracy rules

- **Statement:** For every triangle, in the check order of Algorithm: validation, step V2 to V5: all three indices are
  `< V`; the three indices are distinct; the triangle's area `|(b−a) × (c−a)| / 2` is greater than `GEO_EPS_AREA`; and no
  other triangle has the same vertex set. A corner UV outside `[0, 1]` or non-finite is `err:geometry.uv_out_of_range`.
  Duplicate or degenerate triangles are errors for both classes. A repeated index in a payload list is
  `err:geometry.duplicate_index` (commands.md).
- **Priority:** must

#### AC-GEO-031.1 — Triangle rules are exact

- **Criterion:** A corpus of 1 000 seeded triangles near the thresholds (areas `0`, `1e-19`, `1e-18`, `2e-18`; repeated
  indices; out-of-range index) produces the stated result. The duplicate rule is checked with 100 meshes containing one
  duplicate each, detected as `err:geometry.duplicate_triangle`. Corner UVs `−1e-12`, `0`, `1`, `1 + 1e-12` are classified
  exactly: only the first and last are `err:geometry.uv_out_of_range`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, geo.threshold_triangle_case,
        holds(geo.has_code(geo.triangle_error_codes(T), "geometry.index_out_of_range") == geo.index_beyond_vertex_count(T))
        & holds(geo.has_code(geo.triangle_error_codes(T), "geometry.degenerate_triangle") == (geo.repeated_index(T) or geo.triangle_area(T) =< limit.geo_eps_area)))
    & all(M, geo.mesh_with_one_duplicate_triangle,
        holds(geo.has_code(geo.mesh_error_codes(M), "geometry.duplicate_triangle")))
    & all(P, geo.corner_uv_probe,
        holds(geo.has_code(geo.uv_error_codes(P), "geometry.uv_out_of_range") == (geo.probe_value(P) < 0.0 or geo.probe_value(P) > 1.0))).
evidence := [sampled(gen.ThresholdTriangleCase, 1000), sampled(gen.MeshWithOneDuplicateTriangle, 100), exhaustive].
```

### REQ-GEO-032 — Manifold and orientation rules by class

- **Statement:** Let each undirected edge `{a, b}` count the triangles that contain it. A mesh is valid under `Surface`
  when: every edge count is 1 or 2; an edge with count 2 is traversed in opposite directions by its two triangles
  (consistent winding); every vertex is referenced by at least one triangle; and every vertex's incident triangles form
  one connected fan, which is a single open chain or a single cycle. A mesh is valid under `Solid` when it is valid under
  `Surface` and additionally every edge count is exactly 2, every vertex fan is a closed cycle, and the signed volume
  `vol = Σ_t d_a · (d_b × d_c) / 6` over all triangles (a `fixed_tree_reduce` in triangle index order, vectors-transform.md) is positive, where `d_k = p_k − p_0` (translation-relative, ADR-0312).
  An empty mesh (`V = 0`, `T = 0`) is valid under `Surface`.
- **Priority:** must

Violations map to: edge count > 2 → `err:geometry.non_manifold_edge`; inconsistent traversal →
`err:geometry.inconsistent_winding`; fan split into several components → `err:geometry.pinched_vertex`; edge count 1
under `Solid` → `err:geometry.open_boundary`; `vol ≤ 0` under `Solid` → `err:geometry.inconsistent_winding`; a vertex in no
triangle → `err:geometry.vertex_unreferenced`.

#### AC-GEO-032.1 — Each rule has a fixture

- **Criterion:** One fixture per violation in the mapping above yields exactly that code as its first and only issue. A
  closed tetrahedron, octahedron and a torus with 16 × 12 segments are valid `Solid` meshes; an open cube with one face
  removed is valid `Surface` and invalid `Solid` (`open_boundary`, count of 4 boundary edges).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, geo.violation_fixture, holds(geo.report_issue_codes(geo.fixture_mesh(V), geo.fixture_class(V)) == [geo.mapped_code(V)]))
    & holds(geo.valid_as(geo.closed_tetrahedron(), Solid()) and geo.valid_as(geo.closed_octahedron(), Solid()) and geo.valid_as(geo.torus(16, 12), Solid()))
    & holds(geo.valid_as(geo.open_cube_one_face_removed(), Surface())
            and geo.report_issue_codes(geo.open_cube_one_face_removed(), Solid()) == ["geometry.open_boundary"]
            and geo.boundary_edge_count(geo.open_cube_one_face_removed()) == 4).
evidence := [exhaustive, concrete, concrete].
```

#### AC-GEO-032.2 — Signed volume matches the analytic value

- **Criterion:** The signed volume of the tessellated unit-radius sphere produced by `shapes.md` (REQ-GEO-042) at
  `max_chord_error = 1e-4` with `max_bands = 256` differs from `4π/3` by at most `1e-3` relative (approximate), and is
  positive.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(f64.abs(mesh3.signed_volume(geo.sphere_tessellated(1.0e-4, 256)) - 4.0 * geo.pi() / 3.0) =< 1.0e-3 * (4.0 * geo.pi() / 3.0))
    & holds(mesh3.signed_volume(geo.sphere_tessellated(1.0e-4, 256)) > 0.0).
evidence := [concrete, concrete].
```

#### AC-GEO-032.3 — Volume is translation-invariant at all offsets

- **Criterion:** A closed 1 mm cube and a closed 1 mm tetrahedron, each translated to minimum corner offsets `(0, 0, 0)`,
  `(1e3, 1e3, 1e3)` and `(999 999, 999 999, 999 999)` m, are both valid `Solid` meshes at every offset (exact), with
  both are valid at every offset (exact), and the computed signed volume of each differs from the rational signed volume
  of its stored binary64 vertices by at most `4u · T · D³ / 2` m³ (approximate, `u = 2^-53`, `T = 12`, `D = 1e-3` m, the
  extent about vertex 0). The reference is taken from the stored vertices, not from the offset-0 value, because binary64
  coordinates near `999 999 m` are rounded by up to about `1.2e-10 m`, which moves the volume by far more than that bound.
  A mesh reflected to negative orientation is rejected with `err:geometry.inconsistent_winding` at every offset (exact).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, geo.mm_solid_kind, all(O, geo.translation_offset,
        holds(geo.valid_as(geo.translated_by(geo.mm_solid(S), O), Solid()))
        & holds(f64.abs(mesh3.signed_volume(geo.translated_by(geo.mm_solid(S), O)) - geo.rational_signed_volume_of_stored_vertices(geo.translated_by(geo.mm_solid(S), O)))
                =< 4.0 * (1.0 / 9007199254740992.0) * 12.0 * (1.0e-3 * 1.0e-3 * 1.0e-3) / 2.0)
        & holds(geo.mesh_result_as(geo.negatively_oriented(geo.translated_by(geo.mm_solid(S), O)), Solid()) == Err("geometry.inconsistent_winding")))).
evidence := exhaustive.
```

### REQ-GEO-033 — Coincident vertices are reported, not repaired

- **Statement:** Two distinct vertices whose positions are within `GEO_EPS_POS` of each other are counted in
  `coincident_vertex_pairs`. This count is a warning: validation does not merge the vertices and does not fail on the
  count alone. For a `Solid`, a coincident pair across a seam produces boundary edges and therefore fails REQ-GEO-032
  through `open_boundary`.
- **Priority:** must

#### AC-GEO-033.1 — Pair counting is exact

- **Criterion:** On a grid mesh with `k` seam pairs at distance `0`, `1e-10`, `1e-9` and `2e-9`, the reported count equals
  the number of pairs with distance `≤ GEO_EPS_POS` (exact).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(G, geo.seam_grid_case,
        holds(geo.reported_coincident_pair_count(G) == geo.pair_count_within(G, limit.geo_eps_pos))).
evidence := exhaustive.
```

### REQ-GEO-034 — Vertex normals are angle-weighted and derived

- **Statement:** `Mesh3::vertex_normals()` returns one unit normal per vertex. For a vertex `v` with incident triangles
  `t_j`, the normal is `normalize( Σ_j θ_{j,v} · n_j )` where `n_j` is the unit face normal of `t_j` and `θ_{j,v}` is the
  interior angle of `t_j` at `v`. Angles are computed with `eidovra_math::trig::acos` of the clamped normalized dot
  product. A vertex whose accumulated vector has length below `GEO_EPS_DIR` returns `err:geometry.degenerate_normal`.
- **Priority:** must

#### AC-GEO-034.1 — Normals of a unit sphere are radial

- **Criterion:** For the tessellated unit sphere of REQ-GEO-042 at `max_chord_error = 1e-4`, each vertex normal equals the
  normalized position within `1e-3` radians (approximate).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(I, u32,
        holds(I < geo.vertex_count(geo.sphere_tessellated(1.0e-4, 256)))
        => holds(geo.angle_between(geo.vertex_normal(geo.sphere_tessellated(1.0e-4, 256), I), geo.normalized_position(geo.sphere_tessellated(1.0e-4, 256), I)) =< 1.0e-3)).
evidence := exhaustive.
```

#### AC-GEO-034.2 — Normals are not stored

- **Criterion:** The canonical encoding of a `Mesh3` (postcard, contracts §15) contains no normal field, and two meshes
  that differ only in their computed normals encode identically (exact).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [mesh3_pairs_that_differ_only_in_computed_normals].
forward := [postcard_encode_mesh3].
backward := [postcard_decode_mesh3].
expect := [canonical_encoding_has_no_normal_field == true, bytes_equal(encoding_of_first, encoding_of_second) == true].
```

### REQ-GEO-035 — Transforming a mesh keeps it valid

- **Statement:** `Mesh3::transformed(&Affine3)` maps every position with the affine map. A transform with
  `|det(m)| ≤ GEO_EPS_DET` returns `err:geometry.singular_transform` before any position is written. Each transformed
  position is checked before it is stored: a non-finite component returns `err:geometry.non_finite_value` (index = first
  offending vertex), and a component with `|x| > GEO_COORD_LIMIT` returns `err:geometry.parameter_out_of_range` (index =
  first offending vertex). When the determinant of the linear part is negative, the winding of every triangle is reversed
  by swapping its second and third index and the matching corner UV entries, so that triangles stay outward-facing. Parts
  are unchanged. Reflections therefore preserve `Solid` validity and a positive signed volume.
- **Priority:** must

#### AC-GEO-035.1 — Reflection preserves a positive signed volume

- **Criterion:** Reflecting the tessellated unit sphere across the plane `x = 0.25` yields a valid `Solid` with signed
  volume equal to the original within `1e-9` relative (approximate), for 200 seeded planes.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(O, f64,
        holds(geo.valid_as(geo.reflected_across_x(geo.unit_sphere_default_mesh(), O), Solid())
              and f64.abs(mesh3.signed_volume(geo.reflected_across_x(geo.unit_sphere_default_mesh(), O)) - mesh3.signed_volume(geo.unit_sphere_default_mesh()))
                  =< 1.0e-9 * f64.abs(mesh3.signed_volume(geo.unit_sphere_default_mesh())))).
evidence := sampled(gen.ReflectionPlaneOffset, 200).
```


#### AC-GEO-035.2 — Corner UV follows the swapped corners

- **Criterion:** After a reflection, for every triangle `t`, the stored corner UV of corner `k` equals the pre-reflection UV
  of the corner now at position `k` (exact, verified on 1 000 random meshes).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Case, geo.random_mesh_reflection_case,
        all(T, u32, all(K, u8,
            (holds(T < geo.triangle_count(geo.case_mesh(Case))) & holds(K < 3))
            => holds(geo.corner_uv_after(Case, T, K) == geo.corner_uv_before(Case, T, geo.source_corner(Case, T, K)))))).
evidence := sampled(gen.RandomMeshReflectionCase, 1000).
```

#### AC-GEO-035.3 — A transform that exits the coordinate limit is refused

- **Criterion:** A mesh with a vertex at `(1e2, 0, 0)` transformed by a scale of `1e5` on the x axis returns
  `err:geometry.parameter_out_of_range` with `index` = that vertex, and the mesh is unchanged (exact). A transform whose
  intermediate product overflows to infinity returns `err:geometry.non_finite_value` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.transform_result(geo.single_vertex_mesh(v3.make(1.0e2, 0.0, 0.0)), geo.scale_x(1.0e5)) == Err("geometry.parameter_out_of_range")
                and geo.error_index(geo.transform_result(geo.single_vertex_mesh(v3.make(1.0e2, 0.0, 0.0)), geo.scale_x(1.0e5))) == 0
                and geo.mesh_after_failed_transform(geo.single_vertex_mesh(v3.make(1.0e2, 0.0, 0.0)), geo.scale_x(1.0e5)) == geo.single_vertex_mesh(v3.make(1.0e2, 0.0, 0.0)))
    & holds(geo.transform_result(geo.overflowing_mesh(), geo.overflowing_transform()) == Err("geometry.non_finite_value")).
evidence := [concrete, concrete].
```

### REQ-GEO-036 — Part assignment by plane

- **Statement:** `Mesh3::assign_parts_by_plane(plane, above, below)` assigns each triangle the part `above` when the signed
  distance of its centroid from `plane` is `≥ 0`, and `below` otherwise. Ties (centroid exactly on the plane) go to `above`.
  `plane` must satisfy `type:Plane3`; otherwise `err:geometry.plane_invalid`.
- **Priority:** must

#### AC-GEO-036.1 — Assignment is exact on the centroid rule

- **Criterion:** On 1 000 seeded meshes and planes, each triangle's part equals the rule above evaluated on its centroid
  computed as `(a + b + c)/3` in f64 with the sign of `n · centroid − offset` (exact). A non-unit normal returns
  `err:geometry.plane_invalid` (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.mesh_and_unit_plane_case,
        all(T, u32,
            holds(T < geo.triangle_count(geo.case_mesh(C)))
            => holds(geo.part_of(geo.assign_parts_by_plane(geo.case_mesh(C), geo.case_plane(C), geo.case_above(C), geo.case_below(C)), T)
                     == ( v3.dot(geo.plane_normal(geo.case_plane(C)), geo.triangle_centroid(geo.case_mesh(C), T)) - geo.plane_offset(geo.case_plane(C)) >= 0.0
                          -> geo.case_above(C) ; geo.case_below(C) ))))
    & all(C, geo.mesh_and_non_unit_plane_case,
        holds(geo.assign_parts_by_plane_result(C) == Err("geometry.plane_invalid"))).
evidence := [sampled(gen.MeshAndUnitPlaneCase, 1000), universal].
```

### REQ-GEO-037 — Mesh3 check report

- **Statement:** `qry:geometry.check_mesh` runs Algorithm: validation and returns a `MeshReport`. It never mutates the
  mesh and returns all issues found (not only the first), sorted by `(code, index)` in the declaration order of
  `GeometryCode` (errors.md). Where an earlier step reports an index issue (V2), the steps that need valid indices are
  skipped and reported as not run (see the algorithm). A non-finite position (V1) stops the algorithm after V1. A stored
  `Mesh3` never holds a non-finite position (contracts §10.4, REQ-GEO-030), so the non-finite branch of V1 is reached only
  by a direct call of the internal function `validate_arrays` (Algorithm: validation) on raw position arrays.
- **Priority:** must

#### AC-GEO-037.1 — Report is complete and ordered

- **Criterion:** On a mesh with three injected faults of different kinds, the report lists exactly the three issues in
  sorted order (exact). Running the query twice returns bit-identical reports. A mesh with one out-of-range index and one
  duplicate triangle reports only the index issue, because the duplicate check needs valid indices (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.report_issues(geo.mesh_with_three_faults()) == array.sort(geo.injected_issues(geo.mesh_with_three_faults()), geo.issue_before) and array.len(geo.report_issues(geo.mesh_with_three_faults())) == 3)
    & holds(geo.check_mesh_run(geo.mesh_with_three_faults(), 1) == geo.check_mesh_run(geo.mesh_with_three_faults(), 2))
    & holds(geo.report_issue_codes(geo.mesh_with_index_and_duplicate(), Solid()) == ["geometry.index_out_of_range"]).
evidence := [concrete, concrete, concrete].
```

#### AC-GEO-037.2 — A non-finite position gives a fixed report

- **Criterion:** The test calls `validate_arrays(positions, triangles, parts, corner_uv, class)` directly on raw arrays; no
  `Mesh3` value is built, because a `Mesh3` cannot hold a non-finite position (contracts §10.4). A `Solid` with 4 vertices,
  triangles `[0, 1, 2]` and `[0, 2, 3]`, and `positions[2] = (NaN, 0, 0)` gives a report with `issues` equal to the single entry
  `non_finite_value` with `index = 2`, `vertex_count = 4`, `triangle_count = 2`, `boundary_edge_count = 0`,
  `signed_volume = 0.0`, `surface_area = 0.0`, `coincident_vertex_pairs = 0` (exact). The same arrays with
  `positions[2] = (NaN, 1e7, 0)`, which also exceeds `GEO_COORD_LIMIT` in its second component, give the same report, with
  no `parameter_out_of_range` entry (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.validate_arrays(geo.nan_position_arrays(0.0), Solid())
                   == MeshReport(Solid(), [MeshIssue("geometry.non_finite_value", 2)], 4, 2, 0, 0.0, 0.0, 0))
    & holds(geo.validate_arrays(geo.nan_position_arrays(1.0e7), Solid())
            == MeshReport(Solid(), [MeshIssue("geometry.non_finite_value", 2)], 4, 2, 0, 0.0, 0.0, 0)).
evidence := [concrete, concrete].
```

### REQ-GEO-038 — Vertex maps are complete and consistent

- **Statement:** Every `VertexMap` produced by `geometry` satisfies the structure of `type:VertexMap`: `origin.len() ==
  new_count`; every parent index is `< old_count`; each non-empty entry has 1 to 2 parents sorted by ascending index without duplicates (a
  single level; the chain of levels is the sequence of maps, subdivision.md); an empty entry
  is a fresh vertex; weights are finite, in `[0, 1]`, and sum to 1 within `GEO_EPS_WEIGHT` for each non-empty entry;
  `removed` is sorted and unique with every value `< old_count`. A violation is `err:geometry.vertex_map_invalid`, with
  `index` = the first offending new vertex (or removed index).
- **Priority:** must

#### AC-GEO-038.1 — Every producing operation emits valid maps

- **Criterion:** For 500 seeded mesh operations that change the vertex count (subdivision levels 1 to 4, triangle addition,
  triangle removal with vertex compaction, extrusion), each returned map passes the structural check (exact), and for each
  new vertex the position it has in the output equals the weighted sum of its parents' positions in the input within
  `1e-12` absolute, except for vertices that the operation moves by its own rule, which are listed in the operation's own
  documentation: the Loop subdivision vertex and edge rules (subdivision.md) and the extrusion duplicates, which lie at `v + d · m`
  (commands.md REQ-GEO-083 step 2). An extrusion duplicate's `origin` still names its parent `v` with weight 1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, geo.vertex_count_changing_operation,
        holds(geo.vertex_maps_valid(geo.returned_maps(O)))
        & all(N, u32,
            (holds(geo.is_new_vertex(O, N)) & holds((\+ geo.moved_by_own_rule(O, N))))
            => holds(geo.max_abs_component(v3.sub(geo.output_position(O, N), geo.weighted_parent_position(O, N))) =< 1.0e-12))
        & all(D, u32,
            holds(geo.is_extrusion_duplicate(O, D))
            => holds(geo.origin(O, D) == [geo.parent_weight_pair(geo.parent_vertex(O, D), 1.0)]))).
evidence := sampled(gen.VertexCountChangingOperation, 500).
```

## Algorithm: vertex normals

1. Zero the accumulator `acc[v]` for each vertex, in index order.
2. For each triangle `t = (a, b, c)` in index order: compute `e_ab = b − a`, `e_ac = c − a`, `n = e_ab × e_ac`, `|n|`, and the
   unit normal `n̂ = n / |n|`. REQ-GEO-031 guarantees `|n| > 0`.
3. For each corner, with the two edge vectors leaving that corner, compute the interior angle `θ` by
   `acos(clamp((u·w)/(|u||w|), −1, 1))`, and add `θ · n̂` to `acc[corner vertex]`.
4. Normalize `acc[v]`; if `|acc[v]| < GEO_EPS_DIR` return `err:geometry.degenerate_normal` with index `v`.

Cost `O(T)`. Each `acc[v]` is a `fixed_tree_reduce` of its contributions in ascending triangle order
(vectors-transform.md, Reductions), so the result is deterministic.

## Algorithm: validation

Input: the raw arrays `(positions, triangles, parts, corner_uv, class)` of a mesh, passed to the internal function
`validate_arrays`, which returns a `MeshReport`. `qry:geometry.check_mesh` calls it with the arrays of its `Mesh3` argument.
Because a stored `Mesh3` holds finite positions (REQ-GEO-030, contracts §10.4), V1 reports no `non_finite_value` for that caller.

Steps run in the order below. A step that needs valid indices is skipped when V2 reports an issue; the report then
contains the issues of the steps that ran, sorted by `(code, index)`.

- **V0 Shape.** `parts.len() == T`; `corner_uv`, when present, has length `T` (`attribute_length_mismatch`, index 0 for
  `parts`, 1 for `corner_uv`). Counts against `MAX_MESH_VERTICES`, `MAX_MESH_TRIANGLES` and `MAX_PARTS_PER_MESH`
  (`limit_exceeded`). A count violation stops the algorithm.
- **V1 Positions.** Vertices are visited in index order. A vertex with a non-finite component reports exactly one issue,
  `non_finite_value` (index = vertex); the range test does not apply to it, so a vertex `(NaN, 1e7, 0)` reports only
  `non_finite_value`. A vertex whose components are all finite, one of them with `|x| > GEO_COORD_LIMIT`, reports
  `parameter_out_of_range` (index = vertex). Step V1 is the only step that reads a position component before V2, and the stop
  rule below keeps steps V2 to C from ever receiving a non-finite position (no NaN reaches the volume, the grid cell index
  or the area test). If V1 reported any `non_finite_value`, the algorithm stops after V1, as a V0
  count violation does. A stop returns the issues found so far, `vertex_count = V` and `triangle_count = T`, and
  `boundary_edge_count = 0`, `signed_volume = 0.0`, `surface_area = 0.0`, `coincident_vertex_pairs = 0`. A finite
  out-of-range position alone does not stop.
- **V2 Indices.** Every index is `< V` (`index_out_of_range`, index = triangle, limit = `V`). Runs before any array is
  indexed by a triangle index.
- **V3 Triangle form.** For each triangle in index order: a repeated corner index is `degenerate_triangle`; an area
  `≤ GEO_EPS_AREA` is `degenerate_triangle` (index = triangle).
- **V4 UVs.** For each corner in order, a non-finite or out-of-`[0, 1]` UV component is `uv_out_of_range` with index
  `3·t + corner`.
- **V5 Duplicates.** Sort each triangle's vertex triple and find equal triples in ascending triangle order;
  the second occurrence is `duplicate_triangle` (index = second triangle).
- **E Edge table.** Build the edge table: for each triangle, for each of its three directed edges `(p, q)`, record
  `(min(p,q), max(p,q)) → (count, direction_sum)`, with direction `+1` if `p < q` and `−1` otherwise. Use a `BTreeMap`
  keyed by the undirected pair (ordered iteration, contracts §2.7).
  - Count > 2 → `non_manifold_edge` (index = first vertex of the edge).
  - Count 2 with `direction_sum ≠ 0` → `inconsistent_winding` (index = edge's first vertex).
  - Count 1 and class `Solid` → `open_boundary` (index = first vertex).
- **F Fans.** For each vertex, its incident triangles are connected when they share an edge containing the vertex
  (union-find over triangle indices, incident per vertex in ascending order). More than one component → `pinched_vertex`
  (index = vertex). For `Solid`, a boundary edge at the vertex is already reported in step E.
- **R Referencing.** A vertex referenced by no triangle is `vertex_unreferenced` (index = vertex).
- **Vol Volume.** For `Solid`, with `d_k = p_k − p_0` (`p_0` is vertex 0 when `V > 0`), `vol = Σ d_a · (d_b × d_c) / 6` as a
  `fixed_tree_reduce` in triangle index order. `vol ≤ 0` → `inconsistent_winding` (index 0). For `V = 0` the volume is `0`, which gives the
  REQ-GEO-032 result for empty solids.

```noema mesh3.signed_volume
def mesh3.d :: mesh3 -> u32 -> vec3.
mesh3.d(M, K) := vec3.sub(mesh3.position(M, K), mesh3.position(M, 0)).
def mesh3.volume_term :: mesh3 -> u32 -> f64.
mesh3.volume_term(M, T) := vec3.dot(mesh3.d(M, mesh3.corner(M, T, 0)), vec3.cross(mesh3.d(M, mesh3.corner(M, T, 1)), mesh3.d(M, mesh3.corner(M, T, 2)))) / 6.0.
def mesh3.signed_volume :: mesh3 -> f64.
mesh3.signed_volume(M) := ( mesh3.vertex_count(M) == 0 -> 0.0 ; math.fixed_tree_reduce(f64.add, array.tabulate(mesh3.triangle_count(M), mesh3.volume_term(M))) ).
```

The block restates step Vol: `d_k = p_k - p_0` with `p_0` vertex 0, the term of triangle `t` is `d_a . (d_b x d_c) / 6` (the division by 6 is part of each term, and the reduced sum is not divided again), `dot` and `cross` are those of `vectors-transform.md` (`dot` sums `(x.x' + y.y') + z.z'`), and the terms are reduced by `fixed_tree_reduce` in triangle index order, the tree being the one of the item count (ADR-1065, ADR-1075). For `V = 0` the volume is `0.0`.

- **C Coincidence.** Count coincident pairs with a uniform grid of cell size `GEO_EPS_POS`: only vertices in the same or
  adjacent cells are compared (warning, not an issue).
- **Sort.** Collect the issues, sort by `(code, index)` in the declaration order of `GeometryCode`.

Complexity `O(T log T + V)` expected for the edge table and grid.

**Counted units.** When `CheckMesh` runs as `GeometryJob::CheckMesh` (commands.md section 5), each phase below reports its
counted units under `JobKind::Geometry` (ADR-1082, ADR-1085). A step reports units of one phase only.

- Triangle pass (steps V2, V3, V4, V5, E and Vol): one unit per triangle visited, counted by `TriangleVisitor`. The pass visits
  each triangle once and reports `T` units.
- V1 (positions) and R (referencing): one unit per vertex visited, `V` units each.
- C (coincidence): one unit per vertex placed in the grid (`V` units), and one unit per vertex-pair distance test.
- F (fans): one unit per pair of a vertex and one of its incident triangles processed, `3T` units when every index is valid.
- Sort: one unit per issue placed in the sorted report. The sort is a stable merge sort whose steps each place at most
  `JOB_STEP_BUDGET_UNITS` issues.
- V0 (shape): no unit.

A phase whose units exceed `JOB_STEP_BUDGET_UNITS` runs in consecutive steps, each reporting at most `JOB_STEP_BUDGET_UNITS`
units. A step may end between two vertices or triangles of its loop; the job state records where the next step resumes. A phase
skipped by the V2 rule reports no units.

Rounding: step Vol has error at most `4u · T · D³ / 2`, where `D = max_k |d_k|` (ADR-0312). The bound depends on the
mesh extent about vertex 0 and not on its position.

## Algorithm: transform with winding repair

Inputs: mesh `M`, affine `A`. If `|det(A.m)| ≤ GEO_EPS_DET`, return `err:geometry.singular_transform`. For each position
`p`, compute `p' = A.m p + A.t`; check finiteness and the coordinate limit of `p'` (REQ-GEO-035) and only then store all
positions. If `det(A.m) < 0`, for each triangle `(i0, i1, i2)` with corner UVs `(uv0, uv1, uv2)` set the triangle to
`(i0, i2, i1)` and the UVs to `(uv0, uv2, uv1)`. Parts are unchanged.

## Invariants

### INV-GEO-030 — Mesh3 arrays agree

- **Statement:** For every stored `Mesh3`, `parts.len() == triangles.len()`, the optional array has the stated length, and
  every index is `< positions.len()`.
- **Verification:** property

```formal
statement := all(M, geo.stored_mesh3,
        holds(array.len(geo.parts(M)) == array.len(geo.triangles(M)))
        & (holds(geo.has_corner_uv(M)) => holds(array.len(geo.corner_uv(M)) == array.len(geo.triangles(M))))
        & all(T, u32, all(K, u8,
            (holds(T < array.len(geo.triangles(M))) & holds(K < 3))
            => holds(geo.triangle_index(M, T, K) < array.len(geo.positions(M)))))).
evidence := universal.
```

### INV-GEO-031 — Solid meshes are closed and outward

- **Statement:** A stored mesh with `class == Solid` satisfies REQ-GEO-032 and has positive signed volume.
- **Verification:** property

```formal
statement := all(M, geo.stored_mesh3,
        holds(geo.mesh_class(M) == Solid())
        => (holds(geo.valid_as(M, Solid())) & holds(mesh3.signed_volume(M) > 0.0))).
evidence := universal.
```

## Error behaviour

Each requirement names its error code. Construction from an external payload (command, import, MCP) runs REQ-GEO-030 and
REQ-GEO-031 before any other processing and returns the first failure, with the failing index in `CommandError.path`.
Under REQ-GEO-030 every position component of a payload is checked for finiteness first and for `GEO_COORD_LIMIT` second
(AC-GEO-030.3), so a payload never reaches Algorithm: validation with a non-finite position. The non-finite
report of V1 is therefore a defensive check: it is reached by the raw-array call of AC-GEO-037.2 and by no stored `Mesh3`. Full
REQ-GEO-032 validation runs at commit of a command (`commands.md`), not at construction, so a multi-step edit can pass
through an intermediate state.

## Edge cases

| Case | Behaviour |
|---|---|
| Empty mesh (`V = 0`, `T = 0`) | Valid `Surface` (no rule is violated). Invalid `Solid`: the positive-volume rule of REQ-GEO-032 fails with `err:geometry.inconsistent_winding` |
| Mesh with positions and no triangles | Valid `Surface` only if every vertex is referenced, so with `V > 0` it reports `vertex_unreferenced` for each vertex; `bounds` still returns the box of the positions (queries.md) |
| Single triangle | Valid `Surface`, invalid `Solid` (`open_boundary`, three boundary edges) |
| Two closed shells sharing one vertex | Valid `Solid` only if the vertex fan is one cycle; two shells give `err:geometry.pinched_vertex` |
| Overlapping closed shells | Each is a valid `Solid`; the union is not computed (ADR-0305) |
| Vertex at exactly `1e6` m | Accepted if all coordinates are within `GEO_COORD_LIMIT` |

## Resource constraints

- `MAX_MESH_VERTICES = 1 048 576`, `MAX_MESH_TRIANGLES = 2 097 152`, `MAX_PARTS_PER_MESH = 4 096`.
- Validation working memory: an edge table of at most `3T` entries and a union-find over `T` triangles, about 75 bytes per
  triangle (estimated), so about 150 MB at the triangle limit. Validation is synchronous and pure; `qry:geometry.check_mesh`
  is a query and cannot submit a job. Interactive overlays for meshes above `MAX_MESH_TRIANGLES / 4` read the report
  computed by `GeometryJob::CheckMesh` (commands.md §5).

## Platform considerations

Identical on all targets. The only transcendental is `acos` in the normal computation, from `eidovra_math::trig`.

## Security considerations

Mesh payloads are untrusted. Every index is checked before it is used as an array index, every count before allocation,
and every coordinate before arithmetic. No index is trusted from a deserialized payload until REQ-GEO-030 and REQ-GEO-031
have passed.

## Interaction behaviour

The viewport displays `Mesh3` triangles shaded with the normals of the algorithm above. UI reads the report from
`qry:geometry.check_mesh` for its problem overlay (UI owns the overlay).

## Testing requirements

Tests TEST-GEO-030 to TEST-GEO-038 are specified in `tests.md`.

## Explicit non-responsibilities

- Mesh booleans (union, difference, intersection) are not provided (ADR-0305).
- Mesh repair is not performed. Validation never merges vertices, fills holes or fixes windings, and no command does so.
  Topology changes are the explicit commands of `commands.md`: `geometry.remove_triangles` (which can open a mesh by
  choosing `class = Surface`), `geometry.set_class` (which changes the declared class without removing triangles, ADR-0313),
  and `geometry.subdivide`. None of them is a repair of an input defect.
- Non-manifold meshes are not representable in `Solid` and are not supported in `Surface`.
- Skin influences are not stored here (RIG `SkinWeights`, ADR-0308).
