# Property catalogue per subsystem

Owner: VER. Subsystem index: [index.md](index.md). The catalogue lists the correctness properties
that every subsystem's tests must check, one acceptance criterion per property. The owner of a
subsystem writes the property test in its own crate and names the criterion in its `TEST-<CODE>-NNN`
entry (`Verifies: AC-VER-0NN.n`). The owner adds its own, more specific criteria in its own
requirements; this catalogue is the floor, not the whole. Each criterion below names its owner in its
title.

Property families, from the brief:

- **Totality**: a function returns a value or a typed error for every input in its domain.
- **Algebra**: an identity, inverse or idempotence holds.
- **Equivalence**: two implementations of one function agree.
- **Conservation**: a quantity is preserved by an operation.
- **Locality and independence**: a change to one input leaves unrelated outputs unchanged.
- **Round trip**: serialisation or conversion is inverted exactly.

Tolerances are the defaults of [numerics.md](numerics.md) §2.1 unless the owner's criterion states a
tighter bound. Every generated input of a criterion of this file is drawn by the stream rule of
[property-exhaustive.md](property-exhaustive.md) §1 rule 7, with the case index as the draw index. The case count of each criterion is the one of its class in the sample-count table of
property-exhaustive.md §1 (default 64 routine and 10 000 heavy; the named exceptions are AC-VER-004.4,
AC-VER-004.6 and AC-VER-021.6), unless a criterion says it is an exhaustive or sampled domain.

## 1. Foundation subsystems

### REQ-VER-020 — Foundation properties hold for the core and its persistence

- **Statement:** The core transition, identity, seed, reference, history, persistence, merge, migration, garbage collection, store degradation and capability properties of this file hold for every generated input in their domain.
- **Priority:** must

#### AC-VER-020.1 — Transition returns and failed transitions keep the state (owner ARCH)

- **Criterion:** For 10 000 generated (state, envelope) pairs (heavy tier; 64 in the routine tier), `transition` returns `Ok` or `Err` without panic, and on `Err` the `state_hash` before and after the call are equal, in 100 % of pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, state_envelope_pair,
        holds((\+ arch.panics(arch.transition(state(P), envelope(P)))))
        & (holds(ver.err_code(arch.transition(state(P), envelope(P))) \== None())
            => holds(state_hash(ver.input_state_after_call(state(P), envelope(P))) == state_hash(state(P)))))
    & all(P, state_envelope_pair,
        holds((\+ arch.panics(arch.transition(state(P), envelope(P)))))
        & (holds(ver.err_code(arch.transition(state(P), envelope(P))) \== None())
            => holds(state_hash(ver.input_state_after_call(state(P), envelope(P))) == state_hash(state(P))))).
evidence := [sampled(gen.StateEnvelopePair, 10000), sampled(gen.StateEnvelopePair, 64)].
```

#### AC-VER-020.2 — Dry run equals execute (owner ARCH)

- **Criterion:** For 10 000 generated envelopes that succeed under `Execute` (64 in the routine tier), the state and the effect descriptions under `DryRun` equal those under `Execute` in canonical encoding, and no effect runner is called, in 100 % of envelopes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, command_envelope,
        holds(ver.err_code(ver.run_mode(E, Execute())) == None())
        => holds(canonical_bytes(ver.run_mode(E, DryRun())) == canonical_bytes(ver.run_mode(E, Execute()))
                 and ver.effect_runner_calls(E, DryRun()) == 0))
    & all(E, command_envelope,
        holds(ver.err_code(ver.run_mode(E, Execute())) == None())
        => holds(canonical_bytes(ver.run_mode(E, DryRun())) == canonical_bytes(ver.run_mode(E, Execute()))
                 and ver.effect_runner_calls(E, DryRun()) == 0)).
evidence := [sampled(gen.SucceedingEnvelope, 10000), sampled(gen.SucceedingEnvelope, 64)].
```

#### AC-VER-020.3 — Transactions are atomic (owner ARCH)

- **Criterion:** For 10 000 generated transactions of length 1 to 50 with one failing command at a generated index (64 in the routine tier), the `state_hash` after the call equals the hash before, and the error path begins with the failing index, in 100 % of transactions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, txn_case,
        holds(1 =< array.len(ver.txn_commands(T)) and array.len(ver.txn_commands(T)) =< 50
              and 0 =< failing_index(T) and failing_index(T) < array.len(ver.txn_commands(T)))
        => holds(state_hash(ver.input_state_after_call(ver.txn_state(T), ver.transaction_envelope(ver.txn_commands(T)))) == state_hash(ver.txn_state(T))
                 and array.at(path(txn.first_error(ver.txn_state(T), ver.txn_commands(T))), 0) == Index(failing_index(T))))
    & all(T, txn_case,
        holds(1 =< array.len(ver.txn_commands(T)) and array.len(ver.txn_commands(T)) =< 50
              and 0 =< failing_index(T) and failing_index(T) < array.len(ver.txn_commands(T)))
        => holds(state_hash(ver.input_state_after_call(ver.txn_state(T), ver.transaction_envelope(ver.txn_commands(T)))) == state_hash(ver.txn_state(T))
                 and array.at(path(txn.first_error(ver.txn_state(T), ver.txn_commands(T))), 0) == Index(failing_index(T)))).
