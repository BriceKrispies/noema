# Subdivision of Mesh3

Subdivision refines a triangle mesh by splitting each triangle into four. Two methods exist: Loop subdivision,
which smooths the surface, and midpoint subdivision, which keeps the shape exactly. The choice of Loop over
Catmull–Clark is recorded in ADR-0302: Catmull–Clark produces quads, and every mesh in Eidovra is triangulated
so that rendering, validation and export see one primitive kind.

Subdivision is a pure function `Mesh3 × levels × mode → SubdivisionResult`, which holds the refined `Mesh3` and one
single-level `VertexMap` per level (DEF-GEO-R1-016). The `VertexMap` (mesh3.md) is the only description of how vertex
data follows the refinement; skin influences and other per-vertex data are
carried by their owners (RIG, ADR-0308).

## Definitions

### type:SubdivideMode

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SubdivideMode {
    /// Loop subdivision (Loop 1987) with the boundary rules below. Moves original and new vertices.
    Loop,
    /// Midpoint subdivision. New vertices are edge midpoints; original vertices do not move.
    Midpoint,
}

pub const MAX_SUBDIVIDE_LEVELS: u8 = 4;

/// Result of `subdivide`. `level_maps[l]` is the single-level map of level `l + 1`; its `old_count` is the vertex
/// count before that level. The composed effect of `levels` maps is their chain (ADR-0314); no composed map is stored.
#[derive(Clone, Debug, PartialEq)]
pub struct SubdivisionResult {
    pub mesh: Mesh3,
    pub level_maps: Vec<VertexMap>,   // len = levels
}
```

## Requirements

### REQ-GEO-050 — Subdivision connectivity

- **Statement:** One subdivision level replaces each triangle `(a, b, c)` with four triangles `(a, e_ab, e_ca)`,
  `(e_ab, b, e_bc)`, `(e_bc, c, e_ca)` and `(e_ab, e_bc, e_ca)`, where `e_xy` is the new vertex on edge `{x, y}`.
  Every new triangle keeps the orientation of its parent. Each undirected edge receives exactly one new vertex.
  The number of triangles multiplies by four per level. The mesh class is unchanged.
- **Priority:** must

#### AC-GEO-050.1 — Counts after `L` levels

- **Criterion:** Let a mesh have `V` vertices, `E` undirected edges and `T` triangles. After `L ≥ 1` levels of either
  mode, the counts are exactly
  `T_L = 4^L · T`,
  `E_L = 2^L · E + 3 · 2^(L−1) · (2^L − 1) · T`,
  `V_L = V + (2^L − 1) · E + ((4^L − 1) / 2 − 3 · (2^L − 1) / 2) · T`.
  These follow from `T_i = 4^i T`, `E_i = 2 E_{i−1} + 3 T_{i−1}` and `V_i = V_{i−1} + E_{i−1}`, and are checked against
  the level-by-level recurrence (exact). For `L = 1`: `V_1 = V + E`, `E_1 = 2E + 3T`, `T_1 = 4T`. Verified on 500 seeded
  meshes with `L` from 1 to 4.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.seeded_mesh, all(Md, geo.subdivide_mode, all(L, u8,
        holds(1 =< L and L =< 4)
        => (holds(geo.triangle_count(geo.subdivided(M, Md, L)) == subdivision.triangles_after(geo.triangle_count(M), L))
            & holds(geo.edge_count(geo.subdivided(M, Md, L)) == subdivision.edges_after(geo.edge_count(M), geo.triangle_count(M), L))
            & holds(geo.vertex_count(geo.subdivided(M, Md, L)) == subdivision.vertices_after(geo.vertex_count(M), geo.edge_count(M), geo.triangle_count(M), L))
            & (holds(L >= 2)
               => (holds(subdivision.triangles_after(geo.triangle_count(M), L) == 4 * subdivision.triangles_after(geo.triangle_count(M), L - 1))
                   & holds(subdivision.edges_after(geo.edge_count(M), geo.triangle_count(M), L) == 2 * subdivision.edges_after(geo.edge_count(M), geo.triangle_count(M), L - 1) + 3 * subdivision.triangles_after(geo.triangle_count(M), L - 1))
                   & holds(subdivision.vertices_after(geo.vertex_count(M), geo.edge_count(M), geo.triangle_count(M), L)
                           == subdivision.vertices_after(geo.vertex_count(M), geo.edge_count(M), geo.triangle_count(M), L - 1) + subdivision.edges_after(geo.edge_count(M), geo.triangle_count(M), L - 1))))
            & (holds(L == 1)
               => (holds(geo.vertex_count(geo.subdivided(M, Md, L)) == geo.vertex_count(M) + geo.edge_count(M))
                   & holds(geo.edge_count(geo.subdivided(M, Md, L)) == 2 * geo.edge_count(M) + 3 * geo.triangle_count(M))
                   & holds(geo.triangle_count(geo.subdivided(M, Md, L)) == 4 * geo.triangle_count(M)))))))).
evidence := sampled(gen.SeededMesh, 500).
```

