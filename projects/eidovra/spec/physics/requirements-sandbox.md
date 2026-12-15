# Requirements: sandbox control, field and material defaults, shape and joint extensions

Owner: PHY. These requirements were added by round 2 (integrator WG-6577) to cover rulings R2.5, R2.7, R2.12, R2.2, R2.10,
R6.8, ADR-0616 to ADR-0621. Statements refer to `sandbox-control.md`, `commands.md`, `forces-fields.md`, `colliders.md`, `constraints.md`.

### REQ-PHY-050 — Field and material defaults are authored and changed through commands

- **Statement:** The asset-level default physical material and the default force fields are stored in `PhysicsDefaults` and changed only by
  `cmd:physics.material_set` and `cmd:physics.force_default_set` (`commands.md` §2, `forces-fields.md` §1 and §2).
- **Priority:** must

#### AC-PHY-050.1 — Material set is undoable

- **Criterion:** `cmd:physics.material_set` with a valid `PhysicalMaterial` followed by undo restores the previous `PhysicsDefaults::material` bit for bit.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, material_set_args, all(Actor, actor_id,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.in_state(S, document(A))
              and asset.exists(S, document(A), asset(A)) and (\+ material.invalid(material(A))) and (\+ sim.running_for_asset(S, asset(A))))
        => holds(case(cmd:physics.material_set(project(A), document(A), asset(A), material(A), S),
              [ Ok(N) => enc.physical_material(material(physics.defaults_of(history.undone_state(fst(N), Actor, document(A)), document(A), asset(A))))
                         == enc.physical_material(material(physics.defaults_of(S, document(A), asset(A)))),
                Err(_) => false ]))))).
evidence := universal.
```

#### AC-PHY-050.2 — Force default set refuses an invalid field

- **Criterion:** `cmd:physics.force_default_set` with a `Wind` field whose `gust.amplitude` (`WindField::gust`, `GustSpec::amplitude`, `forces-fields.md` §2) is negative, or greater than 100 m/s, fails with `err:physics.invalid_parameter` and leaves `PhysicsDefaults` unchanged. Valid amplitudes are in `[0, 100]`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, force_default_set_args, all(W, wind_field,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.in_state(S, document(A))
              and asset.exists(S, document(A), asset(A))
              and array.any(fields(A), F => F == Wind(W))
              and (amplitude(gust(W)) < 0.0 or amplitude(gust(W)) > 100.0))
        => holds(case(cmd:physics.force_default_set(project(A), document(A), asset(A), fields(A), S), [Err(E1) => E1 == "physics.invalid_parameter", _ => false]))))).
evidence := universal.
```

### REQ-PHY-051 — Joint limits follow RIG exactly

- **Statement:** Every RIG `JointLimit` (`Fixed`, `Hinge`, `Ball`, `Free`) maps to the PHY constraints of `bodies.md` §5 with its parameters unchanged (ADR-0620).
- **Priority:** must

#### AC-PHY-051.1 — Ball maps to cone-twist

- **Criterion:** For a `Ball { swing_y: 0.6, swing_z: 0.4, twist_min: -0.5, twist_max: 0.5 }` joint, the built state contains one `Ball` and one `ConeTwist` constraint with those four values and `axis`, `y_axis`, `z_axis` equal to the bone-local axes.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(A, endpoint, all(B, endpoint,
        holds(array.count(bodies.joint_constraints(Ball(0.6, 0.4, -0.5, 0.5), A, B), K => K == Ball(_, _)) == 1
              and array.count(bodies.joint_constraints(Ball(0.6, 0.4, -0.5, 0.5), A, B), K => K == ConeTwist(_, _, _, _, _, _, _, _, _, _, _)) == 1
              and array.all(bodies.joint_constraints(Ball(0.6, 0.4, -0.5, 0.5), A, B),
                    K => case(K, [ ConeTwist(_, _, Ax, Y, Z, Sy, Sz, Tn, Tx, _, _) =>
                                     Ax == v3.make(1.0, 0.0, 0.0) and Y == v3.make(0.0, 1.0, 0.0) and Z == v3.make(0.0, 0.0, 1.0)
                                     and Sy == 0.6 and Sz == 0.4 and Tn == -0.5 and Tx == 0.5,
                                   _ => true ]))))).
