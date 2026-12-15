# 11 — Requirements: common model, space colonization and trees

Owner: GRM. Identifier range of this file: `REQ-GRM-500` to `REQ-GRM-525` (including the kernel requirements `REQ-GRM-516`
to `REQ-GRM-522`), with the invariants `INV-GRM-502`, `INV-GRM-510` to `INV-GRM-513`. The remaining requirements (bushes,
grass, flowers, roots, vines, rocks, terrain, water, buildings, props, effects, physics, readability and worked sets) are in
`12-requirements-kinds.md`. Acceptance criteria added by review round 1 are in `14-requirements-review-r1.md`. Test identifiers
are in `13-verification.md` and `15-verification-review-r1.md`.

Every acceptance criterion states its tolerance in its `Criterion` when its class is `approximate`. "Canonical
encoding" means the postcard encoding of 01 §7.1. "Golden fixture" means a stored canonical output whose hash
is part of the test (13).

## Common model (01)

### REQ-GRM-500 — Grammar evaluation is a pure function of plan, seed and version

- **Statement:** Evaluating a validated plan produces the same `GrmOutput` for the same plan, seed and grammar
  version, and evaluation reads no state outside its arguments. The only other input is, for a vine, the resolved
  anchor position of 04 §2.3, which is passed as data.
- **Priority:** must

#### AC-GRM-500.1 — Repeated evaluation is byte-identical

- **Criterion:** For every kind and every worked set of 10, two evaluations in one process, and one evaluation
  on each of native x86-64, native aarch64 and wasm32, produce canonical encodings with equal BLAKE3 digests.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [array.map([kind(GrmPlanHeader(Tree(), 1)), kind(GrmPlanHeader(Bush(), 1)), kind(GrmPlanHeader(Grass(), 1)), kind(GrmPlanHeader(Flower(), 1)), kind(GrmPlanHeader(RootSystem(), 1)), kind(GrmPlanHeader(Vine(), 1)), kind(GrmPlanHeader(Rock(), 1)), kind(GrmPlanHeader(TerrainFormation(), 1)), kind(GrmPlanHeader(WaterBody(), 1)), kind(GrmPlanHeader(Building(), 1)), kind(GrmPlanHeader(Prop(), 1)), kind(GrmPlanHeader(FxParticle(), 1)), kind(GrmPlanHeader(FxAtmosphere(), 1))], K => grm.default_plan(K)), array.map(["oak", "bush", "grass_patch", "flower"], N => grm.fixture(N))].
do := [on("process-1", grm.evaluate(P)), on("process-1", grm.evaluate(P)), on("native-x86_64", grm.evaluate(P)), on("native-aarch64", grm.evaluate(P)), on("wasm32", grm.evaluate(P))].
expect := [blake3(canonical(result.value(on("process-1", grm.evaluate(P))))) == blake3(canonical(result.value(on("native-x86_64", grm.evaluate(P))))),
    blake3(canonical(result.value(on("native-x86_64", grm.evaluate(P))))) == blake3(canonical(result.value(on("native-aarch64", grm.evaluate(P))))),
    blake3(canonical(result.value(on("native-x86_64", grm.evaluate(P))))) == blake3(canonical(result.value(on("wasm32", grm.evaluate(P)))))].
```

#### AC-GRM-500.2 — No ambient input

- **Criterion:** The grammar crate has no call to a clock, environment variable, file system, OS randomness or
  thread spawn. Static analysis finds zero uses of `std::time`, `std::env`, `std::fs`, `getrandom` and `std::thread`
  in the grammar crate, and `clippy::disallowed_methods` forbids the `std` transcendental methods (contracts §10.3).
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(["std::time", "std::env", "std::fs", "getrandom", "std::thread"], U => static.uses("eidovra-synth/grammars", U) == 0))
    & holds(array.all(["sin", "cos", "tan", "atan2", "exp", "ln", "pow", "cbrt", "hypot"], M => array.any(lint.disallowed_methods("eidovra-synth/grammars"), D => D == M))).
evidence := [static("grammar crate: uses of std::time, std::env, std::fs, getrandom and std::thread"), static("clippy::disallowed_methods configuration of the grammar crate against the methods of contracts section 10.3")].
```

### REQ-GRM-501 — Parameter tables are the single source of ranges and defaults

- **Statement:** Every numeric plan field has one `ParamRow` row in its kind document. Row fields are the sole
  source of unit, range, default and jitter, and the row's field name is the Rust field name.
- **Priority:** must

#### AC-GRM-501.1 — Every row is consistent

- **Criterion:** For every row of every table in 02 to 07, `min` and `max` are finite, `min <= default <= max`,
  `jitter` is in `[0, 1]`, and the row name equals a field of the kind's plan struct.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, grm_kind,
        holds(K \== kind(GrmPlanHeader(Fauna(), 1)))
        => holds(array.all(grm.param_table(K), R =>
              f64.finite(min(R)) and f64.finite(max(R))
              and min(R) =< default(R) and default(R) =< max(R)
              and 0.0 =< jitter(R) and jitter(R) =< 1.0
              and array.any(grm.plan_field_names(K), N => N == name(R))))).
evidence := exhaustive.
```

### REQ-GRM-502 — Validation rejects, never clamps, input values

- **Statement:** Validation returns a typed error for any non-finite value and for any value outside its row's
  range. It does not change the value. Clamping is used only by family jitter (REQ-GRM-514).
- **Priority:** must

#### AC-GRM-502.1 — Out-of-range values are rejected with their bounds

- **Criterion:** A plan with one field set to `max + 1e-9` (or `min - 1e-9`) returns `err:grm.param_out_of_range`
  whose details are `{field, value, min, max}` carrying the exact input value; the input plan is unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grm_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all(array.filter(R => unit(R) \== Count(), grm.param_table(kind(header(P)))), R =>
              array.all([max(R) + 1.0e-9, min(R) - 1.0e-9], V =>
                  grm.validate(grm.with_field(P, name(R), V)) == Err("grm.param_out_of_range")
                  and result.detail(grm.validate(grm.with_field(P, name(R), V)), "field") == name(R)
                  and result.detail(grm.validate(grm.with_field(P, name(R), V)), "value") == V
                  and result.detail(grm.validate(grm.with_field(P, name(R), V)), "min") == min(R)
                  and result.detail(grm.validate(grm.with_field(P, name(R), V)), "max") == max(R))))).
evidence := universal.
```