#### AC-GEO-050.2 — Class is preserved

- **Criterion:** A valid `Solid` (`Surface`) subdivided with either mode is a valid `Solid` (`Surface`) with the same
  signed-volume sign, for 500 seeded meshes (exact on validity; volume sign exact).
- **Verification:** property
- **Class:** exact

```noema subdivision.counts
def subdivision.triangles_after :: u64 -> u64 -> u64.
subdivision.triangles_after(T, L) := T << (2 * L).
def subdivision.edges_after :: u64 -> u64 -> u64 -> u64.
subdivision.edges_after(E, T, L) := (E << L) + 3 * (1 << (L - 1)) * ((1 << L) - 1) * T.
def subdivision.vertices_after :: u64 -> u64 -> u64 -> u64 -> u64.
subdivision.vertices_after(V, E, T, L) := V + ((1 << L) - 1) * E + (((1 << (2 * L)) - 1 - 3 * ((1 << L) - 1)) / 2) * T.
```

The block is AC-GEO-050.1 in exact integer arithmetic on `u64` values with `L >= 1`; `<<` is the shift (`4^L = 1 << 2L`, `2^L = 1 << L`). The two halves of the `T` coefficient of `V_L` are written as one quotient, `((4^L - 1) - 3 (2^L - 1)) / 2`, because each half alone is not an integer for odd numerators; the numerator is even and non-negative for `L >= 1`, so the truncating division is exact (it is the value the criterion states). The mesh at which a count exceeds `MAX_MESH_VERTICES` or `MAX_MESH_TRIANGLES` is outside the domain of the block.

```formal
statement := all(M, geo.valid_mesh_of_declared_class, all(Md, geo.subdivide_mode, all(L, u8,
        holds(1 =< L and L =< limit.geo_max_subdivide_levels)
        => (holds(geo.valid_as(geo.subdivided(M, Md, L), geo.mesh_class(M)))
            & holds(geo.sign_of(mesh3.signed_volume(geo.subdivided(M, Md, L))) == geo.sign_of(mesh3.signed_volume(M))))))).
evidence := sampled(gen.ValidMeshOfDeclaredClass, 500).
```

### REQ-GEO-051 — Midpoint subdivision

- **Statement:** With `SubdivideMode::Midpoint`, each new vertex is `0.5 · (a + b)` of its edge endpoints in f64,
  computed as the component sum `a + b` followed by multiplication by `0.5`. Original vertices are unchanged
  bit-for-bit. Its `VertexMap` entry has the parents and weights of mesh3.md (`(a, ½), (b, ½)`).
- **Priority:** must

#### AC-GEO-051.1 — Midpoints and originals are exact

- **Criterion:** After one midpoint level, every original vertex is bit-identical to its input, and every new vertex
  equals `0.5·(a + b)` by bit pattern (exact), on 500 seeded meshes.
- **Verification:** property
- **Class:** exact

```noema subdivision.midpoint
def subdivision.midpoint :: vec3 -> vec3 -> vec3.
subdivision.midpoint(A, B) := vec3.scale(vec3.add(A, B), 0.5).
```

REQ-GEO-051 in the operations of `vectors-transform.md`: the component sum `a + b`, then multiplication of each component by `0.5` (both exact IEEE operations on `f64`).

