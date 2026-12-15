# 14 — Requirements added by review round 1

Owner: GRM. This file adds acceptance criteria under existing requirements of `11-requirements-core.md` and
`12-requirements-kinds.md`. It defines no new REQ identifiers; each criterion's number is its parent REQ's number. Each
criterion is verified by a test in `15-verification-review-r1.md`.

Placement notes. Material constants (AC-GRM-553.5) sit under REQ-GRM-553 because they are chain derivation inputs, not wind.
Golden counts (AC-GRM-561.2) sit under REQ-GRM-561 because they are the worked-set oracle. Both differ from the placement
suggested in the review.

## Grammar core (11)

#### AC-GRM-506.3 — Stream keys follow the grammar

- **Criterion:** Every stream key used by a grammar has the form `grm.<kind>.<stage>.<local>` (01a §4.1), where `<kind>` is one
  of the `GrmKind` names in lower case and `<stage>` is one of the fourteen stage names of 01 §3 in lower case (including `emit`, `atmosphere` and `facets`). A key that does not
  match is rejected by a static check on the key constants, and every key of 02 to 07 appears in that check.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(K, grm.stream_key_constant,
        holds(text(K) == grm.stream_key(kind(K), stage(K), local(K))
              and array.any([Envelope(), Skeleton(), Radii(), Surface(), Emit(), Atmosphere(), Foliage(), Displace(), Facets(), Materials(), Readability(), Physics(), Colliders(), Assemble()], S => S == stage(K))))
    & all(K, grm.stream_key_constant, holds(array.any(grm.static_key_check_list, Lk => Lk == text(K)))).
evidence := [static("the key constants of the grammar crate against the stream key form"), static("every key of 02 to 07 against the static check list")].
```

#### AC-GRM-506.4 — Emitted semantic keys follow the DATA grammar

- **Criterion:** Every semantic key of every `GrmOutput` (`keys[i].key`) is 1 to 64 bytes long, its first byte is in `[a-z0-9]`, and every
  byte is in `[a-z0-9._-]`, which is the SYN grammar of `synthesis/semantics/seeds-and-keys.md` §2.1 (restated in 01 §5.1). The check runs over the fixtures of every kind and over
  1000 random plans per kind; a key outside the grammar is a defect.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, grm.flora_env_kind, all(O, grm_output,
        holds(array.all(keys(O), R => (str.byte_len(key(R)) >= 1 and str.byte_len(key(R)) =< 64 and (((str.byte_or0(key(R), 0) >= 0x61) and (str.byte_or0(key(R), 0) =< 0x7A)) or ((str.byte_or0(key(R), 0) >= 0x30) and (str.byte_or0(key(R), 0) =< 0x39))) and array.all(array.map(I => str.byte_or0(key(R), I), array.range(0, str.byte_len(key(R)))), Bt => ((Bt >= 0x61 and Bt =< 0x7A) or (Bt >= 0x30 and Bt =< 0x39) or Bt == 0x2E or Bt == 0x5F or Bt == 0x2D)))))))
    & all(Fx, grm.fixture_case, holds(array.all(keys(output(Fx)), R => (str.byte_len(key(R)) >= 1 and str.byte_len(key(R)) =< 64 and (((str.byte_or0(key(R), 0) >= 0x61) and (str.byte_or0(key(R), 0) =< 0x7A)) or ((str.byte_or0(key(R), 0) >= 0x30) and (str.byte_or0(key(R), 0) =< 0x39))) and array.all(array.map(I => str.byte_or0(key(R), I), array.range(0, str.byte_len(key(R)))), Bt => ((Bt >= 0x61 and Bt =< 0x7A) or (Bt >= 0x30 and Bt =< 0x39) or Bt == 0x2E or Bt == 0x5F or Bt == 0x2D)))))).
evidence := [sampled_each(gen.GrmOutputOfKind, 1000), exhaustive].
```

#### AC-GRM-509.2 — Bounds contain every output point

- **Criterion:** For every output, `bounds` is the axis-aligned box of every vertex of every part, every chain node and every
  particle sample of every emitter, expanded only by the part's stated radius or size. No point of the output lies outside
  `bounds`, for 1000 random plans per kind.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, grm.flora_env_kind, all(O, grm_output,
        holds(array.all(grm.part_points(O), Q => forces.in_aabb(bounds(O), v3.sub(position(Q), v3.make(expansion_m(Q), expansion_m(Q), expansion_m(Q)))) and forces.in_aabb(bounds(O), v3.add(position(Q), v3.make(expansion_m(Q), expansion_m(Q), expansion_m(Q)))))
              and array.any(grm.part_points(O), Q => x(min(bounds(O))) == x(position(Q)) - expansion_m(Q)) and array.any(grm.part_points(O), Q => y(min(bounds(O))) == y(position(Q)) - expansion_m(Q)) and array.any(grm.part_points(O), Q => z(min(bounds(O))) == z(position(Q)) - expansion_m(Q))
              and array.any(grm.part_points(O), Q => x(max(bounds(O))) == x(position(Q)) + expansion_m(Q)) and array.any(grm.part_points(O), Q => y(max(bounds(O))) == y(position(Q)) + expansion_m(Q)) and array.any(grm.part_points(O), Q => z(max(bounds(O))) == z(position(Q)) + expansion_m(Q)))
        )).
evidence := sampled_each(gen.GrmOutputOfKind, 1000).
```

#### AC-GRM-510.3 — MAX_WORK_UNITS is enforced at its limit

- **Criterion:** A plan whose counted work equals `MAX_WORK_UNITS` validates and evaluates; a plan whose counted work is one unit
  above returns `err:grm.budget_exceeded` with `budget = "work_units"`, `limit = 50 000 000` and `observed` equal to the counted work.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.validate(grm.plan_with_counted_work(limit.grm_max_work_units)) == Ok(ValidatedPlan(grm.plan_with_counted_work(limit.grm_max_work_units)))
        and result.is_ok(grm.evaluate(ValidatedPlan(grm.plan_with_counted_work(limit.grm_max_work_units)), art_direction.initial))
        and grm.evaluate(ValidatedPlan(grm.plan_with_counted_work(limit.grm_max_work_units + 1)), art_direction.initial) == Err("grm.budget_exceeded")
        and budget(grm.evaluate(ValidatedPlan(grm.plan_with_counted_work(limit.grm_max_work_units + 1)), art_direction.initial)) == "work_units"
        and limit(grm.evaluate(ValidatedPlan(grm.plan_with_counted_work(limit.grm_max_work_units + 1)), art_direction.initial)) == limit.grm_max_work_units
        and observed(grm.evaluate(ValidatedPlan(grm.plan_with_counted_work(limit.grm_max_work_units + 1)), art_direction.initial)) == limit.grm_max_work_units + 1).
evidence := concrete.
```

#### AC-GRM-510.4 — MAX_PARTS is enforced after pruning

- **Criterion:** An output of exactly 4 096 parts after Readability is returned; an output of 4 097 parts after Readability returns
  `err:grm.budget_exceeded` with `budget = "parts"`. An output above 4 096 parts before pruning and at most 4 096 after it is
  returned (09 R5).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(result.is_ok(grm.evaluate(ValidatedPlan(grm.plan_with_part_counts(4096, 4096)), art_direction.initial))
        and grm.evaluate(ValidatedPlan(grm.plan_with_part_counts(4097, 4097)), art_direction.initial) == Err("grm.budget_exceeded")
        and budget(grm.evaluate(ValidatedPlan(grm.plan_with_part_counts(4097, 4097)), art_direction.initial)) == "parts")
    & all(Nb, u32, holds(Nb > 4096) => holds(result.is_ok(grm.evaluate(ValidatedPlan(grm.plan_with_part_counts(Nb, 4096)), art_direction.initial)))).