#### AC-GRM-502.2 — Non-finite values are rejected

- **Criterion:** Replacing any float field with NaN, `+inf` or `-inf` returns `err:grm.nonfinite_value` naming the
  field; a property test over all fields of all kinds (at least 200 random plans per kind) finds no accepted plan
  with a non-finite field.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, grm_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all(array.filter(R => unit(R) \== Count(), grm.param_table(kind(header(P)))), R =>
              array.all([f64.nan(), f64.infinity(), f64.neg(f64.infinity())], V =>
                  grm.validate(grm.with_field(P, name(R), V)) == Err("grm.nonfinite_value")
                  and result.detail(grm.validate(grm.with_field(P, name(R), V)), "field") == name(R)))))
    & all(K, grm_kind, all(P, grm_plan,
        holds(kind(header(P)) == K and result.is_ok(grm.validate(P)))
        => holds(array.all(array.filter(R => unit(R) \== Count(), grm.param_table(K)), R =>
              f64.finite(grm.field_value(P, name(R))))))).
evidence := [universal, sampled_each(gen.PlanOfKind, 200)].
```

### REQ-GRM-503 — Plans carry the grammar version they were written for

- **Statement:** A plan whose header version differs from `GRM_GRAMMAR_VERSION` (common.md §1) is rejected before any stage runs.
- **Priority:** must

#### AC-GRM-503.1 — Version mismatch is rejected

- **Criterion:** A plan with `grammar_version` in `{0, 2, 4294967295}` returns `err:grm.unknown_grammar_version`
  with `{found, expected = 1}`, and no stage runs (checked by a stage counter that stays at zero).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grm_plan,
        holds(array.all([0, 2, 4294967295], V =>
              grm.evaluate(grm.with_field(P, "header.grammar_version", V)) == Err("grm.unknown_grammar_version")
              and result.detail(grm.evaluate(grm.with_field(P, "header.grammar_version", V)), "found") == V
              and result.detail(grm.evaluate(grm.with_field(P, "header.grammar_version", V)), "expected") == 1
              and grm.stage_trace(grm.with_field(P, "header.grammar_version", V)) == []))).
evidence := universal.
```

### REQ-GRM-504 — The stage pipeline runs in the fixed order and fingerprints every stage

- **Statement:** Stages run in the order of 01 §3. `GrmOutput.fingerprints` holds one fingerprint per stage in that
  order, and a skipped stage contributes the digest of its empty input.
- **Priority:** must

#### AC-GRM-504.1 — Order and fingerprint count

- **Criterion:** The stage trace of every kind's evaluation equals the order of 01 §3 restricted to the stages the
  kind uses, and `fingerprints.len() == 14` for every kind, with `fingerprints[s]` equal to the recomputed digest
  of 01 §7.1 for each stage `s`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, grm_plan,
        holds(kind(header(P)) \== kind(GrmPlanHeader(Fauna(), 1)) and result.is_ok(grm.evaluate(P)))
        => holds(array.map(fingerprints(result.value(grm.evaluate(P))), F => stage(F)) == [Envelope(), Skeleton(), Radii(), Surface(), Emit(), Atmosphere(), Foliage(), Displace(), Facets(), Materials(), Readability(), Physics(), Colliders(), Assemble()]
                 and array.len(fingerprints(result.value(grm.evaluate(P)))) == 14
                 and grm.stage_trace(P) == array.filter(S => array.any(grm.stages_used(kind(header(P))), U => U == S), [Envelope(), Skeleton(), Radii(), Surface(), Emit(), Atmosphere(), Foliage(), Displace(), Facets(), Materials(), Readability(), Physics(), Colliders(), Assemble()])
                 and array.all(fingerprints(result.value(grm.evaluate(P))), F => hash(F) == grm.stage_hash(P, stage(F))))).
evidence := universal.
```

### REQ-GRM-505 — Cached stage output equals full recomputation

- **Statement:** A cache hit returns output identical to a full recomputation, and a changed parameter recomputes
  from the earliest stage whose fingerprint changed (01 §7.2).
- **Priority:** must

#### AC-GRM-505.1 — Cache hit is identical

- **Criterion:** For every kind and each worked set of 10, the output from a warm cache equals the output of a cold
  run in canonical encoding, byte for byte.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.all(array.concat(array.map([kind(GrmPlanHeader(Tree(), 1)), kind(GrmPlanHeader(Bush(), 1)), kind(GrmPlanHeader(Grass(), 1)), kind(GrmPlanHeader(Flower(), 1)), kind(GrmPlanHeader(RootSystem(), 1)), kind(GrmPlanHeader(Vine(), 1)), kind(GrmPlanHeader(Rock(), 1)), kind(GrmPlanHeader(TerrainFormation(), 1)), kind(GrmPlanHeader(WaterBody(), 1)), kind(GrmPlanHeader(Building(), 1)), kind(GrmPlanHeader(Prop(), 1)), kind(GrmPlanHeader(FxParticle(), 1)), kind(GrmPlanHeader(FxAtmosphere(), 1))], K => grm.default_plan(K)), array.map(["oak", "bush", "grass_patch", "flower"], N => grm.fixture(N))), W =>
        canonical(result.value(grm.evaluate_warm(W, W))) == canonical(result.value(grm.evaluate(W))))).
evidence := concrete.
```

#### AC-GRM-505.2 — Recomputation starts at the first affected stage

- **Criterion:** Changing one field of each parameter group of 01 §7.2 recomputes exactly the stages from the
  group's first affected stage onward, and no earlier stage, as counted by the stage trace.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, field_change_case,
        holds(grm.field_value(plan(C), field(C)) \== value(C)
              and result.is_ok(grm.evaluate(plan(C)))
              and result.is_ok(grm.evaluate(grm.with_field(plan(C), field(C), value(C)))))
        => holds(grm.warm_stage_trace(plan(C), grm.with_field(plan(C), field(C), value(C)))
                 == array.filter(S => array.any(grm.stages_used(kind(header(plan(C)))), U => U == S), grm.stages_from(grm.first_affected_stage(field(C)))))).