evidence := [sampled(gen.TxnApply, 10000), sampled(gen.TxnApply, 64)].
```

#### AC-VER-020.4 — Canonical encodings are one-to-one (owner DATA)

- **Criterion:** For every type with a canonical encoding in the data model, `enc(dec(b)) == b` for every `b` that the decoder accepts among 10 000 generated byte strings. The generator is this rule: case `i` draws from `stream_seed("test:" + test path)` with draw index `i` (property-exhaustive.md §1 rule 7); for even `i` the string is the canonical encoding of a generated value with one byte replaced by a drawn byte at a drawn position, and for odd `i` it is a drawn byte string of length 0 to 256. The accepted subset is counted and reported, and the seed corpus of `fuzz_canonical_decode` is added to the set. Also `dec(enc(x)) == x` for 10 000 generated values, in 100 % of accepted and generated cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [data.canonical_types(), generated(10000, gen.CanonicalDecodeInput), rule(even_index, canonical_encoding_with_one_byte_replaced_at_drawn_position), rule(odd_index, drawn_bytes(0, 256)),
          fuzz.seed_corpus("fuzz_canonical_decode"), generated(10000, gen.CanonicalValue)].
forward := [data.decode(T, B)].
backward := [data.encode(T, V)].
samples := 10000.
expect := [all(T, str, all(I, u64, array.contains(data.canonical_types(), T) and 0 =< I and I < 10000 and data.accepts(T, ver.input_bytes(T, I))
               => data.encode(T, data.decode(T, ver.input_bytes(T, I))) == ver.input_bytes(T, I))),
           all(T, str, all(I, u64, array.contains(data.canonical_types(), T) and 0 =< I and I < 10000
               => data.decode(T, data.encode(T, ver.generated_value(T, I))) == ver.generated_value(T, I))),
           all(T, str, array.contains(data.canonical_types(), T) => ver.reported_accepted_count(T) == ver.accepted_count(T))].
```

#### AC-VER-020.5 — Identifier text is a bijection on its accepted strings (owner DATA)

- **Criterion:** For 100 000 generated identifiers (drawn by property-exhaustive.md §1 rule 7), the text form parses to the same identifier and formats back to the same string. The mutation set has 100 000 strings, one per generated identifier text `i`: a drawn position of the text is replaced by the character at a drawn index of `{a, I, L, O, U, _, -, 0, z}`. For every string of the set that the parser accepts, formatting the parsed identifier gives the string back; every string the parser rejects is recorded with its rejection; and formatting never produces a string that the parser rejects. Zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, data.id, all(T, data.id_text,
            holds(T == data.format_id(I))
            => holds(data.parse_id(T) == Ok(I) and data.format_id(ver.ok_value(data.parse_id(T))) == T)))
    & all(M, data.id_text,
            (holds(ver.err_code(data.parse_id(M)) == None()) => holds(data.format_id(ver.ok_value(data.parse_id(M))) == M))
            & (holds(ver.err_code(data.parse_id(M)) \== None()) => holds(ver.recorded_rejection(M) == ver.err_code(data.parse_id(M))))).
evidence := [sampled(gen.Identifier, 100000), sampled(gen.MutatedIdText, 100000)].
```

#### AC-VER-020.6 — Deleting an entity leaves no dangling reference (owner DATA)

- **Criterion:** For 10 000 generated documents and one generated deletion each, after the deletion the validator reports zero dangling references, and every reference field's policy (cascade, nullify, or reject) is applied as its definition states, in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_and_deletion_case,
        holds(array.len(validate.dangling_references(ver.document_after_deletion(C))) == 0)
        & all(I, u64, holds(0 =< I and I < array.len(ver.reference_fields_to_deleted(C)))
            => holds(ver.applied_policy(C, array.at(ver.reference_fields_to_deleted(C), I)) == data.reference_policy(array.at(ver.reference_fields_to_deleted(C), I))))).
evidence := sampled(gen.DocumentAndDeletion, 10000).
```

#### AC-VER-020.7 — Seeded streams are independent (owner ARCH)

- **Criterion:** For 1 000 generated seeds and stream keys, `Seed::derive(key)` gives the same seed when it is called again with the same key and seed (a seed is a stateless value, ADR-0012), and the draws of a seed derived with key `k` are equal to the draws of the same seed derived with key `k` after a derivation with a second, unrelated key `k2`; and `derive` with two distinct keys gives distinct seeds in 100 % of pairs with zero collisions in the sample.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, seed_stream_case,
        holds(ver.derive_called_again(seed(C), key(C)) == seed.derive(seed(C), key(C))
              and ver.draws_after_derivation_with(seed(C), key(C), other_key(C)) == ver.draws(seed(C), key(C)))
        & (holds(key(C) \== other_key(C)) => holds(seed.derive(seed(C), key(C)) \== seed.derive(seed(C), other_key(C))))).
