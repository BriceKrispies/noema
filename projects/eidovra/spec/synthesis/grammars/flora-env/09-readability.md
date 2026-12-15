# 09 — Pixel-scale readability

Readability is the rule set that decides, before any rendering, which parts of a grammar output are too small to read at the art
direction's pixel scale, and what happens to them (ADR-0279). It runs as the `Readability` stage, after `Materials` and before `Physics`
(01 §3), so a part removed here never receives physics, joints or colliders (08 §1).

Readability never changes geometry. It does not change a radius, a length, a position, or a part's key. It removes whole parts (and a
removed chain's whole subtree), records what it removed, reports thin parts it kept, and clamps colour bands. Every kind's geometry is
therefore exactly what its stage produced; only the set of emitted parts shrinks. A grammar that needs a thicker part changes its plan,
not its output.

## 1. Inputs

| Input | Source | Value |
|---|---|---|
| `pixels_per_metre` | ART art direction (`ArtDirection`, contracts §7.1) | `f64 > 0`, default `16.0` |
| `ppm_max` | the active projection (REN, `rendering/projection.md`, ADR-0410) | the largest projected pixels per metre over the three world axes at zoom 1, `ppm_max = pixels_per_metre * s_max`, where `s_max` is the largest axis scale of the projection (`s_max = 1` for a projection with unit scale on every axis) |
| Colour ramp lengths | ART `ColorRamp` per material (ART) | `ramp_len(region)`, integer `>= 1`; when ART supplies none, `1` |
| Part geometry | the stages before `Readability` | as produced |

ADR-0410 defines parametric projections whose axis scales differ (2:1 dimetric by default). A metre along different axes has different
projected lengths. The grammar uses `ppm_max`, the largest of them, for every decision of §3. A part is pruned only when it is sub-pixel
even at the largest of those scales, so a part visible along any axis is kept. This is the direction of error stated here: the rule
prunes less, never more, than the projected size on any axis allows. When no art direction is given, `pixels_per_metre` is `16.0`
(contracts §7.1 and 01 §1.3).

## 2. Visible extents

All extents are in pixels at zoom 1, with `ppm = ppm_max`: a world length `L` in metre has pixel length `L * ppm`.

| Part | Visible extent `X_px` (pixels) |
|---|---|
| Polyline chain (trunk, branch, stem, root, vine, flower stem) | diameter `2 * max_i(r_i) * ppm` |
| Polyline blade (grass) | arc length `L_blade * ppm` |
| `Point` cluster (`leaf.cluster`) and collar (`root.collar`) | diameter `2 * size * ppm` |
| `Particle` sample | diameter `2 * size * ppm` |
| Flower petal (`Ring3`) | petal length `L_petal * ppm`, with `L_petal = head_radius_m * 2 * petal_length_ratio` (03 §3.2) |
| Window or door (`Ring3`) | width of the quad `* ppm` |
| Mesh part (rock, roof, wall) | not pruned by this rule; treated as mandatory (§3) |

Rounding to the pixel grid. Every `X_px` is computed in `f64` and then rounded to the 1/256 pixel grid of ADR-0016 (round half to even,
contracts §10.7) before it is compared with `MIN_VISIBLE_PX` or `MIN_LEGIBLE_PX`. The two thresholds are exact on that grid
(`0.5 = 128/256`, `2.0 = 512/256`), so every decision of §3 is an exact integer comparison that the integer pipeline of REN reproduces. The
geometry itself stays `f64`; only the decision value is quantized.

`max_i` is over the chain's node radii after the base scale (02 §4). The extent of a chain is the largest of its radii, so a chain is
pruned only if even its thickest point is sub-pixel.

## 3. Rules

Constants (fixed; part of the spec):

```rust
pub const MIN_VISIBLE_PX: f64 = 0.5;   // below this, a part cannot be seen: pruned (R2)
pub const MIN_LEGIBLE_PX: f64 = 2.0;   // below this, a part is kept and reported (R3)
```

**R1 — mandatory parts are never pruned.** Mandatory parts are: every chain of depth 0 or 1 (02 §5.1; for bushes and roots, the
kernel-root chains), every trunk piece, the flower stem and the flower head centre, the vine stem, the rock body, the terrain
surface, the water surface, the water shoreline, every building wall, roof and door, every prop body and every prop box, the
atmosphere slab, and every root collar (`root.collar`).

