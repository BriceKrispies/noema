# Requirements: articulated and anchored bodies, simulation jobs, scene build, heightfields and recording persistence

Owner: PHY. These requirements cover `bodies.md` §2–§3 (anchored and articulated roots), `sim-jobs.md`, `sim-state.md` §4.4 (scene
build), `colliders.md` §4.4 (heightfields) and `recording-modes.md` §2.4 and §3.2 (persistence and reload). They extend the
requirement sets `requirements-model.md`, `requirements-solver.md` and `requirements-models.md`.

### REQ-PHY-044 — Articulated and anchored bodies

- **Statement:** An `Articulated` root follows the pose of its bone, and a `Driven` root follows its `SetDriverTarget` input. A bone
  named by any root or chain that is not in the asset is refused at build time (`bodies.md` §3.2, §7).
- **Priority:** must

#### AC-PHY-044.1 — Missing bone is refused

- **Criterion:** A `Driven` root naming a bone that the asset does not contain fails the build with `err:physics.bone_not_found` and `bone` equal to the named id, and no simulation is created.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(Asset, id(asset), all(Cfg, sim_config, all(B, id(bone),
        holds(scope.asset_exists(S, Asset) and physics.driven_root_names(S, Asset, B) and (\+ asset.has_bone(S, Asset, B)))
        => holds((R is cmd:sim.init(asset_scope(Asset), Cfg, Actor, S),
                  case(R, [Err(E1) => E1 == "physics.bone_not_found", _ => false]) and err.detail(R, "bone") == B))))))).
evidence := universal.
```

#### AC-PHY-044.2 — Driven root follows its target

- **Criterion:** After `SetDriverTarget { body, position: p }` is accepted and one step runs, the particle of the driven root is at `p` within an absolute `1e-12` m.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-12` m)

```formal
statement := all(S, app_state, all(Actor, actor_id, all(B, body_id, all(P, v3,
        holds(sim.exists(S, Actor) and sim.body_exists(S, Actor, B) and sim.body_driven(S, Actor, B) and v3.finite(P) and (\+ sim.job_active(S, Actor)))
        => holds(case(cmd:sim.set_driver(B, P, Actor, S),
              [ Ok(N) => case(sim.body_ref_of(S, Actor, B),
                    [ Particle(I) => v3.distance(sim.particle_position(array.at(particles(sim.sim_state_of(sim.stepped_state(fst(N), Actor, 1), Actor)), I)), P) =< 1.0e-12,
                      Rigid(_) => false ]),
                Err(_) => false ])))))).
evidence := universal.
```

#### AC-PHY-044.3 — Driver on a non-driven body is refused

- **Criterion:** `SetDriverTarget` naming a rigid or free body is refused with `err:sim.body_not_driven` and the session is unchanged.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(A, set_driver_args,
        holds(sim.exists(S, Actor) and sim.body_exists(S, Actor, body(A)) and (\+ sim.body_driven(S, Actor, body(A))))
        => holds(case(cmd:sim.set_driver(body(A), position(A), Actor, S), [Err(E1) => E1 == "sim.body_not_driven", _ => false]))))).