evidence := sampled(gen.SeedStreamCase, 1000).
```

#### AC-VER-020.8 — Revisions group top-level changes (owner PER)

- **Criterion:** For 10 000 generated sequences of top-level commands with a mix of successful and failing commands, the history contains exactly one revision per successful top-level command that changes the project, and none for failed or project-neutral commands (REQ-PER-030, REQ-PER-031), in 100 % of sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, top_level_command_sequence, all(I, u64,
        holds(0 =< I and I < array.len(commands(S)))
        => holds(( ver.command_succeeds(S, I) and ver.command_changes_project(S, I) -> ver.revisions_added_by(S, I) == 1 ; ver.revisions_added_by(S, I) == 0 ))))
    & all(S, top_level_command_sequence,
        holds(array.len(ver.history_revisions(S)) == ver.successful_project_changing_command_count(S))).
evidence := [sampled(gen.CommandSequence, 10000), sampled(gen.CommandSequence, 10000)].
```

#### AC-VER-020.9 — Stored objects are verified on read (owner PER)

- **Criterion:** For 10 000 generated object records, and for each record 1 000 sampled byte positions of that record, flipping the one byte at the position makes the reader reject the record with a checksum or hash error, `Err(err:store.corrupt)` (persistence/errors.md: a record or object that failed its checksum; persistence/object-model.md section 3.1: bytes that do not hash to the object's name), in 100 % of the flips.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ver.object_record_case,
        holds(array.all(positions(C), P => per.read_object(ver.byte_flipped(record(C), P)) == Err("store.corrupt")))).
evidence := sampled(gen.ObjectRecordCase(1000), 10000).
```

#### AC-VER-020.10 — A three-way merge never resolves a conflict silently (owner PER)

- **Criterion:** For 10 000 generated three-way merges of `(base, ours, theirs)` project states: a field changed on exactly one side takes that side's value; a field changed identically on both sides takes that value once; a field changed differently on both sides is reported as a conflict (REQ-PER-063, REQ-PER-082) and its value is not chosen by the merge. The count of silent resolutions is zero in 100 % of merges, and merging a state with itself leaves it unchanged: `merge(base, X, X) == X` for `X` equal to `ours` and for `X` equal to `theirs` (idempotence).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ver.merge_case,
        holds(array.all(field_keys(C), K =>
              ( per.value_at(ours(C), K) \== per.value_at(base(C), K) and per.value_at(theirs(C), K) == per.value_at(base(C), K)
                  -> per.merge_value(base(C), ours(C), theirs(C), K) == per.value_at(ours(C), K)
              ; per.value_at(theirs(C), K) \== per.value_at(base(C), K) and per.value_at(ours(C), K) == per.value_at(base(C), K)
                  -> per.merge_value(base(C), ours(C), theirs(C), K) == per.value_at(theirs(C), K)
              ; per.value_at(ours(C), K) == per.value_at(theirs(C), K) and per.value_at(ours(C), K) \== per.value_at(base(C), K)
                  -> per.merge_value(base(C), ours(C), theirs(C), K) == per.value_at(ours(C), K)
              ; per.value_at(ours(C), K) \== per.value_at(base(C), K) and per.value_at(theirs(C), K) \== per.value_at(base(C), K)
                  -> array.contains(per.merge_conflict_keys(base(C), ours(C), theirs(C)), K)
                     and per.merge_value(base(C), ours(C), theirs(C), K) == None()
              ; true ))
              and per.merge(base(C), ours(C), ours(C)) == Ok(ours(C))
              and per.merge(base(C), theirs(C), theirs(C)) == Ok(theirs(C)))).
evidence := sampled(gen.MergeCase, 10000).
```

#### AC-VER-020.11 — Migration chains preserve values (owner PER)

- **Criterion:** For every stored schema version `v` below the current version and 10 000 generated objects at `v`, decoding through the migration chain `v → v+1 → … → current` gives the same logical value as decoding the same logical value written directly at the current version, and applying the chain to a current-version object is the identity, in 100 % of objects (REQ-PER-095).
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, data.stale_schema_version, all(O, ver.versioned_object,
        holds(data.decode_through_chain(O, V) == data.decode_at_current(ver.logical_value_of(O))
              and data.apply_chain(data.decode_through_chain(O, V)) == data.decode_through_chain(O, V)))).
evidence := sampled_each(gen.ObjectAtVersion, 10000).
```

#### AC-VER-020.12 — Garbage collection keeps exactly the reachable set (owner PER)

- **Criterion:** For 1 000 generated stores with generated reference graphs, the set of objects retained after compaction equals the set reachable from the refs, with zero retained unreachable objects and zero lost reachable objects, and every reachable object keeps its bytes (REQ-PER-091, REQ-PER-092), in 100 % of stores.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, store_with_reference_graph,
        holds(array.sort(ver.retained_after_compaction(S)) == array.sort(ver.reachable_from_refs(S)))
        & all(O, id(object), holds(array.contains(ver.reachable_from_refs(S), O))
            => holds(ver.object_bytes_after_compaction(S, O) == ver.object_bytes_before_compaction(S, O)))).
evidence := sampled(gen.Store, 1000).
```