```formal
statement := all(M, geo.seeded_mesh,
        all(V, u32,
            holds(V < geo.vertex_count(M))
            => holds(geo.bits(geo.output_vertex(M, V)) == geo.bits(geo.input_vertex(M, V))))
        & all(N, u32,
            holds(N >= geo.vertex_count(M) and N < geo.vertex_count(geo.subdivided(M, Midpoint(), 1)))
            => holds(geo.bits(geo.output_vertex(M, N)) == geo.bits(subdivision.midpoint(geo.edge_parent_a(M, N), geo.edge_parent_b(M, N)))))).
evidence := sampled(gen.SeededMesh, 500).
```

### REQ-GEO-052 — Loop subdivision rules

- **Statement:** With `SubdivideMode::Loop`, every new position is computed from the input mesh only (never from another
  new position) as follows. **Interior edge** `{a, b}` with opposite vertices `c` and `d` in the two adjacent
  triangles: `e = (3/8)(a + b) + (1/8)(c + d)`. **Boundary edge** (count 1): `e = (1/2)(a + b)`. **Interior vertex** `v`
  of valence `n` with neighbours `w_1..w_n`: `v' = (1 − n·β_n) v + β_n Σ w_i`, with
  `β_n = (1/n)(5/8 − (3/8 + (1/4) cos(2π/n))²)` and `cos` from `eidovra_math::trig`. **Boundary vertex** `v` with boundary
  neighbours `b_1` and `b_2`: `v' = (3/4) v + (1/8)(b_1 + b_2)`. The sum over neighbours is a `fixed_tree_reduce` in index
  order (vectors-transform.md, Reductions; contracts §10.5).
- **Priority:** must

#### AC-GEO-052.1 — Regular-valence limit values

- **Criterion:** For a regular interior vertex of valence 6, `β_6 = 1/16` (exact by the formula, approximate in f64
  within `1e-15`). For the unit-circumradius icosahedron (vertices `(0, ±1, ±φ)`, `(±1, ±φ, 0)`, `(±φ, 0, ±1)`
  normalized, `φ = (1+√5)/2`) subdivided once with Loop, the radii are closed-form per vertex orbit and are **not** equal:
  original vertices (valence 5, `β_5 = (13 − √5)/128`) land at radius `r_v = (29 + 9√5)/64 ≈ 0.767572`, and edge vertices land at
  radius `r_e = √((5 + 2√5)/16) ≈ 0.769421`. Each stated radius is checked to `1e-12` absolute against the closed form
  evaluated in binary64 (approximate). The derivation: the valence-5 vertex rule is `(1 − 5β_5 + √5 β_5) v`, using the
  neighbour dot products `1/√5`, and the edge rule uses the dot products `a·b = 1/√5` and `c·d = −1/√5`.
  AC-GEO-052.3 gives the derivation check.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := holds(f64.abs(geo.loop_beta(6) - 1.0 / 16.0) =< 1.0e-15)
    & holds(f64.abs(geo.loop_original_vertex_radius(geo.icosahedron()) - (29.0 + 9.0 * f64.sqrt(5.0)) / 64.0) =< 1.0e-12)
    & holds(f64.abs(geo.loop_edge_vertex_radius(geo.icosahedron()) - f64.sqrt((5.0 + 2.0 * f64.sqrt(5.0)) / 16.0)) =< 1.0e-12)
    & holds(geo.loop_original_vertex_radius(geo.icosahedron()) \== geo.loop_edge_vertex_radius(geo.icosahedron())).
evidence := [concrete, concrete, concrete, concrete].
```

#### AC-GEO-052.2 — Boundary rules on an open grid

- **Criterion:** On an open 4×4 grid patch, the boundary vertex and boundary edge positions after one Loop level equal
  the boundary rule values to `1e-12` absolute (approximate), and interior positions equal the interior rule values to
  `1e-12` (approximate).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(V, u32,
        holds(geo.is_boundary_vertex_of_open_grid(V) or geo.is_boundary_edge_vertex_of_open_grid(V))
        => holds(geo.max_abs_component(v3.sub(geo.loop_output_vertex(geo.open_grid(4, 4), V), geo.boundary_rule_value(geo.open_grid(4, 4), V))) =< 1.0e-12))
    & all(V, u32,
        holds(geo.is_interior_output_vertex_of_open_grid(V))
        => holds(geo.max_abs_component(v3.sub(geo.loop_output_vertex(geo.open_grid(4, 4), V), geo.interior_rule_value(geo.open_grid(4, 4), V))) =< 1.0e-12)).
evidence := [exhaustive, exhaustive].
```