evidence := universal.
```

#### AC-PHY-051.2 — Cone-twist holds the swing limit

- **Criterion:** A child whose centre of mass lies off its cone-twist pivot along the bone, with `swing_y = 0.6` and `swing_z = 0.4`, is
  released at `θ_y = 0` under gravity alone. No torque input exists (`SimInput` has no torque variant and no command applies a torque;
  forces act at the centre of mass, `solver.md` §2 step 1), so the torque about the pivot is the lever arm of gravity. The child settles
  with `θ_y ≤ 0.6 + 1e-3` rad after 600 steps.
- **Verification:** numerical.
- **Class:** approximate

```formal
statement := holds(constraint.cone_swing_theta_y(sim.sim_state_of(sim.stepped_state(fixture.cone_twist_offset_com(0.6, 0.4), fixture.sandbox_actor, 600), fixture.sandbox_actor), 0)
        =< 0.6 + 1.0e-3).
evidence := concrete.
```

### REQ-PHY-052 — Anchored and articulated roots are stable across rebuilds

- **Statement:** Command payloads that name a body or an anchor use `BodyId` and `AnchorRef` (`sandbox-control.md` §2), resolved against the build table of the session (ADR-0618). The recorded `SimInput` values and the `SimState` tables hold the `BodyRef` and the target index that the command resolved at its own time (`sandbox-control.md` §2).
- **Priority:** must

#### AC-PHY-052.1 — Body identity survives a rebuild

- **Criterion:** After `sim.reset` of the same authored data, `sim.apply_impulse` with the same `BodyId` acts on the body with the same `BodyId`, and the `SimState::bodies` table maps that id to the same `rigids` index.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [sim.exists(S0, Actor), map.has(bodies(sim.sim_state_of(S0, Actor)), Body)].
do := [cmd:sim.reset(Actor, S0), cmd:sim.apply_impulse(Body, Impulse, At, AtStep, Actor, S1)].
expect := [array.any(sim.pending_of(S2, Actor), I => sim.input_body(I) == Some(sim.body_ref_of(S1, Actor, Body))),
           map.get(bodies(sim.sim_state_of(S1, Actor)), Body) == map.get(bodies(sim.sim_state_of(S0, Actor)), Body)].
```

#### AC-PHY-052.2 — Unknown identifiers are refused

- **Criterion:** `sim.drag_attachment` with an `AnchorRef` not in `SimState::anchor_ids` fails with `err:sim.anchor_not_found` and the state is unchanged.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, drag_attachment_args, all(Actor, actor_id,
        holds(sim.exists(S, Actor) and (\+ array.any(anchor_ids(sim.sim_state_of(S, Actor)), R => R == anchor(A))))
        => holds(case(cmd:sim.drag_attachment(anchor(A), position(A), at_step(A), Actor, S), [Err(E1) => E1 == "sim.anchor_not_found", _ => false]))))).
