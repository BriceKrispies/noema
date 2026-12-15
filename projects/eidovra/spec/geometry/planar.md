# Planar geometry: polygons, planar triangle meshes

Planar geometry is two-dimensional geometry in the owning node's object space. Its coordinates are
metres in the XY plane of the node (contracts §7.2), not raster pixels. Planar geometry is used for
outlines, silhouettes, extrusion profiles and flat parts. Volumetric geometry is in `mesh3.md`. Planar
polylines are `Polyline2` (`curves.md`, ADR-0309); this file adds no second polyline type.

## Definitions

### type:Polygon

- **Owner:** GEO

A planar region bounded by one outer ring and zero or more hole rings. Rings are simple closed
loops of vertices; the closing edge from the last vertex to the first is implicit and must not be
repeated.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Polygon {
    pub outer: Vec<Vec2>,        // CCW (positive signed area) once normalized; len >= CLOSED_LOOP_POINTS_MIN
    pub holes: Vec<Vec<Vec2>>,   // each CW (negative signed area) once normalized; len >= CLOSED_LOOP_POINTS_MIN
}

pub const MAX_POLYGON_VERTICES: usize = 1_024;        // summed over outer and holes
pub const MAX_TRIANGULATION_VERTICES: usize = 1_024;  // job form (GeometryJob::Triangulate)
pub const TRIANGULATION_COMMAND_MAX: usize = 256;     // synchronous command path
pub const MAX_HOLES: usize = 256;
```

Signed area of a ring `r = (r_0 … r_{n−1})` is computed relative to its first vertex `r_0` (translation-relative
evaluation, ADR-0312). With `d_i = r_i − r_0`:

`A(r) = ½ Σ_{i=1}^{n−2} (d_i × d_{i+1})`, where `a × b = a.x·b.y − b.x·a.y`.

The sum is a `fixed_tree_reduce` over the terms in index order (vectors-transform.md, Reductions; contracts §10.5). Positive `A` is counter-clockwise (CCW) in
a y-up coordinate system. The subtraction `d_i = r_i − r_0` has relative error at most `u = 2^-53` (IEEE
rounding of one subtraction), so the computed `Â` satisfies `|Â − A| ≤ 4u · (n−2) · D²`, where
`D = max_i |d_i|` is the ring's extent about `r_0`. The bound depends on the extent of the ring, not on the
coordinate magnitude, so a 1 mm ring at `x = 999 999 m` has the same error as one at the origin.

```noema planar.signed_area
def planar.cross :: vec2 -> vec2 -> f64.
planar.cross(A, B) := vec2.x(A) * vec2.y(B) - vec2.x(B) * vec2.y(A).
def planar.d :: array(vec2) -> u64 -> vec2.
planar.d(R, I) := vec2.sub(array.get(R, I), array.get(R, 0)).
def planar.area_term :: array(vec2) -> u64 -> f64.
planar.area_term(R, K) := planar.cross(planar.d(R, K + 1), planar.d(R, K + 2)).
def planar.signed_area :: array(vec2) -> f64.
planar.signed_area(R) := 0.5 * math.fixed_tree_reduce(f64.add, array.tabulate(array.len(R) - 2, planar.area_term(R))).
def planar.orient :: vec2 -> vec2 -> vec2 -> f64.
planar.orient(A, B, C) := planar.cross(vec2.sub(B, A), vec2.sub(C, A)).
def planar.orient_sign :: f64 -> i8.
planar.orient_sign(O) := ( O > limit.geo_eps_area -> 1 ; O < -limit.geo_eps_area -> -1 ; 0 ).
```

The block states `A(r)` and `orient` above in the `f64` operations of `vectors-transform.md`: `a x b` is `a.x*b.y - b.x*a.y`, each term `K = i - 1` of the sum is `d_{K+1} x d_{K+2}` for `K = 0..n-3`, the sum is a `fixed_tree_reduce` in index order, and `A` is one half of the sum (the factor applies once, after the reduction). The domain is a ring of `n >= CLOSED_LOOP_POINTS_MIN` vertices (`limit.geo_closed_loop_points_min`). The sign of `orient` classifies against `GEO_EPS_AREA` as in the *Predicates* below.

Reference scale of `GEO_EPS_AREA` (tolerances.md; rulings-r1 DEF-GEO-R1-004). The degeneracy test `|Â| ≤ GEO_EPS_AREA`
and the orientation predicate are stated on these translation-relative values. The exact reference of a criterion is the
rational signed area of the stored binary64 vertices. For `n ≤ 1024` and `D ≤ 1e-3 m` the bound `4u(n−2)D²` is at most
`4.6e-19 m²`, below `GEO_EPS_AREA`, so the test is exact for such rings. For larger rings the values within `4u(n−2)D²`
of `GEO_EPS_AREA` form the rounding band, and a ring whose exact area lies in that band may be classified either way.

### type:Mesh2

- **Owner:** GEO

Indexed planar triangle mesh. Produced by triangulation of a `Polygon`, and also usable as a planar
component of an asset.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Mesh2 {
    pub positions: Vec<Vec2>,     // len V; every position is referenced by a triangle (REQ-GEO-016)
    pub triangles: Vec<[u32; 3]>, // len T; indices < V; CCW
    pub parts: Vec<PartId>,       // len T; see mesh3.md
}
```

