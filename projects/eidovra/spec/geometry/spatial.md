# Spatial queries: ray casting, closest point, point location and the BVH

The spatial functions answer geometric questions about `Mesh3`, `Polygon`, `Mesh2` and `Polyline` values: which triangle a ray
hits first, where a point lies relative to a polygon, and the nearest point of a mesh, outline or polyline to a given point.
They are pure functions of their inputs. A bounding volume hierarchy (BVH) accelerates ray casting and closest-point queries on
meshes; it is a derived value (contracts §3, `DerivedStore`) and is never authored. A query returns the same answer whether or
not a BVH is present (REQ-GEO-064), so the cache state never changes a result (ADR-0307, ADR-0317).

## Definitions

### type:Ray3

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ray3 {
    pub origin: Vec3,      // metres; |origin| components <= GEO_COORD_LIMIT
    pub direction: Vec3,   // need not be unit length; |direction| >= GEO_EPS_DIR
}
```

### type:RayHit

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RayHit {
    pub t: f64,                  // origin + t * direction is the hit point; t in [0, max_t]
    pub triangle: u32,           // index into Mesh3.triangles
    pub part: PartId,            // Mesh3.parts[triangle]
    pub bary: [f64; 3],          // barycentric weights of corners 0, 1, 2; sum to 1 within GEO_EPS_WEIGHT
}
```

### type:PointLocation

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PointLocation { Inside, Outside, OnBoundary }
```

### type:ClosestParam

- **Owner:** GEO

The location of a closest point on its target. The variant is fixed by the target kind (REQ-GEO-062).

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum ClosestParam {
    /// Mesh3 or Mesh2 triangle: barycentric weights of its corners 0, 1, 2 (sum to 1 within GEO_EPS_WEIGHT).
    Triangle { bary: [f64; 3] },
    /// Polyline, polygon outline: segment parameter t in [0, 1] of the segment `index`.
    Segment { t: f64 },
}
```

### type:ClosestPoint

- **Owner:** GEO

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ClosestPoint {
    pub point: Vec3,           // closest point on the target; z = 0 for planar targets
    pub distance: f64,         // metres, |point − query|, sqrt of the squared sum in index order of components
    pub index: u32,            // triangle index (Mesh3, Mesh2) or segment index (polyline; polygon outline, REQ-GEO-062)
    pub param: ClosestParam,
}
```

### type:Bvh

- **Owner:** GEO

Bounding volume hierarchy over the triangles of one `Mesh3`. Built by the binned surface-area heuristic of ADR-0307 with the depth
rule of ADR-0317.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Bvh {
    pub nodes: Vec<BvhNode>,      // node 0 is the root; len <= 2 * triangle_count - 1
    pub prims: Vec<u32>,          // triangle indices, grouped by leaf in node order
    pub triangle_count: u32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BvhNode {
    pub bounds: Aabb3,            // the exact union of the triangle bounds (not expanded)
    pub kind: BvhKind,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BvhKind {
    /// Triangles `prims[first .. first + count]`. `count` is in `1..=BVH_MAX_LEAF`.
    Leaf { first: u32, count: u32 },
    /// The left child is the next node in the vector (`index + 1`); `right` is the index of the right child.
    Inner { right: u32 },
}

pub const BVH_BINS: usize = 16;
pub const BVH_MAX_LEAF: usize = 4;
pub const BVH_MAX_DEPTH: usize = 64;
pub const BVH_SAH_MAX_DEPTH: usize = 43;      // BVH_MAX_DEPTH − ceil(log2 2^21)
pub const MAX_BVH_TRIANGLES: usize = 1_048_576;
pub const QUERY_BRUTE_FORCE_MAX_TRIANGLES: usize = 64;
```

The `BVH_SAH_MAX_DEPTH` and `QUERY_BRUTE_FORCE_MAX_TRIANGLES` constants are the names of `tolerances.md` §2. The traversal
slack constants are `GEO_EPS_POS` (closest point) and `GEO_BVH_EXPAND` (ray slab test, added to `tolerances.md` §1).

## Requirements

### REQ-GEO-060 — Ray–triangle intersection