evidence := universal.
```

### REQ-GRM-506 — Random streams are keyed by stage, local name and part

- **Statement:** Every draw comes from a stream named by 01 §4.1, and a part's stream is keyed by its semantic key
  and ordinal. Stages do not share streams.
- **Priority:** must

#### AC-GRM-506.1 — Stream key format

- **Criterion:** Each stream key the grammar derives matches `grm.<kind>.<stage>.<local>` with `<local>` in
  `[a-z][a-z0-9_.]*`; a test enumerates every `S(...)` call site and finds no key outside that form.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(array.all(grm.stream_keys(), K => str.matches(K, "grm[.][a-z0-9_]+[.][a-z0-9_]+[.][a-z][a-z0-9_.]*"))).
evidence := static("every S(...) call site of the grammar crate").
```

#### AC-GRM-506.2 — Changing one part leaves the other streams unchanged

- **Criterion:** For a tree, changing `leaf_size_m` changes only the `S(foliage, size)` draws and the sizes of the
  clusters; every chain node position and every cluster centre stays bit-identical.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, field_change_case,
        holds(field(C) == "leaf_size_m" and kind(header(plan(C))) == kind(GrmPlanHeader(Tree(), 1))
              and result.is_ok(grm.evaluate(plan(C)))
              and result.is_ok(grm.evaluate(grm.with_field(plan(C), "leaf_size_m", value(C)))))
        => holds(array.all(grm.changed_streams(plan(C), grm.with_field(plan(C), "leaf_size_m", value(C))), S => S == "grm.tree.foliage.size")
                 and array.map(nodes(grm.skeleton(plan(C))), N => position(N))
                     == array.map(nodes(grm.skeleton(grm.with_field(plan(C), "leaf_size_m", value(C)))), N => position(N))
                 and array.map(grm.parts_with_key(result.value(grm.evaluate(plan(C))), "leaf.cluster"), G => position(G))
                     == array.map(grm.parts_with_key(result.value(grm.evaluate(grm.with_field(plan(C), "leaf_size_m", value(C)))), "leaf.cluster"), G => position(G)))).
evidence := universal.
```

### REQ-GRM-507 — Semantic keys and ordinals follow creation order

- **Statement:** A part's ordinal is its index among the parts with the same semantic key in creation order, and
  parts are created in the order 01 §5.2 defines.
- **Priority:** must

#### AC-GRM-507.1 — Ordinals are dense and creation-ordered

- **Criterion:** For every output, for each semantic key `k`, the parts with key `k` have ordinals `0, 1, ..., n_k - 1`
  in increasing index order, with no gap and no duplicate.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, grm_output,
        holds(array.all(array.dedup(array.map(keys(O), R => key(R))), K =>
              array.map(array.filter(R => key(R) == K, keys(O)), R => ordinal(R))
              == array.range(0, array.count(keys(O), R => key(R) == K))))).
evidence := universal.
```

### REQ-GRM-508 — Derived ids come from the derivation key

- **Statement:** A derived id is the contracts §6.3 hash of the part's `DerivationKey`, and it does not depend on
  parameter values or the seed.
- **Priority:** must

#### AC-GRM-508.1 — Id stable under a continuous parameter change

- **Criterion:** Two tree plans that differ only in `height_m` (both valid) give the same derived id for every part
  with the same `(node_path, semantic_key, ordinal)`, and differ for parts whose key has no counterpart.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, field_change_case,
        holds(field(C) == "height_m" and kind(header(plan(C))) == kind(GrmPlanHeader(Tree(), 1))
              and result.is_ok(grm.evaluate(plan(C)))
              and result.is_ok(grm.evaluate(grm.with_field(plan(C), "height_m", value(C)))))
        => holds(array.all([result.value(grm.evaluate(plan(C)))], A =>
              array.all([result.value(grm.evaluate(grm.with_field(plan(C), "height_m", value(C))))], B =>
                  array.all(array.range(0, array.len(keys(A))), I =>
                      array.all(array.range(0, array.len(keys(B))), J =>
                          key(array.get(keys(A), I)) \== key(array.get(keys(B), J))
                          or ordinal(array.get(keys(A), I)) \== ordinal(array.get(keys(B), J))
                          or array.get(grm.part_ids(A), I) == array.get(grm.part_ids(B), J))
                      and (array.any(array.range(0, array.len(keys(B))), J =>
                              key(array.get(keys(A), I)) == key(array.get(keys(B), J))
                              and ordinal(array.get(keys(A), I)) == ordinal(array.get(keys(B), J)))
                           or array.all(grm.part_ids(B), D => D \== array.get(grm.part_ids(A), I)))))))).
evidence := universal.
```

### REQ-GRM-509 — The output envelope is complete and consistent

- **Statement:** `GrmOutput` holds every field of 01 §6, its vectors have the lengths 01 §6 requires, and its bounds
  contain every point.
- **Priority:** must

#### AC-GRM-509.1 — Vector lengths and bounds

- **Criterion:** `keys.len() == parts.len()`; `fingerprints.len() == 14`; every point of every part lies inside
  `bounds` (after expansion by radii for polylines, and by `size` for points), and `bounds` is the tightest
  axis-aligned box of those points up to `1e-12` m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(O, grm_output,
        holds(array.len(keys(O)) == array.len(parts(O)) and array.len(fingerprints(O)) == 14)
        & holds(array.all([grm.aabb_of_parts(O)], T =>
              x(min(bounds(O))) =< x(min(T)) and y(min(bounds(O))) =< y(min(T)) and z(min(bounds(O))) =< z(min(T))
              and x(max(T)) =< x(max(bounds(O))) and y(max(T)) =< y(max(bounds(O))) and z(max(T)) =< z(max(bounds(O)))
              and f64.abs(x(min(bounds(O))) - x(min(T))) =< 1.0e-12 and f64.abs(y(min(bounds(O))) - y(min(T))) =< 1.0e-12
              and f64.abs(z(min(bounds(O))) - z(min(T))) =< 1.0e-12
              and f64.abs(x(max(bounds(O))) - x(max(T))) =< 1.0e-12 and f64.abs(y(max(bounds(O))) - y(max(T))) =< 1.0e-12
              and f64.abs(z(max(bounds(O))) - z(max(T))) =< 1.0e-12))).
evidence := universal.
```

