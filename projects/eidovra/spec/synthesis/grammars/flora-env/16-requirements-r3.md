# 16 — Requirements of convergence round 3

Owner: GRM. This file adds the criteria that round 3 of the review needed for flora-env: the bush, grass and flower edge
cases that 03 states without a criterion (DEF-GRM-R1-535, item g), and the v1 physics export status of 08 §9a (DEF-GRM-R2-641).
The tests that verify these criteria are in `17-verification-r3.md`. The common rules of `13-verification.md` apply.

### REQ-GRM-565 — Bush edge cases

- **Statement:** The bush edge cases of 03 §1.6 are required behaviour. A failed stem placement returns no partial bush. A bush whose
  every stem reaches the node cap is valid. A bush with `leaf_density = 0` has no leaf cluster and keeps its trigger envelope.
- **Priority:** must

#### AC-GRM-565.1 — Stem placement failure returns no bush

- **Criterion:** With a stem-root draw source whose every draw lies outside the unit disc, the placement of 03 §1.3 returns
  `err:grm.attractor_placement_failed` with `attempts = 64` and `requested = stem_count`, and the stage returns no skeleton
  for any stem.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, bush_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(grm.evaluate_with_draws(P, "grm.bush.skeleton.stems", array.map(array.range(0, 128), I => 1.0)) == Err("grm.attractor_placement_failed")
                 and result.detail(grm.evaluate_with_draws(P, "grm.bush.skeleton.stems", array.map(array.range(0, 128), I => 1.0)), "attempts") == 64
                 and result.detail(grm.evaluate_with_draws(P, "grm.bush.skeleton.stems", array.map(array.range(0, 128), I => 1.0)), "requested") == stem_count(P))).
evidence := universal.
```

#### AC-GRM-565.2 — Node cap on every stem is valid

- **Criterion:** A bush plan in which every stem root reaches `KERNEL_NODE_CEILING = 20 000` nodes validates. Its output is valid,
  and every stem skeleton has `termination = ColonizationEnd::NodeCap` with at most 20 000 nodes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, bush_plan,
        holds(termination(grm.skeleton(P)) == NodeCap())
        => holds(result.is_ok(grm.validate(P))
                 and result.is_ok(grm.evaluate(P))
                 and array.len(nodes(grm.skeleton(P))) =< limit.grm_kernel_node_ceiling)).
evidence := universal.
```

#### AC-GRM-565.3 — Bush without leaves

- **Criterion:** A bush plan with `leaf_density = 0` produces zero `leaf.cluster` parts, and its colliders are exactly one collider
  with `ColliderRole::Trigger` and `ColliderShape::Ellipsoid` (08 §5.3).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, bush_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all([result.value(grm.evaluate(grm.with_field(P, "leaf_density", 0.0)))], O =>
              array.len(grm.parts_with_key(O, "leaf.cluster")) == 0
              and array.len(colliders(O)) == 1
              and role(array.get(colliders(O), 0)) == Trigger()
              and enum.variant(shape(array.get(colliders(O), 0))) == "Ellipsoid"))).
evidence := universal.
```

### REQ-GRM-566 — Grass edge cases

- **Statement:** The grass edge cases of 03 §2.5 are valid and keep the values stated there: one blade, zero height variance,
  two segments, and the smallest blade height that the variance bound allows.
- **Priority:** must

#### AC-GRM-566.1 — One blade

- **Criterion:** A grass plan with `blade_count = 1` validates and produces exactly one blade part, a `Polyline` with
  `segments + 1` points.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grass_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(result.is_ok(grm.validate(grm.with_field(P, "blade_count", 1)))
                 and array.all([result.value(grm.evaluate(grm.with_field(P, "blade_count", 1)))], O =>
                     array.len(grm.parts_with_key(O, "blade")) == 1
                     and array.all(grm.parts_with_key(O, "blade"), G =>
                         enum.variant(G) == "Polyline" and array.len(points(G)) == segments(P) + 1)))).
evidence := universal.
```

#### AC-GRM-566.2 — Zero height variance