### REQ-GEO-053 — Attribute inheritance under subdivision

- **Statement:** (a) Each child triangle takes the `PartId` of its parent. (b) When `corner_uv` is present, each child
  corner's UV is the combination of the parent's three corner UVs with the child corner's barycentric weights of the table
  in *Algorithm: attribute inheritance*, evaluated in f64 in the fixed order given there. (c) Each level produces a single-level
  `VertexMap` (at most two parents, REQ-GEO-038), as stated in *Algorithm: attribute inheritance*: original vertices map to themselves with weight 1; each new edge vertex
  maps to its edge's two endpoints with weight `½` each. Subdivision does not compute skin data; RIG applies the map to
  `SkinWeights` (ADR-0308).
- **Priority:** must

#### AC-GEO-052.3 — Loop vertex rules reproduce the closed forms

- **Criterion:** For the icosahedron of AC-GEO-052.1, the Loop update of an original vertex equals `r_v` times its direction
  (within `1e-12`) and each edge vertex equals `r_e` times its direction (within `1e-12`), with `r_v` and `r_e` the closed forms
  of AC-GEO-052.1 (approximate). Both closed forms are evaluated in binary64 with `√5` from IEEE `sqrt`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(V, u32,
        holds(V < geo.vertex_count(geo.icosahedron()))
        => holds(geo.max_abs_component(v3.sub(geo.loop_output_vertex(geo.icosahedron(), V), v3.scale(geo.vertex_direction(geo.icosahedron(), V), (29.0 + 9.0 * f64.sqrt(5.0)) / 64.0))) =< 1.0e-12))
    & all(N, u32,
        holds(geo.is_edge_vertex_of_icosahedron_subdivision(N))
        => holds(geo.max_abs_component(v3.sub(geo.loop_output_vertex(geo.icosahedron(), N), v3.scale(geo.output_vertex_direction(geo.icosahedron(), N), f64.sqrt((5.0 + 2.0 * f64.sqrt(5.0)) / 16.0)))) =< 1.0e-12)).
evidence := [exhaustive, exhaustive].
```

#### AC-GEO-053.1 — UV and part inheritance are exact

- **Criterion:** For 500 seeded meshes with random corner UVs and parts, after one level every child triangle's part
  equals its parent's (exact), and every child corner UV equals the parent barycentric combination computed with the same
  formula (exact by bit pattern).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.seeded_mesh_with_random_uv_and_parts, all(Md, geo.subdivide_mode,
        all(T, u32,
            holds(T < geo.triangle_count(geo.subdivided(M, Md, 1)))
            => (holds(geo.part_of(geo.subdivided(M, Md, 1), T) == geo.part_of(M, geo.parent_triangle(M, T)))))
        & all(K, u32,
            holds(K < 3 * geo.triangle_count(geo.subdivided(M, Md, 1)))
            => holds(geo.bits(geo.output_corner_uv(M, K)) == geo.bits(geo.parent_barycentric_corner_uv(M, K)))))).
evidence := sampled(gen.SeededMeshWithRandomUvAndParts, 500).
```

#### AC-GEO-053.2 — The vertex map follows the edges

- **Criterion:** For 500 seeded meshes and one Loop or midpoint level, `origin[i] = [(i, 1.0)]` for every original vertex
  `i < V` (exact), and for every new edge vertex the two parents are the endpoints of its edge with weight `½` each (exact).
  The map passes REQ-GEO-038.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.seeded_mesh, all(Md, geo.subdivide_mode,
        all(I, u32,
            holds(I < geo.vertex_count(M))
            => holds(geo.origin(geo.level_map(M, Md, 1), I) == [geo.parent_weight_pair(I, 1.0)]))
        & all(N, u32,
            holds(geo.is_new_edge_vertex(M, N))
            => holds(geo.origin(geo.level_map(M, Md, 1), N) == [geo.parent_weight_pair(geo.edge_low_endpoint(M, N), 0.5), geo.parent_weight_pair(geo.edge_high_endpoint(M, N), 0.5)]))
        & holds(geo.vertex_map_valid(geo.level_map(M, Md, 1))))).