#### AC-VER-020.13 — A failed store write degrades the project and refuses writes (owner PER)

- **Criterion:** For 1 000 seeded append, sync or copy failures injected into a store, the project is marked degraded, and every write command after the failure returns `err:project.degraded` with the state unchanged, in 100 % of injected failures; no write after the failure reaches the store (REQ-PER-023, ADR-0859).
- **Verification:** property
- **Class:** exact

```formal
statement := all(F, injected_store_failure,
        holds(ver.project_is_degraded(ver.state_after_failure(F)))
        & all(I, u64, holds(0 =< I and I < array.len(ver.write_commands_after(F)))
            => holds(arch.transition(ver.state_after_failure(F), array.at(ver.write_commands_after(F), I)) == Err("project.degraded")
                     and state_hash(ver.input_state_after_call(ver.state_after_failure(F), array.at(ver.write_commands_after(F), I))) == state_hash(ver.state_after_failure(F))))
        & holds(ver.store_writes_after_failure(F) == 0)).
evidence := sampled(gen.InjectedFailure, 1000).
```

#### AC-VER-020.14 — A denied command changes nothing (owner SEC)

- **Criterion:** For 10 000 generated (state, envelope) pairs whose actor lacks the capability of the command, `transition` returns `Err` with `err:permission.denied` and the `state_hash` is unchanged, in 100 % of pairs (INV-SEC-001).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, state_envelope_pair,
        holds((\+ sec.has_capability(actor(envelope(P)), sec.capability_of(command(envelope(P))))))
        => holds(arch.transition(state(P), envelope(P)) == Err("permission.denied")
                 and state_hash(ver.input_state_after_call(state(P), envelope(P))) == state_hash(state(P)))).
evidence := sampled(gen.DeniedStateEnvelopePair, 10000).
```

## 2. Domain subsystems

### REQ-VER-021 — Domain properties hold for the authoring, rigging, animation, environment, rendering, physics and export subsystems

- **Statement:** The domain properties of this file hold for every generated input in their domain, using the classes and tolerances of numerics.md, and the families of the brief (totality, algebra, equivalence, conservation, locality, round trip) each have at least one criterion for every subsystem whose correctness the specification makes critical.
- **Priority:** must

#### AC-VER-021.1 — Opaque source replaces and transparent source leaves the destination (owner RAS)

- **Criterion:** For every `BlendMode` variant used by the normal compositing operation, an opaque source pixel (alpha 255) composited over any destination gives the source colour in the normal mode, and a fully transparent source (alpha 0) gives the destination, in 100 % of the 65 536 destination and source pairs of the exhaustive domain of `(u8, u8)`, run in the heavy tier per the table of property-exhaustive.md §2.2.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(M, blend_mode, all(D, u64, all(S, u64,
        holds(array.contains(raster.normal_blend_modes(), M) and 0 =< D and D =< 255 and 0 =< S and S =< 255)
        => holds(raster.composite_channel(M, S, 255, D) == S and raster.composite_channel(M, S, 0, D) == D)))).
evidence := exhaustive.
```

#### AC-VER-021.2 — Transform inverse and unit quaternions (owner GEO)

- **Criterion:** For 10 000 generated transforms (non-degenerate scale; 64 in the routine tier), `T ∘ T⁻¹` applied to 100 random points returns each point within `TOL_IDENTITY`, and every generated rotation quaternion after normalisation has `| |q| − 1 | <= 1e-12`, in 100 % of cases.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(T, transform,
        holds(transform.scale_is_non_degenerate(T))
        => (all(I, u64, holds(0 =< I and I < 100)
                => holds(ver.vec3_within(transform.apply_point(transform.compose(T, transform.inverse(T)), ver.random_point(T, I)), ver.random_point(T, I), ver.tol_identity())))
            & holds(f64.abs(f64.sqrt(quat.dot(quat.normalize(transform.rotation(T)), quat.normalize(transform.rotation(T)))) - 1.0) =< 1.0e-12)))
    & all(T, transform,
        holds(transform.scale_is_non_degenerate(T))
        => (all(I, u64, holds(0 =< I and I < 100)
                => holds(ver.vec3_within(transform.apply_point(transform.compose(T, transform.inverse(T)), ver.random_point(T, I)), ver.random_point(T, I), ver.tol_identity())))
            & holds(f64.abs(f64.sqrt(quat.dot(quat.normalize(transform.rotation(T)), quat.normalize(transform.rotation(T)))) - 1.0) =< 1.0e-12))).
