# 12 — Requirements: kinds, physics, readability and worked sets

Owner: GRM. Identifier range of this file: `REQ-GRM-526` to `REQ-GRM-564`, with the invariants `INV-GRM-520`,
`INV-GRM-530` to `INV-GRM-532`, `INV-GRM-541`, `INV-GRM-550` to `INV-GRM-555`. Common requirements are in
`11-requirements-core.md`; tests in `13-verification.md`. Review round 1 criteria are in `14-requirements-review-r1.md`.

## Bushes, grass and flowers (03)

### REQ-GRM-526 — Bush envelope, stems and attractors

- **Statement:** Stem roots lie on the ground disc of 03 §1.3, and attractors lie in the upper envelope of 03 §1.2.1.
- **Priority:** must

#### AC-GRM-526.1 — Stem roots on the disc

- **Criterion:** For 1000 random bush plans, every stem root `(x, 0, z)` satisfies `x^2 + z^2 <= (spread_m / 4)^2`
  (computed with the listed `f64` operations), and the stems are stored in draw order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, bush_plan,
        holds(array.all(grm.stem_roots(B), R => x(R) * x(R) + z(R) * z(R) =< (spread_m(B) / 4.0) * (spread_m(B) / 4.0))
              and grm.stem_roots(B) == grm.stem_placements(B))).
evidence := sampled(gen.BushPlan, 1000).
```

#### AC-GRM-526.2 — Attractors above 0.2 h

- **Criterion:** Every bush attractor has `y >= 0.2 * height_m` and lies in the ellipsoid of 03 §1.2.1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, bush_plan,
        holds(array.all(grm.sampled_attractors(B), A => y(position(A)) >= 0.2 * height_m(B)
              and (x(position(A)) * x(position(A)) + z(position(A)) * z(position(A))) / ((spread_m(B) / 2.0) * (spread_m(B) / 2.0))
                  + ((y(position(A)) - height_m(B) / 2.0) * (y(position(A)) - height_m(B) / 2.0)) / ((height_m(B) / 2.0) * (height_m(B) / 2.0)) =< 1.0))).
evidence := universal.
```

### REQ-GRM-527 — Bush output and trigger envelope

- **Statement:** A bush's collider is one trigger ellipsoid, and its stem chains are anchored at the ground.
- **Priority:** must

#### AC-GRM-527.1 — Trigger ellipsoid and anchors

- **Criterion:** A bush output has exactly one collider, of kind ellipsoid with trigger flag set, centre `(0, height_m / 2, 0)`
  and semi-axes `(spread_m / 2, height_m / 2, spread_m / 2)` exactly; every stem chain's first particle is anchored at
  its root with `y == 0` exactly.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, bush_plan,
        holds(array.len(colliders(grm.output(B))) == 1
              and shape(array.get(colliders(grm.output(B)), 0)) == Ellipsoid(v3.make(spread_m(B) / 2.0, height_m(B) / 2.0, spread_m(B) / 2.0))
              and role(array.get(colliders(grm.output(B)), 0)) == Trigger()
              and translation(local(array.get(colliders(grm.output(B)), 0))) == v3.make(0.0, height_m(B) / 2.0, 0.0)
              and array.all(grm.stem_roots(B), R => y(R) == 0.0
                  and array.any(grm.chain_bodies(grm.output(B)),
                        PB => array.get(grm.chain_points(PB), 0) == R and root(grm.chain_spec(PB)) == Pinned())))).
evidence := universal.
```

### REQ-GRM-528 — Icosphere topology

- **Statement:** Subdivision of the icosahedron of 04 §3.2 produces `10 * 4^k + 2` vertices and `20 * 4^k` faces, shares
  midpoints, and starts from the fixture list of 12 vertices and 20 faces. The subdivision level `k` is an integer in `0 .. 4`
  (`k = 4` gives 2 562 vertices and 5 120 faces, the rock maximum of 04 §3.2).
- **Priority:** must

#### AC-GRM-528.1 — Counts for each level

- **Criterion:** For `k = 0 .. 4`, the mesh has exactly `10 * 4^k + 2` vertices and `20 * 4^k` faces, and
  `V - E + F = 2` with `E = 3F / 2`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, u32, holds(0 =< K and K =< 4)
        => holds(array.len(positions(grm.icosphere(K))) == 10 * (1 << (2 * K)) + 2
                 and array.len(triangles(grm.icosphere(K))) == 20 * (1 << (2 * K))
                 and array.len(positions(grm.icosphere(K))) - grm.mesh_edge_count(grm.icosphere(K)) + array.len(triangles(grm.icosphere(K))) == 2
                 and 2 * grm.mesh_edge_count(grm.icosphere(K)) == 3 * array.len(triangles(grm.icosphere(K))))).
evidence := exhaustive.
```

#### AC-GRM-528.2 — Fixture list

- **Criterion:** The level-0 vertex list equals the fixture `(0, ±1, ±phi)` cyclic permutations normalised to the unit
  sphere, and the 20 faces equal the fixture index list, element by element.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-GRM-528.2 compares the level-0 vertex and face lists with 'the fixture' of 04 §3.2, and no vertex order and no 20-triple index list is written in the spec text, so there is nothing to state the equality against. Reading A: the fixture is the table of 04 §3.2 once it is written out (the block is then `grm.icosphere(0) == Mesh3(positions, triangles)` with the listed values). Reading B: the fixture is a file of the test harness (the criterion is then a `test` block of kind golden). Which one is it?

### REQ-GRM-529 — Grass blade draws and shape

- **Statement:** Each blade draws from fixed index blocks of the stage streams (03 §2.2), and its centreline and
  width follow 03 §2.3.
- **Priority:** must

#### AC-GRM-529.1 — Fixed index blocks

- **Criterion:** Blade `j` reads only stream indices `8j .. 8j + 7` of `S(skeleton, blade)`; a test records every draw index and
  finds no other index.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grass_plan, holds(array.all(grm.blade_draws(P), D => 8 * blade(D) =< index(D) and index(D) =< 8 * blade(D) + 7))).
evidence := universal.
```

#### AC-GRM-529.2 — Tip radius

- **Criterion:** For each blade, the last radius equals `0.15 * r_0` within a relative tolerance of `1e-12`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, grass_plan, holds(array.all(grm.parts_with_key(grm.output(P), "blade"), Pt =>
        f64.abs(array.get(radii(geometry(Pt)), array.len(radii(geometry(Pt))) - 1) - 0.15 * array.get(radii(geometry(Pt)), 0))
          =< 1.0e-12 * f64.abs(0.15 * array.get(radii(geometry(Pt)), 0))))).
evidence := universal.
```

### REQ-GRM-530 — Blade radii are positive

- **Statement:** Every radius of every blade is strictly positive (INV-GRM-530).
- **Priority:** must

#### AC-GRM-530.1 — Positive radii over the range

- **Criterion:** Over 1000 random grass plans at the bounds of the table, every blade radius is `> 0`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grass_plan, holds(array.all(grm.parts_with_key(grm.output(P), "blade"), Pt =>
        array.all(radii(geometry(Pt)), R => R > 0.0)))).
evidence := sampled(gen.GrassPlanAtBounds, 1000).
```

### REQ-GRM-531 — Flower geometry

- **Statement:** A flower has a stem polyline, one `Ring3` petal per petal index, and a centre point, built by the formulas of
  03 §3.2.
- **Priority:** must

#### AC-GRM-531.1 — Petal outline matches the formula

- **Criterion:** Each petal vertex equals `C + v r_k + u t_k + (cup * head_radius_m * (v / L)^2) n` with the basis and `L`
  of 03 §3.2, within `1e-9 m` per coordinate.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(F, flower_plan, holds(array.all(grm.indices(petal_count(F)), K =>
        array.all(grm.indices(array.len(grm.petal_points(grm.output(F), K))), I =>
          f64.abs(x(array.get(grm.petal_points(grm.output(F), K), I)) - x(grm.petal_outline_point(F, K, I))) =< 1.0e-9
          and f64.abs(y(array.get(grm.petal_points(grm.output(F), K), I)) - y(grm.petal_outline_point(F, K, I))) =< 1.0e-9
          and f64.abs(z(array.get(grm.petal_points(grm.output(F), K), I)) - z(grm.petal_outline_point(F, K, I))) =< 1.0e-9)))).
evidence := universal.
```

#### AC-GRM-531.2 — Petal count and ordinals

- **Criterion:** A flower output has exactly `petal_count` parts with key `flower.petal`, ordinals `0 .. petal_count - 1`
  in order, and one part with key `flower.centre`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, flower_plan,
        holds(array.len(grm.parts_with_key(grm.output(F), "flower.petal")) == petal_count(F)
              and array.len(grm.parts_with_key(grm.output(F), "flower.centre")) == 1
              and array.map(grm.parts_with_key(grm.output(F), "flower.petal"), Pt => ordinal(Pt)) == grm.indices(petal_count(F)))).