evidence := sampled(gen.SeededMesh, 500).
```

### REQ-GEO-054 — Subdivision limits and preconditions

- **Statement:** Subdivision requires a mesh that passes REQ-GEO-030 to REQ-GEO-032 for its class; otherwise the mesh's
  first violation is returned. `levels` is in `[1, MAX_SUBDIVIDE_LEVELS]`. The predicted result size is computed before
  work starts: if the predicted triangle count exceeds `MAX_MESH_TRIANGLES` or the predicted vertex count exceeds
  `MAX_MESH_VERTICES`, the call returns `err:geometry.limit_exceeded` with no partial output. For Loop subdivision, every
  interior vertex must have valence at least `LOOP_VALENCE_MIN` and every boundary vertex must have exactly two boundary
  neighbours; otherwise `err:geometry.pinched_vertex`.
- **Priority:** must

#### AC-GEO-054.2 — Level maps form a valid chain

- **Criterion:** For 500 seeded meshes and levels 1 to 4, `level_maps` has exactly `levels` entries (exact), each entry passes
  REQ-GEO-038 (every entry has at most two parents, exact), and `level_maps[l].new_count == level_maps[l+1].old_count`
  (exact). The composed parent count of any final vertex, computed by expanding the chain, is at most `2^levels` (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.seeded_mesh, all(L, u8,
        holds(1 =< L and L =< 4)
        => (holds(array.len(geo.level_maps(M, L)) == L)
            & all(E, u8, holds(E < L) => (holds(geo.vertex_map_valid(geo.level_map_entry(M, L, E))) & holds(geo.max_parent_count(geo.level_map_entry(M, L, E)) =< 2)))
            & all(E, u8, holds(E + 1 < L) => holds(geo.map_new_count(geo.level_map_entry(M, L, E)) == geo.map_old_count(geo.level_map_entry(M, L, E + 1))))
            & all(V, u32,
                holds(V < geo.vertex_count(geo.subdivided(M, Loop(), L)))
                => holds(geo.composed_parent_count(M, L, V) =< f64.pow(2.0, L)))))).
evidence := sampled(gen.SeededMesh, 500).
```

#### AC-GEO-054.3 — Composed parent bound at levels 3 and 4

- **Criterion:** For 500 seeded meshes at `levels = 3` and `levels = 4`, expanding the chain of `level_maps` gives, for
  every final vertex, at most `2^levels` distinct original parents (at most 8 at level 3 and 16 at level 4, exact on the
  count). The expanded weights of each final vertex are finite, in `[0, 1]`, and sum to 1 within `GEO_EPS_WEIGHT`
  (approximate). The count bound is the only bound on the composed form; RIG reduces the parents to its own bone limit
  by the rule of rulings-r1 R6.8 (keep the four largest weights, ties by smaller bone id, then renormalize).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(M, geo.seeded_mesh, all(L, u8,
        holds(L == 3 or L == 4)
        => all(V, u32,
            holds(V < geo.vertex_count(geo.subdivided(M, Loop(), L)))
            => (holds(geo.composed_parent_count(M, L, V) =< f64.pow(2.0, L))
                & all(W, u32,
                    holds(W < geo.composed_parent_count(M, L, V))
                    => (holds(f64.finite(geo.expanded_weight(M, L, V, W))) & holds(0.0 =< geo.expanded_weight(M, L, V, W) and geo.expanded_weight(M, L, V, W) =< 1.0)))
                & holds(f64.abs(geo.expanded_weight_sum(M, L, V) - 1.0) =< limit.geo_eps_weight))))).
