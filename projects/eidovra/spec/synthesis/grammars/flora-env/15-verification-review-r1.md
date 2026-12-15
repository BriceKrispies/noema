# 15 — Verification of the review round 1 criteria

Owner: GRM. Each test below verifies the acceptance criteria of `14-requirements-review-r1.md`. Every criterion of that file
appears in exactly one `Verifies` line. The common rules of `13-verification.md` apply. Tests are numbered from `TEST-GRM-565`,
after the last identifier of `13-verification.md`.

### TEST-GRM-565 — Stream keys and output bounds

- **Verifies:** AC-GRM-506.3, AC-GRM-509.2
- **Method:** static-analysis, property

Checks every stream key constant against the `grm.<kind>.<stage>.<local>` form, and that every output point lies inside `bounds`
for 1000 random plans per kind.

### TEST-GRM-566 — Work, part and skeleton budgets at their limits

- **Verifies:** AC-GRM-510.3, AC-GRM-510.4, AC-GRM-510.5
- **Method:** unit

Evaluates plans at `MAX_WORK_UNITS` and one above, outputs of 4 096 and 4 097 parts after pruning, and skeletons of 50 000 and
50 001 nodes through the bound check.

### TEST-GRM-567 — Kernel, attractor, blade, grid, segment, particle and iteration budgets

- **Verifies:** AC-GRM-510.6, AC-GRM-510.7, AC-GRM-510.8, AC-GRM-510.9, AC-GRM-510.10, AC-GRM-510.11
- **Method:** unit

Each budget is tested at its limit and one above: `KERNEL_NODE_CEILING` passed to every kernel, 100 000 and 100 001 attractors,
1000 and 1001 blades with the 256 hero-tier bound, grids of size 513 and 1025, chains of 256 and 257 edges (the 257 case is split into pieces of 256 and 1 edge, 02 §5.1; the vine count clamps to 256), 4 096 and 4 097
particles, the 32-vertex hull proxy, and 2000 and 2001 iterations.

### TEST-GRM-568 — Family retry and Barrel and Sack depth

- **Verifies:** AC-GRM-514.3, AC-GRM-514.4
- **Method:** unit, property

Forces failures at draw indices 0 to 8 and checks the value at the first success, then the `err:grm.family_member_invalid` result
after nine failures. Checks `depth_m == width_m` for every Barrel and Sack family member.

### TEST-GRM-569 — Attractor placement bound and zero-length step

- **Verifies:** AC-GRM-516.3, AC-GRM-517.3
- **Method:** unit

A sampler that always rejects must fail with `attempts = 64`. A root child clamped to less than `1e-9 m` from its parent is not created, its attractors stay alive, and no output edge is shorter
than `1e-9 m`.

### TEST-GRM-570 — Node cap truncation and stalled growth

- **Verifies:** AC-GRM-519.2, AC-GRM-519.3
- **Method:** property, unit

A capped run has exactly `max_nodes` nodes, created in ascending child index. A stalled tree or bush run returns a valid output with one
`UnreachedAttractors` diagnostic and no error. A stalled root run returns the collars-only output of AC-GRM-533.2.

### TEST-GRM-571 — Rescale about the tip

- **Verifies:** AC-GRM-521.3
- **Method:** numerical

Checks the root radius, the tip radius and the rescale formula for `r_u0 > t`, and the constant radius for `r_u0 <= t`, within
`1e-12` relative.

### TEST-GRM-572 — Split pieces and trunk base ordinals

- **Verifies:** AC-GRM-522.2, AC-GRM-523.2
- **Method:** property, unit

For split chains, the pieces carry one key with ordinals `0 .. m - 1` and their edges partition the original edges. A split trunk
has `m` `trunk.base` parts and no other part with that key.

### TEST-GRM-573 — Bush with zero leaves

- **Verifies:** AC-GRM-526.3
- **Method:** unit

A `BushPlan` with `leaf_density = 0` validates, has no `leaf.cluster` part, and has a `wind` value.

### TEST-GRM-574 — Blade section and height band

- **Verifies:** AC-GRM-529.3, AC-GRM-529.4
- **Method:** numerical, property

Checks `A_s = w_s t` and `I_s = w_s t^3 / 12` per edge within `1e-12`, and that every blade height lies in the band of
`blade_height_variance`.

### TEST-GRM-575 — Flower tilt bound

- **Verifies:** AC-GRM-531.3
- **Method:** property

Checks that the head tilt does not exceed `head_tilt_rad` for every flower in the table ranges.

### TEST-GRM-576 — Vine pose and cluster indices

- **Verifies:** AC-GRM-534.3, AC-GRM-534.4
- **Method:** unit

The first vine node equals the resolved anchor exactly. A non-finite anchor returns `err:grm.nonfinite_value` with
`field = anchor_world_position`. Cluster `k` uses the stream indices `k`, `3k + a` and `k` of 04 §2.4.

### TEST-GRM-577 — Rock material, facet retries and mass basis

- **Verifies:** AC-GRM-535.3, AC-GRM-535.4, AC-GRM-536.3
- **Method:** unit, numerical

Checks that the rock material is one of the three rock values and matches the body's `GrmMaterial`. Facet draws use index
`3(i + r * facet_planes) + a`. The mass equals `density * V` of the convex proxy within `1e-12` relative.

### TEST-GRM-578 — Erosion work boundary

- **Verifies:** AC-GRM-540.4
- **Method:** unit

Checks the relation `(2^k + 1)^2 * erosion_iterations <= MAX_WORK_UNITS` at the table ranges, and that `(9, 190)` is rejected by
`err:grm.param_relation_violated`.