evidence := [sampled(gen.Transform, 10000), sampled(gen.Transform, 64)].
```

#### AC-VER-021.3 — Solved reachable IK reaches its target (owner RIG)

- **Criterion:** For 10 000 generated chains of 2 to 6 bones with a target within reach, the solver's end effector is within `TOL_SOLVER` of the target in 100 % of cases; for a target beyond reach the solver returns the full-extension pose with no error, and the effector lies on the line from the chain root to the target within `TOL_SOLVER`, in 100 % of such cases.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, ik_case,
        holds(2 =< array.len(bones(C)) and array.len(bones(C)) =< 6)
        => ((holds(ver.target_within_reach(C))
                => holds(within(ver.distance(ver.effector_position(ik.solve(C)), target(C)), 0.0, ver.tol_solver())))
            & (holds((\+ ver.target_within_reach(C)))
                => holds(ver.err_code(ik.solve(C)) == None()
                         and ver.pose_of(ik.solve(C)) == ver.full_extension_pose(C)
                         and within(ver.distance_to_line(ver.effector_position(ik.solve(C)), root_position(C), target(C)), 0.0, ver.tol_solver()))))).
evidence := sampled(gen.IkCase, 10000).
```

#### AC-VER-021.4 — Simulation is a function of its configuration and steps (owner PHY)

- **Criterion:** For 1 000 generated simulation configurations, two runs of `N` steps with the same seed produce equal `state_hash` values at every step, and a run that has advanced `N` steps has the step index `N` with no dependence on wall-clock time, in 100 % of configurations.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [simulation_configurations(1000)].
do := [run(steps), run_again_with_same_seed(steps), advance(steps)].
expect := [state_hash_differences_between_runs_at_any_step == 0, step_index_after_n_steps == n, wall_clock_dependence == false].
```

#### AC-VER-021.5 — Keyframes are reproduced exactly (owner ANI)

- **Criterion:** For 10 000 generated clips (drawn by property-exhaustive.md §1 rule 7), evaluating a channel at each key time returns the key's value in its value kind, with zero differences. For the first key pair `(key_a, key_b)` of each clip of the animation fixture set, the evaluation at each of the 100 times `time_ticks_n` of the committed fixed vector file `vectors/clip-samples.tsv` (test-data.md §1) is equal in canonical bytes to the value on the same line, on every platform of REQ-VER-008. The times are drawn by property-exhaustive.md §1 rule 7 (the permitted key for a fixed vector file, the key text `"vectors." + file_name`, with the line ordinal as the draw index, as test-data.md §1 specifies): the check regenerates them from that rule and compares them with the file, with zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, clip, all(I, u64,
            holds(0 =< I and I < array.len(ver.channel_keys(C)))
            => holds(anim.evaluate(ver.channel_of_key(C, I), key_time(array.at(ver.channel_keys(C), I))) == key_value(array.at(ver.channel_keys(C), I)))))
    & all(P, ver.fixture_clip, all(I, u64, all(L, platform_id,
            holds(0 =< I and I < 100 and array.contains(ver.conformance_platforms(), L))
            => holds(canonical_bytes(ver.evaluate_on(L, ver.first_key_pair(P), ver.vector_time(I))) == canonical_bytes(ver.vector_value(P, I))))))
    & all(I, u64,
            holds(0 =< I and I < 100)
            => holds(ver.regenerated_vector_time(I) == ver.vector_time(I))).
evidence := [sampled(gen.Clip, 10000), exhaustive, exhaustive].
```

#### AC-VER-021.6 — Spatial index equals brute force (owner ENV)

- **Criterion:** For 1 000 generated scenes of up to 1000 instances and 1000 generated query volumes, the spatial index returns exactly the set of instances that brute force returns, in the same canonical order, in 100 % of queries; each query is a property case over the generated scene and query volume.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, scene, all(I, u64,
        holds(array.len(instances(S)) =< 1000 and 0 =< I and I < 1000)
        => holds(env.spatial_index_query(S, ver.random_query_volume(S, I)) == env.brute_force_query(S, ver.random_query_volume(S, I))))).
evidence := sampled(gen.Scene, 1000).
```

#### AC-VER-021.7 — Scatter rules are independent (owner ENV)

- **Criterion:** For 1 000 generated scenes with two scatter rules, the instances of one rule are unchanged, in canonical encoding, when the other rule is removed, in 100 % of scenes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, scene_with_two_scatter_rules,
        holds(canonical_bytes(env.instances_of_rule(S, rule_a(S))) == canonical_bytes(env.instances_of_rule(env.without_rule(S, rule_b(S)), rule_a(S)))
              and canonical_bytes(env.instances_of_rule(S, rule_b(S))) == canonical_bytes(env.instances_of_rule(env.without_rule(S, rule_a(S)), rule_b(S))))).
evidence := sampled(gen.SceneWithTwoScatterRules, 1000).
```

#### AC-VER-021.8 — Derived identifiers survive parameter changes (owner SYN)

- **Criterion:** For 1 000 generated generator instances and parameter changes that keep the structure, every entity with the same semantic key and ordinal keeps its derived identifier, in 100 % of entities.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, structure_keeping_change, all(E, ver.key_and_ordinal,
        holds(array.contains(ver.keys_and_ordinals_in_both(C), E))
        => holds(syn.derived_id(ver.instance_before(C), E) == syn.derived_id(ver.instance_after(C), E)))).