- **Statement:** `ray_cast(mesh, ray, max_t)` returns the hit with the smallest `t` in `[0, max_t]`, or `None`. Each triangle
  is tested with the Möller–Trumbore method (Algorithm: ray–triangle), without backface culling. Ties in `t` are resolved by
  the smaller triangle index. `max_t` must be finite and greater than `0`; `ray.direction` must have length at least
  `GEO_EPS_DIR`. Otherwise `err:geometry.ray_invalid`. A non-finite origin or direction component is
  `err:geometry.non_finite_value` (checked before the length test); a finite origin
  component with `|x| > GEO_COORD_LIMIT` is `err:geometry.parameter_out_of_range`.
- **Priority:** must

#### AC-GEO-060.1 — Hit classification matches the reference

- **Criterion:** For 100 000 seeded rays and 1 000 seeded triangles, the hit triangle and `t` equal those of a reference computed
  in exact rational arithmetic on the same f64 inputs, except for rays whose exact `t` or barycentric values lie within `1e-9`
  of a triangle edge or of `t = 0` or `t = max_t`, which are excluded from the count and reported separately (approximate within
  `1e-9` on `t`). Hits on a shared edge of two triangles resolve to the smaller index (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.ray_mesh_case,
        (holds((\+ geo.ray_in_boundary_band(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C), 1.0e-9)))
         => (holds(geo.hit_triangle(geo.ray_cast_of(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C)))
                   == geo.hit_triangle(geo.exact_ray_cast(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C))))
             & holds(f64.abs(geo.hit_t(geo.ray_cast_of(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C)))
                             - geo.hit_t(geo.exact_ray_cast(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C)))) =< 1.0e-9)))
        & (holds(geo.ray_hits_shared_edge(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C)))
           => holds(geo.hit_triangle(geo.ray_cast_of(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C)))
                    == geo.smallest_triangle_on_hit_edge(geo.case_mesh(C), geo.case_ray(C), geo.case_max_t(C))))).
evidence := sampled(gen.RayMeshCase(1000), 100000).
```

#### AC-GEO-060.2 — Invalid rays are rejected

- **Criterion:** A direction of length `0`, `GEO_EPS_DIR / 2` returns `err:geometry.ray_invalid`; `max_t = 0`, `max_t = inf` and
  `max_t = NaN` return `err:geometry.ray_invalid`; a non-finite origin returns `err:geometry.non_finite_value`; a direction with a
  NaN component (`(NaN, 0, 1)`) returns `err:geometry.non_finite_value`; an origin
  component `1e6 + 1 ulp` in magnitude returns `err:geometry.parameter_out_of_range` (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.ray_result(v3.make(0.0, 0.0, 0.0), v3.make(0.0, 0.0, 0.0), 1.0) == Err("geometry.ray_invalid"))
    & holds(geo.ray_result(v3.make(0.0, 0.0, 0.0), v3.make(0.0, 0.0, limit.geo_eps_dir / 2.0), 1.0) == Err("geometry.ray_invalid"))
    & holds(geo.ray_result(v3.make(0.0, 0.0, 0.0), v3.make(0.0, 0.0, 1.0), 0.0) == Err("geometry.ray_invalid"))
    & holds(geo.ray_result(v3.make(0.0, 0.0, 0.0), v3.make(0.0, 0.0, 1.0), geo.inf()) == Err("geometry.ray_invalid"))
    & holds(geo.ray_result(v3.make(0.0, 0.0, 0.0), v3.make(0.0, 0.0, 1.0), geo.nan()) == Err("geometry.ray_invalid"))
    & all(X, f64,
        holds((\+ f64.finite(X)))
        => holds(geo.ray_result(v3.make(X, 0.0, 0.0), v3.make(0.0, 0.0, 1.0), 1.0) == Err("geometry.non_finite_value")))
    & holds(geo.ray_result(v3.make(0.0, 0.0, 0.0), v3.make(geo.nan(), 0.0, 1.0), 1.0) == Err("geometry.non_finite_value"))
    & holds(geo.ray_result(v3.make(geo.next_up(limit.geo_coord_limit), 0.0, 0.0), v3.make(0.0, 0.0, 1.0), 1.0) == Err("geometry.parameter_out_of_range")).
evidence := [concrete, concrete, concrete, concrete, concrete, universal, concrete, concrete].
```

### REQ-GEO-061 — Point location relative to a polygon

- **Statement:** `point_in_polygon(polygon, p)` returns `OnBoundary` when `p` lies within `GEO_EPS_POS` of any ring edge (outer
  or hole). Otherwise it returns `Inside` when `p` is inside the outer ring and outside every hole, and `Outside` otherwise.
  Inside tests use the crossing-number rule of Algorithm: point location, evaluated for each ring separately.
