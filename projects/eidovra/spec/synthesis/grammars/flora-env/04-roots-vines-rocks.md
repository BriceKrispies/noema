# 04 — Root, vine and rock grammars

Roots reuse the space colonization kernel of 02 §3 with a downward pull and a ceiling at ground
level. Vines are hanging chains anchored to a target part. Rocks are a deterministic displaced
icosphere with facet cuts. Common rules are in 01; physics mapping in 08; readability in 09.

## 1. Root system

### 1.1 Kernel extension

The kernel of 02 §3 is used with one extra condition for roots: the field `ceiling_y` of
`ColonizationParams` (02 §3.1).

- `ceiling_y: Option<f64>`. `None` for trees and bushes. For roots it is `Some(0.0)`.
- Step 2c, when `ceiling_y` is `Some(c)`: the new position's `y` is replaced by `min(p.y, c)`. The
  direction `w` is not changed, so the edge from the parent is no longer exactly length `D`. A node
  that would rise above the ground plane is held on it. Roots therefore run along the ground surface
  when their growth direction points upward.

Pre-growth length is `0` for roots (`c = 0` in 02 §3.3), so each root collar is a root node at
`(x, 0, z)` with no trunk. `gravity_direction` is `(0, -1, 0)` (02 §3.1). Because the collar has no trunk,
the 02 §4 guard against a trunkless tree does not apply to roots (§1.4).

### 1.2 Plan

### type:RootPlan

- **Owner:** GRM

