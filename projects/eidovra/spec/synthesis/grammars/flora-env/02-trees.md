# 02 — Tree grammar (bounded space colonization)

Purpose of this document: define the tree library completely. It also defines the bounded space
colonization kernel that bushes (03) and root systems (04) reuse, so one kernel serves three kinds
and its behaviour is specified once. Physics output of branches is in 08; readability in 09; the
oak-like reference parameter set is in 10.

Algorithm choice (ADR-0275): space colonization in the form of Runions, Lane and Prusinkiewicz
(2007), not an L-system. Reasons, recorded in ADR-0275: branch geometry must follow a user-chosen
crown volume and must respond to obstacles and attractors (sunlight, a hand-placed attractor), and an
L-system cannot express a bounded, volume-filling crown with explicit node counts. Space colonization
is iterative, so its work is bounded by §8 budgets and by the explicit iteration cap.

## 1. Plan

### 1.1 Tree plan type

### type:TreePlan

- **Owner:** GRM

Complete plan of one tree. Every field is listed in the table §1.2 with its range.

```rust
pub struct TreePlan {
    pub header: GrmPlanHeader,          // 01 §1.3, kind must be GrmKind::Tree
    pub run: GrmRunInput,                        // 01 §1.3: seed, art direction, ordinal base
    pub height_m: f64,                  // total height from root to top of crown
    pub trunk_height_fraction: f64,     // crown base = height_m * this
    pub crown_radius_m: f64,            // horizontal semi-axis of the crown volume
    pub crown_shape: CrownShape,
    pub attractor_count: u32,           // attractors sampled in the crown volume
    pub influence_distance_m: f64,      // d_i
    pub kill_distance_m: f64,           // d_k
    pub segment_length_m: f64,          // D, the node spacing and the beam segment length
    pub growth_iterations: u32,         // iteration cap of §3
    pub gravitropism: f64,              // weight of the world-down bias in growth direction
    pub trunk_radius_base_m: f64,       // radius of the root node after pipe scaling
    pub tip_radius_m: f64,              // minimum radius of any node
    pub pipe_exponent: f64,             // alpha of the pipe model
    pub apical_taper: f64,              // per-node radius ratio toward the tip
    pub twig_radius_threshold_m: f64,   // nodes at or below this radius carry foliage
    pub leaf_density: f64,              // probability that a twig node carries a foliage cluster
    pub leaf_size_m: f64,              // radius of one foliage cluster
    pub physics_enabled: bool,          // emit PHY physics and collider values (08 §6.2)
    pub flex_scale: f64,                // multiplier on the material modulus for branches (08 §2.1)
    pub wind_drag_coefficient: f64,     // Cd for foliage and branch drag (08 §7)
}

pub enum CrownShape {
    Oval,       // ellipsoid, horizontal semi-axis = crown_radius_m, vertical = half crown height
    Columnar,   // horizontal semi-axis = 0.5 * crown_radius_m, vertical = half crown height
    Umbrella,   // horizontal semi-axis = crown_radius_m, vertical = 0.5 * half crown height
    Irregular,  // Oval with per-attractor horizontal radial jitter of +-20 percent (§2.1)
}
```

### 1.2 Parameter table

Each row is a `ParamRow` (01 §2.1). Units are metres unless marked. `jitter` is the family
variation fraction (01 §9).

