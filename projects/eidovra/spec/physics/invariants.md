# Invariants

Owner: PHY. Invariants hold for every reachable state and every reachable input. Each has a verification method. Requirements
and acceptance criteria are in `requirements-*.md`; tests in `tests.md`.

### INV-PHY-001 — Every stored physical quantity is finite

- **Statement:** No `SimState`, `SimRecording`, `BakedChannels` or `PhysicalDescription` value contains NaN or infinity in any `f64` field.
- **Verification:** property — every constructor and every step output of the random test suites is scanned for non-finite values.

```formal
statement := all(V, sim_state, holds(array.all(value.f64_fields(V), X => f64.finite(X))))
    & all(V, sim_recording, holds(array.all(value.f64_fields(V), X => f64.finite(X))))
    & all(V, baked_channels, holds(array.all(value.f64_fields(V), X => f64.finite(X))))
    & all(V, physical_description, holds(array.all(value.f64_fields(V), X => f64.finite(X)))).
evidence := [universal, universal, universal, universal].
```

### INV-PHY-002 — Inverse masses reflect motion type

- **Statement:** A particle or rigid body has `inv_mass == 0` exactly when it is pinned, kinematic or static, and `inv_mass > 0` otherwise.
- **Verification:** property — checked after build and after every step of generated scenes.

```formal
statement := all(S, sim_session,
        holds(array.all(bodies(bodies(S)), E =>
            ((sim.ref_inv_mass(state(S), body(E)) == 0.0) == (motion(E) \== Dynamic() or pinned(E) or driven(E)))
            and ((motion(E) \== Dynamic() or pinned(E) or driven(E)) or sim.ref_inv_mass(state(S), body(E)) > 0.0)))).
evidence := universal.
```

### INV-PHY-003 — Build order is a function of authored ids

- **Statement:** The order of bodies, particles, constraints and colliders in a built state is a function of the authored ids and the body kinds alone, never of the order in which authored data was supplied.
- **Verification:** property — permutations of input order (AC-PHY-008.2, AC-PHY-018.1).

```formal
statement := all(C, pair(build_input, build_input),
        holds(build.permutation_of(fst(C), snd(C)))
        => holds(case(build_sim(fst(C)),
            [ Ok(S1) => case(build_sim(snd(C)),
                  [ Ok(S2) => (bodies(S1) == bodies(S2) and collider_ids(S1) == collider_ids(S2) and anchor_ids(S1) == anchor_ids(S2)
                               and array.map(kind, constraints(S1)) == array.map(kind, constraints(S2))),
                    Err(_) => true ]),
              Err(_) => true ]))).
evidence := universal.
```

### INV-PHY-004 — Compliances are non-negative and finite

- **Statement:** Every compliance `alpha` of a built constraint is a finite number `>= 0`.
- **Verification:** property — generated materials and payloads.

```formal
statement := all(S, sim_state, holds(array.all(constraints(S), C =>
        case(kind(C),
            [ Distance(_, _, _, A, _) => f64.finite(A) and A >= 0.0,
              Spring(_, _, _, K, _) => f64.finite(constraint.spring_alpha(K)) and constraint.spring_alpha(K) >= 0.0,
              Ball(_, _) => true,
              Hinge(_, _, _, _, _, A, _) => f64.finite(A) and A >= 0.0,
              ConeTwist(_, _, _, _, _, _, _, _, _, A, _) => f64.finite(A) and A >= 0.0,
              Anchor(_, _, A) => f64.finite(A) and A >= 0.0,
              AngularLimit(_, _, _, _, _, A) => f64.finite(A) and A >= 0.0,
              Bending(_, _, _, A) => f64.finite(A) and A >= 0.0,
              Dihedral(_, _, A) => f64.finite(A) and A >= 0.0 ])))).
evidence := universal.
```

### INV-PHY-005 — Multipliers start each substep at zero

- **Statement:** At the start of every substep, every `lambda` and every contact multiplier is exactly `0.0`.
- **Verification:** conformance — instrumented steps.

```test
kind := conformance.
given := [Starts is (G => instrumented.lams_at_substep_start(G))].
reference := [solver.zero_lams, solver.zero_contact_lams].
expect := [array.all(generated_scenes, G => array.all(Starts(G), A => lams(A) == array.map(solver.zero_lams, constraints(state(A))) and contact_lams(A) == array.map(solver.zero_contact_lams, manifolds(A))))].
```