evidence := universal.
```

#### AC-PHY-052.3 — Every anchor target has exactly one identity

- **Criterion:** For 1000 random scenes with Pinned chain roots, authored `Anchor` constraints and anchored bodies, `anchor_ids` and
  `anchor_targets` have equal length, each `anchor_ids` entry is one `AnchorRef` that resolves to its target, and `qry:sim.body` lists a
  `RootPinned` for every Pinned chain root, 100%.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(C, phy.sandbox_scene_case,
        holds((St is sim.sim_state_of(app_state(C), actor(C)),
               array.len(anchor_ids(St)) == array.len(anchor_targets(St)))))
    & all(C, phy.sandbox_scene_case,
        holds((St is sim.sim_state_of(app_state(C), actor(C)),
               (\+ array.has_repeat(anchor_ids(St)))
               and array.all(array.range(0, array.len(anchor_ids(St))),
                     I => sim.anchor_index(app_state(C), actor(C), array.at(anchor_ids(St), I)) == I))))
    & all(C, phy.sandbox_scene_case,
        holds((St is sim.sim_state_of(app_state(C), actor(C)),
               array.all(map.keys(bodies(St)),
                     B => (\+ body.pinned(sim.body_table(app_state(C), actor(C)), map.get(bodies(St), B)))
                          or case(qry:sim.body(B, actor(C), app_state(C)),
                                  [ Ok(V) => array.any(anchors(V), R => R == RootPinned(owner(B))), Err(_) => false ]))))).
evidence := [sampled(gen.PinnedAnchorScene, 1000), sampled(gen.PinnedAnchorScene, 1000), sampled(gen.PinnedAnchorScene, 1000)].
```

### REQ-PHY-053 — Ellipsoid and convex hull colliders

- **Statement:** `ColliderShape` has `Ellipsoid` and `ConvexHull` variants with the support, volume and validation rules of `colliders.md` §1 and §4.2 (ADR-0617).
- **Priority:** must

#### AC-PHY-053.1 — Hull of a cube has the cube's volume

- **Criterion:** A `ConvexHull` built from the eight corners of a 1 m cube has volume 1 m³ within `1e-12` and inertia equal to that of the cube within `1e-12`.
- **Verification:** unit.
- **Class:** approximate

```formal
statement := all(M, f64,
        holds((Vs is [v3.make(-0.5, -0.5, -0.5), v3.make(0.5, -0.5, -0.5), v3.make(-0.5, 0.5, -0.5), v3.make(0.5, 0.5, -0.5),
                      v3.make(-0.5, -0.5, 0.5), v3.make(0.5, -0.5, 0.5), v3.make(-0.5, 0.5, 0.5), v3.make(0.5, 0.5, 0.5)],
               I is bodies.inertia_hull(M, Vs), J is bodies.inertia_box(M, 1.0, 1.0, 1.0),
               f64.abs(bodies.volume_hull(Vs) - 1.0) =< 1.0e-12
               and f64.abs(x(I) - x(J)) =< 1.0e-12 and f64.abs(y(I) - y(J)) =< 1.0e-12 and f64.abs(z(I) - z(J)) =< 1.0e-12))).
evidence := universal.
```

#### AC-PHY-053.2 — Hull validation bounds

- **Criterion:** A `ConvexHull` with 33 vertices, or with 3 vertices, is rejected with `err:physics.collider_invalid_shape` (`path` `vertices`).
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, collider_add_args, all(Vs, array(v3), all(Rp, replica_id,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.stored.exists(S, project(A), document(A))
              and asset.exists(S, document(A), asset(A)) and collider.owner_in_asset(S, document(A), asset(A), owner(A))
              and shape(A) == ConvexHull(Vs) and (array.len(Vs) == 33 or array.len(Vs) == 3))
        => holds((R is cmd:physics.collider_add(project(A), document(A), asset(A), owner(A), shape(A), local(A), role(A), material(A), layer(A), mask(A), Rp, S),
                  case(R, [Err(E1) => E1 == "physics.collider_invalid_shape", _ => false]) and err.detail(R, "path") == "vertices")))))).
evidence := universal.
```

### REQ-PHY-054 — ConeTwist constraint

- **Statement:** `ConstraintKind::ConeTwist` projects the swing ellipse and the twist range of `constraints.md` §3.8, which is the RIG clamp of `rigging/transform-fk.md` §3.3 (ADR-0620).
- **Priority:** must

#### AC-PHY-054.1 — Twist is clamped

- **Criterion:** With `twist_max = 0.3`, a child rotated 1.0 rad about the twist axis relative to its parent returns to twist 0.3 rad (within `1e-6`) after one step of 4 substeps with `alpha = 0`.
- **Verification:** numerical.
- **Class:** approximate

```formal
statement := holds(f64.abs(constraint.cone_twist(sim.sim_state_of(sim.stepped_state(fixture.cone_twist_pair(0.3, 1.0, 4, 0.0), fixture.sandbox_actor, 1), fixture.sandbox_actor), 0) - 0.3)
        =< 1.0e-6).
