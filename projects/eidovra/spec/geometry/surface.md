# Surface space: SurfaceParam per part

Surface space is the `(part, u, v)` coordinate system of contracts §7.2. Every geometry that is rendered,
pattern-sampled or anchored in the pixel pipeline has, for each part, a `SurfaceParam` that states how `(u, v) ∈ [0, 1]²`
covers the part's surface and how large that surface is in metres. Corner UVs of `Mesh3` (mesh3.md) are values of this
space. This file owns `SurfaceParam` (contracts §9.2) and the rules that tie it to each geometry kind.

The metric is **linear** in `(u, v)` (ADR-0306): a point at `(u, v)` lies `u · extent.x` metres along the part's u direction
and `v · extent.y` metres along its v direction from the parameter origin. The metric is an approximation of arc length on
curved parts. It is deterministic, camera-independent and sufficient for pattern and dither sampling (ART `surface_metric`,
REN `surface frame`), which only require a consistent, reproducible coordinate.

## Definitions

### type:SurfaceParam

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SurfaceParam {
    pub part: PartId,
    pub kind: SurfaceKind,
    /// Metres spanned by u ∈ [0, 1] (x) and by v ∈ [0, 1] (y). Both finite and > 0.
    pub extent_m: Vec2,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SurfaceKind {
    /// u is periodic: the point at u = 1 is the point at u = 0 of the same ring (tube and sphere walls, extrusion walls).
    Periodic,
    /// u and v are not periodic (planar faces, caps, imported patches).
    Patch,
}

pub const TEXEL_COUNT_MAX: u32 = 65_535;   // tolerances.md

impl SurfaceParam {
    /// Linear metric of (u, v): `(u · extent.x, v · extent.y)` in metres. `u` and `v` must lie in `[0, 1]`.
    pub fn metric(&self, u: f64, v: f64) -> Result<Vec2, GeometryError>;
    /// Texel counts `NU, NV` for `pixels_per_metre` (contracts §7.1): `ceil(extent_m · pixels_per_metre)` per axis.
    /// Each count is at least 1 and at most `TEXEL_COUNT_MAX`; otherwise `err:geometry.limit_exceeded`.
    pub fn texel_counts(&self, pixels_per_metre: f64) -> Result<[u32; 2], GeometryError>;
}

/// Surface point of a part at (u, v) (REQ-GEO-074).
pub fn mesh_surface_point(mesh: &Mesh3, part: PartId, u: f64, v: f64) -> Result<Vec3, GeometryError>;
```

## Requirements

### REQ-GEO-070 — SurfaceParam validity and linear metric

- **Statement:** A `SurfaceParam` is valid when `extent_m` is finite and both components are greater than `0`. `metric(u, v)`
  returns `(u · extent.x, v · extent.y)` for `u, v ∈ [0, 1]`; a non-finite `u` or `v` returns `err:geometry.non_finite_value`
  and a finite `u` or `v` outside `[0, 1]` returns `err:geometry.uv_out_of_range`. An invalid extent returns
  `err:geometry.surface_invalid` with `index` = the part.
- **Priority:** must

#### AC-GEO-070.1 — Metric is exact and linear

- **Criterion:** For 10 000 seeded `(extent, u, v)` triples with extents in `(1e-6, 1e4]` m and `u, v` from `draw_unit_f64`,
  `metric(u, v)` equals `(u · extent.x, v · extent.y)` bit-exactly (exact). Values `u = −1e-12`, `u = 1 + 1e-12` return
  `err:geometry.uv_out_of_range`; `v = NaN` returns `err:geometry.non_finite_value`. Extents `0`, `−1`, `inf` return
  `err:geometry.surface_invalid`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(E, geo.metric_triple,
        holds(geo.bits(geo.metric(geo.triple_extent(E), geo.triple_u(E), geo.triple_v(E)))
              == geo.bits((geo.triple_u(E) * geo.extent_x(geo.triple_extent(E)), geo.triple_v(E) * geo.extent_y(geo.triple_extent(E))))))
    & holds(geo.metric_result(geo.unit_extent(), -1.0e-12, 0.5) == Err("geometry.uv_out_of_range")
            and geo.metric_result(geo.unit_extent(), 1.0 + 1.0e-12, 0.5) == Err("geometry.uv_out_of_range"))
    & holds(geo.metric_result(geo.unit_extent(), 0.5, geo.nan()) == Err("geometry.non_finite_value"))
    & holds(geo.surface_param_result(0.0) == Err("geometry.surface_invalid")
            and geo.surface_param_result(-1.0) == Err("geometry.surface_invalid")
            and geo.surface_param_result(geo.inf()) == Err("geometry.surface_invalid")).
evidence := [sampled(gen.MetricTriple, 10000), concrete, concrete, concrete].
```

### REQ-GEO-071 — Surface parameters cover the parts exactly

- **Statement:** A `Geometry::Mesh` (component.md) carries exactly one `SurfaceParam` for each distinct `PartId` used by its
  triangles, sorted by ascending part id, with no extra entry. The `kind` of a part is **stored**, not derived from the
  triangles, because `Mesh3` records no wall or cap role (ADR-0316). It is set when the surface list is created: by
  tessellation as in the table of REQ-GEO-073, or by import; a part created by `geometry.assign_parts` or
  `geometry.triangles_add` gets `Patch`. A part that survives an edit keeps its stored `kind`. No command changes a stored
  `kind` (commands.md, `geometry.set_surface`).
- **Priority:** must

#### AC-GEO-071.1 — Coverage is exact

- **Criterion:** For 500 seeded meshes with random part assignments, the surface list is accepted if and only if its part ids
  are exactly the distinct parts of the triangles, sorted and unique (exact). A missing part, an extra part, or a duplicate
  returns `err:geometry.surface_invalid` with `index` = the part id.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.mesh_with_surface_list_case,
        holds(geo.surface_list_accepted(C) == (geo.surface_list_part_ids(C) == geo.distinct_part_ids_ascending(geo.case_mesh(C))))
        & (holds(geo.has_missing_extra_or_duplicate_part(C))
           => (holds(geo.surface_list_result(C) == Err("geometry.surface_invalid")) & holds(geo.error_index(geo.surface_list_result(C)) == geo.offending_part_id(C))))).