### TEST-GRM-579 — Basin grid validation

- **Verifies:** AC-GRM-542.3, AC-GRM-542.4
- **Method:** unit

Array lengths, the region vocabulary, the size rule `2^k + 1` for `4 <= k <= 9`, and finiteness each return their error code
with the stated `reason`.

### TEST-GRM-580 — Outline predicate and shoreline crossing

- **Verifies:** AC-GRM-543.2, AC-GRM-544.2
- **Method:** unit, numerical

A collinear overlapping edge pair is a self-intersection, and a U-shaped ring whose two arms are collinear and disjoint validates. An outline with `floor_m >= level_m` is rejected. The crossing point
equals `c_a + t (c_b - c_a)` with `t = f_a / (f_a - f_b)` in `f64`.

### TEST-GRM-581 — Water surface height

- **Verifies:** AC-GRM-545.3
- **Method:** unit

Every wet cell of the surface part has height exactly `level_m`.

### TEST-GRM-582 — Concave roof triangulation

- **Verifies:** AC-GRM-546.2
- **Method:** property

The ear-clipped triangles of a concave footprint are `n - 2` in number, cover the footprint area within `1e-9 m^2`, and lie inside
the footprint.

### TEST-GRM-583 — Roof slope, ridge height and coverage

- **Verifies:** AC-GRM-547.3, AC-GRM-547.4, AC-GRM-547.5
- **Method:** numerical

Each pitched plane has slope `tan(roof_pitch_rad)` within `1e-12`. The ridge height equals `(D / 2) tan(roof_pitch_rad)`. The
projected Flat roof covers the footprint with area equal to the footprint area within `1e-9 m^2`.

### TEST-GRM-584 — Prop layouts inside their boxes

- **Verifies:** AC-GRM-549.3
- **Method:** property

For every prop kind and every table member, each layout box lies inside `[-w/2, w/2] x [0, h] x [-d/2, d/2]` within `1e-12 m`
(rails within the width).

### TEST-GRM-585 — Emitter birth and launch laws

- **Verifies:** AC-GRM-550.3, AC-GRM-550.4
- **Method:** property

Point births are at the origin, Disc births satisfy `p0_x^2 + p0_z^2 <= radius_m^2`, Box births satisfy the half-extent bounds.
Launch velocities have speed `speed_mps` within `1e-12` and angle from the plan direction `d` at most `spread_rad`.

### TEST-GRM-586 — Particle displacement bound, atmosphere kinds and wrap box

- **Verifies:** AC-GRM-551.2, AC-GRM-552.3, AC-GRM-552.4
- **Method:** property, unit

Displacement of every sample is at most `speed_mps * lifetime_s + 0.5 |g| lifetime_s^2`, which is at most 40 m. `AtmosphereKind`
has no `Mist` variant. Every wrapped position for `|t| <= 86400 s` lies in its closed box.

### TEST-GRM-587 — Junctions, hero tier and material constants

- **Verifies:** AC-GRM-553.3, AC-GRM-553.4, AC-GRM-553.5
- **Method:** unit

Junctions are rest-zero `Distance` constraints listed in `joints`. Blades with `j < 256` carry three-particle chains through
`p_0`, `p_m`, `p_segments`, and the rest carry none. Each material row and the `PhysicalMaterial::DEFAULT` fields match 08 §6.1.

### TEST-GRM-593 — Emitted semantic keys follow the DATA grammar

- **Verifies:** AC-GRM-506.4
- **Method:** property

Every key of `keys[i].key` in the fixtures of every kind and in 1000 random plans per kind is 1 to 64 bytes, starts with `[a-z0-9]`
and uses only `[a-z0-9._-]`, as the SYN grammar of `synthesis/semantics/seeds-and-keys.md` §2.1 and 01 §5.1 require.

### TEST-GRM-594 — Vine rest pose

- **Verifies:** AC-GRM-534.5
- **Method:** unit

Replays the draws of `S(skeleton, wander)` for fixture vines and checks each segment length `L_seg` within `1e-12 m` and each direction
against the formula of 04 §2.2, bit for bit, including the momentum step.

### TEST-GRM-588 — Trunk capsule groups

- **Verifies:** AC-GRM-554.3
- **Method:** unit

For trunks of `N` edges, the capsule groups `[floor(qN/g), floor((q+1)N/g))` with `g = min(8, N)` partition the edges exactly.

### TEST-GRM-589 — Wind constants

- **Verifies:** AC-GRM-555.3
- **Method:** unit

`damping_ratio` is `0.05`, and the area factors are `0.5` (leaf) and `1.0` (branch) for every kind.

### TEST-GRM-590 — Physics gating

- **Verifies:** AC-GRM-556.2
- **Method:** unit

With `physics_enabled = false`, the gated kinds have empty `physics`, `joints` and `colliders` and one `NoPhysicsRequested`.

### TEST-GRM-591 — Heightfield band clamp and ppm_max

- **Verifies:** AC-GRM-560.2, AC-GRM-564.2
- **Method:** unit

Every `HeightGrid.bands` entry is at most `ramp_len(region) - 1`, and the clamp count equals `clamped_bands`. The readability
decision uses `ppm = pixels_per_metre * max(s_x, s_y, s_z)`.

### TEST-GRM-592 — Golden counts and digest of the worked sets

- **Verifies:** AC-GRM-561.2
- **Method:** replay

A conforming run of each worked set in 10 §1 to §3 reproduces the recorded counts, first-mode frequency and BLAKE3 digest of the
TEST-GRM-561 fixture.