### Predicates

All predicates are arithmetic on differences (`+ − × ÷` and comparisons; contracts §10.2).

- **Orientation** `orient(a, b, c) = (b − a) × (c − a)` (a signed area ×2 in m², computed on differences).
  Its sign is `+` when `orient > GEO_EPS_AREA`, `−` when `orient < −GEO_EPS_AREA`, and zero otherwise.
  The rounding error of `orient` is at most `4u · |b − a| · |c − a|`, so the classification is exact whenever
  the magnitude exceeds that bound; values inside the band `GEO_EPS_AREA` are treated as zero by definition.
- **Closed triangle containment** for a CCW triangle `(a, b, c)`: a point `q` lies in the closed triangle iff
  `orient(a, b, q) ≥ −GEO_EPS_AREA`, `orient(b, c, q) ≥ −GEO_EPS_AREA` and `orient(c, a, q) ≥ −GEO_EPS_AREA`.
- **Segment touching**: Algorithm: segment touching (below).

## Requirements

### REQ-GEO-010 — Polyline validity

- **Statement:** A `Polyline2` is valid when it has at least two points (three when closed), every point is finite
  and within `GEO_COORD_LIMIT`, and no two consecutive points (including the closing pair for a closed polyline) are
  closer than `GEO_EPS_POS`. Self-intersection is permitted for polylines. The rules are those of `curves.md`
  REQ-GEO-020; this requirement restates them for the planar use.
- **Priority:** must

#### AC-GEO-010.1 — Polyline validity is exact

- **Criterion:** `validate` returns `Ok` exactly for polylines meeting the stated conditions on an exhaustive set of
  point counts 0 to 4 and of consecutive-distance cases `0`, `1e-10`, `1e-9`, `2e-9`. Failure returns
  `err:geometry.curve_invalid`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, geo.polyline_closure, all(N, u64, all(D, f64,
        (holds(N =< 4) & holds(D == 0.0 or D == 1.0e-10 or D == 1.0e-9 or D == 2.0e-9))
        => holds(geo.polyline_validate_shape(C, N, D)
                 == ( N >= geo.polyline_min_points(C) and D > limit.geo_eps_pos -> Ok() ; Err("geometry.curve_invalid") ))))).