evidence := [concrete, universal].
```

#### AC-GRM-510.5 — MAX_SKELETON_NODES is a hard bound

- **Criterion:** A skeleton of exactly 50 000 nodes is accepted by the bound check; a skeleton of 50 001 nodes returns
  `err:grm.budget_exceeded` with `budget = "skeleton_nodes"`. The kernel ceiling of 20 000 (AC-GRM-510.6) stops growth earlier for
  Tree, Bush and RootSystem, so this bound is a defect guard for any skeleton built outside those kernels.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.skeleton_bound_check(grm.skeleton_of_nodes(50000)) == Ok()
        and grm.skeleton_bound_check(grm.skeleton_of_nodes(50001)) == Err("grm.budget_exceeded")
        and budget(grm.skeleton_bound_check(grm.skeleton_of_nodes(50001))) == "skeleton_nodes").
evidence := concrete.
```

#### AC-GRM-510.6 — KERNEL_NODE_CEILING is passed to every kernel

- **Criterion:** For Tree, Bush and RootSystem, the `max_nodes` value passed to the kernel equals `KERNEL_NODE_CEILING = 20 000`,
  and the kernel stops adding nodes at that count (AC-GRM-519.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, tree_plan, holds(array.all(grm.colonization_params(P), Q => max_nodes(Q) == limit.grm_kernel_node_ceiling)
        and array.all(grm.skeletons(P), S => array.len(nodes(S)) =< limit.grm_kernel_node_ceiling)))
    & all(P, bush_plan, holds(array.all(grm.colonization_params(P), Q => max_nodes(Q) == limit.grm_kernel_node_ceiling)
        and array.all(grm.skeletons(P), S => array.len(nodes(S)) =< limit.grm_kernel_node_ceiling)))
    & all(P, root_plan, holds(array.all(grm.colonization_params(P), Q => max_nodes(Q) == limit.grm_kernel_node_ceiling)
        and array.all(grm.skeletons(P), S => array.len(nodes(S)) =< limit.grm_kernel_node_ceiling))).
evidence := [universal, universal, universal].
```

#### AC-GRM-510.7 — MAX_ATTRACTORS is enforced at its limit

- **Criterion:** A space-colonization run (02a) with 100 000 sampled attractors (`MAX_ATTRACTORS`, 01 §8.1) is accepted; a run requesting 100 001 returns `err:grm.budget_exceeded` with
  `budget = "attractors"`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(result.is_ok(grm.colonize_with_attractors(limit.grm_max_attractors))
        and grm.colonize_with_attractors(limit.grm_max_attractors + 1) == Err("grm.budget_exceeded")
        and budget(grm.colonize_with_attractors(limit.grm_max_attractors + 1)) == "attractors").
evidence := concrete.
```

#### AC-GRM-510.8 — MAX_BLADES and MAX_HERO_BLADES are enforced

- **Criterion:** A GrassPlan with `blade_count = 1000` validates and one with `1001` returns `err:grm.param_out_of_range`
  (`field = blade_count`). Blades with index `j >= 256` carry no physics (03 §2.4), and no more than 256 blades carry physics.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.validate(grm.with_field(grm.default_plan(Grass()), "blade_count", 1000)) == Ok(ValidatedPlan(grm.with_field(grm.default_plan(Grass()), "blade_count", 1000)))
        and grm.validate(grm.with_field(grm.default_plan(Grass()), "blade_count", 1001)) == Err("grm.param_out_of_range")
        and field(grm.validate(grm.with_field(grm.default_plan(Grass()), "blade_count", 1001))) == "blade_count"
        and array.len(physics(grm.output_of(grm.with_field(grm.default_plan(Grass()), "blade_count", 1000)))) =< limit.grm_max_hero_blades)
    & all(P, grass_plan, holds(array.len(physics(grm.output_of(P))) =< (blade_count(P) < limit.grm_max_hero_blades -> blade_count(P) ; limit.grm_max_hero_blades))).
evidence := [concrete, universal].
```

#### AC-GRM-510.9 — MAX_HEIGHTFIELD_CELLS and MAX_CHAIN_SEGMENTS are enforced

- **Criterion:** A grid with `size = 513` (`k = 9`, 263 169 cells) validates. A grid with `size = 1025` (1 050 625 cells) exceeds
  `MAX_HEIGHTFIELD_CELLS = 1 048 576` and returns `err:grm.heightfield_size_invalid`, as does any size that is not `2^k + 1` for
  `4 <= k <= 9`. A chain of 256 edges is kept whole. A chain of 257 edges is split by 02 §5.1 into pieces of 256 and 1 edge, with one
  `ChainSplit` diagnostic, so no output chain has more than 256 edges. A vine has `N = clamp(ceil(length_m / segment_length_m), 2, 256)`
  segments (04 §2.1), so no vine has more than 256 segments.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.validate_grid(grm.grid_of_size(513)) == Ok()
        and (1 << 9) + 1 == 513 and 513 * 513 == 263169
        and grm.validate_grid(grm.grid_of_size(1025)) == Err("grm.heightfield_size_invalid")
        and 1025 * 1025 == 1050625 and 1025 * 1025 > limit.grm_max_heightfield_cells)
    & all(S, u32, holds((\+ array.any(array.map(I => I + 4, array.range(0, 6)), K => (1 << K) + 1 == S)))
        => holds(grm.validate_grid(grm.grid_of_size(S)) == Err("grm.heightfield_size_invalid")))
    & holds(array.map(Pc => array.len(nodes(Pc)) - 1, grm.split_chain(grm.chain_of_edges(256))) == [256]
        and array.map(Pc => array.len(nodes(Pc)) - 1, grm.split_chain(grm.chain_of_edges(257))) == [256, 1]
        and array.count(grm.split_diagnostics(grm.chain_of_edges(257)), D => code(D) == Warning(ChainSplit())) == 1)
    & all(O, grm_output, holds(array.all(grm.chain_edge_counts(O), Ne => Ne =< limit.grm_max_chain_segments)))
    & all(C, grm.vine_case, holds(v3.finite(anchor(C)))
        => holds(f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1) == f64.clamp(f64.neg(f64.floor(f64.neg(length_m(plan(C)) / segment_length_m(plan(C))))), 2.0, 256.0)
                 and array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1 =< limit.grm_max_chain_segments)).
evidence := [concrete, universal, concrete, universal, universal].
```

#### AC-GRM-510.10 — MAX_PARTICLES_PER_EMITTER and MAX_COLLIDER_HULL_VERTICES are enforced

- **Criterion:** An emitter with `count = 4096` validates and `count = 4097` returns `err:grm.budget_exceeded` with
  `budget = "particles"`. A rock convex proxy with 32 vertices is accepted and with 33 is reduced to 32 by the proxy rule of 04 §3.4
  (no error).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.validate(grm.with_field(grm.default_plan(ParticleEffect()), "count", 4096)) == Ok(ValidatedPlan(grm.with_field(grm.default_plan(ParticleEffect()), "count", 4096)))
        and grm.validate(grm.with_field(grm.default_plan(ParticleEffect()), "count", 4097)) == Err("grm.budget_exceeded")
        and budget(grm.validate(grm.with_field(grm.default_plan(ParticleEffect()), "count", 4097))) == "particles")
    & holds(array.len(grm.convex_proxy(grm.convex_position_points(32), limit.grm_max_collider_hull_vertices)) == 32
        and array.len(grm.convex_proxy(grm.convex_position_points(33), limit.grm_max_collider_hull_vertices)) == 32).
evidence := [concrete, concrete].
```

#### AC-GRM-510.11 — MAX_ITERATIONS is enforced

- **Criterion:** A growth loop of 2000 iterations completes and the 2001st returns `err:grm.budget_exceeded` with
  `budget = "iterations"`, for Tree, Bush and RootSystem.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, grm.growth_kind, holds(grm.run_loop(K, limit.grm_max_iterations) \== Err("grm.budget_exceeded")
        and grm.run_loop(K, limit.grm_max_iterations + 1) == Err("grm.budget_exceeded")
        and budget(grm.run_loop(K, limit.grm_max_iterations + 1)) == "iterations")).
evidence := exhaustive.
```