- **Priority:** must

#### AC-GEO-061.1 — Classification on seeded polygons

- **Criterion:** For 500 seeded valid polygons with up to 64 vertices and 4 holes, and 10 000 seeded points each, the result equals
  an exact-arithmetic reference (points at distance more than `2·GEO_EPS_POS` from every edge are classified exactly; points
  within that band are excluded from the count and reported separately). All points exactly on a generated vertex return
  `OnBoundary` (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.polygon_with_points_case,
        all(Q, u32,
            (holds(Q < 10000) & holds(geo.min_edge_distance(geo.case_polygon(C), geo.case_point(C, Q)) > 2.0 * limit.geo_eps_pos))
            => holds(geo.classify(geo.case_polygon(C), geo.case_point(C, Q)) == geo.exact_classification(geo.case_polygon(C), geo.case_point(C, Q))))
        & all(V, u32,
            holds(V < planar.vertex_total(geo.case_polygon(C)))
            => holds(geo.classify(geo.case_polygon(C), geo.polygon_vertex(geo.case_polygon(C), V)) == OnBoundary()))).
evidence := sampled(gen.PolygonWithPoints(10000), 500).
```

### REQ-GEO-062 — Closest point on a mesh, a Mesh2, an outline and a polyline

- **Statement:** The closest point is taken over the target's primitives, with these targets and index meanings.
  (a) `Mesh3`: the surface (union of its triangles), with the closest-point-on-triangle method of Algorithm: closest point;
  `index` is the triangle index; `param` is `Triangle`. (b) `Mesh2` (planar, `z = 0`): the same method on its triangles in the
  plane. (c) Polygon outline: the nearest point on any ring edge, with edges numbered in order: the outer ring's `n_0` edges
  first (edge `i` joins vertex `i` to `i+1 mod n_0`), then each hole's edges in hole order; `index` is that global edge number;
  `param` is `Segment`. (d) `Polyline`: the nearest point on any segment, `index` the segment number, `param` `Segment`. Ties
  in distance go to the smaller index. A degenerate target (no triangles, or fewer than two polyline points, or a polygon
  outline with no edges) returns `err:geometry.parameter_out_of_range`.
- **Priority:** must

#### AC-GEO-062.1 — Distance is exact to the stated tolerance

- **Criterion:** For 10 000 seeded points and meshes, the returned distance equals the minimum over all triangles of the exact
  point–triangle distance computed in rational arithmetic within `1e-12` absolute (approximate). For 10 000 seeded points and
  polylines and polygon outlines, the same holds for segments. The returned `index` is the smallest index among the targets at
  that minimum distance within `1e-12`, for 1 000 seeded points constructed to have ties (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(Q, geo.point_and_mesh_case,
        holds(f64.abs(geo.closest_distance(Q) - geo.min_exact_point_triangle_distance(Q)) =< 1.0e-12))
    & all(Q, geo.point_and_polyline_or_outline_case,
        holds(f64.abs(geo.closest_distance(Q) - geo.min_exact_point_segment_distance(Q)) =< 1.0e-12))
    & all(Q, geo.tie_constructed_case,
        holds(geo.closest_index(Q) == geo.smallest_index_within_of_minimum(Q, 1.0e-12))).
evidence := [sampled(gen.PointAndMeshCase, 10000), sampled(gen.PointAndPolylineOrOutlineCase, 10000), sampled(gen.TieConstructedCase, 1000)].
```

### REQ-GEO-063 — Deterministic BVH construction

- **Statement:** `Bvh::build(mesh)` builds the hierarchy of Algorithm: BVH construction, a pure function of the mesh. It requires
  `triangle_count ≤ MAX_BVH_TRIANGLES`; a larger mesh returns `err:geometry.limit_exceeded` (limit `MAX_BVH_TRIANGLES`, actual
  the triangle count). A mesh with zero triangles returns a `Bvh` with no nodes. The construction order, split choices and
  tie-breaks are fixed, so the output is bit-identical across platforms.
- **Priority:** must

#### AC-GEO-063.1 — Structure invariants hold