evidence := concrete.
```

### REQ-PHY-055 — Ticks become step counts in the core

- **Statement:** `Command::App(AppCommand::Tick { now })` is handled by the core: the core computes `steps_owed` with integer accounting and runs exactly that many steps (`sandbox-control.md` §1, ADR-0616).
- **Priority:** must

#### AC-PHY-055.1 — Ticks accumulate exactly

- **Criterion:** For ticks at `now` values whose sum of intervals is `T` microseconds, the total number of steps run equals `floor(T · step_rate / 1e6)` for every `step_rate` in the set {60, 120, 240}.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(Ns, array(i64),
        holds(array.len(Ns) >= 1 and array.sort(Ns) == Ns
              and ((array.at(Ns, array.len(Ns) - 1) - array.at(Ns, 0)) * 1000) * 240 < 1000000 * limit.max_steps_per_command)
        => holds(array.all([60, 120, 240],
              R => fst(sandbox.ticks_run(sandbox.play_accounted(array.at(Ns, 0), R), Ns, R, limit.max_steps_per_command))
                   == (((array.at(Ns, array.len(Ns) - 1) - array.at(Ns, 0)) * 1000) * R) / 1000000))).
evidence := universal.
```

#### AC-PHY-055.2 — Backwards clock runs no steps

- **Criterion:** A `Tick` with `now` earlier than the previous tick runs zero steps and leaves `tick_accounted` unchanged.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Ns, array(i64), all(R, u32,
        holds(array.len(Ns) >= 2 and 30 =< R and R =< 1000
              and array.at(Ns, array.len(Ns) - 1) < array.at(Ns, array.len(Ns) - 2)
              and ((array.at(Ns, array.len(Ns) - 2) - array.at(Ns, 0)) * 1000) * R < 1000000 * limit.max_steps_per_command)
        => holds(sandbox.ticks_run(sandbox.play_accounted(array.at(Ns, 0), R), Ns, R, limit.max_steps_per_command)
                 == sandbox.ticks_run(sandbox.play_accounted(array.at(Ns, 0), R), array.take(Ns, array.len(Ns) - 1), R, limit.max_steps_per_command)))).
evidence := universal.
```

#### AC-PHY-055.3 — The first tick after play owes zero steps at any host time

- **Criterion:** `sim.play` with `SimPlayArgs { now }` at `now = 4 × 10^9` ms (`Timestamp`, so `now_us = 4 × 10^12`) and `step_rate = 120` sets
  `tick_accounted = 4 × 10^12 × 120`. The tick at the same `now` runs 0 steps. The tick at `now + 1000` ms runs exactly 120 steps. A `sim.set_config` rebuild at step 0 between them keeps
  `tick_accounted`, so the rebuilt `SimState` has the same value.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(sandbox.play_accounted(4000000000, 120) == 4000000000000 * 120
              and sandbox.steps_owed(sandbox.play_accounted(4000000000, 120), sandbox.now_us(4000000000), 120, limit.max_steps_per_command) == 0
              and sandbox.steps_owed(sandbox.play_accounted(4000000000, 120), sandbox.now_us(4000000000 + 1000), 120, limit.max_steps_per_command) == 120)
    & all(S, app_state, all(Actor, actor_id, all(Cfg, sim_config,
        holds(sim.exists(S, Actor) and (\+ sim.job_active(S, Actor)) and step(sim.sim_state_of(S, Actor)) == 0
              and step_rate(config(sim.sim_state_of(S, Actor))) == 120)
        => holds(case(cmd:sim.play(Timestamp(4000000000), Actor, S),
              [ Ok(P) => tick_accounted(sim.sim_state_of(fst(P), Actor)) == 4000000000000 * 120
                         and case(cmd:sim.set_config(Cfg, Actor, fst(P)),
                                  [ Ok(N) => tick_accounted(sim.sim_state_of(fst(N), Actor)) == tick_accounted(sim.sim_state_of(fst(P), Actor)),
                                    Err(_) => true ]),
                Err(_) => false ]))))).
evidence := [concrete, universal].
```