- **Criterion:** A grass plan with `blade_height_variance = 0` produces blades whose height is `blade_height_m` exactly, bit for
  bit, for every blade.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grass_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all(array.range(0, blade_count(P)), J =>
              grm.blade_height(grm.with_field(P, "blade_height_variance", 0.0), J) == blade_height_m(P)))).
evidence := universal.
```

#### AC-GRM-566.3 — Two segments and the height floor

- **Criterion:** A grass plan with `segments = 2` validates. With `blade_height_variance = 0.9`, every blade height is at least
  `0.005 m` (`0.05 m * 0.1`, 03 §2.5), and every blade radius is positive.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grass_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(result.is_ok(grm.validate(grm.with_field(P, "segments", 2)))
                 and array.all(array.range(0, blade_count(P)), J =>
                     grm.blade_height(grm.with_field(P, "blade_height_variance", 0.9), J) >= 0.005)
                 and array.all(grm.parts_with_key(result.value(grm.evaluate(grm.with_field(P, "blade_height_variance", 0.9))), "blade"), G =>
                     array.all(radii(G), R => R > 0.0)))).
evidence := universal.
```

### REQ-GRM-567 — Flower edge cases

- **Statement:** The flower edge cases of 03 §3.4 are valid, and their geometry is the one stated there.
- **Priority:** must

#### AC-GRM-567.1 — Horizontal head

- **Criterion:** With `head_tilt_rad = 0` and `petal_cup = 0`, the head basis is `e1 = (1, 0, 0)` and `e2 = (0, 0, 1)` up to sign,
  and every petal point lies in the plane `y = head height` within `1e-9 m`.
- **Verification:** numerical
- **Class:** approximate (tolerance `1e-9 m`)

```formal
statement := all(P, flower_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all([grm.with_field(grm.with_field(P, "head_tilt_rad", 0.0), "petal_cup", 0.0)], Q =>
              (grm.head_e1(Q) == v3.make(1.0, 0.0, 0.0) or grm.head_e1(Q) == v3.make(-1.0, 0.0, 0.0))
              and (grm.head_e2(Q) == v3.make(0.0, 0.0, 1.0) or grm.head_e2(Q) == v3.make(0.0, 0.0, -1.0))
              and array.all(grm.parts_with_key(result.value(grm.evaluate(Q)), "flower.petal"), G =>
                  array.all(points(G), X => f64.abs(y(X) - stem_length_m(Q)) =< 1.0e-9))))).
evidence := universal.
```

#### AC-GRM-567.2 — Full cup with full ratio

- **Criterion:** With `petal_cup = 1` and `petal_length_ratio = 1`, every petal tip lies at height `head_radius_m` above the head
  plane, within `1e-9 m`.
- **Verification:** numerical
- **Class:** approximate (tolerance `1e-9 m`)

```formal
statement := all(P, flower_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all([grm.with_field(grm.with_field(P, "petal_cup", 1.0), "petal_length_ratio", 1.0)], Q =>
              array.all(grm.parts_with_key(result.value(grm.evaluate(Q)), "flower.petal"), G =>
                  f64.abs(v3.dot(v3.sub(array.get(points(G), 3), v3.make(0.0, stem_length_m(Q), 0.0)), grm.head_normal(Q)) - head_radius_m(Q))
                  =< 1.0e-9)))).
evidence := universal.
```

#### AC-GRM-567.3 — Overlapping petals at a large tilt

- **Criterion:** With `petal_count = 4` and `head_tilt_rad = 1.2` the plan validates, the output has four petal parts, and
  readability (09) removes none of them.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, flower_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all([grm.with_field(grm.with_field(P, "petal_count", 4), "head_tilt_rad", 1.2)], Q =>
              result.is_ok(grm.validate(Q))
              and array.len(grm.parts_with_key(result.value(grm.evaluate(Q)), "flower.petal")) == 4
              and array.count(removed(result.value(grm.evaluate(Q))), X => key(X) == "flower.petal") == 0))).