#### AC-GRM-514.3 — Family retry follows the draw index

- **Criterion:** When a family member fails validation at draw index `r = 0`, the member is redrawn with draw index `r = 1`, then `r = 2`, up to `r = 8`, using the retry stream of 01 §9. A member that succeeds at index `r` has the value that the bit-exact formula of
  AC-GRM-514.1 gives with that index. After nine failed attempts the result is `err:grm.family_member_invalid`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, grm.family_case, all(R, u32,
        holds(R =< 8 and result.is_ok(grm.validate(grm.family_member(B, R))) and array.all(array.range(0, R), J => (\+ result.is_ok(grm.validate(grm.family_member(B, J))))))
        => holds(grm.family_result(B) == Ok(grm.family_member(B, R)))))
    & all(B, grm.family_case,
        holds(array.all(array.range(0, 9), J => (\+ result.is_ok(grm.validate(grm.family_member(B, J))))))
        => holds(grm.family_result(B) == Err("grm.family_member_invalid"))).
evidence := [universal, universal].
```

#### AC-GRM-514.4 — Barrel and Sack depth follows width

- **Criterion:** For every family member of a Barrel or Sack, the `depth_m` value equals the jittered `width_m` exactly (06 §4.1),
  so the member validates. No member has `depth_m != width_m`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, grm.family_case, all(R, u32,
        holds((prop(base(B)) == Barrel() or prop(base(B)) == Sack()) and R =< 8)
        => holds(depth_m(grm.family_member(B, R)) == width_m(grm.family_member(B, R))
                 and result.is_ok(grm.validate(grm.family_member(B, R)))))).
evidence := universal.
```

#### AC-GRM-516.3 — Attractor samples are bounded rejection with 64 attempts

- **Criterion:** The rejection loop of 02 §2.2 makes at most 64 attempts per attractor. A sampler that is still rejecting after 64
  attempts returns `err:grm.attractor_placement_failed` with `attempts = 64`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, tree_plan, holds(array.all(grm.attempts_per_attractor(P), N => N =< 64)))
    & all(P, tree_plan, holds(grm.sample_attractors(P) == Err("grm.attractor_placement_failed"))
        => holds(attempts(grm.sample_attractors(P)) == 64)).
evidence := [universal, universal].
```

#### AC-GRM-517.3 — A root child shorter than 1e-9 m is not created

- **Criterion:** A root child whose position, after the ceiling of 04 §1.1, lies less than `1e-9 m` from its parent is not created
  (04 §1.4). Its attractors stay alive, the iteration creates no node from that parent, and no output edge is shorter than `1e-9 m`.
  The rule is applied in growth step 2c (02 §3.4) before the child count of REQ-GRM-517 is taken.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm.root_step_case,
        holds(v3.distance(position(parent_node(C)), ceiled_child(C)) < 1.0e-9)
        => holds(array.len(created_children(grm.root_step(C))) == 0
                 and alive_attractors(grm.root_step(C)) == attractors(C)))
    & all(P, root_plan, holds(array.all(grm.skeletons(P),
        S => array.all(nodes(S), Nd => (parent(Nd) == None() or v3.distance(position(Nd), position(array.get(nodes(S), grm.parent_index(Nd)))) >= 1.0e-9))))).
evidence := [universal, universal].
```

#### AC-GRM-519.2 — NodeCap truncation

- **Criterion:** When the number of nodes reaches `max_nodes`, the remaining children of the current iteration are created in
  ascending index order and creation stops at the cap (02 §3.4 rule); the output of a capped run has exactly `max_nodes` nodes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, grm.colonization_case,
        holds(termination(grm.colonize(params(C), roots(C), attractors(C))) == NodeCap())
        => holds(array.len(nodes(grm.colonize(params(C), roots(C), attractors(C)))) == max_nodes(params(C))
                 and array.sort(grm.capped_iteration_parents(C)) == grm.capped_iteration_parents(C))).
evidence := universal.
```

#### AC-GRM-519.3 — Stalled growth returns a valid output

- **Criterion:** When no attractor remains active and no node is added in an iteration, the kernel stops. For a tree or bush, a run that
  stops with no node beyond its trunk pre-growth (02 §8) returns a valid output with `UnreachedAttractors` emitted once and no error. For
  a root system, a run that stops with no node created (04 §1.4) returns the collars-only output of AC-GRM-533.2, with
  `UnreachedAttractors` emitted once and no error.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, tree_plan, holds(array.all(grm.skeletons(P), S => array.all(nodes(S), Nd => (fixed(Nd) or parent(Nd) == None()))))
        => holds(result.is_ok(grm.evaluate(ValidatedPlan(P), art_direction.initial)) and array.count(diagnostics(grm.output_of(P)), D => code(D) == Warning(UnreachedAttractors())) == 1))
    & all(P, bush_plan, holds(array.all(grm.skeletons(P), S => array.all(nodes(S), Nd => (fixed(Nd) or parent(Nd) == None()))))
        => holds(result.is_ok(grm.evaluate(ValidatedPlan(P), art_direction.initial)) and array.count(diagnostics(grm.output_of(P)), D => code(D) == Warning(UnreachedAttractors())) == 1))
    & all(P, root_plan, holds(array.all(grm.skeletons(P), S => array.all(nodes(S), Nd => parent(Nd) == None())))
        => holds(result.is_ok(grm.evaluate(ValidatedPlan(P), art_direction.initial))
            and array.len(parts(grm.output_of(P))) == grm.kernel_root_count(P)
            and array.all(keys(grm.output_of(P)), R => key(R) == "root.collar")
            and physics(grm.output_of(P)) == [] and joints(grm.output_of(P)) == [] and colliders(grm.output_of(P)) == [] and wind(grm.output_of(P)) == None()
            and array.count(diagnostics(grm.output_of(P)), D => code(D) == Warning(UnreachedAttractors())) == 1)).
evidence := [universal, universal, universal].
```

#### AC-GRM-521.3 — Rescale about the tip

- **Criterion:** For a tree, when `r_u0 > t` (the tip radius `t`), `r(n) = t + (r_u(n) - t) * (trunk_radius_base_m - t) / (r_u0 - t)`
  (02 §4), so the root radius equals `trunk_radius_base_m` and the tip radius equals `t` exactly. When `r_u0 <= t`, every radius equals
  `trunk_radius_base_m`. Both within `1e-12` relative.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, grm.radii_case,
        holds(array.get(unscaled(C), 0) > tip_radius_m(plan(C)))
        => holds(array.all(array.range(0, array.len(nodes(skeleton(C)))), I => f64.abs(array.get(radii(C), I) - (tip_radius_m(plan(C)) + (array.get(unscaled(C), I) - tip_radius_m(plan(C))) * (trunk_radius_base_m(plan(C)) - tip_radius_m(plan(C))) / (array.get(unscaled(C), 0) - tip_radius_m(plan(C))))) =< 1.0e-12 * f64.abs(array.get(radii(C), I)))))
    & all(C, grm.radii_case,
        holds(array.get(unscaled(C), 0) > tip_radius_m(plan(C)))
        => holds(array.get(radii(C), 0) == trunk_radius_base_m(plan(C))
                 and array.all(array.range(0, array.len(nodes(skeleton(C)))), I => (children(array.get(nodes(skeleton(C)), I)) == 0 -> array.get(radii(C), I) == tip_radius_m(plan(C)) ; true))))
    & all(C, grm.radii_case,
        holds(array.get(unscaled(C), 0) =< tip_radius_m(plan(C)))
        => holds(array.all(array.range(0, array.len(nodes(skeleton(C)))), I => f64.abs(array.get(radii(C), I) - trunk_radius_base_m(plan(C))) =< 1.0e-12 * trunk_radius_base_m(plan(C))))).