evidence := universal.
```

### REQ-PHY-045 — Simulation jobs

- **Statement:** A simulation step, replay or bake longer than the inline limits runs as a job. A session has at most one job, its
  inputs are captured at start, and its result replaces the session only on success (`sim-jobs.md`, ADR-0612).
- **Priority:** must

#### AC-PHY-045.1 — Second job is refused

- **Criterion:** While a job runs, a second `sim.step`, `sim.replay` or `sim.bake`, and each sandbox command listed in `sim-jobs.md` §4, returns `err:sim.job_active` and the session state hash is unchanged.
- **Verification:** unit.
- **Class:** exact

```formal
statement :=
    all(S, app_state, all(Actor, actor_id, all(Ini, sim_init_args,
        holds(sim.job_active(S, Actor)
            and (\+ (scope.is_asset(scope(Ini)) and (\+ scope.asset_exists(S, scope.asset(scope(Ini))))))
            and (\+ (scope.is_scene(scope(Ini)) and (\+ scope.scene_exists(S, scope.scene(scope(Ini))))))
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_invalid_parameter
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_limit_exceeded
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_degenerate_inertia
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_infinite_volume
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_degenerate_chain
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_articulated_missing_collider
            and build.first_error(S, Actor, scope(Ini), config(Ini)) \== physics_constraint_endpoint_not_found
            and (\+ sim.build_unstable(S, scope(Ini), config(Ini)))
            and (\+ sim.recording_active(S, Actor)))
          => holds(case(cmd:sim.init(scope(Ini), config(Ini), Actor, S), [Err(E1) => E1 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id,
        holds(sim.job_active(S, Actor))
          => holds(case(cmd:sim.stop(Actor, S), [Err(E2) => E2 == "sim.job_active", _ => false]))))
    &
    all(S, app_state, all(Actor, actor_id, all(Ply, sim_play_args,
        holds(sim.job_active(S, Actor))
          => holds(case(cmd:sim.play(now(Ply), Actor, S), [Err(E3) => E3 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id,
        holds(sim.job_active(S, Actor))
          => holds(case(cmd:sim.pause(Actor, S), [Err(E4) => E4 == "sim.job_active", _ => false]))))
    &
    all(S, app_state, all(Actor, actor_id, all(Rq, command_id, all(Stp, sim_step_args,
        holds(sim.job_active(S, Actor))
          => holds(case(cmd:sim.step(count(Stp), Actor, Rq, S), [Err(E5) => E5 == "sim.job_active", _ => false]))))))
    &
    all(S, app_state, all(Actor, actor_id,
        holds(sim.job_active(S, Actor)
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_invalid_parameter
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_limit_exceeded
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_degenerate_inertia
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_infinite_volume
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_degenerate_chain
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_articulated_missing_collider
            and build.first_error(S, Actor, sim.scope(S, Actor), sim.config(S, Actor)) \== physics_constraint_endpoint_not_found)
          => holds(case(cmd:sim.reset(Actor, S), [Err(E6) => E6 == "sim.job_active", _ => false]))))
    &
    all(S, app_state, all(Actor, actor_id, all(Cfg, sim_set_config_args,
        holds(sim.job_active(S, Actor)
            and (\+ sim.recording_active(S, Actor))
            and (\+ config.invalid_parameter(config(Cfg)))
            and (\+ config.unstable(S, Actor, config(Cfg)))
            and build.first_error(S, Actor, sim.scope(S, Actor), config(Cfg)) \== physics_limit_exceeded
            and build.first_error(S, Actor, sim.scope(S, Actor), config(Cfg)) \== physics_degenerate_inertia
            and build.first_error(S, Actor, sim.scope(S, Actor), config(Cfg)) \== physics_infinite_volume
            and build.first_error(S, Actor, sim.scope(S, Actor), config(Cfg)) \== physics_degenerate_chain
            and build.first_error(S, Actor, sim.scope(S, Actor), config(Cfg)) \== physics_articulated_missing_collider
            and build.first_error(S, Actor, sim.scope(S, Actor), config(Cfg)) \== physics_constraint_endpoint_not_found)
          => holds(case(cmd:sim.set_config(config(Cfg), Actor, S), [Err(E7) => E7 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Frc, apply_force_args,
        holds(sim.job_active(S, Actor)
            and sim.body_exists(S, Actor, body(Frc)) and sim.body_dynamic(S, Actor, body(Frc))
            and (\+ (steps(Frc) < 1 or steps(Frc) > limit.max_applied_steps or at_step(Frc) \== sim.next_step(S, Actor)))
            and (\+ ((\+ v3.finite(force(Frc))) or sim.force_over_bound(sim.sim_state_of(S, Actor), sim.body_table(S, Actor), sim.body_ref_of(S, Actor, body(Frc)), force(Frc)))))
          => holds(case(cmd:sim.apply_force(body(Frc), force(Frc), steps(Frc), at_step(Frc), Actor, S), [Err(E8) => E8 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Imp, apply_impulse_args,
        holds(sim.job_active(S, Actor)
            and sim.body_exists(S, Actor, body(Imp)) and sim.body_dynamic(S, Actor, body(Imp))
            and at_step(Imp) == sim.next_step(S, Actor)
            and v3.finite(impulse(Imp)) and (\+ (option.is_some(at(Imp)) and (\+ v3.finite(option.get(at(Imp)))))))
          => holds(case(cmd:sim.apply_impulse(body(Imp), impulse(Imp), at(Imp), at_step(Imp), Actor, S), [Err(E9) => E9 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Mov, move_collider_args,
        holds(sim.job_active(S, Actor)
            and sim.collider_exists(S, Actor, collider(Mov)) and at_step(Mov) == sim.next_step(S, Actor)
            and sim.collider_kinematic(sim.sim_state_of(S, Actor), sim.body_table(S, Actor), map.get(collider_ids(sim.sim_state_of(S, Actor)), collider(Mov)))
            and transform.finite(transform(Mov)))
          => holds(case(cmd:sim.move_collider(collider(Mov), transform(Mov), at_step(Mov), Actor, S), [Err(E10) => E10 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Drg, drag_attachment_args,
        holds(sim.job_active(S, Actor)
            and sim.anchor_exists(S, Actor, anchor(Drg)) and at_step(Drg) == sim.next_step(S, Actor) and v3.finite(position(Drg)))
          => holds(case(cmd:sim.drag_attachment(anchor(Drg), position(Drg), at_step(Drg), Actor, S), [Err(E11) => E11 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Drv, set_driver_args,
        holds(sim.job_active(S, Actor)
            and sim.body_exists(S, Actor, body(Drv)) and sim.body_driven(S, Actor, body(Drv)) and v3.finite(position(Drv)))
          => holds(case(cmd:sim.set_driver(body(Drv), position(Drv), Actor, S), [Err(E12) => E12 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Ffs, set_force_fields_args,
        holds(sim.job_active(S, Actor)
            and (\+ force_fields.invalid(fields(Ffs))) and array.len(fields(Ffs)) =< limit.max_force_fields)
          => holds(case(cmd:sim.set_force_fields(fields(Ffs), Actor, S), [Err(E13) => E13 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Pok, poke_water_args,
        holds(sim.job_active(S, Actor)
            and sim.field_exists(S, Actor, field(Pok)) and sim.cell_in_field(S, Actor, field(Pok), cell(Pok)) and f64.finite(amount(Pok)))
          => holds(case(cmd:sim.poke_water(field(Pok), cell(Pok), amount(Pok), Actor, S), [Err(E14) => E14 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id,
        holds(sim.job_active(S, Actor))
          => holds(case(cmd:sim.release_forces(Actor, S), [Err(E15) => E15 == "sim.job_active", _ => false]))))
    &
    all(S, app_state, all(Actor, actor_id, all(Rcs, record_start_args,
        holds(sim.job_active(S, Actor)
            and (\+ sim.recording_active(S, Actor)) and recording.first_frame_bytes(S, Actor, frames(Rcs)) =< limit.max_recording_bytes)
          => holds(case(cmd:sim.record_start(frames(Rcs), Actor, S), [Err(E16) => E16 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id,
        holds(sim.job_active(S, Actor)
            and sim.recording_active(S, Actor))
          => holds(case(cmd:sim.record_stop(Actor, S), [Err(E17) => E17 == "sim.job_active", _ => false]))))
    &
    all(S, app_state, all(Actor, actor_id, all(Lod, load_recording_args,
        holds(sim.job_active(S, Actor)
            and recording.found(S, Actor, recording(Lod)) and (\+ recording.hash_mismatch(S, recording(Lod))) and (\+ sim.recording_active(S, Actor)))
          => holds(case(cmd:sim.load_recording(recording(Lod), Actor, S), [Err(E18) => E18 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Rpl, replay_args,
        holds(sim.job_active(S, Actor)
            and recording.found(S, Actor, recording(Rpl)) and (\+ recording.hash_mismatch(S, recording(Rpl))))
          => holds(case(cmd:sim.replay(recording(Rpl), Actor, S), [Err(E19) => E19 == "sim.job_active", _ => false])))))
    &
    all(S, app_state, all(Actor, actor_id, all(Bak, bake_args,
        holds(sim.job_active(S, Actor)
            and recording.found(S, Actor, recording(Bak)) and (\+ recording.hash_mismatch(S, recording(Bak)))
            and (\+ selection.names_missing_body(S, recording(Bak), selection(Bak))))
          => holds(case(cmd:sim.bake(recording(Bak), selection(Bak), Actor, S), [Err(E20) => E20 == "sim.job_active", _ => false]))))).
evidence := [universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal, universal].
```

#### AC-PHY-045.2 — Cancel restores inputs

- **Criterion:** Start a `Step` job with three queued inputs, then cancel it. The session has `pending` equal to the three inputs in their original order, its state hash equals the start hash, and no event is added to the log.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(Count, u32, all(Rq, command_id,
        holds(sim.exists(S, Actor) and (\+ sim.job_active(S, Actor)) and (\+ sim.pending_invalid(S, Actor))
              and array.len(sim.pending_of(S, Actor)) == 3 and Count > limit.inline_step_limit)
        => holds((J is sim.job_started_state(S, Actor, Count, Rq), C is sim.job_ended_state(J, Actor),
                  sim.pending_of(C, Actor) == sim.pending_of(S, Actor)
                  and sim.session_hash(C, Actor) == sim.session_hash(S, Actor)
                  and event_log(map.get(sim(session(C)), Actor)) == event_log(map.get(sim(session(S)), Actor)))))))).
evidence := universal.
```

#### AC-PHY-045.3 — Failure leaves state intact

- **Criterion:** A `Step` job whose runner returns a `PhysError` leaves the state hash and event log unchanged and returns `err:sim.step_failed` with `details.step`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(Count, u32, all(Rq, command_id, all(K, u64,
        holds(sim.exists(S, Actor) and (\+ sim.job_active(S, Actor)) and (\+ sim.pending_invalid(S, Actor))
              and Count > limit.inline_step_limit)
        => holds((J is sim.job_started_state(S, Actor, Count, Rq), F is sim.job_ended_state(J, Actor),
                  sim.session_hash(F, Actor) == sim.session_hash(S, Actor)
                  and event_log(map.get(sim(session(F)), Actor)) == event_log(map.get(sim(session(S)), Actor))
                  and case(sim.job_failed_result(K), [Err(E1) => E1 == "sim.step_failed", _ => false])
                  and err.detail(sim.job_failed_result(K), "step") == K))))))).
evidence := universal.
```

#### AC-PHY-045.4 — Job output equals inline output

- **Criterion:** For scene G1 run for 40 steps, a single job and 8 inline commands of 5 steps produce the same `state_hash` and the same event sequence.
- **Verification:** replay.
- **Class:** exact

```test
kind := replay.
given := [fixture("golden scene G1", 1), sim.exists(S, Actor)].
do := [sim.run_result(S, Actor, 40), cmd:sim.step(5, Actor, Rq, S)].
expect := [enc.state_hash(job_final_state) == enc.state_hash(inline_final_state), job_events == inline_events].
```

### REQ-PHY-046 — Scene build input

- **Statement:** A `Scene` build consumes a `SceneBuildInput` assembled by ENV and produces one simulation whose body and collider order is the instance order (`sim-state.md` §4.4).
- **Priority:** must

#### AC-PHY-046.1 — Instance order fixes build order

- **Criterion:** For a scene of three instances supplied in the order A, B, C, the build order of their bodies is A, B, C, and rebuilding with the same input gives an equal `state_hash` at step 0.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Inp, scene_build_input,
        holds(array.len(instances(Inp)) == 3)
        => holds(case(build_scene(Inp),
              [ Ok(St) => sim.body_instance_order(St, Inp) == array.map(instances(Inp), X => instance(X)), Err(_) => false ])))
    & all(S, app_state, all(Actor, actor_id, all(Sc, sim_scope, all(Cfg, sim_config,
        holds(sim.exists(S, Actor) and (\+ sim.recording_active(S, Actor)) and (\+ sim.job_active(S, Actor)))
        => holds(case(cmd:sim.init(Sc, Cfg, Actor, S),
              [ Ok(N) => case(cmd:sim.reset(Actor, fst(N)),
                    [ Ok(M) => enc.state_hash(sim.sim_state_of(fst(M), Actor)) == enc.state_hash(sim.sim_state_of(fst(N), Actor)),
                      Err(_) => false ]),
                Err(_) => true ])))))).
evidence := [universal, universal].
```

#### AC-PHY-046.2 — Two instances of one asset build with distinct collider ids

- **Criterion:** Two `InstanceBuild` entries of one asset, which name the same owner nodes, build without any refusal. Each collider of the
  asset yields two `ColliderId` values with equal `collider` and distinct `instance` (`Some(0)` and `Some(1)`, `sandbox-control.md` §2.1),
  and both appear in `SimState::collider_ids`. This holds for 100% of the instance pairs of the golden scenes.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Inp, scene_build_input, all(K, id(collider),
        holds(scene.one_asset_pair_with_collider(Inp, K))
        => holds(case(build_scene(Inp),
              [ Ok(St) => ColliderId(Some(0), K) \== ColliderId(Some(1), K)
                          and map.has(collider_ids(St), ColliderId(Some(0), K)) and map.has(collider_ids(St), ColliderId(Some(1), K)),
                Err(_) => false ])))).
evidence := universal.
```

### REQ-PHY-047 — Heightfield colliders

- **Statement:** A `Heightfield` collider is a static height grid. It is validated at build, and contacts with convex colliders are two-triangle hulls per cell (`colliders.md` §1, §4.4; ADR-0614).
- **Priority:** must

#### AC-PHY-047.1 — Heightfield validation

- **Criterion:** A heightfield with `nx = 1`, or with `heights.len() != nx · nz`, or with a non-finite height, fails with `err:physics.collider_invalid_shape` and `path` naming the field.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, collider_add_args, all(Nx, u32, all(Nz, u32, all(Cell, f64, all(Hs, array(f64), all(Rp, replica_id,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.stored.exists(S, project(A), document(A))
              and asset.exists(S, document(A), asset(A)) and collider.owner_in_asset(S, document(A), asset(A), owner(A))
              and shape(A) == Heightfield(Nx, Nz, Cell, Hs)
              and (Nx == 1 or array.len(Hs) \== Nx * Nz or array.any(Hs, H => (\+ f64.finite(H)))))
        => holds((R is cmd:physics.collider_add(project(A), document(A), asset(A), owner(A), shape(A), local(A), role(A), material(A), layer(A), mask(A), Rp, S),
                  case(R, [Err(E1) => E1 == "physics.collider_invalid_shape", _ => false])
                  and ((Nx == 1 and err.detail(R, "path") == "nx")
                       or ((array.len(Hs) \== Nx * Nz or array.any(Hs, H => (\+ f64.finite(H)))) and err.detail(R, "path") == "heights"))))))))))).
evidence := universal.
```

#### AC-PHY-047.2 — Sphere resting on a flat heightfield

- **Criterion:** A sphere of radius 0.1 m above a flat heightfield at height 0 settles, after 300 steps, with its centre at height 0.1 m within an absolute `1e-4` m.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-4` m)

```formal
statement := holds(f64.abs(y(solver.rigid_position(array.at(rigids(sim.sim_state_of(sim.stepped_state(fixture.sphere_over_flat_heightfield(0.1, 0.0), fixture.sandbox_actor, 300), fixture.sandbox_actor)), 0))) - 0.1)
        =< 1.0e-4).
evidence := concrete.
```

#### AC-PHY-047.3 — Candidate cap

- **Criterion:** A convex collider whose XZ box covers more than `MAX_HEIGHTFIELD_CANDIDATES` triangles fails the step with `err:sim.limit_exceeded` and `limit` equal to `MAX_HEIGHTFIELD_CANDIDATES`, with the state unchanged.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, sim_state, all(A, u32, all(B, u32,
        holds(case(shape(array.at(colliders(S), B)),
              [ Heightfield(Nx, Nz, Cell, _) =>
                    ( array.len(collider.hf_candidates(S, A, B, Nx, Nz, Cell)) > limit.max_heightfield_candidates
                      -> case(collider.heightfield_manifolds(S, A, B),
                              [ Err(E) => E == "sim.limit_exceeded"
                                          and err.detail(collider.heightfield_manifolds(S, A, B), "limit") == limit.max_heightfield_candidates,
                                _ => false ])
                      ; true ),
                _ => true ]))))).
evidence := universal.
```

### REQ-PHY-048 — Recording persistence and reload

- **Statement:** A stopped recording is stored as an immutable project-store object under its content hash, with no revision. `sim.load_recording` starts a session from its initial state (`recording-modes.md` §2.4).
- **Priority:** must

#### AC-PHY-048.1 — Stored recording round-trips

- **Criterion:** After `sim.record_stop`, the stored object decodes (`encoding.md` §2) to a `SimRecording` whose `hash` equals the stored key and whose re-encoding is byte-identical.
- **Verification:** round-trip.
- **Class:** exact

```test
kind := round_trip.
given := [recording.found(S, Actor, Rec), recording.stored_bytes(S, Rec) == Obj].
forward := decode(Obj).
backward := enc(Recording).
expect := [hash(decode(Obj)) == Rec, enc(decode(Obj)) == Obj].
```

#### AC-PHY-048.2 — Load restores the initial state

- **Criterion:** After `sim.load_recording` of a recording whose `initial.step` is 0, `qry:sim.state` returns a `state_hash` equal to the recording's `initial` hash, with mode `Paused`.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [recording.found(S, Actor, Rec), step(initial(recording.decoded(S, Rec))) == 0].
do := [cmd:sim.load_recording(Rec, Actor, S1), qry:sim.state(Actor, S2)].
expect := [case(qry:sim.state(Actor, S2), [Ok(Sm) => state_hash(Sm) == initial_hash(recording.decoded(S, Rec)) and mode(Sm) == Paused(), Err(_) => false])].
```

#### AC-PHY-048.3 — Corrupt object is refused

- **Criterion:** Flipping one byte of a stored recording object makes `sim.load_recording` fail with `err:sim.recording_corrupt`, and the session is unchanged.
- **Verification:** fuzz.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(Rec, content_hash, all(B, u32,
        holds(recording.found(S, Actor, Rec) and B < array.len(recording.stored_bytes(S, Rec)))
        => holds(case(cmd:sim.load_recording(Rec, Actor, recording.byte_flipped(S, Rec, B)), [Err(E1) => E1 == "sim.recording_corrupt", _ => false])))))).
evidence := universal.
```

### REQ-PHY-049 — Recordings list

- **Statement:** `qry:sim.recordings` lists every stored recording and bake, read-only (`queries.md`, `recording-modes.md` §2.4).
- **Priority:** should

#### AC-PHY-049.1 — Listing matches the store

- **Criterion:** After one recording and one bake of it are stored, `qry:sim.recordings` returns two entries in hash order whose kinds are `Recording` and `Baked`, and the store has the same objects.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture("one recording and one bake of it stored", 2)].
do := [qry:sim.recordings(Actor, S)].
expect := [case(qry:sim.recordings(Actor, S), [Ok(Es) => array.len(Es) == 2 and array.map(Es, E => hash(E)) == array.sort(array.map(Es, E => hash(E))), Err(_) => false]),
           case(qry:sim.recordings(Actor, S), [Ok(Es) => array.count(Es, E => kind(E) == Recording()) == 1 and array.count(Es, E => case(kind(E), [Baked(_, _) => true, _ => false])) == 1, Err(_) => false]),
           case(qry:sim.recordings(Actor, S), [Ok(Es) => array.sort(array.map(Es, E => hash(E))) == array.sort(recording.store_hashes(S)), Err(_) => false])].
```