evidence := universal.
```

### REQ-GRM-568 — Physics export status in v1

- **Statement:** Each physics value of 08 has the v1 export status of 08 §9a, which follows ADR-0772 and `export/rig-physics-scene.md`
  section 9. An exportable value is encoded exactly: solid colliders in `colliders`, `Trigger` colliders in `triggers`. A refused
  value makes the export of its output fail with the code and kind of 08 §9a and write no package. No value is dropped. The water floor
  trigger heightfield is not exported from any grammar output, because every physics-enabled water output also carries a `FluidRegion`.
- **Priority:** must

#### AC-GRM-568.1 — Terrain heightfield is exported exactly

- **Criterion:** An output whose only physics value is one static terrain heightfield collider exports. The exported
  `Heightfield` is in `colliders`, has `nx = nz = size`, and its `cell_m` and `heights` equal the output's values bit for bit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [kind(header(P)) == kind(GrmPlanHeader(TerrainFormation(), 1)), grm.field_value(P, "physics_enabled") == true,
    array.len(colliders(result.value(grm.evaluate(P)))) == 1,
    enum.variant(shape(array.get(colliders(result.value(grm.evaluate(P))), 0))) == "Heightfield",
    role(array.get(colliders(result.value(grm.evaluate(P))), 0)) == Solid(),
    array.len(joints(result.value(grm.evaluate(P)))) == 0, array.len(fluids(result.value(grm.evaluate(P)))) == 0,
    physics(Profile) == Primitives()].
do := [cmd:export.compile(Profile, false)].
expect := [result.is_ok(cmd:export.compile(Profile, false)),
    colliders(Body) == [export.collider_decl(array.get(colliders(result.value(grm.evaluate(P))), 0))],
    nx(shape(array.get(colliders(result.value(grm.evaluate(P))), 0))) == grm.field_value(P, "size"),
    nz(shape(array.get(colliders(result.value(grm.evaluate(P))), 0))) == grm.field_value(P, "size")].
```

#### AC-GRM-568.2 — Chain outputs are refused with kind particle_endpoint

- **Criterion:** A tree, bush, grass, flower or vine output with `physics_enabled = true` fails to export with
  `err:export.constraint_unsupported` and kind `particle_endpoint`, and writes no package. The kind is that of the first refused
  constraint in PHY expansion order (the stretch `Distance` of the first segment of the first chain body, 08 §9a), so it is
  `particle_endpoint` for every such output, whatever its junctions, bending constraints and anchors.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [array.map([kind(GrmPlanHeader(Tree(), 1)), kind(GrmPlanHeader(Bush(), 1)), kind(GrmPlanHeader(Grass(), 1)), kind(GrmPlanHeader(Flower(), 1)), kind(GrmPlanHeader(Vine(), 1))], K => grm.with_field(grm.default_plan(K), "physics_enabled", true)), physics(Profile) == Primitives()].
do := [cmd:export.compile(Profile, false)].
expect := [cmd:export.compile(Profile, false) == Err("export.constraint_unsupported"),
    result.detail(cmd:export.compile(Profile, false), "kind") == "particle_endpoint",
    package.compiled(State, Hash) == false].
```

#### AC-GRM-568.3 — Rock and prop convex hulls are exported exactly

- **Criterion:** A rock output with `physics_enabled = true` (hull of 4 to 32 vertices, 08 §5.2) and a barrel prop output with
  `physics_enabled = true` (16 vertices, 08 §5.5) export. Each hull is one `ColliderDecl::ConvexHull` in `colliders`, and its vertex
  buffer equals the output's hull vertices in output order, bit for bit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [array.all([result.value(grm.evaluate(grm.with_field(grm.default_plan(kind(GrmPlanHeader(Rock(), 1))), "physics_enabled", true)))], O =>
        array.all(colliders(O), C => 4 =< array.len(vertices(shape(C))) and array.len(vertices(shape(C))) =< limit.grm_max_collider_hull_vertices)),
    array.all([result.value(grm.evaluate(grm.with_field(grm.fixture("barrel"), "physics_enabled", true)))], O =>
        array.all(colliders(O), C => array.len(vertices(shape(C))) == 16)),
    physics(Profile) == Primitives()].
do := [cmd:export.compile(Profile, false)].
expect := [result.is_ok(cmd:export.compile(Profile, false)),
    colliders(Body) == array.map(array.filter(C => enum.variant(shape(C)) == "ConvexHull", colliders(O)), C => export.collider_decl(C))].
```