evidence := sampled(gen.StructureKeepingChange, 1000).
```

#### AC-VER-021.9 — Generators stay within their limits (owner SYN)

- **Criterion:** For 1 000 generated generator instances, the output's node count, entity count and byte size are within the `ResourceLimits` of the generator, and an instance over a limit returns the typed limit error, in 100 % of instances.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, generator_instance,
        (holds(ver.err_code(syn.generate(I)) == None())
            => holds(node_count(ver.output_of(syn.generate(I))) =< max_nodes(limits(I))
                     and entity_count(ver.output_of(syn.generate(I))) =< max_entities(limits(I))
                     and byte_size(ver.output_of(syn.generate(I))) =< max_bytes(limits(I))))
        & (holds(ver.demanded_node_count(I) > max_nodes(limits(I)) or ver.demanded_entity_count(I) > max_entities(limits(I)) or ver.demanded_byte_size(I) > max_bytes(limits(I)))
            => holds(syn.generate(I) == Err("generator.limit_exceeded")))).
evidence := sampled(gen.GeneratorInstance, 1000).
```

#### AC-VER-021.10 — Export formats read back what they write (owner EXP)

- **Criterion:** For every export format in the named list `READERS` of the export test module (a non-empty list; an empty list fails this criterion) and 1 000 generated payloads per format, reading the written bytes returns the payload with the format's stated precision (exact for integers and text, the format's quantisation for floating values), in 100 % of payloads.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [export_formats_in_named_list(READERS), generated_payloads_per_format(1000)].
forward := [write_payload_in_format].
backward := [read_written_bytes].
samples := 1000.
expect := [length_of(READERS) >= 1, payload_differences_beyond_stated_precision == 0].
```

#### AC-VER-021.11 — Atlas packing is disjoint and bounded (owner EXP)

- **Criterion:** For 1 000 generated sets of rectangles, the atlas layout places every rectangle inside the atlas bounds with no two rectangles overlapping, with zero violations in 100 % of sets.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, rectangle_set, all(I, u64, all(J, u64,
        holds(0 =< I and I < array.len(exp.atlas_layout(R)) and 0 =< J and J < array.len(exp.atlas_layout(R)))
        => (holds(exp.inside_bounds(array.at(exp.atlas_layout(R), I), exp.atlas_bounds(R)))
            & (holds(I \== J) => holds((\+ exp.overlaps(array.at(exp.atlas_layout(R), I), array.at(exp.atlas_layout(R), J))))))))).
evidence := sampled(gen.RectangleSet, 1000).
```

#### AC-VER-021.12 — Projection conventions (owner REN)

- **Criterion:** For one set of 1000 generated integer world points, with each point paired with a second point of the same set that differs from it in one coordinate, the projection maps `+X` to raster `+x`, `+Y` to raster `−y`, and the point with the larger depth covers a pixel that the other point covers, in 100 % of points and pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, world_point_set, all(I, u64, all(J, u64,
        holds(0 =< I and I < array.len(points(S)) and 0 =< J and J < array.len(points(S)) and ver.differ_in_exactly_one_coordinate(array.at(points(S), I), array.at(points(S), J)))
        => ((holds(x(array.at(points(S), J)) > x(array.at(points(S), I)))
                => holds(ren.raster_x(array.at(points(S), J)) > ren.raster_x(array.at(points(S), I))))
            & (holds(y(array.at(points(S), J)) > y(array.at(points(S), I)))
                => holds(ren.raster_y(array.at(points(S), J)) < ren.raster_y(array.at(points(S), I))))
            & (holds(z(array.at(points(S), J)) > z(array.at(points(S), I)))
                => holds(ren.pixel_of(array.at(points(S), J)) == ren.pixel_of(array.at(points(S), I))
                         and ren.pixel_winner(array.at(points(S), I), array.at(points(S), J)) == array.at(points(S), J))))))).
evidence := sampled(gen.WorldPointSet(1000), 1).
```

#### AC-VER-021.13 — Canonical renders are deterministic across job worker counts (owner REN)

- **Criterion:** For each reference scene, rendering it 3 times through the job adapter with 1, 2, 4 and 8 workers (the mechanism of AC-VER-005.4) yields identical canonical bytes in all runs, with zero differences.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(S, str, all(W, u64, all(R, u64,
        holds(array.contains(art.reference_scenes(), S) and (W == 1 or W == 2 or W == 4 or W == 8) and 0 =< R and R < 3)
        => holds(canonical_bytes(ver.render_with_workers(S, W, R)) == canonical_bytes(ver.render_with_workers(S, 1, 0)))))).
evidence := exhaustive.
```

#### AC-VER-021.14 — Baking overrides equals sequential application (owner EDIT)

- **Criterion:** For 1 000 generated override layers with up to 16 operations, the baked result equals the result of applying the operations in order, in canonical bytes in 100 % of cases; an override whose anchor is unchanged reports no conflict, in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, override_layer,
        holds(array.len(operations(L)) =< 16)
        => (holds(canonical_bytes(edit.bake(L)) == canonical_bytes(edit.apply_in_order(L)))
            & all(I, u64, holds(0 =< I and I < array.len(operations(L)) and edit.anchor_unchanged(L, I))
                => holds(edit.conflict_reported(L, I) == false)))).