### REQ-PHY-056 — Per-boundary inputs carry the step index

- **Statement:** `sim.apply_force`, `sim.apply_impulse`, `sim.move_collider`, `sim.drag_attachment` and `sim.drag_release` carry `at_step` and are refused unless it equals the session's next step (`sandbox-control.md` §2, ADR-0618).
- **Priority:** must

#### AC-PHY-056.1 — Stale step index is refused

- **Criterion:** `sim.apply_force` with `at_step` one less than the next step fails with `err:sim.input_out_of_range` and the session is unchanged.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(A, apply_force_args,
        holds(sim.exists(S, Actor) and sim.body_exists(S, Actor, body(A)) and sim.body_dynamic(S, Actor, body(A))
              and sim.next_step(S, Actor) >= 1 and at_step(A) == sim.next_step(S, Actor) - 1)
        => holds(case(cmd:sim.apply_force(body(A), force(A), steps(A), at_step(A), Actor, S), [Err(E1) => E1 == "sim.input_out_of_range", _ => false]))))).
evidence := universal.
```

#### AC-PHY-056.2 — Drag release restores rest

- **Criterion:** After `sim.drag_attachment` moves an anchor target and `sim.drag_release` of the same `AnchorRef`, `SimState::anchor_targets[i]` equals `SimState::anchor_rest[i]`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(Actor, actor_id, all(Rf, anchor_ref, all(P, v3,
        holds(sim.exists(S, Actor) and sim.anchor_exists(S, Actor, Rf) and v3.finite(P) and (\+ sim.job_active(S, Actor)))
        => holds(case(cmd:sim.drag_attachment(Rf, P, sim.next_step(S, Actor), Actor, S),
              [ Ok(N1) => case(cmd:sim.drag_release(Rf, sim.next_step(S, Actor), Actor, fst(N1)),
                    [ Ok(N2) => (Sn is sim.sim_state_of(sim.stepped_state(fst(N2), Actor, 1), Actor),
                                 array.at(anchor_targets(Sn), sim.anchor_index(S, Actor, Rf)) == array.at(anchor_rest(Sn), sim.anchor_index(S, Actor, Rf))),
                      Err(_) => false ]),
                Err(_) => false ])))))).
evidence := universal.
```

### REQ-PHY-057 — Sandbox state errors and the default-set commands are defined

- **Statement:** `err:sim.running` is raised by every description edit while a simulation is `Running` (`frontend/workspaces/physics-experimentation.md` §6), and `cmd:physics.material_set` and `cmd:physics.force_default_set` are defined in `commands.md` §2.
- **Priority:** must

#### AC-PHY-057.1 — Description edit while running is refused

- **Criterion:** With a session in state `Running`, `cmd:physics.material_set` fails with `err:sim.running` and no `PhysicsDefaults` change occurs.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [sim.running_for_asset(S, Asset), (\+ material.invalid(Material))].
do := [cmd:physics.material_set(Project, Document, Asset, Material, S)].
expect := [case(cmd:physics.material_set(Project, Document, Asset, Material, S), [Err(E1) => E1 == "sim.running", _ => false])].
```

### REQ-PHY-058 — Canonical encoding round trip

- **Statement:** Every stored or hashed PHY type has one canonical encoding that decodes to an equal value and re-encodes to the same bytes (`encoding.md` §1, ADR-0621).
- **Priority:** must

#### AC-PHY-058.1 — Round trip of every encoded type

- **Criterion:** For the golden scenes G1 to G11, `decode(encode(x)) == x` and `encode(decode(encode(x))) == encode(x)` for every encoded type of `encoding.md` §2, and a trailing byte is rejected.
- **Verification:** round-trip.
- **Class:** exact

```test
kind := round_trip.
given := [fixture("golden scenes G1 to G11", 11), fixture("encoded types of encoding.md section 2, rows 0x01 to 0x0D", 13)].
forward := enc(X).
backward := decode(Bytes).
expect := [decode(enc(X)) == X, enc(decode(enc(X))) == enc(X),
           case(decode(array.concat(enc(X), [0])), [Err(_) => true, Ok(_) => false])].