#### AC-GRM-568.4 — Rigid-owned Box, Sphere and Capsule colliders are exported exactly

- **Criterion:** A physics output whose bodies are rigid (`Dynamic`, `Rigid`), each with one `Sphere`, one `Capsule` or one `Box`
  collider of role `Solid` (06 §4 for a crate prop with `physics_enabled = true`, and the capsule and sphere shapes of 08 §5.1
  placed on a rigid fixture owner), exports. For each collider the encoded kind and every parameter (centre, rotation, radius,
  half-height or half-extents) equal the PHY values bit for bit, and no collider is dropped.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [array.all(physics(O), B => kind(B) == Dynamic() or kind(B) == Rigid()),
    array.all(colliders(O), C => role(C) == Solid() and (enum.variant(shape(C)) == "Sphere" or enum.variant(shape(C)) == "Capsule" or enum.variant(shape(C)) == "Box")),
    physics(Profile) == Primitives()].
do := [cmd:export.compile(Profile, false)].
expect := [result.is_ok(cmd:export.compile(Profile, false)),
    colliders(Body) == array.map(colliders(O), C => export.collider_decl(C))].
```

#### AC-GRM-568.5 — Static-owned Box colliders are exported exactly

- **Criterion:** A building (06 §2) with `physics_enabled = true` exports. Its static `Anchored` body carries one `Box` collider
  (08 §5.5), and that box's centre and half-extents equal the output's values bit for bit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [kind(header(P)) == kind(GrmPlanHeader(Building(), 1)), grm.field_value(P, "physics_enabled") == true, physics(Profile) == Primitives()].
do := [cmd:export.compile(Profile, false)].
expect := [result.is_ok(cmd:export.compile(Profile, false)),
    array.len(colliders(Body)) == 1,
    enum.variant(array.get(colliders(Body), 0)) == "Box",
    array.get(colliders(Body), 0) == export.collider_decl(array.get(colliders(result.value(grm.evaluate(P))), 0))].
```

#### AC-GRM-568.6 — Bush trigger ellipsoid is exported as a trigger

- **Criterion:** A fixture output whose only physics value is one `Ellipsoid` collider of role `Trigger` (the envelope of 08 §5.3,
  as in AC-GRM-565.3) exports. The ellipsoid is one `ColliderDecl::Ellipsoid` in `triggers`, `colliders` of that body does not hold
  it, and its `radii_m` equal the envelope radii `(spread_m / 2, height_m / 2, spread_m / 2)` bit for bit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [array.len(colliders(O)) == 1, role(array.get(colliders(O), 0)) == Trigger(), enum.variant(shape(array.get(colliders(O), 0))) == "Ellipsoid", physics(Profile) == Primitives()].
do := [cmd:export.compile(Profile, false)].
expect := [result.is_ok(cmd:export.compile(Profile, false)),
    triggers(Body) == [export.collider_decl(array.get(colliders(O), 0))],
    array.len(colliders(Body)) == 0,
    radii_m(array.get(triggers(Body), 0)) == v3.make(spread_m(P) / 2.0, height_m(P) / 2.0, spread_m(P) / 2.0)].
