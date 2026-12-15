# 10 — Worked parameter sets and reference scenarios

These are the reference plans for the four scenarios this directory must cover: an oak-like tree (§1), a bush (§2), a
grass patch (§3) and the layered forest (§4). Every value is inside its table in 02 to 07 and passes validation
unchanged (REQ-GRM-561). The derived quantities are computed from the formulas of the kind documents, so an implementer
can check them by hand. No measured timing or benchmark value is claimed here. The silhouette rubric of §5 is the
only reference material, because no reference images were supplied (ADR-0014).

Common header for each set: `grammar_version = 1`, `art_direction = None` (project default, `pixels_per_metre = 16.0`),
`ordinal_base = 0` unless stated, `physics_enabled = true` unless stated, and the seed given in each section.

## 1. Oak-like tree (scenario: reference tree)

Seed: `Seed(0x0A4B_0001)`. Kind `Tree`.



```rust
TreePlan {
    header: GrmPlanHeader { kind: GrmKind::Tree, grammar_version: 1 },
    run: GrmRunInput { seed: Seed(0x0A4B_0001), art_direction: None, ordinal_base: 0 },
    height_m: 12.0,
    trunk_height_fraction: 0.35,
    crown_radius_m: 4.5,
    crown_shape: CrownShape::Oval,
    attractor_count: 2400,
    influence_distance_m: 1.5,
    kill_distance_m: 0.5,
    segment_length_m: 0.25,
    growth_iterations: 400,
    gravitropism: 0.08,
    trunk_radius_base_m: 0.3,
    tip_radius_m: 0.012,
    pipe_exponent: 2.0,
    apical_taper: 0.985,
    twig_radius_threshold_m: 0.03,
    leaf_density: 0.6,
    leaf_size_m: 0.12,
    physics_enabled: true,
    flex_scale: 0.001,
    wind_drag_coefficient: 0.9,
}
```

Checks against the tables (all pass):

| Relation (02 §1.3) | Values | Holds |
|---|---|---|
| `kill < influence` | 0.5 < 1.5 | yes |
| `segment <= kill` | 0.25 <= 0.5 | yes |
| `tip < trunk base` | 0.012 < 0.3 | yes |
| `trunk_fraction * height + segment <= height` | 4.2 + 0.25 <= 12 | yes |
| `influence <= 2 * crown radius` | 1.5 <= 9.0 | yes |

Derived values (02 §2.1, §3.3, §4, §6):

- Crown base `c = 0.35 * 12 = 4.2 m`; vertical semi-axis `b = (12 - 4.2) / 2 = 3.9 m`; crown centre `y_c = 8.1 m`;
  horizontal semi-axis `a_h = 4.5 m`.
- Trunk pre-growth `k = ceil(4.2 / 0.25) = 17` nodes, top at `17 * 0.25 = 4.25 m`, which is at least `c` (REQ-GRM-520).
- Node cap `KERNEL_NODE_CEILING = 20000`; 2400 attractors; at most 400 iterations; the work bound is derived below and is below `MAX_WORK_UNITS`.
- The branch radii obey the pipe rule of 02 §4 with `alpha = 2` and `rho = 0.985`; the base radius is `0.3 m`.
- Foliage: a node carries a cluster when its draw is below `0.6`; cluster size `0.12 * (1 +- 0.25)`, so every cluster's
  diameter lies in `[2 * 0.09 * 16, 2 * 0.15 * 16] = [2.88, 4.8] px` at the default scale.
- The trunk chain is anchored at the origin; its first-mode frequency follows 08 §7.3 from the base section.

Expected output shape: the trunk chain (`trunk.base`, `BarkTrunk`), depth-1 chains (`branch.primary`), deeper
chains (`branch.secondary`, `branch.twig`), leaf clusters (`leaf.cluster`, `Foliage`), trunk capsules (at most 8),
wind response.

Work bound (DEF-GRM-R1-504). The kernel bound of 02 §3.6 is `A * (I + max_nodes + 4) + max_nodes` with `A = 2400` attractors,
`I = 400` iterations and `max_nodes = 20 000`. The values are:

| Source | Bound | Units |
|---|---|---|
| Attractor sampling (at most 4 batches of 64 draws per attractor) | `4 * 2400` | 9 600 |
| Association reads (step 1, one per alive attractor per iteration) | `2400 * 400` | 960 000 |
| Node creation (step 2, one per child) | `max_nodes` | 20 000 |
| Registrations (each node registered once, each registration evaluates at most the 2400 alive attractors) | `20 000 * 2400` | 48 000 000 |
| Kernel total | `2400 * 20 404 + 20 000` | 48 989 600 |
| Later stages: at most 2 node visits per node in each of the 10 stages after Skeleton | `20 * 20 000` | 400 000 |
| Per-part draw batches: at most one per cluster and chain, so at most `2 * 20 000` | | 40 000 |
| **Bound for the oak** | | **49 429 600** |

The bound 49 429 600 is below `MAX_WORK_UNITS = 50 000 000` by 570 400 units, for every geometry the kernel can produce, so the oak
meets its budget without a measured count. The bound is not the expected count: a run's `work_units` is far below it, because it
counts the attractors actually alive in the 27 cells of each node, and the number of nodes of a run is not `max_nodes`. The attractor
count of 2400 is chosen so that the bound holds (3000 attractors would give `3000 * 20 404 + 20 000 = 61 232 000 > MAX_WORK_UNITS`).
If a revision changes `attractor_count` or `growth_iterations` of this set, the bound is recomputed with the same table, and a set whose
bound exceeds `MAX_WORK_UNITS` is changed (`attractor_count` is reduced; the budget is not raised). REQ-GRM-569 checks the bound.

Final radii and the pruning threshold (DEF-GRM-R1-542). With `t = tip_radius_m = 0.012 m`, `trunk_radius_base_m = 0.3 m`, `alpha = 2` and
`rho = 0.985`, the Radii stage of 02 §4 sets the unscaled radius of every leaf to `t` and of every node with children to
`max(t, S / rho)`. The rescale then gives the values below, none of which depends on a run:

| Quantity | Final value | Derivation |
|---|---|---|
| Root radius `r(0)` | `0.3 m` | the rescale fixes the root at `trunk_radius_base_m` (the `r_u0 > t` branch always applies: the root has children, so `r_u0 >= t / rho > t`) |
| Every leaf node (tip radius) | `0.012 m` exactly | unscaled `t`, fixed by the rescale |
| Scale of the rescale | `lambda = 0.288 / (r_u0 - 0.012)` | `(0.3 - 0.012) / (r_u0 - 0.012)` |
| Node of unscaled radius `r_u` | `0.012 + (r_u - 0.012) * lambda` | 02 §4 |
| Pruning threshold of a depth-2 or deeper chain | largest radius `< 0.015625 m` | 09 R2: `0.5 / (2 * 16)` |
| Smallest start radius of a depth-2 or deeper chain | unscaled `sqrt(2) * 0.012 / 0.985 = 0.017229` | two leaf children: `S = sqrt(2) * t` |

A chain starts at the root or at a junction (02 §5.1), so its largest radius is the radius of its first node, which has at least two
children. The smallest such node has two leaf children and unscaled radius `0.017229` (hand computed to five digits). That twig chain is
pruned exactly when `0.012 + 0.005229 * lambda < 0.015625`, that is `lambda < 0.69324`, that is `r_u0 > 0.012 + 0.288 / 0.69324 = 0.42744`
(five digits). Two consequences hold for every kernel output: the trunk chain (mandatory, largest radius `0.3 m`) and every depth-1 chain
(mandatory, 09 R1) are never pruned, and no leaf node radius differs from `0.012 m`. The value `r_u0` and therefore the pruned set of the
intermediate twig chains are outputs of the kernel, recorded as golden values (below).