- **Criterion:** For 500 seeded meshes, every triangle appears in exactly one leaf (exact), every leaf has `1 ≤ count ≤ BVH_MAX_LEAF`
  (exact), every node's bounds contain the bounds of its children and of its triangles (exact), every leaf depth is at most
  `BVH_MAX_DEPTH` (exact), the node count is at most `2T − 1` (exact), and a mesh of `2^21` triangles built with uniform centroids
  has maximum depth at most `62` (exact, by the bound of Algorithm: BVH construction, termination).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.seeded_mesh,
        all(T, u32,
            holds(T < geo.triangle_count(M))
            => holds(geo.leaves_containing(geo.bvh_of(M), T) == 1))
        & all(L, u32,
            holds(L < geo.leaf_count(geo.bvh_of(M)))
            => (holds(1 =< geo.leaf_triangle_count(geo.bvh_of(M), L) and geo.leaf_triangle_count(geo.bvh_of(M), L) =< limit.geo_bvh_max_leaf)
                & holds(geo.leaf_depth(geo.bvh_of(M), L) =< limit.geo_bvh_max_depth)))
        & all(N, u32,
            holds(N < geo.node_count(geo.bvh_of(M)))
            => (holds(geo.node_bounds_contain_child_bounds(geo.bvh_of(M), N)) & holds(geo.node_bounds_contain_triangle_bounds(geo.bvh_of(M), N))))
        & holds(geo.node_count(geo.bvh_of(M)) =< 2 * geo.triangle_count(M) - 1))
    & holds(geo.bvh_max_depth(geo.bvh_of(geo.uniform_centroid_mesh(2097152))) =< 62).
evidence := [sampled(gen.SeededMesh, 500), concrete].
```

#### AC-GEO-063.2 — Repeatability across platforms

- **Criterion:** Building the BVH of 200 seeded meshes twice in one process, and once on native and once on wasm32, produces
  byte-identical postcard encodings (exact).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [seeded_meshes(200), bvh_built_twice_in_one_process, bvh_built_on_native_and_wasm32].
reference := bvh_postcard_encoding_of_first_run.
tolerance := exact.
expect := [bytes_equal(second_run_encoding, bvh_postcard_encoding_of_first_run) == true, bytes_equal(wasm32_encoding, native_encoding) == true].
```

#### AC-GEO-063.3 — Counted units and step bounds of the BVH job

- **Criterion:** On `WL-GEO-BVH` (`workloads.md` §3, 1 048 576 triangles = `MAX_BVH_TRIANGLES`), the root node's passes 2a, 2c and
  2f each report 1 048 576 units, each in one step, and the root runs no pass 2e (exact). Every step of the `BuildBvh` job
  reports at most `JOB_STEP_BUDGET_UNITS` = 1 048 576 units (exact). For 200 seeded meshes of up to 4 096 triangles, the units
  summed over the job's steps equal the sum over nodes of `n` times the number of passes that ran on the node, as defined in
  Algorithm: BVH construction (exact).
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-GEO-BVH".
unit := "job_step_unit".
threshold := at_most(1048576).
expect := [root_pass_2a_units == 1048576, root_pass_2a_steps == 1, root_pass_2c_units == 1048576, root_pass_2c_steps == 1, root_pass_2f_units == 1048576, root_pass_2f_steps == 1, root_pass_2e_ran == false, max(step_units) =< 1048576, seeded_meshes_units_equal_sum_over_nodes_n_times_passes(200) == true].
```

### REQ-GEO-064 — BVH queries equal brute force

- **Statement:** For every mesh and ray, `ray_cast` through a BVH returns exactly the hit that a brute-force scan over all
  triangles returns (the smallest `t`, then the smallest index). For every point, `closest_point_mesh` through a BVH returns the
  brute-force result (the smallest distance, then the smallest index). Whether a BVH is used does not change any result.
- **Priority:** must

#### AC-GEO-064.1 — Equality with brute force

- **Criterion:** For 200 seeded meshes with up to 4 096 triangles, 2 000 rays and 2 000 points each, the BVH result equals the
  brute-force result bit-for-bit in `triangle`, `part`, `t` and `distance` (exact). The corpus additionally contains: an
  axis-aligned box mesh (`Solid`, 12 triangles) with rays that graze the box faces from outside, rays lying exactly in a box
  face plane, and rays through shared edges; each of these returns the brute-force result (exact). Each of the 200 meshes and
  the box corpus is run once per query.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, geo.mesh_with_queries_case,
        all(Q, u32,
            holds(Q < 2000)
            => (holds(geo.bits(geo.bvh_ray_result(C, Q)) == geo.bits(geo.brute_force_ray_result(C, Q)))
                & holds(geo.bits(geo.bvh_point_result(C, Q)) == geo.bits(geo.brute_force_point_result(C, Q))))))
    & all(R, geo.box_corpus_ray,
        holds(geo.bits(geo.bvh_ray_result_on_box(R)) == geo.bits(geo.brute_force_ray_result_on_box(R)))).
evidence := [sampled(gen.MeshWithQueriesCase(2000), 200), exhaustive].
```

