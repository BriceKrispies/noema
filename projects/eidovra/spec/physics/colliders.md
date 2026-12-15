# Colliders and collision detection

Owner: PHY. Decisions: ADR-0603 (narrow phase and broad phase), ADR-0614 (heightfield contacts), ADR-0617 (ellipsoid and convex
hull shapes). Requirements: REQ-PHY-006 to REQ-PHY-010, REQ-PHY-047, REQ-PHY-053. Storage: `Component::Colliders` (DATA,
`OrdMap<Id<Collider>, Collider>`, rule R10: each collider names a bone or the node, `data-model/references.md`). Prefix `col`
(DATA prefix table).

## 1. Types

### type:Collider — One collision shape attached to a node or bone

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Collider {
    pub id: Id<Collider>,                     // prefix `col`; authored id (contracts §6)
    pub owner: ColliderOwner,                 // rule R10: the node itself or one of its bones
    pub shape: ColliderShape,
    pub local: Transform,                     // GEO `Transform`: collider space -> owner space (node or bone local)
    pub role: ColliderRole,
    pub material: Option<PhysicalMaterial>,   // None: the owning body's material; for static colliders, `PhysicalMaterial::DEFAULT`
    pub layer: u32,                           // bit set: the layers this collider belongs to
    pub mask: u32,                            // bit set: the layers this collider collides with
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ColliderOwner {
    Node(Id<Node>),   // DATA `Node`
    Bone(Id<Bone>),   // RIG `Bone`; the owner transform is the bone's world transform
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ColliderRole {
    /// Produces contact response and contact events.
    Solid,
    /// Produces overlap events only (`qry:sim.events` reports `TriggerEntered` and `TriggerLeft`); no response.
    Trigger,
}
```

- `Transform` and `Node`, `Bone` are owned by GEO, DATA and RIG respectively (`_interfaces.md`). A collider with
  `ColliderOwner::Node(n)` is simulated with the transform of `n` composed with `local`; a collider with
  `ColliderOwner::Bone(b)` uses the bone's world transform.
- Collider id is authored (contracts §6.2), not derived, because colliders are authored entities. Generator-produced
  colliders (GRM) receive derived ids from their generator (contracts §6.3); PHY does not distinguish them after storage.

### type:ColliderValue — A collider without its id

- **Owner:** PHY

`ColliderValue` is `Collider` without `id` (`commands.md` §1.4, `ColliderSetArgs::value`); its `owner` may be changed by `physics.collider_set`.

```rust
pub struct ColliderValue {
    pub owner: ColliderOwner,
    pub shape: ColliderShape,
    pub local: Transform,
    pub role: ColliderRole,
    pub material: Option<PhysicalMaterial>,
    pub layer: u32,
    pub mask: u32,
}
```

### type:ColliderShape — Collision primitive

- **Owner:** PHY

```rust
/// Convex variants, one static half-space and one static heightfield. The convex variants are closed under the
/// support-function interface of §4.2. The shape is in collider space, which is the frame of `Collider::local`.
#[derive(Clone, Debug, PartialEq)]
pub enum ColliderShape {
    /// Sphere of radius `radius` centred at the collider origin. `radius` in [MIN_RADIUS, MAX_RADIUS].
    Sphere { radius: f64 },
    /// Capsule: the set of points within `radius` of the segment `[a, b]`. `a != b` (else `err:physics.degenerate_capsule`).
    /// Works as a 2D-on-XZ capsule when `a.y == b.y`.
    Capsule { a: Vec3, b: Vec3, radius: f64 },
    /// Oriented box with centre at the origin and half extents `half_extents`, each in [MIN_RADIUS, MAX_RADIUS].
    Box { half_extents: Vec3 },
    /// Cylinder along +Y with radius `radius` and half height `half_height >= 0`. `half_height == 0` is a flat disc.
    Cylinder { radius: f64, half_height: f64 },
    /// Convex polygon in the XZ plane, extruded over `[y_min, y_max]` (collider space). `vertices` are counter-clockwise
    /// seen from +Y, 3..=32 entries, pairwise distinct, convex (every turn is left by more than `1e-12`), `y_min < y_max`.
    Prism { vertices: Vec<Vec2>, y_min: f64, y_max: f64 },
    /// Ellipsoid centred at the origin with semi-axes `radii` along the collider axes; each in [MIN_RADIUS, MAX_RADIUS].
    Ellipsoid { radii: Vec3 },
    /// Convex hull of `vertices` (collider space). 4..=MAX_CONVEX_HULL_VERTICES entries, finite, pairwise distinct, with positive
    /// volume. Vertices inside the hull are allowed and do not contribute to it (§1.1).
    ConvexHull { vertices: Vec<Vec3> },
    /// Static half-space `{ x : normal · x < offset }` is solid. `normal` is a unit vector. Only `Static` owners may use it.
    Plane { normal: Vec3, offset: f64 },
    /// Static height grid: `nx × nz` vertices at `(i · cell_m, heights[j · nx + i], j · cell_m)` in collider space (§4.4).
    /// Only `Static` owners may use it.
    Heightfield { nx: u32, nz: u32, cell_m: f64, heights: Vec<f64> },
}
```

- Grammar kinds map to these variants and to no others: a convex hull is `ColliderShape::ConvexHull` (the flora grammar's hull of
  `synthesis/grammars/flora-env/08-physics-wind.md` §5.2), and a trigger ellipsoid is `ColliderShape::Ellipsoid` with `ColliderRole::Trigger`
  (§5.3 of that file; §9 here). `ColliderRole::Trigger` is the trigger flag; a `Trigger` collider has no solid response.
- `Vec2`, `Vec3` are GEO types. `MIN_RADIUS = 0.0005` m and `MAX_RADIUS = 100.0` m (`sim-state.md` §8).
- A `Cylinder` or `Prism` of zero volume (`half_height == 0` with `Prism`, or a polygon of zero area) is rejected with
  `err:physics.collider_invalid_shape`. The disc `Cylinder` with `half_height == 0` is allowed (`dimensionality-units.md` §2).
- Validation of every variant is `err:physics.collider_invalid_shape` with `path` naming the offending field.
- `Heightfield`: `nx >= 2`, `nz >= 2`, `nx · nz <= MAX_HEIGHTFIELD_CELLS` (`sim-state.md` §8), `cell_m` in `[0.01, 10]`,
  `heights.len() == nx · nz`, and every height finite with `|height| <= MAX_RADIUS`.
- `ConvexHull`: `4 <= vertices.len() <= MAX_CONVEX_HULL_VERTICES = 32`, every component finite and `|component| <= MAX_RADIUS`, pairwise
  distinct, and not all coplanar (the facets of §1.1 have positive total volume). Any other hull is `err:physics.collider_invalid_shape`.

#### 1.1 Facets of a convex hull (used for volume and inertia)

For a hull with vertex set `V` (`n = |V|`, indices `0 … n−1`):

1. For each triple `i < j < k` with normal `m = (v_j − v_i) × (v_k − v_i)` and `m ≠ 0`, the plane is a **supporting plane** when
   every vertex satisfies `(v_q − v_i) · m ≤ 0` (orient `m` to make this hold). Let `F` be the set of vertices on that plane
   (`(v_q − v_i) · m = 0`). Each distinct `F` is one facet; it is emitted once, for the lexicographically first triple whose plane
   yields `F`.
2. The facet polygon is the convex hull of `F`, taken as the vertices of `F` in counter-clockwise order seen from `m`, found by
   sorting `F` about its centroid with the cross-product comparator in the basis `(e1, e2)` of §5.1 (ties by lower index), and
   removing vertices that lie inside the polygon. A triangle facet is one triangle; a polygon is fan-triangulated from its first
   vertex.
3. Volume: `V = Σ |det(a − O, b − O, c − O)| / 6` over all facet triangles `(a, b, c)`, with `O` the mean of `V` (inside the hull,
   so every term is non-negative). Mass properties are the polyhedral formulas of `references.md` [EBE] over the same triangles.

Every step is a comparison or a sum over at most `C(32, 3) = 4960` triples of at most 32 vertices, so the cost is bounded at build time.

**Placement scale.** The placement `Transform` of a collider (`Collider::local`, `ColliderValue`, `ColliderAddArgs::local`,
`MoveColliderArgs::transform`, and the `transform` of `SimInput::SetColliderTarget`) must have unit scale: each scale component is
exactly `1.0`. A negative or non-unit scale is refused, and no scale is applied to a shape: a sphere with a scale is not an ellipsoid.
The bounding interval (§3.1) and the volume (`bodies.md` §4.1) are computed from the shape and the unit-scale placement only.
Refusals: `Collider::local` at build gives `err:physics.collider_invalid_shape` with `path` `local`; `sim.move_collider` gives
`err:physics.invalid_parameter` with `path` `transform`; `SimInput::SetColliderTarget` gives `err:sim.input_invalid` with the index of the input.

## 2. Filters, roles and pair rules

Two colliders `a` and `b` are **candidate pairs** only if all of the following hold, checked in this order:

1. `(a.layer & b.mask) != 0` and `(b.layer & a.mask) != 0`.
2. They do not belong to the same body (same rigid body, same particle, same `Anchored` body).
3. **Inverse-mass sum is positive.** Let `w_a` and `w_b` be the inverse masses of the two sides: for a rigid body the
   body's inverse mass (`bodies.md` §3.1, `inv_mass`; `0` for `Static` and `Kinematic`); for a particle proxy the particle's own
   `inv_mass` (`bodies.md` §3.1), which is `0` for a kinematic, driven or pinned particle even when its chain is `Dynamic`.
   The pair is a candidate only if `w_a + w_b > 0`. A `Plane` with a `Static` owner is never paired with another `Static` owner.
   This rule is the only admission test for non-dynamic pairs: a pinned particle on a `Static` plane is never admitted (AC-PHY-007.3).
4. For `Articulated` bodies: the two bodies are not adjacent joints (parent-child) unless `sim_config.self_collide_joints`
   is true (`sim-state.md` §1). Default `false`.
5. A pair with a `Trigger` collider produces no contact, and rule 3 does not apply to it. A trigger pair is a candidate when rules 1
   and 2 hold and its other side is a particle proxy or a `Dynamic` or `Kinematic` rigid body; a trigger against a `Static` body is never
   tested. Its overlap is the narrow-phase separation `s < 0` (§4) computed in the trigger pass of `solver.md` §1 step 5c, on the end-of-step
   poses: particle proxies at the end-of-step particle positions, colliders at the end-of-step body transforms. The set of overlapping
   (trigger, body) pairs for boundary `n+1` is stored in `SimState::trigger_overlaps` (`sim-state.md` §2). Each entry or exit against the
   previous boundary produces `TriggerEntered` or `TriggerLeft` with `step = n+1` (`sim-state.md` §3, `queries.md` `qry:sim.events`).
   Inputs of step `n+1` do not affect this pass, because they are applied after the boundary.

Rule 2 is checked on body identity, not on collider identity, so that a capsule chain collides with its own
neighbours only through the `Distance` constraints (chain self-collision is not simulated by default; a
`ParticleChain` particle does not collide with particles of the same chain).

**Particle proxies.** Each particle of a chain or deformable mesh is a collision proxy: a `Sphere` of the particle's radius
(`ChainSpec::radius[i]` for particle `i` of a chain with a `PerElement` radius, ADR-0289; `bodies.md` §2) at its position, owned by its body (`models.md`, common rule). Proxies pair with the solid colliders of other bodies under the
rules above, and with rigid bodies, using the particle's inverse mass as `w` in `solver.md` §5.1. Proxies are not stored
as `Collider` values; they are generated at each step's broad phase from the particle states.

## 3. Broad phase: deterministic sweep and prune

### 3.1 Bounding intervals

Each collider `c` gets a world axis-aligned box `B_c` computed at step start (`solver.md` §1 step 4) from its
shape, its world transform and `margin = CONTACT_MARGIN + MOTION_MARGIN` (`CONTACT_MARGIN = 0.002` m; `MOTION_MARGIN = 2 · max_speed / step_rate`, `sim-state.md` §8; ADR-0611):

- Sphere: centre ± (radius + margin).
- Capsule: the box of the two endpoints ± (radius + margin).
- Box: the exact world AABB of the oriented box (for each axis `|R_row| · half_extents`) ± margin.
- Cylinder: centre ± (radius + margin) in X and Z; Y over `±(half_height + margin)`.
- Prism: the XZ hull's extent and `[y_min, y_max]` transformed, ± margin.
- Ellipsoid: for world rotation `M` and radii `r`, the half extent along world axis `i` is `sqrt(Σ_k (M_ik r_k)²)`, ± margin.
- ConvexHull: the minimum and maximum of the transformed vertices, ± margin.
- Plane: no interval. A plane is never in the endpoint list of the sweep. Each plane is paired with every candidate collider
  by the analytic path of §4.1, in build order of the other collider.
- Heightfield: the XZ rectangle `[0, (nx − 1) · cell_m] × [0, (nz − 1) · cell_m]` of its frame, transformed by its world transform,
  and Y over `[min(heights), max(heights)]`, each side expanded by the margin. It is one bounded interval.

### 3.2 Sweep

1. Build the endpoint list: for each bounded collider `c` with index `i_c` (its build-order index, `sim-state.md` §4.2 step 4),
   two endpoints `(x_min, i_c, 0)` and `(x_max, i_c, 1)`. Sort by the key `(value, i_c, kind)` with `kind` 0 before 1,
   using `f64::total_cmp` for `value`. The sort is a stable sort on that key; ties cannot make the result differ.
2. Sweep the sorted list. On a start endpoint, test the new collider against the active set for overlap in Y and Z
   (intervals compared with `<=`), and then add it to the active set. On an end endpoint, remove it from the set.
3. Each reported pair `(i, j)` is stored with `i < j`. The output list is sorted by `(i, j)`.

Complexity: `O(n log n + k)` where `n` is the number of colliders and `k` the number of overlapping X intervals.
The active set is a `Vec` kept sorted by build-order index, so iteration order is fixed.

### 3.3 Rationale

Sweep and prune with a fixed sort key is chosen over a hash grid because grid cell iteration and hash-order
insertion can depend on hashing and on history (contracts §2, rule 7); a sorted endpoint list gives the same pair list on every
platform. Brief scenes contain up to a few thousand colliders (`performance.md` §2), which is the regime where
sweep and prune is efficient.

## 4. Narrow phase

### 4.1 Analytic pairs

| Pair | Method | Signed separation `s` | Normal `n` (from b toward a) |
|---|---|---|---|
| Sphere – Sphere | direct | `|c_a − c_b| − (r_a + r_b)` | `(c_a − c_b) / |c_a − c_b|`; if the centres coincide, `(0, 1, 0)` |
| Sphere – Capsule, Capsule – Capsule | closest points between the sphere centre and the segment, or between the two segments (Ericson 2005, §5.1.9) | `|p − q| − (r_a + r_b)` for the closest points `p`, `q` | `(p − q) / |p − q|`; if `p = q`, the normal is `(0, 1, 0)` |
| Any – Plane | support of the convex shape in direction `−normal` | `(normal · s_point − offset)` where `s_point` is that support point | `normal` |

Segment–segment closest points are computed with the Ericson algorithm; when the segments are parallel (`|d1 × d2|² < 1e-18`
in `f64`), the closest pair uses the endpoint of the first segment projected on the second, selected by the fixed rule
"the endpoint `a` of the first segment".

### 4.2 General convex pairs: GJK and EPA

For every other pair (any pair of `Box`, `Cylinder`, `Prism`, `Ellipsoid`, `ConvexHull`, and `Sphere`/`Capsule` against them):

1. **Support functions.** Each shape provides `support(d)` in world space, for a direction `d` (not normalised):
   - Sphere: `c + r · d / |d|`.
   - Capsule: the endpoint with the larger dot product with `d` (ties: `a`) plus `r · d / |d|`.
   - Box: in collider space `sign(d_k) · h_k` per axis, mapped to world; `sign(0) = +1`.
   - Cylinder: the radial part `r · (d_x, 0, d_z) / |(d_x, 0, d_z)|` (zero vector if the radial part is zero) plus
     `sign(d_y) · half_height` along Y; `sign(0) = +1`.
   - Prism: the vertex with the largest dot product with `d` among `{(v.x, y_min|y_max, v.y)}`; ties: the lower vertex index.
   - Ellipsoid: with `R = diag(radii)`, `R² d / |R d|`, where `|R d| = sqrt(Σ_k r_k² d_k²)`.
   - ConvexHull: the vertex with the largest dot product with `d`; ties: the lower vertex index.
   - **Zero direction.** Any support call with `d = 0` (after the transform to collider space) returns the support of the unit
     direction `(0, 1, 0)` for Sphere, Capsule and Ellipsoid, and the rules above for the other kinds (`sign(0) = +1`, lower index).
     Every such call counts one degenerate projection (`solver.md` §6).
2. **GJK** on the Minkowski difference `A − B` with the origin. Iteration cap `GJK_MAX_ITER = 64`. Tolerance: stop when the
   new support point improves the closest-point distance by less than `1e-12` m. The simplex is updated with the
   standard Johnson's sub-algorithm with a fixed branch order (vertex, edge, triangle, tetrahedron), ties resolved by
   lower support-point index. Output: either `Separated { distance, closest_on_difference }` or `Overlapping { simplex }`.
3. **EPA** on overlap, starting from the GJK tetrahedron. Iteration cap `EPA_MAX_ITER = 64`; tolerance `1e-10` m on the
   face distance. The face with the smallest distance is expanded; ties resolved by lower face index. Output:
   `depth` (≥ 0) and `normal` (unit, from B toward A, i.e. the direction in which A must move to separate). When the
   cap is reached before convergence, the result is the best face found, and `penetration_clipped` is recorded in
   the pair diagnostics (`queries.md` `qry:sim.contacts`).
4. Signed separation: `s = distance` when separated, `s = −depth` when overlapping.

Coincident centres of two spheres or of a sphere and a capsule never reach GJK, because §4.1 covers them analytically.

### 4.3 Sphere–Box and Capsule–Box

Both use §4.2. No special path exists; GJK on these shapes is exact for the sphere (support is exact) and the
capsule (its support is exact).

### 4.4 Heightfield pairs

A `Heightfield` has grid vertices `(i · cell_m, heights[j · nx + i], j · cell_m)` for `i < nx`, `j < nz`. Cell `(i, j)` for
`i < nx − 1` and `j < nz − 1` has two triangles, `A = (i, j), (i + 1, j), (i + 1, j + 1)` and `B = (i, j), (i + 1, j + 1), (i, j + 1)`.
Triangle index `t = 2 · (j · (nx − 1) + i) + 0` for `A` and `+ 1` for `B`.

Each triangle is the convex hull `H_t` of its three top vertices and of the same three vertices at `y_floor = min(heights) − cell_m`.
`H_t` has volume, so GJK and EPA (§4.2) apply unchanged. Its support function is the maximum over its six points, ties by lower
point index.

Candidates: for a convex collider `c`, the candidate triangles are those of the cells whose XZ rectangle intersects the XZ box of `c`
expanded by `margin`. If more than `MAX_HEIGHTFIELD_CANDIDATES` triangles are candidates in one step, the step fails with
`err:sim.limit_exceeded`. Each candidate is a pair `(c, heightfield, t)`, ordered by `(index of c, index of heightfield, t)`.
Each candidate runs §4.2 and §5.1 with `B = H_t` and produces a manifold only when its separation is below `margin`. A heightfield
and a `Static` owner are never paired (§2 rule 3). The work per collider per step is bounded by `MAX_HEIGHTFIELD_CANDIDATES`
GJK runs.

## 5. Contact manifold

### 5.0 Contact manifold type

Produced by the narrow phase of each step (`solver.md` §1 step 4) for every admitted pair (§2), and sorted by pair index (`colliders.md`
§3.2 order, `(i, j)` with `i < j`):

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ContactManifold {
    pub collider_a: u32,                  // index in SimState::colliders
    pub collider_b: u32,                  // index in SimState::colliders
    pub body_a: Option<BodyRef>,          // body of collider_a; None for a `Fixed` collider (ADR-1167 decision 5)
    pub body_b: Option<BodyRef>,          // body of collider_b; None for a `Fixed` collider
    pub normal: Vec3,                     // unit, from b toward a (§4.1)
    pub points: Vec<ManifoldPoint>,       // 1..=MAX_CONTACTS_PER_PAIR, in the order of §5.1 step 5
    pub static_friction: f64,             // sqrt(static_friction_a · static_friction_b), solver.md §5.2
    pub dynamic_friction: f64,            // sqrt(dynamic_friction_a · dynamic_friction_b), solver.md §5.2
    pub restitution: f64,                 // max(restitution_a, restitution_b), solver.md §5.3
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ManifoldPoint {
    pub position: Vec3,                   // contact point (§5.1 step 2 or 3)
    pub separation: f64,                  // s_k(0), m; negative when penetrating (§5.2)
    pub arm_a: Vec3,                      // position − centre of mass of body_a
    pub arm_b: Vec3,                      // position − centre of mass of body_b
}
```

The friction and restitution of a manifold use the `PhysicalMaterial` of each collider (`sim-state.md` §2, resolved material). A
manifold has at least one point: a pair without a point produces no manifold.

### 5.1 Contact points

A pair whose separation at the step start satisfies `s < CONTACT_MARGIN + MOTION_MARGIN` is admitted to the manifold of the
step (ADR-0611). `MOTION_MARGIN = 2 · max_speed / step_rate` is the largest approach that two bodies can make in one step at the
speed clamp, so every pair that can touch during the step is admitted, and the manifold is linearised over the substeps (§5.2).
The manifold points are kept by step 4 below. For the pair normal `n` from §4:

1. Tangent basis: let `k` be the axis index (0, 1 or 2) of the smallest `|n_k|` (ties: lower `k`). Set
   `e1 = normalize(n × unit_k)` and `e2 = n × e1`.
2. The **deepest points** are `p_B = support_B(+n)`, the point of B furthest into A (B's support toward A), and
   `p_A = support_A(−n)`, the point of A furthest into B. The deepest contact point `p0` is the midpoint of `p_B` and `p_A`.
3. Four **manifold points**: for each `t` in `e1, −e1, e2, −e2` (in this order), with `ε = 0.05`, the B point is
   `q_B = support_B(+n + ε·t)` and the A point is `q_A = support_A(−n + ε·t)`; the manifold point is the midpoint of `q_B`
   and `q_A`. The tangent offset `+ε·t` is applied with the same sign on both sides.
4. Deduplicate: drop points within `1e-6` m of an already kept point. Drop points whose separation exceeds the deepest
   by more than `MANIFOLD_DEPTH_WINDOW = 0.01` m.
5. The manifold keeps at most `MAX_CONTACTS_PER_PAIR = 4` points, in the order `p0`, then `e1`, `−e1`, `e2`, `−e2`.

Plane manifolds (a convex collider against a `Static` `Plane`, normal `n`), one rule per kind:

- `Box` and `Prism`: the four lowest vertices, in increasing signed distance to the plane, ties by lower vertex index (a `Box`
  has eight corners and uses the same rule). At most four points.
- `Sphere`: exactly one point, `p0` of step 2. Steps 3 to 5 are not applied to a sphere, because its tangent-offset supports
  are distinct points on the sphere and would not be duplicates.
- `Capsule`, `Cylinder`, `Ellipsoid`, `ConvexHull`: the generic rule of steps 1 to 5 with the convex side's support `support_A(−n + ε·t)`
  and `support_A(−n)` (the plane has no support; its point is the projection of the A point onto the plane along `n`), and the
  tangent offsets `±e1`, `±e2` as in step 3. Step 4 may drop points; the manifold has between 1 and 4 points in the order of step 5.

Worked case (AC-PHY-010.5): `Box` A with centre `(0, 0.95, 0)` and half extents `(0.5, 0.5, 0.5)`, and `Box` B with centre
`(0, 0, 0)` and the same half extents. The overlap is `0.05` m along Y, so the normal from B to A is `n = (0, 1, 0)`. Support
ties on a zero component take `sign(0) = +1` (§4.2). `p_B = (0.5, 0.5, 0.5)`, `p_A = (0.5, 0.45, 0.5)`, and `p0 = (0.5, 0.475, 0.5)`.
With `k = 0`, `e1 = (0, 0, −1)` and `e2 = (−1, 0, 0)`. The offsets `−e1` and `−e2` reproduce `p0` and are dropped by step 4. The
manifold is `[(0.5, 0.475, 0.5), (0.5, 0.475, −0.5), (−0.5, 0.475, 0.5)]`.

### 5.2 Per-substep linearization

The manifold is created once per step (`solver.md` §1). For substep `j`, the separation of contact point `k` is
`s_k(j) = s_k(0) + n · ((Δx_a(j) + Δθ_a(j) × r_a) − (Δx_b(j) + Δθ_b(j) × r_b))`, where `r_a` and `r_b` are the
contact arms from each body's centre of mass, and `Δ` denotes the displacement since step start. This is the
linearization used by XPBD contacts (`solver.md` §5).

## 6. Thin and fast bodies

- Continuous collision detection is not performed. A particle or body that moves further than its radius in one
  substep can pass through a thin collider. The solver reports this rather than refusing it: `solver.md` §6 defines the
  `tunnel_risk` diagnostic, which `qry:sim.diagnostics` returns per step. The remedy offered by the sandbox is more substeps
  (`sim.set_config`, `commands.md`).
- Colliders with a radius below `MIN_RADIUS` are rejected rather than clamped.

## 7. Errors

| Condition | Error |
|---|---|
| Shape fails §1 validation (including a `ConvexHull` of fewer than 4 or more than 32 vertices, or with zero volume) | `err:physics.collider_invalid_shape` |
| A placement transform with a scale component not exactly `1.0` (§1, placement scale) | `err:physics.collider_invalid_shape` (`path` `local`) at build; see §1 for the sandbox forms |
| Capsule with `a == b` | `err:physics.degenerate_capsule` |
| `Plane`, or `Heightfield`, on a non-`Static` owner | `err:physics.plane_requires_static` |
| Owner node or bone not in the asset | `err:physics.collider_owner_not_found` |
| Heightfield candidate triangles above `MAX_HEIGHTFIELD_CANDIDATES` in one step | `err:sim.limit_exceeded` (`limit` = `MAX_HEIGHTFIELD_CANDIDATES`) |

## 8. Contact limits

`MAX_CONTACTS_PER_PAIR = 4` and `MAX_MANIFOLDS = 65536` (`sim-state.md` §8). A step that would exceed `MAX_MANIFOLDS` fails with
`err:sim.limit_exceeded`.

## 9. Trigger volume shapes

A `Trigger` collider (`ColliderRole::Trigger`) takes any `ColliderShape` of §1 that is valid for its owner, including `Ellipsoid`
and `ConvexHull`. A trigger volume given as a convex hull of up to 32 vertices (ENV `TriggerSpec`,
`environments/interaction-physics.md` §2) is a `ConvexHull` collider with one `Trigger` role; GRM trigger ellipsoids are
`Ellipsoid` colliders. Each trigger collider produces its own overlap (§2 rule 5), and the entry and exit events of a volume are
those of its one collider. No decomposition is needed.

## 10. Placement, bounds, supports and the broad phase as definitions (WG-6755)

The blocks below restate sections 2, 3, 4.1 and 4.2 for the step (`solver.md` section 12). Notation as in `solver.md` section 2. The rotation matrix of a world rotation `q` has the columns `rotate(q, e_k)`, so its entry `M_ik` is component `i` of `rotate(q, e_k)` (ledger WG-6755, row K1: the text uses the matrix `M` without stating how it is built from `q`).

### 10.1 World transform and bounding boxes

A collider's world transform is the placement of its owner composed with `local`: for a `Fixed` collider `base_world`; for `Rigid(b)` the pose of the body with the translation `x_b + rotate(q_b, t_local)` and the rotation `q_b ⊗ q_local`; for `Particle(i)` the particle position with an identity rotation, `x_i + t_local` and `q_local` (the collider "takes translation only" of the particle, `sim-state.md` section 2 `ColliderFollow`; row K2). Placements have unit scale (section 1), so the scale of a world transform is `(1, 1, 1)`.

The box of section 3.1 for a margin `M`: `Box` shape: `centre ± (Σ_k |M_ik| h_k + M)` per axis `i`, the sum in the order `k = 0, 1, 2`. `Cylinder`: `centre ± (radius + M)` in X and Z and `±(half_height + M)` in Y, as written (row K3: the text takes no account of the rotation of a cylinder). `Ellipsoid`: `±(sqrt(Σ_k (M_ik r_k)²) + M)`. `Prism`, `ConvexHull`, `Heightfield`: the component-wise minimum and maximum of the transformed points (the prism's `2n` points `(v.x, y, v.y)` for `y` in `{y_min, y_max}`, the hull's vertices, the heightfield's eight corners `(i, y, j)` of the rectangle `[0, (nx − 1) cell_m] × [0, (nz − 1) cell_m]` and `y` in `{min(heights), max(heights)}`), expanded by `M`. `Plane` has no box.

```noema collider.bounds
def collider.place :: v3 -> quat -> transform -> transform.
collider.place(X, Q, Local) :=
    Transform(v3.add(X, quat.rotate(Q, translation(Local))), quat.mul(Q, rotation(Local)), v3.make(1.0, 1.0, 1.0)).

def collider.world :: sim_state -> u32 -> transform.
collider.world(S, C) :=
    Cs is array.at(colliders(S), C),
    case(follows(Cs), [ Fixed() => base_world(Cs),
                        Rigid(B) => collider.place(position(array.at(rigids(S), B)), orientation(array.at(rigids(S), B)), local(Cs)),
                        Particle(I) => collider.place(position(array.at(particles(S), I)), quat.identity(), local(Cs)) ]).

def collider.to_world :: transform -> v3 -> v3.
collider.to_world(W, P) := v3.add(translation(W), quat.rotate(rotation(W), P)).

def collider.dir_to_local :: transform -> v3 -> v3.
collider.dir_to_local(W, D) := quat.rotate(quat.conj(rotation(W)), D).

def collider.dir_to_world :: transform -> v3 -> v3.
collider.dir_to_world(W, D) := quat.rotate(rotation(W), D).

def collider.matrix_entry :: transform -> int -> int -> f64.
collider.matrix_entry(W, I, K) :=
    constraint.component(quat.rotate(rotation(W), constraint.v3_make_e(K)), I).

def collider.box_half :: transform -> v3 -> int -> f64.
collider.box_half(W, H, I) :=
    ((solver.fabs(collider.matrix_entry(W, I, 0)) * x(H)) + (solver.fabs(collider.matrix_entry(W, I, 1)) * y(H))) + (solver.fabs(collider.matrix_entry(W, I, 2)) * z(H)).

def collider.ellipsoid_half :: transform -> v3 -> int -> f64.
collider.ellipsoid_half(W, R, I) :=
    A is collider.matrix_entry(W, I, 0) * x(R),
    B is collider.matrix_entry(W, I, 1) * y(R),
    C is collider.matrix_entry(W, I, 2) * z(R),
    f64.sqrt(((A * A) + (B * B)) + (C * C)).

def collider.points_box :: array(v3) -> f64 -> pair(v3, v3).
collider.points_box(Ps, M) :=
    P0 is array.at(Ps, 0),
    Lo is array.fold(collider.min3, P0, Ps),
    Hi is array.fold(collider.max3, P0, Ps),
    pair(v3.make(x(Lo) - M, y(Lo) - M, z(Lo) - M), v3.make(x(Hi) + M, y(Hi) + M, z(Hi) + M)).

def collider.min3 :: v3 -> v3 -> v3.
collider.min3(A, B) := v3.make(solver.fmin(x(A), x(B)), solver.fmin(y(A), y(B)), solver.fmin(z(A), z(B))).

def collider.max3 :: v3 -> v3 -> v3.
collider.max3(A, B) := v3.make(solver.fmax(x(A), x(B)), solver.fmax(y(A), y(B)), solver.fmax(z(A), z(B))).

def collider.centred_box :: v3 -> v3 -> pair(v3, v3).
collider.centred_box(C, Half) := pair(v3.sub(C, Half), v3.add(C, Half)).

def collider.prism_points :: array(vec2) -> f64 -> f64 -> array(v3).
collider.prism_points(Vs, Ymin, Ymax) :=
    array.concat(array.map(collider.prism_low(Ymin), Vs), array.map(collider.prism_high(Ymax), Vs)).

def collider.prism_low :: f64 -> vec2 -> v3.
collider.prism_low(Y, V) := v3.make(x(V), Y, y(V)).

def collider.prism_high :: f64 -> vec2 -> v3.
collider.prism_high(Y, V) := v3.make(x(V), Y, y(V)).

def collider.to_world_all :: transform -> array(v3) -> array(v3).
collider.to_world_all(W, Ps) := array.map(collider.to_world(W), Ps).

def collider.field_corners :: u32 -> u32 -> f64 -> f64 -> f64 -> array(v3).
collider.field_corners(Nx, Nz, Cell, Ymin, Ymax) :=
    Mx is f64.from_int(Nx - 1) * Cell,
    Mz is f64.from_int(Nz - 1) * Cell,
    [ v3.make(0.0, Ymin, 0.0), v3.make(Mx, Ymin, 0.0), v3.make(0.0, Ymin, Mz), v3.make(Mx, Ymin, Mz),
      v3.make(0.0, Ymax, 0.0), v3.make(Mx, Ymax, 0.0), v3.make(0.0, Ymax, Mz), v3.make(Mx, Ymax, Mz) ].

def collider.height_min :: array(f64) -> f64.
collider.height_min(Hs) := array.fold(solver.fmin, array.at(Hs, 0), Hs).

def collider.height_max :: array(f64) -> f64.
collider.height_max(Hs) := array.fold(solver.fmax, array.at(Hs, 0), Hs).

def collider.box :: transform -> collider_shape -> f64 -> option(pair(v3, v3)).
collider.box(W, Sh, M) :=
    case(Sh, [
        Sphere(R) => Some(collider.centred_box(translation(W), v3.make(R + M, R + M, R + M))),
        Capsule(A, B, R) => Some(collider.points_box([ collider.to_world(W, A), collider.to_world(W, B) ], R + M)),
        Box(H) => Some(collider.centred_box(translation(W), v3.make(collider.box_half(W, H, 0) + M, collider.box_half(W, H, 1) + M, collider.box_half(W, H, 2) + M))),
        Cylinder(R, Hh) => Some(collider.centred_box(translation(W), v3.make(R + M, Hh + M, R + M))),
        Prism(Vs, Ymin, Ymax) => Some(collider.points_box(collider.to_world_all(W, collider.prism_points(Vs, Ymin, Ymax)), M)),
        Ellipsoid(R) => Some(collider.centred_box(translation(W), v3.make(collider.ellipsoid_half(W, R, 0) + M, collider.ellipsoid_half(W, R, 1) + M, collider.ellipsoid_half(W, R, 2) + M))),
        ConvexHull(Vs) => Some(collider.points_box(collider.to_world_all(W, Vs), M)),
        Plane(_, _) => None(),
        Heightfield(Nx, Nz, Cell, Hs) => Some(collider.points_box(collider.to_world_all(W, collider.field_corners(Nx, Nz, Cell, collider.height_min(Hs), collider.height_max(Hs))), M)) ]).

def collider.box_of :: sim_state -> f64 -> u32 -> option(pair(v3, v3)).
collider.box_of(S, M, C) := collider.box(collider.world(S, C), shape(array.at(colliders(S), C)), M).

def collider.margin_of :: sim_state -> f64.
collider.margin_of(S) := 0.002 + ((2.0 * max_speed(config(S))) / f64.from_int(step_rate(config(S)))).
```

`collider.margin_of` is `CONTACT_MARGIN + MOTION_MARGIN` of section 3.1 (`2 · max_speed / step_rate`, the product first). The boxes of the solid colliders for the vegetation fields (`forces-fields.md` section 6) are those of margin zero, of every `Solid` collider but a plane whose y range overlaps `[0, blade_height]`, in collider index order:

```noema collider.solid_boxes
def collider.is_solid :: collider_state -> bool.
collider.is_solid(Cs) := case(role(Cs), [ Solid() => true, Trigger() => false ]).

def collider.cat :: array(pair(v3, v3)) -> array(pair(v3, v3)) -> array(pair(v3, v3)).
collider.cat(A, B) := array.concat(A, B).

def collider.solid_box_at :: sim_state -> f64 -> u32 -> array(pair(v3, v3)).
collider.solid_box_at(S, Blade, C) :=
    ( collider.is_solid(array.at(colliders(S), C))
      -> case(collider.box_of(S, 0.0, C),
              [ None() => [],
                Some(B) => ( y(snd(B)) >= 0.0 and y(fst(B)) =< Blade -> [ B ] ; [] ) ])
      ; [] ).

def collider.solid_boxes :: sim_state -> f64 -> array(pair(v3, v3)).
collider.solid_boxes(S, Blade) :=
    array.fold(collider.cat, [], array.tabulate(array.len(colliders(S)), C, collider.solid_box_at(S, Blade, C))).
```

### 10.2 Support functions

The support of each shape in a world direction `d` (not normalised), section 4.2 step 1. The direction is taken to collider space (`rotate(conj(q), d)`), the support computed there, and the point taken back (`t + rotate(q, s)`). `sign(0) = +1`: `sign(v) = -1` only when `v < 0.0`. A zero direction in collider space (`d · d == 0.0`) is the unit direction `(0, 1, 0)` for `Sphere`, `Capsule` and `Ellipsoid`; the other kinds use their rules as written. The count of one degenerate projection that a zero direction adds (section 4.2 step 1, `solver.md` section 6) is not made by these value functions: the supports reached through the manifold of section 5.1 take the non-zero directions `n ± ε t`, and the supports inside GJK and EPA belong to the named hole of section 10.4 (ledger WG-6755, question Q3). The ties of a `Prism` take the vertices in index order, `y_min` before `y_max` of one vertex (row K4); the products of the ellipsoid are `(r_k · r_k) · d_k` and `(r_k · r_k) · (d_k · d_k)` (row K5).

```noema collider.support
def collider.sign_of :: f64 -> f64.
collider.sign_of(V) := ( V < 0.0 -> 0.0 - 1.0 ; 1.0 ).

def collider.unit_up :: v3.
collider.unit_up := v3.make(0.0, 1.0, 0.0).

def collider.radial :: f64 -> v3 -> v3.
collider.radial(R, D) := v3.div(v3.scale(D, R), solver.length(D)).

def collider.best_point :: v3 -> pair(v3, f64) -> v3 -> pair(v3, f64).
collider.best_point(D, Best, P) := ( v3.dot(P, D) > snd(Best) -> pair(P, v3.dot(P, D)) ; Best ).

def collider.best_of :: v3 -> array(v3) -> v3.
collider.best_of(D, Ps) :=
    fst(array.fold(collider.best_point(D), pair(array.at(Ps, 0), v3.dot(array.at(Ps, 0), D)), Ps)).

def collider.local_support :: collider_shape -> v3 -> v3.
collider.local_support(Sh, D) :=
    case(Sh, [
        Sphere(R) => ( v3.dot(D, D) == 0.0 -> v3.scale(collider.unit_up, R) ; collider.radial(R, D) ),
        Capsule(A, B, R) =>
            ( Dd is ( v3.dot(D, D) == 0.0 -> collider.unit_up ; D ),
              v3.add(( v3.dot(B, Dd) > v3.dot(A, Dd) -> B ; A ), collider.radial(R, Dd)) ),
        Box(H) => v3.make(collider.sign_of(x(D)) * x(H), collider.sign_of(y(D)) * y(H), collider.sign_of(z(D)) * z(H)),
        Cylinder(R, Hh) =>
            ( Rad is v3.make(x(D), 0.0, z(D)),
              v3.add(( v3.dot(Rad, Rad) == 0.0 -> v3.zero ; collider.radial(R, Rad) ), v3.make(0.0, collider.sign_of(y(D)) * Hh, 0.0)) ),
        Prism(Vs, Ymin, Ymax) => collider.best_of(D, collider.prism_interleaved(Vs, Ymin, Ymax)),
        Ellipsoid(R) =>
            ( Dd is ( v3.dot(D, D) == 0.0 -> collider.unit_up ; D ),
              v3.div(v3.make((x(R) * x(R)) * x(Dd), (y(R) * y(R)) * y(Dd), (z(R) * z(R)) * z(Dd)), collider.ellipsoid_norm(R, Dd)) ),
        ConvexHull(Vs) => collider.best_of(D, Vs),
        Plane(_, _) => v3.zero,
        Heightfield(_, _, _, _) => v3.zero ]).

def collider.ellipsoid_norm :: v3 -> v3 -> f64.
collider.ellipsoid_norm(R, D) :=
    f64.sqrt((((x(R) * x(R)) * (x(D) * x(D))) + ((y(R) * y(R)) * (y(D) * y(D)))) + ((z(R) * z(R)) * (z(D) * z(D)))).

def collider.prism_interleaved :: array(vec2) -> f64 -> f64 -> array(v3).
collider.prism_interleaved(Vs, Ymin, Ymax) :=
    array.tabulate(2 * array.len(Vs), K,
        ( K rem 2 == 0 -> collider.prism_low(Ymin, array.at(Vs, K / 2)) ; collider.prism_high(Ymax, array.at(Vs, K / 2)) )).

def collider.support :: transform -> collider_shape -> v3 -> v3.
collider.support(W, Sh, D) := collider.to_world(W, collider.local_support(Sh, collider.dir_to_local(W, D))).
```

### 10.3 Pair admission and the sweep

Section 2 rules 1 to 4 for a pair of solid colliders `(i, j)`, `i < j`, and section 3.2. The inverse mass of a side is that of its body (`Fixed` colliders have none: `0.0`). Rule 2 names the same body when both colliders follow the same rigid body or the same particle (`Fixed` colliders belong to no body). Rule 4 reads two rigid bodies as adjacent joints when a `Hinge`, `Ball` or `ConeTwist` constraint names both (ledger WG-6755, row K9); it is applied unless `self_collide_joints` is true. The endpoints of the sweep are sorted by `(value, index, kind)` with the total order of `f64` (`total_cmp`: `-0.0` before `+0.0`, no `NaN` reaches the sort, `determinism.md` section 5). The active set is kept sorted by index. A plane is paired with every other collider by the admission rules (section 3.1), and those pairs join the pairs of the sweep before the final sort by `(i, j)` (row K10).

```noema collider.pairs
def collider.inv_mass_of :: sim_state -> u32 -> f64.
collider.inv_mass_of(S, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => 0.0, Rigid(B) => inv_mass(array.at(rigids(S), B)), Particle(I) => inv_mass(array.at(particles(S), I)) ]).

def collider.same_body :: sim_state -> u32 -> u32 -> bool.
collider.same_body(S, A, B) :=
    case(follows(array.at(colliders(S), A)), [ Fixed() => false,
        Rigid(I) => follows(array.at(colliders(S), B)) == follows(array.at(colliders(S), A)),
        Particle(I) => follows(array.at(colliders(S), B)) == follows(array.at(colliders(S), A)) ]).

def collider.joint_names :: u32 -> u32 -> constraint_state -> bool.
collider.joint_names(A, B, Cs) :=
    case(kind(Cs), [
        Hinge(Ea, Eb, _, _, _, _, _) => collider.endpoints_are(A, B, Ea, Eb),
        Ball(Ea, Eb) => collider.endpoints_are(A, B, Ea, Eb),
        ConeTwist(Ea, Eb, _, _, _, _, _, _, _, _, _) => collider.endpoints_are(A, B, Ea, Eb),
        Distance(_, _, _, _, _) => false, Spring(_, _, _, _, _) => false, Anchor(_, _, _) => false,
        AngularLimit(_, _, _, _, _, _) => false, Bending(_, _, _, _) => false, Dihedral(_, _, _) => false ]).

def collider.rigid_target :: u32 -> endpoint_target.
collider.rigid_target(I) := Rigid(I).

def collider.endpoints_are :: u32 -> u32 -> endpoint -> endpoint -> bool.
collider.endpoints_are(A, B, Ea, Eb) :=
    ( target(Ea) == collider.rigid_target(A) and target(Eb) == collider.rigid_target(B) )
    or ( target(Ea) == collider.rigid_target(B) and target(Eb) == collider.rigid_target(A) ).

def collider.adjacent :: sim_state -> u32 -> u32 -> bool.
collider.adjacent(S, Ca, Cb) :=
    case(follows(array.at(colliders(S), Ca)), [ Fixed() => false, Particle(_) => false,
        Rigid(A) => case(follows(array.at(colliders(S), Cb)), [ Fixed() => false, Particle(_) => false,
            Rigid(B) => array.any(constraints(S), collider.joint_names(A, B)) ]) ]).

def collider.layers_ok :: collider_state -> collider_state -> bool.
collider.layers_ok(A, B) := (layer(A) /\ mask(B)) \== 0 and (layer(B) /\ mask(A)) \== 0.

def collider.contact_pair :: sim_state -> u32 -> u32 -> bool.
collider.contact_pair(S, I, J) :=
    A is array.at(colliders(S), I),
    B is array.at(colliders(S), J),
    collider.is_solid(A) and collider.is_solid(B)
    and collider.layers_ok(A, B)
    and (\+ collider.same_body(S, I, J))
    and (collider.inv_mass_of(S, I) + collider.inv_mass_of(S, J)) > 0.0
    and ( self_collide_joints(config(S)) or \+ collider.adjacent(S, I, J) ).

def collider.box_at :: array(option(pair(v3, v3))) -> int -> pair(v3, v3).
collider.box_at(Boxes, C) := case(array.at(Boxes, C), [ Some(B) => B, None() => pair(v3.zero, v3.zero) ]).

def collider.total_less :: f64 -> f64 -> bool.
collider.total_less(A, B) :=
    ( A < B -> true
    ; A > B -> false
    ; A == 0.0 -> ( (1.0 / A) < 0.0 and (1.0 / B) > 0.0 )
    ; false ).

def collider.endpoint_before :: pair(f64, pair(int, int)) -> pair(f64, pair(int, int)) -> bool.
collider.endpoint_before(P, Q) :=
    ( collider.total_less(fst(P), fst(Q)) -> true
    ; collider.total_less(fst(Q), fst(P)) -> false
    ; fst(snd(P)) < fst(snd(Q)) -> true
    ; fst(snd(P)) > fst(snd(Q)) -> false
    ; snd(snd(P)) < snd(snd(Q)) ).

def collider.endpoints_of :: array(option(pair(v3, v3))) -> int -> array(pair(f64, pair(int, int))).
collider.endpoints_of(Boxes, C) :=
    case(array.at(Boxes, C), [ None() => [],
        Some(B) => [ pair(x(fst(B)), pair(C, 0)), pair(x(snd(B)), pair(C, 1)) ] ]).

def collider.cat_endpoints :: array(pair(f64, pair(int, int))) -> array(pair(f64, pair(int, int))) -> array(pair(f64, pair(int, int))).
collider.cat_endpoints(A, B) := array.concat(A, B).

def collider.overlap_yz :: array(option(pair(v3, v3))) -> int -> int -> bool.
collider.overlap_yz(Boxes, C, A) :=
    Bc is collider.box_at(Boxes, C),
    Ba is collider.box_at(Boxes, A),
    y(fst(Bc)) =< y(snd(Ba)) and y(fst(Ba)) =< y(snd(Bc)) and z(fst(Bc)) =< z(snd(Ba)) and z(fst(Ba)) =< z(snd(Bc)).

def collider.pair_of :: int -> int -> pair(int, int).
collider.pair_of(A, B) := ( A < B -> pair(A, B) ; pair(B, A) ).

def collider.new_pairs :: array(option(pair(v3, v3))) -> array(int) -> int -> array(pair(int, int)).
collider.new_pairs(Boxes, Active, C) :=
    array.map(collider.pair_of_with(C), array.filter(collider.overlap_yz(Boxes, C), Active)).

def collider.pair_of_with :: int -> int -> pair(int, int).
collider.pair_of_with(C, A) := collider.pair_of(A, C).

def collider.differs :: int -> int -> bool.
collider.differs(C, A) := A \== C.

def collider.sweep_step :: array(option(pair(v3, v3))) -> pair(array(int), array(pair(int, int))) -> pair(f64, pair(int, int)) -> pair(array(int), array(pair(int, int))).
collider.sweep_step(Boxes, State, E) :=
    C is fst(snd(E)),
    ( snd(snd(E)) == 0
      -> pair(array.sort(array.push(fst(State), C)), array.concat(snd(State), collider.new_pairs(Boxes, fst(State), C)))
      ; pair(array.filter(collider.differs(C), fst(State)), snd(State)) ).

def collider.pair_before :: pair(int, int) -> pair(int, int) -> bool.
collider.pair_before(P, Q) := fst(P) < fst(Q) or (fst(P) == fst(Q) and snd(P) < snd(Q)).

def collider.is_plane :: collider_state -> bool.
collider.is_plane(Cs) := case(shape(Cs), [ Plane(_, _) => true, Sphere(_) => false, Capsule(_, _, _) => false, Box(_) => false, Cylinder(_, _) => false,
                                           Prism(_, _, _) => false, Ellipsoid(_) => false, ConvexHull(_) => false, Heightfield(_, _, _, _) => false ]).

def collider.plane_pairs_of :: sim_state -> int -> array(pair(int, int)).
collider.plane_pairs_of(S, P) :=
    ( collider.is_plane(array.at(colliders(S), P))
      -> array.map(collider.pair_of_with(P), array.filter(collider.differs(P), array.range(0, array.len(colliders(S)))))
      ; [] ).

def collider.cat_pairs :: array(pair(int, int)) -> array(pair(int, int)) -> array(pair(int, int)).
collider.cat_pairs(A, B) := array.concat(A, B).

def collider.admitted :: sim_state -> pair(int, int) -> bool.
collider.admitted(S, P) := collider.contact_pair(S, fst(P), snd(P)).

def collider.unique_pair :: array(pair(int, int)) -> int -> bool.
collider.unique_pair(Ps, K) := ( K == 0 or array.at(Ps, K) \== array.at(Ps, K - 1) ).

def collider.dedupe :: array(pair(int, int)) -> array(pair(int, int)).
collider.dedupe(Ps) :=
    array.fold(collider.keep_unique(Ps), [], array.range(0, array.len(Ps))).

def collider.keep_unique :: array(pair(int, int)) -> array(pair(int, int)) -> int -> array(pair(int, int)).
collider.keep_unique(Ps, Acc, K) := ( collider.unique_pair(Ps, K) -> array.push(Acc, array.at(Ps, K)) ; Acc ).

def collider.broad_pairs :: sim_state -> array(pair(int, int)).
collider.broad_pairs(S) :=
    Boxes is array.tabulate(array.len(colliders(S)), C, collider.box_of(S, collider.margin_of(S), C)),
    Sorted is array.sort(array.fold(collider.cat_endpoints, [], array.map(collider.endpoints_of(Boxes), array.range(0, array.len(colliders(S))))), collider.endpoint_before),
    Swept is snd(array.fold(collider.sweep_step(Boxes), pair([], []), Sorted)),
    All is array.sort(array.concat(Swept, array.fold(collider.cat_pairs, [], array.map(collider.plane_pairs_of(S), array.range(0, array.len(colliders(S)))))), collider.pair_before),
    array.filter(collider.admitted(S), collider.dedupe(All)).
```

### 10.4 The narrow phase and the manifold

Section 4.1 for the analytic pairs and section 5.1 for the points. A pair is oriented so that a `Plane` or a `Heightfield` is side `b` (the normal of section 4.1 is the plane's `normal`, "from b toward a", so the plane is `b`; ledger WG-6755, row K11). The closest points of segments (`narrow.capsule_pair`), GJK and EPA (`narrow.gjk_epa`) are stated in section 10.5, and the contact data of a heightfield (`collider.heightfield_manifolds`) in section 10.6 (ADR-1167 decisions 3 and 4).

A `Plane` pair: `s = normal · p − offset` where `p` is the support of the convex side in the direction `−n`, taken in the plane's collider space (the plane is `{ x : normal · x < offset }` in that space), and `n` the plane normal in world space (row K12). A sphere pair: `s = |c_a − c_b| − (r_a + r_b)` and `n = (c_a − c_b) / |c_a − c_b|`, `(0, 1, 0)` when the centres coincide.

`collider.body_of` is the body of a collider that has one. A `Fixed` collider has none, and `collider.body_of` reads it as the zero body_ref `Rigid(0)`; `solver.overlap_with` pairs the body only with a collider that is not static, and `solver.collider_static` is true for every `Fixed` collider, so that value is never paired (section 12.11 of `solver.md`).

```noema collider.narrow
def collider.is_surface :: collider_state -> bool.
collider.is_surface(Cs) :=
    case(shape(Cs), [ Plane(_, _) => true, Heightfield(_, _, _, _) => true, Sphere(_) => false, Capsule(_, _, _) => false, Box(_) => false,
                      Cylinder(_, _) => false, Prism(_, _, _) => false, Ellipsoid(_) => false, ConvexHull(_) => false ]).

def collider.oriented :: sim_state -> int -> int -> pair(u32, u32).
collider.oriented(S, I, J) :=
    ( collider.is_surface(array.at(colliders(S), I)) and (\+ collider.is_surface(array.at(colliders(S), J))) -> pair(J, I) ; pair(I, J) ).

def collider.sphere_radius :: collider_shape -> f64.
collider.sphere_radius(Sh) := case(Sh, [ Sphere(R) => R, Capsule(_, _, R) => R, _ => 0.0 ]).

def collider.is_round :: collider_shape -> bool.
collider.is_round(Sh) := case(Sh, [ Sphere(_) => true, Capsule(_, _, _) => true, _ => false ]).

def collider.is_sphere :: collider_shape -> bool.
collider.is_sphere(Sh) := case(Sh, [ Sphere(_) => true, _ => false ]).

def collider.to_local :: transform -> v3 -> v3.
collider.to_local(W, P) := quat.rotate(quat.conj(rotation(W)), v3.sub(P, translation(W))).

def collider.plane_sd :: transform -> v3 -> f64 -> v3 -> f64.
collider.plane_sd(Wp, N, Off, P) := v3.dot(N, collider.to_local(Wp, P)) - Off.

def collider.sphere_pair :: transform -> f64 -> transform -> f64 -> pair(f64, v3).
collider.sphere_pair(Wa, Ra, Wb, Rb) :=
    D is v3.sub(translation(Wa), translation(Wb)),
    L is solver.length(D),
    pair(L - (Ra + Rb), ( L == 0.0 -> collider.unit_up ; v3.div(D, L) )).

def collider.convex_sep :: transform -> collider_shape -> transform -> collider_shape -> pair(f64, v3).
collider.convex_sep(Wa, Sa, Wb, Sb) :=
    ( collider.is_sphere(Sa) and collider.is_sphere(Sb) -> collider.sphere_pair(Wa, collider.sphere_radius(Sa), Wb, collider.sphere_radius(Sb))
    ; collider.is_round(Sa) and collider.is_round(Sb) -> narrow.capsule_pair(Wa, Sa, Wb, Sb)
    ; narrow.gjk_epa(Wa, Sa, Wb, Sb) ).

def collider.separation :: sim_state -> u32 -> u32 -> pair(f64, v3).
collider.separation(S, A, B) :=
    Wa is collider.world(S, A),
    Wb is collider.world(S, B),
    Sa is shape(array.at(colliders(S), A)),
    case(shape(array.at(colliders(S), B)), [
        Plane(N, Off) =>
            ( Nw is quat.rotate(rotation(Wb), N),
              pair(collider.plane_sd(Wb, N, Off, collider.support(Wa, Sa, v3.neg(Nw))), Nw) ),
        Sphere(_) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        Capsule(_, _, _) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        Box(_) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        Cylinder(_, _) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        Prism(_, _, _) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        Ellipsoid(_) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        ConvexHull(_) => collider.convex_sep(Wa, Sa, Wb, shape(array.at(colliders(S), B))),
        Heightfield(_, _, _, _) => pair(0.0, v3.zero) ]).
```

The points of section 5.1. `Qa` is the support of side `a` in a direction, and the point of side `b` is `support_b` of the opposite direction for a convex side or, for a plane, the projection of `Qa` onto the plane along `n` (`collider.b_point`, section 5.1 plane rules). The separation of a point is `n · (q_a − q_b)` (the worked case of AC-PHY-010.5 gives `−0.05` for its deepest point; ledger row K13: the text defines `s_k(0)` for `ManifoldPoint` and uses it in step 4 without a formula). The tangent basis, the offsets `ε = 0.05` and the kept points are those of steps 1 to 5; "within `1e-6` m" is a distance `<= 1e-6` (row K14).

```noema collider.manifold
def collider.tangent_basis :: v3 -> pair(v3, v3).
collider.tangent_basis(N) :=
    Ax is solver.fabs(x(N)),
    Ay is solver.fabs(y(N)),
    Az is solver.fabs(z(N)),
    K is ( Ax =< Ay and Ax =< Az -> 0 ; Ay =< Az -> 1 ; 2 ),
    C is v3.cross(N, constraint.v3_make_e(K)),
    E1 is v3.div(C, solver.length(C)),
    pair(E1, v3.cross(N, E1)).

def collider.b_point :: transform -> collider_shape -> v3 -> v3 -> v3.
collider.b_point(Wb, Sb, D, Qa) :=
    case(Sb, [ Plane(N, Off) => v3.sub(Qa, v3.scale(quat.rotate(rotation(Wb), N), collider.plane_sd(Wb, N, Off, Qa))),
               _ => collider.support(Wb, Sb, D) ]).

def collider.candidate :: transform -> collider_shape -> transform -> collider_shape -> v3 -> v3 -> pair(v3, f64).
collider.candidate(Wa, Sa, Wb, Sb, N, T) :=
    Qa is collider.support(Wa, Sa, v3.add(v3.neg(N), v3.scale(T, 0.05))),
    Qb is collider.b_point(Wb, Sb, v3.add(N, v3.scale(T, 0.05)), Qa),
    pair(v3.div(v3.add(Qb, Qa), 2.0), v3.dot(N, v3.sub(Qa, Qb))).

def collider.close_to :: v3 -> pair(v3, f64) -> bool.
collider.close_to(P, Kept) := solver.length(v3.sub(P, fst(Kept))) =< 0.000001.

def collider.keep_point :: f64 -> array(pair(v3, f64)) -> pair(v3, f64) -> array(pair(v3, f64)).
collider.keep_point(Deepest, Kept, C) :=
    ( array.any(Kept, collider.close_to(fst(C))) or (snd(C) - Deepest) > 0.01 or array.len(Kept) >= 4 -> Kept ; array.push(Kept, C) ).

def collider.min_sep :: array(pair(v3, f64)) -> f64.
collider.min_sep(Cs) := array.fold(collider.min_of_cand, snd(array.at(Cs, 0)), Cs).

def collider.min_of_cand :: f64 -> pair(v3, f64) -> f64.
collider.min_of_cand(Acc, C) := solver.fmin(Acc, snd(C)).

def collider.generic_points :: transform -> collider_shape -> transform -> collider_shape -> v3 -> array(pair(v3, f64)).
collider.generic_points(Wa, Sa, Wb, Sb, N) :=
    Basis is collider.tangent_basis(N),
    Cs is [ collider.candidate(Wa, Sa, Wb, Sb, N, v3.zero),
            collider.candidate(Wa, Sa, Wb, Sb, N, fst(Basis)),
            collider.candidate(Wa, Sa, Wb, Sb, N, v3.neg(fst(Basis))),
            collider.candidate(Wa, Sa, Wb, Sb, N, snd(Basis)),
            collider.candidate(Wa, Sa, Wb, Sb, N, v3.neg(snd(Basis))) ],
    array.fold(collider.keep_point(collider.min_sep(Cs)), [], Cs).

def collider.box_corners :: v3 -> array(v3).
collider.box_corners(H) :=
    array.tabulate(8, K, v3.make(( K rem 2 == 0 -> 0.0 - x(H) ; x(H) ), ( (K / 2) rem 2 == 0 -> 0.0 - y(H) ; y(H) ), ( K / 4 == 0 -> 0.0 - z(H) ; z(H) ))).

def collider.vertex_candidate :: transform -> collider_shape -> transform -> collider_shape -> v3 -> v3 -> pair(v3, f64).
collider.vertex_candidate(Wa, Sa, Wb, Sb, N, Qa) :=
    Qb is collider.b_point(Wb, Sb, N, Qa),
    pair(v3.div(v3.add(Qb, Qa), 2.0), v3.dot(N, v3.sub(Qa, Qb))).

def collider.sep_before :: pair(v3, f64) -> pair(v3, f64) -> bool.
collider.sep_before(P, Q) := snd(P) < snd(Q).

def collider.lowest_four :: transform -> collider_shape -> transform -> collider_shape -> v3 -> array(v3) -> array(pair(v3, f64)).
collider.lowest_four(Wa, Sa, Wb, Sb, N, Local) :=
    Sorted is array.sort(array.map(collider.vertex_candidate(Wa, Sa, Wb, Sb, N), collider.to_world_all(Wa, Local)), collider.sep_before),
    array.tabulate(solver.imin(4, array.len(Sorted)), K, array.at(Sorted, K)).

def collider.points_of :: transform -> collider_shape -> transform -> collider_shape -> v3 -> array(pair(v3, f64)).
collider.points_of(Wa, Sa, Wb, Sb, N) :=
    case(Sb, [
        Plane(_, _) => case(Sa, [
            Box(H) => collider.lowest_four(Wa, Sa, Wb, Sb, N, collider.box_corners(H)),
            Prism(Vs, Ymin, Ymax) => collider.lowest_four(Wa, Sa, Wb, Sb, N, collider.prism_interleaved(Vs, Ymin, Ymax)),
            Sphere(_) => [ collider.candidate(Wa, Sa, Wb, Sb, N, v3.zero) ],
            _ => collider.generic_points(Wa, Sa, Wb, Sb, N) ]),
        _ => collider.generic_points(Wa, Sa, Wb, Sb, N) ]).

def solver.imin :: int -> int -> int.
solver.imin(A, B) := ( B < A -> B ; A ).

def collider.com_of :: sim_state -> u32 -> v3.
collider.com_of(S, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => v3.zero, Rigid(B) => position(array.at(rigids(S), B)), Particle(I) => position(array.at(particles(S), I)) ]).

def collider.manifold_point :: v3 -> v3 -> pair(v3, f64) -> manifold_point.
collider.manifold_point(Com_a, Com_b, P) := ManifoldPoint(fst(P), snd(P), v3.sub(fst(P), Com_a), v3.sub(fst(P), Com_b)).

def collider.body_ref :: sim_state -> u32 -> option(body_ref).
collider.body_ref(S, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => None(), Rigid(B) => Some(solver.rref(B)), Particle(I) => Some(solver.pref(I)) ]).

def collider.body_of :: sim_state -> u32 -> body_ref.
collider.body_of(S, C) := case(collider.body_ref(S, C), [ Some(B) => B, None() => Rigid(0) ]).

def collider.material_of :: sim_state -> u32 -> physical_material.
collider.material_of(S, C) := material(array.at(colliders(S), C)).

def collider.build_manifold :: sim_state -> u32 -> u32 -> v3 -> array(pair(v3, f64)) -> contact_manifold.
collider.build_manifold(S, A, B, N, Pts) :=
    Ma is collider.material_of(S, A),
    Mb is collider.material_of(S, B),
    ContactManifold(A, B, collider.body_ref(S, A), collider.body_ref(S, B), N,
        array.map(collider.manifold_point(collider.com_of(S, A), collider.com_of(S, B)), Pts),
        solver.friction_coefficient(static_friction(Ma), static_friction(Mb)),
        solver.friction_coefficient(dynamic_friction(Ma), dynamic_friction(Mb)),
        solver.fmax(restitution(Ma), restitution(Mb))).

def collider.pair_manifold :: sim_state -> u32 -> u32 -> array(contact_manifold).
collider.pair_manifold(S, A, B) :=
    Sep is collider.separation(S, A, B),
    Pts is collider.points_of(collider.world(S, A), shape(array.at(colliders(S), A)), collider.world(S, B), shape(array.at(colliders(S), B)), snd(Sep)),
    ( fst(Sep) < collider.margin_of(S) and array.len(Pts) > 0 -> [ collider.build_manifold(S, A, B, snd(Sep), Pts) ] ; [] ).

def collider.is_heightfield :: collider_state -> bool.
collider.is_heightfield(Cs) :=
    case(shape(Cs), [ Heightfield(_, _, _, _) => true, _ => false ]).

def collider.pair_manifolds :: sim_state -> pair(int, int) -> result(array(contact_manifold), str).
collider.pair_manifolds(S, P) :=
    O is collider.oriented(S, fst(P), snd(P)),
    ( collider.is_heightfield(array.at(colliders(S), snd(O)))
      -> collider.heightfield_manifolds(S, fst(O), snd(O))
      ; Ok(collider.pair_manifold(S, fst(O), snd(O))) ).

def collider.manifolds :: sim_state -> result(array(contact_manifold), str).
collider.manifolds(S) :=
    R is array.fold(collider.append_pair(S), Ok([]), collider.broad_pairs(S)),
    case(R, [ Err(E) => Err(E),
              Ok(Ms) => ( array.len(Ms) > 65536 -> Err("sim.limit_exceeded") ; Ok(Ms) ) ]).

def collider.append_pair :: sim_state -> result(array(contact_manifold), str) -> pair(int, int) -> result(array(contact_manifold), str).
collider.append_pair(S, Acc, P) :=
    case(Acc, [ Err(E) => Err(E),
                Ok(Ms) => case(collider.pair_manifolds(S, P), [ Err(E) => Err(E), Ok(New) => Ok(array.concat(Ms, New)) ]) ]).
```

### 10.5 Closest points of segments, GJK and EPA (ADR-1167 decision 3)

**Segments.** A sphere is the segment of its centre (both endpoints the world centre), a capsule the segment `[a, b]` taken to world space (`collider.to_world`); the radius is added after the closest points are found. The closest points of the segments `p1 q1` and `p2 q2` are those of Ericson, *Real-Time Collision Detection* (2005), section 5.1.9 (`ClosestPtSegmentSegment`), with `d1 = q1 − p1`, `d2 = q2 − p2`, `r = p1 − p2`, `a = d1 · d1`, `e = d2 · d2`, `f = d2 · r`, in this order:

1. `a = 0` and `e = 0` (two spheres: not reached, `collider.sphere_pair` covers them): `s = t = 0`. `a = 0`: `s = 0`, `t = clamp(f / e, 0, 1)`. Otherwise `c = d1 · r`; `e = 0` (a sphere against a capsule): `t = 0`, `s = clamp(−c / a, 0, 1)`.
2. Both capsules: `b = d1 · d2`. The segments are parallel when `|d1 × d2|² < 1e-18` (section 4.1), and then `s = 0` (the endpoint `a` of the first segment), `t = clamp(f / e, 0, 1)`. Otherwise `denom = a · e − b²`, `s = clamp((b f − c e) / denom, 0, 1)`, `t = (b s + f) / e`; if `t < 0` then `t = 0` and `s = clamp(−c / a, 0, 1)`; if `t > 1` then `t = 1` and `s = clamp((b − c) / a, 0, 1)`.
3. `p = p1 + d1 s`, `q = p2 + d2 t`, `|p − q|` by `solver.length`, the separation `|p − q| − (r_a + r_b)`, the normal `(p − q) / |p − q|` and `(0, 1, 0)` when `|p − q| = 0.0` exactly (section 4.1). Each product and sum is one operation in the order written; `clamp` is `f64.clamp` (`solver.fmin`, `solver.fmax`).

**GJK** (Gilbert, Johnson and Keerthi, "A fast procedure for computing the distance between complex objects in three-dimensional space", 1988) on the Minkowski difference `A − B`, whose support in the direction `d` is `s(d) = support_A(d) − support_B(−d)` (`collider.support`). The simplex holds at most four points `w_i`; `v` is the point of its convex hull nearest to the origin. The evaluation order of one iteration, at most `GJK_MAX_ITER = 64` iterations, in this order:

1. The first support point is `s(d_0)` with `d_0 = c_a − c_b` (the world origins of the two colliders), or `(1, 0, 0)` when `d_0 · d_0 < 1e-24`.
2. If the simplex has four points (the origin is inside the tetrahedron or on its boundary), the pair **overlaps** and EPA runs.
3. If `v · v < 1e-24`, the search direction `−v` is zero: the origin lies on the simplex, so the pair overlaps or touches. This is a **degenerate projection** and one is counted (`degenerate_projections`, `solver.md` §6). No support call has a zero direction. The simplex is completed to a tetrahedron by supports of the fixed directions `(1,0,0)`, `(−1,0,0)`, `(0,1,0)`, `(0,−1,0)`, `(0,0,1)`, `(0,0,−1)` in this order, each added when it raises the dimension of the simplex (a point different from the first, a point off the line, a point off the plane, by the tolerance `1e-24` on the squared length, the squared area and the absolute volume), and EPA runs on it; the origin lies on or in that tetrahedron, since it lies on the simplex. If no tetrahedron can be formed (a flat difference) the pair is reported with separation `0.0` and the normal `(c_a − c_b)` normalised (`(0, 1, 0)` when it is shorter than `1e-12`) (ledger WG-6759, row G1).

**Coincident centres of a sphere and a box** (ADR-1167 follow-up, Q-E4, owner-approved 2026-12-12). When the centres of the two colliders coincide (`|c_a − c_b|² < 1e-24`) and one side is a `Sphere` of radius `r` and the other a `Box` of half extents `h`, GJK is not run: the pair is reported with separation `−(r + h_k)`, `k` the axis of the smallest half extent, the lower axis index on a tie (`h_x ≤ h_y`, `h_x ≤ h_z` gives `x`; else `h_y ≤ h_z` gives `y`; else `z`), and the normal from `B` toward `A` (section 4.1): the positive world direction `R_box e_k` of that box axis when the sphere is `A`, its negation `−R_box e_k` when the box is `A`, so the sphere leaves along `+R_box e_k` whichever order the pair has (`narrow.coincident_box`); one degenerate projection is counted. The box face nearest the sphere's centre is the face with the smallest half extent; the consequence the owner accepted is that a sphere centred in a tall narrow box leaves through its side (REQ-PHY-087).
4. Otherwise `w = s(−v)` and the gap `|v| − (v · w) / |v|`. When the gap is `< 1e-12` m (the tolerance of section 4.2) the pair is **separated**: separation `|v|`, normal `v / |v|` (from `B` toward `A`).
5. Otherwise `w` is appended and the simplex is reduced to the feature nearest to the origin by the fixed branch order vertex, edge, triangle, tetrahedron (`narrow.closest`): the vertex is `v = w_0`; the edge uses `t = −w_0 · (w_1 − w_0) / |w_1 − w_0|²` clamped to a vertex when `t ≤ 0` or `t ≥ 1`; the triangle is Ericson section 5.1.5 (`ClosestPtPointTriangle` with `p = 0`) in the region order a, b, ab, c, ac, bc, interior; the tetrahedron is *inside* when the four signed volumes of the origin replacing each vertex have the sign of the volume of the tetrahedron (zero counts as the same sign; a flat tetrahedron is never inside), and otherwise the nearest of its four faces in the order `bcd`, `acd`, `abd`, `abc`, ties resolved by the lower face index. The nearest feature is kept as the new simplex, so ties between equal distances keep the lower support-point index. This is the closest-point result of Johnson's sub-algorithm of the 1988 paper.
6. After 64 iterations without a verdict the pair is reported as separated with the current `v`.

**EPA** (van den Bergen, "Proximity queries and penetration depth computation on 3D game objects", 2001) on the four points of the overlapping simplex, whose faces are oriented outward by the sign of the tetrahedron volume. At most `EPA_MAX_ITER = 64` iterations, each in this order: the face with the smallest distance `n · v_i` is chosen (faces of area `|cross| < 1e-12` are not candidates, ties go to the lower face index); `w = s(n)`; when `n · w − distance < 1e-10` m the face is the answer, depth `distance` and normal `n`; otherwise the faces with `cross · (w − v_i) > 0` are removed, the edges of the removed faces that no other removed face has in the opposite direction form the horizon, and each horizon edge `(a, b)` makes the face `(a, b, w)`. The separation is `−depth`. When 64 iterations are reached the best face of the polytope is the answer and one `penetration_clipped` is counted; when no face is a candidate one degenerate projection is counted and the result is the flat case of item 3. `narrow.gjk_full` returns `((separation, normal), (degenerate, clipped))`; `narrow.gjk_epa` is its first member and `narrow.gjk_counts` the second.

```noema collider.gjk
def narrow.seg_of :: transform -> collider_shape -> pair(v3, v3).
narrow.seg_of(W, Sh) :=
    case(Sh, [ Capsule(A, B, _) => pair(collider.to_world(W, A), collider.to_world(W, B)),
               Sphere(_) => pair(translation(W), translation(W)),
               _ => pair(translation(W), translation(W)) ]).

def narrow.clamp01 :: f64 -> f64.
narrow.clamp01(X) := f64.clamp(X, 0.0, 1.0).

def narrow.seg_params :: v3 -> v3 -> v3 -> v3 -> pair(f64, f64).
narrow.seg_params(P1, Q1, P2, Q2) :=
    D1 is v3.sub(Q1, P1),
    D2 is v3.sub(Q2, P2),
    R is v3.sub(P1, P2),
    A is v3.dot(D1, D1),
    E is v3.dot(D2, D2),
    F is v3.dot(D2, R),
    C is v3.dot(D1, R),
    B is v3.dot(D1, D2),
    Cr is v3.cross(D1, D2),
    Den is (A * E) - (B * B),
    S0 is narrow.clamp01(((B * F) - (C * E)) / Den),
    T0 is ((B * S0) + F) / E,
    ( A == 0.0 and E == 0.0 -> pair(0.0, 0.0)
    ; A == 0.0 -> pair(0.0, narrow.clamp01(F / E))
    ; E == 0.0 -> pair(narrow.clamp01((0.0 - C) / A), 0.0)
    ; v3.dot(Cr, Cr) < 0.000000000000000001 -> pair(0.0, narrow.clamp01(F / E))
    ; T0 < 0.0 -> pair(narrow.clamp01((0.0 - C) / A), 0.0)
    ; T0 > 1.0 -> pair(narrow.clamp01((B - C) / A), 1.0)
    ; pair(S0, T0) ).

def narrow.capsule_pair :: transform -> collider_shape -> transform -> collider_shape -> pair(f64, v3).
narrow.capsule_pair(Wa, Sa, Wb, Sb) :=
    Ga is narrow.seg_of(Wa, Sa),
    Gb is narrow.seg_of(Wb, Sb),
    St is narrow.seg_params(fst(Ga), snd(Ga), fst(Gb), snd(Gb)),
    P is v3.add(fst(Ga), v3.scale(v3.sub(snd(Ga), fst(Ga)), fst(St))),
    Q is v3.add(fst(Gb), v3.scale(v3.sub(snd(Gb), fst(Gb)), snd(St))),
    D is v3.sub(P, Q),
    L is solver.length(D),
    pair(L - (collider.sphere_radius(Sa) + collider.sphere_radius(Sb)), ( L == 0.0 -> collider.unit_up ; v3.div(D, L) )).

def narrow.sdiff :: transform -> collider_shape -> transform -> collider_shape -> v3 -> v3.
narrow.sdiff(Wa, Sa, Wb, Sb, D) := v3.sub(collider.support(Wa, Sa, D), collider.support(Wb, Sb, v3.neg(D))).

def narrow.sq :: v3 -> f64.
narrow.sq(V) := v3.dot(V, V).

def narrow.seg :: v3 -> v3 -> pair(array(v3), v3).
narrow.seg(A, B) :=
    Ab is v3.sub(B, A),
    Den is v3.dot(Ab, Ab),
    T is ( Den == 0.0 -> 0.0 ; (0.0 - v3.dot(A, Ab)) / Den ),
    ( T =< 0.0 -> pair([ A ], A) ; T >= 1.0 -> pair([ B ], B) ; pair([ A, B ], v3.add(A, v3.scale(Ab, T))) ).

def narrow.tri :: v3 -> v3 -> v3 -> pair(array(v3), v3).
narrow.tri(A, B, C) :=
    Ab is v3.sub(B, A),
    Ac is v3.sub(C, A),
    D1 is 0.0 - v3.dot(Ab, A),
    D2 is 0.0 - v3.dot(Ac, A),
    D3 is 0.0 - v3.dot(Ab, B),
    D4 is 0.0 - v3.dot(Ac, B),
    D5 is 0.0 - v3.dot(Ab, C),
    D6 is 0.0 - v3.dot(Ac, C),
    Vc is (D1 * D4) - (D3 * D2),
    Vb is (D5 * D2) - (D1 * D6),
    Va is (D3 * D6) - (D5 * D4),
    Sm is (Va + Vb) + Vc,
    ( D1 =< 0.0 and D2 =< 0.0 -> pair([ A ], A)
    ; D3 >= 0.0 and D4 =< D3 -> pair([ B ], B)
    ; Vc =< 0.0 and D1 >= 0.0 and D3 =< 0.0 -> pair([ A, B ], v3.add(A, v3.scale(Ab, D1 / (D1 - D3))))
    ; D6 >= 0.0 and D5 =< D6 -> pair([ C ], C)
    ; Vb =< 0.0 and D2 >= 0.0 and D6 =< 0.0 -> pair([ A, C ], v3.add(A, v3.scale(Ac, D2 / (D2 - D6))))
    ; Va =< 0.0 and (D4 - D3) >= 0.0 and (D5 - D6) >= 0.0 -> pair([ B, C ], v3.add(B, v3.scale(v3.sub(C, B), (D4 - D3) / ((D4 - D3) + (D5 - D6)))))
    ; Sm == 0.0 -> pair([ A ], A)
    ; pair([ A, B, C ], v3.add(v3.add(A, v3.scale(Ab, Vb / Sm)), v3.scale(Ac, Vc / Sm))) ).

def narrow.vol :: v3 -> v3 -> v3 -> v3 -> f64.
narrow.vol(P, Q, R, S) := v3.dot(v3.cross(v3.sub(Q, P), v3.sub(R, P)), v3.sub(S, P)).

def narrow.same_side :: f64 -> f64 -> bool.
narrow.same_side(Vi, V0) := ( V0 > 0.0 -> Vi >= 0.0 ; Vi =< 0.0 ).

def narrow.nearer :: pair(array(v3), v3) -> pair(array(v3), v3) -> pair(array(v3), v3).
narrow.nearer(Acc, R) := ( narrow.sq(snd(R)) < narrow.sq(snd(Acc)) -> R ; Acc ).

def narrow.tet :: v3 -> v3 -> v3 -> v3 -> pair(array(v3), v3).
narrow.tet(A, B, C, D) :=
    V0 is narrow.vol(A, B, C, D),
    O is v3.zero,
    ( V0 \== 0.0 and narrow.same_side(narrow.vol(O, B, C, D), V0) and narrow.same_side(narrow.vol(A, O, C, D), V0)
      and narrow.same_side(narrow.vol(A, B, O, D), V0) and narrow.same_side(narrow.vol(A, B, C, O), V0)
      -> pair([ A, B, C, D ], v3.zero)
    ; array.fold(narrow.nearer, narrow.tri(B, C, D), [ narrow.tri(A, C, D), narrow.tri(A, B, D), narrow.tri(A, B, C) ]) ).

def narrow.closest :: array(v3) -> pair(array(v3), v3).
narrow.closest(W) :=
    N is array.len(W),
    ( N == 1 -> pair(W, array.at(W, 0))
    ; N == 2 -> narrow.seg(array.at(W, 0), array.at(W, 1))
    ; N == 3 -> narrow.tri(array.at(W, 0), array.at(W, 1), array.at(W, 2))
    ; narrow.tet(array.at(W, 0), array.at(W, 1), array.at(W, 2), array.at(W, 3)) ).

def narrow.fallback_normal :: transform -> transform -> v3.
narrow.fallback_normal(Wa, Wb) :=
    D is v3.sub(translation(Wa), translation(Wb)),
    L is solver.length(D),
    ( L < 0.000000000001 -> collider.unit_up ; v3.div(D, L) ).

def narrow.gjk_advance :: transform -> collider_shape -> transform -> collider_shape -> pair(int, pair(array(v3), v3)) -> pair(int, pair(array(v3), v3)).
narrow.gjk_advance(Wa, Sa, Wb, Sb, St) :=
    Sx is fst(snd(St)),
    V is snd(snd(St)),
    Len is solver.length(V),
    W is narrow.sdiff(Wa, Sa, Wb, Sb, v3.neg(V)),
    ( (Len - (v3.dot(V, W) / Len)) < 0.000000000001 -> pair(1, snd(St)) ; pair(0, narrow.closest(array.push(Sx, W))) ).

def narrow.gjk_step :: transform -> collider_shape -> transform -> collider_shape -> pair(int, pair(array(v3), v3)) -> int -> pair(int, pair(array(v3), v3)).
narrow.gjk_step(Wa, Sa, Wb, Sb, St, _) :=
    ( fst(St) \== 0 -> St
    ; array.len(fst(snd(St))) == 4 -> pair(2, snd(St))
    ; narrow.sq(snd(snd(St))) < 0.000000000000000000000001 -> pair(3, snd(St))
    ; narrow.gjk_advance(Wa, Sa, Wb, Sb, St) ).

def narrow.gjk_run :: transform -> collider_shape -> transform -> collider_shape -> pair(int, pair(array(v3), v3)).
narrow.gjk_run(Wa, Sa, Wb, Sb) :=
    array.fold(narrow.gjk_step(Wa, Sa, Wb, Sb), narrow.gjk_init(Wa, Sa, Wb, Sb), array.range(0, 64)).

def narrow.gjk_init :: transform -> collider_shape -> transform -> collider_shape -> pair(int, pair(array(v3), v3)).
narrow.gjk_init(Wa, Sa, Wb, Sb) :=
    D0 is v3.sub(translation(Wa), translation(Wb)),
    W0 is narrow.sdiff(Wa, Sa, Wb, Sb, ( narrow.sq(D0) < 0.000000000000000000000001 -> v3.make(1.0, 0.0, 0.0) ; D0 )),
    pair(0, pair([ W0 ], W0)).

def narrow.face_cross :: array(v3) -> pair(int, pair(int, int)) -> v3.
narrow.face_cross(Vs, F) :=
    v3.cross(v3.sub(array.at(Vs, fst(snd(F))), array.at(Vs, fst(F))), v3.sub(array.at(Vs, snd(snd(F))), array.at(Vs, fst(F)))).

def narrow.face_valid :: array(v3) -> pair(int, pair(int, int)) -> bool.
narrow.face_valid(Vs, F) := solver.length(narrow.face_cross(Vs, F)) >= 0.000000000001.

def narrow.face_dist :: array(v3) -> pair(int, pair(int, int)) -> f64.
narrow.face_dist(Vs, F) := v3.dot(v3.div(narrow.face_cross(Vs, F), solver.length(narrow.face_cross(Vs, F))), array.at(Vs, fst(F))).

def narrow.face_normal :: array(v3) -> pair(int, pair(int, int)) -> v3.
narrow.face_normal(Vs, F) := v3.div(narrow.face_cross(Vs, F), solver.length(narrow.face_cross(Vs, F))).

def narrow.nearest_face :: array(v3) -> array(pair(int, pair(int, int))) -> int -> int -> int.
narrow.nearest_face(Vs, Fs, Best, I) :=
    F is array.at(Fs, I),
    ( (\+ narrow.face_valid(Vs, F)) -> Best
    ; Best < 0 -> I
    ; narrow.face_dist(Vs, F) < narrow.face_dist(Vs, array.at(Fs, Best)) -> I
    ; Best ).

def narrow.best_face :: array(v3) -> array(pair(int, pair(int, int))) -> int.
narrow.best_face(Vs, Fs) := array.fold(narrow.nearest_face(Vs, Fs), 0 - 1, array.range(0, array.len(Fs))).

def narrow.visible :: array(v3) -> v3 -> pair(int, pair(int, int)) -> bool.
narrow.visible(Vs, W, F) := v3.dot(narrow.face_cross(Vs, F), v3.sub(W, array.at(Vs, fst(F)))) > 0.0.

def narrow.hidden :: array(v3) -> v3 -> pair(int, pair(int, int)) -> bool.
narrow.hidden(Vs, W, F) := \+ narrow.visible(Vs, W, F).

def narrow.edges_of :: pair(int, pair(int, int)) -> array(pair(int, int)).
narrow.edges_of(F) := [ pair(fst(F), fst(snd(F))), pair(fst(snd(F)), snd(snd(F))), pair(snd(snd(F)), fst(F)) ].

def narrow.cat_edges :: array(pair(int, int)) -> array(pair(int, int)) -> array(pair(int, int)).
narrow.cat_edges(A, B) := array.concat(A, B).

def narrow.is_reverse :: pair(int, int) -> pair(int, int) -> bool.
narrow.is_reverse(E, X) := fst(E) == snd(X) and snd(E) == fst(X).

def narrow.is_horizon :: array(pair(int, int)) -> pair(int, int) -> bool.
narrow.is_horizon(All, E) := \+ array.any(All, narrow.is_reverse(E)).

def narrow.new_face :: int -> pair(int, int) -> pair(int, pair(int, int)).
narrow.new_face(Wi, E) := pair(fst(E), pair(snd(E), Wi)).

def narrow.epa_advance :: transform -> collider_shape -> transform -> collider_shape -> pair(int, pair(array(v3), array(pair(int, pair(int, int))))) -> pair(int, pair(array(v3), array(pair(int, pair(int, int))))).
narrow.epa_advance(Wa, Sa, Wb, Sb, St) :=
    Vs is fst(snd(St)),
    Fs is snd(snd(St)),
    Bf is array.at(Fs, narrow.best_face(Vs, Fs)),
    N is narrow.face_normal(Vs, Bf),
    W is narrow.sdiff(Wa, Sa, Wb, Sb, N),
    Vis is array.filter(narrow.visible(Vs, W), Fs),
    All is array.fold(narrow.cat_edges, [], array.map(narrow.edges_of, Vis)),
    Horizon is array.filter(narrow.is_horizon(All), All),
    ( (v3.dot(N, W) - narrow.face_dist(Vs, Bf)) < 0.0000000001 -> pair(1, snd(St))
    ; pair(0, pair(array.push(Vs, W), array.concat(array.filter(narrow.hidden(Vs, W), Fs), array.map(narrow.new_face(array.len(Vs)), Horizon)))) ).

def narrow.epa_step :: transform -> collider_shape -> transform -> collider_shape -> pair(int, pair(array(v3), array(pair(int, pair(int, int))))) -> int -> pair(int, pair(array(v3), array(pair(int, pair(int, int))))).
narrow.epa_step(Wa, Sa, Wb, Sb, St, _) :=
    ( fst(St) \== 0 -> St
    ; narrow.best_face(fst(snd(St)), snd(snd(St))) < 0 -> pair(2, snd(St))
    ; narrow.epa_advance(Wa, Sa, Wb, Sb, St) ).

def narrow.epa_faces :: array(v3) -> array(pair(int, pair(int, int))).
narrow.epa_faces(Vs) :=
    ( narrow.vol(array.at(Vs, 0), array.at(Vs, 1), array.at(Vs, 2), array.at(Vs, 3)) > 0.0
      -> [ pair(0, pair(2, 1)), pair(0, pair(1, 3)), pair(0, pair(3, 2)), pair(1, pair(2, 3)) ]
      ; [ pair(0, pair(1, 2)), pair(0, pair(3, 1)), pair(0, pair(2, 3)), pair(1, pair(3, 2)) ] ).

def narrow.epa_result :: transform -> transform -> pair(int, pair(array(v3), array(pair(int, pair(int, int))))) -> pair(pair(f64, v3), pair(int, int)).
narrow.epa_result(Wa, Wb, St) :=
    Vs is fst(snd(St)),
    Fs is snd(snd(St)),
    Bi is narrow.best_face(Vs, Fs),
    ( fst(St) == 2 or Bi < 0 -> pair(pair(0.0, narrow.fallback_normal(Wa, Wb)), pair(1, 0))
    ; pair(pair(0.0 - narrow.face_dist(Vs, array.at(Fs, Bi)), narrow.face_normal(Vs, array.at(Fs, Bi))), pair(0, ( fst(St) == 0 -> 1 ; 0 ))) ).

def narrow.directions :: array(v3).
narrow.directions := [ v3.make(1.0, 0.0, 0.0), v3.make(-1.0, 0.0, 0.0), v3.make(0.0, 1.0, 0.0), v3.make(0.0, -1.0, 0.0), v3.make(0.0, 0.0, 1.0), v3.make(0.0, 0.0, -1.0) ].

def narrow.adds_dim :: array(v3) -> v3 -> bool.
narrow.adds_dim(Sx, W) :=
    N is array.len(Sx),
    P0 is array.at(Sx, 0),
    ( N == 1 -> narrow.sq(v3.sub(W, P0)) > 0.000000000000000000000001
    ; N == 2 -> narrow.sq(v3.cross(v3.sub(array.at(Sx, 1), P0), v3.sub(W, P0))) > 0.000000000000000000000001
    ; solver.fabs(narrow.vol(P0, array.at(Sx, 1), array.at(Sx, 2), W)) > 0.000000000000000000000001 ).

def narrow.extend_step :: transform -> collider_shape -> transform -> collider_shape -> array(v3) -> v3 -> array(v3).
narrow.extend_step(Wa, Sa, Wb, Sb, Sx, D) :=
    ( array.len(Sx) >= 4 -> Sx
    ; narrow.adds_dim(Sx, narrow.sdiff(Wa, Sa, Wb, Sb, D)) -> array.push(Sx, narrow.sdiff(Wa, Sa, Wb, Sb, D))
    ; Sx ).

def narrow.complete :: transform -> collider_shape -> transform -> collider_shape -> array(v3) -> array(v3).
narrow.complete(Wa, Sa, Wb, Sb, Sx) := array.fold(narrow.extend_step(Wa, Sa, Wb, Sb), Sx, narrow.directions).

def narrow.add_degenerate :: pair(pair(f64, v3), pair(int, int)) -> pair(pair(f64, v3), pair(int, int)).
narrow.add_degenerate(R) := pair(fst(R), pair(fst(snd(R)) + 1, snd(snd(R)))).

def narrow.epa_run :: transform -> collider_shape -> transform -> collider_shape -> array(v3) -> pair(pair(f64, v3), pair(int, int)).
narrow.epa_run(Wa, Sa, Wb, Sb, Vs) :=
    narrow.epa_result(Wa, Wb, array.fold(narrow.epa_step(Wa, Sa, Wb, Sb), pair(0, pair(Vs, narrow.epa_faces(Vs))), array.range(0, 64))).

def narrow.min_axis :: v3 -> int.
narrow.min_axis(H) := ( x(H) =< y(H) and x(H) =< z(H) -> 0 ; ( y(H) =< z(H) -> 1 ; 2 ) ).

def narrow.axis_dir :: int -> v3.
narrow.axis_dir(K) := ( K == 0 -> v3.make(1.0, 0.0, 0.0) ; ( K == 1 -> v3.make(0.0, 1.0, 0.0) ; v3.make(0.0, 0.0, 1.0) ) ).

def narrow.axis_half :: v3 -> int -> f64.
narrow.axis_half(H, K) := ( K == 0 -> x(H) ; ( K == 1 -> y(H) ; z(H) ) ).

def narrow.sphere_in_box :: transform -> collider_shape -> transform -> collider_shape -> option(pair(f64, v3)).
narrow.sphere_in_box(Wb, Sa, _, Sb) :=
    case(Sa, [ Sphere(R) => case(Sb, [ Box(H) => Some(pair(0.0 - (R + narrow.axis_half(H, narrow.min_axis(H))), quat.rotate(rotation(Wb), narrow.axis_dir(narrow.min_axis(H))))), _ => None() ]),
               _ => None() ]).

def narrow.coincident_box :: transform -> collider_shape -> transform -> collider_shape -> option(pair(f64, v3)).
narrow.coincident_box(Wa, Sa, Wb, Sb) :=
    ( narrow.sq(v3.sub(translation(Wa), translation(Wb))) < 0.000000000000000000000001
      -> case(narrow.sphere_in_box(Wb, Sa, Wb, Sb), [ Some(R) => Some(R), None() => narrow.flipped(narrow.sphere_in_box(Wa, Sb, Wa, Sa)) ])
      ; None() ).

def narrow.flipped :: option(pair(f64, v3)) -> option(pair(f64, v3)).
narrow.flipped(R) := case(R, [ Some(P) => Some(pair(fst(P), v3.neg(snd(P)))), None() => None() ]).

def narrow.gjk_full :: transform -> collider_shape -> transform -> collider_shape -> pair(pair(f64, v3), pair(int, int)).
narrow.gjk_full(Wa, Sa, Wb, Sb) :=
    case(narrow.coincident_box(Wa, Sa, Wb, Sb), [ Some(R) => pair(R, pair(1, 0)), None() => narrow.gjk_general(Wa, Sa, Wb, Sb) ]).

def narrow.gjk_general :: transform -> collider_shape -> transform -> collider_shape -> pair(pair(f64, v3), pair(int, int)).
narrow.gjk_general(Wa, Sa, Wb, Sb) :=
    G is narrow.gjk_run(Wa, Sa, Wb, Sb),
    ( fst(G) == 3
      -> ( array.len(narrow.complete(Wa, Sa, Wb, Sb, fst(snd(G)))) == 4
           -> narrow.add_degenerate(narrow.epa_run(Wa, Sa, Wb, Sb, narrow.complete(Wa, Sa, Wb, Sb, fst(snd(G)))))
           ; pair(pair(0.0, narrow.fallback_normal(Wa, Wb)), pair(1, 0)) )
    ; fst(G) == 2 -> narrow.epa_run(Wa, Sa, Wb, Sb, fst(snd(G)))
    ; pair(pair(solver.length(snd(snd(G))), v3.div(snd(snd(G)), solver.length(snd(snd(G))))), pair(0, 0)) ).

def narrow.gjk_epa :: transform -> collider_shape -> transform -> collider_shape -> pair(f64, v3).
narrow.gjk_epa(Wa, Sa, Wb, Sb) := fst(narrow.gjk_full(Wa, Sa, Wb, Sb)).

def narrow.gjk_counts :: transform -> collider_shape -> transform -> collider_shape -> pair(int, int).
narrow.gjk_counts(Wa, Sa, Wb, Sb) := snd(narrow.gjk_full(Wa, Sa, Wb, Sb)).

def narrow.gjk_iterations :: transform -> collider_shape -> transform -> collider_shape -> int.
narrow.gjk_iterations(Wa, Sa, Wb, Sb) :=
    array.count(array.range(0, 64), K => fst(array.fold(narrow.gjk_step(Wa, Sa, Wb, Sb), narrow.gjk_init(Wa, Sa, Wb, Sb), array.range(0, K))) == 0).

def narrow.epa_start :: transform -> collider_shape -> transform -> collider_shape -> option(array(v3)).
narrow.epa_start(Wa, Sa, Wb, Sb) :=
    G is narrow.gjk_run(Wa, Sa, Wb, Sb),
    case(narrow.coincident_box(Wa, Sa, Wb, Sb),
         [ Some(Cb) => None(),
           None() => ( fst(G) == 3 -> ( array.len(narrow.complete(Wa, Sa, Wb, Sb, fst(snd(G)))) == 4 -> Some(narrow.complete(Wa, Sa, Wb, Sb, fst(snd(G)))) ; None() )
                     ; fst(G) == 2 -> Some(fst(snd(G)))
                     ; None() ) ]).

def narrow.epa_iterations :: transform -> collider_shape -> transform -> collider_shape -> int.
narrow.epa_iterations(Wa, Sa, Wb, Sb) :=
    case(narrow.epa_start(Wa, Sa, Wb, Sb),
         [ None() => 0,
           Some(Vs) => array.count(array.range(0, 64), K => fst(array.fold(narrow.epa_step(Wa, Sa, Wb, Sb), pair(0, pair(Vs, narrow.epa_faces(Vs))), array.range(0, K))) == 0) ]).

def narrow.epa_hit_cap :: transform -> collider_shape -> transform -> collider_shape -> bool.
narrow.epa_hit_cap(Wa, Sa, Wb, Sb) :=
    case(narrow.epa_start(Wa, Sa, Wb, Sb),
         [ None() => false,
           Some(Vs) => fst(array.fold(narrow.epa_step(Wa, Sa, Wb, Sb), pair(0, pair(Vs, narrow.epa_faces(Vs))), array.range(0, 64))) == 0 ]).
```

### 10.6 Heightfield candidates and manifolds (ADR-1167 decision 4)

Section 4.4 with the frame of the candidate test fixed. For a convex collider `a` and a heightfield `b` (the pair is oriented so that the heightfield is side `b`, section 4.1), the world box of `a` expanded by `collider.margin_of` (`collider.box_of`) is carried into the frame of the heightfield: its eight corners are taken to the heightfield's collider space by `collider.to_local` of the world transform of `b`, and the box of those eight points is the **local box** `[lo, hi]` (the box of a rotated heightfield is therefore the box of the carried corners, not a world box). The cell `(i, j)`, `i < nx − 1`, `j < nz − 1`, is a candidate when its XZ rectangle `[i · cell_m, (i + 1) · cell_m] × [j · cell_m, (j + 1) · cell_m]` meets `[lo.x, hi.x] × [lo.z, hi.z]` (closed intervals, `<=`). The cells are searched in the index range `floor(lo / cell_m) − 1 … floor(hi / cell_m) + 1` clamped to the grid, so the work is bounded by the candidates; the test above decides.

**Order of the points.** The candidate triangles are ordered by `t = 2 · (j · (nx − 1) + i) + k`, `k = 0` for `A` and `1` for `B` (section 4.4), so by `j` then `i` then `k`, ascending, with `a` and the heightfield fixed, which is the order `(index of c, index of heightfield, t)`. The six points of `H_t` are ordered: the three top vertices in the order of the triangle (`A`: `(i, j)`, `(i + 1, j)`, `(i + 1, j + 1)`; `B`: `(i, j)`, `(i + 1, j + 1)`, `(i, j + 1)`), then the three floor vertices in the same order, at `y_floor = min(heights) − cell_m`; the support of `H_t` is the first of the points of the largest dot product (the tie rule of section 4.2, ledger WG-6759, row H1). A manifold is made for each candidate triangle whose separation (section 4.2) is below `collider.margin_of`, with the points of section 5.1, in the order of `t`, each with `collider_a = a` and `collider_b = b`. More than `MAX_HEIGHTFIELD_CANDIDATES = 4096` candidate triangles for one collider is `Err("sim.limit_exceeded")` (section 4.4).

```noema collider.heightfield
def collider.hf_top :: f64 -> int -> array(f64) -> pair(int, int) -> v3.
collider.hf_top(Cell, Nx, Hs, Ij) := v3.make(f64.from_int(fst(Ij)) * Cell, array.at(Hs, (snd(Ij) * Nx) + fst(Ij)), f64.from_int(snd(Ij)) * Cell).

def collider.hf_floor_y :: f64 -> array(f64) -> f64.
collider.hf_floor_y(Cell, Hs) := array.fold(solver.fmin, array.at(Hs, 0), Hs) - Cell.

def collider.hf_floor :: f64 -> v3 -> v3.
collider.hf_floor(Fy, P) := v3.make(x(P), Fy, z(P)).

def collider.hf_tri :: int -> int -> int -> array(pair(int, int)).
collider.hf_tri(I, J, K) :=
    ( K == 0 -> [ pair(I, J), pair(I + 1, J), pair(I + 1, J + 1) ] ; [ pair(I, J), pair(I + 1, J + 1), pair(I, J + 1) ] ).

def collider.hf_hull :: f64 -> int -> array(f64) -> int -> collider_shape.
collider.hf_hull(Cell, Nx, Hs, T) := collider.hf_hull_of(Cell, Nx, Hs, collider.hf_tri((T / 2) rem (Nx - 1), (T / 2) / (Nx - 1), T rem 2)).

def collider.hf_hull_of :: f64 -> int -> array(f64) -> array(pair(int, int)) -> collider_shape.
collider.hf_hull_of(Cell, Nx, Hs, Tri) :=
    Tops is array.map(collider.hf_top(Cell, Nx, Hs), Tri),
    ConvexHull(array.concat(Tops, array.map(collider.hf_floor(collider.hf_floor_y(Cell, Hs)), Tops))).

def collider.hf_corner_of :: v3 -> v3 -> int -> v3.
collider.hf_corner_of(Lo, Hi, K) :=
    v3.make(( K rem 2 == 0 -> x(Lo) ; x(Hi) ), ( (K / 2) rem 2 == 0 -> y(Lo) ; y(Hi) ), ( K / 4 == 0 -> z(Lo) ; z(Hi) )).

def collider.hf_local_box :: transform -> pair(v3, v3) -> pair(v3, v3).
collider.hf_local_box(Wb, Bx) :=
    Cs is array.map(collider.to_local(Wb), array.tabulate(8, K, collider.hf_corner_of(fst(Bx), snd(Bx), K))),
    pair(array.fold(collider.min3, array.at(Cs, 0), Cs), array.fold(collider.max3, array.at(Cs, 0), Cs)).

def collider.hf_cell_hit :: f64 -> pair(v3, v3) -> pair(int, int) -> bool.
collider.hf_cell_hit(Cell, Lb, Ij) :=
    ( f64.from_int(fst(Ij)) * Cell ) =< x(snd(Lb)) and ( f64.from_int(fst(Ij) + 1) * Cell ) >= x(fst(Lb))
    and ( f64.from_int(snd(Ij)) * Cell ) =< z(snd(Lb)) and ( f64.from_int(snd(Ij) + 1) * Cell ) >= z(fst(Lb)).

def collider.hf_cells :: int -> int -> f64 -> pair(v3, v3) -> array(pair(int, int)).
collider.hf_cells(Nx, Nz, Cell, Lb) :=
    I0 is solver.imax(0, math.floor_to_i64(x(fst(Lb)) / Cell) - 1),
    I1 is solver.imin(Nx - 2, math.floor_to_i64(x(snd(Lb)) / Cell) + 1),
    J0 is solver.imax(0, math.floor_to_i64(z(fst(Lb)) / Cell) - 1),
    J1 is solver.imin(Nz - 2, math.floor_to_i64(z(snd(Lb)) / Cell) + 1),
    W is (I1 - I0) + 1,
    ( I1 < I0 or J1 < J0 -> []
    ; array.filter(collider.hf_cell_hit(Cell, Lb), array.tabulate(W * ((J1 - J0) + 1), K, pair(I0 + (K rem W), J0 + (K / W)))) ).

def solver.imax :: int -> int -> int.
solver.imax(A, B) := ( A < B -> B ; A ).

def collider.hf_cell_tris :: int -> pair(int, int) -> array(int).
collider.hf_cell_tris(Nx, Ij) := [ 2 * ((snd(Ij) * (Nx - 1)) + fst(Ij)), (2 * ((snd(Ij) * (Nx - 1)) + fst(Ij))) + 1 ].

def collider.cat_ints :: array(int) -> array(int) -> array(int).
collider.cat_ints(A, B) := array.concat(A, B).

def collider.hf_tri_manifold :: sim_state -> u32 -> u32 -> f64 -> int -> array(f64) -> int -> array(contact_manifold).
collider.hf_tri_manifold(S, A, B, Cell, Nx, Hs, T) :=
    Wa is collider.world(S, A),
    Wb is collider.world(S, B),
    Sa is shape(array.at(colliders(S), A)),
    Hull is collider.hf_hull(Cell, Nx, Hs, T),
    Sep is collider.convex_sep(Wa, Sa, Wb, Hull),
    Pts is collider.points_of(Wa, Sa, Wb, Hull, snd(Sep)),
    ( fst(Sep) < collider.margin_of(S) and array.len(Pts) > 0 -> [ collider.build_manifold(S, A, B, snd(Sep), Pts) ] ; [] ).

def collider.cat_manifolds :: array(contact_manifold) -> array(contact_manifold) -> array(contact_manifold).
collider.cat_manifolds(A, B) := array.concat(A, B).

def collider.cat_points :: array(manifold_point) -> array(manifold_point) -> array(manifold_point).
collider.cat_points(A, B) := array.concat(A, B).

def collider.hf_candidates :: sim_state -> u32 -> u32 -> int -> int -> f64 -> array(int).
collider.hf_candidates(S, A, B, Nx, Nz, Cell) :=
    case(collider.box_of(S, collider.margin_of(S), A), [
        None() => [],
        Some(Bx) => array.fold(collider.cat_ints, [], array.map(collider.hf_cell_tris(Nx), collider.hf_cells(Nx, Nz, Cell, collider.hf_local_box(collider.world(S, B), Bx)))) ]).

def collider.heightfield_manifolds :: sim_state -> u32 -> u32 -> result(array(contact_manifold), str).
collider.heightfield_manifolds(S, A, B) :=
    case(shape(array.at(colliders(S), B)), [
        Heightfield(Nx, Nz, Cell, Hs) =>
            ( Ts is collider.hf_candidates(S, A, B, Nx, Nz, Cell),
              ( array.len(Ts) > 4096 -> Err("sim.limit_exceeded")
              ; Ok(array.fold(collider.cat_manifolds, [], array.map(collider.hf_tri_manifold(S, A, B, Cell, Nx, Hs), Ts))) ) ),
        _ => Ok([]) ]).
```

**Counts of the narrow phase.** The degenerate projections and the clipped penetrations of GJK and EPA (section 10.5) are counted once per step, with the manifolds, over the pairs and heightfield triangles that `collider.manifolds` tests: `collider.narrow_counts` is `(clipped, degenerate)` summed, and `solver.sim_step` adds it to `Diagnostics::penetration_clipped` and `Diagnostics::degenerate_projections` (`solver.md` section 12.12). A pair whose side `b` is a `Plane`, or whose two sides are round (section 4.1), runs no GJK and counts `(0, 0)`.

```noema collider.counts
def collider.pair_add :: pair(int, int) -> pair(int, int) -> pair(int, int).
collider.pair_add(A, B) := pair(fst(A) + fst(B), snd(A) + snd(B)).

def collider.hf_tri_counts :: sim_state -> u32 -> u32 -> f64 -> int -> array(f64) -> int -> pair(int, int).
collider.hf_tri_counts(S, A, B, Cell, Nx, Hs, T) :=
    narrow.gjk_counts(collider.world(S, A), shape(array.at(colliders(S), A)), collider.world(S, B), collider.hf_hull(Cell, Nx, Hs, T)).

def collider.pair_counts :: sim_state -> pair(int, int) -> pair(int, int).
collider.pair_counts(S, P) :=
    O is collider.oriented(S, fst(P), snd(P)),
    A is fst(O),
    B is snd(O),
    Sa is shape(array.at(colliders(S), A)),
    case(shape(array.at(colliders(S), B)), [
        Plane(_, _) => pair(0, 0),
        Heightfield(Nx, Nz, Cell, Hs) =>
            array.fold(collider.pair_add, pair(0, 0), array.map(collider.hf_tri_counts(S, A, B, Cell, Nx, Hs), collider.hf_candidates(S, A, B, Nx, Nz, Cell))),
        Sphere(_) => collider.convex_counts(S, A, B), Capsule(_, _, _) => collider.convex_counts(S, A, B), Box(_) => collider.convex_counts(S, A, B),
        Cylinder(_, _) => collider.convex_counts(S, A, B), Prism(_, _, _) => collider.convex_counts(S, A, B), Ellipsoid(_) => collider.convex_counts(S, A, B),
        ConvexHull(_) => collider.convex_counts(S, A, B) ]).

def collider.convex_counts :: sim_state -> u32 -> u32 -> pair(int, int).
collider.convex_counts(S, A, B) :=
    Sa is shape(array.at(colliders(S), A)),
    Sb is shape(array.at(colliders(S), B)),
    ( collider.is_round(Sa) and collider.is_round(Sb) -> pair(0, 0)
    ; narrow.gjk_counts(collider.world(S, A), Sa, collider.world(S, B), Sb) ).

def collider.narrow_counts :: sim_state -> pair(int, int).
collider.narrow_counts(S) :=
    R is array.fold(collider.pair_add, pair(0, 0), array.map(collider.pair_counts(S), collider.broad_pairs(S))),
    pair(snd(R), fst(R)).
```