| Field | Unit | min | default | max | jitter |
|---|---|---|---|---|---|
| `height_m` | Metre | 1.0 | 8.0 | 40.0 | 0.15 |
| `trunk_height_fraction` | Ratio | 0.15 | 0.35 | 0.7 | 0.10 |
| `crown_radius_m` | Metre | 0.8 | 3.5 | 20.0 | 0.15 |
| `attractor_count` | Count | 200 | 2500 | 20000 | 0.10 |
| `influence_distance_m` | Metre | 0.2 | 1.2 | 6.0 | 0.10 |
| `kill_distance_m` | Metre | 0.05 | 0.4 | 2.0 | 0.00 |
| `segment_length_m` | Metre | 0.05 | 0.2 | 0.6 | 0.00 |
| `growth_iterations` | Count | 1 | 400 | 2000 | 0.00 |
| `gravitropism` | Fraction | 0.0 | 0.08 | 0.5 | 0.20 |
| `trunk_radius_base_m` | Metre | 0.02 | 0.2 | 1.0 | 0.10 |
| `tip_radius_m` | Metre | 0.004 | 0.012 | 0.05 | 0.00 |
| `pipe_exponent` | Fraction | 2.0 | 2.0 | 3.0 | 0.00 |
| `apical_taper` | Ratio | 0.9 | 0.985 | 1.0 | 0.05 |
| `twig_radius_threshold_m` | Metre | 0.01 | 0.03 | 0.1 | 0.00 |
| `leaf_density` | Ratio | 0.0 | 0.6 | 1.0 | 0.10 |
| `leaf_size_m` | Metre | 0.02 | 0.12 | 0.4 | 0.15 |
| `flex_scale` | Fraction | 0.0001 | 0.001 | 1.0 | 0.00 |
| `wind_drag_coefficient` | Fraction | 0.4 | 0.9 | 1.5 | 0.10 |
| `physics_enabled` | Bool | - | true | - | 0.00 |

`jitter` values of `0.00` mean the field is not varied by family members.

`physics_enabled` is a `BoolRow` (`01` §2.1), mapped to `GenType::Bool` with no range (`common.md` §6.2). Its default is `true`.
An instance sets it with `cmd:generator.instance_set_params` (`set: {"physics_enabled": false}`), and that is the only way
to turn the tree's physics output off for export (08 §6.2, DEF-GRM-R3-834). Every kind document whose plan has the field
(03 bush, grass and flower, 04 vine and rock, 05 water, 06 building and prop) carries the same row in its parameter table.

### 1.3 Cross-field relations

Checked by step 4 of the validation procedure (01 §2.2). Failure is
`err:grm.param_relation_violated`.

| Relation | Reason |
|---|---|
| `kill_distance_m < influence_distance_m` | Otherwise an attractor is removed before it can influence a node. |
| `segment_length_m <= kill_distance_m` | Otherwise a new node can jump over an attractor it should have consumed, and the attractor stays unreachable. |
| `tip_radius_m < trunk_radius_base_m` | Radii must taper from base to tip. |
| `trunk_height_fraction * height_m + segment_length_m <= height_m` | The trunk pre-growth (§3 step 0) must end below the top of the crown. |
| `influence_distance_m <= 2 * crown_radius_m` | Attractors span the crown; an influence radius wider than the crown would connect every node to every attractor. |

## 2. Crown volume and attractor sampling

### 2.1 Crown geometry

Let `h = height_m`, `c = trunk_height_fraction * h` (crown base height), `a = crown_radius_m`,
`b = (h - c) / 2` (vertical semi-axis of the Oval crown), `y_c = c + b` (crown centre height).

| Shape | horizontal semi-axis `a_h` | vertical semi-axis `b_v` |
|---|---|---|
| Oval | `a` | `b` |
| Columnar | `0.5 * a` | `b` |
| Umbrella | `a` | `0.5 * b` |
| Irregular | `a` (per-attractor factor below) | `b` |

Irregular jitter: for every accepted attractor `k`, `f_k = 1 + 0.2 * (2 * u_k - 1)` with
`u_k = draw_unit_f64(seed_attr, idx)` drawn after the three coordinate draws of the attractor (§2.2).
The horizontal coordinates are multiplied by `f_k`.

The crown is the ellipsoid `{ (x, y, z) : (x/a_h)^2 + ((y - y_c)/b_v)^2 + (z/a_h)^2 <= 1 }`
with `y >= c`. The ellipsoid is defined in tree object space (metre; root at the origin; +Y up).

### 2.2 Attractor sampling (bounded rejection)

Stream: `seed_attr = S(skeleton, attractors)` (01 §4.1). The stream is a stage stream indexed by draw
number, not a part stream, because attractors are not parts.