## Algorithm: ray–triangle

Triangle corners `a, b, c`; ray `(o, d)`; `max_t`.

1. `e1 = b − a`, `e2 = c − a`, `p = d × e2`, `det = e1 · p`.
2. If `|det| ≤ GEO_EPS_DIR · |e1| · |e2| · |d|`, the ray is parallel to the triangle: miss.
3. `inv = 1 / det`; `s = o − a`; `u = (s · p) · inv`. If `u < −GEO_EPS_BARY` or `u > 1 + GEO_EPS_BARY`: miss.
4. `q = s × e1`; `v = (d · q) · inv`. If `v < −GEO_EPS_BARY` or `u + v > 1 + GEO_EPS_BARY`: miss.
5. `t = (e2 · q) · inv`. If `t < 0` or `t > max_t`: miss.
6. Hit with `t`, `bary = (1 − u − v, u, v)`. The `bary` components are clamped to `[0, 1]` after the tolerance test and renormalized so that they sum to 1 within `GEO_EPS_WEIGHT`.

The operations are arithmetic only (contracts §10.2); division is the single IEEE division `1 / det`.

## Algorithm: point location

For a point `p` and polygon `P`:

1. For every edge of every ring, compute the distance from `p` to the closed segment. If any distance is at most `GEO_EPS_POS`,
   return `OnBoundary`.
2. For each ring `R` with vertices `r_0..r_{n−1}` in index order, let `w = 0` (crossing count). For each edge `(a, b) = (r_i, r_{i+1 mod n})`:
   if `(a.y > p.y) ≠ (b.y > p.y)` and `c = (b.x − a.x)·(p.y − a.y) − (p.x − a.x)·(b.y − a.y)` has the sign that places `p` left of
   the upward-directed edge (`c > 0` when `b.y > a.y`, `c < 0` when `b.y < a.y`), toggle `w` between 0 and 1.
3. `inside(R) = (w = 1)`. Result: `Inside` when `inside(outer)` and no hole has `inside(hole)`; otherwise `Outside`.

The comparisons in step 2 are on f64 values; the sign of `c` is the only computed quantity. Rounding of `c` changes the result only
for points within `2·GEO_EPS_POS` of an edge, which step 1 has already classified as `OnBoundary` or which the AC excludes.

## Algorithm: closest point

- **On a triangle** `(a, b, c)` to `p`: the method of Ericson (*Real-Time Collision Detection*, 2005, §5.1.5), which tests the
  seven Voronoi regions (vertex `a`, `b`, `c`, edges `ab`, `bc`, `ca`, face) in a fixed order and returns the closest feature with
  its barycentric weights. Each branch divides only by a denominator that is positive in that branch.
- **On a segment** `(a, b)`: `λ = clamp((p − a)·(b − a) / |b − a|², 0, 1)`, with `|b − a|² = 0` returning `a` (`param = 0`).
- **On a mesh** (`closest_point_mesh`): the minimum over triangles of the triangle result, compared by `(distance, index)`.
- **On a ring or polyline**: the minimum over segments, compared by `(distance, index)`.

### Algorithm: BVH traversal for closest_point_mesh

1. Keep `(d_best, i_best)`, initially `(+∞, none)`, and a stack with the root.
2. Pop a node. Let `L` be the squared distance from `p` to the node's bounds, computed as the sum of the squares of the
   componentwise clamped differences in f64 in index order of components, and `ℓ = sqrt(L)`. If `ℓ > d_best + GEO_EPS_POS`, skip
   the node. (Skipping only when strictly greater than the best distance plus the slack keeps every triangle at the minimum distance,
   so ties on equal distance are not lost.)
3. Leaf: test each primitive with the closest-point algorithm; accept a result when `(distance, index)` is smaller in lexicographic
   order than `(d_best, i_best)`. Inner: push the farther child, then the nearer child by `ℓ` (ties: the left child).
