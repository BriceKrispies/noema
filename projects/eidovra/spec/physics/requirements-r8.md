# Requirements: grammar chains and trigger owners

Owner: PHY. These requirements cover `bodies.md` §2 and §6.1 (per-element chain values, ADR-0289), `constraints.md` §3.1 (rest-zero distance)
and `commands.md` `cmd:sim.step` (trigger entries). They extend `requirements-convergence.md`.

### REQ-PHY-069 — Chains accept per-element radius and compliance, and a distance constraint accepts rest zero

- **Statement:** A `ChainSpec` carries its particle radius, its stretch compliance and its bending compliance either as one value or as one value per element
  (`ChainValues`, `bodies.md` §2), so that the chains of a grammar (ADR-0289) are representable without a second derivation in PHY. A `Distance` constraint accepts
  `rest = 0` (`constraints.md` §3.1).
- **Priority:** must

#### AC-PHY-069.1 — Per-element lengths are checked

- **Criterion:** For 1000 random chains of `n` particles with `2 <= n <= MAX_CHAIN_PARTICLES`, a `PerElement` list of length `n` for `radius`, `n - 1` for `stretch_compliance` and
  `n - 2` for `bending_compliance` is accepted, and a list of any other length, a non-finite entry, a `radius` entry outside `[MIN_RADIUS, 1.0]`, a `stretch_compliance` entry below 0 or a
  `bending_compliance` entry that is 0 or below is refused with `err:physics.invalid_parameter` and the `path` of the field, 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, pair(chain_spec, build_input),
        holds(2 =< chain.particle_count(fst(P)) and chain.particle_count(fst(P)) =< limit.max_chain_particles)
        => holds(case(radius(fst(P)),
            [ PerElement(R) => case(stretch_compliance(fst(P)),
                [ Some(PerElement(Ss)) => case(bending_compliance(fst(P)),
                    [ Some(PerElement(Bs)) =>
                        ( ( array.len(R) == chain.particle_count(fst(P)) and array.len(Ss) == chain.particle_count(fst(P)) - 1 and array.len(Bs) == chain.particle_count(fst(P)) - 2
                            and array.all(R, X => f64.finite(X) and limit.min_radius =< X and X =< 1.0)
                            and array.all(Ss, X => f64.finite(X) and X >= 0.0)
                            and array.all(Bs, X => f64.finite(X) and X > 0.0) )
                          -> case(build_sim(snd(P)), [ Ok(_) => true, Err(_) => false ])
                          ; case(build_sim(snd(P)),
                              [ Err(InvalidParameter(Pa, _)) =>
                                    ( array.at(Pa, array.len(Pa) - 1) == Field("radius")
                                      and (array.len(R) \== chain.particle_count(fst(P)) or array.any(R, X => (\+ f64.finite(X)) or X < limit.min_radius or X > 1.0)) )
                                    or ( array.at(Pa, array.len(Pa) - 1) == Field("stretch_compliance")
                                         and (array.len(Ss) \== chain.particle_count(fst(P)) - 1 or array.any(Ss, X => (\+ f64.finite(X)) or X < 0.0)) )
                                    or ( array.at(Pa, array.len(Pa) - 1) == Field("bending_compliance")
                                         and (array.len(Bs) \== chain.particle_count(fst(P)) - 2 or array.any(Bs, X => (\+ f64.finite(X)) or X =< 0.0)) ),
                                Err(_) => false, Ok(_) => false ]) ),
                      _ => true ]),
                  _ => true ]),
              _ => true ]))).