```

#### AC-GRM-568.7 — Water output with physics is refused; without physics it exports

- **Criterion:** A grammar water output with `physics_enabled = true` fails to export with `err:export.collider_unsupported` and kind
  `fluid_region`, and writes no package. The same plan with `physics_enabled = false` exports, its `PhysicsDecl` holds no body, no
  collider, no trigger and no constraint, and its surface and shoreline parts are exported. No grammar water output writes its floor
  trigger heightfield of 08 §5.4 to a package.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [kind(header(P)) == kind(GrmPlanHeader(WaterBody(), 1)), grm.field_value(P, "physics_enabled") == true, physics(Profile) == Primitives(), physics(ProfileOff) == Primitives()].
do := [cmd:export.compile(Profile, false), cmd:export.compile(ProfileOff, false)].
expect := [cmd:export.compile(Profile, false) == Err("export.collider_unsupported"),
    result.detail(cmd:export.compile(Profile, false), "kind") == "fluid_region",
    package.compiled(State, Hash) == false,
    result.is_ok(cmd:export.compile(ProfileOff, false)),
    array.len(bodies(PhysicsOff)) == 0, array.len(constraints(PhysicsOff)) == 0,
    array.all(bodies(PhysicsOff), B => array.len(colliders(B)) == 0 and array.len(triggers(B)) == 0),
    array.len(grm.parts_with_key(result.value(grm.evaluate(grm.with_field(P, "physics_enabled", false))), "surface")) > 0,
    array.len(grm.parts_with_key(result.value(grm.evaluate(grm.with_field(P, "physics_enabled", false))), "shoreline")) > 0,
    array.all(bodies(Physics), B => array.all(triggers(B), D => enum.variant(D) \== "Heightfield"))].
```

### REQ-GRM-569 — Reference oak meets its budget and keeps its output oracle

- **Statement:** The oak of 10 §1 stays within `MAX_WORK_UNITS` by the analytic bound of 02 §3.6, its radii follow the rescale of
  02 §4, and its counts, depth-1 chain count and digest are the golden values of the TEST-GRM-561 fixture.
- **Priority:** must

#### AC-GRM-569.1 — Analytic work bound of the oak

- **Criterion:** The bound `A * (I + max_nodes + 4) + max_nodes` of 02 §3.6, evaluated for the oak plan of 10 §1 (`A = 2400`,
  `I = 400`, `max_nodes = 20 000`), equals `48 989 600`, and the total of 10 §1 with the later stages equals `49 429 600`, which is at
  most `MAX_WORK_UNITS`. For the oak run and for 1000 random tree plans with `attractor_count * (growth_iterations + 20 004) + 20 000 <=
  MAX_WORK_UNITS`, the kernel's `work_units` never exceeds that bound.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(attractor_count(grm.fixture("oak")) == 2400 and growth_iterations(grm.fixture("oak")) == 400
        and attractor_count(grm.fixture("oak")) * (growth_iterations(grm.fixture("oak")) + limit.grm_kernel_node_ceiling + 4) + limit.grm_kernel_node_ceiling == 48989600
        and attractor_count(grm.fixture("oak")) * (growth_iterations(grm.fixture("oak")) + limit.grm_kernel_node_ceiling + 4) + limit.grm_kernel_node_ceiling
            + 20 * limit.grm_kernel_node_ceiling + 2 * limit.grm_kernel_node_ceiling == 49429600
        and 49429600 =< limit.grm_max_work_units
        and work_units(grm.skeleton(grm.fixture("oak")))
            =< attractor_count(grm.fixture("oak")) * (growth_iterations(grm.fixture("oak")) + limit.grm_kernel_node_ceiling + 4) + limit.grm_kernel_node_ceiling)
    & all(T, tree_plan,
        holds(attractor_count(T) * (growth_iterations(T) + limit.grm_kernel_node_ceiling + 4) + limit.grm_kernel_node_ceiling =< limit.grm_max_work_units)
        => holds(work_units(grm.skeleton(T))
                 =< attractor_count(T) * (growth_iterations(T) + limit.grm_kernel_node_ceiling + 4) + limit.grm_kernel_node_ceiling)).