### INV-PHY-006 — The solve order is total and canonical

- **Statement:** For one simulation, the key of `solver.md` §3 is a total order on the constraints, and the projection order of each solver iteration is the sorted order of that key.
- **Verification:** property — checked on generated constraint sets of up to 1000 entries.

```formal
statement := all(S, sim_session,
        holds(array.all(array.range(0, array.len(constraints(state(S)))), I =>
            array.all(array.range(0, array.len(constraints(state(S)))), J =>
                ((I == J) == ((\+ solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), I, J))
                              and (\+ solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), J, I))))
                and (\+ (solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), I, J)
                         and solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), J, I)))
                and array.all(array.range(0, array.len(constraints(state(S)))), L =>
                    ( (solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), I, J)
                       and solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), J, L))
                      -> solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)), I, L) ; true ))))))
    & all(S, sim_session,
        holds(array.sort(solver.constraint_sequence(constraint_keys(S), state(S))) == array.range(0, array.len(constraints(state(S))))
              and array.all(array.range(1, array.len(constraints(state(S)))), K =>
                  solver.constraint_before(keys(constraint_keys(S)), constraints(state(S)),
                      array.at(solver.constraint_sequence(constraint_keys(S), state(S)), K - 1),
                      array.at(solver.constraint_sequence(constraint_keys(S), state(S)), K))))).
evidence := [universal, universal].
```

### INV-PHY-007 — Pair lists are sorted and unique

- **Statement:** The pair list of the broad phase has `i < j` for every pair, is sorted by `(i, j)`, and contains no duplicate.
- **Verification:** property — generated scenes.

```formal
statement := all(S, sim_state,
        holds(array.all(collider.broad_pairs(S), P => fst(P) < snd(P))
              and array.all(array.range(1, array.len(collider.broad_pairs(S))), K =>
                  (\+ collider.pair_before(array.at(collider.broad_pairs(S), K), array.at(collider.broad_pairs(S), K - 1))))
              and (\+ array.has_repeat(collider.broad_pairs(S))))).
evidence := universal.
```

### INV-PHY-008 — The state hash covers all physical state

- **Statement:** Two `SimState` values with different content of any field listed in `determinism.md` §4 have different hashes (no field is excluded), and equal values have equal hashes.
- **Verification:** property — single-field perturbation of generated states.

```formal
statement := all(P, pair(sim_state, sim_state),
        (holds(fst(P) \== snd(P)) => holds(enc.state_hash(fst(P)) \== enc.state_hash(snd(P))))
        & (holds(fst(P) == snd(P)) => holds(enc.state_hash(fst(P)) == enc.state_hash(snd(P))))).
evidence := universal.
```

### INV-PHY-009 — A broken constraint stays broken

- **Statement:** Once a constraint has `alive == false` in a simulation, no later state of that simulation has `alive == true` for it, except a state rebuilt by `sim.reset`, which is a new simulation.
- **Verification:** property — scripted break scenarios with random inputs.

```formal
statement := all(S, sim_session,
        holds(case(solver.sim_step(bodies(S), constraint_keys(S), state(S), pending(S)),
            [ Ok(R) => array.all(array.range(0, array.len(constraints(state(S)))), I =>
                  ( alive(array.at(constraints(state(S)), I)) == false -> alive(array.at(constraints(fst(R)), I)) == false ; true )),
              Err(_) => true ]))).
evidence := universal.
```

### INV-PHY-010 — No reachable input panics