### REQ-GRM-510 — Budgets are enforced exactly at their limits

- **Statement:** Every budget of 01 §8.1 that a stage can reach is checked. A value equal to the limit is allowed and
  a value above it fails, and counters are per evaluation.
- **Priority:** must

#### AC-GRM-510.1 — Limit is inclusive

- **Criterion:** A particle plan with `count == MAX_PARTICLES_PER_EMITTER` (4096) succeeds; with `count == 4097` it
  returns `err:grm.budget_exceeded` with `{budget, limit, observed}` where `limit = 4096` and `observed = 4097`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, particle_effect_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(result.is_ok(grm.evaluate(grm.with_field(P, "count", limit.grm_max_particles_per_emitter)))
                 and grm.evaluate(grm.with_field(P, "count", limit.grm_max_particles_per_emitter + 1)) == Err("grm.budget_exceeded")
                 and result.detail(grm.evaluate(grm.with_field(P, "count", limit.grm_max_particles_per_emitter + 1)), "limit") == limit.grm_max_particles_per_emitter
                 and result.detail(grm.evaluate(grm.with_field(P, "count", limit.grm_max_particles_per_emitter + 1)), "observed") == limit.grm_max_particles_per_emitter + 1)).
evidence := universal.
```

#### AC-GRM-510.2 — Counters reset per evaluation

- **Criterion:** Evaluating plan A, then plan B that exceeds a budget, then plan A again returns for the second A a
  result equal in canonical encoding to the first, with no leakage of the failed evaluation's counter.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, plan_pair,
        holds(result.is_ok(array.get(grm.evaluate_sequence([first(C), second(C), first(C)]), 0))
              and array.get(grm.evaluate_sequence([first(C), second(C), first(C)]), 1) == Err("grm.budget_exceeded"))
        => holds(canonical(result.value(array.get(grm.evaluate_sequence([first(C), second(C), first(C)]), 2)))
                 == canonical(result.value(array.get(grm.evaluate_sequence([first(C), second(C), first(C)]), 0))))).
evidence := universal.
```

### REQ-GRM-511 — Regions form a closed vocabulary used per kind

- **Statement:** Every part's region is one of the `RegionKind` values, and each kind emits only the regions its
  document lists.
- **Priority:** must

#### AC-GRM-511.1 — Regions per kind

- **Criterion:** For each kind, the set of regions over all its outputs (over the worked sets and a property sample)
  is a subset of the regions named for that kind in its document's stage table or layout table.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, grm_output,
        holds(array.all(parts(O), G =>
              array.all(grm.regions_of_part(G), R =>
                  array.any(grm.documented_regions(kind(O)), D => D == R))))).
evidence := universal.
```

### REQ-GRM-512 — Output vectors are in a fixed order

- **Statement:** `parts`, `keys`, `physics` and `colliders` are ordered, and the same plan and seed give the same
  order.
- **Priority:** must

#### AC-GRM-512.1 — Order is reproducible

- **Criterion:** Two evaluations of the same validated plan and seed give vectors equal element by element in the same
  order, for every kind and every worked set.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [array.map([kind(GrmPlanHeader(Tree(), 1)), kind(GrmPlanHeader(Bush(), 1)), kind(GrmPlanHeader(Grass(), 1)), kind(GrmPlanHeader(Flower(), 1)), kind(GrmPlanHeader(RootSystem(), 1)), kind(GrmPlanHeader(Vine(), 1)), kind(GrmPlanHeader(Rock(), 1)), kind(GrmPlanHeader(TerrainFormation(), 1)), kind(GrmPlanHeader(WaterBody(), 1)), kind(GrmPlanHeader(Building(), 1)), kind(GrmPlanHeader(Prop(), 1)), kind(GrmPlanHeader(FxParticle(), 1)), kind(GrmPlanHeader(FxAtmosphere(), 1))], K => grm.default_plan(K)), array.map(["oak", "bush", "grass_patch", "flower"], N => grm.fixture(N))].
do := [on("run-1", grm.evaluate(P)), on("run-2", grm.evaluate(P))].
expect := [parts(result.value(on("run-1", grm.evaluate(P)))) == parts(result.value(on("run-2", grm.evaluate(P)))),
    keys(result.value(on("run-1", grm.evaluate(P)))) == keys(result.value(on("run-2", grm.evaluate(P)))),
    physics(result.value(on("run-1", grm.evaluate(P)))) == physics(result.value(on("run-2", grm.evaluate(P)))),
    colliders(result.value(on("run-1", grm.evaluate(P)))) == colliders(result.value(on("run-2", grm.evaluate(P))))].
```

### REQ-GRM-513 — Errors are values and outputs are never partial

- **Statement:** A failed evaluation returns an error and no `GrmOutput`. An error in one stage stops the pipeline.
- **Priority:** must

#### AC-GRM-513.1 — Injected failure at each stage

- **Criterion:** Injecting a `GrmDiagnostic` at each stage in turn returns `Err` with that stage's error and no output
  value, for every kind that uses the stage.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, injection_case,
        holds(result.is_ok(grm.evaluate(plan(C)))
              and array.any(grm.stages_used(kind(header(plan(C)))), U => U == stage(diagnostic(C)))
              and severity(diagnostic(C)) == Error())
        => holds((\+ result.is_ok(grm.evaluate_injecting(plan(C), diagnostic(C))))
                 and result.error(grm.evaluate_injecting(plan(C), diagnostic(C))) == diagnostic(C))).
evidence := universal.
```

### REQ-GRM-514 — Family jitter follows the common formula

- **Statement:** Family members vary each field with `jitter > 0` by the formula of 01 §9. A field the user set
  explicitly is not varied.
- **Priority:** must

#### AC-GRM-514.1 — Jitter formula is bit-exact

- **Criterion:** For a fixed member seed, the jittered value equals `clamp(default * (1 + jitter * (2u - 1)), min, max)`
  computed with the same `f64` operations, bit for bit, for every field with `jitter > 0` in every table. A field of
  unit `Count` is then rounded to an integer by round-half-to-even (01 §9) before the clamp, so its value is an integer
  in `[min, max]`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, seed, all(K, grm_kind,
        holds(K \== kind(GrmPlanHeader(Fauna(), 1)))
        => holds(array.all(array.filter(R => jitter(R) > 0.0, grm.param_table(K)), R =>
              array.all([draw_unit_f64(seed.derive(M, str.concat("grm.variant.param.", name(R))), 0)], U =>
                  array.all([default(R) * (1.0 + jitter(R) * (2.0 * U - 1.0))], X =>
                      (unit(R) == Count() or grm.jittered_value(M, R) == f64.clamp(X, min(R), max(R)))
                      and (unit(R) \== Count()
                           or (grm.jittered_value(M, R) == f64.clamp(f64.round_half_even(X), min(R), max(R))
                               and f64.floor(grm.jittered_value(M, R)) == grm.jittered_value(M, R))))))))).
evidence := universal.
```