**R2 — sub-pixel pruning.** A non-mandatory part with `X_px < MIN_VISIBLE_PX` is removed. Non-mandatory parts are: chains of depth 2 and
deeper, root chains of depth 2 and deeper (`root.lateral`), foliage clusters, blades, petals, windows, particle samples and atmosphere
particles.

- A removed chain removes its whole subtree: every descendant chain and every foliage cluster attached to a node of those chains. A
  cluster is attached to the skeleton node it was drawn for (02 §6); the Foliage stage records that node index internally, and it is not
  part of `GrmOutput`. This is correct because a descendant has depth greater than the removed chain and its radii are not larger than
  its ancestor's (02 §4, INV-GRM-513), so a descendant that is visible while its ancestor is not cannot occur.
- Each removed part is recorded in `GrmOutput.removed` (01 §6), one `RemovedPart` per removed chain, cluster, blade, petal, window or sample,
  with its key, its ordinal before pruning, the stage `Readability` and the reason `ThinPartDropped`. `GrmWarningCode::ThinPartDropped` is
  emitted once per removed subtree root, with the removed count in `message`.

**R3 — thin but kept.** A non-mandatory part with `MIN_VISIBLE_PX <= X_px < MIN_LEGIBLE_PX` is kept and counted in
`ReadabilityReport.thin_kept` (14-output-types.md). It gets the diagnostic `ThinPartKept` (01 §6; this name replaces the earlier
`ThinPartMerged`, which read as a merge that never happens). The renderer shows such a part at its own width; no geometry is changed.

**R4 — colour bands.** After R1 to R3, each surviving part's `colour_band` is clamped: `colour_band = min(ramp_len(region) - 1, colour_band)`. `ramp_len` is GRM's derivation from ART data, with no new ART query:
`ramp_len(region)` is the number of `steps` of the `ColorRamp` that `ArtDirection.family_ramps` maps to the `MaterialFamily`
of the material that 08 §6.1 assigns to `region` (`rendering/art-direction/model.md`). `family_ramps` holds one entry per
family, so the value is defined whenever the art direction is; the value `1` applies only when a plan has no art direction.
For a Heightfield part, every entry of `HeightGrid.bands` is clamped the same way, using the ramp of the cell's region. A band computed by a
kind document that is above the ramp length therefore becomes the last band of the ramp. Bands are never raised. The number of clamped
bands is recorded in `ReadabilityReport.clamped_bands`.

**R5 — budget.** The surviving part count must be at most `MAX_PARTS` (01 §8.1). The count is checked after pruning. Pruning only lowers
the count, so an output above the budget before pruning can become valid after it; a count above `MAX_PARTS` after pruning is
`err:grm.budget_exceeded` with `budget = "parts"`.

**R6 — structural defect guard.** If a kind's mandatory set would be empty after pruning, the stage returns `err:grm.readability_unsatisfiable`
with `{rule, part}`. This is an error, not a warning: ADR-0286 classes a structural failure as an error, and an empty mandatory set means the
output has no structure. For a validated plan the R1 rule below makes it impossible, so the code is a defect guard that is never returned
for validated plans (AC-GRM-558.1):

| Kind | R1 rule that prevents an empty mandatory set |
|---|---|
| Tree | the trunk piece (depth 0) is always mandatory, because its chain exists for every tree kernel (02 §4) |
| Bush | every stem root's chain is mandatory: the kernel-root chains are depth 1 (03 §1.2) |
| Root system | the collars are mandatory (`root.collar`), and every depth-1 chain is mandatory |
| Flower | the stem and the head centre are mandatory |
| Vine | the stem is mandatory |
| Rock, Terrain, Water, Building, Prop, Atmosphere | the body, surface, shoreline, walls and roof, prop bodies, slab are mandatory by construction |
| Grass | none is mandatory, so an output whose blades are all pruned is valid, not an error |