evidence := sampled(gen.MeshWithSurfaceListCase, 500).
```

#### AC-GEO-071.2 — Kinds are stored and preserved

- **Criterion:** For 500 seeded tessellated shapes, the stored kinds equal the table of REQ-GEO-073 (exact). After 500 seeded
  `assign_parts` edits, every surviving part keeps its previous `kind` (exact), and every newly created part has `Patch`
  (exact). A `set_surface` payload whose `kind` differs from the stored `kind` returns `err:geometry.surface_invalid`
  (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, geo.seeded_tessellated_shape,
        all(P, u32,
            holds(P < geo.surface_count(S))
            => holds(geo.stored_kind(S, P) == geo.req_073_table_kind(S, P))))
    & all(E, geo.seeded_assign_parts_edit,
        all(P, part_id,
            holds(geo.part_survives(E, P))
            => holds(geo.surface_kind_after(E, P) == geo.surface_kind_before(E, P)))
        & all(P, part_id,
            holds(geo.part_is_new(E, P))
            => holds(geo.surface_kind_after(E, P) == Patch())))
    & all(Pl, geo.set_surface_payload_with_different_kind,
        holds(geo.set_surface_result(Pl) == Err("geometry.surface_invalid"))).
evidence := [sampled(gen.SeededTessellatedShape, 500), sampled(gen.SeededAssignPartsEdit, 500), universal].
```

### REQ-GEO-072 — Texel counts for pixel rendering

- **Statement:** `texel_counts(ppm)` returns `NU = ceil(extent.x · ppm)` and `NV = ceil(extent.y · ppm)`, each at least 1 and
  at most `TEXEL_COUNT_MAX`. `ppm` must be finite and greater than 0; otherwise `err:geometry.parameter_out_of_range`. A count
  above `TEXEL_COUNT_MAX` returns `err:geometry.limit_exceeded` with `limit = 65535` and `actual` = the count.
- **Priority:** must

#### AC-GEO-072.1 — Texel counts are exact

- **Criterion:** For 10 000 seeded `(extent, ppm)` pairs, the result equals `ceil(extent · ppm)` per component computed in f64
  (exact), except that products whose value lies within `1e-9` of an integer are excluded from the count and reported
  separately. An extent that yields 65 536 texels returns `err:geometry.limit_exceeded`; 65 535 is accepted (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, geo.extent_ppm_case,
        (holds((\+ geo.within_of_integer(geo.extent_x(geo.case_extent(P)) * geo.case_ppm(P), 1.0e-9)))
         => holds(geo.texel_count_x(P) == geo.ceil_f64(geo.extent_x(geo.case_extent(P)) * geo.case_ppm(P))))
        & (holds((\+ geo.within_of_integer(geo.extent_y(geo.case_extent(P)) * geo.case_ppm(P), 1.0e-9)))
           => holds(geo.texel_count_y(P) == geo.ceil_f64(geo.extent_y(geo.case_extent(P)) * geo.case_ppm(P)))))
    & holds(geo.texel_result_for_count(limit.geo_texel_count_max + 1) == Err("geometry.limit_exceeded"))
    & holds(geo.texel_result_for_count(limit.geo_texel_count_max) == Ok(limit.geo_texel_count_max)).