4. Return `(i_best, d_best)`.

The slack `GEO_EPS_POS` bounds the rounding of `ℓ`: for coordinates within `GEO_COORD_LIMIT`, the computed squared distance of a
box differs from its exact value by at most `4u · (|p| + |bound|)²`, so its root differs by at most `4·2^-53 · 2·10^6 ≈ 9·10^-10`
m, below `GEO_EPS_POS`. The triangle inside the box therefore has a computed lower bound within `GEO_EPS_POS` of its exact distance.

## Algorithm: BVH traversal for ray_cast

Node bounds are expanded by `GEO_BVH_EXPAND` on each side for the slab test only; the stored `BvhNode.bounds` are not expanded.

1. Keep `(t_best, index_best)`, initially `(max_t, none)`, and a stack with the root.
2. Pop a node. Compute the slab interval of the ray with the expanded bounds: for each axis with direction component `d_k`, the
   entry and exit parameters are `(lo_k − o_k) · inv_k` and `(hi_k − o_k) · inv_k` (swapped when `inv_k < 0`), where `inv_k = 1 / d_k`
   and a zero component uses the signed infinity given by IEEE division. The entry parameter `t_enter` is the maximum of the
   per-axis entries and `0`; the exit parameter is the minimum of the per-axis exits. The node is missed when `t_enter > t_exit`
   or `t_enter > t_best · (1 + 8u) + 8u`, with `u = 2^-53`.
3. Leaf: test each primitive with the ray–triangle algorithm; accept a hit when `t < t_best`, or `t = t_best` and the index is
   smaller. Inner: push the farther child, then the nearer child by `t_enter` (ties: the left child).
4. Return the best hit, or `None`.

Why the traversal returns the brute-force answer: a triangle hit at exact parameter `t_hit ≤ t_best` lies inside its leaf's
bounds, so the exact entry parameter of the expanded box is at most `t_hit`. The expansion adds `GEO_BVH_EXPAND / |d_k|` of margin
per axis, which exceeds the rounding of `(lo_k − o_k)`, at most `u · 2·10^6 ≈ 2.2·10^-10` m for coordinates within
`GEO_COORD_LIMIT`, by a factor of about 45 (`GEO_BVH_EXPAND = 1e-8`). The relative term `8u` absorbs the rounding of the products
and divisions. A node is therefore skipped only when no triangle in it can hit at a parameter that would win the comparison.

## Algorithm: BVH construction

Input: `T` triangles with bounds `B_i` (from their corners) and centroids `c_i = (a + b + c)/3`. Output: `Bvh`.

1. Let `order` be the triangle indices `0..T` in ascending order. The root covers the range `[0, T)` at depth 0.
2. Build node `N` for a range `[lo, hi)` of count `n = hi − lo` at depth `d` in this order:
   a. Compute `N.bounds` as the union of `B_i` over the range, and `C` as the bounds of the centroids `c_i` over the range.
   b. Compute the best SAH split (step c) if `n > BVH_MAX_LEAF`, or if `n ≤ BVH_MAX_LEAF` and `C` is not degenerate. Its cost is
      `best_cost`, or `+∞` when no valid split exists.
   c. SAH split, used only when `d < BVH_SAH_MAX_DEPTH` and `C` has non-zero extent on the chosen axis. The axis is the longest extent
      of `C`, ties `x`, then `y`, then `z`. Divide `[C_min, C_max]` on that axis into `BVH_BINS = 16` equal bins; the bin of `c_i` is
      `min(floor(16 · (c_i − C_min) / extent), 15)`. For each boundary `k = 1..15`, the cost is
      `1 + (n_L · SA(B_L) + n_R · SA(B_R)) / SA(N.bounds)`, where `n_L`, `n_R` count the primitives in bins `< k` and `≥ k`, `B_L`,
      `B_R` are the unions of their bounds, and `SA` is the surface area of a box. A split with an empty side is invalid. The minimum
      is chosen; ties go to the smallest `k`.
   d. Leaf decision, after step c: make `N` a leaf when `n ≤ BVH_MAX_LEAF` and either `C` is degenerate on all axes or the leaf cost
      `n` is at most `best_cost`. A leaf is never made for `n > BVH_MAX_LEAF`. The leaf cost constant is `1` per primitive, in the
      units of the split cost (which is relative to `SA(N.bounds)`), so the comparison is `n ≤ best_cost`.
   e. Median rule, used when `d ≥ BVH_SAH_MAX_DEPTH`, or when step c gave no valid split: stable-sort the range by
      `(c_i on the chosen axis, triangle index)` and split at `⌊n/2⌋` (the left side has `⌊n/2⌋` primitives). The chosen axis is the
      longest extent of `C` with the tie order above; a degenerate `C` uses axis `x`.
   f. Split: partition the range so that the left side's primitives come first, keeping relative order on each side (stable). Create
      the left child over `[lo, mid)` at depth `d + 1` first, then the right child over `[mid, hi)`.