evidence := sampled(gen.SeededMesh, 500).
```

#### AC-GEO-054.1 — Predicted size equals actual size

- **Criterion:** For 500 seeded meshes and levels 1 to 4, the predicted counts (formulas of AC-GEO-050.1) equal the
  actual counts (exact), and inputs whose predicted counts exceed the limits return `err:geometry.limit_exceeded`
  (exact). `levels` of `0` or `5` return `err:geometry.parameter_out_of_range`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.seeded_mesh, all(L, u8,
        holds(1 =< L and L =< 4)
        => ((holds((\+ geo.predicted_counts_exceed_limits(M, L)))
            => (holds(geo.triangle_count(geo.subdivided(M, Loop(), L)) == subdivision.triangles_after(geo.triangle_count(M), L))
                & holds(geo.edge_count(geo.subdivided(M, Loop(), L)) == subdivision.edges_after(geo.edge_count(M), geo.triangle_count(M), L))
                & holds(geo.vertex_count(geo.subdivided(M, Loop(), L)) == subdivision.vertices_after(geo.vertex_count(M), geo.edge_count(M), geo.triangle_count(M), L))))
            & (holds(geo.predicted_counts_exceed_limits(M, L)) => holds(geo.subdivide_result(M, L) == Err("geometry.limit_exceeded"))))))
    & all(M, mesh3, holds(geo.subdivide_result(M, 0) == Err("geometry.parameter_out_of_range")) & holds(geo.subdivide_result(M, 5) == Err("geometry.parameter_out_of_range"))).
evidence := [sampled(gen.SeededMesh, 500), universal].
```

## Algorithm: attribute inheritance

For a parent triangle `(a, b, c)` with corner UVs `U_a, U_b, U_c` (when present), the four children are generated in the
order of REQ-GEO-050 with these corner UVs (each child corner is a combination of parent corners, written as
`(α, β, γ)` weights summing to 1):

| Child | Corner 0 | Corner 1 | Corner 2 |
|---|---|---|---|
| `(a, e_ab, e_ca)` | `(1,0,0)` | `(½,½,0)` | `(½,0,½)` |
| `(e_ab, b, e_bc)` | `(½,½,0)` | `(0,1,0)` | `(0,½,½)` |
| `(e_bc, c, e_ca)` | `(0,½,½)` | `(0,0,1)` | `(½,0,½)` |
| `(e_ab, e_bc, e_ca)` | `(½,½,0)` | `(0,½,½)` | `(½,0,½)` |

The UV of a child corner is `α U_a + β U_b + γ U_c`, evaluated in that order with `+` and `×` (the zero-weight terms are
included so that the expression is fixed). Each child takes the part of its parent.

The `VertexMap` of one level: `origin` for an original vertex `i` is `[(i, 1.0)]`; for an edge vertex `e_xy` it is
`[(min(x,y), 0.5), (max(x,y), 0.5)]`. `removed` is empty.

## Algorithm: Loop subdivision

1. Build the edge table of REQ-GEO-032 (undirected edges with their one or two incident triangles and the opposite
   vertices).
2. Classify each vertex as interior or boundary (any incident boundary edge makes it boundary); compute the valence and,
   for boundary vertices, the two boundary neighbours (ascending index order breaks ties; a vertex with other than two
   boundary neighbours is `pinched_vertex`).
3. Compute the new position of every edge vertex (REQ-GEO-052 edge rules) and of every original vertex (vertex rules),
   using the input positions only.
4. Assign new vertex indices: original vertices keep their index `0..V`; edge vertices get `V..V+E` in ascending order of
   their edge key `(min, max)`.
5. Emit the four children per triangle (REQ-GEO-050) in triangle index order, with the attributes of REQ-GEO-053.
6. For `levels > 1`, repeat from step 1 on the result and emit one single-level `VertexMap` per level into `level_maps`
   (ADR-0314). The composed parent list is not computed: a level-`L` vertex can have up to `2^L` original parents, which
   would violate REQ-GEO-038, so the chain of maps is the representation. Consumers expand the chain when they need the
   composed parents: weights multiply along each path and are summed per parent index, sorted ascending (AC-GEO-054.3).

Determinism: every loop runs in index order, and every sum over neighbours or triangles is a `fixed_tree_reduce` in index
order (contracts §10.5). Complexity `O(T + E)` per level.

## Mathematical semantics