```rust
pub struct RootPlan {
    pub header: GrmPlanHeader,          // kind must be GrmKind::RootSystem
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub depth_m: f64,                   // depth of the attractor volume below the ground plane
    pub spread_m: f64,                  // horizontal diameter of the attractor volume
    pub root_count: u32,                // collars on the ground disc
    pub attractor_count: u32,
    pub influence_distance_m: f64,
    pub kill_distance_m: f64,
    pub segment_length_m: f64,
    pub growth_iterations: u32,
    pub gravitropism: f64,             // pull toward the ground plane's normal direction (down)
    pub collar_radius_m: f64,           // radius of each root collar after scaling
    pub tip_radius_m: f64,
    pub pipe_exponent: f64,
    pub apical_taper: f64,
    pub fine_root_threshold_m: f64,     // chains at or below this radius are fine roots
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `depth_m` | Metre | 0.1 | 0.6 | 3.0 | 0.15 |
| `spread_m` | Metre | 0.2 | 1.2 | 4.0 | 0.15 |
| `root_count` | Count | 1 | 4 | 12 | 0.20 |
| `attractor_count` | Count | 50 | 600 | 5000 | 0.10 |
| `influence_distance_m` | Metre | 0.05 | 0.2 | 0.8 | 0.10 |
| `kill_distance_m` | Metre | 0.02 | 0.06 | 0.3 | 0.00 |
| `segment_length_m` | Metre | 0.02 | 0.05 | 0.15 | 0.00 |
| `growth_iterations` | Count | 1 | 200 | 800 | 0.00 |
| `gravitropism` | Fraction | 0.1 | 0.45 | 1.0 | 0.15 |
| `collar_radius_m` | Metre | 0.005 | 0.02 | 0.1 | 0.10 |
| `tip_radius_m` | Metre | 0.001 | 0.002 | 0.005 | 0.00 |
| `pipe_exponent` | Fraction | 2.0 | 2.0 | 3.0 | 0.00 |
| `apical_taper` | Ratio | 0.9 | 0.97 | 1.0 | 0.05 |
| `fine_root_threshold_m` | Metre | 0.002 | 0.005 | 0.01 | 0.00 |

Relations: `kill_distance_m < influence_distance_m`; `segment_length_m <= kill_distance_m`;
`tip_radius_m < collar_radius_m`.

### 1.3 Stages

- `Envelope`: attractor volume as stated in the paragraph below (the lower half of the ellipsoid with
  horizontal semi-axis `spread_m / 2` and vertical semi-axis `depth_m`, centred at the origin).
- `Skeleton`: collars on the disc of radius `spread_m / 4`, placed as in 03 §1.3 (stream
  `S(skeleton, collars)`). Attractors are sampled from the lower half-ellipsoid by the 02 §2.2 bounded
  rejection with `y_c = 0`, `b_v = depth_m`; draws with `y > 0` are discarded. Kernel run with
  `ceiling_y = Some(0)`.
- `Radii`: 02 §4 per root, rescaled about `tip_radius_m` from the largest collar, as in 03 §1.4 with
  `collar_radius_m` in place of `stem_radius_base_m`.
- `Surface`: Polyline per chain (02 §5.1, with kernel roots at depth 1); chain key `root.main` for
  depth-1 chains and `root.lateral` for deeper chains; region `RootWood` if the chain's start radius
  is above `fine_root_threshold_m`, else `RootSoft`. Split pieces keep the key (02 §5.1).
- `Physics`, `Colliders`, `Foliage`: not used (roots are static, ground-embedded, and have no
  collision volume). Recorded as skipped stages in the fingerprint chain (01 §7.1).
- `Readability`: 09 rules.
- `Assemble`: 01 §5.
- Collars: each root collar is also emitted as a `Point` part with key `root.collar`, region `RootWood`,
  size `collar_radius_m` (ordinal by collar index). The collar is the root node's position at the ground.

Attractor volume (replaces the sentence of `Envelope` above where they differ). The attractor volume is the
ellipsoid centred at the origin with semi-axes `(spread_m / 2, depth_m, spread_m / 2)`. Draws with `y > 0` are
discarded, so the volume is exactly the lower half of that ellipsoid, spanning `y` from `-depth_m` to `0`. Each
discard counts as an attempt of the 64-attempt bound of 02 §2.2. The centre is `(0, 0, 0)`, which is the centre
`y_c = 0` of 02 §2.1 with vertical semi-axis `b_v = depth_m`.

## 1.4 Stalled and clamped growth

- **Zero-length step.** After the ceiling of step 2c, a child whose position lies less than `1e-9 m` from its parent is
  not created. The attractors that would have fed it stay alive and the iteration creates no node from that parent. A
  clamped root edge is therefore either exactly `D` long or shorter than `D` but at least `1e-9 m` long; a zero-length
  edge never exists.
- **Stalled root system.** If no node is created in the first iteration (every attractor is out of reach), the kernel
  returns `Stalled` with `unreached` equal to the attractor count. The output is valid: the collars are the only
  structure. Each collar is one `root.collar` Point (above), no chain is emitted, `physics` and `colliders` are empty,
  `wind` is `None`, and `GrmWarningCode::UnreachedAttractors` is emitted once. The defect guard of 02 §4 does not apply to
  root systems.

Roots produce no physics and no colliders (08 §6.2). `wind` is `None`. A root system is
static scenery whose visible motion is nil; this is a decision (ADR-0276 covers how physics is
derived, and this document states the empty case).

## 2. Vine

### 2.1 Plan

### type:VinePlan

- **Owner:** GRM

```rust
pub struct VinePlan {
    pub header: GrmPlanHeader,          // kind must be GrmKind::Vine
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub anchor: AnchorSpec,             // resolved by ENV before the grammar runs (§2.3)
    pub length_m: f64,                  // total rest length of the vine
    pub segment_length_m: f64,          // target spacing of the particle chain
    pub radius_m: f64,                  // stem radius, constant
    pub wander: f64,                    // horizontal wander, 0 = straight drop
    pub leaf_density: f64,              // probability that a segment carries a leaf cluster
    pub leaf_size_m: f64,
    pub physics_enabled: bool,
}