#### AC-GRM-514.2 — Explicit fields are not jittered

- **Criterion:** A field whose value is marked explicit in the plan keeps its value in every family member, bit
  for bit, for 1000 member seeds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, family_case,
        holds(array.all(grm.explicit_fields(plan(C)), N =>
              grm.field_value(grm.family_member(plan(C), member_seed(C)), N) == grm.field_value(plan(C), N)))).
evidence := sampled(gen.FamilyCase, 1000).
```

### REQ-GRM-515 — Cross-field relations are validated

- **Statement:** Every relation stated in a kind document is checked by validation and violated plans are rejected
  with the error code of the kind document that states the relation (`err:grm.param_relation_violated` unless the document names
  another code, as 06 §4.1 and 06 §1.2 step 6 do).
- **Priority:** must

#### AC-GRM-515.1 — Each stated relation rejects its violating case

- **Criterion:** For each relation listed in 02 §1.3, 03 §1.1, 03 §2.1, 03 §3.1, 04 §1.2, 04 §2.1, 05 §1.2a and §2.1,
  06 §1.2 step 6, 06 §1.3, 06 §4.1, 07 §1.1 and §2.1, a plan that violates exactly that relation (all other fields valid) returns
  the code its document names (`err:grm.param_relation_violated`, or `err:grm.prop_dimension_invalid` for 06 §4.1, or
  `err:grm.footprint_invalid` with `roof_needs_rectangle` for 06 §1.2 step 6), and a plan that satisfies it validates.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, relation_case,
        holds(grm.validate(violating(C)) == Err(expected_code(C))
              and result.is_ok(grm.validate(satisfying(C)))
              and (expected_code(C) \== "grm.footprint_invalid"
                   or result.detail(grm.validate(violating(C)), "reason") == RoofNeedsRectangle()))).
evidence := exhaustive.
```

## Space colonization and trees (02)

### REQ-GRM-516 — Attractor sampling is bounded rejection in the crown volume

- **Statement:** Attractors are sampled by the bounded rejection of 02 §2.2 in the crown volume of 02 §2.1, with at
  most 64 attempts per attractor.
- **Priority:** must

#### AC-GRM-516.1 — Attractors lie in the crown

- **Criterion:** Every accepted attractor satisfies the ellipsoid inequality of 02 §2.1 with `y >= c` (exact in
  `f64` arithmetic with the listed operations), for every shape and for 1000 random tree plans. For `Irregular`, the
  inequality is checked on the horizontal coordinates after the factor `f_k = 1 + 0.2 (2 u_k - 1)` of 02 §2.1, so
  `f_k` lies in `[0.8, 1.2]` and the scaled point is the one accepted or rejected.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, tree_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(array.all([trunk_height_fraction(P) * height_m(P)], C0 =>
              array.all([(height_m(P) - C0) / 2.0], B0 =>
              array.all([C0 + B0], YC =>
              array.all([(crown_shape(P) == Columnar() -> 0.5 * crown_radius_m(P) ; crown_radius_m(P))], AH =>
              array.all([(crown_shape(P) == Umbrella() -> 0.5 * B0 ; B0)], BV =>
                  array.all(array.range(0, array.len(grm.attractors(P))), K =>
                      array.all([(crown_shape(P) == Irregular() -> grm.irregular_factor(P, K) ; 1.0)], F =>
                          array.all([position(array.get(grm.attractors(P), K))], Q =>
                              (x(Q) / (AH * F)) * (x(Q) / (AH * F)) + ((y(Q) - YC) / BV) * ((y(Q) - YC) / BV) + (z(Q) / (AH * F)) * (z(Q) / (AH * F)) =< 1.0
                              and y(Q) >= C0
                              and (crown_shape(P) \== Irregular() or (F >= 0.8 and F =< 1.2)))))))))))).
evidence := sampled(gen.TreePlan, 1000).
```

#### AC-GRM-516.2 — Attempt bound

- **Criterion:** With the draws forced to values outside the unit ball, the 65th attempt is not made and
  `err:grm.attractor_placement_failed` is returned with `{attempts: 64, requested}`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, tree_plan,
        holds(result.is_ok(grm.validate(P)))
        => holds(grm.evaluate_with_draws(P, "grm.tree.skeleton.attractors", array.map(array.range(0, 192), I => 1.0)) == Err("grm.attractor_placement_failed")
                 and result.detail(grm.evaluate_with_draws(P, "grm.tree.skeleton.attractors", array.map(array.range(0, 192), I => 1.0)), "attempts") == 64
                 and result.detail(grm.evaluate_with_draws(P, "grm.tree.skeleton.attractors", array.map(array.range(0, 192), I => 1.0)), "requested") == attractor_count(P))).
evidence := universal.
```

### REQ-GRM-517 — One child per active node per iteration, at distance D

- **Statement:** In each iteration each node with at least one associated attractor creates at most one child, at
  distance `D` from its parent along the growth direction of 02 §3.4, except when a ceiling applies.
- **Priority:** must

#### AC-GRM-517.1 — Growth creates at most one child per node per iteration

- **Criterion:** In every iteration of every run in the test suite, the number of children created by each node is 0
  or 1, and the child is appended after all earlier children in index order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, tree_skeleton,
        holds(array.all(array.filter(I => I + 1 < array.len(grm.growth_snapshots(S)), array.range(0, array.len(grm.growth_snapshots(S)))), I =>
              array.all([array.get(grm.growth_snapshots(S), I)], A =>
              array.all([array.get(grm.growth_snapshots(S), I + 1)], B =>
                  array.all(array.range(0, array.len(A)), J =>
                      children(array.get(A, J)) =< children(array.get(B, J))
                      and children(array.get(B, J)) - children(array.get(A, J)) =< 1)
                  and array.all(array.range(0, array.len(B)), J =>
                      J < array.len(A) or J + 1 >= array.len(B)
                      or option.value(parent(array.get(B, J))) < option.value(parent(array.get(B, J + 1))))))))).