- Loop's rules produce the limit of the refinement of a control mesh with uniform valence; with irregular valence the
  limit is C² except at extraordinary vertices, where it is C¹ (Loop 1987; Loop's thesis, see `index.md` References).
- The Loop weight `β_n` is the original formula of Loop (1987). The simplified weights `3/(8n)` for `n > 3` and `3/16`
  for `n = 3` are not used; `β_3` by the formula equals `3/16`, and the simplification for `n > 3` differs from the
  formula.

## Invariants

### INV-GEO-050 — Subdivision preserves validity

- **Statement:** The output of subdivision satisfies the validity rules of its input's class.
- **Verification:** property

```formal
statement := all(M, geo.valid_mesh_of_declared_class, all(Md, geo.subdivide_mode, all(L, u8,
        holds(1 =< L and L =< 4) => holds(geo.valid_as(geo.subdivided(M, Md, L), geo.mesh_class(M)))))).
evidence := universal.
```

### INV-GEO-051 — Original vertex indices are stable

- **Statement:** Vertices `0..V` of the output are the vertices `0..V` of the input, in the same order, for both modes.
- **Verification:** property

```formal
statement := all(M, mesh3, all(Md, geo.subdivide_mode, all(L, u8, all(I, u32,
        (holds(1 =< L and L =< 4) & holds(I < geo.vertex_count(M)))
        => holds(geo.vertex_at(geo.subdivided(M, Md, L), I) == geo.vertex_at(M, I)))))).
evidence := universal.
```

## Error behaviour

| Case | Code |
|---|---|
| Invalid input mesh | the first code of REQ-GEO-030 to REQ-GEO-032 |
| Levels outside `[1, 4]` | `err:geometry.parameter_out_of_range` |
| Predicted size over limit | `err:geometry.limit_exceeded` |
| Boundary or interior vertex with unsupported neighbourhood under Loop | `err:geometry.pinched_vertex` |

## Edge cases

- A tetrahedron subdivided with Loop: all vertices have valence 3; `β_3 = 3/16` by the formula with `cos(2π/3) = −½`.
- Open mesh with one triangle: all three edges are boundary; the boundary rules apply to all vertices.
- Mesh with a vertex of valence 1 (a spike): not produced by any valid `Surface` (the fan must be a single chain), so it is
  rejected by REQ-GEO-032 before subdivision.
- Subdividing a mesh whose parts differ across an edge: edge vertices are shared across parts, and each child takes its own
  parent part, so parts remain sharp along the original boundaries.

## Resource constraints

- Triangles after `L` levels: `T·4^L`. At `L = 4` and `T = 131 072`, the result has `33 554 432` triangles, which exceeds
  `MAX_MESH_TRIANGLES`, so the call returns `err:geometry.limit_exceeded`. The largest accepted input for `L = 4` has
  `T ≤ 2 097 152 / 256 = 8 192` triangles.
- Working memory: the edge table (`3T` entries), the output, and the `L` level maps (at most `2` parent entries per new
  vertex in each map).

## Platform considerations

`cos` in `β_n` comes from `eidovra_math::trig`, a Noema definition (ADR-0015). Results are bit-identical across targets.

## Security considerations

The input mesh is validated before any allocation; predicted sizes are checked before output allocation (REQ-GEO-054).

## Interaction behaviour

Subdivision is exposed as `geometry.subdivide` (`commands.md`). The viewport preview of Loop-subdivided meshes is computed
by the same function, submitted as `geometry.submit_job` wrapping `geometry.subdivide`, which runs as a
`GeometryJob::Command` (commands.md §5, contracts §14), not by a GPU approximation, so preview and export agree. The
command path refuses results above `MAX_COMMAND_GEOMETRY_TRIANGLES` (commands.md) and such edits run as that job.

## Testing requirements

Tests TEST-GEO-050 to TEST-GEO-054 are specified in `tests.md`; AC-GEO-054.3 is covered by TEST-GEO-054.

## Explicit non-responsibilities

- Catmull–Clark and other quad-based schemes are not provided (ADR-0302).
- Adaptive (crease-aware or feature-preserving) subdivision is not provided; the boundary rules are the only special case.
- Limit-surface evaluation at arbitrary parameters is not provided.
- Skin influence merging for new vertices is not performed here; it is RIG's operation on the `VertexMap` (ADR-0308).