evidence := universal.
```

## Roots, vines and rocks (04)

### REQ-GRM-532 — Root kernel respects the ground ceiling and the lower envelope

- **Statement:** Root nodes never rise above `ceiling_y = 0`, and root attractors lie in the lower half-ellipsoid of 04 §1.3.
- **Priority:** must

#### AC-GRM-532.1 — Ceiling

- **Criterion:** Every root node has `y <= 0` exactly (INV-GRM-520).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, root_plan, holds(array.all(grm.kernel_nodes(P), N => y(position(N)) =< 0.0))).
evidence := universal.
```

#### AC-GRM-532.2 — Lower envelope

- **Criterion:** Every root attractor has `y <= 0`, and every draw with `y > 0` is counted as an attempt.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, root_plan, holds(array.all(grm.sampled_attractors(P), A => y(position(A)) =< 0.0)))
    & all(P, root_plan, holds(array.all(grm.attractor_draws(P), D => y(D) > 0.0))
        => holds(grm.generate(P) == Err(AttractorPlacementFailed(64, attractor_count(P))))).
evidence := [universal, universal].
```

### REQ-GRM-533 — Root output is static

- **Statement:** A root system emits chains only: no physics, no colliders and no wind response.
- **Priority:** must

#### AC-GRM-533.1 — Empty physics and wind

- **Criterion:** For every root output, `physics`, `colliders` and `joints` are empty and `wind` is `None`; chain keys are
  `root.main` for depth-1 chains and `root.lateral` for deeper chains. Every root collar is a `Point` part with key
  `root.collar`, one per kernel root, ordinal by creation order.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, root_plan, holds(physics(grm.output(P)) == [] and colliders(grm.output(P)) == [] and joints(grm.output(P)) == []
        and grm.has_wind_response(grm.output(P)) == false
        and array.len(grm.parts_with_key(grm.output(P), "root.main")) == array.count(grm.branch_chains(P), Ch => depth(Ch) == 1)
        and array.len(grm.parts_with_key(grm.output(P), "root.lateral")) == array.count(grm.branch_chains(P), Ch => depth(Ch) >= 2)
        and array.map(grm.parts_with_key(grm.output(P), "root.collar"), Pt => ordinal(Pt)) == grm.indices(array.len(grm.kernel_roots(P)))
        and array.all(grm.parts_with_key(grm.output(P), "root.collar"), Pt => geometry(Pt) == Point(position(geometry(Pt)))))).
evidence := universal.
```

#### AC-GRM-533.2 — Stalled root system is a valid collars-only output

- **Criterion:** A root plan whose attractors are all out of reach (fixture: `attractor_count = 50`, `influence_distance_m = 0.05`,
  `depth_m = 3.0`, `kill_distance_m = 0.04`, `segment_length_m = 0.04`, every other field at its table default) returns a valid output with no error: `parts` holds one `root.collar` Point per
  kernel root and no chain part, `physics`, `joints` and `colliders` are empty, `wind` is `None`, and `diagnostics` holds one
  `UnreachedAttractors` (04 §1.4, §4).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.is_ok(grm.generate(grm.stalled_root_plan()))
        and array.len(grm.parts_with_key(grm.output(grm.stalled_root_plan()), "root.collar")) == array.len(grm.kernel_roots(grm.stalled_root_plan()))
        and array.len(parts(grm.output(grm.stalled_root_plan()))) == array.len(grm.kernel_roots(grm.stalled_root_plan()))
        and physics(grm.output(grm.stalled_root_plan())) == [] and joints(grm.output(grm.stalled_root_plan())) == []
        and colliders(grm.output(grm.stalled_root_plan())) == []
        and grm.has_wind_response(grm.output(grm.stalled_root_plan())) == false
        and array.len(diagnostics(grm.output(grm.stalled_root_plan()))) == 1
        and array.count(diagnostics(grm.output(grm.stalled_root_plan())), D => code(D) == Warning(UnreachedAttractors())) == 1).
evidence := concrete.
```

### REQ-GRM-534 — Vine segments, rest length and anchor

- **Statement:** A vine has `N = clamp(ceil(length_m / segment_length_m), 2, MAX_CHAIN_SEGMENTS)` segments of equal length,
  its rest pose follows 04 §2.2, and a non-finite resolved anchor position is an error. Matching an anchor to a target part is ENV's
  requirement (04 §2.3), not this one.
- **Priority:** must

#### AC-GRM-534.1 — Segment count and length

- **Criterion:** `N` equals the clamp formula exactly, and the chain's length equals `length_m` within `1e-9 m`.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, vine_run, holds(v3.finite(anchor_world_position(C)))
        => holds(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(C), "vine.stem"), 0)))) - 1
                   == int.clamp(f64.ceil_to_u64(length_m(plan(C)) / segment_length_m(plan(C))), 2, limit.grm_max_chain_segments)
                 and f64.abs(grm.polyline_length(points(geometry(array.get(grm.parts_with_key(grm.vine_output(C), "vine.stem"), 0)))) - length_m(plan(C))) =< 1.0e-9)).
evidence := universal.
```

#### AC-GRM-534.2 — Non-finite resolved anchor

- **Criterion:** A vine plan whose resolved anchor position has a non-finite component returns `err:grm.nonfinite_value` with
  `field = anchor_world_position` and runs no later stage (04 §2.3). The unmatched-anchor case belongs to ENV's `resolve_anchor`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, vine_run, holds(v3.finite(anchor_world_position(C)) == false)
        => holds(grm.generate_vine(plan(C), anchor_world_position(C)) == Err(NonfiniteValue("anchor_world_position"))
                 and grm.vine_stage_trace(plan(C), anchor_world_position(C)) == [])).
evidence := universal.
```

#### AC-GRM-534.6 — Anchor frame, attachment rule and unmatched anchor

- **Criterion:** The same inputs as AC-ENV-106.1 (10 000 generated anchors and targets, with polyline, point and other part kinds):
  the world anchor equals `target_transform.apply(attachment + offset)` evaluated in `f64`, where `attachment` is `points[0]` for a
  `Polyline` (none if empty), `position` for a `Point`, and none for the other kinds; `anchor_in_vine_space` returns the inverse vine
  transform applied to the world anchor; and an anchor with no matching key and ordinal, or with no attachment point, yields
  `err:grm.anchor_unresolved` with `{anchor_key}` and no vine, in 100% of cases. The grammar receives `p_0` and runs its non-finite check on it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, anchor_target_case,
        holds(grm.resolve_anchor(C) == ( grm.has_attachment(grm.matching_part(anchor(C), target(C)))
              -> Ok(transform.apply(target_transform(C), v3.add(grm.attachment(grm.matching_part(anchor(C), target(C))), offset(anchor(C)))))
              ; Err(AnchorUnresolved(key(anchor(C)))) )
          and ( grm.has_attachment(grm.matching_part(anchor(C), target(C)))
              -> grm.anchor_in_vine_space(C) == transform.apply(transform.inverse(vine_transform(C)),
                    transform.apply(target_transform(C), v3.add(grm.attachment(grm.matching_part(anchor(C), target(C))), offset(anchor(C)))))
              ; true ))).
evidence := sampled(gen.AnchorTargetCase, 10000).
```

### REQ-GRM-535 — Rock displacement, facets and elongation

- **Statement:** A rock's vertices are displaced, faceted, flattened and elongated in the order of 04 §3.3, and facets never
  change the vertex or face count.
- **Priority:** must

#### AC-GRM-535.1 — Order of operations

- **Criterion:** For a fixture plan, the output vertices equal the step-by-step result of 04 §3.3 (steps 1 to 6) in
  `f64`, bit for bit.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-GRM-535.1 compares the output vertices with 'a fixture plan' and 'the step-by-step result of 04 §3.3', but the fixture plan is not given in the spec, and the step-by-step result is a second implementation of 04 §3.3 steps 1 to 6 that the block would have to re-state in full. Reading A: the fixture is a plan whose field values and golden vertices the spec supplies (a `test` block, kind golden, once it does). Reading B: the check is the sphere-limit and count identities of AC-GRM-535.2 and INV-GRM-532 and this criterion adds nothing. Which one?

#### AC-GRM-535.2 — Sphere limit