evidence := [universal, universal, universal].
```

#### AC-GRM-522.2 — Split pieces keep the key with consecutive ordinals

- **Criterion:** When a chain is split at the segment limit (02 §5.1), the pieces carry the same semantic key with consecutive ordinals of that
  key in piece order (02 §5.1; 01 §5.2), and the union of their edges equals the original edges, each exactly once (REQ-GRM-522).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, grm.split_chain_case,
        holds(array.all(grm.split_pieces(C), Pc => key(Pc) == key(C))
              and array.map(Pc => ordinal(Pc), grm.split_pieces(C)) == array.map(I => grm.earlier_parts_with_key(C) + I, array.range(0, array.len(grm.split_pieces(C))))
              and array.fold(array.concat, [], array.map(Pc => edges(Pc), grm.split_pieces(C))) == edges(C))).
evidence := universal.
```

#### AC-GRM-523.2 — Trunk base has one ordinal per piece

- **Criterion:** For a trunk split into `m` pieces, the key `trunk.base` has `m` parts with ordinals `0 .. m - 1`, and no other part
  carries that key (02 §5.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, tree_plan,
        holds(array.map(R => ordinal(R), array.filter(R => key(R) == "trunk.base", keys(grm.output_of(P))))
              == array.range(0, array.len(grm.trunk_pieces(P))))).
evidence := universal.
```

## Bushes, grass, flowers and roots (12)

#### AC-GRM-526.3 — A bush with zero leaves is valid

- **Criterion:** A BushPlan with `leaf_density = 0` validates, emits no `leaf.cluster` part and returns a `wind` value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.validate(grm.with_field(grm.default_plan(Bush()), "leaf_density", 0.0)) == Ok(ValidatedPlan(grm.with_field(grm.default_plan(Bush()), "leaf_density", 0.0)))
        and array.len(grm.parts_with_key(grm.output_of(grm.with_field(grm.default_plan(Bush()), "leaf_density", 0.0)), "leaf.cluster")) == 0
        and wind(grm.output_of(grm.with_field(grm.default_plan(Bush()), "leaf_density", 0.0))) \== None()).
evidence := concrete.
```

#### AC-GRM-529.3 — Blade cross-section is a thin rectangle

- **Criterion:** Each blade edge has the section `A_s = w_s t` and `I_s = w_s t^3 / 12` of 08 §4.1, with `t = blade_base_width_m * f_w *
  blade_thickness_ratio`, within `1e-12` relative.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, grm.blade_edge_case,
        holds(f64.abs(area(grm.edge_section(plan(C), index(C), edge(C))) - grm.blade_edge_width(plan(C), index(C), edge(C)) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C)))) =< 1.0e-12 * f64.abs(grm.blade_edge_width(plan(C), index(C), edge(C)) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))))
              and f64.abs(second_moment(grm.edge_section(plan(C), index(C), edge(C))) - grm.blade_edge_width(plan(C), index(C), edge(C)) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))) / 12.0) =< 1.0e-12 * f64.abs(grm.blade_edge_width(plan(C), index(C), edge(C)) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))) * (blade_base_width_m(plan(C)) * grm.blade_width_factor(plan(C), index(C)) * blade_thickness_ratio(plan(C))) / 12.0))).
evidence := universal.
```

#### AC-GRM-529.4 — Blade height lies in its band

- **Criterion:** Every blade's height lies in `blade_height_m * [1 - blade_height_variance, 1 + blade_height_variance]`
  (`blade_height_variance` at most 0.9), so for the table maximum the height is never below `0.1 * blade_height_m`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, grm.blade_case,
        holds(grm.blade_height(plan(C), index(C)) >= blade_height_m(plan(C)) * (1.0 - blade_height_variance(plan(C)))
              and grm.blade_height(plan(C), index(C)) =< blade_height_m(plan(C)) * (1.0 + blade_height_variance(plan(C)))
              and blade_height_variance(plan(C)) =< 0.9))
    & all(C, grm.blade_case, holds(blade_height_variance(plan(C)) == 0.9)
        => holds(grm.blade_height(plan(C), index(C)) >= 0.1 * blade_height_m(plan(C)))).
evidence := [universal, universal].
```

#### AC-GRM-531.3 — Flower tilt is bounded

- **Criterion:** The flower head tilt is `head_tilt_rad` at most, measured from the stem's direction at the head, for every flower of
  every plan in the table ranges (03 §3.2).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, flower_plan, holds(grm.head_tilt(grm.output_of(P)) =< head_tilt_rad(P))).
evidence := universal.
```

#### AC-GRM-534.3 — Vine pose follows the resolved anchor

- **Criterion:** The first vine node equals the resolved anchor position `p_0` (04 §2.3) exactly, and every vine node is finite. A
  non-finite anchor is `err:grm.nonfinite_value` with `field = anchor_world_position`; GRM does not resolve the anchor.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm.vine_case, holds(v3.finite(anchor(C)))
        => holds(array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), 0) == anchor(C)
                 and array.all(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), Q => v3.finite(Q))))
    & all(C, grm.vine_case, holds((\+ v3.finite(anchor(C))))
        => holds(grm.evaluate_vine(plan(C), art_direction.initial, anchor(C)) == Err("grm.nonfinite_value")
                 and field(grm.evaluate_vine(plan(C), art_direction.initial, anchor(C))) == "anchor_world_position")).
evidence := [universal, universal].
```

#### AC-GRM-534.5 — Vine rest pose follows the wander draws

- **Criterion:** For a vine plan, the rest pose of 04 §2.2 is `N + 1` points from `p_0`, built from the draws of `S(skeleton, wander)` at
  indices `2k` and `2k + 1`. Every segment vector `p_(k+1) - p_k` has length `L_seg = length_m / N` within `1e-12 m`. Each unit direction `d_k`
  equals the formula of 04 §2.2 bit for bit, with `dir_prev = (0, -1, 0)` before the first segment and the momentum step `d + 0.5 dir_prev`
  applied to every later segment.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm.vine_case, holds(v3.finite(anchor(C)))
        => holds(array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), 0) == anchor(C)
                 and f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1) == f64.clamp(f64.neg(f64.floor(f64.neg(length_m(plan(C)) / segment_length_m(plan(C))))), 2.0, 256.0)
                 and array.all(array.range(0, array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1),
                       Kv => f64.abs(v3.distance(array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), Kv + 1), array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), Kv)) - (length_m(plan(C)) / f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1))) =< 1.0e-12)))
    & all(C, grm.vine_case, holds(v3.finite(anchor(C)))
        => holds(array.all(array.range(0, array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1),
                       Kv => array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), Kv + 1) == v3.add(array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), Kv), v3.scale(grm.vine_direction(plan(C), Kv), (length_m(plan(C)) / f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1)))))))
    & all(P, vine_plan,
        holds(grm.vine_direction(P, 0) == v3.div(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, 0), wander(P))), f64.sqrt(v3.dot(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, 0), wander(P))), v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, 0), wander(P)))))))
        & all(Kv, u32, holds(Kv >= 1 and Kv < segment_count(P))
            => holds(grm.vine_direction(P, Kv) == v3.div(v3.add(v3.div(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P))), f64.sqrt(v3.dot(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P))), v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P)))))), v3.scale(grm.vine_direction(P, Kv - 1), 0.5)), f64.sqrt(v3.dot(v3.add(v3.div(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P))), f64.sqrt(v3.dot(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P))), v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P)))))), v3.scale(grm.vine_direction(P, Kv - 1), 0.5)), v3.add(v3.div(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P))), f64.sqrt(v3.dot(v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P))), v3.add(v3.scale(v3.make(0.0, -1.0, 0.0), 1.0 - wander(P)), v3.scale(grm.vine_horizontal(P, Kv), wander(P)))))), v3.scale(grm.vine_direction(P, Kv - 1), 0.5)))))))).