**Ordinals.** Pruning happens before `Assemble`, which assigns ordinals (01 §5.2) to the surviving parts only. A pruned sibling therefore
shifts the ordinals of later siblings with the same semantic key. This is the same situation as an added or removed sibling in 01 §5.2:
EDIT treats the shifted parts as conflicts, not as moved parts.

## 4. Consequences for physics, joints and colliders

Because Readability precedes Physics and Colliders (01 §3), derivation of physics (08 §2 to §4) only ever sees the surviving chains. A pruned
chain produces no beam chain, no anchor, no junction and no collider. No `PhysicsBody` and no joint refers to a removed part (INV-GRM-555).

Trunk capsules (08 §5.1) are built from the trunk chain, which is mandatory under R1 and therefore never pruned, so the collider always exists
for trees.

## 5. Per-kind summary

| Kind | Mandatory (R1) | Subject to R2 and R3 |
|---|---|---|
| Tree | trunk pieces, depth-1 chains | depth 2+ chains (twigs), clusters |
| Bush | stem chains (kernel roots), depth-1 chains | depth 2+ chains, clusters |
| Grass | none | blades (by length, §2) |
| Flower | stem, head centre | petals (by length) |
| Root system | collars, depth-1 chains (`root.main`) | depth 2+ chains (`root.lateral`); fine roots only by R2 |
| Vine | stem | leaf clusters |
| Rock | rock body | none |
| Terrain | terrain surface | none (heightfield cells are not parts) |
| Water | surface, shoreline | none |
| Building | walls, roof planes, door | windows |
| Prop | every body and box | none |
| Particle effect | none | samples (R2 by size) |
| Atmosphere | slab | particles (R2 by size) |

Terrain has no pruning: its grid is one mandatory part. Its colour bands are governed by 05 §1.6 and R4.

## 6. Reference values

At the default `ppm = 16.0` (the worked values assume `ppm_max = 16.0`, that is, a projection whose largest axis scale is 1):

- A chain whose largest node radius is `0.012 m` (the oak tip radius of 10 §1) would have `X_px = 2 * 0.012 * 16 = 0.384`, which rounds to
  `98/256` and is below `MIN_VISIBLE_PX`. No chain of the oak has that extent, because the first node of every chain is the root or a
  junction, and a junction with two or more children has an unscaled radius above `t` (02 §4), so a final radius above `t`. The leaf nodes
  have exactly `t` (02 §4) and are the last nodes of chains only. The pruning boundary of a depth-2 or deeper chain is the largest radius
  `0.5 / (2 * 16) = 0.015625 m` (`X_px = 0.5 = 128/256`, kept). The decision for an oak chain is the closed form of 10 §1, a function of
  the unscaled root radius `r_u0` that the kernel produces.
- A foliage cluster of size `0.12 m` (the oak default) has `X_px = 3.84`: kept.
- A grass blade of nominal height `0.25 m` has `X_px = 4.0`: kept.
- A flower head of radius `0.03 m` (`head_radius_m` default) has petal length `0.03 * 2 * 0.6 * 16 = 0.576` px: kept, and reported as thin
  (`< 2 px`).

These are the cases the worked sets of 10 rely on. They are checked by TEST-GRM-564.

## 7. Errors

| Code | Condition |
|---|---|
| see `err:grm.readability_unsatisfiable` | R6: a mandatory set becomes empty (defect guard) |

R5 raises the shared code `err:grm.budget_exceeded` (common.md §4) with `budget = "parts"` when the part count after
pruning is still above the budget.

## 8. Invariants

- Readability does not change any surviving part's geometry (INV-GRM-552): the output parts are bit-identical to the pre-readability parts,
  except for the colour band of R4.
- Every surviving non-root chain's parent chain survives (INV-GRM-553): pruning removes subtrees, never a middle node.
- `thin_kept` counts only non-mandatory parts with `0.5 <= X_px < 2`; `removed` holds only non-mandatory parts (INV-GRM-552, INV-GRM-553).
- No `PhysicsBody`, joint or collider refers to a removed part (INV-GRM-555).

## 9. Decision references

ADR-0279 (readability inside the output, before rendering); ADR-0286 (a structural failure is an error); ADR-0410 (projection scales, §1).
The `pixels_per_metre` source is contracts §7.1.