evidence := [sampled(gen.ExtentPpmCase, 10000), concrete, concrete].
```

### REQ-GEO-073 — Defaults per geometry kind

- **Statement:** Every geometry kind produces the `SurfaceParam` values of the table in *Table: defaults per kind*. These are
  the values written by tessellation and used by REN and ART. An imported `Mesh3` part without authored parameters gets
  `kind = Patch` and `extent_m` from its vertices by the rule in *Algorithm: default extent of an imported part*.
- **Priority:** must

#### AC-GEO-073.1 — Tessellated defaults match the table

- **Criterion:** For 500 seeded shapes of each kind, the surface list produced by tessellation equals the table values
  (approximate within `1e-12` relative, from the rounding of the `π` multiples) and passes REQ-GEO-071 (exact on the kinds and
  part ids). The capsule part 0 extent is `(2π r, 2h)` (shapes.md REQ-GEO-043), not `(2π r, 2h + π r)`: the table row is the rule.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(K, geo.shape_kind, all(S, geo.shape,
        holds(geo.valid_surface_list(geo.tessellated_surface_list(S)))
        & all(P, u32,
            holds(P < array.len(geo.tessellated_surface_list(S)))
            => (holds(geo.surface_kind_at(S, P) == geo.table_kind(S, P))
                & holds(f64.abs(geo.surface_extent_x_at(S, P) - geo.table_extent_x(S, P)) =< 1.0e-12 * f64.abs(geo.table_extent_x(S, P)))
                & holds(f64.abs(geo.surface_extent_y_at(S, P) - geo.table_extent_y(S, P)) =< 1.0e-12 * f64.abs(geo.table_extent_y(S, P)))))))
    & all(C, geo.capsule_shape,
        holds(f64.abs(geo.surface_extent_x_at(C, 0) - 2.0 * geo.pi() * geo.capsule_radius(C)) =< 1.0e-12 * (2.0 * geo.pi() * geo.capsule_radius(C))
              and f64.abs(geo.surface_extent_y_at(C, 0) - 2.0 * geo.capsule_half_length(C)) =< 1.0e-12 * (2.0 * geo.capsule_half_length(C)))).
evidence := [sampled_each(gen.SeededShapeOfKind, 500), universal].
```

## Table: defaults per kind

| Geometry | Part(s) | `kind` | `extent_m` |
|---|---|---|---|
| `Sphere { radius: r }` | 0 | Periodic | `(2π r, π r)` |
| `Ellipsoid { radii: (a, b, c) }` | 0 | Periodic | `(2π max(a, c), π max(a, b, c))` |
| `Capsule { radius: r, half_length: h }` with `h > 0` | 0 | Periodic | `(2π r, 2h)`, the straight-curve arc length; the caps use disc UV (tube.md), so they add nothing to the extent |
| `Frustum { r_b, r_t, h }` | 0 | Periodic | `(2π max(r_b, r_t), √((2h)² + (r_b − r_t)²))` |
| `Box { half_extents: (hx, hy, hz) }` | `f` = 0..5 in face order `+X, −X, +Y, −Y, +Z, −Z` | Patch | face `f`: `(|v1 − v0|, |v2 − v1|)` of its corners in the order of REQ-GEO-043 |
| `Tube` with `m` cuts (tube.md) | `j` = 0..m, one per segment, including caps | Periodic | `(2π R_j, L_j)` where `R_j` is the largest sample radius in segment `j` and `L_j` the arc length of segment `j` |
| `Extrude { polygon, height, top_scale }` | 0: outer wall | Periodic | `(P_outer, |height|)` where `P_outer` is the perimeter of the outer ring of the unscaled polygon |
| | 1: both caps | Patch | `(x_max − x_min, y_max − y_min)` of the outer ring of the unscaled polygon |
| | `2 + j`: wall of hole `j` | Periodic | `(P_j, |height|)` where `P_j` is the perimeter of hole `j` |
| `Lathe { profile }` (shapes.md REQ-GEO-055) | 0 | Periodic | `(2π R, L)` where `R` is the largest profile `x` and `L` the length of the cleaned profile |