evidence := [universal, universal, universal].
```

#### AC-GRM-534.4 — Vine leaf clusters use their indices

- **Criterion:** Leaf cluster `k` of a vine uses the stream `S(foliage, cluster)` at index `k`, its offset uses `S(foliage, offset)` at
  index `3k + a` for axis `a` in `0 .. 2`, and its size uses `S(foliage, size)` at index `k` (04 §2.4).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm.vine_case, holds(v3.finite(anchor(C)))
        => holds(array.map(Q => case(geometry(Q), [Point(Pc, Sz) => (Pc, Sz)]), grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "leaf.cluster"))
                 == array.map(K => (v3.add(v3.scale(v3.add(array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), K), array.get(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0))), K + 1)), 0.5), v3.make((0.5 * (length_m(plan(C)) / f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1))) * (2.0 * draw_unit_f64(grm.stream(plan(C), "foliage", "offset"), 3 * K + 0) - 1.0), (0.5 * (length_m(plan(C)) / f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1))) * (2.0 * draw_unit_f64(grm.stream(plan(C), "foliage", "offset"), 3 * K + 1) - 1.0), (0.5 * (length_m(plan(C)) / f64.of_int(array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1))) * (2.0 * draw_unit_f64(grm.stream(plan(C), "foliage", "offset"), 3 * K + 2) - 1.0))), leaf_size_m(plan(C)) * (1.0 + 0.25 * (2.0 * draw_unit_f64(grm.stream(plan(C), "foliage", "size"), K) - 1.0))),
                       array.filter(K => draw_unit_f64(grm.stream(plan(C), "foliage", "cluster"), K) < leaf_density(plan(C)),
                           array.range(0, array.len(points(geometry(array.get(grm.parts_with_key(grm.vine_output(plan(C), anchor(C)), "vine.stem"), 0)))) - 1))))).
evidence := universal.
```

#### AC-GRM-535.3 — Rock material is one of the rock values

- **Criterion:** A RockPlan's `material` is one of `Granite`, `Basalt`, `Limestone` (`RockMaterial`, 14 §4), and each rock body's
  material equals the `GrmMaterial` of the same name (08 §6.1).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, rock_plan, holds(case(material(R), [Granite() => true, Basalt() => true, Limestone() => true])))
    & all(R, rock_plan, holds(array.all(physics(grm.output_of(R)), Bd => material(Bd) == grm.physical_material(material(R))))).
evidence := [universal, universal].
```

#### AC-GRM-535.4 — Facet retries use indices 3(i + r * facet_planes) + a

- **Criterion:** A facet of index `i`, retry `r`, axis `a` draws at index `3(i + r * facet_planes) + a` (04 §3.3), and the
  retry count is bounded by the rule of 04 §3.3.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm.facet_case,
        holds(grm.facet_retries(plan(C), index(C)) =< 16
              and grm.facet_normal(plan(C), index(C)) == v3.div(v3.make(2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 0) - 1.0, 2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 1) - 1.0, 2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 2) - 1.0), f64.sqrt(v3.dot(v3.make(2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 0) - 1.0, 2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 1) - 1.0, 2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 2) - 1.0), v3.make(2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 0) - 1.0, 2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 1) - 1.0, 2.0 * draw_unit_f64(grm.stream(plan(C), "facets", "normal"), 3 * (index(C) + grm.facet_retries(plan(C), index(C)) * facet_planes(plan(C))) + 2) - 1.0)))))).
evidence := universal.
```

#### AC-GRM-536.3 — Mass basis is the convex proxy

- **Criterion:** A rock's mass is `density * V` with `V` the volume of the convex proxy of §3.4 of 04 (not of the displaced mesh),
  computed by the divergence sum of 08 §2.3 within `1e-12` relative.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, rock_plan,
        holds(f64.abs(grm.rock_mass(P) - density(grm.physical_material(material(P))) * grm.proxy_volume(P)) =< 1.0e-12 * f64.abs(grm.rock_mass(P)))).
evidence := universal.
```

#### AC-GRM-540.4 — Erosion work is bounded

- **Criterion:** For every `(grid_exponent, erosion_iterations)` pair in the table ranges, `(2^k + 1)^2 * erosion_iterations <=
  MAX_WORK_UNITS` holds when the relation of 05 §1.2a is satisfied, and the pair `(9, 190)` is rejected by
  `err:grm.param_relation_violated`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, grm.erosion_pair_case,
        holds(4 =< grid_exponent(C) and grid_exponent(C) =< 9 and erosion_iterations(C) =< 200
              and grm.validate(grm.with_field(grm.with_field(grm.default_plan(TerrainFormation()), "grid_exponent", grid_exponent(C)), "erosion_iterations", erosion_iterations(C))) == Ok(ValidatedPlan(grm.with_field(grm.with_field(grm.default_plan(TerrainFormation()), "grid_exponent", grid_exponent(C)), "erosion_iterations", erosion_iterations(C)))))
        => holds(((1 << grid_exponent(C)) + 1) * ((1 << grid_exponent(C)) + 1) * erosion_iterations(C) =< limit.grm_max_work_units))
    & holds(grm.validate(grm.with_field(grm.with_field(grm.default_plan(TerrainFormation()), "grid_exponent", 9), "erosion_iterations", 190)) == Err("grm.param_relation_violated")).
evidence := [universal, concrete].
```

## Terrain and water (12)

#### AC-GRM-542.3 — Basin grid array lengths and regions