evidence := universal.
```

#### AC-GRM-517.2 — Edge length is D

- **Criterion:** For tree and bush kernels (no ceiling), every edge's length equals `segment_length_m` within
  `1e-9 m`.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, grm_plan,
        holds((kind(header(P)) == kind(GrmPlanHeader(Tree(), 1)) or kind(header(P)) == kind(GrmPlanHeader(Bush(), 1))) and result.is_ok(grm.evaluate(P)))
        => holds(array.all([nodes(grm.skeleton(P))], Ns =>
              array.all(array.range(0, array.len(Ns)), J =>
                  option.is_none(parent(array.get(Ns, J)))
                  or f64.abs(v3.distance(position(array.get(Ns, J)), position(array.get(Ns, option.value(parent(array.get(Ns, J))))))
                             - grm.field_value(P, "segment_length_m")) =< 1.0e-9)))).
evidence := universal.
```

### REQ-GRM-518 — Attractors are removed strictly inside the kill distance

- **Statement:** An attractor is removed in step 3 of an iteration if and only if some node lies strictly closer than
  `kill_distance_m`.
- **Priority:** must

#### AC-GRM-518.1 — Strict inequality at the boundary

- **Criterion:** An attractor at distance exactly `d_k` from the only node survives the iteration; one at distance
  `d_k - 1e-12` is removed.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Pr, colonization_params,
        holds(0.0 < kill_distance(Pr) and kill_distance(Pr) < influence_distance(Pr) and segment_length(Pr) =< kill_distance(Pr))
        => holds(array.len(grm.registration_kills(Pr, GrowthNode(v3.zero(), None(), 0, 0, false),
                     [Attractor(v3.make(kill_distance(Pr), 0.0, 0.0), true, None(), 0.0)])) == 0
                 and array.len(grm.registration_kills(Pr, GrowthNode(v3.zero(), None(), 0, 0, false),
                     [Attractor(v3.make(kill_distance(Pr) - 1.0e-12, 0.0, 0.0), true, None(), 0.0)])) == 1)).
evidence := universal.
```

### REQ-GRM-519 — Termination follows the order of 02 §3.5

- **Statement:** The kernel stops with the first termination rule that holds, in the order of 02 §3.5.
- **Priority:** must

#### AC-GRM-519.1 — Each termination value is reachable and exclusive

- **Criterion:** Fixtures exist that end in `Exhausted`, `Stalled`, `NodeCap` and `IterationCap`, and a root fixture ends in `Stalled` at iteration 1 with
  collars only (04 §1.4), and for each
  fixture the returned value equals the first rule of §3.5 that holds at termination; the `BudgetExceeded` path
  returns `err:grm.budget_exceeded` and no skeleton.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(termination(result.value(grm.kernel(grm.fixture("kernel-exhausted")))) == Exhausted()
        and termination(result.value(grm.kernel(grm.fixture("kernel-stalled")))) == Stalled()
        and termination(result.value(grm.kernel(grm.fixture("kernel-node-cap")))) == NodeCap()
        and termination(result.value(grm.kernel(grm.fixture("kernel-iteration-cap")))) == IterationCap()
        and termination(result.value(grm.kernel(grm.fixture("root-collars-only")))) == Stalled()
        and iterations_run(result.value(grm.kernel(grm.fixture("root-collars-only")))) == 1
        and array.all(nodes(result.value(grm.kernel(grm.fixture("root-collars-only")))), N => option.is_none(parent(N)))
        and array.all(["kernel-exhausted", "kernel-stalled", "kernel-node-cap", "kernel-iteration-cap", "root-collars-only"], F =>
              array.all([result.value(grm.kernel(grm.fixture(F)))], S =>
              array.all([grm.growth_snapshots(S)], G =>
                  termination(S) == ( unreached(S) == 0 -> Exhausted()
                                    ; array.len(array.get(G, array.len(G) - 1)) == array.len(array.get(G, array.len(G) - 2)) -> Stalled()
                                    ; array.len(nodes(S)) == limit.grm_kernel_node_ceiling -> NodeCap()
                                    ; IterationCap() ))))
        and grm.kernel(grm.fixture("kernel-budget-exceeded")) == Err("grm.budget_exceeded")).
evidence := concrete.
```

### REQ-GRM-520 — Trunk pre-growth creates the specified nodes

- **Statement:** The trunk pre-growth of 02 §3.3 creates `k = ceil(c / D)` nodes above the root along `+Y`, each
  marked `fixed`, and the top node lies at height `k * D >= c`.
- **Priority:** must

#### AC-GRM-520.1 — Pre-growth count and placement

- **Criterion:** For 1000 random trees, the first `k` nodes after the root have positions `(0, j * D, 0)` for
  `j = 1 .. k` (exact), `fixed == true`, and `k * D >= c` with `(k - 1) * D < c` (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, tree_plan,
        holds(result.is_ok(grm.evaluate(P)))
        => holds(array.all([grm.skeleton(P)], S =>
              array.all([array.count(array.range(0, array.len(nodes(S))), J => J > 0 and fixed(array.get(nodes(S), J)))], K =>
                  f64.of_int(K) * segment_length_m(P) >= trunk_height_fraction(P) * height_m(P)
                  and f64.of_int(K - 1) * segment_length_m(P) < trunk_height_fraction(P) * height_m(P)
                  and array.all(array.range(1, K + 1), J =>
                      position(array.get(nodes(S), J)) == v3.make(0.0, f64.of_int(J) * segment_length_m(P), 0.0)
                      and fixed(array.get(nodes(S), J)) == true))))).