- **Criterion:** With `displacement_amplitude = 0`, `facet_planes = 0`, `flatten_base = 1.0` and `elongation_x = 1.0`, every
  vertex has distance `radius_m` from the origin within a relative tolerance of `1e-12`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, rock_plan, holds(displacement_amplitude(P) == 0.0 and facet_planes(P) == 0 and flatten_base(P) == 1.0 and elongation_x(P) == 1.0)
        => holds(array.all(positions(grm.rock_mesh(P)), V => f64.abs(v3.distance(V, v3.zero) - radius_m(P)) =< 1.0e-12 * radius_m(P)))).
evidence := universal.
```

### REQ-GRM-536 — Convex proxy is a contained, bounded hull

- **Statement:** The rock collider is the hull of at most `collider_vertices` vertices chosen from the displaced hull's vertices
  (04 §3.4).
- **Priority:** must

#### AC-GRM-536.1 — Subset and bound

- **Criterion:** Every proxy vertex is a vertex of the displaced hull, and the proxy has at most `collider_vertices` vertices
  (INV-GRM-531).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rock_plan, holds(array.all(grm.proxy_vertices(P), V => array.any(grm.hull_vertices(positions(grm.rock_mesh(P))), H => H == V))
        and array.len(grm.proxy_vertices(P)) =< collider_vertices(P))).
evidence := universal.
```

#### AC-GRM-536.2 — Degenerate input

- **Criterion:** A mesh with fewer than four non-coplanar points returns `err:grm.collider_hull_degenerate`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, mesh3, holds(array.all(positions(M), A => array.all(positions(M), B => array.all(positions(M), C => array.all(positions(M), D =>
        v3.dot(v3.sub(D, A), v3.cross(v3.sub(B, A), v3.sub(C, A))) == 0.0)))))
        => holds(grm.convex_hull(positions(M)) == Err(ColliderHullDegenerate(array.len(positions(M)))))).
evidence := universal.
```

## Noise primitive (01 §4.3)

### REQ-GRM-537 — Value noise is reproducible and bounded

- **Statement:** The lattice hash, the interpolation and the fractal sum of 01 §4.3 are reproducible bit for bit, and the
  fractal output lies in `[-1, 1]`.
- **Priority:** must

#### AC-GRM-537.1 — Golden lattice values

- **Criterion:** For seeds `0`, `1`, `0x9E3779B97F4A7C15` and lattice points in `[-4, 4]^3`, the lattice values equal the
  golden fixture bit for bit.
- **Verification:** unit
- **Class:** exact

- **Formal:** ? AC-GRM-537.1 compares lattice values with 'the golden fixture' for seeds 0, 1 and 0x9E3779B97F4A7C15 on the 729 lattice points of [-4, 4]^3, and the golden values are not written in the spec (01a defines the hash, not its outputs for these seeds). Reading A: the 3 x 729 = 2187 golden values are recorded by the reference run and live in a harness fixture (a `test` block of kind golden). Reading B: the check is the hash definition of 01a §2 re-stated, which would compare the code with a copy of itself. Which one?

#### AC-GRM-537.2 — Range

- **Criterion:** Over 100000 random points and 1000 random seeds, the fractal output lies in `[-1, 1]`, with `N` from 1 to 8.
- **Verification:** property
- **Class:** exact
```formal
statement := all(C, noise_case, holds(1 =< octaves(C) and octaves(C) =< 8)
        => holds(-1.0 =< grm.fractal_noise(C) and grm.fractal_noise(C) =< 1.0)).
evidence := sampled(gen.NoiseCase, 100000).
```## Terrain formations (05)

### REQ-GRM-538 — Grid size and cell budget

- **Statement:** A terrain grid has `2^k + 1` samples per side with `4 <= k <= 9`, and `n * n <= MAX_HEIGHTFIELD_CELLS`.
- **Priority:** must

#### AC-GRM-538.1 — Accepted and rejected sizes

- **Criterion:** `k` in `4 .. 9` gives `n = 2^k + 1` and `n * n <= 1048576`; `k = 10` returns `err:grm.heightfield_size_invalid`
  with `{size: 1025}`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, u32, holds(4 =< K and K =< 9)
        => holds(grm.grid_size(K) == (1 << K) + 1 and ((1 << K) + 1) * ((1 << K) + 1) =< limit.grm_max_heightfield_cells))
    & all(P, water_body_plan, holds(source(P) == Basin(grm.basin_grid(P)) and size(grm.basin_grid(P)) == 1025)
        => holds(grm.validate(P) == Err(HeightfieldSizeInvalid(1025)))).
evidence := [exhaustive, universal].
```

### REQ-GRM-539 — Shape functions

- **Statement:** The five formation shapes of 05 §1.3 evaluate to the stated `s(x, z)` on the grid.
- **Priority:** must

#### AC-GRM-539.1 — Golden shapes

- **Criterion:** For each formation at the default parameters on a `129 x 129` grid, the height grid equals the golden fixture
  bit for bit.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [formation(Hill(2.0)), formation(Mesa(0.6, 4)), formation(Cliff(0.25)), formation(Dune(0.0, 40.0)), formation(Bank(0.0)), grid_exponent(7)].
golden := height_grid_golden_per_formation.
tolerance := exact.
expect := [heights(grm.output_grid(plan)) == heights(golden)].
```

#### AC-GRM-539.2 — Hill and mesa vanish outside the disc

- **Criterion:** For `Hill` and `Mesa`, every sample with `r >= 1` has shape `0` exactly.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, shape_sample, holds(( formation(plan(S)) == Hill(falloff_power(formation(plan(S)))) or formation(plan(S)) == Mesa(plateau_fraction(formation(plan(S))), terrace_levels(formation(plan(S)))) ) and x(S) * x(S) + z(S) * z(S) >= 1.0)
        => holds(grm.formation_shape(plan(S), x(S), z(S)) == 0.0)).
evidence := universal.
```

### REQ-GRM-540 — Thermal erosion conserves height and never digs below neighbours

- **Statement:** Each erosion pass moves material only from a cell to its steepest lower neighbour, conserves total height, and
  leaves no cell below its lowest neighbour (05 §1.4).
- **Priority:** must

#### AC-GRM-540.1 — Conservation

- **Criterion:** After every pass, the sum of heights equals the sum before the pass within a relative tolerance of `1e-9`.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, erosion_case, holds(f64.abs(solver.sum_chain(heights(grm.erode_pass(C))) - solver.sum_chain(heights(grid(C))))
        =< 1.0e-9 * f64.abs(solver.sum_chain(heights(grid(C)))))).
evidence := universal.
```

#### AC-GRM-540.2 — No cell below its lowest neighbour

- **Criterion:** After each pass, every cell's height is at least the minimum of its in-grid neighbours' heights taken
  before that pass, minus `1e-12` absolute (the rounding allowance of the subtraction in 05 §1.4).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, erosion_case, holds(array.all(grm.indices(array.len(heights(grid(C)))), I =>
        array.get(heights(grm.erode_pass(C)), I) >= grm.min_neighbour_height(grid(C), I) - 1.0e-12))).
evidence := universal.
```

#### AC-GRM-540.3 — Talus above the steepest slope

- **Criterion:** With `talus_slope` greater than the steepest slope of the input grid, erosion returns the input grid unchanged,
  bit for bit.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, erosion_case, holds(talus_slope(C) > grm.steepest_slope(grid(C))) => holds(grm.erode(C) == grid(C))).
evidence := universal.
```

### REQ-GRM-541 — Terrain regions and strata bands

- **Statement:** Regions follow the order of 05 §1.6, and strata bands follow its formula.
- **Priority:** must

#### AC-GRM-541.1 — Region order

- **Criterion:** A cell with `g > talus_slope` is `Rock`; otherwise a `Dune` cell is `Sand` and every other cell is `Soil`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, terrain_formation_plan, holds(array.all(grm.indices(array.len(regions(grm.output_grid(P)))), I =>
        array.get(regions(grm.output_grid(P)), I) == ( grm.cell_slope(grm.output_grid(P), I) > talus_slope(P) -> Rock()
          ; ( formation(P) == Dune(ridge_angle_rad(formation(P)), ridge_wavelength_m(formation(P))) -> Sand() ; Soil() ) )))).
evidence := universal.
```

#### AC-GRM-541.2 — Band formula

- **Criterion:** Each band equals `min(L - 1, floor((H - H_min) / (H_max - H_min + 1e-12) * L))` exactly, and is `0` everywhere
  when `L = 0`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, terrain_formation_plan, holds(array.all(grm.indices(array.len(bands(grm.output_grid(P)))), I =>
        array.get(bands(grm.output_grid(P)), I) == ( strata_layers(P) == 0 -> 0
          ; int.clamp(f64.floor_to_u64((array.get(heights(grm.output_grid(P)), I) - grm.min_height(grm.output_grid(P)))
              / (grm.max_height(grm.output_grid(P)) - grm.min_height(grm.output_grid(P)) + 1.0e-12) * f64.of_int(strata_layers(P))), 0, strata_layers(P) - 1) )))).