```
accepted = []
draw_index = 0
for k in 0 .. attractor_count:
    attempts = 0
    loop:
        if attempts == 64: return err:grm.attractor_placement_failed {attempts, requested: attractor_count}
        ux = draw_unit_f64(seed_attr, draw_index);      ux' = 2*ux - 1
        uy = draw_unit_f64(seed_attr, draw_index + 1);  uy' = 2*uy - 1
        uz = draw_unit_f64(seed_attr, draw_index + 2);  uz' = 2*uz - 1
        draw_index += 3;  attempts += 1
        if ux'^2 + uy'^2 + uz'^2 > 1: continue            # rejection in the unit ball
        p = (a_h * ux', y_c + b_v * uy', a_h * uz')        # Oval/Columnar/Umbrella mapping
        if shape == Irregular:
            f = 1 + 0.2 * (2 * draw_unit_f64(seed_attr, draw_index) - 1); draw_index += 1
            p.x *= f; p.z *= f
        accepted.push(p); break
```

Each attractor uses at most 64 attempts, so the expected rejection rate (1 - pi/6 ≈ 0.476 for the
unit ball in a cube) is far below the cap. Positions are computed as `f64` with `+ - *` only, so they
are bit-identical across platforms (contracts §10.1). The unit-ball test is `<= 1` on the squared
sum, with no square root.

Attractors are stored in the order accepted. This order is the iteration order of §3. Sampling adds `ceil(n_draws / 64)` work units to
`work_units`, where `n_draws` is the number of `draw_unit_f64` calls it made (01 §8.1, one unit per batch of 64 draws).

### 2.3 Attractor and node records

```rust
pub struct Attractor {
    pub position: Vec3,       // GEO type, object space, metre
    pub alive: bool,         // false once consumed (§3.4 step 3); removed from the list at iteration end
    pub nearest: Option<u32>, // cached nearest node within d_i (§3.2); None until a node lies within d_i
    pub nearest_d2: f64,     // squared distance to `nearest`; meaningful only when `nearest` is Some
}

pub struct GrowthNode {
    pub position: Vec3,      // object space, metre
    pub parent: Option<u32>, // index into the node list; None only for the root
    pub depth: u32,          // number of edges from the root
    pub children: u32,       // number of child nodes; maintained by growth
    pub fixed: bool,         // true for trunk pre-growth nodes (§3.3); marks the trunk chain only, never excludes a node from growth
}

pub struct TreeSkeleton {
    pub nodes: Vec<GrowthNode>,     // creation order; parent index < child index always
    pub termination: ColonizationEnd,
    pub unreached: u32,             // attractors still alive at termination
    pub iterations_run: u32,
    pub work_units: u64,            // counted per §8.1 of 01
}

pub enum ColonizationEnd {
    Exhausted,        // no attractor alive
    Stalled,          // an iteration produced no new node; remaining attractors are out of reach
    NodeCap,          // node count reached max nodes of 01 §8.1 before exhaustion
    IterationCap,     // growth_iterations reached
}
```

The root is node `0`, at position `(0, 0, 0)`.

## 3. Space colonization kernel

The kernel is shared by trees, bushes (03) and root systems (04). Its sections 3.1 to 3.6 (parameters, spatial hash and registration,
trunk pre-growth, iteration, termination, work bound) are in `02a-colonization-kernel.md` and are cited everywhere as `02 §3.x`.
The kernel takes a `ColonizationParams`, a root set and an attractor set, and returns a `TreeSkeleton`.

## 4. Branch radii — pipe model with apical taper (Radii stage)

Input: `TreeSkeleton`, `TreePlan`. Output: one radius per node.

Process nodes in descending index order (children always have larger indices than parents, so every
child is processed before its parent). With `alpha = pipe_exponent`, `rho = apical_taper`,
`t = tip_radius_m`:

```
for n in (0 .. nodes.len()).rev():
    if children(n) == 0:
        r(n) = t                                  // a leaf takes the tip radius exactly; no taper factor
    else:
        S = ( sum over children c of r(c)^alpha ) ^ (1 / alpha)
        r(n) = max(t, S / rho)
```