3. Leaves store `first` and `count` into `prims`, which is `order` after all partitions.
4. Node layout: nodes are appended in depth-first, left-first order, so the left child of an inner node at index `i` is `i + 1`.

Termination and depth. Every split produces two non-empty sides, and a range with `n > BVH_MAX_LEAF` is always split, so each leaf has
between 1 and `BVH_MAX_LEAF` primitives. A range that reaches depth `BVH_SAH_MAX_DEPTH = 43` is split by the median rule, which gives
the larger side `⌈n/2⌉` primitives. After `k` further median levels the largest range has at most `⌈T / 2^k⌉` primitives, which is at
most 4 for `k = 19` when `T ≤ 2^21`. Every leaf is therefore at depth at most `43 + 19 = 62 ≤ BVH_MAX_DEPTH`, and the traversal stack
needs at most `BVH_MAX_DEPTH + 1` entries. Complexity `O(T log T)` expected.

**Counted units.** `GeometryJob::BuildBvh` counts one unit per triangle visited by a node pass (ADR-1085). For a node whose range
holds `n` triangles, each pass that runs on that node reports `n` units, one per triangle of the range:

- pass 2a (bounds union and centroid bounds): always;
- pass 2c (SAH binning): when the condition of step c holds (`d < BVH_SAH_MAX_DEPTH` and `C` has non-zero extent on the chosen axis);
- pass 2e (median sort): when the median rule of step e applies;
- pass 2f (partition): for an inner node only.

The boundary costs of step c and the leaf decision of step d report no units. A pass over a range larger than
`JOB_STEP_BUDGET_UNITS` runs in consecutive steps, each reporting at most `JOB_STEP_BUDGET_UNITS` units, and the job state records
where the next step resumes. A step belongs to one pass of one node.

## Algorithm: spatial query path

1. `qry:geometry.ray_cast` and `qry:geometry.closest_point` validate their inputs (Error behaviour) and then select the method:
   a. If the mesh has at most `QUERY_BRUTE_FORCE_MAX_TRIANGLES` triangles, brute force.
   b. Otherwise, if a `Bvh` for the mesh's content hash is present in `DerivedStore`, traverse it.
   c. Otherwise, brute force.
2. Brute force is the definition (REQ-GEO-064): a scan over all triangles in index order, keeping the best by the same comparison as
   the traversal. Its cost is `T` primitive tests per query, which is at most `MAX_MESH_TRIANGLES` tests (about `2 · 10^6`) and is
   not refused by size.
3. `Bvh::build` is submitted as a job (commands.md §5, `GeometryJob::BuildBvh`) for meshes above `QUERY_BRUTE_FORCE_MAX_TRIANGLES`, and
   its result is stored in `DerivedStore`. Because steps 1b and 1c give equal results (REQ-GEO-064), the answer does not depend on
   whether the job has finished.
4. A mesh above `MAX_BVH_TRIANGLES` cannot have a BVH (REQ-GEO-063) and always takes step 1c.

## Mathematical semantics

- The Möller–Trumbore parameterisation gives `o + t d = (1 − u − v) a + u b + v c` on the triangle's plane.
- The closest-point distance is `sqrt` of the sum of squared components in f64, summed in component order x, y, z.

## Invariants

### INV-GEO-060 — A BVH covers its mesh

- **Statement:** For every `Bvh` built from a mesh, the leaves enumerate every triangle exactly once and every node bounds all of its
  triangles (REQ-GEO-063).
- **Verification:** property

```formal
statement := all(B, geo.bvh_from_mesh,
        all(T, u32,
            holds(T < geo.triangle_count(geo.bvh_mesh(B)))
            => holds(geo.leaves_containing(B, T) == 1))
        & all(N, u32, all(T, u32,
            (holds(N < geo.node_count(B)) & holds(geo.node_covers_triangle(B, N, T)))
            => holds(geo.bounds_contain(geo.node_bounds(B, N), geo.triangle_bounds(geo.bvh_mesh(B), T)))))).
evidence := universal.
```