```

### REQ-PHY-059 — One damping parameter per spring

- **Statement:** A `Spring` is damped only by its `damping_force` (`constraints.md` §3.2), and a `Spring` has no `damping` field (`constraints.md` §5, ADR-1167 decision 7).
- **Priority:** must

#### AC-PHY-059.1 — Spring damping is not doubled

- **Criterion:** The authored and resolved forms of a `Spring` have no `damping` field, so a second damping value cannot be stated; a `Spring` with `damping_force = 2` has the velocity damping rate `ζ = damping_force · (w_a + w_b)` of `constraints.md` §3.2 and no second damping term, 100% of cases.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(H, f64, all(St, sim_state, all(C, int,
        holds(H > 0.0 and C >= 0 and C < array.len(constraints(St)) and alive(array.at(constraints(St), C)))
        => holds(case(kind(array.at(constraints(St), C)),
              [ Spring(A, B, _, _, Df) =>
                    ( Df == 2.0 -> constraint.damped(H, St, C) == constraint.damp_pair(St, H, A, B, Df, true) ; true ),
                _ => true ]))))).
evidence := universal.
```

#### AC-PHY-059.2 — Spring relative velocity decays at the stated rate

- **Criterion:** A `Spring` with `damping_force = 2` N·s/m and `w_a + w_b = 1` kg⁻¹ at `h = 1/480` s, with no other
  force, has rate `ζ = 2` s⁻¹ (`constraints.md` §3.2). One damping application (`constraints.md` §5 steps 1 to 3) takes a relative normal
  velocity of `1` m/s to `1 − 1/240` m/s within `1e-12` m/s. After 480 applications the relative normal velocity is `(1 − 1/240)^480` times its start
  value within a relative `1e-9`, 100% of cases.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-12` m/s; relative tolerance `1e-9`)

```formal
statement := all(Wa, f64, all(Wb, f64,
        holds(Wa >= 0.0 and Wb >= 0.0 and Wa + Wb == 1.0)
        => holds(constraint.spring_rate(2.0, Wa, Wb) == 2.0
                 and f64.abs(constraint.damped_relative_velocity(1.0, constraint.spring_rate(2.0, Wa, Wb), 1.0 / 480.0, Wa, Wb, 1) - (1.0 - 1.0 / 240.0)) =< 1.0e-12
                 and f64.abs(constraint.damped_relative_velocity(1.0, constraint.spring_rate(2.0, Wa, Wb), 1.0 / 480.0, Wa, Wb, 480) - f64.pow(1.0 - 1.0 / 240.0, 480))
                     =< 1.0e-9 * f64.pow(1.0 - 1.0 / 240.0, 480)))).