evidence := universal.
```

## Water bodies (05)

### REQ-GRM-542 — Basin carving keeps the lowest connected component

- **Statement:** Wet cells are the cells with `H < level_m` in the 4-connected component containing the lowest cell, and a level
  outside the basin range is an error (05 §2.2).
- **Priority:** must

#### AC-GRM-542.1 — Component selection

- **Criterion:** For a fixture with two basins, only the lowest one's cells are wet, and a disconnected puddle of lower height
  but no connection to the lowest cell is dry.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, water_body_plan, holds(source(P) == Basin(grm.basin_grid(P)) and grm.is_ok(grm.generate(P)))
        => holds(array.all(grm.indices(size(grm.basin_grid(P)) * size(grm.basin_grid(P))), I =>
              array.any(grm.wet_cells(P), W => W == I)
              == (array.get(heights(grm.basin_grid(P)), I) < level_m(P) and grm.reaches_lowest_cell(grm.basin_grid(P), level_m(P), I))))).
evidence := universal.
```

#### AC-GRM-542.2 — Level outside the basin

- **Criterion:** `level_m <= H_min` and `level_m >= H_max` each return `err:grm.water_level_outside_basin`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, water_body_plan, holds(level_m(P) =< grm.min_height(grm.basin_grid(P)) or level_m(P) >= grm.max_height(grm.basin_grid(P)))
        => holds(grm.generate(P) == Err(WaterLevelOutsideBasin(level_m(P), grm.min_height(grm.basin_grid(P)), grm.max_height(grm.basin_grid(P)))))).
evidence := universal.
```

### REQ-GRM-543 — Outline rings are validated

- **Statement:** An outline ring has 3 to 512 vertices, no two non-adjacent edges intersect (touching counted), and non-zero area,
  and each failure names its `reason` (05 §2.1).
- **Priority:** must

#### AC-GRM-543.1 — Each reason is produced

- **Criterion:** Fixtures give `vertex_count` for 2 and 513 vertices, `self_intersection` for a bow-tie, and `zero_area` for
  a collinear triple; each returns `err:grm.footprint_invalid` with the stated `reason`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ring, holds(array.len(R) == 2 or array.len(R) == 513)
        => holds(grm.check_outline(R) == Err(FootprintInvalid(VertexCount()))))
    & all(R, ring, holds(3 =< array.len(R) and array.len(R) =< 512 and grm.ring_is_simple(R) == false)
        => holds(grm.check_outline(R) == Err(FootprintInvalid(SelfIntersection()))))
    & all(R, ring, holds(3 =< array.len(R) and array.len(R) =< 512 and grm.ring_is_simple(R) and grm.signed_area(R) == 0.0)
        => holds(grm.check_outline(R) == Err(FootprintInvalid(ZeroArea())))).
evidence := [universal, universal, universal].
```

### REQ-GRM-544 — Shoreline contours are deterministic

- **Statement:** The shoreline is the contour of the kept component's boundary from marching squares, with the saddle rule and
  chaining order of 05 §2.4.
- **Priority:** must

#### AC-GRM-544.1 — Repeatable chain order

- **Criterion:** The shoreline polyline list is equal across repeated runs element by element, each chain begins at its smallest
  `(row, column, edge)` key, and a closed chain repeats its start point once at the end.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, water_body_plan, all(Q, water_body_plan, holds(P == Q) => holds(grm.output(P) == grm.output(Q))))
    & all(P, water_body_plan, holds(array.all(grm.indices(array.len(grm.shoreline_chains(P))), C =>
        grm.chain_start_key(P, C) == array.get(array.sort(grm.unchained_segment_keys(P, C)), 0))))
    & all(P, water_body_plan, holds(array.all(grm.indices(array.len(grm.shoreline_chains(P))), C =>
        ( grm.chain_is_closed(P, C) -> array.get(array.get(grm.shoreline_chains(P), C), array.len(array.get(grm.shoreline_chains(P), C)) - 1)
                                       == array.get(array.get(grm.shoreline_chains(P), C), 0) ; true )))).
evidence := [universal, universal, universal].
```

### REQ-GRM-545 — Water colour bands and height field

- **Statement:** Colour bands follow 05 §2.5. The water surface is the level on wet cells and the grammar defines no wave or flow
  term (05 §2.7, ADR-0290).
- **Priority:** must

#### AC-GRM-545.1 — Colour band formula

- **Criterion:** Each wet cell's band equals `min(depth_colour_levels - 1, floor(depth / max_depth * depth_colour_levels))` in
  `f64` exactly, with `max_depth > 0` (INV-GRM-541).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, water_body_plan, holds(grm.max_depth(P) > 0.0)
        => holds(array.all(grm.wet_cells(P), I => array.get(bands(grm.output_grid(P)), I)
              == int.clamp(f64.floor_to_u64(grm.depth(P, I) / grm.max_depth(P) * f64.of_int(depth_colour_levels(P))), 0, depth_colour_levels(P) - 1)))).
evidence := universal.
```

#### AC-GRM-545.2 — No wave or flow fields

- **Criterion:** `WaterBodyPlan` has no wave, amplitude, flow or direction field, and `GrmOutput` for a water body has no value
  computed from time. The surface part's heights are the level on wet cells.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the type WaterBodyPlan of 05 section 2.1 and list its fields", "read the algorithm of 05 sections 2.2 to 2.6 and list the inputs of every output value", "read the heights of the water.surface part of a generated water body on its wet cells"].
expect := ["WaterBodyPlan has no wave, amplitude, flow or direction field", "no value of GrmOutput for a water body is computed from time", "every wet cell of the surface part has height level_m"].
```## Buildings and props (06)

### REQ-GRM-546 — Building footprints are validated and normalised

- **Statement:** A footprint is a rectangle or a simple polygon of 3 to 32 vertices with positive area, normalised to positive
  signed area; roofs of pitched type need a rectangle (06 §1.2).
- **Priority:** must

#### AC-GRM-546.1 — Normalisation and rejection

- **Criterion:** A clockwise polygon is reversed so its signed area is positive; a polygon of 33 vertices returns
  `footprint_invalid` with `vertex_count`; a `Gable` roof on a polygon returns `footprint_invalid` with `roof_needs_rectangle`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, ring, holds(grm.signed_area(R) < 0.0 and array.len(R) >= 3 and array.len(R) =< 32 and grm.ring_is_simple(R)) => holds(grm.signed_area(grm.normalised_ring(R)) > 0.0))
    & all(R, ring, holds(array.len(R) == 33) => holds(grm.check_outline(R) == Err(FootprintInvalid(VertexCount()))))
    & all(P, building_plan, holds(grm.is_polygon(footprint(P)) and roof(P) == Gable())
        => holds(grm.validate(P) == Err(FootprintInvalid(RoofNeedsRectangle())))).
evidence := [universal, universal, universal].
```

### REQ-GRM-547 — Walls and roofs are planar and complete

- **Statement:** A building has `storeys * n` wall parts, a roof made of the parts of 06 §2.2, and every wall and roof plane is planar.
- **Priority:** must

#### AC-GRM-547.1 — Counts

- **Criterion:** A building with `storeys = s` on a polygon with `n` edges has exactly `s * n` parts with key `wall`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, building_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.len(grm.parts_with_key(grm.output(P), "wall")) == storeys(P) * array.len(grm.footprint_ring(P)))).
evidence := universal.
```

#### AC-GRM-547.2 — Planarity

- **Criterion:** Every wall quad and roof plane has its four vertices within `1e-9 m` of one plane.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, building_plan, holds(array.all(array.concat(grm.parts_with_key(grm.output(P), "wall"), grm.parts_with_key(grm.output(P), "roof.plane")),
        Pt => grm.plane_deviation(positions(mesh(geometry(Pt)))) =< 1.0e-9))).
evidence := universal.
```

### REQ-GRM-548 — Openings lie inside their faces

- **Statement:** Windows and doors lie inside their wall face, and windows that overlap the door span on storey 0 are omitted
  (06 §3).
- **Priority:** must

#### AC-GRM-548.1 — Out-of-bounds openings are rejected

- **Criterion:** A window whose span extends beyond the edge length returns `err:grm.opening_out_of_bounds` with `{face, opening}`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, window_case, holds((f64.of_int(window(C)) + 1.0) * grm.edge_length(plan(C), face(C)) / (f64.of_int(windows_per_face(plan(C))) + 1.0) + window_width_m(plan(C)) / 2.0
          > grm.edge_length(plan(C), face(C)))
        => holds(grm.generate(plan(C)) == Err(OpeningOutOfBounds(face(C), window(C))))).