- **Statement:** `build_sim`, `sim_step`, `run_steps`, `replay`, `bake`, `describe` and every query return a value or a `PhysError` for every reachable input; no function in the crate panics.
- **Verification:** fuzz — structured fuzzing of every entry point with generated payloads.
- **Formal:** ? The criterion has three parts that no definition of the specification observes: that every call returns a value or a `PhysError` (the specification's definitions return `Ok` or `Err` by construction, so a statement over `build_sim`, `solver.sim_step`, `solver.run_steps`, `cmd:sim.replay`, `cmd:sim.bake`, `qry:physics.describe` and the `qry:sim.*` tables is the totality of those definitions), that the list "every query" is the whole of `queries.md`, and that "no function in the crate panics", which quantifies over implementation functions. Readings: (a) totality of the named definitions over generated arguments, written `case(F(Args), [ Ok(_) => true, Err(_) => true ])` for each entry point; (b) a static check of the crate for panic sites in addition. Recommendation: (a) and (b) as two conjuncts, with the evidence `timed(gen.<Entry>, N)` once the duration of the fuzz run is stated (the text names none: it says "structured fuzzing of every entry point"). Reversible: the evidence row only.

### INV-PHY-011 — Session state is consistent

- **Statement:** The session has no `SimSession` if and only if the state is `Stopped`; `pending` is empty after any successful `sim.step`; a recording exists only inside a `SimSession`.
- **Verification:** property — random command sequences.

```formal
statement := all(S, app_state, all(Actor, actor_id, all(Count, u32, all(Rq, command_id,
        holds(1 =< Count and sim.exists(S, Actor))
        => holds(case(cmd:sim.step(Count, Actor, Rq, S),
            [ Ok(N) => array.len(sim.pending_of(fst(N), Actor)) == 0,
              Err(_) => true ])))))).
evidence := sampled(gen.CommandSequence, 1000).
```

### INV-PHY-012 — Derived recordings and bakes are immutable

- **Statement:** A `SimRecording` or `BakedChannels` value stored in `derived` is never modified after storage; the cache key is its content hash, so a different value has a different key.
- **Verification:** property — store, reload and compare hashes.
- **Formal:** ? "Never modified after storage" is a statement over time: the specification has no definition of the `derived` store lookup (`recording.found` and `recording.hash_mismatch` are guards that no block defines, `commands.md:1544-1545`), and `SimRecording::hash` is the hash of the canonical encoding of all other fields (`recording-modes.md` type `SimRecording`) so that two values with different content have different hashes by the choice of hash, not by a definition. Readings: (a) one step: for every command applied to an `AppState`, every recording and bake present in `derived` before is present and equal after (needs a store lookup definition); (b) only the key clause, `all(P, pair(sim_recording, sim_recording), holds(fst(P) \== snd(P)) => holds(hash(fst(P)) \== hash(snd(P))))` and the same for `baked_channels`. Recommendation: (a) once the lookup is defined, because (b) alone drops the first clause. Reversible: the block only; it needs one definition of the specification (the `derived` lookup by hash).

### INV-PHY-013 — Authored physics never refers to a missing entity

- **Statement:** Every authored `ConstraintRef`, `ColliderOwner` and `PinSpec` of an asset refers to an entity present in that asset; removal commands that would leave a reference dangling are not silently accepted (the orphan is reported at build as `err:physics.constraint_endpoint_not_found`).
- **Verification:** property — random edit sequences followed by build.

```formal
statement := all(I, build_input,
        holds(array.any(nodes(I), Nd => array.any(constraints(Nd), Cn => array.any(constraint.refs(Cn), R => case(R,
                [ Node(N, _, _) => (\+ array.any(nodes(I), M => node(M) == N)),
                  Bone(B, _) => (\+ array.any(bones(I), Bn => bone(Bn) == B)),
                  _ => false ])))) and (\+ array.any(nodes(I), Nd => array.any(colliders(Nd), Co => case(owner(Co),
                [ Node(N) => (\+ array.any(nodes(I), M => node(M) == N)),
                  Bone(B) => (\+ array.any(bones(I), Bn => bone(Bn) == B)) ])))) and (\+ array.any(nodes(I), Nd => case(body(Nd), [ Some(Bd) => case(kind(Bd),
                [ DeformableMesh(Sp) => array.any(pins(Sp), Pn => case(Pn,
                      [ Vertex(K) => K >= array.len(positions(option.value(mesh(Nd)))), _ => false ])),
                  _ => false ]),
              None() => false ]))) and build.ok_without_orphans(I))
        => holds(case(build_sim(I), [ Err(ConstraintEndpointNotFound(_)) => true, _ => false ])))
    & all(I, build_input,
        holds(array.any(nodes(I), Nd => array.any(colliders(Nd), Co => case(owner(Co),
                [ Node(N) => (\+ array.any(nodes(I), M => node(M) == N)),
                  Bone(B) => (\+ array.any(bones(I), Bn => bone(Bn) == B)) ]))) and (\+ array.any(nodes(I), Nd => array.any(constraints(Nd), Cn => array.any(constraint.refs(Cn), R => case(R,
                [ Node(N, _, _) => (\+ array.any(nodes(I), M => node(M) == N)),
                  Bone(B, _) => (\+ array.any(bones(I), Bn => bone(Bn) == B)),
                  _ => false ]))))) and (\+ array.any(nodes(I), Nd => case(body(Nd), [ Some(Bd) => case(kind(Bd),
                [ DeformableMesh(Sp) => array.any(pins(Sp), Pn => case(Pn,
                      [ Vertex(K) => K >= array.len(positions(option.value(mesh(Nd)))), _ => false ])),
                  _ => false ]),
              None() => false ]))) and build.ok_without_orphans(I))
        => holds(case(build_sim(I), [ Err(ColliderOwnerNotFound(_)) => true, _ => false ])))
    & all(I, build_input,
        holds(array.any(nodes(I), Nd => case(body(Nd), [ Some(Bd) => case(kind(Bd),
                [ DeformableMesh(Sp) => array.any(pins(Sp), Pn => case(Pn,
                      [ Vertex(K) => K >= array.len(positions(option.value(mesh(Nd)))), _ => false ])),
                  _ => false ]),
              None() => false ])) and (\+ array.any(nodes(I), Nd => array.any(constraints(Nd), Cn => array.any(constraint.refs(Cn), R => case(R,
                [ Node(N, _, _) => (\+ array.any(nodes(I), M => node(M) == N)),
                  Bone(B, _) => (\+ array.any(bones(I), Bn => bone(Bn) == B)),
                  _ => false ]))))) and (\+ array.any(nodes(I), Nd => array.any(colliders(Nd), Co => case(owner(Co),
                [ Node(N) => (\+ array.any(nodes(I), M => node(M) == N)),
                  Bone(B) => (\+ array.any(bones(I), Bn => bone(Bn) == B)) ])))) and build.ok_without_orphans(I))
        => holds(case(build_sim(I), [ Err(InvalidParameter(Pa, _)) => array.at(Pa, 0) == Field("pins"), _ => false ]))).
evidence := [sampled(gen.EditedBuildInput, 1000), sampled(gen.EditedBuildInput, 1000), sampled(gen.EditedBuildInput, 1000)].
```

### INV-PHY-014 — Replay is a function of the record

- **Statement:** For a given `SimRecording`, `replay` returns the same `ReplayResult` on every call and on every supported target.
- **Verification:** replay.

```test
kind := replay.
given := [sim_recording, targets(["native-x86-64", "native-aarch64", "wasm32"])].
do := [replay(sim_recording), replay(sim_recording), replay_on_each(targets)].
expect := [result_of(1) == result_of(2), result_on(Target) == result_of(1)].
```

### INV-PHY-015 — Field arrays have the declared size

- **Statement:** A `FieldState` of a vegetation field has `d` and `v` of length `nx · nz` and empty `eta` arrays; a water field has `eta` and `eta_v` of length `nx · nz` and empty `d` and `v`.
- **Verification:** property — after build and every step.

```formal
statement := all(S, sim_state, holds(array.all(array.range(0, array.len(displacement_fields(config(S)))), I =>
        case(kind(array.at(displacement_fields(config(S)), I)),
            [ Vegetation(_) =>
                  array.len(d(array.at(fields(S), I))) == array.at(dims(array.at(displacement_fields(config(S)), I)), 0) * array.at(dims(array.at(displacement_fields(config(S)), I)), 1)
                  and array.len(v(array.at(fields(S), I))) == array.at(dims(array.at(displacement_fields(config(S)), I)), 0) * array.at(dims(array.at(displacement_fields(config(S)), I)), 1)
                  and array.len(eta(array.at(fields(S), I))) == 0
                  and array.len(eta_v(array.at(fields(S), I))) == 0,
              Water(_) =>
                  array.len(eta(array.at(fields(S), I))) == array.at(dims(array.at(displacement_fields(config(S)), I)), 0) * array.at(dims(array.at(displacement_fields(config(S)), I)), 1)
                  and array.len(eta_v(array.at(fields(S), I))) == array.at(dims(array.at(displacement_fields(config(S)), I)), 0) * array.at(dims(array.at(displacement_fields(config(S)), I)), 1)
                  and array.len(d(array.at(fields(S), I))) == 0
                  and array.len(v(array.at(fields(S), I))) == 0 ])))).
evidence := universal.
```