- **Criterion:** A basin grid whose `heights`, `regions` or `bands` length differs from `size * size` returns `err:grm.grid_invalid`
  with `reason = "length"`. A region outside `{Soil, Sand, Rock}` returns `err:grm.grid_invalid` with `reason = "region"` (05 §2.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(G, height_grid,
        holds(array.any(array.map(I => I + 4, array.range(0, 6)), K => (1 << K) + 1 == size(G)) and (\+ (array.len(heights(G)) == size(G) * size(G) and array.len(regions(G)) == size(G) * size(G) and array.len(bands(G)) == size(G) * size(G))))
        => holds(grm.validate_grid(G) == Err("grm.grid_invalid") and reason(grm.validate_grid(G)) == "length"))
    & all(G, height_grid,
        holds(array.any(array.map(I => I + 4, array.range(0, 6)), K => (1 << K) + 1 == size(G)) and (array.len(heights(G)) == size(G) * size(G) and array.len(regions(G)) == size(G) * size(G) and array.len(bands(G)) == size(G) * size(G)) and array.any(regions(G), Rg => (Rg \== Soil() and Rg \== Sand() and Rg \== Rock())))
        => holds(grm.validate_grid(G) == Err("grm.grid_invalid") and reason(grm.validate_grid(G)) == "region")).
evidence := [universal, universal].
```

#### AC-GRM-542.4 — Basin size and finiteness

- **Criterion:** A basin grid with `size` not equal to `2^k + 1` for `4 <= k <= 9` returns `err:grm.heightfield_size_invalid`. A grid
  with a non-finite height returns `err:grm.nonfinite_value` (05 §2.2 steps 1 and 3).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(G, height_grid, holds((\+ array.any(array.map(I => I + 4, array.range(0, 6)), K => (1 << K) + 1 == size(G))))
        => holds(grm.validate_grid(G) == Err("grm.heightfield_size_invalid")))
    & all(G, height_grid, holds(array.any(array.map(I => I + 4, array.range(0, 6)), K => (1 << K) + 1 == size(G)) and (array.len(heights(G)) == size(G) * size(G) and array.len(regions(G)) == size(G) * size(G) and array.len(bands(G)) == size(G) * size(G)) and (\+ array.all(heights(G), Hh => f64.finite(Hh))))
        => holds(grm.validate_grid(G) == Err("grm.nonfinite_value"))).
evidence := [universal, universal].
```

#### AC-GRM-543.2 — Collinear edges and the floor relation

- **Criterion:** An outline whose two non-adjacent edges are collinear and overlapping is reported as `reason = self_intersection`. An
  outline whose non-adjacent edges are collinear and disjoint (a U-shaped ring with its two arms on one line, not overlapping) passes the
  predicate of 05 §2.1 and validates. An outline with `floor_m >= level_m` returns `err:grm.param_relation_violated` (05 §2.1 relation).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.validate(grm.with_field(grm.with_field(grm.default_plan(WaterBody()), "outline", [Vec2(0.0, 0.0), Vec2(4.0, 0.0), Vec2(4.0, 2.0), Vec2(6.0, 0.0), Vec2(2.0, 0.0)]), "floor_m", -1.0)) == Err("grm.footprint_invalid")
        and reason(grm.validate(grm.with_field(grm.with_field(grm.default_plan(WaterBody()), "outline", [Vec2(0.0, 0.0), Vec2(4.0, 0.0), Vec2(4.0, 2.0), Vec2(6.0, 0.0), Vec2(2.0, 0.0)]), "floor_m", -1.0))) == SelfIntersection()
        and grm.validate(grm.with_field(grm.with_field(grm.default_plan(WaterBody()), "outline", [Vec2(0.0, 0.0), Vec2(1.0, 0.0), Vec2(1.0, 3.0), Vec2(2.0, 3.0), Vec2(2.0, 0.0), Vec2(3.0, 0.0), Vec2(3.0, 4.0), Vec2(0.0, 4.0)]), "floor_m", -1.0)) == Ok(ValidatedPlan(grm.with_field(grm.with_field(grm.default_plan(WaterBody()), "outline", [Vec2(0.0, 0.0), Vec2(1.0, 0.0), Vec2(1.0, 3.0), Vec2(2.0, 3.0), Vec2(2.0, 0.0), Vec2(3.0, 0.0), Vec2(3.0, 4.0), Vec2(0.0, 4.0)]), "floor_m", -1.0))))
    & all(Fl, f64, holds(Fl >= level_m(grm.default_plan(WaterBody())) and f64.finite(Fl))
        => holds(grm.validate(grm.with_field(grm.with_field(grm.default_plan(WaterBody()), "outline", [Vec2(0.0, 0.0), Vec2(1.0, 0.0), Vec2(1.0, 3.0), Vec2(2.0, 3.0), Vec2(2.0, 0.0), Vec2(3.0, 0.0), Vec2(3.0, 4.0), Vec2(0.0, 4.0)]), "floor_m", Fl)) == Err("grm.param_relation_violated"))).
evidence := [concrete, universal].
```

#### AC-GRM-544.2 — Crossing parameter

- **Criterion:** On a shoreline edge with wet value `f_a > 0` and dry value `f_b = -1`, the crossing point equals `c_a + t (c_b - c_a)` with
  `t = f_a / (f_a - f_b)`, computed in `f64` (05 §2.4).
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(C, grm.crossing_case, holds(fa(C) > 0.0 and fb(C) == -1.0)
        => holds(grm.shoreline_crossing(ca(C), cb(C), fa(C), fb(C)) == v3.add(ca(C), v3.scale(v3.sub(cb(C), ca(C)), (fa(C) / (fa(C) - fb(C))))))).
evidence := universal.
```

#### AC-GRM-545.3 — Surface height is exact

- **Criterion:** The surface heights of a water body equal `level_m` bit for bit on every wet cell (05 §2.6). No other value is
  evaluated for the surface.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, water_body_plan,
        holds(array.all(array.range(0, array.len(heights(grid(geometry(array.get(grm.parts_with_key(grm.output_of(P), "water.surface"), 0)))))),
                I => ((\+ array.any([Soil(), Sand(), Rock()], Rg => Rg == array.get(regions(grid(geometry(array.get(grm.parts_with_key(grm.output_of(P), "water.surface"), 0)))), I)))
                      -> array.get(heights(grid(geometry(array.get(grm.parts_with_key(grm.output_of(P), "water.surface"), 0)))), I) == level_m(P) ; true)))).
evidence := universal.
```

#### AC-GRM-546.2 — Concave footprint roofs

- **Criterion:** A flat roof on a concave Polygon footprint is triangulated by ear clipping (06 §2.2) into `n - 2` triangles whose union
  equals the footprint area within `1e-9 m^2`, and every triangle is inside the footprint.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, grm.concave_footprint_case,
        holds(array.len(grm.ear_clip(ring(C))) == array.len(ring(C)) - 2
              and f64.abs(grm.triangles_area_sum(grm.ear_clip(ring(C))) - grm.shoelace_area(ring(C))) =< 1.0e-9
              and array.all(grm.ear_clip(ring(C)), Tr => grm.triangle_inside_polygon(Tr, ring(C))))).
evidence := universal.
```

## Buildings, props and effects (12)

#### AC-GRM-547.3 — Pitched roof slope

- **Criterion:** For a Gable or Hip roof, the slope of each pitched plane, measured from the eave to the ridge over the run including the
  overhang, equals `tan(roof_pitch_rad)` within `1e-12` (06 §2.2).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, building_plan, holds((\+ case(roof(P), [Flat() => true, Gable() => false, Hip() => false])) and roof_pitch_rad(P) < 1.5)
        => holds(array.all(grm.parts_with_key(grm.output_of(P), "roof.plane"),
                 Q => f64.abs(grm.plane_slope(Q) - (f64.sin(roof_pitch_rad(P)) / f64.sqrt(1.0 - f64.sin(roof_pitch_rad(P)) * f64.sin(roof_pitch_rad(P))))) =< 1.0e-12))).
evidence := universal.
```

#### AC-GRM-547.4 — Ridge height

- **Criterion:** The ridge height above the eave equals `(D / 2) * tan(roof_pitch_rad)` with `D` the perpendicular extent including the
  overhang, within `1e-12` (06 §2.2).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, building_plan, holds((\+ case(roof(P), [Flat() => true, Gable() => false, Hip() => false])) and roof_pitch_rad(P) < 1.5)
        => holds(f64.abs(grm.ridge_height_above_eave(grm.output_of(P)) - ((((width_m(footprint(P)) >= depth_m(footprint(P))) -> depth_m(footprint(P)) ; width_m(footprint(P))) + 2.0 * eave_overhang_m(P)) / 2.0) * (f64.sin(roof_pitch_rad(P)) / f64.sqrt(1.0 - f64.sin(roof_pitch_rad(P)) * f64.sin(roof_pitch_rad(P))))) =< 1.0e-12)).
evidence := universal.
```

#### AC-GRM-547.5 — Roof covers the footprint

- **Criterion:** The projection of a Flat roof's triangles onto the footprint plane covers the footprint polygon, with total projected
  area equal to the footprint area within `1e-9 m^2`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, building_plan, holds(case(roof(P), [Flat() => true, Gable() => false, Hip() => false]))
        => holds(f64.abs(grm.triangles_area_sum(grm.roof_triangles(grm.output_of(P))) - grm.shoelace_area(grm.footprint_ring(P))) =< 1.0e-9))
    & all(P, building_plan, holds(case(roof(P), [Flat() => true, Gable() => false, Hip() => false]))
        => holds(grm.triangles_cover_polygon(grm.roof_triangles(grm.output_of(P)), grm.footprint_ring(P)))).