evidence := universal.
```

#### AC-GRM-548.2 — Door overlap omission

- **Criterion:** On storey 0 of the door edge, no window part's horizontal span overlaps the door span, and windows on other
  storeys are present as computed by §3.1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, building_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(grm.window_spans(P), W => ( edge(W) == door_edge(P) and storey(W) == 0
              -> end(W) =< grm.edge_length(P, door_edge(P)) / 2.0 - door_width_m(P) / 2.0 or start(W) >= grm.edge_length(P, door_edge(P)) / 2.0 + door_width_m(P) / 2.0
              ; true ))
            and array.all(grm.computed_windows(P), W => ( edge(W) == door_edge(P) and storey(W) == 0 -> true
              ; array.any(grm.window_spans(P), X => X == W) )))).
evidence := universal.
```

### REQ-GRM-549 — Prop primitives have fixed topology

- **Statement:** The box and octagonal prism of 06 §4.2 have fixed vertex and triangle counts, and the glow region is used only by
  the lantern.
- **Priority:** must

#### AC-GRM-549.1 — Primitive counts

- **Criterion:** A box has 8 vertices and 12 triangles; an octagonal prism has 16 vertices and 28 triangles (16 side, 6 per cap,
  with the explicit index lists of 06 §4.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(positions(grm.primitive_mesh(Box(v3.zero, v3.make(1.0, 1.0, 1.0))))) == 8
        and array.len(triangles(grm.primitive_mesh(Box(v3.zero, v3.make(1.0, 1.0, 1.0))))) == 12)
    & holds(array.len(positions(grm.primitive_mesh(OctagonalPrism(v3.zero, 1.0, 1.0)))) == 16
        and array.len(triangles(grm.primitive_mesh(OctagonalPrism(v3.zero, 1.0, 1.0)))) == 28
        and array.count(triangles(grm.primitive_mesh(OctagonalPrism(v3.zero, 1.0, 1.0))), Tr => array.get(Tr, 0) < 8 and array.get(Tr, 1) < 8 and array.get(Tr, 2) < 8) == 6
        and array.count(triangles(grm.primitive_mesh(OctagonalPrism(v3.zero, 1.0, 1.0))), Tr => array.get(Tr, 0) >= 8 and array.get(Tr, 1) >= 8 and array.get(Tr, 2) >= 8) == 6
        and array.count(triangles(grm.primitive_mesh(OctagonalPrism(v3.zero, 1.0, 1.0))), Tr => array.get(Tr, 0) < 8 or array.get(Tr, 1) < 8 or array.get(Tr, 2) < 8) - 6 == 16).
evidence := [concrete, concrete].
```

#### AC-GRM-549.2 — Glow region

- **Criterion:** Over all prop outputs, a part with region `Glow` exists only for `PropKind::Lantern`, with key `prop.glow`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, prop_plan, holds(array.all(parts(grm.output(P)), Pt => material(Pt) \== Some(Glow()) or (kind(P) == Lantern() and key(Pt) == "prop.glow")))).
evidence := universal.
```

## Particle and atmospheric effects (07)

### REQ-GRM-550 — Particle samples are independent of the count

- **Statement:** Sample `i` of an emitter is the same for every count greater than `i`, because its draws use indices `7i + k` (07 §1.2).
- **Priority:** must

#### AC-GRM-550.1 — Prefix stability

- **Criterion:** For count `n` and count `n + 1` with otherwise equal plans, the first `n` samples are equal bit for bit (INV-GRM-550).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, count_pair, holds(1 =< n(C) and m(C) == n(C) + 1 and m(C) =< limit.grm_max_particles_per_emitter)
        => holds(array.take(parts(grm.output(grm.with_count(plan(C), n(C)))), n(C)) == array.take(parts(grm.output(grm.with_count(plan(C), m(C)))), n(C)))).
evidence := universal.
```

#### AC-GRM-550.2 — Count bound

- **Criterion:** A count of 4097 returns `err:grm.budget_exceeded`; a count of 4096 is accepted.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, particle_effect_plan, holds(grm.is_ok(grm.validate(grm.with_count(P, 1))))
        => holds(grm.validate(grm.with_count(P, 4097)) == Err("grm.budget_exceeded"))
           & holds(grm.is_ok(grm.validate(grm.with_count(P, 4096))))).
evidence := universal.
```

### REQ-GRM-551 — Particle position is a closed-form function of time

- **Statement:** The state of a particle at time `t` is given by the law of 07 §1.4, with age in `[0, lifetime_s)`.
- **Priority:** must

#### AC-GRM-551.1 — Law matches the formula

- **Criterion:** For sampled particles and times, the position and shrink factor equal the formula of 07 §1.4 within a relative tolerance of
  `1e-12`, and the age lies in `[0, lifetime_s)` exactly.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, particle_time_case, holds(0.0 =< age_s(grm.particle_state(plan(C), index(C), t_s(C))) and age_s(grm.particle_state(plan(C), index(C), t_s(C))) < lifetime_s(plan(C))
        and f64.abs(age_s(grm.particle_state(plan(C), index(C), t_s(C))) - (phase_s(grm.particle(grm.output(plan(C)), index(C))) + t_s(C) - lifetime_s(plan(C)) * f64.floor((phase_s(grm.particle(grm.output(plan(C)), index(C))) + t_s(C)) / lifetime_s(plan(C))))) =< 1.0e-12 * f64.abs((phase_s(grm.particle(grm.output(plan(C)), index(C))) + t_s(C) - lifetime_s(plan(C)) * f64.floor((phase_s(grm.particle(grm.output(plan(C)), index(C))) + t_s(C)) / lifetime_s(plan(C)))))
        and f64.abs(x(position(grm.particle_state(plan(C), index(C), t_s(C)))) - (x(position(grm.particle(grm.output(plan(C)), index(C)))) + x(velocity(grm.particle(grm.output(plan(C)), index(C)))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) + 0.5 * 0.0 * age_s(grm.particle_state(plan(C), index(C), t_s(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))))) =< 1.0e-12 * f64.abs(x(position(grm.particle(grm.output(plan(C)), index(C)))) + x(velocity(grm.particle(grm.output(plan(C)), index(C)))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) + 0.5 * 0.0 * age_s(grm.particle_state(plan(C), index(C), t_s(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))))
        and f64.abs(y(position(grm.particle_state(plan(C), index(C), t_s(C)))) - (y(position(grm.particle(grm.output(plan(C)), index(C)))) + y(velocity(grm.particle(grm.output(plan(C)), index(C)))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) + 0.5 * (0.0 - gravity_mps2(plan(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))))) =< 1.0e-12 * f64.abs(y(position(grm.particle(grm.output(plan(C)), index(C)))) + y(velocity(grm.particle(grm.output(plan(C)), index(C)))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) + 0.5 * (0.0 - gravity_mps2(plan(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))))
        and f64.abs(z(position(grm.particle_state(plan(C), index(C), t_s(C)))) - (z(position(grm.particle(grm.output(plan(C)), index(C)))) + z(velocity(grm.particle(grm.output(plan(C)), index(C)))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) + 0.5 * 0.0 * age_s(grm.particle_state(plan(C), index(C), t_s(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))))) =< 1.0e-12 * f64.abs(z(position(grm.particle(grm.output(plan(C)), index(C)))) + z(velocity(grm.particle(grm.output(plan(C)), index(C)))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))) + 0.5 * 0.0 * age_s(grm.particle_state(plan(C), index(C), t_s(C))) * age_s(grm.particle_state(plan(C), index(C), t_s(C))))
        and f64.abs(size(grm.particle_state(plan(C), index(C), t_s(C))) - size(grm.particle(grm.output(plan(C)), index(C))) * (1.0 - age_s(grm.particle_state(plan(C), index(C), t_s(C))) / lifetime_s(plan(C)))) =< 1.0e-12 * f64.abs(size(grm.particle(grm.output(plan(C)), index(C))) * (1.0 - age_s(grm.particle_state(plan(C), index(C), t_s(C))) / lifetime_s(plan(C)))))).
evidence := universal.
```

### REQ-GRM-552 — Atmosphere slabs and wrapped particles stay inside their box

- **Statement:** Fog produces one slab part and no particles; Rain, Snow and Dust produce wrapped particles that lie inside
  the domain box for all `t` (07 §2).
- **Priority:** must

#### AC-GRM-552.1 — Slab and particle counts

- **Criterion:** Fog outputs have exactly one `Box` part with key `atmosphere.slab` and zero `atmosphere.particle` parts;
  Rain, Snow and Dust outputs have exactly `count` particle parts.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, atmospheric_effect_plan, holds(kind(P) == Fog())
        => holds(array.len(grm.parts_with_key(grm.output(P), "atmosphere.slab")) == 1
                 and array.all(grm.parts_with_key(grm.output(P), "atmosphere.slab"), Pt => geometry(Pt) == Box(centre(geometry(Pt)), half_extents(geometry(Pt))))
                 and array.len(grm.parts_with_key(grm.output(P), "atmosphere.particle")) == 0))
    & all(P, atmospheric_effect_plan, holds(kind(P) \== Fog())
        => holds(array.len(grm.parts_with_key(grm.output(P), "atmosphere.particle")) == count(P))).
evidence := [universal, universal].
```