evidence := exhaustive.
```

### REQ-GEO-011 — Polygon validity

- **Statement:** A `Polygon` is valid when all of the following hold, checked on its normalized form (REQ-GEO-012 is
  applied first, see the pipeline below). (a) Each ring has at least `CLOSED_LOOP_POINTS_MIN` vertices. (b) The outer ring has signed
  area `A > GEO_EPS_AREA` and each hole has `A < −GEO_EPS_AREA`, with `A` as defined in *Definitions*. (c) No two
  edges of the polygon, taken over all rings, touch or intersect, except adjacent edges of one ring, which share
  exactly their common vertex and do not fold back (Algorithm: segment touching). (d) Every hole vertex lies strictly
  inside the outer ring, at distance greater than `GEO_EPS_POS` from its boundary, and holes are pairwise separated
  by more than `GEO_EPS_POS`. (e) The total vertex count is at most `MAX_POLYGON_VERTICES` and the hole count at most
  `MAX_HOLES`. Checks (e), then (a), then (b), then (c) and (d) run in that order, so limits are checked before any
  pairwise work.
- **Priority:** must

**Pipeline.** A payload is first normalized (REQ-GEO-012) and then validated. Normalization removes duplicate
vertices and reverses rings to the required orientation, so reversed rings are accepted and stored normalized;
only a ring whose unsigned area is at most `GEO_EPS_AREA` (or a ring with fewer than `CLOSED_LOOP_POINTS_MIN` vertices
after duplicate removal) is rejected.

#### AC-GEO-011.1 — Each validity condition has a distinct typed error

- **Criterion:** A test corpus of 40 polygons, one per failure mode, yields exactly the error code shown: fewer than
  three vertices after duplicate removal → `err:geometry.polygon_invalid`; zero area (`|A| ≤ GEO_EPS_AREA`) →
  `err:geometry.polygon_invalid`; crossing or touching edges → `err:geometry.polygon_self_intersection`; hole outside,
  touching or closer than `GEO_EPS_POS` to the outer ring, or two holes not separated → `err:geometry.hole_not_contained`;
  limit exceeded → `err:geometry.limit_exceeded`. A valid polygon with eight holes returns `Ok`. A polygon with reversed
  rings (no other defect) returns `Ok` and is stored in normalized orientation (exact).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, geo.corpus_polygon_40,
        (holds(geo.failure_class(P) == FewVertices() or geo.failure_class(P) == ZeroArea()) => holds(geo.polygon_validate(P) == Err("geometry.polygon_invalid")))
        & (holds(geo.failure_class(P) == CrossingOrTouching()) => holds(geo.polygon_validate(P) == Err("geometry.polygon_self_intersection")))
        & (holds(geo.failure_class(P) == HoleNotContained()) => holds(geo.polygon_validate(P) == Err("geometry.hole_not_contained")))
        & (holds(geo.failure_class(P) == LimitExceeded()) => holds(geo.polygon_validate(P) == Err("geometry.limit_exceeded"))))
    & holds(geo.polygon_validate(geo.valid_polygon_with_holes(8)) == Ok())
    & holds(geo.polygon_validate(geo.polygon_with_reversed_rings()) == Ok()
            and geo.normalize(geo.polygon_with_reversed_rings()) == geo.stored_polygon(geo.polygon_with_reversed_rings())).
evidence := [exhaustive, concrete, concrete].
```

#### AC-GEO-011.2 — Orientation is invariant under translation

- **Criterion:** A 1 mm square and a 1 mm square with one hole of 0.4 mm, each reversed in one ring, are normalized
  and validated at offsets `(0, 0)`, `(1e3, −1e3)` and `(999 999, 999 999)` m (so that every coordinate stays within
  `GEO_COORD_LIMIT`). The orientation signs, the validity result and the normalized vertex order are identical at all
  three offsets (exact). For each offset, the computed signed area of each ring differs from the rational signed area
  of that ring's stored binary64 vertices by at most `4u(n−2)D²` (approximate; `n` the ring's vertex count, `D` its
  extent about its first vertex, which is 1e-3 m for the 1 mm square). The exact reference is taken from the stored
  vertices and not from the offset-0 value, because binary64 coordinates near `999 999 m` are rounded by about
  `1.2e-10 m`, which changes the input area far more than `4u(n−2)D²`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, geo.mm_polygon_kind, all(O, geo.translation_offset_2d,
        holds(geo.orientation_signs(geo.translated_polygon(S, O)) == geo.orientation_signs(geo.translated_polygon(S, geo.zero_offset())))
        & holds(geo.polygon_validate(geo.translated_polygon(S, O)) == geo.polygon_validate(geo.translated_polygon(S, geo.zero_offset())))
        & holds(geo.normalized_vertex_order(geo.translated_polygon(S, O)) == geo.normalized_vertex_order(geo.translated_polygon(S, geo.zero_offset())))
        & all(R, u32,
            holds(R < geo.ring_count(geo.translated_polygon(S, O)))
            => holds(f64.abs(geo.computed_signed_area(geo.translated_polygon(S, O), R) - geo.rational_signed_area_of_stored_vertices(geo.translated_polygon(S, O), R))
                     =< 4.0 * (1.0 / 9007199254740992.0) * f64.of_int(geo.ring_vertex_count(geo.translated_polygon(S, O), R) - 2)
                        * geo.ring_extent_about_first_vertex(geo.translated_polygon(S, O), R) * geo.ring_extent_about_first_vertex(geo.translated_polygon(S, O), R))))).
