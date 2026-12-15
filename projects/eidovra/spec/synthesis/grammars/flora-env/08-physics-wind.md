# 08 — Physical derivation, collision proxies and wind response

Grammar output carries physics, but GRM has no physics representation of its own (ADR-0276). Every physical value a grammar
emits is a PHY value: `PhysicsBody`, `ConstraintKind`, `Collider` and `PhysicalMaterial` (contracts §9.2, `physics/`). This
document fixes the formulas that turn a grammar's geometry and plan into those values, the material values GRM supplies, and
the one value GRM owns: `FoliageWindResponse`, a parameter vector for wind (ADR-0278).

The derivation runs in the `Physics` and `Colliders` stages (01 §3). Readability (09) runs before them. Pruned parts take their
physics and colliders with them (09 §4). All formulas use `f64` and the operations of contracts §10.2; transcendental functions use
`eidovra-math`.

Decisions of this revision: the derivation of chain stiffness is GRM's and PHY receives explicit compliances (ADR-0289); junctions
between chains are PHY distance constraints of rest length zero (ADR-0289); materials are value rows typed as PHY
`PhysicalMaterial`, because PHY has no material library (ADR-0291); water is the ADR-0606 height field with no grammar wave (ADR-0290).

## 1. Ownership and the derivation boundary

| Output | Type | Owner | Derived in |
|---|---|---|---|
| Beam chain, particle chain, static body, dynamic body | `PhysicsBody` (`BodyKind::BeamChain`, `ParticleChain`, `Anchored`, `Rigid`) | PHY (types); GRM (values) | §2, §3, §4 |
| Junction between chains | `ConstraintKind::Distance` (rest 0) | PHY (type); GRM (value) | §2.4 |
| `Collider` with `ColliderShape::Capsule`, `ConvexHull`, `Ellipsoid`, `Heightfield`, `Box` and `ColliderRole::Trigger` | `Collider` | PHY (type); GRM (values) | §5 |
| Density, Young's modulus and the other `PhysicalMaterial` fields | `PhysicalMaterial` | PHY (type); GRM (rows of §6.1) | §6 |
| Wind parameter vector | `FoliageWindResponse` | GRM | §7 |

PHY names are used throughout: `PhysicsBody.motion` (`MotionType`), `PhysicsBody.kind` (`BodyKind`), `PhysicsBody.mass` (`MassSpec`),
`ChainSpec.root` (`RootSpec`), and `PhysicalMaterial { density, youngs_modulus, damping, static_friction, dynamic_friction,
restitution, thickness }` (`physics/forces-fields.md`). `_interfaces.md` lists the PHY requirements that this document needs and
PHY does not yet state.

## 2. Beam and particle chains

A **beam chain** is derived from one `BranchChain` (02 §5.1) or from one polyline part (a flower stem, a vine). Let the chain have
nodes `p_0 .. p_N` (positions) and radii `r_0 .. r_N`, where `N` is the number of edges, `1 <= N <= MAX_CHAIN_SEGMENTS`.

Per edge `s` (between `p_s` and `p_(s+1)`):

```
L_s    = |p_(s+1) - p_s|                       // geometric length, metre; the rest length
rbar_s = (r_s + r_(s+1)) / 2                   // mean radius of the edge, from the node radii
A_s    = pi * rbar_s^2                         // cross-section, m^2
I_s    = pi * rbar_s^4 / 4                     // second moment of area, m^4
V_s    = A_s * L_s                             // volume, m^3
E_eff  = youngs_modulus(material) * flex_scale // flex_scale from the plan (§2.1)
```

`pi` is the exact constant of `eidovra-math`; `rbar^2` and `rbar^4` are products.

### 2.1 Flexibility

`flex_scale` (a plan field in `(0, 1]`) multiplies the material's Young's modulus for every beam chain of that plan. It is a
modelling parameter, not a physical fact: it makes branches flexible enough to sway under the wind of §7. The default for trees is
`0.001`.

### 2.2 Compliances emitted