#### AC-GRM-552.2 — Positions stay in the box

- **Criterion:** For 1000 sampled times in `[0, 3600] s`, every wrapped particle position lies in the closed box
  `[o, o + b]` on every axis.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, wrapped_time_case, holds(kind(plan(C)) \== Fog() and 0.0 =< t_s(C) and t_s(C) =< 3600.0)
        => holds(array.all(grm.indices(count(plan(C))), I =>
              0.0 - extent_m(plan(C)) / 2.0 =< x(grm.wrapped_position(plan(C), I, t_s(C))) and x(grm.wrapped_position(plan(C), I, t_s(C))) =< extent_m(plan(C)) / 2.0
              and layer_height_m(plan(C)) =< y(grm.wrapped_position(plan(C), I, t_s(C))) and y(grm.wrapped_position(plan(C), I, t_s(C))) =< layer_height_m(plan(C)) + layer_thickness_m(plan(C))
              and 0.0 - extent_m(plan(C)) / 2.0 =< z(grm.wrapped_position(plan(C), I, t_s(C))) and z(grm.wrapped_position(plan(C), I, t_s(C))) =< extent_m(plan(C)) / 2.0))).
evidence := sampled(gen.WrappedTimeCase, 1000).
```

## Physics and wind (08)

### REQ-GRM-553 — Grammar derivation of chain parameters

- **Statement:** GRM derives the parameters of each chain from its geometry: the masses, the per-edge stretch compliances, the
  per-interior-particle bending compliances and the rest lengths of 08 §2 and §4. GRM emits the compliances explicitly (ADR-0289), so
  PHY never derives stiffness for a grammar chain. The physical definition of the body kinds `BodyKind::BeamChain` and
  `BodyKind::ParticleChain`, their entity sets and their validation is REQ-PHY-066 (`physics/requirements-convergence.md`); this
  requirement does not define those kinds.
- **Priority:** must

#### AC-GRM-553.1 — Section formulas and emitted compliance fields

- **Criterion:** For each edge, `A`, `I`, `V` equal the formulas of 08 §2 within a relative tolerance of `1e-12`. The emitted
  stretch compliance equals `L_s / (E_eff A_s)` and the emitted bending compliance at each interior particle equals `1 / k_bend_j`
  of 08 §2.2, both within `1e-12`. The emitted scalar `particle_mass` equals `density * (V_0 + ... + V_(N-1)) / (N + 1)`, the mean of the
  per-particle masses `m_j` of 08 §2.2, within `1e-12`. The compliance arrays have exactly `N` (stretch) and `N - 1` (bending) entries for a chain of `N` edges.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(O, grm_output, holds(array.all(grm.chain_bodies(O), PB =>
        f64.abs(grm.particle_mass(PB) - grm.material_density(PB) * array.fold(solver.fadd, 0.0, grm.edge_volumes(PB)) / f64.of_int(array.len(grm.edge_volumes(PB)) + 1))
          =< 1.0e-12 * f64.abs(grm.material_density(PB) * array.fold(solver.fadd, 0.0, grm.edge_volumes(PB)) / f64.of_int(array.len(grm.edge_volumes(PB)) + 1))
        and array.len(grm.stretch_compliances(PB)) == array.len(grm.edge_volumes(PB))
        and array.len(grm.bending_compliances(PB)) == array.len(grm.edge_volumes(PB)) - 1)))
    & all(E, chain_edge_case, holds(grm.section_relative_error(E) =< 1.0e-12 and grm.stretch_compliance_relative_error(E) =< 1.0e-12
        and grm.bending_compliance_relative_error(E) =< 1.0e-12)).
evidence := [universal, universal].
```

#### AC-GRM-553.2 — Particle and constraint counts follow the PHY counts

- **Criterion:** For a chain of `N` edges the output has `n = N + 1` particles, and the entity set built from it is the one of
  AC-PHY-066.1 for `n` particles: `n - 1 = N` `Distance` constraints, `max(0, n - 2) = N - 1` `Bending` constraints (the compliances are
  supplied, so the bending set is present for a `ParticleChain` too), and one `Anchor` exactly when the root of 08 §2.5 is `Pinned`.
  No other constraint kind is generated for the chain. The junction constraints of 08 §2.4 are counted separately, one per chain
  whose first node is the last node of another chain.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(O, grm_output, holds(array.all(grm.chain_bodies(O), PB =>
        grm.constraint_count(PB, Distance()) == array.len(grm.chain_points(PB)) - 1
        and grm.constraint_count(PB, Bending()) == ( array.len(grm.chain_points(PB)) > 2 -> array.len(grm.chain_points(PB)) - 2 ; 0 )
        and grm.constraint_count(PB, Anchor()) == ( root(grm.chain_spec(PB)) == Pinned() -> 1 ; 0 )
        and array.len(grm.chain_constraints(PB)) == grm.constraint_count(PB, Distance()) + grm.constraint_count(PB, Bending()) + grm.constraint_count(PB, Anchor()))
        and array.len(joints(O)) == array.len(grm.junctions(O)))).
evidence := universal.
```

### REQ-GRM-554 — Collider derivation

- **Statement:** Trunk capsules cover every trunk node, and convex proxies stay within their vertex budget (08 §5).
- **Priority:** must

#### AC-GRM-554.1 — Capsule coverage

- **Criterion:** Each trunk node lies within the capsule covering its group, with the capsule radius at least the node radius;
  the number of capsules is `min(8, N)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, tree_plan, holds(array.len(grm.trunk_capsules(grm.output(P))) == int.clamp(array.len(grm.trunk_nodes(P)) - 1, 1, 8)
        and array.all(grm.indices(array.len(grm.trunk_nodes(P))), I =>
              grm.capsule_contains(grm.trunk_capsule_for(grm.output(P), I), position(array.get(grm.trunk_nodes(P), I)))
              and radius(shape(grm.trunk_capsule_for(grm.output(P), I))) >= radius(array.get(grm.trunk_nodes(P), I))))).
evidence := universal.
```

#### AC-GRM-554.2 — Hull vertex bound

- **Criterion:** Every convex collider has at most `MAX_COLLIDER_HULL_VERTICES` (32) vertices, and rock proxies at most
  `collider_vertices`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, grm_output, holds(array.all(colliders(O), C => ( shape(C) == ConvexHull(vertices(shape(C))) -> array.len(vertices(shape(C))) =< limit.grm_max_collider_hull_vertices ; true ))))
    & all(P, rock_plan, holds(array.all(colliders(grm.output(P)), C => array.len(vertices(shape(C))) =< collider_vertices(P)))).
evidence := [universal, universal].
```

### REQ-GRM-555 — Foliage wind response

- **Statement:** `FoliageWindResponse` carries the drag area of 08 §7.2 and the first natural frequency of 08 §7.3.
- **Priority:** must

#### AC-GRM-555.1 — Frequency formula

- **Criterion:** The natural frequency equals `(BETA_1^2 / (2 pi L^2)) sqrt(E I / (rho A))` within a relative tolerance of `1e-9`, for
  every kind's reference beam.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(O, grm_output, holds(grm.has_wind_response(O))
        => holds(f64.abs(natural_frequency_hz(grm.wind_response(O))
              - 1.8751040687119611 * 1.8751040687119611 / (2.0 * f64.pi() * grm.beam_length_m(O) * grm.beam_length_m(O))
                * f64.sqrt(grm.beam_youngs_modulus(O) * grm.beam_second_moment(O) / (grm.beam_density(O) * grm.beam_area(O))))
            =< 1.0e-9 * f64.abs(natural_frequency_hz(grm.wind_response(O))))).