For the Frustum with a zero radius, `2π · max(r_b, r_t)` uses the non-zero radius. The `(u, v)` parameterizations behind these
extents are: sphere, frustum, tube and lathe bands `u = k/S` around the circumference and `v` the fraction of the extent's length
(tube: arc length within the segment over `L_j`, tube.md; frustum: `0` at the bottom ring and `1` at the top ring; lathe: the arc
fraction of shapes.md REQ-GEO-055). Caps use the disc coordinates of tube.md and shapes.md REQ-GEO-043, whose metric is approximate.
Extrusion parts follow shapes.md
REQ-GEO-045 (ADR-0316). For `Tube` caps, the cap triangles use the extents of the part of their segment (tube.md). The
linear metric of an extrusion wall is exact on the unscaled outline. On the top outline the metric is off by the factor
`top_scale` (the top edge is `top_scale` times as long in metres as the metric states); the metric is not corrected because
ADR-0306 fixes one linear metric per part.

## Algorithm: default extent of an imported part

1. Let `P` be the vertices referenced by the part's triangles. Let `d = max(P) − min(P)` componentwise (with `P` non-empty).
2. Order the axes by descending `d`, ties by `x`, then `y`, then `z`. Take the first two axes `p, q`.
3. `extent_m = (d_p, d_q)`. If either is `0`, the part is degenerate and the import is rejected with `err:geometry.surface_invalid`.

## REQ-GEO-074 — Surface point of a part from (u, v)

- **Statement:** `mesh_surface_point(mesh, part, u, v)` returns the position on the part's surface at `(u, v)`, the inverse
  of the corner-UV map of the part's triangles. It is used by EDIT to anchor overrides (editor/non-destructive, EDIT
  interface).
- **Priority:** must

#### AC-GEO-074.1 — The surface point inverts the corner-UV map

- **Criterion:** For 1 000 seeded meshes and, for each, 100 seeded points `x` on triangles of a part, with `(u, v)` the
  barycentric interpolation of the corner UVs at the same weights `λ`, `mesh_surface_point(mesh, part, u, v)` returns `x`
  within `1e-12 · max(1, |x|)` (approximate) when the UV map is injective at `x`, and the position of the smallest-index
  covering triangle otherwise (exact). A `(u, v)` outside `[0, 1]²` returns `err:geometry.uv_out_of_range` (exact); a
  non-finite `u` or `v` returns `err:geometry.non_finite_value` (exact); a `(u, v)` covered by no triangle of the part
  returns `err:geometry.surface_invalid` with `index` = part (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.mesh_with_surface_points_case,
        all(Q, u32,
            holds(Q < 100)
            => ((holds(geo.uv_map_injective_at(geo.case_mesh(C), geo.case_point(C, Q)))
                 => holds(geo.v3_norm(v3.sub(geo.surface_point_value(geo.case_mesh(C), geo.point_part(C, Q), geo.point_u(C, Q), geo.point_v(C, Q)), geo.case_point(C, Q)))
                          =< 1.0e-12 * geo.max2(1.0, geo.v3_norm(geo.case_point(C, Q)))))
                & (holds((\+ geo.uv_map_injective_at(geo.case_mesh(C), geo.case_point(C, Q))))
                   => holds(geo.surface_point_value(geo.case_mesh(C), geo.point_part(C, Q), geo.point_u(C, Q), geo.point_v(C, Q)) == geo.position_in_smallest_index_covering_triangle(geo.case_mesh(C), geo.point_part(C, Q), geo.point_u(C, Q), geo.point_v(C, Q)))))))
    & all(M, mesh3, all(Pt, part_id, all(U, f64, all(V, f64,
        holds(U < 0.0 or U > 1.0 or V < 0.0 or V > 1.0)
        => holds(geo.mesh_surface_point(M, Pt, U, V) == Err("geometry.uv_out_of_range")))))) 
    & all(M, mesh3, all(Pt, part_id, all(U, f64, all(V, f64,
        holds((\+ f64.finite(U)) or (\+ f64.finite(V)))
        => holds(geo.mesh_surface_point(M, Pt, U, V) == Err("geometry.non_finite_value"))))))
    & all(M, mesh3, all(Pt, part_id, all(U, f64, all(V, f64,
        (holds(f64.finite(U) and f64.finite(V) and 0.0 =< U and U =< 1.0 and 0.0 =< V and V =< 1.0) & holds((\+ geo.uv_covered_by_a_triangle_of_part(M, Pt, U, V))))
        => (holds(geo.mesh_surface_point(M, Pt, U, V) == Err("geometry.surface_invalid")) & holds(geo.error_index(geo.mesh_surface_point(M, Pt, U, V)) == Pt)))))).