evidence := [universal, universal].
```

#### AC-GRM-549.3 — Prop layouts are inside their box

- **Criterion:** For every PropKind and every member of the table ranges, every box of the layout of 06 §4.3 lies inside
  `[-w/2, w/2] x [0, h] x [-d/2, d/2]` within `1e-12 m`, except the fence rails, which lie within the width.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, prop_plan,
        holds(array.all(grm.layout_boxes(grm.output_of(P)), Bx => ((x(centre(Bx)) - x(half_extents(Bx)) >= (0.0 - width_m(P) / 2.0) - 1.0e-12 and x(centre(Bx)) + x(half_extents(Bx)) =< (width_m(P) / 2.0) + 1.0e-12 and y(centre(Bx)) - y(half_extents(Bx)) >= 0.0 - 1.0e-12 and y(centre(Bx)) + y(half_extents(Bx)) =< height_m(P) + 1.0e-12 and z(centre(Bx)) - z(half_extents(Bx)) >= (0.0 - depth_m(P) / 2.0) - 1.0e-12 and z(centre(Bx)) + z(half_extents(Bx)) =< (depth_m(P) / 2.0) + 1.0e-12) or (prop(P) == Fence() and key(Bx) == "prop.rail" and x(centre(Bx)) - x(half_extents(Bx)) >= (0.0 - width_m(P) / 2.0) - 1.0e-12 and x(centre(Bx)) + x(half_extents(Bx)) =< (width_m(P) / 2.0) + 1.0e-12))))).
evidence := universal.
```

#### AC-GRM-550.3 — Birth position laws

- **Criterion:** For a Point emitter, `p0 = 0`; for a Disc emitter of `radius_m`, `p0_x^2 + p0_z^2 <= radius_m^2` and `p0_y = 0`; for
  a Box emitter, each coordinate of `p0` lies in `[-h_a, h_a]` (07 §1.2).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, particle_effect_plan,
        holds(case(shape(P), [Point() => array.all(array.map(Qp => geometry(Qp), grm.parts_with_key(grm.output_of(P), "particle.sample")), Gm => position(Gm) == v3.zero), Disc(Rd) => true, Box(Hx) => true])))
    & all(P, particle_effect_plan,
        holds(case(shape(P), [Point() => true, Disc(Rd) => array.all(array.map(Qp => geometry(Qp), grm.parts_with_key(grm.output_of(P), "particle.sample")), Gm => x(position(Gm)) * x(position(Gm)) + z(position(Gm)) * z(position(Gm)) =< Rd * Rd and y(position(Gm)) == 0.0), Box(Hx) => true])))
    & all(P, particle_effect_plan,
        holds(case(shape(P), [Point() => true, Disc(Rd) => true,
              Box(Hx) => array.all(array.map(Qp => geometry(Qp), grm.parts_with_key(grm.output_of(P), "particle.sample")), Gm => 0.0 - x(Hx) =< x(position(Gm)) and x(position(Gm)) =< x(Hx)
                                                 and 0.0 - y(Hx) =< y(position(Gm)) and y(position(Gm)) =< y(Hx)
                                                 and 0.0 - z(Hx) =< z(position(Gm)) and z(position(Gm)) =< z(Hx))]))).
evidence := [universal, universal, universal].
```

#### AC-GRM-550.4 — Launch laws

- **Criterion:** Every launch velocity `v0` satisfies `|v0| = speed_mps` within `1e-12` and its angle from the plan direction `d` is at
  most `spread_rad` (07 §1.3).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, particle_effect_plan,
        holds(array.all(array.map(Qp => geometry(Qp), grm.parts_with_key(grm.output_of(P), "particle.sample")), Gm => f64.abs(f64.sqrt(v3.dot(velocity(Gm), velocity(Gm))) - speed_mps(P)) =< 1.0e-12
                                      and f64.acos(v3.dot(velocity(Gm), direction(P)) / (f64.sqrt(v3.dot(velocity(Gm), velocity(Gm))) * f64.sqrt(v3.dot(direction(P), direction(P))))) =< spread_rad(P)))).
evidence := universal.
```

#### AC-GRM-551.2 — Particle bound

- **Criterion:** For every sample and every `t` in `[0, lifetime_s]`, the displacement `|x(t) - p0|` is at most
  `speed_mps * lifetime_s + 0.5 * |gravity_mps2| * lifetime_s^2`, which is at most 40 m by the relation of 07 §2.1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, grm.particle_time_case, holds(0.0 =< t(C) and t(C) =< lifetime_s(plan(C)))
        => holds(v3.distance(grm.particle_position(plan(C), part(C), t(C)), position(geometry(part(C)))) =< (speed_mps(plan(C)) * lifetime_s(plan(C)) + 0.5 * f64.abs(gravity_mps2(plan(C))) * lifetime_s(plan(C)) * lifetime_s(plan(C)))))
    & all(P, particle_effect_plan, holds((speed_mps(P) * lifetime_s(P) + 0.5 * f64.abs(gravity_mps2(P)) * lifetime_s(P) * lifetime_s(P)) =< 40.0)).
evidence := [universal, universal].
```

#### AC-GRM-552.3 — Mist is not a kind

- **Criterion:** `AtmosphereKind` has the variants Fog, Rain, Snow and Dust, and no variant `Mist` exists (07 §2.1).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, atmosphere_kind, holds(array.any([Fog(), Rain(), Snow(), Dust()], Ak => Ak == K))).
evidence := exhaustive.
```

#### AC-GRM-552.4 — Wrapped particles stay in the closed box

- **Criterion:** For every wrapped particle and every `|t| <= T_MAX = 86400 s`, the wrapped position lies in the closed box `[o, o + b]`
  of 07 §2.3 (for every axis).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, grm.wrapped_time_case, holds(f64.abs(t(C)) =< 86400.0)
        => holds(forces.in_aabb(Aabb3(v3.make(0.0 - extent_m(plan(C)) / 2.0, layer_height_m(plan(C)), 0.0 - extent_m(plan(C)) / 2.0), v3.make(extent_m(plan(C)) / 2.0, layer_height_m(plan(C)) + layer_thickness_m(plan(C)), extent_m(plan(C)) / 2.0)), grm.wrapped_position(plan(C), part(C), t(C))))).
evidence := universal.
```

## Physics and readability (12)

#### AC-GRM-553.3 — Junctions are rest-zero distance constraints

- **Criterion:** Every junction is a `ConstraintKind::Distance` with `rest = 0.0`, `alpha = 0.0`, endpoints at the parent's last node
  and the child's first node, and an entry in `GrmOutput.joints` (08 §2.4).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(J, grm.junction_case,
        holds(index(J) < array.len(joints(output(J)))
              and array.get(joints(output(J)), index(J)) == Distance(a(array.get(joints(output(J)), index(J))), b(array.get(joints(output(J)), index(J))), 0.0, 0.0, damping(array.get(joints(output(J)), index(J))))
              and target(a(array.get(joints(output(J)), index(J)))) == Particle(parent_last_particle(J))
              and target(b(array.get(joints(output(J)), index(J)))) == Particle(child_first_particle(J)))).
evidence := universal.
```

#### AC-GRM-553.4 — Hero-tier blade chains

- **Criterion:** Blades with index `j < 256` carry a three-particle chain through `p_0`, `p_m` and `p_segments` with
  `m = ceil(segments / 2)`; blades with `j >= 256` carry no physics (03 §2.4, ADR-0605).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Bl, grm.blade_case, holds(index(Bl) < limit.grm_max_hero_blades and physics_enabled(plan(Bl)))
        => holds(grm.chain_points(array.get(physics(grm.output_of(plan(Bl))), index(Bl)))
                 == [array.get(points(geometry(array.get(grm.parts_with_key(grm.output_of(plan(Bl)), "blade"), index(Bl)))), 0), array.get(points(geometry(array.get(grm.parts_with_key(grm.output_of(plan(Bl)), "blade"), index(Bl)))), (segments(plan(Bl)) + 1) / 2), array.get(points(geometry(array.get(grm.parts_with_key(grm.output_of(plan(Bl)), "blade"), index(Bl)))), segments(plan(Bl)))]))
    & all(P, grass_plan, holds(physics_enabled(P))
        => holds(array.len(physics(grm.output_of(P))) == (blade_count(P) < limit.grm_max_hero_blades -> blade_count(P) ; limit.grm_max_hero_blades))).