Golden values (DEF-GRM-R1-556). The remaining expected quantities depend on the exact point cloud and node topology that the
kernel builds, which a hand derivation cannot check: the number of attractors that survive, the number of nodes, parts, clusters and
capsules, the count of depth-1 chains, the unscaled root radius `r_u0`, `work_units` and the first-mode frequency of the trunk chain
(08 §7.3). They are fixed by one recorded run of the reference implementation: the canonical output, those counts, `r_u0`, the
trunk first-mode frequency (as the bit pattern of the `f64`) and the BLAKE3 digest of the canonical output are stored in the
TEST-GRM-561 fixture. The fixture is recorded only if the run satisfies the checks of REQ-GRM-569 (work bound, radius invariants, `work_units`
at most the bound above) and its depth-1 chain count is at least 6 (AC-GRM-563.1); if the run does not, the revision changes the
plan of this set, never the thresholds, and records the fixture of the changed plan. After recording, the fixture is the oracle: every
later run must reproduce the counts and the digest exactly (AC-GRM-569.3), and the depth-1 threshold of AC-GRM-563.1 is the recorded
count.

The tip radius is exact in the output (02 §4 rescale). The 09 §6 value `X_px = 0.384` is the extent of a hypothetical chain whose largest
radius is `t`; no chain of the oak has that extent, and the pruning of a twig chain follows the threshold stated above.

## 2. Bush (scenario: understorey bush)

Seed: `Seed(0x0A4B_0002)`. Kind `Bush`.



```rust
BushPlan {
    header: GrmPlanHeader { kind: GrmKind::Bush, grammar_version: 1 },
    run: GrmRunInput { seed: Seed(0x0A4B_0002), art_direction: None, ordinal_base: 0 },
    height_m: 1.1,
    spread_m: 1.4,
    stem_count: 5,
    attractor_count: 400,
    influence_distance_m: 0.35,
    kill_distance_m: 0.12,
    segment_length_m: 0.07,
    growth_iterations: 120,
    gravitropism: 0.05,
    stem_radius_base_m: 0.018,
    tip_radius_m: 0.004,
    pipe_exponent: 2.0,
    apical_taper: 0.97,
    twig_radius_threshold_m: 0.012,
    leaf_density: 0.8,
    leaf_size_m: 0.06,
    physics_enabled: true,
    flex_scale: 0.001,
    wind_drag_coefficient: 0.9,
}
```

Checks (03 §1.1): `kill 0.12 < influence 0.35`; `segment 0.07 <= kill 0.12`; `tip 0.004 < stem base 0.018`;
`influence 0.35 <= spread 1.4`; `segment 0.07 <= 0.2 * height 0.22`. All hold.

Derived: stem roots lie in the disc of radius `1.4 / 4 = 0.35 m`; each stem is pre-grown to `0.2 * 1.1 = 0.22 m`,
which is `k = ceil(0.22 / 0.07) = 4` segments, top at `0.28 m`, inside the envelope of height `1.1 m`.
Cluster size `0.06 (1 +- 0.25)` gives diameters `[1.44, 2.4] px` at the default scale; clusters with diameter below
`2.0 px` are kept and reported (09 R3). The trigger envelope is an ellipsoid with semi-axes `(0.7, 0.55, 0.7)`
(03 §1.5).

## 3. Grass patch (scenario: ground cover)

Seed: `Seed(0x0A4B_0003)`. Kind `Grass`.



```rust
GrassPlan {
    header: GrmPlanHeader { kind: GrmKind::Grass, grammar_version: 1 },
    run: GrmRunInput { seed: Seed(0x0A4B_0003), art_direction: None, ordinal_base: 0 },
    blade_count: 120,
    patch_radius_m: 0.6,
    blade_height_m: 0.25,
    blade_height_variance: 0.3,
    blade_base_width_m: 0.008,
    blade_thickness_ratio: 0.2,
    segments: 4,
    lean_max_rad: 0.5,
    curvature: 0.4,
    physics_enabled: true,
    flex_scale: 0.001,
    wind_drag_coefficient: 1.1,
}
```