evidence := exhaustive.
```

### REQ-GEO-012 — Polygon normalization

- **Statement:** `Polygon::normalize` returns a polygon with the same region, in canonical form: consecutive duplicate
  vertices (distance `≤ GEO_EPS_POS`, including the wrap-around pair) are removed, keeping the first occurrence; the
  outer ring is reversed if its signed area is negative; each hole is reversed if its signed area is positive; the
  vertex order within each ring is otherwise unchanged. Normalization never removes collinear vertices and never moves
  a vertex.
- **Priority:** must

#### AC-GEO-012.1 — Normalization preserves region and is idempotent

- **Criterion:** For 10 000 seeded valid polygons with injected duplicates and reversed rings, `normalize` (a) yields
  orientation signs as stated, (b) changes the signed area by at most `1e-12 · area + GEO_EPS_AREA` (approximate), and
  (c) applied twice returns a value bit-identical to applying it once (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, geo.valid_polygon_with_defects,
        holds(geo.outer_signed_area(geo.normalize(P)) > 0.0)
        & all(H, u32, holds(H < geo.hole_count(geo.normalize(P))) => holds(geo.hole_signed_area(geo.normalize(P), H) < 0.0))
        & holds(f64.abs(geo.region_area(geo.normalize(P)) - geo.region_area(P)) =< 1.0e-12 * geo.region_area(P) + limit.geo_eps_area)
        & holds(geo.canonical_bits(geo.normalize(geo.normalize(P))) == geo.canonical_bits(geo.normalize(P)))).
evidence := sampled(gen.ValidPolygonWithDefects, 10000).
```

### REQ-GEO-013 — Edge intersection predicate

- **Statement:** Two closed segments `[a,b]` and `[c,d]` are *touching* when their distance is at most `GEO_EPS_POS`,
  computed by Algorithm: segment touching. For non-adjacent edges, touching is invalid. For adjacent edges (sharing
  vertex `v`), the segments are valid only if the non-shared endpoint of each lies farther than `GEO_EPS_POS` from the
  other segment (no overlap, no fold-back).
- **Priority:** must

#### AC-GEO-013.1 — Predicate matches the reference

- **Criterion:** On 100 000 seeded segment pairs, with coordinates taken as the binary64 values nearest to `k · 1e-9`
  for integers `k` with `|k · 1e-9| ≤ 1`, plus random binary64 pairs, the predicate's result equals the reference
  computed in exact rational arithmetic over those binary64 values (each binary64 value is a dyadic rational, so the
  reference is exact). Pairs whose exact distance lies within `[0.5·GEO_EPS_POS, 2·GEO_EPS_POS]` are excluded from the
  count and reported separately. The reference is the same formula as Algorithm: segment touching evaluated in
  rational arithmetic, so its values are exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, geo.segment_pair_case,
        (holds(geo.exact_segment_distance(S) < 0.5 * limit.geo_eps_pos or geo.exact_segment_distance(S) > 2.0 * limit.geo_eps_pos))
        => holds(geo.touching_predicate(S) == geo.touching_exact_rational(S))).
evidence := sampled(gen.SegmentPairCase, 100000).
```

### REQ-GEO-014 — Triangulation by ear clipping with hole bridging

- **Statement:** A valid `Polygon` with `N ≤ TRIANGULATION_COMMAND_MAX` total vertices is triangulated into a `Mesh2`
  by Algorithm: triangulate, through `cmd:geometry.triangulate` (commands.md §3), which stores the `Mesh2` as the node's
  `Planar` value. A valid polygon with `TRIANGULATION_COMMAND_MAX < N ≤ MAX_TRIANGULATION_VERTICES` is triangulated only by
  `geometry.submit_job` wrapping `geometry.triangulate`, which runs `GeometryJob::Triangulate` (commands.md §5) and commits the
  same `Mesh2` under the base-revision rule of ADR-0139. `geometry.triangulate` returns `err:geometry.limit_exceeded`
  (limit `TRIANGULATION_COMMAND_MAX`) for a larger polygon. The method is ear clipping (ADR-0301) with bridge edges that merge each hole into
  the outer ring (ADR-0310).
- **Priority:** must

#### AC-GEO-014.1 — Output count and orientation

- **Criterion:** For a polygon with `N` total vertices, `h` holes and `c` collinear vertices removed in step 5 of the
  algorithm, the output has exactly `N + 2h − 2 − c` triangles. Every triangle has area `> GEO_EPS_AREA` and is CCW
  (exact). The sum of triangle areas equals the polygon area within `1e-12 · area + GEO_EPS_AREA` m² (approximate).
  Verified on 10 000 seeded polygons with up to 64 vertices and 4 holes.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, geo.triangulation_polygon_case,
        holds(geo.mesh2_triangle_count(geo.triangulate(P)) == planar.vertex_total(P) + 2 * geo.hole_count(P) - 2 - geo.collinear_removed(P))
        & all(T, u32,
            holds(T < geo.mesh2_triangle_count(geo.triangulate(P)))
            => (holds(geo.mesh2_triangle_area(geo.triangulate(P), T) > limit.geo_eps_area) & holds(geo.mesh2_triangle_is_ccw(geo.triangulate(P), T))))
        & holds(f64.abs(geo.mesh2_area_sum(geo.triangulate(P)) - geo.region_area(P)) =< 1.0e-12 * geo.region_area(P) + limit.geo_eps_area)).
evidence := sampled(gen.TriangulationPolygonCase, 10000).
```