evidence := sampled(gen.OverrideLayer, 1000).
```

#### AC-VER-021.15 — Symmetry operations are involutions or periodic (owner RAS)

- **Criterion:** For 1 000 generated rasters, flipping horizontally twice equals the original, flipping vertically twice equals the original, rotating by 90 degrees four times equals the original, and inverting a selection twice equals the original, in canonical bytes in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, raster_with_selection,
        holds(canonical_bytes(raster.flip_horizontal(raster.flip_horizontal(R))) == canonical_bytes(R)
              and canonical_bytes(raster.flip_vertical(raster.flip_vertical(R))) == canonical_bytes(R)
              and canonical_bytes(raster.rotate_90(raster.rotate_90(raster.rotate_90(raster.rotate_90(R))))) == canonical_bytes(R)
              and canonical_bytes(selection.invert(selection.invert(selection_of(R)))) == canonical_bytes(selection_of(R)))).
evidence := sampled(gen.Raster, 1000).
```

#### AC-VER-021.16 — pixel editor files read back what they write (owner ASE)

- **Criterion:** For 1 000 generated sprites (frames, layers, cels, tags, slices, palette), writing and reading the pixel editor format gives the same sprite in canonical encoding, in 100 % of sprites; the `fuzz_ase_decode` target finds zero oracle failures in its smoke run.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated_sprites(1000)].
forward := [write_pixel-editor_format].
backward := [read_pixel-editor_format].
samples := 1000.
expect := [sprite_differences_in_canonical_encoding == 0, fuzz_ase_decode_oracle_failures_in_smoke_run == 0].
```

#### AC-VER-021.17 — Moving a selection conserves its colours (owner ASE)

- **Criterion:** For 1 000 generated sprites and selections, a move of the selection's pixels conserves the multiset of colours of the moved pixels: the multiset of colours inside the selection before the move equals the multiset of colours at the destination after the move, in 100 % of moves.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sprite_and_selection,
        holds(array.sort(ver.colours_inside_selection_before_move(C)) == array.sort(ver.colours_at_destination_after_move(C)))).
evidence := sampled(gen.SpriteAndSelection, 1000).
```

#### AC-VER-021.18 — A draw changes only pixels under its mask (owner ASE)

- **Criterion:** For 1 000 generated sprites, brushes and masks, a draw operation changes no pixel outside its effective mask (locality), and every pixel inside the mask that the operation writes takes the value the operation states, in 100 % of draws.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, sprite_brush_mask, all(P, u64,
        holds(0 =< P and P < ver.pixel_count(C))
        => ((holds((\+ ver.in_effective_mask(C, P))) => holds(ver.pixel_after_draw(C, P) == ver.pixel_before_draw(C, P)))
            & (holds(ver.in_effective_mask(C, P) and ver.draw_writes(C, P)) => holds(ver.pixel_after_draw(C, P) == ver.stated_value(C, P)))))).
evidence := sampled(gen.SpriteBrushMask, 1000).
```

#### AC-VER-021.19 — Index-preserving palette edits keep every pixel's colour (owner RAS)

- **Criterion:** For 1 000 generated palettes with indexed sprites, every index-preserving palette command (REQ-RAS-021) leaves the colour of every pixel unchanged, and a remap of palette indices preserves the colour of every pixel while changing indices only as the remap states, in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, palette_with_indexed_sprites,
        (all(K, u64, all(P, u64,
            holds(0 =< K and K < array.len(ver.index_preserving_palette_commands(C)) and 0 =< P and P < ver.pixel_count(C))
            => holds(ver.pixel_colour_after(C, K, P) == ver.pixel_colour_before(C, P))))
        & all(P, u64, holds(0 =< P and P < ver.pixel_count(C))
            => holds(ver.pixel_colour_after_remap(C, P) == ver.pixel_colour_before(C, P)
                     and ver.pixel_index_after_remap(C, P) == ver.remap_target(C, ver.pixel_index_before(C, P)))))).
evidence := sampled(gen.PaletteWithSprites, 1000).
```

#### AC-VER-021.20 — Ordered dither is deterministic and translation-equivariant (owner RAS)

- **Criterion:** For 1 000 generated regions with an ordered dither pattern, two calls with equal inputs return equal bytes, and dithering a region translated by a multiple of the pattern period returns the translated output of the original region, in 100 % of cases (REQ-RAS-040, REQ-RAS-041).
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, dither_region_case, all(Q, dither_region_case,
            holds(R == Q) => holds(canonical_bytes(raster.dither(region(R), pattern(R))) == canonical_bytes(raster.dither(region(Q), pattern(Q))))))
    & all(R, dither_region_case,
            holds(ver.shift_x(R) rem raster.period_x(pattern(R)) == 0 and ver.shift_y(R) rem raster.period_y(pattern(R)) == 0)
            => holds(raster.dither(raster.translate(region(R), ver.shift_x(R), ver.shift_y(R)), pattern(R)) == raster.translate(raster.dither(region(R), pattern(R)), ver.shift_x(R), ver.shift_y(R)))).