pub struct AnchorSpec {
    pub key: SmolStr,                   // semantic key of the target part, e.g. "branch.secondary"
    pub ordinal: u32,                   // ordinal of the target part (01 §5.2)
    pub offset: Vec3,                   // offset from the target's attachment point, metre
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `length_m` | Metre | 0.2 | 2.5 | 12.0 | 0.20 |
| `segment_length_m` | Metre | 0.05 | 0.15 | 0.5 | 0.00 |
| `radius_m` | Metre | 0.002 | 0.006 | 0.02 | 0.10 |
| `wander` | Ratio | 0.0 | 0.15 | 1.0 | 0.20 |
| `leaf_density` | Ratio | 0.0 | 0.3 | 1.0 | 0.10 |
| `leaf_size_m` | Metre | 0.02 | 0.08 | 0.3 | 0.15 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

Derived: `N = clamp(ceil(length_m / segment_length_m), 2, MAX_CHAIN_SEGMENTS)`. The actual segment
length is `L_seg = length_m / N`, so the chain length is exactly `length_m`. Whenever the clamp changes
the unclamped value, in either direction, the diagnostic `SegmentCountClamped` is emitted (01 §6). No chain is
split by this clamp.

### 2.2 Rest pose

Stream `S(skeleton, wander)`, one draw pair per segment (index `2k`, `2k + 1`).

```
p_0 = anchor_world_position_in_object_space (from §2.3)
dir_prev = (0, -1, 0)
for k in 0 .. N:
    (ux, uz) = (2*draw(2k) - 1, 2*draw(2k+1) - 1)
    horizontal = normalize((ux, 0, uz)) or (1, 0, 0) if |(ux,uz)| < 1e-12
    d = normalize((1 - wander) * (0, -1, 0) + wander * horizontal)
    d = normalize(d + 0.5 * dir_prev) if this is not the first segment   # momentum, bounded
    p_{k+1} = p_k + L_seg * d
    dir_prev = d
```

The momentum step makes the vine continuous instead of zig-zag. The weight `0.5` is fixed by this
spec. A rest pose is a deterministic polyline, not a solved equilibrium; the sag under gravity is
the physics solver's job (PHY), which starts from this pose.

With `wander = 1` the directions before the momentum step are horizontal, and the momentum step keeps
them nearly horizontal. Such a vine does not hang in its rest pose; the physics solver's sag (PHY)
brings it down. This is valid.

Each point is a stored `Vec3` in object space; nothing is solved in this grammar.

### 2.3 Anchor resolution

The grammar does not look up parts. The anchor is resolved by ENV (`environments/model-scene.md` §8) before the
grammar runs, in two steps:

1. `resolve_anchor(anchor, target, target_transform)` returns the world point
   `target_transform.apply(attachment + anchor.offset)`, in `f64`. The frames are the object space of the target
   output (`attachment` and `anchor.offset` are in metres in that space) and world space for the result.
   `attachment` is the attachment point of the first part of the target whose key equals `anchor.key` and whose
   ordinal equals `anchor.ordinal` (01 §5.2). The attachment rule is per `PartGeometry` kind of 01 §6:
   - `Polyline { points, .. }`: `points[0]`; an empty list has no attachment point.
   - `Point { position, .. }`: `position`.
   - `Polygon`, `Ring3`, `Mesh`, `Heightfield`, `Particle` and `Box`: no attachment point.
2. `anchor_in_vine_space(world, vine_transform)` returns `p_0 = vine_transform⁻¹ · world`, the value the grammar
   receives as `anchor_world_position_in_object_space` (§2.2).

An unmatched anchor is reported by the generator, not by the grammar. When `resolve_anchor` returns
`EnvError::AnchorNotFound` (no part matches the key and ordinal, or the matching part has no attachment point), the
generator that runs the vine reports `err:grm.anchor_unresolved` with the detail `{anchor_key}`, and no vine is
generated for that anchor. The grammar keeps only the non-finite check: a non-finite `p_0` returns
`err:grm.nonfinite_value` with `{field: "anchor_world_position"}` and runs no later stage. The vine has no reference
to the target output after resolution. Its physics anchor is `p_0`, which PHY holds as a pinned root
(`RootSpec::Pinned`, 08 §2.2). `AnchorSpec` is an input type only; it is never stored in any output. The conformance
criteria for the resolution are AC-GRM-534.6 (12 §2) and the unmatched-anchor requirement REQ-ENV-014.

### 2.4 Output

- `parts`: one Polyline for the stem (key `vine.stem`, region `Foliage`, the `N + 1` points of §2.2). A vine is always a
  foliage kind in this specification; a woody look is an ART material choice, not a grammar parameter.
- Leaf clusters, for each segment `k` in `0 .. N`: the cluster draw `u = draw_unit_f64(S(foliage, cluster), k)`; a
  cluster is created when `u < leaf_density`. Its centre is the midpoint of segment `k` plus
  `(0.5 * L_seg) * (2d - 1)` on each axis, with the three values `d` from `S(foliage, offset)` at indices `3k + a`.
  Its size is `leaf_size_m * (1 + 0.25 * (2 * w - 1))` with `w = draw_unit_f64(S(foliage, size), k)`. Each cluster
  is a Point part with key `leaf.cluster`, region `Foliage`, ordinal by creation order (segment index order).
  Clusters are removed with their segment's subtree in the same way as tree clusters (09 §3 R2).
- `physics`: one particle chain of `N + 1` particles (a `ParticleChain` with bending, 08 §4.3), with particle 0
  pinned at `p_0` (`RootSpec::Pinned`), distance rest length `L_seg`, and the compliances of 08 §2.
- `colliders`: none.
- `wind`: `FoliageWindResponse` with the vine's drag area `2 * radius_m * length_m`.

## 3. Rock

### 3.1 Plan

### type:RockPlan

- **Owner:** GRM

```rust
pub struct RockPlan {
    pub header: GrmPlanHeader,        // kind must be GrmKind::Rock
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub radius_m: f64,                // radius of the unit sphere before elongation
    pub subdivisions: u32,            // icosphere subdivision level k
    pub displacement_amplitude: f64,  // relative radial noise amplitude
    pub noise_octaves: u32,
    pub noise_lacunarity: f64,
    pub noise_gain: f64,
    pub facet_planes: u32,            // number of random cutting planes
    pub flatten_base: f64,            // fraction of radius below which the rock is flattened
    pub elongation_x: f64,            // scale along X
    pub collider_vertices: u32,       // vertex count of the convex proxy (08 §5.2)
    pub physics_enabled: bool,
    pub material: RockMaterial,       // GRM value row, 08 §6.1 (enum in 14-output-types.md)
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `radius_m` | Metre | 0.2 | 0.8 | 3.0 | 0.15 |
| `subdivisions` | Count | 1 | 3 | 4 | 0.00 |
| `displacement_amplitude` | Ratio | 0.0 | 0.2 | 0.5 | 0.10 |
| `noise_octaves` | Count | 1 | 4 | 6 | 0.00 |
| `noise_lacunarity` | Fraction | 1.5 | 2.0 | 3.0 | 0.00 |
| `noise_gain` | Ratio | 0.2 | 0.5 | 0.8 | 0.00 |
| `facet_planes` | Count | 0 | 4 | 12 | 0.00 |
| `flatten_base` | Ratio | 0.0 | 0.5 | 1.0 | 0.10 |
| `elongation_x` | Fraction | 0.5 | 1.2 | 2.0 | 0.10 |
| `collider_vertices` | Count | 8 | 16 | 32 | 0.00 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

### 3.2 Icosphere

Start from the regular icosahedron: 12 vertices at `(0, ±1, ±phi)` cyclic permutations with
`phi = (1 + sqrt(5)) / 2`, normalised to the unit sphere, and 20 faces (the standard list, fixed in
the test fixture REQ-GRM-528). Subdivision `k` applied `subdivisions` times: each triangle splits
into four by edge midpoints, and the new vertices are normalised to the unit sphere. Midpoints are
shared through `BTreeMap<(u32, u32), u32>` keyed by the sorted index pair. Vertex count after `k`
levels: `10 * 4^k + 2`; faces `20 * 4^k`. The largest allowed level is `k = 4` (`RockPlan.subdivisions`
is at most 4, the SYN limit of `synthesis/semantics/limits-and-fuel.md` §2), which gives 2 562 vertices and
5 120 faces.

### 3.3 Displacement and facets

Vertex `v` (unit sphere, after §3.2):

1. Noise. `n(v)` is the fractal value noise of 01 §4.3 in three dimensions, with seed
   `S(displace, noise)`, `N = noise_octaves`, lacunarity `noise_lacunarity` and gain `noise_gain`,
   evaluated at the unit-sphere vertex `v`. The result is in `[-1, 1]`.
2. Radial scale: `v' = v * (1 + displacement_amplitude * n(v))`.
3. Facets. For `i in 0 .. facet_planes`, normal `n_i` = normalize of three draws `2u - 1` from
   stream `S(facets, normal)` at indices `3(i + r * facet_planes) + a`, `a = 0, 1, 2`, where `r` is the
   retry number, starting at 0. A candidate whose length is below `1e-6` is retried with `r + 1`, at most
   16 retries per facet; after 16 failed retries the stage returns `err:grm.budget_exceeded`
   (`budget = "facet_retries"`). The offset `d_i = 0.6 + 0.3 * u` is drawn from `S(facets, offset)` at
   index `i`. Every vertex with `n_i . v' > d_i` moves to the plane: `v' := v' - (n_i . v' - d_i) n_i`.
   Planes apply in index order.
4. Flatten base: `y := max(y, -flatten_base)` in unit terms.
5. Elongation: `x := x * elongation_x`.
6. Scale: multiply by `radius_m`.

Output geometry: `PartGeometry::Mesh { mesh }` (GEO `Mesh3`) with the displaced vertices and the
face list of §3.2. Key `rock.body`, region `Rock`, one part.

### 3.4 Convex proxy

Input: displaced vertices. Output: collider proxy with at most `collider_vertices` vertices.

1. Convex hull of all vertices by the incremental algorithm with vertices visited in index order and
   ties broken by lower index. Degenerate input (fewer than 4 non-coplanar points): error
   `err:grm.collider_hull_degenerate`.
2. If the hull has more than `collider_vertices` vertices, reduce by farthest-point sampling over the
   hull vertices: start with the lowest-index hull vertex; repeatedly add the hull vertex with the
   largest minimum distance to the picked set (ties: lower index) until `collider_vertices` are
   picked.
3. The proxy is the convex hull of the picked vertices. It is never larger than the original hull,
   which is a containment property (INV-GRM-531).

Volume for mass: `V` is the volume of the proxy hull computed by the divergence theorem over its faces (08 §2.3).
Mass `m = density * V`, where `density` is the `PhysicalMaterial.density` of `RockPlan.material` (08 §6.1). The mass
basis is the convex proxy, not the displaced mesh: the part of the displaced mesh that lies outside the proxy is not
counted. This is a stated simplification, and the rock is lighter than its visible volume by that part.

### 3.5 Output

- `parts`: one Mesh part.
- `physics`: when `physics_enabled`, one `PhysicsBody` with `motion = Static`, `kind = Anchored { pins: [] }`,
  `mass = FromDensity` and `material` from §3.4 (08 §8). Releasing a rock to dynamic motion is a placement decision of
  ENV, not part of the grammar output (06 §5 states the same policy for fixed objects).
- `colliders`: one convex proxy (08 §5.2).
- `wind`: `None`.

## 4. Edge cases

| Case | Required behaviour |
|---|---|
| `displacement_amplitude == 0` | Sphere (elongated and flattened); facets still apply. |
| `facet_planes == 0` | No facet step; output is the displaced, flattened, elongated sphere. |
| `flatten_base == 1.0` | The rule `y := max(y, -1)` is a no-op on the unit sphere, so the base is not flattened. Valid. |
| Vine with `length_m < segment_length_m` | `N` clamps to 2; `L_seg = length_m / 2`; diagnostic `SegmentCountClamped` is emitted. Valid. |
| Vine anchor below ground | Legal; the vine hangs below the anchor. ENV is responsible for placement rules. |
| Root system with no attractor reachable from any collar | `Stalled` at iteration 1 (§1.4): a valid collars-only output with one `UnreachedAttractors` diagnostic. The defect guard of 02 §4 does not apply. |
| Root child clamped to less than `1e-9 m` from its parent | Not created; its attractors stay alive (§1.4). No zero-length edge is emitted. |

## 5. Invariants specific to this document

- A root node's `y` never exceeds `ceiling_y` (INV-GRM-520).
- The rock mesh has `10 * 4^k + 2` vertices and `20 * 4^k` faces; facets and displacement never add or
  remove vertices or faces (INV-GRM-532).
- The convex proxy's vertices are a subset of the vertices of the displaced mesh's convex hull, so the
  proxy is contained in that hull, and it has at most `collider_vertices` vertices (INV-GRM-531).

## References

- Runions, Lane, Prusinkiewicz (2007), https://algorithmicbotany.org/papers/colonization.egwnp2007.html
  (kernel, used with the root extension in §1.1).
- Icosahedron and subdivision: the construction in §3.2 is this specification's; its vertex count
  formula `10 * 4^k + 2` follows from Euler's formula for a triangulated sphere and is an identity
  checked by REQ-GRM-528.