#### AC-GEO-014.2 — Output is deterministic

- **Criterion:** Triangulating the same polygon twice, in one process and across native and wasm32 builds, produces
  byte-identical `Mesh2` encodings (postcard, contracts §15).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [valid_polygon, triangulated_twice_in_one_process, native_and_wasm32_builds].
reference := mesh2_postcard_encoding_of_first_run.
tolerance := exact.
expect := [bytes_equal(second_run_encoding, mesh2_postcard_encoding_of_first_run) == true, bytes_equal(wasm32_encoding, native_encoding) == true].
```

#### AC-GEO-014.3 — The output is a partition at the tolerance scale

- **Criterion:** On 2 000 seeded polygons whose vertices are perturbed by offsets of `GEO_EPS_POS`, `2·GEO_EPS_POS` and
  `10·GEO_EPS_POS` from collinear and near-coincident positions, the output triangles have pairwise disjoint interiors
  and their union equals the polygon region (INV-GEO-011). Pairwise disjointness is checked by the closed-triangle
  containment predicate on the centroids of the other triangles (exact on the result of the predicate).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, geo.perturbed_polygon_case,
        all(T, u32, all(U, u32,
            (holds(T < geo.mesh2_triangle_count(geo.triangulate(P))) & holds(U < geo.mesh2_triangle_count(geo.triangulate(P))) & holds(T \== U))
            => holds((\+ geo.closed_triangle_contains(geo.mesh2_triangle(geo.triangulate(P), T), geo.mesh2_centroid(geo.triangulate(P), U))))))
        & holds(geo.union_of_triangles(geo.triangulate(P)) == geo.polygon_region(P))).
evidence := sampled(gen.PerturbedPolygonCase, 2000).
```

#### AC-GEO-014.4 — Counted units of the triangulation job

- **Criterion:** On `WL-GEO-TRI` (`workloads.md` §3, a strictly convex, counter-clockwise polygon of 1 024 vertices, output 1 022
  triangles), the `Triangulate` job reports 1 024 `orient` units and 1 045 504 containment units in step 4, 1 046 528 units in
  total for that phase (exact), and every step of the job reports at most `JOB_STEP_BUDGET_UNITS` = 1 048 576 units (exact).
  For 1 000 seeded polygons of up to 64 vertices and 4 holes, the units summed over the job's steps equal the number of predicate
  calls made by an instrumented run of the algorithm (exact).
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-GEO-TRI".
unit := "job_step_unit".
threshold := at_most(1048576).
expect := [step4_orient_units == 1024, step4_containment_units == 1045504, phase_total_units == 1046528, max(step_units) =< 1048576, seeded_polygons_units_equal_instrumented_predicate_calls(1000) == true].
```

### REQ-GEO-015 — Triangulation failure is typed

- **Statement:** Triangulation of an invalid polygon fails with `err:geometry.polygon_invalid` (or the code of the
  failing rule of REQ-GEO-011) before any clipping starts. A failure inside the clipping loop (no ear and no collinear
  vertex available) returns `err:geometry.triangulation_failed`; a valid polygon must never produce it.
- **Priority:** must

#### AC-GEO-015.1 — Invalid input never reaches clipping

- **Criterion:** Each of the 40 invalid polygons of AC-GEO-011.1 returns the same error code from triangulation as from
  validation. A fuzz run of 10 000 mutated polygons (seeded, routine tier; TEST-GEO-015 heavy tier runs 10 000 000)
  produces zero panics and zero `triangulation_failed` results on polygons that pass validation.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(P, geo.corpus_polygon_40,
        holds(geo.triangulate_result(P) == geo.polygon_validate(P)))
    & all(Q, geo.mutated_polygon,
        (holds((\+ geo.panics(geo.triangulate_result(Q))))
         & (holds(geo.polygon_validate(Q) == Ok()) => holds(geo.triangulate_result(Q) \== Err("geometry.triangulation_failed"))))).
evidence := [exhaustive, sampled(gen.MutatedPolygon, 10000)].
```