GRM computes the compliances itself, from `E_eff`, the section values and the lengths of §2, and emits them explicitly. PHY uses an
explicit compliance in place of its own derivation (`physics/bodies.md` §6.1, "an explicit `*_compliance` value in the payload
overrides the derived value"). So a chain has one stiffness rule, this one, and the flexibility of §2.1 enters only here. PHY's
derivation in §6.1 of its bodies document takes one radius per chain and no flexibility factor, so it is not used for grammar chains.

Stretch compliance of edge `s`, in metre per newton: `alpha_s = L_s / (E_eff * A_s)`. Equivalently the axial stiffness is
`k_axial_s = E_eff * A_s / L_s` and `alpha_s = 1 / k_axial_s`.

Bending compliance at the interior particle `j` (`1 <= j <= N - 1`), in radian per newton metre: the bending stiffness of the joint is
the mean of the two edges' values `EI / L`, `k_bend_j = (E_eff I_(j-1) / L_(j-1) + E_eff I_j / L_j) / 2`, and `alpha_bend_j = 1 / k_bend_j`.

Particle mass. Particle `j` takes half the volume of each adjacent edge: `m_j = density * (V_(j-1) + V_j) / 2`, with the missing
neighbour omitted at the chain ends, and `density` from the material of §6.1. Every `m_j` is strictly positive because every `V_s > 0`.

Per-element values. A chain of `N` edges is emitted with `N` stretch compliances `alpha_s` (in edge order), `N - 1` bending compliances
`alpha_bend_j` (in particle order), one scalar `particle_mass` (the mean of the `m_j`, `density * (V_0 + ... + V_(N-1)) / (N + 1)`; the `m_j` stay the defining formula) and `N + 1` particle radii `r_j` (the node radii, after the rescale of
02 §4). `ChainSpec` of `physics/bodies.md` §2 carries one scalar compliance per chain, so per-element arrays are a PHY requirement
(`_interfaces.md`, PHY, item 1). Under ADR-0289 the shape that GRM emits, and that `ChainSpec` must represent, is
`stretch_compliance: Vec<f64>` of length `N`, `bending_compliance: Vec<f64>` of length `N - 1` and
`particle_radius: Vec<f64>` of length `N + 1`, with `Distance` accepting `rest = 0` (§2.4). Until PHY states that shape
(`DEF-PHY-R7-730`), the physics output of REQ-GRM-553 has no representable target.

### 2.3 Rigid bodies (props, rocks, buildings)

A rigid volume has mass `m = density * V`, where `V` is the volume of its primitive or hull:

- Box with half-extents `(hx, hy, hz)`: `V = 8 hx hy hz`.
- Octagonal prism of radius `r` and height `h`: `V = 8 * (1/2) * r^2 * sin(2 pi / 8) * h`, using `sin(pi/4) = sqrt(2)/2` evaluated by `eidovra-math`.
- Convex hull (rock proxy, 04 §3.4): the divergence-theorem volume over the hull's triangles, `V = sum over faces of (1/6) * a . (b x c)` with the
  face vertices in counter-clockwise order seen from outside.

Bodies with `V <= 0` or a density `<= 0` are a defect, reported as `err:grm.nonpositive_value` with `{field, value}`, `field` naming the density or the
volume. Mass is set by `MassSpec::FromDensity` (PHY derives it from the colliders); GRM sets `density` through the material row.

### 2.4 Junctions

A chain whose first node is the last node of another chain (a branch at a junction, or a split piece of 02 §5.1) is connected to it by a
junction. The junction is one PHY `ConstraintKind::Distance` with `a` = the particle at the parent chain's last node, `b` = the particle at
the child chain's first node, `rest = 0.0` and `alpha = 0.0`. Rest zero makes the two particles coincide, so the child hangs from the
junction; PHY must accept `rest = 0` for this constraint (`_interfaces.md`, PHY, item 2). Junctions are emitted in `GrmOutput.joints` in
child chain order.

Particle indices. Particles are numbered in the order of `GrmOutput.physics`: the particles of body `b` follow those of all earlier bodies,
and inside a body in node order. `joints` refer to these indices.

### 2.5 Anchors

PHY's `RootSpec` decides the first particle:

| Chain | `RootSpec` |
|---|---|
| Tree, trunk chain (`is_trunk`) | `Pinned` at its base node (the origin) |
| Tree, depth-1 and deeper chains | `Free`; their first particle is held by the junction of §2.4 |
| Bush, every stem chain (kernel root) | `Pinned` at the stem root on the ground (`y = 0`) |
| Flower stem | `Pinned` at `(0, 0, 0)` |
| Grass blade (hero tier) | `Pinned` at its root |
| Vine | `Pinned` at the resolved anchor position `p_0` (04 §2.3) |
| Root systems | no physics (§6.2) |

`Pinned` holds the particle at its initial position with an `Anchor` constraint of compliance 0 (`physics/bodies.md` §2).

## 3. Trees and bushes

The branch chains of a tree and a bush are `BeamChain` bodies of material `Hardwood` (§6.1) for regions `BarkTrunk` and `BarkBranch`.
Their `E_eff` is `youngs_modulus(Hardwood) * flex_scale`, and §2 applies unchanged. The first-mode frequency of §7.3 uses the same `E_eff`
and the same section values. Each chain is one `PhysicsBody { motion: Dynamic, kind: BeamChain(ChainSpec), mass: FromDensity, material:
Hardwood }`, with `ChainSpec.root` from §2.5.

## 4. Blades, flower heads and vines

### 4.1 Grass blades

A blade has `segments + 1` points and `segments` edges. Its edges carry a rectangular section instead of a circular one. With the width
`w_i = blade_base_width_m * f_w * (1 - 0.85 s_i)` at parameter `s_i = i / segments` (03 §2.3), the mean width of an edge between
parameters `s_a` and `s_b` is `w = blade_base_width_m * f_w * (1 - 0.85 (s_a + s_b) / 2)`, and the thickness is
`t = blade_base_width_m * f_w * blade_thickness_ratio`. Then

```
A_s   = w_s * t
I_s   = w_s * t^3 / 12                // thin-axis second moment: the blade bends easily across its thickness
```

and §2 applies with these section values. Material `Leaf`.

Hero tier. Only blades with index `j < MAX_HERO_BLADES` (256) carry physics (03 §2.4, ADR-0605). Each such blade is a three-particle chain
(two edges) through the points `p_0`, `p_m` and `p_segments` with `m = ceil(segments / 2)`, so its edges are the chains of §2 applied to those
points, with `s_a` and `s_b` the parameters of those points. The root is `Pinned`. Blades with `j >= MAX_HERO_BLADES` have no physics.

### 4.2 Flower heads

The stem is a beam chain (§2), `Pinned` at the origin. The head is a point mass at the top particle:
`m_head = density(Leaf) * V_head`, `V_head = 0.2 * (4/3) * pi * head_radius_m^3` (03 §3.3). The head particle has no bending of its own;
the head's inertia enters through the top particle's mass.

### 4.3 Vines

A vine is a particle chain of `N + 1` particles with edges of rest length `L_seg = length_m / N` (04 §2.1), circular section of radius
`radius_m` (`r_j = radius_m` for every particle), material `FoliageStem`. It is a `ParticleChain` body whose root is `Pinned` at the
resolved position `p_0` (04 §2.3). Its stretch compliances are `alpha_s = L_seg / (E_eff * pi * radius_m^2)` and its bending compliances
use `I = pi radius_m^4 / 4` and §2 as written.

## 5. Collision proxies

### 5.1 Trunk capsules

Input: the trunk chain (`is_trunk`), with `N` edges after any splitting of 02 §5.1. Output: `g = min(8, N)` capsules. Group `q`
(`q = 0 .. g - 1`) consists of the edges with index `e` in `[floor(q N / g), floor((q + 1) N / g))`. Because `N >= g`, each group has at
least one edge, so the number of groups is exactly `g` and every edge belongs to exactly one group. Capsule `q` runs from the node at the
first edge of its group to the node at its last edge, and its radius is the maximum radius of the nodes of the group. The capsule contains
every node of its group. The capsule type is PHY's `Collider` capsule.

When `N > g`, diagnostic `ColliderSimplified` is emitted once with the number of edges per capsule.

### 5.2 Rock convex proxy

Input: the displaced mesh vertices. Output: one `Collider` whose shape is `ColliderShape::ConvexHull { vertices }`
(physics/colliders.md §1, ADR-0617), with the vertices of 04 §3.4: at most `collider_vertices` vertices, at least 4 finite,
pairwise distinct and non-coplanar, else `err:grm.collider_hull_degenerate`. The hull is one shape. GRM never decomposes it into
primitives.

### 5.3 Bush trigger envelope

One `Collider` with `ColliderShape::Ellipsoid { radii }`, `radii = (spread_m / 2, height_m / 2, spread_m / 2)`, `local` placing its
centre at `(0, height_m / 2, 0)`, and `role = ColliderRole::Trigger` (no solid response; physics/colliders.md §9). It has no stem
colliders by default (03 §1.2).

### 5.4 Heightfield colliders

Terrain: one `Collider` with `ColliderShape::Heightfield { nx, nz, cell_m, heights }` built from the eroded `HeightGrid` (05 §1.7),
with `nx = nz = size`, `cell_m` the grid spacing and `heights` the grid heights, derived in the `Colliders` stage. Terrain is always
collidable; `TerrainFormationPlan` has no `physics_enabled` field, so §6.2 does not gate it. A heightfield is valid only on a
`Static` owner (physics/colliders.md §1).

Water basin: one `Collider` with `ColliderShape::Heightfield` of the floor and `role = ColliderRole::Trigger`, when
`physics_enabled` (05 §2.6).

### 5.5 Boxes and hulls of buildings and props

06 §5 lists them: `ColliderShape::Box` for buildings, Crate, Bench, Lantern and Signpost, and `ColliderShape::ConvexHull` with 16 vertices for
Barrel and Sack. The hull of a prism is the convex hull of its 16 vertices, one `ConvexHull` shape.

## 6. Materials and physics gating

### 6.1 Material values

PHY has no material library (`physics/forces-fields.md`): a body carries its `PhysicalMaterial` value. GRM therefore supplies the values for
each class below, and every body of that class carries a copy. The classes are a closed enumeration `GrmMaterial` (14-output-types.md), and
`RockPlan.material` is a `RockMaterial` value (04 §3.1). Only `density` and `youngs_modulus` differ between classes. The other fields are
the PHY default values of `PhysicalMaterial::DEFAULT` (`damping` 0.5 /s, static friction 0.6, dynamic friction 0.4, restitution 0.1,
thickness 0.002 m), so friction and damping behave the same for every grammar body.

| `GrmMaterial` | Regions that use it | `density` (kg/m^3) | `youngs_modulus` (Pa) |
|---|---|---|---|
| `Hardwood` | `BarkTrunk`, `BarkBranch`, `Wood`, `Trim` | 700 | 1.2e10 |
| `Root` | `RootWood` | 600 | 1.0e9 |
| `Leaf` | `Foliage` (blades, clusters, heads), `Blossom` | 500 | 1.0e8 |
| `FoliageStem` | `Foliage` (vine stem) | 600 | 5.0e8 |
| `Metal` | `Metal` | 7800 | 2.1e11 |
| `Fabric` | `Fabric` | 400 | 1.0e8 |
| `Masonry` | `Wall`, `Roof` (static; mass not used) | 2300 | 2.0e10 |
| `Soil` | `Soil` (collider friction only) | 1500 | 1.0e8 |
| `Sand` | `Sand` (collider friction only) | 1600 | 1.0e8 |
| `Granite` | `Rock` of terrain cells; `RockMaterial::Granite` | 2650 | 5.0e10 |
| `Basalt` | `RockMaterial::Basalt` | 3000 | 6.0e10 |
| `Limestone` | `RockMaterial::Limestone` | 2500 | 2.5e10 |

`Glass`, `Glow`, `Particle`, `Shoreline`, `WaterSurface` and `WaterBody` have no body; their material is not used. `RootSoft` has no physics
(§6.2), so it has no class. Water surfaces use PHY's water height-field value (§8), with `PhysicalMaterial::DEFAULT`.

### 6.2 physics_enabled

| Kind | Rule |
|---|---|
| Tree, Bush, Grass, Flower, Vine, Rock, Building, Prop, Water | `physics_enabled == false`: `physics = []`, `joints = []`, `colliders = []`, diagnostic `NoPhysicsRequested` once (03 §4) |
| Terrain | always collidable (§5.4); no physics bodies |
| Root system | no physics, no joints and no colliders, regardless of any flag (roots are static scenery; 04 §1.3) |
| Particle effect, Atmosphere | no physics or colliders; the effect is visual |

`wind` is emitted whenever the kind responds to wind (§7), even when physics is disabled: the wind parameter is a visual parameter, not a body.

## 7. Foliage wind response

### 7.1 Type

### type:FoliageWindResponse

- **Owner:** GRM

```rust
pub struct FoliageWindResponse {
    pub drag_coefficient: f64,        // Cd, the plan's wind_drag_coefficient (in [0.4, 1.5])
    pub drag_area_m2: f64,            // projected area for drag, §7.2
    pub natural_frequency_hz: f64,    // first bending mode of the reference beam, §7.3
    pub damping_ratio: f64,           // WIND_DAMPING_RATIO = 0.05 for every kind
    pub flex_scale: f64,              // the plan's flex_scale, echoed for the consumer
}
```

Constants: `WIND_DAMPING_RATIO = 0.05`, `LEAF_AREA_FACTOR = 0.5`, `BRANCH_AREA_FACTOR = 1.0`, `BETA_1 = 1.8751040687119611` (the first root of
the cantilever characteristic equation, Euler-Bernoulli).

This is a parameter vector: it describes how foliage responds to wind, and PHY or ANI evaluate it. ADR-0278 records why it is not a simulation.

### 7.2 Drag area

- Tree and bush: `drag_area_m2 = LEAF_AREA_FACTOR * sum_clusters(pi * size_i^2) + BRANCH_AREA_FACTOR * sum_edges(2 * rbar_s * L_s)`, summed over the
  foliage clusters (Point parts, `size_i` is each cluster's size) and over every beam edge of the kernel's chains, in creation order.
- Grass: `drag_area_m2 = sum_blades(w_mean_j * L_j)`, where `L_j` is the blade's arc length (sum of its edges) and `w_mean_j` its mean width.
- Flower: `drag_area_m2 = pi * head_radius_m^2`.
- Vine: `drag_area_m2 = 2 * radius_m * length_m` (04 §2.4).

The sums are computed in creation order (01 §5.2), so the value is a deterministic `f64`.

### 7.3 Natural frequency

The reference beam is cantilevered at its anchor and free at its tip. Its first bending frequency is

```
f_1 = ( BETA_1^2 / (2 pi L^2) ) * sqrt( E_eff * I / (rho * A) )
```

with `E_eff = youngs_modulus(material) * flex_scale`, `rho = density(material)`, and `A`, `I`, `L` of the reference beam:

| Kind | Reference beam | `A`, `I`, `L` |
|---|---|---|
| Tree | the trunk chain | `A`, `I` from the base edge's mean radius (§2), `L` = trunk length, the sum of its edge lengths |
| Bush | the longest stem chain, lowest index on a tie | as for the tree, with the stem's base edge |
| Grass | the nominal blade (`f_h = f_w = 1`, §4.1) | `A = w t`, `I = w t^3 / 12` with `w = blade_base_width_m`, `L = blade_height_m` |
| Flower | the stem | circular section of `stem_radius_m`, `L = stem_length_m` |
| Vine | the vine chain | circular section of `radius_m`, `L = length_m` |

Units: `E_eff I` in N m^2, `rho A` in kg/m, so `sqrt(E_eff I / (rho A))` is in m^2/s and `f_1` in hertz.

### 7.4 Field range

Every field is finite and positive, except `flex_scale`, which is in `(0, 1]`. A natural frequency that is zero or non-finite is a defect
(`err:grm.nonpositive_value`); the derivation of §7.3 cannot produce one for validated plans because `E_eff`, `I`, `rho`, `A`, `L` are all
positive.

## 8. Physics and collision per kind

| Kind | `physics` | `joints` | `colliders` | `wind` |
|---|---|---|---|---|
| Tree | one beam chain per BranchChain (§2, §3), trunk pinned | one junction per chain start that is a junction (§2.4) | trunk capsules (§5.1), at most 8 | yes (§7) |
| Bush | one beam chain per chain, stems pinned | junctions (§2.4) | one trigger ellipsoid (§5.3) | yes |
| Grass | one three-particle chain per hero blade (§4.1), root pinned | none | none | yes |
| Flower | stem beam chain (§4.2), pinned, plus head mass | none | none | yes |
| Root system | none | none | none | none |
| Vine | one particle chain (§4.3), root pinned at `p_0` | none | none | yes |
| Rock | one `PhysicsBody { motion: Static, kind: Anchored { pins: [] }, mass: FromDensity, material }` (04 §3.5) | none | one convex hull (§5.2) | none |
| Terrain | none | none | one heightfield (§5.4) | none |
| Water | one `FluidRegion { water, flow }` (physics/forces-fields.md §7a) with `water` a `DisplacementFieldSpec` of kind `FieldKind::Water` built from the surface grid and the level, and `flow = (0, 0)` (05 §2.6, ADR-0290) | none | trigger heightfield (§5.4) when enabled | none |
| Building | one static anchored body (06 §5) | none | box (06 §5) | none |
| Prop | per kind (06 §5) | none | per kind (06 §5) | none |
| Particle effect, Atmosphere | none | none | none | none |

## 9. Invariants

- Every `ConstraintKind` in `joints` and in a derived chain refers to particles of the same output (INV-GRM-551). A junction refers to
  the particles of two chains that both survive pruning.
- Every mass, compliance, radius and rest length in derived physics is finite and strictly positive, except junction rest lengths, which
  are zero by §2.4 (INV-GRM-554).
- The number of particles of a chain is `N + 1` where `N` is the number of edges of the source chain (§2).
- Pruning (09) removes a part's physics, joints and colliders together with the part (INV-GRM-555).

## 9a. Export status in v1

The engine export (EXP) encodes the PHY kinds of ADR-0772, which revises the collider rules of ADR-0770 and ADR-0771
(`export/rig-physics-scene.md` §9). This table gives the v1 export status of every physics value this document emits. A row marked
refused makes the export of its output fail with the named code and write no package. No value is dropped or approximated
(ADR-0770, "exact or refused"). The status is checked by REQ-GRM-568 (file `16-requirements-r3.md`).

| Emitted value | Section | PHY kind | v1 export |
|---|---|---|---|
| Static terrain heightfield collider | 5.4 | `ColliderShape::Heightfield`, `Static` owner, `Solid` | exported in `colliders` (ADR-0772 item 1) |
| Box colliders of buildings and props on rigid or static owners | 5.5 | `ColliderShape::Box`, `Solid` | exported in `colliders` |
| Sphere, Capsule and Box colliders on a rigid owner | 5.1, 5.5 | `Sphere`, `Capsule`, `Box`, `Solid` | exported in `colliders` |
| Rock and prop convex hulls (§5.2, §5.5) | 5.2, 5.5 | `ColliderShape::ConvexHull`, `Solid`, 4 to 32 vertices | exported as `ColliderDecl::ConvexHull` in `colliders` (ADR-0772 item 1) |
| Bush trigger envelope (§5.3) | 5.3 | `ColliderShape::Ellipsoid`, `Trigger` | exported as `ColliderDecl::Ellipsoid` in `triggers` (ADR-0772 items 1 and 2) |
| Water floor trigger heightfield (§5.4) | 5.4 | `ColliderShape::Heightfield`, `Trigger`, static owner | not exported from any grammar output: a water output with `physics_enabled = true` carries it together with the `FluidRegion` of the next row and is refused as a whole, and with `physics_enabled = false` it carries no physics value (§6.2). EXP encodes the trigger heightfield only for a physics set without a `FluidRegion` (ADR-0772 item 2), which no grammar output is |
| Water surface `FluidRegion` (05 §2.6) | 8 | `FluidRegion` | refused, `err:export.collider_unsupported` kind `fluid_region` and no package (rule 3b of EXP section 9; ADR-0774 item 2). A water output with `physics_enabled = false` has no `FluidRegion` and exports with no physics description |
| Beam chains, particle chains, hero-tier grass chains, flower stems and vines (§2, §3, §4) | 2, 3, 4 | `BodyKind::BeamChain`, `ParticleChain` | refused through their constraints, `err:export.constraint_unsupported` (kind below) |
| Junctions between chains (§2.4) | 2.4 | `Distance` with particle endpoints | refused, kind `particle_endpoint` |
| Constraints with `alpha > 0`, `Bending` and `Anchor` of a chain | 2.2, 2.5 | `Distance`, `Bending`, `Anchor` | refused, kinds `compliance`, `Bending`, `Anchor` |

Kind reported for a chain output. EXP names the kind of the first refused constraint in source order (rule 3 of EXP section 9). PHY
expands a chain body into its constraints in the order `Distance` per segment, `Bending` per interior particle triple, then `Anchor` if
`Pinned` (`physics/bodies.md` §3, the compile table). The first constraint of the first chain body of a flora output is therefore the stretch `Distance`
of its first segment, whose endpoints are particles, and the reported kind is `particle_endpoint`. This holds for a tree, bush,
grass, flower and vine output, whatever its chain count, because every chain has at least one edge (§2). The kinds `Bending`, `Anchor`
and `compliance` are reached only when the first constraint is not a particle-endpoint `Distance`, which no flora output produces.

Consequence for the worked sets. An output that holds a beam chain, a particle chain or a junction (tree, bush with stems, grass hero
blades, flower stem, vine) is not exportable in v1 with `physics_enabled = true`. An output that holds only rigid colliders (rock,
terrain, building, prop) exports with `physics_enabled = true`, with the encodings of the table. A water output with
`physics_enabled = true` holds a `FluidRegion` and is refused with `err:export.collider_unsupported`, kind `fluid_region`, and no package;
with `physics_enabled = false` it exports (its surface and shoreline parts only). The water floor trigger heightfield is therefore never exported from a grammar
output (AC-GRM-568.7). A bush trigger ellipsoid exports only from an output without chains; a bush output with stems carries chain rows and
is refused with the kind of the first refused constraint. The oak, bush, grass patch and flower of 10 are exportable only with `physics_enabled = false`.
Setting it to `false` removes all physics of the output (§6.2), so the rule is a choice of the caller and never a silent drop.

## 10. Errors

Physics derivation uses the codes of 01 §10: `err:grm.nonfinite_value` for a non-finite mass or compliance, `err:grm.nonpositive_value` for a
zero or negative density, volume or frequency, and `err:grm.collider_hull_degenerate` for a rock proxy. No new code is defined here.

## 11. References

- Euler-Bernoulli cantilever beam: first natural frequency `omega_1 = beta_1^2 sqrt(E I / (rho A L^4))` with `beta_1 = 1.8751040687119611`; standard result in
  Blevins, "Formulas for Natural Frequency and Mode Shape" (1979).
- Pipe model cross-section (02 §4) and the rectangular blade section (§4.1) are this specification's choices.
- Position-based dynamics for particle chains with distance and bending constraints: Müller, Heidelberger, Hennix, Ratcliff, "Position Based
  Dynamics", Journal of Visual Communication and Image Representation 18(2), 2007, DOI 10.1016/j.jvcir.2007.01.005. Only the constraint types
  are used; the solver is PHY's.
- ADR-0289 (physics emission), ADR-0291 (material values), ADR-0606 (water height field), ADR-0605 (hero tier).