evidence := sampled(gen.PerElementChain, 1000).
```

#### AC-PHY-069.2 — Per-element values reach the built entities

- **Criterion:** For 1000 random accepted chains with `PerElement` values, the built `Distance` constraint of segment `i` has `alpha = stretch_compliance[i]` bit for bit (an entry of 0 gives a hard
  segment), the `Bending` constraint at interior particle `j` has `alpha = bending_compliance[j - 1]` bit for bit, and the collision proxy of particle `i` has radius `radius[i]` bit for bit; PHY
  derives no value for an element that has an entry.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, pair(chain_spec, build_input),
        holds(case(build_sim(snd(P)),
            [ Ok(S) => case(radius(fst(P)),
                [ PerElement(R) => case(stretch_compliance(fst(P)),
                    [ Some(PerElement(Ss)) => case(bending_compliance(fst(P)),
                        [ Some(PerElement(Bs)) =>
                            ( array.all(array.range(0, chain.particle_count(fst(P)) - 1), I =>
                                array.any(constraints(S), C => case(kind(C),
                                    [ Distance(A, B, _, Al, _) => target(A) == Particle(I) and target(B) == Particle(I + 1) and Al == array.at(Ss, I),
                                      _ => false ])))
                              and array.all(array.range(1, chain.particle_count(fst(P)) - 1), J =>
                                array.any(constraints(S), C => case(kind(C),
                                    [ Bending(P0, P1, P2, Al) => P0 == J - 1 and P1 == J and P2 == J + 1 and Al == array.at(Bs, J - 1),
                                      _ => false ])))
                              and array.all(array.range(0, chain.particle_count(fst(P))), I => radius(array.at(particles(S), I)) == array.at(R, I)) ),
                          _ => true ]),
                      _ => true ]),
                  _ => true ]),
              Err(_) => true ]))).
evidence := sampled(gen.AcceptedPerElementChain, 1000).
```

#### AC-PHY-069.3 — A distance constraint with rest zero joins two particles

- **Criterion:** A `Distance` constraint with `rest = 0` and `alpha = 0` between a particle of one chain and a coincident particle of another is accepted. After 600 steps at 120 Hz with wind
  and gravity on, the two particles differ by at most `1e-9` m in the worst step, and `degenerate_projections` is 0. A `Distance` with a negative or non-finite `rest` is refused with
  `err:physics.invalid_parameter` and `path` `rest`.
- **Verification:** integration.
- **Class:** approximate (absolute tolerance `1e-9` m)

```test
kind := integration.
given := [distance_constraint(rest(0.0), alpha(0.0), between(particle_of("chain_a"), particle_of("chain_b")), coincident_at_build), config(step_rate(120), force_fields(["Gravity", "Wind"])), invalid_rest([negative(-1.0), non_finite(nan)])].
do := [build_sim(input), run_steps(600), build_sim(input_with_invalid_rest)].
expect := [build_sim(input) == Ok(State0), worst_step(v3.distance(position(particle_a), position(particle_b))) =< 1.0e-9, degenerate_projections(diagnostics(State600)) == 0, build_sim(input_with_invalid_rest) == Err(InvalidParameter([Field("rest")], rest))].
```

### REQ-PHY-070 — A step reports each trigger entry with the object that owns the trigger

- **Statement:** The result of `cmd:sim.step` lists every `TriggerEntered` event of the run with the `SceneObject` id of the instance that owns the trigger collider, so that ENV can emit
  `evt:scene.trigger_entered` (`commands.md` `cmd:sim.step`, `sim-state.md` §4.4 step 4).
- **Priority:** must

#### AC-PHY-070.1 — Trigger entries carry the owner object

- **Criterion:** In a scene of 3 instances with one trigger collider each and a body that crosses all three, `SimReceipt::Stepped::triggers` holds exactly three entries in event order, each with the
  `owner_object` of the instance that owns its collider; a trigger of an asset-scope build and a scene collider give `owner_object = None`; the list is empty when no `TriggerEntered` occurs, and stepping the
  same run as a job gives the same list, 100% of 100 random scenes.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [scene(instances(3), trigger_colliders_per_instance(1), body_crossing_all_triggers), asset_scope_build_with_trigger, scene_collider_trigger, scene_without_trigger_entered, random_scenes(100)].
do := [cmd:sim.step(Count, Actor, Requester, State), job_run(sim.step_request(State, Actor, Count, Requester))].
expect := [array.len(sim.triggers_in_run(State, Actor, Count)) == 3, array.map(owner_object, sim.triggers_in_run(State, Actor, Count)) == [Some(Object1), Some(Object2), Some(Object3)], owner_object(trigger_of_asset_scope_build) == None(), owner_object(trigger_of_scene_collider) == None(), sim.triggers_in_run(State_without_trigger_entered, Actor, Count) == [], triggers_of_job_run == sim.triggers_in_run(State, Actor, Count)].
```