evidence := sampled(gen.TreePlan, 1000).
```

### REQ-GRM-521 — Pipe-model radii with the taper direction of 02 §4

- **Statement:** Radii follow `r(n) = t` at a leaf and `r(n) = max(t, S / rho)` at a node with children, processed from the tips,
  then scaled so the root has the base radius and every leaf keeps `t` exactly. For `pipe_exponent == 2` the stage uses `r * r` and `sqrt` and never calls `pow`.
- **Priority:** must

#### AC-GRM-521.1 — Exponent 2 is exact and avoids pow

- **Criterion:** For `pipe_exponent = 2` the radii equal the golden fixture bit for bit. A static-analysis check
  confirms that the `alpha == 2` branch of the Radii stage contains no call to `pow`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(pipe_exponent(plan(grm.golden("TEST-GRM-521"))) == 2.0
        and grm.radii(plan(grm.golden("TEST-GRM-521"))) == radii(grm.golden("TEST-GRM-521")))
    & holds(static.uses("eidovra-synth/grammars Radii stage, branch alpha == 2", "pow") == 0).
evidence := [concrete, static("the alpha == 2 branch of the Radii stage of 02 section 4")].
```

#### AC-GRM-521.2 — Other exponents match the libm form

- **Criterion:** For `pipe_exponent` in `{2.5, 3.0}`, each radius equals the `pow` form of 02 §4 within a relative
  tolerance of `1e-12`.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, tree_plan,
        holds((pipe_exponent(P) == 2.5 or pipe_exponent(P) == 3.0) and result.is_ok(grm.evaluate(P)))
        => holds(array.all(array.range(0, array.len(grm.radii(P))), J =>
              f64.abs(array.get(grm.radii(P), J) - array.get(grm.radii_pow_form(P), J))
              =< 1.0e-12 * f64.abs(array.get(grm.radii_pow_form(P), J))))).
evidence := universal.
```

### REQ-GRM-522 — Chains cover every edge exactly once and split at the limit

- **Statement:** Chains partition the edges of the skeleton; junctions and split cut nodes are the only shared nodes;
  each chain has at most `MAX_CHAIN_SEGMENTS` edges and a depth that follows 02 §5.1.
- **Priority:** must

#### AC-GRM-522.1 — Edge partition and depth rule

- **Criterion:** For 1000 random skeletons, every edge belongs to exactly one chain (counting split pieces), every
  chain has `1 <= edges <= 256`, the trunk chain has depth 0, and every other chain has depth `parent depth + 1`
  unless it is a split continuation.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, tree_skeleton,
        holds(array.all(array.range(0, array.len(nodes(S))), J =>
                  option.is_none(parent(array.get(nodes(S), J)))
                  or array.count(grm.chains(S), C =>
                         array.any(array.range(0, array.len(nodes(C)) - 1), I =>
                             array.get(nodes(C), I) == option.value(parent(array.get(nodes(S), J)))
                             and array.get(nodes(C), I + 1) == J)) == 1)
              and array.all(grm.chains(S), C =>
                  1 =< array.len(nodes(C)) - 1 and array.len(nodes(C)) - 1 =< limit.grm_max_chain_segments)
              and array.all(grm.chains(S), C => is_trunk(C) == false or depth(C) == 0)
              and array.all(grm.chains(S), C =>
                  is_trunk(C) or option.is_none(parent_chain(C))
                  or (children(array.get(nodes(S), array.get(nodes(C), 0))) == 1
                      and depth(C) == depth(array.get(grm.chains(S), option.value(parent_chain(C)))))
                  or (children(array.get(nodes(S), array.get(nodes(C), 0))) \== 1
                      and depth(C) == depth(array.get(grm.chains(S), option.value(parent_chain(C)))) + 1)))).
evidence := sampled(gen.TreeSkeleton, 1000).
```

### REQ-GRM-523 — Trunk and branch keys and regions

- **Statement:** Chains are keyed and assigned regions by the table of 02 §5.2.
- **Priority:** must

#### AC-GRM-523.1 — Keys and regions match the table

- **Criterion:** For each tree in the property sample, a chain with `is_trunk` has key `trunk.base` and region
  `BarkTrunk`, a depth-1 chain has key `branch.primary`, and a depth-2 chain has `branch.secondary`; a depth-3-or-deeper
  chain has `branch.twig`; the region of a depth-1 chain is `BarkTrunk` when its start radius is at least half of
  `trunk_radius_base_m`, otherwise `BarkBranch`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, tree_plan,
        holds(result.is_ok(grm.evaluate(P)))
        => holds(array.all([grm.chains(grm.skeleton(P))], CH =>
              array.all([result.value(grm.evaluate(P))], O =>
                  array.all(array.range(0, array.len(CH)), I =>
                      array.all([array.get(CH, I)], C =>
                          (is_trunk(C) == false
                           or (key(array.get(keys(O), I)) == "trunk.base" and material(array.get(parts(O), I)) == Some(BarkTrunk())))
                          and (depth(C) \== 1 or key(array.get(keys(O), I)) == "branch.primary")
                          and (depth(C) \== 2 or key(array.get(keys(O), I)) == "branch.secondary")
                          and (depth(C) < 3 or key(array.get(keys(O), I)) == "branch.twig")
                          and (depth(C) \== 1
                               or (array.get(grm.radii(P), array.get(nodes(C), 0)) >= 0.5 * trunk_radius_base_m(P)
                                   and material(array.get(parts(O), I)) == Some(BarkTrunk()))
                               or (array.get(grm.radii(P), array.get(nodes(C), 0)) < 0.5 * trunk_radius_base_m(P)
                                   and material(array.get(parts(O), I)) == Some(BarkBranch()))))))))).
evidence := universal.
```

### REQ-GRM-524 — Foliage clusters do not move when density changes

- **Statement:** Raising `leaf_density` adds clusters and never moves or resizes an existing cluster (02 §6).
- **Priority:** must

#### AC-GRM-524.1 — Monotone cluster set

- **Criterion:** For a tree, with `leaf_density` raised from `d_1` to `d_2 >= d_1`, every cluster present at `d_1` is
  present at `d_2` with the same centre and size, bit for bit.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, field_change_case,
        holds(field(C) == "leaf_density" and kind(header(plan(C))) == kind(GrmPlanHeader(Tree(), 1))
              and grm.field_value(plan(C), "leaf_density") =< value(C)
              and result.is_ok(grm.evaluate(plan(C)))
              and result.is_ok(grm.evaluate(grm.with_field(plan(C), "leaf_density", value(C)))))
        => holds(array.all(grm.parts_with_key(result.value(grm.evaluate(plan(C))), "leaf.cluster"), G1 =>
              array.any(grm.parts_with_key(result.value(grm.evaluate(grm.with_field(plan(C), "leaf_density", value(C)))), "leaf.cluster"), G2 =>
                  position(G2) == position(G1) and size(G2) == size(G1))))).
evidence := universal.
```