Taper direction: with `rho < 1` each step toward the root multiplies the radius by `1 / rho`, so a
radius shrinks by the factor `rho` per node toward the tip. A leaf is the start of that recursion and is not divided by `rho`, so its
unscaled radius is `t` and the rescale below returns it to `t` unchanged (DEF-GRM-R1-542). `S` is at least the largest child radius,
so `r(parent) >= r(child)` for every edge (INV-GRM-513). Subtrees are therefore thinner at their tips,
which is what pruning in 09 relies on.

Then rescale about the tip radius so the root has the requested base radius and every tip keeps
exactly the tip radius. Let `r_u(n)` be the radii of the formula above and `r_u0 = r_u(0)`:

```
if r_u0 > t:
    r(n) = t + (r_u(n) - t) * (trunk_radius_base_m - t) / (r_u0 - t)   for all n
else:                                             // no branching and apical_taper == 1
    r(n) = trunk_radius_base_m                     for all n
```

Justification: `alpha = 2` is the classical pipe-model rule (cross-sectional area is conserved at a
branch point); `alpha` in `[2, 3]` lets the user trade thick trunks for slender limbs. `rho < 1`
produces apical taper on single-child chains. The affine map `x -> t + (x - t) * s'` has `s' > 0`
and is increasing, so `r(parent) >= r(child)` is preserved (INV-GRM-513). Every radius is at least
`t`, because `r_u(n) >= t` and the map fixes `t`. The base radius is exact, and in the `r_u0 > t` branch a leaf radius is
exactly `t` (its unscaled radius is `t`, so the map returns `t`). In the `else` branch every radius is `trunk_radius_base_m`, so the tip radius is that value; the bound of INV-GRM-512
still holds there, and that branch is reached only by an unbranched chain with `apical_taper == 1`. Thin-part decisions in 09 therefore use the plan's `tip_radius_m` directly.

Edge cases:
- Root with no children: the trunk pre-growth (§3.3) always creates `k >= 1` trunk nodes, because
  `c >= 0.15 m` and the root has children from the first step, so a root without children is not
  reachable for a validated tree. If the kernel nevertheless ends with the root as its only node, the
  stage fails with `err:grm.budget_exceeded` (`budget = "trunk_nodes"`) as a defect guard for trees
  and bushes, never returning a trunkless tree. Root systems do not use this guard (04 §1.4).
- `r(0) > 0` always, because `t > 0`; the `else` branch covers `r_u0 == t`, so there is no division
  by zero.
- The stage emits no diagnostics of its own. Thin parts are decided by 09.

Exponents: `r^alpha` and `x^(1/alpha)` use `eidovra-math::pow` (contracts §10.3), except for
`alpha = 2`. For `alpha = 2` the stage computes `r^2` as `r * r` and `x^(1/2)` as `sqrt(x)`, and
never calls `pow`. These are the definitions of those values for `alpha = 2`; the special case keeps
the default path free of a transcendental call (REQ-GRM-521).

## 5. Branch chains and parts (Surface stage)

### 5.1 Chain extraction

A **junction** is a node with `children(n) != 1`: a leaf (zero children) or a branch point (two or
more children). A **chain** is a maximal path `n_0, n_1, ..., n_m` (`m >= 1`) of parent-to-child edges
such that `n_0` is the root or a junction, `n_1 .. n_(m-1)` have exactly one child, and `n_m` is a
junction. Every node that is a junction with children therefore ends one chain and starts one chain
per child; the two chains share that node. Every edge belongs to exactly one chain.

```rust
pub struct BranchChain {
    pub nodes: Vec<u32>,        // node indices, base first; length >= 2
    pub depth: u32,             // branch order, §5.2
    pub parent_chain: Option<u32>, // chain whose last node is nodes[0]; None for the first chain of the kernel
    pub is_trunk: bool,         // true only for the chain that starts at node 0 of a tree kernel
}
```