evidence := universal.
```

#### AC-GRM-555.2 — Fields are finite and positive

- **Criterion:** For every kind that responds to wind, all of `drag_coefficient`, `drag_area_m2`, `natural_frequency_hz`,
  `damping_ratio` and `flex_scale` are finite and positive, and `damping_ratio == 0.05` exactly.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, grm_output, holds(grm.has_wind_response(O))
        => holds(f64.finite(drag_coefficient(grm.wind_response(O))) and drag_coefficient(grm.wind_response(O)) > 0.0
                 and f64.finite(drag_area_m2(grm.wind_response(O))) and drag_area_m2(grm.wind_response(O)) > 0.0
                 and f64.finite(natural_frequency_hz(grm.wind_response(O))) and natural_frequency_hz(grm.wind_response(O)) > 0.0
                 and f64.finite(damping_ratio(grm.wind_response(O))) and damping_ratio(grm.wind_response(O)) > 0.0
                 and f64.finite(flex_scale(grm.wind_response(O))) and flex_scale(grm.wind_response(O)) > 0.0
                 and damping_ratio(grm.wind_response(O)) == 0.05)).
evidence := universal.
```

### REQ-GRM-556 — Physics gating by physics_enabled

- **Statement:** Physics and colliders are empty when `physics_enabled` is false, except terrain, which is always collidable (08 §6.2).
- **Priority:** must

#### AC-GRM-556.1 — Gating

- **Criterion:** With `physics_enabled = false`, a tree, bush, grass, flower, vine, rock, building or prop output has empty `physics` and
  `colliders`, and carries a `NoPhysicsRequested` diagnostic exactly once; a terrain output has one heightfield collider.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grm_plan, holds(physics_enabled(P) == false and kind(header(P)) \== Terrain())
        => holds(physics(grm.output(P)) == [] and colliders(grm.output(P)) == []
                 and array.count(diagnostics(grm.output(P)), D => code(D) == Warning(NoPhysicsRequested())) == 1))
    & all(P, terrain_formation_plan, holds(physics_enabled(P) == false)
        => holds(array.len(colliders(grm.output(P))) == 1
                 and array.all(colliders(grm.output(P)), C => shape(C) == Heightfield(nx(shape(C)), nz(shape(C)), cell_m(shape(C)), heights(shape(C)))))).
evidence := [universal, universal].
```

## Pixel readability (09)

### REQ-GRM-557 — Sub-pixel parts are pruned with their subtrees

- **Statement:** Non-mandatory parts whose visible extent is below `MIN_VISIBLE_PX` are removed, and a removed chain takes its subtree
  (09 §3, rule R2).
- **Priority:** must

#### AC-GRM-557.1 — Pruned set

- **Criterion:** For each output, the removed parts are exactly the non-mandatory parts with `X_px < 0.5` and the descendants of removed
  chains, and each is recorded in `GrmOutput.removed` with `ThinPartDropped`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(grm.pre_readability_parts(P), Pt =>
              array.any(removed(grm.output(P)), R => key(R) == key(Pt) and ordinal(R) == ordinal(Pt))
              == (grm.is_mandatory(P, Pt) == false and (grm.x_px(P, Pt) < 0.5 or grm.has_thin_ancestor(P, Pt))))
            and array.all(removed(grm.output(P)), R => reason(R) == ThinPartDropped() and stage(R) == Readability()))).
evidence := universal.
```

#### AC-GRM-557.2 — Thin parts kept and reported

- **Criterion:** Non-mandatory parts with `0.5 <= X_px < 2.0` are present in `parts` with unchanged geometry and are counted in
  `ReadabilityReport.thin_kept`, with a `ThinPartKept` diagnostic each. Every foliage cluster removed with its chain is absent from
  the output, and every cluster kept has its chain present.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(grm.pre_readability_parts(P), Pt =>
              ( grm.is_mandatory(P, Pt) == false and 0.5 =< grm.x_px(P, Pt) and grm.x_px(P, Pt) < 2.0 and grm.has_thin_ancestor(P, Pt) == false
                -> array.any(parts(grm.output(P)), Q => key(Q) == key(Pt) and geometry(Q) == geometry(Pt))
                   and array.count(diagnostics(grm.output(P)), D => code(D) == Warning(ThinPartKept()) and part_key(D) == Some(key(Pt))) >= 1
                ; true ))
            and thin_kept(readability(grm.output(P))) == array.count(grm.pre_readability_parts(P), Pt =>
                grm.is_mandatory(P, Pt) == false and 0.5 =< grm.x_px(P, Pt) and grm.x_px(P, Pt) < 2.0 and grm.has_thin_ancestor(P, Pt) == false)
            and array.all(grm.pre_readability_parts(P), Pt => ( grm.is_foliage_cluster(Pt) and grm.chain_removed(P, Pt)
                -> array.all(parts(grm.output(P)), Q => geometry(Q) \== geometry(Pt)) ; true )))).
evidence := universal.
```

### REQ-GRM-558 — Mandatory parts are never removed

- **Statement:** The mandatory parts of 09 §3 (rule R1) are present in every output of a validated plan, and an empty mandatory set is a
  defect error.
- **Priority:** must

#### AC-GRM-558.1 — Mandatory presence

- **Criterion:** Over the property sample, each kind's output contains every mandatory part class of 09 §5, and no
  `readability_unsatisfiable` error occurs for a validated plan (the defect guard of 09 R6 is unreachable for validated plans).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(grm.mandatory_keys(P), K => array.len(grm.parts_with_key(grm.output(P), K)) >= 1))
           & holds(not_err(grm.generate(P), "grm.readability_unsatisfiable"))).
evidence := universal.
```

### REQ-GRM-559 — Readability precedes physics

- **Statement:** Physics and colliders are derived from the surviving parts only (01 §3, 09 §4).
- **Priority:** must

#### AC-GRM-559.1 — No physics from removed parts

- **Criterion:** For every output, no `PhysicsBody` and no `Collider` is derived from a chain listed in `removed`; the stage trace lists
  `Readability` before `Physics` before `Colliders`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(removed(grm.output(P)), R =>
              array.all(physics(grm.output(P)), PB => grm.source_key(PB) \== key(R))
              and array.all(colliders(grm.output(P)), C => grm.source_key(C) \== key(R)))
            and grm.stage_index(grm.stage_trace(P), Readability()) < grm.stage_index(grm.stage_trace(P), Physics())
            and grm.stage_index(grm.stage_trace(P), Physics()) < grm.stage_index(grm.stage_trace(P), Colliders()))).
evidence := universal.
```

### REQ-GRM-560 — Colour bands are clamped to the ramp

- **Statement:** Each part's colour band is at most `ramp_len(region) - 1`, and clamping never raises a band (09 §3, rule R4).
- **Priority:** must

#### AC-GRM-560.1 — Clamp

- **Criterion:** For every part, `colour_band <= ramp_len(region) - 1`, and the band equals `min(ramp_len(region) - 1, band before clamping)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(parts(grm.output(P)), Pt => ( material(Pt) == None() -> true
              ; colour_band(Pt) =< grm.ramp_len(art_direction(run(P)), material(Pt)) - 1
                and colour_band(Pt) == int.clamp(grm.band_before_clamp(P, Pt), 0, grm.ramp_len(art_direction(run(P)), material(Pt)) - 1) )))).
evidence := universal.
```

## Worked sets and reference scenarios (10)

### REQ-GRM-561 — Worked parameter sets validate

- **Statement:** Every worked parameter set in 10 passes validation with no change to any value.
- **Priority:** must

#### AC-GRM-561.1 — Validation of the four reference sets

- **Criterion:** The oak tree, bush, grass patch and each layered-forest layer plan of 10 pass `validate` and return the values in the
  tables of 10 unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, worked_plan, holds(grm.validate(P) == Ok(ValidatedPlan(P)))).
evidence := exhaustive.
```

### REQ-GRM-562 — Layered forest composition

- **Statement:** The layered forest of 10 §4 places each layer's count and plan as stated, with distinct variant seeds per layer.
- **Priority:** must

#### AC-GRM-562.1 — Counts and seeds

- **Criterion:** The forest specification lists the layers in the order of 10 §4, each with its count and `ordinal_base`, and the
  `ordinal_base` values are pairwise distinct.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["read the layer table of 10 section 4.1", "list the layers in table order with count and ordinal_base", "compare the ordinal_base values pairwise"].
expect := ["layers are Canopy, Understorey, Ground cover, Flowers in that order", "counts are 9, 30, 40, 60", "ordinal_base of member 0 is 1000000, 2000000, 3000000, 4000000", "the four ordinal_base values are pairwise distinct"].
```

### REQ-GRM-563 — Reference oak reads at the default scale

- **Statement:** At the default `pixels_per_metre = 16.0`, the oak of 10 §1 keeps every leaf cluster visible and keeps its trunk.
- **Priority:** must

#### AC-GRM-563.1 — Measured visibility

- **Criterion:** For the oak output, every `leaf.cluster` has diameter `>= 2.0 px`, the trunk chain is present, and the number of
  surviving chains of depth 1 equals the depth-1 count `g1` recorded in the TEST-GRM-561 fixture (10 §1, AC-GRM-569.3), where `g1 >= 6`
  is the condition under which the fixture is recorded.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(grm.parts_with_key(grm.output(grm.oak_plan()), "leaf.cluster"), Pt => grm.x_px(grm.oak_plan(), Pt) >= 2.0)
        and array.len(grm.parts_with_key(grm.output(grm.oak_plan()), "trunk.base")) >= 1
        and array.count(grm.surviving_chains(grm.output(grm.oak_plan())), Ch => depth(Ch) == 1) == grm.recorded_depth1_count()
        and grm.recorded_depth1_count() >= 6).
evidence := concrete.
```