evidence := [sampled(gen.MeshWithSurfacePointsCase(100), 1000), universal, universal, universal].
```

## Algorithm: mesh_surface_point

Inputs: `mesh`, `part`, `(u, v)`.

1. If `u` or `v` is non-finite, return `err:geometry.non_finite_value`. If either lies outside `[0, 1]`, return
   `err:geometry.uv_out_of_range`.
2. If `mesh.corner_uv` is absent, return `err:geometry.surface_invalid` with `index = part`.
3. For each triangle `t` in index order with `parts[t] == part`: let `A, B, C` be its corner UVs and `P0, P1, P2` its positions.
   Let `D = (B − A) × (C − A)`. If `|D| ≤ GEO_EPS_BARY`, skip `t`. Otherwise
   `λ1 = ((P − A) × (C − A)) / D`, `λ2 = ((B − A) × (P − A)) / D`, `λ0 = 1 − λ1 − λ2`, with `P = (u, v)`.
   The triangle covers `(u, v)` when every `λ_k ≥ −GEO_EPS_BARY`. For the first covering triangle, clamp each `λ_k` to `[0, 1]`,
   renormalize their sum to 1 within `GEO_EPS_WEIGHT`, and return `λ0 P0 + λ1 P1 + λ2 P2`.
4. If no triangle covers `(u, v)`, return `err:geometry.surface_invalid` with `index = part`.

The scan is `O(T)` in triangle index order, so the result is deterministic.

## Invariants

### INV-GEO-070 — Surface extents are positive and finite

- **Statement:** Every stored `SurfaceParam` has `extent_m` components that are finite and greater than `0`.
- **Verification:** property

```formal
statement := all(S, geo.stored_surface_param,
        holds(f64.finite(geo.extent_x(geo.surface_extent(S))) and geo.extent_x(geo.surface_extent(S)) > 0.0
              and f64.finite(geo.extent_y(geo.surface_extent(S))) and geo.extent_y(geo.surface_extent(S)) > 0.0)).
evidence := universal.
```

### INV-GEO-071 — Surface list is a bijection with parts

- **Statement:** For a stored `Geometry::Mesh`, the part ids of `surfaces` are exactly the distinct part ids of the mesh, in
  ascending order.
- **Verification:** property

```formal
statement := all(M, geo.stored_geometry_mesh, holds(geo.surface_part_ids(M) == geo.distinct_part_ids_ascending(M))).
evidence := universal.
```

## Error behaviour

| Case | Code |
|---|---|
| Extent not finite or not positive; coverage mismatch; degenerate imported part; `set_surface` kind change; missing `corner_uv` for a surface point | `err:geometry.surface_invalid` |
| `u`, `v` finite and outside `[0, 1]` | `err:geometry.uv_out_of_range` |
| `u`, `v` non-finite | `err:geometry.non_finite_value` |
| `pixels_per_metre` not finite or not positive | `err:geometry.parameter_out_of_range` |
| Texel count above `TEXEL_COUNT_MAX` | `err:geometry.limit_exceeded` |

## Edge cases

- A part whose triangles all have one `u` value (a degenerate seam) is valid and has `extent_m.x` from the vertices; its UV
  values are the author's.
- `texel_counts` for an extent of `1e-6` m at `ppm = 16` gives `NU = 1` (the ceiling of `1.6e-5`).
- A part id used by both a periodic wall and a cap of a tube keeps one `SurfaceParam` with `kind = Periodic` (tube parts are
  segments, so this holds by construction).

## Resource constraints

One `SurfaceParam` per part: at most `MAX_PARTS_PER_MESH = 4 096` entries of 28 bytes (estimated), about 115 KB at the limit.

## Platform considerations

`metric` and `texel_counts` use IEEE multiplication and `ceil` only. The shape table uses `π`, `sqrt` and the `eidovra_math::trig` functions of
REQ-GEO-041; output is bit-identical across targets.

## Security considerations

Surface lists come from untrusted payloads; each extent is checked for finiteness and sign before use, and the coverage check
of REQ-GEO-071 runs before any use of the list.

## Interaction behaviour

Pixel inspection and the surface-metric overlay (UI) read `metric` for the cursor position on a part; they do not compute
their own metric.

## Testing requirements

Tests TEST-GEO-070 to TEST-GEO-074 are specified in `tests.md`.

## Explicit non-responsibilities

- Exact arc-length surface metrics are not provided; the linear metric of ADR-0306 is the only metric.
- Surface parameterizations of arbitrary imported meshes (automatic UV unwrapping) are not provided; corner UVs are authored or
  generated by a generator (SYN).
- Pixel grids of a surface (the pixel surface of a sprite) belong to RAS (`PixelSurface`); this file supplies only the texel
  counts that RAS and REN use for the anchor packing.