Depth rule (branch order). For a tree, the trunk chain has depth 0. A chain with a parent chain has
depth `depth(parent_chain) + 1`, except a continuation piece produced by splitting (below), which has
the depth of the piece before it. For bushes and root systems, the chains that start at a kernel root
have depth 1 (they are stems or collars), and their descendants follow the same rule.

A chain that starts at a kernel root has `parent_chain = None`. Chains are emitted in order of their
first node index.

Splitting. A chain with more than `MAX_CHAIN_SEGMENTS` edges is cut every `MAX_CHAIN_SEGMENTS` edges.
The cut node is the last node of one piece and the first node of the next, so consecutive pieces share
exactly one node. The later piece has `parent_chain` equal to the earlier piece and the same depth.
Diagnostic `ChainSplit` is emitted for each split chain (01 §6). Every piece keeps the key, region
and depth of its chain (§5.2); the pieces take consecutive ordinals of that key in piece order.

Sharing summary: junctions and split cut nodes are the only nodes that belong to more than one chain.

### 5.2 Keys and regions

| Chain | Semantic key | Region | Notes |
|---|---|---|---|
| `is_trunk` | `trunk.base` | `BarkTrunk` | one ordinal per piece (§5.1 splitting); the first piece has ordinal 0 |
| depth 1 | `branch.primary` | `BarkTrunk` if start radius ≥ 0.5 × `trunk_radius_base_m`, else `BarkBranch` | |
| depth 2 | `branch.secondary` | `BarkBranch` | |
| depth ≥ 3 | `branch.twig` | `BarkBranch` | twig chains below `twig_radius_threshold_m` are then foliage carriers |

Keys are the chain's own `(key, ordinal)`; ordinals are assigned per §5.2 of 01 by creation order.

### 5.3 Geometry of a chain part

`PartGeometry::Polyline { points, radii }` with `points[i] = position(nodes[i])` and
`radii[i] = r(nodes[i])`. The part transform is identity in object space; the points are already in
object space. Polyline points are the node positions exactly; no smoothing is applied in this stage.
Smoothing for display is a rendering concern (REN) and must not change the physical chain.

## 6. Foliage (Foliage stage)

For each node `n` with `r(n) <= twig_radius_threshold_m` **or** `children(n) == 0`:

Foliage draws are indexed by node number, not by part stream (01 §4.1): the draw for node `i` is the
same value whatever other nodes exist. Streams are `S(foliage, cluster)`, `S(foliage, offset)` and
`S(foliage, size)`, where `node_index` is the index in the node list (§2.3).

1. Draw `u = draw_unit_f64(S(foliage, cluster), node_index)`.
2. If `u < leaf_density`, create a cluster. The draw is compared with the threshold only, so the set of
   nodes that carry a cluster grows monotonically with `leaf_density`.
3. Cluster centre: `n.position + (0.5 * segment_length_m) * (2d - 1)` on each axis, where the three
   values `d` are `draw_unit_f64(S(foliage, offset), 3 * node_index + a)` for `a = 0, 1, 2`. The offset
   lies in a cube of half-width `0.5 * segment_length_m`. The offset depends on the segment length,
   not on `leaf_size_m`, so changing the leaf size moves no cluster centre (AC-GRM-506.2).
4. Cluster size: `size = leaf_size_m * (1 + 0.25 * (2 * draw - 1))`, with
   `draw = draw_unit_f64(S(foliage, size), node_index)`.

Output: `PartGeometry::Point { position, size }`, semantic key `leaf.cluster`, region `Foliage`,
ordinal by creation order (node index order). A cluster is one part, not one per leaf, so the part
count is bounded by node count (MAX_PARTS, 01 §8.1).

Clusters are placed only where the stage draws below threshold, so a higher density adds clusters and
never moves existing ones: the draw for each node is independent of `leaf_density` (the draw is
compared to the threshold, not used to position the cluster). Positions depend only on node index and
the stream, so raising `leaf_density` keeps every existing cluster in place.

## 7. Tree output summary

The tree's `GrmOutput` (01 §6) contains:

- `parts`: one trunk chain (`trunk.base`), `branch.primary`, `branch.secondary`, `branch.twig`
  Polyline parts, then `leaf.cluster` Point parts. Ordered: chains in §5.1 order, then clusters in node
  order.
- `physics`: one beam chain per `BranchChain`, derived in 08 §2.
- `colliders`: capsules along the trunk chain only (08 §5.1).
- `wind`: `FoliageWindResponse` (08 §7).
- `bounds`: from Polyline and Point parts.

## 8. Edge cases

| Case | Required behaviour |
|---|---|
| `attractor_count` smaller than the number of nodes that can be reached | Growth stops at `Stalled`; the tree is short but valid. `unreached` reports the count. |
| Attractors inside `d_k` of the trunk pre-growth | Removed in step 3 of the first iteration; no node is created for them. |
| `influence_distance_m` larger than the crown | Rejected by relation §1.3 (`2 * crown_radius_m`). |
| `growth_iterations == 1` | One iteration; the result is the trunk plus one layer of children. Valid. |
| All attractors on one side of the trunk | Growth is asymmetric; no correction is applied. The shape is the result of the inputs. |
| Two attractors at exactly the same position | Both count separately in step 1 and both are removed together in step 3. |
| `gravitropism == 0` | `bias` is the zero vector and step 2b gives `w = v` (§3.4 2b). |
| `pipe_exponent == 3` | Radii thicken more slowly toward the root; the base scaling still applies. |
| No attractor reachable from any node | `Stalled` at iteration 1; the trunk pre-growth (§3.3) remains and is a complete tree of `k` trunk edges with radii from §4. Valid. |

## 9. Diagnostic for stalled growth

A `Stalled` run (§3.5 step 2) emits `GrmWarningCode::UnreachedAttractors` with the count in
`message`. The code is part of the enumeration in 01 §6.

## 10. Invariants of the kernel

- Parent index is strictly less than child index for every node (INV-GRM-510).
- Every node except the root has exactly one parent; the root has none (INV-GRM-510).
- `children(n)` equals the number of nodes whose parent is `n` (INV-GRM-510).
- The total number of nodes never exceeds `max_nodes` (INV-GRM-511).
- Every radius is finite and `>= tip_radius_m`, and the root radius equals `trunk_radius_base_m`
  (INV-GRM-512). The bound is `tip_radius_m` itself: the rescale of §4 fixes `t`, so no scale factor `s` appears.
- For every edge `(parent, child)`, `r(parent) >= r(child)` after the base scale (INV-GRM-513).

## 11. Mathematical semantics

- Node positions are `p_child = p_parent + D * w`, with `|w| = 1`, so every edge of an unclamped
  kernel (trees and bushes) has length `D` up to f64 rounding. The rounding is part of the spec: it
  is the correctly rounded result of the listed operations. Root edges are shorter when the ceiling
  of 04 §1.1 clamps them, so this claim does not hold for root systems.
- The pipe rule: at a branch point the cross-section obeys `r_parent^alpha = sum r_child^alpha` before
  the apical factor `rho` and the base scale `s`.
- Crown volume: the ellipsoid of §2.1; the attractor density is uniform in the ball of §2.2 mapped
  affinely to the ellipsoid, so attractor density per unit crown volume is `attractor_count / V_crown`
  where `V_crown = (4/3) pi a_h^2 b_v` for Oval (the other shapes scale `a_h` or `b_v`).

## 12. Decision references

ADR-0275 (algorithm), ADR-0276 (physics derivation, 08), ADR-0278 (wind parameter vector, 08),
ADR-0279 (readability, 09).

## References

- Runions, Lane, Prusinkiewicz, "Modeling Trees with a Space Colonization Algorithm" (2007),
  https://algorithmicbotany.org/papers/colonization.egwnp2007.html. The kernel of §3 uses the
  attractor-to-closest-node association and the normalized-sum growth direction of that paper. The
  gravitropism bias, the trunk pre-growth, the pipe-model radii, the apical taper and the budgets are
  this specification's additions, each defined above.