evidence := universal.
```

### REQ-PHY-060 — Zero directions and manifold kinds are defined by one rule each

- **Statement:** Every support call with a zero direction returns the rule of `colliders.md` §4.2 step 1, and every convex kind against a `Static` `Plane` produces the manifold of `colliders.md` §5.1 (ADR-0617).
- **Priority:** must

#### AC-PHY-060.1 — Coincident centres resolve without NaN

- **Criterion:** For a sphere and a box whose centres coincide, GJK and EPA return a separation of `−(r + half_extent_min)` along the positive world direction of the box axis of the smallest half extent (the lower axis index on a tie), the nearest-face rule of `colliders.md` §10.5 (ADR-1167 follow-up, Q-E4), with `degenerate_projections` increased by one, and no result is NaN, over 200 random radii and half extents. For half extents `(0.5, 2, 3)` the normal is `(1, 0, 0)`; for `(2, 0.5, 0.5)` it is `(0, 1, 0)` (the tie of `y` and `z` goes to `y`); for an unrotated cube it is `(1, 0, 0)`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(C, phy.sphere_box_case,
        holds((R is narrow.gjk_full(world(C), Sphere(radius(C)), world(C), Box(half_extents(C))),
               fst(fst(R)) == 0.0 - (radius(C) + collider.min_of3(half_extents(C)))
               and snd(fst(R)) == quat.rotate(rotation(world(C)), narrow.axis_dir(narrow.min_axis(half_extents(C))))
               and fst(snd(R)) == 1
               and f64.finite(fst(fst(R))) and v3.finite(snd(fst(R))))))
    & all(Rad, f64, all(Hc, f64,
        holds(limit.min_radius =< Rad and Rad =< limit.max_radius and limit.min_radius =< Hc and Hc =< limit.max_radius)
        => holds(snd(fst(narrow.gjk_full(solver.unit_transform, Sphere(Rad), solver.unit_transform, Box(v3.make(0.5, 2.0, 3.0))))) == v3.make(1.0, 0.0, 0.0)
                 and snd(fst(narrow.gjk_full(solver.unit_transform, Sphere(Rad), solver.unit_transform, Box(v3.make(2.0, 0.5, 0.5))))) == v3.make(0.0, 1.0, 0.0)
                 and snd(fst(narrow.gjk_full(solver.unit_transform, Sphere(Rad), solver.unit_transform, Box(v3.make(Hc, Hc, Hc))))) == v3.make(1.0, 0.0, 0.0)))).
evidence := [sampled(gen.SphereBoxCase, 200), universal].
```

#### AC-PHY-060.2 — Manifold size and order per kind against a plane

- **Criterion:** Over 500 random poses of a capsule, a cylinder, an ellipsoid and a 16-vertex convex hull against a `Static` plane, the manifold has between 1 and 4 points, the first point is the deepest support, and the points are in the order of `colliders.md` §5.1 step 5, 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(K, phy.convex_plane_kind, all(C, phy.convex_plane_pose,
        holds(fst(collider.separation(pose_state(C), 0, 1)) < collider.margin_of(pose_state(C)))
        => holds((St is pose_state(C),
                  Ms is collider.pair_manifold(St, 0, 1),
                  Qs is collider.points_of(collider.world(St, 0), shape(array.at(colliders(St), 0)),
                                           collider.world(St, 1), shape(array.at(colliders(St), 1)),
                                           snd(collider.separation(St, 0, 1))),
                  array.len(Ms) == 1
                  and array.len(points(array.at(Ms, 0))) >= 1 and array.len(points(array.at(Ms, 0))) =< 4
                  and snd(array.at(Qs, 0)) == collider.min_sep(Qs)
                  and array.map(points(array.at(Ms, 0)), Q1 => position(Q1)) == array.map(Qs, Q2 => fst(Q2)))))).
evidence := sampled_each(gen.ConvexPlanePose, 500).
```

#### AC-PHY-058.2 — Encoding rows match the Rust declarations

- **Criterion:** For every struct and enum that `encoding.md` §2 names (rows `0x01` to `0x0D`), the field list of its row equals the field
  list of its Rust declaration in name, order and type, with `hash` fields excluded as §2 states. A test compares the two lists for every
  row, and a row that lacks a declared field, or that lists an undeclared one, fails the test.
- **Verification:** round-trip (the field lists are compared by a test).
- **Class:** exact

```test
kind := round_trip.
given := [fixture("encoding.md section 2, rows 0x01 to 0x0D", 13)].
forward := rust_field_list(T).
backward := row_field_list(T).
expect := [rust_field_list(T) == row_field_list(T), (rust_field_list(T) \== row_field_list(T)) => test_fails(T)].
```