Checks (03 §2.1): `blade_base_width * 0.5 = 0.004 <= blade_height * 0.25 = 0.0625`. Holds.

Derived: blade roots lie in the disc of radius `0.6 m`; a blade height lies in `0.25 * [0.7, 1.3] = [0.175, 0.325] m`; the
tip radius is `0.15` of the root radius (03 §2.3). Blade visible length at the default scale is
`0.175 * 16 = 2.8 px` to `0.325 * 16 = 5.2 px`, so no blade is pruned by 09 R2 at this plan (every blade has length
above `0.5 px`). Blade count 120 is below `MAX_BLADES = 1000`.

## 4. Layered forest (scenario: layered forest)

A forest is not a grammar plan: ENV places instances, and each instance is one plan from this section with its own
`ordinal_base`. The forest fixes the four layers, how many instances each layer places per 40 m by 40 m plot, the plan
of each layer, and the `ordinal_base` of each member. Counts are placement inputs for ENV, and the plans are the
ones of §1 to §3 and the flower below.

### 4.1 Layers and counts

| Layer | Plan | Instances per plot | `ordinal_base` of member `i` |
|---|---|---|---|
| Canopy | §1 oak, `height_m` jittered by family rules | 9 | `1_000_000 + i` |
| Understorey | §2 bush | 30 | `2_000_000 + i` |
| Ground cover | §3 grass patch | 40 | `3_000_000 + i` |
| Flowers | §4.2 flower | 60 | `4_000_000 + i` |

Members are numbered `i = 0 .. count - 1` within their layer. Because the bases are separated by `10^6` and every count
is below `10^6`, all `ordinal_base` values are pairwise distinct across the forest (REQ-GRM-562). Every member keeps the
layer's header seed, so members differ only through `member_seed` (01 §4.2).

### 4.2 Flower plan

Seed: `Seed(0x0A4B_0004)`. Kind `Flower`. Values: `stem_length_m 0.35`, `stem_segments 3`, `stem_radius_m 0.003`,
`head_radius_m 0.03`, `petal_count 5`, `petal_length_ratio 0.6`, `petal_cup 0.3`, `head_tilt_rad 0.2`,
`physics_enabled true`, `flex_scale 0.001`, `wind_drag_coefficient 0.9`.

Checks (03 §3.1): `stem_radius 0.003 < head_radius 0.03`. Holds.

Derived: the petal length is `0.03 * 2 * 0.6 = 0.036 m`, which is `0.576 px` at the default scale (09 §6), so petals are
kept and reported as thin. The head diameter is `0.06 m = 0.96 px`.

### 4.3 Forest-level rules

- The forest is valid if every layer's plan validates (REQ-GRM-561) and every `ordinal_base` is distinct (REQ-GRM-562).
- Scene placement, spacing and the removal of overlaps are ENV decisions. This section fixes counts, not positions.

## 5. Silhouette rubric for the oak (REQ-GRM-563.2)

No reference images were supplied (ADR-0014). The rubric below is the reference for the subjective judgement. A reviewer
renders the oak of §1 in side view at 16 pixels per metre, with the crown centred, and checks each item:

1. A single trunk is visible from the base up into the crown, with at least one primary branch visible on each side.
2. The crown reads as a volume of separate clumps of foliage, not as a single blob and not as a sparse set of dots: at
   least six distinct clumps are visible.
3. No fragment floats detached from the tree (every chain starts at a node of its parent chain, so the geometry is connected by construction, and the junctions of 08 §2.4 keep
   the physics connected; a reviewer
   checks the render for stray clumps).
4. The outline is wider than the trunk in the upper third of the crown and narrower at the base (the Oval crown shape of
   02 §2.1).

The judgement is "reads as an oak" when all four items hold. The exact checks (REQ-GRM-563.1) run before the judgement.

## 6. Decision references

- The worked sets use only the values of the tables in 02 to 07; no set overrides a table bound.
- The bush and flower sub-pixel cases in §2 and §4.2 are intentional: they show the thin-part report of 09 R3 at the
  default scale, and are not failures.