evidence := [concrete, sampled(gen.TreePlanWithinWorkBudget, 1000)].
```

#### AC-GRM-569.2 — Oak radii follow the rescale

- **Criterion:** In the oak output the root radius equals `0.3` exactly, every node without children has radius `0.012` exactly, every
  radius of every node equals `0.012 + (r_u - 0.012) * 0.288 / (r_u0 - 0.012)` within `1e-12` relative tolerance for the unscaled radii
  `r_u` of 02 §4 (a leaf has `r_u = 0.012` and a node whose two children are leaves has `r_u = sqrt(2) * 0.012 / 0.985`, within `1e-12`
  relative), and a chain of depth 2 or more is pruned by 09 R2 exactly when its largest final radius is below `0.015625`.
- **Verification:** numerical
- **Class:** approximate (tolerance `1e-12` relative)

```formal
statement := holds(array.all([grm.fixture("oak")], W =>
        array.all([grm.radii(W)], R =>
        array.all([grm.unscaled_radii(W)], U =>
        array.all([nodes(grm.skeleton(W))], Ns =>
        array.all([grm.chains(grm.skeleton(W))], CH =>
        array.all([result.value(grm.evaluate(W))], O =>
            array.get(R, 0) == 0.3
            and array.all(array.range(0, array.len(Ns)), J =>
                (children(array.get(Ns, J)) \== 0 or (array.get(R, J) == 0.012 and array.get(U, J) == 0.012))
                and f64.abs(array.get(R, J) - (0.012 + (array.get(U, J) - 0.012) * 0.288 / (array.get(U, 0) - 0.012)))
                    =< 1.0e-12 * f64.abs(array.get(R, J))
                and (array.count(Ns, M => parent(M) == Some(J) and children(M) == 0) \== 2 or children(array.get(Ns, J)) \== 2
                     or f64.abs(array.get(U, J) - f64.sqrt(2.0) * 0.012 / 0.985) =< 1.0e-12 * f64.abs(array.get(U, J))))
            and array.all(array.range(0, array.len(CH)), I =>
                depth(array.get(CH, I)) < 2
                or (array.any(removed(O), X =>
                        key(X) == (depth(array.get(CH, I)) == 2 -> "branch.secondary" ; "branch.twig")
                        and ordinal(X) == array.count(array.take(CH, I), C2 =>
                            depth(C2) >= 2 and ((depth(C2) == 2) == (depth(array.get(CH, I)) == 2)))
                        and reason(X) == SubPixel())
                    == array.all(nodes(array.get(CH, I)), N => array.get(R, N) < 0.015625)))))))))).
evidence := concrete.
```

#### AC-GRM-569.3 — Golden record of the oak

- **Criterion:** The TEST-GRM-561 fixture holds, for the oak of 10 §1, the counts of nodes, parts, clusters, capsules and depth-1 chains,
  `work_units`, the unscaled root radius `r_u0`, the bit pattern of the trunk first-mode frequency (08 §7.3) and the BLAKE3 digest of the
  canonical output. A run of the oak reproduces every one of them exactly, on every platform of contracts §10.
- **Verification:** snapshot
- **Class:** exact

```test
kind := snapshot.
given := [grm.fixture("oak")].
golden := fixture("TEST-GRM-561").
tolerance := exact.
expect := [array.len(nodes(grm.skeleton(grm.fixture("oak")))) == node_count(grm.golden("TEST-GRM-561")),
    array.len(parts(result.value(grm.evaluate(grm.fixture("oak"))))) == part_count(grm.golden("TEST-GRM-561")),
    array.len(grm.parts_with_key(result.value(grm.evaluate(grm.fixture("oak"))), "leaf.cluster")) == cluster_count(grm.golden("TEST-GRM-561")),
    array.count(colliders(result.value(grm.evaluate(grm.fixture("oak")))), C => enum.variant(shape(C)) == "Capsule") == capsule_count(grm.golden("TEST-GRM-561")),
    array.count(grm.chains(grm.skeleton(grm.fixture("oak"))), C => depth(C) == 1) == depth1_chain_count(grm.golden("TEST-GRM-561")),
    work_units(grm.skeleton(grm.fixture("oak"))) == work_units(grm.golden("TEST-GRM-561")),
    array.get(grm.unscaled_radii(grm.fixture("oak")), 0) == r_u0(grm.golden("TEST-GRM-561")),
    f64.bits(natural_frequency_hz(option.value(wind(result.value(grm.evaluate(grm.fixture("oak"))))))) == first_mode_frequency_bits(grm.golden("TEST-GRM-561")),
    blake3(canonical(result.value(grm.evaluate(grm.fixture("oak"))))) == blake3_digest(grm.golden("TEST-GRM-561"))].
```