#### AC-GRM-563.2 — Silhouette judgement

- **Criterion:** A reviewer, looking at the oak's rendered side view at 16 pixels per metre against the textual rubric of 10 §5, judges
  that the silhouette reads as an oak: a single trunk, a crown of distinct clumps, and no detached fragments.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := ["render the oak of 10 section 1 in side view at 16 pixels per metre with the crown centred", "a reviewer checks the four items of the rubric of 10 section 5 against the render"].
expect := ["a single trunk with a primary branch visible on each side", "at least 6 distinct foliage clumps", "no detached fragment", "outline wider than the trunk in the upper third of the crown and narrower at the base", "the silhouette reads as an oak"].
```

### REQ-GRM-564 — Readability rule set is exactly the stated thresholds

- **Statement:** The visibility thresholds of 09 §3 are the constants `MIN_VISIBLE_PX = 0.5` and `MIN_LEGIBLE_PX = 2.0`, and the worked values
  of 09 §6 follow from them.
- **Priority:** must

#### AC-GRM-564.1 — Constants and worked values

- **Criterion:** The two constants equal `0.5` and `2.0` exactly, and the four worked values of 09 §6 (`0.384`, `3.84`, `4.0`, `0.576`) are
  reproduced by the formulas of 09 §2 within `1e-9`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.min_visible_px() == 0.5 and grm.min_legible_px() == 2.0)
    & holds(f64.abs(2.0 * 0.012 * 16.0 - 0.384) =< 1.0e-9 and f64.abs(2.0 * 0.12 * 16.0 - 3.84) =< 1.0e-9
        and f64.abs(0.25 * 16.0 - 4.0) =< 1.0e-9 and f64.abs(0.03 * 2.0 * 0.6 * 16.0 - 0.576) =< 1.0e-9).
evidence := [concrete, concrete].
```

## Invariants (per kind)

### INV-GRM-520 — Root nodes stay under the ceiling

- **Statement:** Every root node has `y <= ceiling_y` after growth.
- **Verification:** property

```formal
statement := all(P, root_plan, holds(array.all(grm.kernel_nodes(P), N => y(position(N)) =< 0.0))).
evidence := universal.
```

### INV-GRM-530 — Blade radii are positive

- **Statement:** Every radius of every grass blade polyline is strictly positive.
- **Verification:** property

```formal
statement := all(P, grass_plan, holds(array.all(grm.parts_with_key(grm.output(P), "blade"), Pt => array.all(radii(geometry(Pt)), R => R > 0.0)))).
evidence := universal.
```

### INV-GRM-531 — Convex proxy is contained and bounded

- **Statement:** The convex proxy's vertices are vertices of the displaced hull, and there are at most `collider_vertices` of them.
- **Verification:** property

```formal
statement := all(P, rock_plan, holds(array.all(grm.proxy_vertices(P), V => array.any(grm.hull_vertices(positions(grm.rock_mesh(P))), H => H == V))
        and array.len(grm.proxy_vertices(P)) =< collider_vertices(P))).
evidence := universal.
```

### INV-GRM-532 — Rock mesh counts

- **Statement:** A rock mesh has `10 * 4^k + 2` vertices and `20 * 4^k` faces, and no displacement or facet step changes either count.
- **Verification:** property

```formal
statement := all(R, rock_plan, holds(array.len(positions(grm.rock_mesh(R))) == 10 * (1 << (2 * subdivisions(R))) + 2
        and array.len(triangles(grm.rock_mesh(R))) == 20 * (1 << (2 * subdivisions(R)))
        and array.all([Displace(), Facets()], S => array.len(positions(grm.rock_stage_mesh(R, S))) == array.len(positions(grm.icosphere(subdivisions(R))))
              and array.len(triangles(grm.rock_stage_mesh(R, S))) == array.len(triangles(grm.icosphere(subdivisions(R))))))).
evidence := universal.
```

### INV-GRM-541 — Water colour bands are bounded

- **Statement:** For a non-empty water component, `max_depth > 0`, and every band lies in `[0, depth_colour_levels - 1]`.
- **Verification:** property

```formal
statement := all(P, water_body_plan, holds(array.len(grm.wet_cells(P)) > 0)
        => holds(grm.max_depth(P) > 0.0
                 and array.all(grm.wet_cells(P), I => 0 =< array.get(bands(grm.output_grid(P)), I) and array.get(bands(grm.output_grid(P)), I) =< depth_colour_levels(P) - 1))).
evidence := universal.
```

### INV-GRM-550 — Particle samples are independent of later samples

- **Statement:** The samples `0 .. n-1` of an emitter do not depend on `count` when `count >= n` (07 §3).
- **Verification:** property

```formal
statement := all(C, count_pair, holds(1 =< n(C) and n(C) =< m(C) and m(C) =< limit.grm_max_particles_per_emitter)
        => holds(array.take(parts(grm.output(grm.with_count(plan(C), n(C)))), n(C)) == array.take(parts(grm.output(grm.with_count(plan(C), m(C)))), n(C)))).
evidence := universal.
```

### INV-GRM-551 — Physics constraints refer only to particles of the same output

- **Statement:** Every `ConstraintKind` in `GrmOutput.joints` and in every derived chain refers to particles of the same output (08 §9).
  A junction (08 §2.4) refers to the particle of a parent chain's last node and to the particle of a child chain's first node, and both
  chains survive pruning. Removed parts are governed by INV-GRM-555 alone.
- **Verification:** property

```formal
statement := all(O, grm_output, holds(array.all(joints(O), J => array.all(grm.constraint_endpoints(J), E => array.any(grm.output_particles(O), Pa => Pa == E)))
        and array.all(grm.junctions(O), J => grm.constraint_endpoints(constraint(J)) == [grm.last_particle(parent(J)), grm.first_particle(child(J))]
              and array.any(grm.chain_bodies(O), PB => PB == parent(J)) and array.any(grm.chain_bodies(O), PB => PB == child(J))))).
evidence := universal.
```

### INV-GRM-552 — Readability leaves geometry unchanged

- **Statement:** Every surviving part is bit-identical in geometry to its pre-readability form, except that colour bands may be clamped (09 §8).
- **Verification:** property

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(parts(grm.output(P)), Pt => geometry(Pt) == geometry(grm.pre_readability_part(P, Pt))))).
evidence := universal.
```

### INV-GRM-553 — Pruning removes subtrees

- **Statement:** For every surviving chain, its parent chain survives (09 §8).
- **Verification:** property

```formal
statement := all(P, grm_plan, holds(grm.is_ok(grm.validate(P)))
        => holds(array.all(grm.surviving_chains(grm.output(P)), Ch => parent_chain(Ch) == None()
              or array.any(grm.surviving_chains(grm.output(P)), Q => Some(grm.chain_index(Q)) == parent_chain(Ch))))).
evidence := universal.
```

### INV-GRM-554 — Masses, stiffnesses and rest lengths are positive and finite

- **Statement:** Every mass, compliance, radius and rest length in derived physics is finite and strictly positive, except junction rest
  lengths, which are zero (08 §2.4, §9).
- **Verification:** property

```formal
statement := all(O, grm_output, holds(array.all(grm.derived_physics_values(O), V => f64.finite(value(V)) and (value(V) > 0.0 or (is_junction_rest_length(V) and value(V) == 0.0))))).
evidence := universal.
```

### INV-GRM-555 — Pruned parts carry no physics

- **Statement:** No `PhysicsBody`, joint, collider or wind value of an output refers to a part removed by Readability; a removed
  chain's subtree is absent from physics, joints and colliders (09 §4, §8).
- **Verification:** property

```formal
statement := all(O, grm_output, holds(array.all(removed(O), R =>
        array.all(physics(O), PB => grm.source_key(PB) \== key(R))
        and array.all(joints(O), J => array.all(grm.constraint_endpoints(J), E => grm.source_key(E) \== key(R)))
        and array.all(colliders(O), C => grm.source_key(C) \== key(R))
        and ( grm.has_wind_response(O) == false or grm.source_key(grm.wind_response(O)) \== key(R) )))).
evidence := universal.
```