### REQ-GEO-016 — Mesh2 invariants

- **Statement:** A `Mesh2` is valid when every triangle index is `< V`, no triangle repeats a corner index, no triangle
  has area `≤ GEO_EPS_AREA`, every triangle is CCW, no two triangles have the same vertex set, every vertex is referenced
  by at least one triangle, and `parts` has length `T`. Vertex referencing is required for `Mesh2` as for `Mesh3`
  (mesh3.md REQ-GEO-032).
- **Priority:** must

#### AC-GEO-016.1 — Validation reports every violated condition

- **Criterion:** A corpus of 31 corrupted meshes (one violation each, including index out of range, flipped triangle,
  duplicate triangle, zero-area triangle, length mismatch, and an unreferenced vertex) produces exactly one error with
  the matching code: `err:geometry.index_out_of_range`, `err:geometry.inconsistent_winding`,
  `err:geometry.duplicate_triangle`, `err:geometry.degenerate_triangle`, `err:geometry.attribute_length_mismatch`,
  `err:geometry.vertex_unreferenced`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, geo.corrupted_mesh_31, holds(geo.mesh_error_codes(M) == [geo.injected_violation_code(M)])).
evidence := exhaustive.
```

## Algorithm: triangulate

Input: a valid, normalized `Polygon` `P` with total vertices `N`. Output: a `Mesh2` whose positions are the vertices of `P`
that are referenced by a triangle (outer ring first, then holes in input order, in original relative order) and whose
triangles index them.

1. **Bookkeeping.** Build `ring[k]` as the original index of the k-th vertex, and a `Vec<Vec<u32>>` of rings. Set the
   output `parts` to a single `PartId(0)`.
2. **Hole ordering.** Sort holes by descending maximum `x` of their vertices; ties by ascending hole index. Let `M` be the
   rightmost vertex of the hole: the largest `x`, ties by smallest `y`, then smallest index.
3. **Bridge each hole** into the working outline `W` (initially the outer ring in CCW order):
   a. Cast a ray `r(s) = M + s·(1, 0)` with `s ≥ 0`. An edge `(a, b)` of `W` is crossed when
      `(a.y > M.y) ≠ (b.y > M.y)` (half-open rule). This rule guarantees `a.y ≠ b.y`, so the crossing parameter
      `λ = (M.y − a.y) / (b.y − a.y)` is a division by a non-zero value, and `λ ∈ [0, 1)`. The crossing point is
      `I = a + λ (b − a)`. Only crossings with `I.x ≥ M.x` are candidates.
   b. Choose the candidate with the smallest `I.x`. Ties prefer the edge endpoint with the greater `x`, then the lower
      index. Let `V` be the endpoint of that edge with the greater `x` (ties by lower index).
   c. Check the closed triangle `(M, I, V)` (Predicates, closed triangle containment). If any vertex `R` of `W` other
      than `V` lies in it, set `V` to the reflex vertex `R` minimizing the angle between `(R − M)` and `(1, 0)`, ties by
      lower index, where the angle is ordered by the exact-or-tolerance `orient` predicate.
   d. Splice the hole into `W` at `V`: `…, V, M, hole vertices starting after M and wrapping back to M, M, V, …`, with the
      hole traversed clockwise. The result contains `V` and `M` twice each (weakly simple polygon).
4. **Ear status and clipping.** Store `W` as a circular doubly linked list. Classify vertex `i` with neighbours `p` and
   `n` by `orient(p, i, n)`: convex if positive, reflex if negative, otherwise collinear. Vertex `i` is an *ear* if it is
   convex and no other list vertex `q` other than `p`, `i`, `n` lies in the closed triangle `(p, i, n)` by position,
   where positions coincident with `p`, `i` or `n` are excluded (duplicated bridge vertices).
5. **Loop.** Scan the list from the head in index order. If a collinear vertex exists, remove it without emitting a
   triangle (zero-area removal). Otherwise, if an ear exists, emit triangle `(p, i, n)` mapped to original indices,
   remove `i`, and continue scanning from `p`. If neither exists, return `err:geometry.triangulation_failed`.
6. Stop when three vertices remain; emit the final triangle.
7. **Compaction.** Emitted triangles are CCW by construction. Each ear removal and the final triangle emit one triangle;
   each collinear removal emits none, and the output count is checked against `N + 2h − 2 − c`. Original vertices that no
   emitted triangle references are dropped from `positions`; the remaining vertices keep their original relative order
   and are renumbered, and the triangle indices are remapped (AC-GEO-016.1, DEF-GEO-R1-011 resolution).

Complexity: `O(h·N)` for bridging; the ear search of step 4–5 costs `O(N)` per candidate and the loop emits `N + 2h − 2`
triangles, so the worst case is `O(N³)`, which is about `6.9 × 10¹⁰` candidate tests at `N = 4 096`, and `1.07 × 10⁹`
at `N = 1 024` (estimated from the loop bounds). The typical cost is `O(N²)` because the first ear is usually near the
head. Memory is `O(N)`. The bound is the reason for the two size thresholds: the command path accepts
`N ≤ TRIANGULATION_COMMAND_MAX = 256` (at most `1.7 × 10⁷` candidate tests), and the job form
`GeometryJob::Triangulate` accepts `N ≤ MAX_TRIANGULATION_VERTICES = 1 024` (ADR-0310).

**Counted units.** `GeometryJob::Triangulate` counts the predicate calls of the algorithm (ADR-1085). Each call is one unit:

- each call of `orient`, wherever it is made (the angle comparisons of step 3c, the classification of step 4, and the collinear
  and convexity tests of step 5);
- each closed-triangle containment test of the Predicates section, counted once however many `orient` calls it makes inside,
  for each list vertex `q` examined by the containment check of step 3c or by the ear test of step 4 (a vertex excluded by the
  coincidence rule of step 4 is still examined and counted);
- each edge-crossing test of step 3a, once for each edge of `W` examined by the cast of a hole.

Step 4 runs the ear test only for a convex vertex `i`. A convex vertex therefore costs one `orient` unit and `L − 3` containment
units, where `L` is the number of entries of the list, and a reflex or collinear vertex costs one `orient` unit. Step 5 applies the
same classification and ear test to a candidate when its scan reaches the candidate, against the current list, and counts their
units in the same way. For a convex
polygon of `N` vertices without holes (`L = N`), step 4 reports `N` orient units and `N (N − 3)` containment units; the reference
input `WL-GEO-TRI` (`N = 1 024`) therefore reports 1 046 528 units in step 4.

The phases are bridging (steps 2 and 3), initial classification (step 4) and clipping (steps 5 and 6). Step 7 reports no unit.
A step reports at most `JOB_STEP_BUDGET_UNITS` units of one phase and may end between two predicate calls; the job state records
the scan position and the partial result of the current test. Cancellation (contracts §14) happens between steps.

## Algorithm: segment touching

Inputs: closed segments `[a, b]` and `[c, d]`. Output: whether their distance is at most `GEO_EPS_POS`.

1. If the segments properly cross, the distance is zero: `orient(a, b, c) · orient(a, b, d) < 0` and
   `orient(c, d, a) · orient(c, d, b) < 0`, with each `orient` taken as its tolerance sign (`+`, `−` or zero; a zero sign
   does not count as a proper crossing). Then return touching.
2. Otherwise the distance is the minimum of the four point-to-segment distances `dist(a, [c, d])`, `dist(b, [c, d])`,
   `dist(c, [a, b])` and `dist(d, [a, b])` (point-to-segment as in spatial.md, Algorithm: closest point on a segment).
   Return touching when that minimum is at most `GEO_EPS_POS`.

The result of step 1 and step 2 together is the exact segment distance, so AC-GEO-013.1 applies to it.

## Invariants

### INV-GEO-010 — Polygon rings are simple and disjoint

- **Statement:** A stored `Polygon` in normalized form has no edge pair violating REQ-GEO-011(c) and its holes satisfy
  REQ-GEO-011(d).
- **Verification:** property

```formal
statement := all(P, geo.stored_normalized_polygon,
        all(I, u32, all(J, u32,
            (holds(I < geo.edge_count(P)) & holds(J < geo.edge_count(P)) & holds(I \== J))
            => ((holds(geo.edges_adjacent(P, I, J)) => holds(geo.adjacent_edges_valid(P, I, J)))
                & (holds((\+ geo.edges_adjacent(P, I, J))) => holds((\+ geo.edges_touch(P, I, J)))))))
        & all(H, u32, all(V, u32,
            (holds(H < geo.hole_count(P)) & holds(V < geo.hole_vertex_count(P, H)))
            => (holds(geo.point_strictly_inside_ring(geo.outer_ring(P), geo.hole_vertex(P, H, V)))
                & holds(geo.distance_to_ring_boundary(geo.outer_ring(P), geo.hole_vertex(P, H, V)) > limit.geo_eps_pos))))
        & all(H, u32, all(G, u32,
            (holds(H < geo.hole_count(P)) & holds(G < geo.hole_count(P)) & holds(H \== G))
            => holds(geo.hole_distance(P, H, G) > limit.geo_eps_pos)))).