evidence := [sampled(gen.DitherRegion, 1000), sampled(gen.DitherRegion, 1000)].
```

#### AC-VER-021.21 — Solver state invariants hold at every step (owner PHY)

- **Criterion:** For 1 000 generated simulation configurations run for 100 steps each, at every step every stored physical quantity is finite (INV-PHY-001), every compliance is non-negative and finite (INV-PHY-004), every multiplier is zero at the start of each substep (INV-PHY-005), and every pair list is sorted and unique (INV-PHY-007); zero violations in 100 % of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, simulation_configuration, all(K, u64,
        holds(1 =< K and K =< 100)
        => holds(phy.all_stored_quantities_finite(phy.state_at_step(C, K))
                 and phy.min_compliance(phy.state_at_step(C, K)) >= 0.0 and f64.finite(phy.max_compliance(phy.state_at_step(C, K)))
                 and phy.max_abs_multiplier_at_substep_start(phy.state_at_step(C, K)) == 0.0
                 and array.sort(phy.pair_list(phy.state_at_step(C, K))) == phy.pair_list(phy.state_at_step(C, K))
                 and (\+ array.has_repeat(phy.pair_list(phy.state_at_step(C, K))))))).
evidence := sampled(gen.SimulationConfiguration, 1000).
```

#### AC-VER-021.22 — Quantisation at the boundary is exact (owner REN)

- **Criterion:** For 10 000 generated `f64` raster positions inside the raster domain of a projection (drawn by property-exhaustive.md §1 rule 7), the quantised position is the signed 32-bit integer with 8 fractional bits that the rounding rule of contracts §10 rule 7 gives for the position times 256 (ADR-0016), and it equals the value of the reference function of the test crate for the same input, in 100 % of positions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, f64,
        holds(ren.in_raster_domain(P))
        => holds(ren.quantise_position(P) == f64.round_half_even(P * 256.0)
                 and ren.quantise_position(P) == ver.reference_quantise(P))).
evidence := sampled(gen.RasterPosition, 10000).
```

#### AC-VER-021.23 — Fixed-point lookup tables equal their f64 references (owner REN, ART)

- **Criterion:** For every integer lookup table of the canonical pipeline after the quantization boundary (ADR-0016: linear-light conversion, ramp lookup, band selection and dither thresholds), each entry of the table equals the value that the test crate's reference function computes from the table's `f64` definition for the same index, for every entry of the table, in 100 % of entries. The tables are enumerated, not sampled, and each declares its `ExhaustiveDomain` (types.md).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, str, all(I, u64,
        holds(array.contains(ren.fixed_point_tables(), T) and 0 =< I and I < array.len(ren.table_entries(T)))
        => holds(array.at(ren.table_entries(T), I) == ver.reference_from_f64_definition(T, I)
                 and ver.exhaustive_domain_of(T) \== None()))).
evidence := exhaustive.
```

## 3. Rules for owners

1. An owner's TEST entry for a property in this file names the AC id (`Verifies: AC-VER-0NN.n`).
2. An owner whose subsystem has a property of its own in the same family adds an AC under its own
   requirement; the catalogue does not grow in the owner's place.
3. A property that cannot be written as a test because its domain is empty is recorded with the reason
   in the TEST entry; an empty domain is a deficiency, not a pass.
4. The method of a property is `property` when its cases are generated, and `exhaustive` only when every
   point of a finite domain is enumerated (property-exhaustive.md §2). A property over generated random
   inputs is never `exhaustive`.

## 4. Invariants

INV-VER-002 (replay is a function of the log) is used by AC-VER-021.4; INV-VER-007 (conformance
equality) by AC-VER-021.5. Both are in [invariants.md](invariants.md).

## 5. Error behaviour

A property failure reports the failing case (seed, case index and canonical bytes) and the property's AC id.
Owners do not catch the failure to continue.

## 6. Edge cases

Each property states its domain in its criterion. Generated inputs outside that domain are not
counted, and the count of generated inputs inside the domain is reported with the result, so that
a property cannot pass on an empty domain without being noticed.

## 7. Platform considerations

Foundation properties run natively and in the conformance corpus. Domain properties that involve
floating values run natively on every platform of REQ-VER-008 through the corpus; numerical and
exhaustive properties run natively only.

## 8. Security considerations

Generated inputs are bounded by the `ResourceLimits` of the owning type, so a property cannot be
used to exhaust memory during the test run.

## 9. Interaction behaviour

Not applicable.

## 10. Requirement tests

Test ids are in [tests.md](tests.md): owners' tests reference these criteria; VER's own test of the
catalogue structure is `TEST-VER-026`. The property families of §2 criteria 21.17 to 21.21 and the
foundation criteria 20.10 to 20.14 are verified by the owners' tests, which are listed in their own
`tests.md` files.
