# 03 — Bush, grass and flower grammars

Three libraries share one visual rule set (09) and one physics rule set (08). Bushes reuse the
space colonization kernel of 02 §3 with several stem roots. Grass uses direct blade construction
with no kernel. Flowers are a stem chain with a petal ring. Field tables, stages, keys and outputs
are in this document; the common model is 01.

## 1. Bush

### 1.1 Plan

### type:BushPlan

- **Owner:** GRM

```rust
pub struct BushPlan {
    pub header: GrmPlanHeader,          // kind must be GrmKind::Bush
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub height_m: f64,                  // top of the foliage envelope above the ground
    pub spread_m: f64,                  // full horizontal diameter of the envelope
    pub stem_count: u32,                // number of ground stem roots
    pub attractor_count: u32,           // attractors in the envelope
    pub influence_distance_m: f64,      // d_i for the kernel of 02 §3
    pub kill_distance_m: f64,           // d_k
    pub segment_length_m: f64,          // D
    pub growth_iterations: u32,
    pub gravitropism: f64,              // small droop
    pub stem_radius_base_m: f64,        // radius of each stem root after scaling (02 §4 per root)
    pub tip_radius_m: f64,
    pub pipe_exponent: f64,
    pub apical_taper: f64,
    pub twig_radius_threshold_m: f64,
    pub leaf_density: f64,
    pub leaf_size_m: f64,
    pub physics_enabled: bool,
    pub flex_scale: f64,
    pub wind_drag_coefficient: f64,
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `height_m` | Metre | 0.3 | 1.1 | 3.0 | 0.15 |
| `spread_m` | Metre | 0.3 | 1.4 | 4.0 | 0.15 |
| `stem_count` | Count | 1 | 5 | 12 | 0.20 |
| `attractor_count` | Count | 50 | 400 | 3000 | 0.10 |
| `influence_distance_m` | Metre | 0.1 | 0.35 | 1.0 | 0.10 |
| `kill_distance_m` | Metre | 0.03 | 0.12 | 0.5 | 0.00 |
| `segment_length_m` | Metre | 0.03 | 0.07 | 0.2 | 0.00 |
| `growth_iterations` | Count | 1 | 120 | 500 | 0.00 |
| `gravitropism` | Fraction | 0.0 | 0.05 | 0.5 | 0.20 |
| `stem_radius_base_m` | Metre | 0.005 | 0.018 | 0.05 | 0.10 |
| `tip_radius_m` | Metre | 0.002 | 0.004 | 0.01 | 0.00 |
| `pipe_exponent` | Fraction | 2.0 | 2.0 | 3.0 | 0.00 |
| `apical_taper` | Ratio | 0.9 | 0.97 | 1.0 | 0.05 |
| `twig_radius_threshold_m` | Metre | 0.005 | 0.012 | 0.03 | 0.00 |
| `leaf_density` | Ratio | 0.0 | 0.8 | 1.0 | 0.10 |
| `leaf_size_m` | Metre | 0.03 | 0.06 | 0.2 | 0.15 |
| `flex_scale` | Fraction | 0.0001 | 0.001 | 1.0 | 0.00 |
| `wind_drag_coefficient` | Fraction | 0.4 | 0.9 | 1.5 | 0.10 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

Cross-field relations (failure `err:grm.param_relation_violated`):

- `kill_distance_m < influence_distance_m`
- `segment_length_m <= kill_distance_m`
- `tip_radius_m < stem_radius_base_m`
- `influence_distance_m <= spread_m`
- `segment_length_m <= 0.2 * height_m` (the pre-grown stem top, at `k * D` with `k = ceil(0.2 h / D)`,
  is below `0.2 h + D <= 0.4 h`, so it lies inside the envelope of height `h`)

### 1.2 Stages

| Stage | Bush behaviour |
|---|---|
| `Envelope` | Ellipsoid envelope: horizontal semi-axis `a = spread_m / 2`, vertical semi-axis `b = height_m / 2`, centre `(0, b, 0)`. Stem root count `stem_count`. |
| `Skeleton` | 1. Place stem roots (§1.3). 2. Pre-grow each stem to height `0.2 * height_m` (02 §3.3 applied per root, with `c = 0.2 * height_m`). 3. Sample attractors (§1.2.1). 4. Run the kernel of 02 §3 with all roots and `ceiling_y = None`. |
| `Radii` | 02 §4 applied with `trunk_radius_base_m := stem_radius_base_m` and the per-root scale rule of §1.4. |
| `Surface` | Polyline per chain (02 §5); depth rule of 02 §5.1: stems are depth 1 (`branch.primary`), depth 2 is `branch.secondary`, depth 3 and deeper is `branch.twig`. The region of a depth-1 chain is `BarkTrunk` when its start radius is at least `0.5 * stem_radius_base_m`, otherwise `BarkBranch` (02 §5.2 with the bush's stem radius in place of the trunk radius). |
| `Foliage` | 02 §6 with `leaf.cluster` keys. |
| `Materials` | Stem chains `BarkBranch`; foliage `Foliage`. |
| `Physics` | Beam chain per chain as 08 §2, anchored at its stem root. |
| `Colliders` | Trigger envelope (08 §5.3). No stem colliders by default. |
| `Readability` | 09 rules. |
| `Assemble` | 01 §5. |

Keys: chains use the keys of 02 §5.2 by depth, as stated in the Surface row. Ordinals follow 01 §5.2.

### 1.2.1 Attractor sampling for bushes

Stream `S(skeleton, attractors)`. The mapping is the Oval mapping of 02 §2.2 with `a_h = a`,
`b_v = b`, `y_c = b`. A draw whose sampled `y` is below `0.2 * height_m` is discarded, and the discard
counts as an attempt. Each attractor therefore lies in the upper ellipsoid `y >= 0.2 h`. The 64-attempt
bound of 02 §2.2 applies to the combined rejection. The `Irregular` shape does not exist for bushes.

### 1.3 Stem root placement

Stem roots are placed on the ground disc of radius `spread_m / 4` centred at the origin, by
bounded rejection with stream `S(skeleton, stems)` (index `idx` counts draws from 0):

```
for j in 0 .. stem_count:
    attempts = 0
    loop:
        if attempts == 64: err:grm.attractor_placement_failed {attempts, requested: stem_count}
        u1 = draw(idx); u2 = draw(idx+1); idx += 2; attempts += 1
        x = 2*u1 - 1; z = 2*u2 - 1
        if x*x + z*z > 1: continue
        root_j = (x * spread_m/4, 0, z * spread_m/4); break