evidence := universal.
```

### INV-GEO-011 — Triangulation is a partition

- **Statement:** The triangles of a `Mesh2` produced by REQ-GEO-014 have disjoint interiors and their union is the polygon
  region, at the tolerance scale of the predicates (AC-GEO-014.3).
- **Verification:** property

```formal
statement := all(M, geo.mesh2_from_triangulation,
        all(T, u32, all(U, u32,
            (holds(T < geo.mesh2_triangle_count(M)) & holds(U < geo.mesh2_triangle_count(M)) & holds(T \== U))
            => holds(geo.triangle_interiors_disjoint(M, T, U))))
        & holds(geo.union_of_triangles(M) == geo.polygon_region(geo.source_polygon(M)))).
evidence := universal.
```

## Edge cases

| Case | Behaviour |
|---|---|
| Polygon with repeated first vertex as last | Normalization removes the wrap-around duplicate (REQ-GEO-012) |
| Collinear run along the outer ring | Kept by normalization; removed during clipping without a triangle; dropped from `positions` if no triangle references it (step 7) |
| Hole touching the outer ring at one vertex | `err:geometry.hole_not_contained` (REQ-GEO-011(d)) |
| Two holes sharing an edge | `err:geometry.hole_not_contained` |
| Hole vertex within `GEO_EPS_POS` of an outer edge | `err:geometry.hole_not_contained` |
| Polygon with 1 024 vertices and 255 holes | Accepted if total ≤ 1 024; triangulated by the job form only (above 256 vertices) |
| Polygon with more than 1 024 vertices | `err:geometry.limit_exceeded` at validation |

## Resource constraints

- `MAX_POLYGON_VERTICES = 1 024`, `MAX_HOLES = 256`, `TRIANGULATION_COMMAND_MAX = 256`,
  `MAX_TRIANGULATION_VERTICES = 1 024`.
- Validation of the pairwise edge rule (REQ-GEO-011(c)) is `O(E²)` with `E ≤ 1 024` edges, at most `5.2 × 10⁵`
  segment-pair tests, each `O(1)` (about 5 × 10⁵ operations). It runs synchronously on every path.
- Triangulation working memory: one linked list of at most `N + 2h` nodes and one `Vec<[u32;3]>` of at most
  `N + 2h − 2` entries.

## Mathematical semantics

- Signed area by the translation-relative fan formula of *Definitions*, in f64 with fixed index order.
- The predicates are the sign tests of *Predicates*; no other arithmetic decides topology.

## Platform considerations

Pure arithmetic and index manipulation only. The same code runs on native and wasm32 with bit-identical results
(contracts §10.2). No platform calls.

## Security considerations

Polygon input arrives from commands, imports and MCP payloads. Normalization and validation run before any allocation
proportional to input size beyond the input itself, every count is checked against the limits above, and the pairwise
check is bounded by `MAX_POLYGON_VERTICES`. Non-finite coordinates are rejected by REQ-GEO-010 and REQ-GEO-011 before any
arithmetic.

## Interaction behaviour

Polygons are edited through the geometry commands in `commands.md`, not through this file. Viewport display of a polygon
is UI's concern and reads the normalized form only.

## Testing requirements

Test identifiers are defined in `tests.md`: TEST-GEO-010..019 cover the requirements above.

## Explicit non-responsibilities

- Polygon boolean operations (union, difference, intersection) are not provided. Set operations on planar regions are
  performed on raster masks (RAS) or are composed by synthesis (SYN). See ADR-0305.
- Polygon offsetting (inflate/deflate) is not provided in this version.

## References

- Ericson, *Real-Time Collision Detection*, Morgan Kaufmann, 2005 (point and segment distances).
- Eberly, *Triangulation by Ear Clipping*, Geometric Tools, 2008 (ear classification; this file uses the
  `O(N³)` worst-case count derived from the loop bounds, not Eberly's ear cache).