### INV-GEO-061 — Spatial queries are pure

- **Statement:** For equal inputs, every spatial query returns equal outputs, and no query retains state between calls (contracts
  §2). A BVH cached in `DerivedStore` is keyed by the `ContentHash` of its mesh; a changed mesh has a different key. Whether the
  cache holds the BVH does not change any result (REQ-GEO-064).
- **Verification:** property

```formal
statement := all(Q, geo.spatial_query_case,
        holds(geo.query_output(Q, 1) == geo.query_output(Q, 2)))
    & all(M, mesh3, all(N, mesh3,
        holds(M \== N) => holds(geo.bvh_cache_key(M) \== geo.bvh_cache_key(N))))
    & all(M, mesh3, holds(geo.bvh_cache_key(M) == geo.content_hash(M)))
    & all(Q, geo.spatial_query_case,
        holds(geo.query_output_with_cached_bvh(Q) == geo.query_output_without_cached_bvh(Q))).
evidence := [universal, universal, universal, universal].
```

## Error behaviour

| Case | Code |
|---|---|
| Zero-length direction; `max_t` not finite and positive | `err:geometry.ray_invalid` |
| Non-finite direction component | `err:geometry.non_finite_value` |
| Non-finite origin or point | `err:geometry.non_finite_value` |
| Origin or point component with `|x| > GEO_COORD_LIMIT` | `err:geometry.parameter_out_of_range` |
| No triangles, fewer than two polyline points, empty polygon outline | `err:geometry.parameter_out_of_range` |
| `plane` or polygon invalid, when the query takes a polygon | the polygon codes of `planar.md` |
| `Bvh::build` over `MAX_BVH_TRIANGLES` | `err:geometry.limit_exceeded` |

Queries never refuse a mesh by its triangle count (Algorithm: spatial query path).

## Edge cases

| Case | Behaviour |
|---|---|
| Ray starting exactly on a triangle with `t = 0` | Hit with `t = 0` (`t ≥ 0` accepted) |
| Ray through a shared edge | The smaller triangle index is reported |
| Ray parallel to a triangle | That triangle is a miss |
| Ray lying in the plane of an axis-aligned box face | The box's triangles on that plane are tested (the expansion keeps the box) |
| Point exactly on a polygon vertex | `OnBoundary` |
| All triangles with the same centroid | Median split by index; leaves of at most 4 triangles |
| Mesh with zero triangles | Ray cast returns `None`; closest point returns `err:geometry.parameter_out_of_range` |
| Closest point equidistant from two triangles | The smaller index is reported (AC-GEO-062.1) |

## Resource constraints

- A BVH has at most `2T − 1` nodes. Estimated node size is `Aabb3` (48 bytes) plus `BvhKind` (12 bytes), so about 60 bytes per node
  and about 120 MB at `MAX_BVH_TRIANGLES` (estimated). Its build runs as a job (commands.md §5).
- Traversal stack: at most `BVH_MAX_DEPTH + 1 = 65` entries per query.
- A brute-force query over `MAX_MESH_TRIANGLES` runs `2 097 152` primitive tests (estimated, one pass).

## Platform considerations

Arithmetic only, with one division per triangle test and per slab axis; the only transcendental is `sqrt`, which is correctly rounded.
Identical on all targets.

## Security considerations

Ray and point inputs are finite-checked and range-checked before arithmetic. The BVH is built only from validated meshes (REQ-GEO-030
to REQ-GEO-032 of `mesh3.md`), so an index into `Mesh3.triangles` is always in range.

## Interaction behaviour

The viewport picks triangles through `qry:geometry.ray_cast`; UI renders the hit part highlight. The surface overlay uses
`closest_point_mesh` (UI). Pixel values are not computed here.

## Testing requirements

Tests TEST-GEO-060 to TEST-GEO-064 are specified in `tests.md`.

## Explicit non-responsibilities

- Mesh–mesh and mesh–polyline intersection tests are not provided beyond ray casting.
- Continuous collision detection (swept shapes) belongs to PHY.
- Spatial indexing of scenes (many objects) belongs to ENV (`SpatialIndex`); this file indexes the triangles of one mesh only.