evidence := [universal, universal].
```

#### AC-GRM-553.5 — Material constants match the value table

- **Criterion:** Each `GrmMaterial` value row of 08 §6.1 equals the table (density, Young's modulus), and the damping, friction,
  restitution and thickness of every emitted `PhysicalMaterial` equal `PhysicalMaterial::DEFAULT` (0.5 per second, 0.6, 0.4, 0.1,
  0.002 m).
- **Verification:** unit
- **Class:** exact
```formal
statement := holds(density(grm.physical_material(Hardwood())) == 700.0 and youngs_modulus(grm.physical_material(Hardwood())) == 1.2e10
        and density(grm.physical_material(Root())) == 600.0 and youngs_modulus(grm.physical_material(Root())) == 1.0e9
        and density(grm.physical_material(Leaf())) == 500.0 and youngs_modulus(grm.physical_material(Leaf())) == 1.0e8
        and density(grm.physical_material(FoliageStem())) == 600.0 and youngs_modulus(grm.physical_material(FoliageStem())) == 5.0e8
        and density(grm.physical_material(Metal())) == 7800.0 and youngs_modulus(grm.physical_material(Metal())) == 2.1e11
        and density(grm.physical_material(Fabric())) == 400.0 and youngs_modulus(grm.physical_material(Fabric())) == 1.0e8
        and density(grm.physical_material(Masonry())) == 2300.0 and youngs_modulus(grm.physical_material(Masonry())) == 2.0e10
        and density(grm.physical_material(Soil())) == 1500.0 and youngs_modulus(grm.physical_material(Soil())) == 1.0e8
        and density(grm.physical_material(Sand())) == 1600.0 and youngs_modulus(grm.physical_material(Sand())) == 1.0e8
        and density(grm.physical_material(Granite())) == 2650.0 and youngs_modulus(grm.physical_material(Granite())) == 5.0e10
        and density(grm.physical_material(Basalt())) == 3000.0 and youngs_modulus(grm.physical_material(Basalt())) == 6.0e10
        and density(grm.physical_material(Limestone())) == 2500.0 and youngs_modulus(grm.physical_material(Limestone())) == 2.5e10)
    & all(O, grm_output, holds(array.all(physics(O), Bd => damping(material(Bd)) == 0.5 and static_friction(material(Bd)) == 0.6 and dynamic_friction(material(Bd)) == 0.4
                                                          and restitution(material(Bd)) == 0.1 and thickness(material(Bd)) == 0.002)
        and array.all(colliders(O), Cl => (material(Cl) == None() or material(Cl) == Some(physical_material.default))))).
evidence := [concrete, universal].
```

#### AC-GRM-554.3 — Trunk capsule groups

- **Criterion:** For a trunk of `N` edges with `g = min(8, N)`, the capsules are the groups of edge indices
  `[floor(qN/g), floor((q+1)N/g))`, `q = 0 .. g-1`, which partition the edges exactly (08 §5.1).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(N, u32, holds(N >= 1)
        => holds(array.all(array.range(0, ((N < 8) -> N ; 8)), Q => grm.capsule_edges(N, Q) == array.filter(E => Q * N / ((N < 8) -> N ; 8) =< E and E < (Q + 1) * N / ((N < 8) -> N ; 8), array.range(0, N)))
                 and array.fold(array.concat, [], array.map(Q => grm.capsule_edges(N, Q), array.range(0, ((N < 8) -> N ; 8)))) == array.range(0, N))).
evidence := universal.
```

#### AC-GRM-555.3 — Wind damping and area constants

- **Criterion:** `FoliageWindResponse.damping_ratio` equals `WIND_DAMPING_RATIO = 0.05` for every kind, and the area factors equal
  `LEAF_AREA_FACTOR = 0.5` and `BRANCH_AREA_FACTOR = 1.0` (08 §7.1).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.grm_wind_damping_ratio == 0.05 and limit.grm_leaf_area_factor == 0.5 and limit.grm_branch_area_factor == 1.0)
    & all(O, grm_output, holds(array.all(grm.wind_responses(O), Wr => damping_ratio(Wr) == limit.grm_wind_damping_ratio))).
evidence := [concrete, universal].
```

#### AC-GRM-556.2 — Physics off means no physics

- **Criterion:** For every kind except Terrain, Root system and Atmosphere, `physics_enabled = false` gives empty `physics`, `joints`
  and `colliders`, and the diagnostic `NoPhysicsRequested` is emitted once (08 §6.2).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grm.physics_gated_plan, holds(physics_enabled(P) == false)
        => holds(physics(grm.output_of(P)) == [] and joints(grm.output_of(P)) == [] and colliders(grm.output_of(P)) == []
                 and array.count(diagnostics(grm.output_of(P)), D => code(D) == Warning(NoPhysicsRequested())) == 1)).
evidence := universal.
```

#### AC-GRM-560.2 — Heightfield band clamp

- **Criterion:** After Readability, every entry of `HeightGrid.bands` is at most `ramp_len(region) - 1` for its cell's region, and the
  count of clamped entries equals `ReadabilityReport.clamped_bands` (09 R4).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(O, grm_output,
        holds(array.all(grm.heightfield_grids(O), G => array.all(array.range(0, array.len(bands(G))),
                  I => array.get(bands(G), I) =< grm.ramp_len(art_direction.initial, array.get(regions(G), I)) - 1))
              and clamped_bands(readability(O)) == grm.clamped_entry_count(O))).
evidence := universal.
```

#### AC-GRM-564.2 — ppm_max uses the largest axis scale

- **Criterion:** For a projection with axis scales `(s_x, s_y, s_z)`, the readability decision uses `ppm = pixels_per_metre * max(s_x, s_y,
  s_z)`, and the part tested by rule R2, the root of a removed subtree, is pruned only if its extent is below `0.5` pixels at that value (09 §1, R2); the parts of its subtree follow it (01 §6).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(O, grm_output, holds(array.all(grm.removed_subtree_roots(O), Rm => grm.extent_px(Rm, ppm_max(readability(O))) < 0.5)))
    & all(Pj, grm.projection_case, holds(ppm_max(readability(output(Pj))) == pixels_per_metre(Pj)
        * ((scale_x(Pj) >= scale_y(Pj)) -> ((scale_x(Pj) >= scale_z(Pj)) -> scale_x(Pj) ; scale_z(Pj))
           ; ((scale_y(Pj) >= scale_z(Pj)) -> scale_y(Pj) ; scale_z(Pj))))).
evidence := [universal, universal].
```

## Worked sets (11)

#### AC-GRM-561.2 — Golden counts and digest

- **Criterion:** The canonical output of each worked set in 10 §1 to §3 has the counts (parts, clusters, capsules, depth-1 chains,
  `work_units`), the first-mode frequency, and the BLAKE3 digest recorded in the TEST-GRM-561 fixture, and a conforming run
  reproduces each value exactly. The counts are not derived by hand (10 §1).
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [fixture("TEST-GRM-561 oak", 1), fixture("TEST-GRM-561 bush", 1), fixture("TEST-GRM-561 grass", 1)].
do := [grm.evaluate(ValidatedPlan(plan_of(fixture_1)), art_direction.initial), grm.evaluate(ValidatedPlan(plan_of(fixture_2)), art_direction.initial), grm.evaluate(ValidatedPlan(plan_of(fixture_3)), art_direction.initial)].
expect := [counts_of(result_of(1)) == recorded_counts(fixture_1), counts_of(result_of(2)) == recorded_counts(fixture_2), counts_of(result_of(3)) == recorded_counts(fixture_3), first_mode_hz(result_of(1)) == recorded_first_mode_hz(fixture_1), blake3(canonical_output(result_of(1))) == recorded_digest(fixture_1), blake3(canonical_output(result_of(2))) == recorded_digest(fixture_2), blake3(canonical_output(result_of(3))) == recorded_digest(fixture_3)].
```