```

Roots are stored in index order. Two roots may be closer than `d_k`; the kernel handles this because
their pre-grown chains coexist and attractors are removed once any node is within `d_k`.

### 1.4 Multi-root radii

For the kernel's multi-root case, the root nodes are the first node of each stem (index in root
order). Radii follow 02 §4 with `S` computed per root's subtree. The rescale of 02 §4 uses the
largest unscaled root radius `r_u = max_j r_u(root_j)` in place of `r_u0`, and `stem_radius_base_m`
in place of `trunk_radius_base_m`:

```
r(n) = t + (r_u(n) - t) * (stem_radius_base_m - t) / (r_u - t)     for all n, when r_u > t
```

(with the `else` branch of 02 §4 when `r_u == t`). The thickest stem root therefore has radius
exactly `stem_radius_base_m` and every stem root has radius at most that value (INV-GRM-512 for
bushes, restated in `11-requirements-core.md`). Using the maximum keeps the bush silhouette stable.

### 1.5 Bush output

- `parts`: stem and branch chains; `leaf.cluster` points.
- `physics`: one beam chain per chain, anchored at ground for stem roots (08 §2.2).
- `colliders`: a single trigger ellipsoid (08 §5.3). Its semi-axes are `spread_m / 2` and `height_m / 2`.
- `wind`: `FoliageWindResponse` (08 §7).

### 1.6 Edge cases

| Case | Required behaviour |
|---|---|
| `stem_count` larger than the number of valid placements | Placement fails with `err:grm.attractor_placement_failed` (`{attempts: 64, requested: stem_count}`; the code is shared by stem and attractor placement, 01 §10). No partial bush. Stems are stored in draw order, so two stems with equal draws keep their draw order. |
| Every stem root reaches `NodeCap` before attractors are exhausted | Valid bush; diagnostic from 02 §3.5. |
| Bush with zero leaves (`leaf_density = 0`) | Valid; no `leaf.cluster` parts; the trigger envelope still exists. |

## 2. Grass

### 2.1 Plan

### type:GrassPlan

- **Owner:** GRM

```rust
pub struct GrassPlan {
    pub header: GrmPlanHeader,        // kind must be GrmKind::Grass
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub blade_count: u32,             // <= MAX_BLADES
    pub patch_radius_m: f64,          // radius of the disc the blade roots are placed in
    pub blade_height_m: f64,          // mean blade height
    pub blade_height_variance: f64,   // relative spread of height, 0 = all equal
    pub blade_base_width_m: f64,      // width at the root
    pub blade_thickness_ratio: f64,   // thickness = width * ratio, for the beam inertia
    pub segments: u32,                // polyline segments per blade
    pub lean_max_rad: f64,            // maximum lean from vertical at the tip
    pub curvature: f64,               // 0 straight, 1 fully curved toward the tip
    pub physics_enabled: bool,
    pub flex_scale: f64,
    pub wind_drag_coefficient: f64,
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `blade_count` | Count | 1 | 120 | 1000 | 0.20 |
| `patch_radius_m` | Metre | 0.05 | 0.6 | 2.0 | 0.15 |
| `blade_height_m` | Metre | 0.05 | 0.25 | 0.8 | 0.20 |
| `blade_height_variance` | Ratio | 0.0 | 0.3 | 0.9 | 0.00 |
| `blade_base_width_m` | Metre | 0.002 | 0.008 | 0.03 | 0.10 |
| `blade_thickness_ratio` | Ratio | 0.05 | 0.2 | 0.5 | 0.00 |
| `segments` | Count | 2 | 4 | 6 | 0.00 |
| `lean_max_rad` | Radian | 0.0 | 0.5 | 1.4 | 0.20 |
| `curvature` | Ratio | 0.0 | 0.4 | 1.0 | 0.10 |
| `flex_scale` | Fraction | 0.0001 | 0.001 | 1.0 | 0.00 |
| `wind_drag_coefficient` | Fraction | 0.4 | 1.1 | 1.5 | 0.10 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

Relation: `blade_base_width_m * 0.5 <= blade_height_m * 0.25` (blades stay slender; failure
`err:grm.param_relation_violated`).

### 2.2 Blade placement

Root positions: `r = patch_radius_m * sqrt(u1)`, `theta = 2*pi*u2`, `(x, z) = (r cos theta, r sin theta)`,
with `u1, u2` from stream `S(skeleton, roots)` at indices `2j` and `2j + 1` for blade `j`.
`sqrt` is correctly rounded; `cos`, `sin` and `2*pi` are from `eidovra-math`. The square root of the
uniform draw gives uniform area density.

Per blade `j`, draws from stream `S(skeleton, blade)` at a fixed block of indices `8j .. 8j+7`:

| Index | Use |
|---|---|
| 0 | height factor `f_h = 1 + blade_height_variance * (2u - 1)`, height `h = blade_height_m * f_h` |
| 1 | azimuth `theta_b = 2*pi*u` |
| 2 | lean `phi = lean_max_rad * (2u - 1)` |
| 3 | width factor `f_w = 1 + 0.2 * (2u - 1)` |
| 4 | segment phase offset `o = 0.1 * (2u - 1)` used in the bend profile below |
| 5 to 7 | unused; reserved so that block size is fixed |

### 2.3 Blade shape

Let `d(theta_b) = (cos theta_b, 0, sin theta_b)` and `up = (0, 1, 0)`. For segment `k` in
`0 .. segments`, the midpoint parameter is `s_k = (k + 0.5) / segments`, and the bend angle is
`beta(s) = phi * (curvature * s^2 + (1 - curvature) * s + o * s)`. Tangent
`t(s) = sin(beta(s)) * d + cos(beta(s)) * up`. Points:

```
p_0 = root
p_{k+1} = p_k + (h / segments) * t(s_k)
```

Width profile over the points `i = 0 .. segments`, with `s_i = i / segments`:
`w_i = blade_base_width_m * f_w * (1 - 0.85 * s_i)`, stored as radius `r_i = w_i / 2`. The tip radius
is `0.15 * r_0`, never zero, so every radius is positive (INV-GRM-530).

Output per blade: `PartGeometry::Polyline { points: [p_0 .. p_segments], radii: [r_0 .. r_segments] }`,
key `blade`, region `Foliage`, ordinal = blade index `j`.

Thickness for physics: `t_blade = blade_base_width_m * f_w * blade_thickness_ratio`, per blade
constant. Used by 08 §2.

### 2.4 Grass output

- `parts`: one Polyline per blade, in blade index order.
- `physics`: for blades with index `j < MAX_HERO_BLADES` (256, 01 §8.1), a three-particle chain
  (08 §4.1): particles at the root `p_0`, the point `p_m` with `m = ceil(segments / 2)`, and the tip
  `p_segments`, anchored at the root. Blades with `j >= MAX_HERO_BLADES` carry no physics; their
  motion is ENV's field tier (ADR-0605). When some blade has no physics because of this tier, one
  `HeroTierLimit` diagnostic is emitted for the output.
- `colliders`: none. Grass is not a collision volume.
- `wind`: `FoliageWindResponse` (08 §7) with the blade drag coefficient.

### 2.5 Stages and edge cases

| Stage | Grass behaviour |
|---|---|
| `Envelope` | Validates the table of 2.1 and the relation. Blade count fixes `MAX_BLADES`. |
| `Skeleton` | Blade root placement (§2.2). No kernel. |
| `Radii` | Blade radii `r_i = w_i / 2` (§2.3). |
| `Surface` | One Polyline per blade (§2.3). |
| `Foliage` | Skipped. The blades are the foliage. |
| `Displace` | Skipped. |
| `Materials` | Region `Foliage` for every blade. |
| `Readability` | 09 §2 (blade arc length, R2 and R3). |
| `Physics` | Hero-tier chains (§2.4). |
| `Colliders` | Skipped (no collider). |
| `Assemble` | 01 §5, key `blade`. |

Fingerprint inputs (01 §7.1): `Envelope` takes the whole header and table; `Skeleton` takes `blade_count`,
`patch_radius_m`, `blade_height_m`, `blade_height_variance`; `Radii` and `Surface` take `blade_base_width_m`,
`segments`, `lean_max_rad`, `curvature`; `Physics` takes `flex_scale`, `blade_thickness_ratio`, `physics_enabled`.

Edge cases: `blade_count == 1` is valid. `blade_height_variance == 0` makes all heights equal. With
`blade_height_variance <= 0.9` the height factor is at least `0.1`, so the smallest blade has height
`0.05 * 0.1 = 0.005 m > 0` (AC-GRM-529.4). `segments == 2` is valid. Every radius is positive because the tip
radius is `0.15 * r_0` and `r_0 > 0` (INV-GRM-530). No zero-length blade is possible under the table.

## 3. Flower

### 3.1 Plan

### type:FlowerPlan

- **Owner:** GRM

```rust
pub struct FlowerPlan {
    pub header: GrmPlanHeader,        // kind must be GrmKind::Flower
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub stem_length_m: f64,           // from the ground to the flower centre
    pub stem_segments: u32,           // beam segments of the stem chain
    pub stem_radius_m: f64,           // constant stem radius
    pub head_radius_m: f64,           // radius of the petal ring
    pub petal_count: u32,
    pub petal_length_ratio: f64,      // petal length = head_radius_m * 2 * ratio
    pub petal_cup: f64,               // 0 flat petals, 1 strongly cupped
    pub head_tilt_rad: f64,           // angle of the head plane from horizontal
    pub physics_enabled: bool,
    pub flex_scale: f64,
    pub wind_drag_coefficient: f64,
}
```

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `stem_length_m` | Metre | 0.05 | 0.35 | 1.5 | 0.15 |
| `stem_segments` | Count | 2 | 3 | 8 | 0.00 |
| `stem_radius_m` | Metre | 0.001 | 0.003 | 0.01 | 0.10 |
| `head_radius_m` | Metre | 0.01 | 0.03 | 0.08 | 0.15 |
| `petal_count` | Count | 4 | 5 | 8 | 0.00 |
| `petal_length_ratio` | Ratio | 0.3 | 0.6 | 1.0 | 0.10 |
| `petal_cup` | Ratio | 0.0 | 0.3 | 1.0 | 0.10 |
| `head_tilt_rad` | Radian | 0.0 | 0.2 | 1.2 | 0.20 |
| `flex_scale` | Fraction | 0.0001 | 0.001 | 1.0 | 0.00 |
| `wind_drag_coefficient` | Fraction | 0.4 | 0.9 | 1.5 | 0.10 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

Relation: `stem_radius_m < head_radius_m`.

### 3.2 Geometry

- Stem: `stem_segments + 1` points on the vertical line from `(0,0,0)` to `(0, stem_length_m, 0)`
  with constant radius `stem_radius_m`. Key `flower.stem`, region `Foliage`.
- Head centre: `C = (0, stem_length_m, 0)`. Head plane normal `n = (sin(tilt), cos(tilt), 0)` with
  `tilt = head_tilt_rad`. Two orthonormal in-plane axes `e1 = (cos(tilt), -sin(tilt), 0)` and
  `e2 = n x e1` (cross product, exact in IEEE for the listed operations).
- Petal `k` (`0 <= k < petal_count`): azimuth `a_k = 2*pi*k / petal_count`. Let
  `L = head_radius_m * 2 * petal_length_ratio` (petal length) and `w = head_radius_m` (petal width
  at its widest). Radial direction `r_k = cos(a_k) e1 + sin(a_k) e2`, lateral direction
  `t_k = -sin(a_k) e1 + cos(a_k) e2`. The petal outline is the six points `(u, v)`, listed in this order and not repeated (`Ring3`, 01 §6)
  `(0,0), (w/2, 0.25L), (w/2, 0.75L), (0, L), (-w/2, 0.75L), (-w/2, 0.25L)`, where `v` runs along the
  radial direction and `u` along the lateral direction. Each outline point maps to
  `P = C + v * r_k + u * t_k + (cup * head_radius_m * (v / L)^2) * n`. The ring is closed implicitly
  (the last point connects to the first). Key `flower.petal`, region `Blossom`, ordinal `k`.
- Centre: `PartGeometry::Point` at `C` with size `head_radius_m * 0.3`. Key `flower.centre`, region
  `Blossom`.

### 3.3 Output

- `parts`: stem Polyline, petal `Ring3` parts (k order), centre Point.
- `physics`: one beam chain for the stem (08 §2), anchored at the ground; the head is a point mass
  at its top, with mass from 08 §4.2 for the head volume `4/3 pi head_radius_m^3` scaled by 0.2.
- `colliders`: none.
- `wind`: `FoliageWindResponse` (08 §7), with the head drag area equal to `pi * head_radius_m^2`.

### 3.4 Edge cases

| Case | Required behaviour |
|---|---|
| `head_tilt_rad = 0` | The head plane is horizontal: `e1 = (1,0,0)`, `e2 = (0,0,1)` up to sign; petals lie flat. Valid. |
| `petal_cup = 1` and `petal_length_ratio = 1` | Valid; petal tips are at height `head_radius_m` above the head plane. |
| `petal_count = 4` at `head_tilt_rad = 1.2` | Valid; petals overlap in projection, which readability (09) does not prune. |

### 3.5 Stages and fingerprint inputs

| Stage | Flower behaviour |
|---|---|
| `Envelope` | Validates the table of 3.1 and `stem_radius_m < head_radius_m`. |
| `Skeleton` | Stem points of 3.2 (the stem is a fixed vertical line; no kernel). |
| `Radii` | Skipped: the stem radius is the constant `stem_radius_m`. |
| `Surface` | Stem Polyline, petal `Ring3` parts, centre `Point`. |
| `Foliage`, `Displace`, `Colliders` | Skipped. |
| `Materials` | Stem and centre in `Foliage` and `Blossom` as in 3.2. |
| `Readability` | 09 §2 (petal length, R1 for the stem and the centre, R2 and R3 for petals). |
| `Physics` | Stem chain (08 §2) and head mass (08 §4.2). |
| `Assemble` | 01 §5, keys `flower.stem`, `flower.petal`, `flower.centre`. |

Fingerprint inputs: `Envelope` takes the header and table; `Surface` takes `head_radius_m`, `petal_count`, `petal_length_ratio`,
`petal_cup`, `head_tilt_rad`, `stem_length_m`, `stem_segments`; `Physics` takes `flex_scale`, `stem_radius_m`,
`physics_enabled`.

Failure behaviour at the minimum values: `stem_radius_m >= 0.001` and `head_radius_m >= 0.01` keep every radius and
every petal size positive, so no zero-radius stem and no zero-size petal can be produced by a validated plan.

## 4. Shared rules for these three libraries

- Foliage and blossom colour bands are assigned from ART's `ColorRamp` by the stage `Materials`
  using 09 §4, never by a colour value in the grammar.
- Stream names follow 01 §4.1 with kinds `bush`, `grass` and `flower`.
- All three return `GrmOutput` with `wind` set. `physics` is empty when `physics_enabled == false`
  and the diagnostic `NoPhysicsRequested` is emitted once.

## References

- Runions, Lane, Prusinkiewicz, "Modeling Trees with a Space Colonization Algorithm" (2007),
  https://algorithmicbotany.org/papers/colonization.egwnp2007.html (kernel used by §1).