### REQ-GRM-525 — Tree output contents and order

- **Statement:** A tree's parts are the chain polylines in chain order followed by the cluster points in node order,
  and the output carries physics, colliders and wind as 02 §7 states.
- **Priority:** must

#### AC-GRM-525.1 — Part order

- **Criterion:** For every tree output, the part sequence is all `Polyline` chain parts in the order of 02 §5.1,
  then all `Point` cluster parts in ascending node index, with no other part kinds.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, tree_plan,
        holds(result.is_ok(grm.evaluate(P)))
        => holds(array.all([parts(result.value(grm.evaluate(P)))], Ps =>
              array.all(array.range(0, array.len(Ps)), I =>
                  (enum.variant(geometry(array.get(Ps, I))) == "Polyline" or enum.variant(geometry(array.get(Ps, I))) == "Point")
                  and (I + 1 >= array.len(Ps)
                       or enum.variant(geometry(array.get(Ps, I))) \== "Point"
                       or enum.variant(geometry(array.get(Ps, I + 1))) == "Point")
                  and (I + 1 >= array.len(Ps)
                       or enum.variant(geometry(array.get(Ps, I))) \== enum.variant(geometry(array.get(Ps, I + 1)))
                       or grm.part_source_index(P, I) < grm.part_source_index(P, I + 1)))))).
evidence := universal.
```

## Invariants (kernel and output)

### INV-GRM-502 — No dangling part references

- **Statement:** Every `PartRef` in `keys[i].parent` indexes a part of the same output.
- **Verification:** property

```formal
statement := all(O, grm_output,
        holds(array.all(keys(O), R =>
              option.is_none(parent(R))
              or array.any(array.range(0, array.len(parts(O))), I => parent(R) == Some(PartRef(I)))))).
evidence := universal.
```

### INV-GRM-510 — Skeleton topology

- **Statement:** In a skeleton the parent index of every non-root node is strictly smaller than its own index, only the
  root has no parent, and each node's `children` count equals the number of nodes whose parent it is.
- **Verification:** property

```formal
statement := all(S, tree_skeleton,
        holds(option.is_none(parent(array.get(nodes(S), 0)))
              and array.all(array.range(0, array.len(nodes(S))), J =>
                  (option.is_none(parent(array.get(nodes(S), J)))) == (depth(array.get(nodes(S), J)) == 0)
                  and (option.is_none(parent(array.get(nodes(S), J))) or option.value(parent(array.get(nodes(S), J))) < J)
                  and children(array.get(nodes(S), J)) == array.count(nodes(S), M => parent(M) == Some(J))))).
evidence := universal.
```

### INV-GRM-511 — Node count bound

- **Statement:** A skeleton never contains more than `KERNEL_NODE_CEILING` nodes.
- **Verification:** property

```formal
statement := all(S, tree_skeleton, holds(array.len(nodes(S)) =< limit.grm_kernel_node_ceiling)).
evidence := universal.
```

### INV-GRM-512 — Radii are finite, bounded below and anchored at the root

- **Statement:** After the base scale, every radius is finite and at least `tip_radius_m`. For a tree, the trunk root radius
  equals `trunk_radius_base_m`. For a bush, the largest stem-root radius equals `stem_radius_base_m` and every stem-root radius is
  at most that value (03 §1.4). For a root system, the largest collar radius equals `collar_radius_m`.
- **Verification:** property

```formal
statement := all(P, grm_plan,
        holds((kind(header(P)) == kind(GrmPlanHeader(Tree(), 1)) or kind(header(P)) == kind(GrmPlanHeader(Bush(), 1)) or kind(header(P)) == kind(GrmPlanHeader(RootSystem(), 1))) and result.is_ok(grm.evaluate(P)))
        => holds(array.all(grm.radii(P), R => f64.finite(R) and R >= grm.field_value(P, "tip_radius_m"))
                 and (kind(header(P)) \== kind(GrmPlanHeader(Tree(), 1)) or array.get(grm.radii(P), 0) == grm.field_value(P, "trunk_radius_base_m"))
                 and array.all([array.filter(J => option.is_none(parent(array.get(nodes(grm.skeleton(P)), J))), array.range(0, array.len(nodes(grm.skeleton(P)))))], Rs =>
                       (kind(header(P)) \== kind(GrmPlanHeader(Bush(), 1))
                        or (array.any(Rs, J => array.get(grm.radii(P), J) == grm.field_value(P, "stem_radius_base_m"))
                            and array.all(Rs, J => array.get(grm.radii(P), J) =< grm.field_value(P, "stem_radius_base_m"))))
                       and (kind(header(P)) \== kind(GrmPlanHeader(RootSystem(), 1))
                            or (array.any(Rs, J => array.get(grm.radii(P), J) == grm.field_value(P, "collar_radius_m"))
                                and array.all(Rs, J => array.get(grm.radii(P), J) =< grm.field_value(P, "collar_radius_m"))))))).
evidence := universal.
```

### INV-GRM-513 — Radii do not shrink toward the root

- **Statement:** For every edge `(parent, child)` of a skeleton, `r(parent) >= r(child)` after the base scale.
- **Verification:** property

```formal
statement := all(P, grm_plan,
        holds((kind(header(P)) == kind(GrmPlanHeader(Tree(), 1)) or kind(header(P)) == kind(GrmPlanHeader(Bush(), 1)) or kind(header(P)) == kind(GrmPlanHeader(RootSystem(), 1))) and result.is_ok(grm.evaluate(P)))
        => holds(array.all([nodes(grm.skeleton(P))], Ns =>
              array.all(array.range(0, array.len(Ns)), J =>
                  option.is_none(parent(array.get(Ns, J)))
                  or array.get(grm.radii(P), option.value(parent(array.get(Ns, J)))) >= array.get(grm.radii(P), J))))).
evidence := universal.
```
