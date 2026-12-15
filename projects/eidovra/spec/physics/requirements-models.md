# Requirements: forces, behaviour models, sandbox, recording, modes and performance

Owner: PHY. These requirements cover `forces-fields.md`, `models.md`, `commands.md`, `queries.md`, `recording-modes.md`,
`performance.md` and the limits of `sim-state.md` §8.

### REQ-PHY-022 — Gravity and linear drag

- **Statement:** Gravity acts as `m · g · gravity_scale` and linear drag as `−c · v` (`forces-fields.md` §4).
- **Priority:** must

#### AC-PHY-022.1 — Free fall velocity

- **Criterion:** A dynamic body with `gravity_scale = 1` released from rest has velocity `g · t` after 1 s within a relative `1e-9`, for `g = −9.81`.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1e-9`)

```formal
statement := holds((G is 0.0 - 9.81, Sess is fixture.dynamic_body(1.0), S is sim.state_after(Sess, step_rate(config(state(Sess)))),
        v3.distance(velocity(array.at(rigids(S), 0)), v3.make(0.0, G * 1.0, 0.0)) =< 1.0e-9 * f64.abs(G * 1.0))).
evidence := concrete.
```

#### AC-PHY-022.2 — Linear drag decays velocity

- **Criterion:** With `LinearDrag { coefficient: c }` and no other force, the velocity after `N` substeps equals `v0 / (1 + h c / m)^N` within a relative `1e-12`.
- **Verification:** unit.
- **Class:** approximate (relative tolerance `1e-12`)

```formal
statement := all(R, scripted_run, holds((S0 is state(run_session(R)), S1 is sim.state_after(run_session(R), run_steps(R)),
        N is run_steps(R) * substeps(config(S0)), Fd is array.at(force_fields(config(S0)), 0),
        M is solver.rigid_mass(bodies(run_session(R)), solver.rref(0)),
        Ref is v3.div(velocity(array.at(rigids(S0), 0)), f64.pow(1.0 + solver.h_of(S0) * solver.drag_of(Fd) / M, N)),
        v3.distance(velocity(array.at(rigids(S1), 0)), Ref) =< 1.0e-12 * solver.length(Ref)))).
evidence := universal.
```

### REQ-PHY-023 — Wind is a seeded pure function with zero-mean gusts

- **Statement:** The wind velocity at a position and time is a pure function of the seed, the position and the time, built from the octave sum of
  `forces-fields.md` §3. Gust components are bounded by the amplitude and have zero mean over seeds.
- **Priority:** must

#### AC-PHY-023.1 — Evaluation order does not matter

- **Criterion:** For 1000 random `(seed, x, t)` triples, the wind velocity evaluated in forward order and in reverse order is bit-identical.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(C, array(pair(wind_field, pair(v3, f64))), holds(array.len(C) == 1000)
    => holds(array.all(array.range(0, array.len(C)), K => forces.wind_velocity(fst(array.at(C, K)), fst(snd(array.at(C, K))), snd(snd(array.at(C, K))))
        == array.at(array.map(array.range(0, array.len(C)), J => forces.wind_velocity(fst(array.at(C, array.len(C) - 1 - J)), fst(snd(array.at(C, array.len(C) - 1 - J))), snd(snd(array.at(C, array.len(C) - 1 - J))))), array.len(C) - 1 - K)))).
evidence := sampled(gen.WindSampleList, 1).
```

#### AC-PHY-023.2 — Gust mean is zero over seeds

- **Criterion:** For a fixed `(x, t)`, the mean of the gust components over 10,000 seeds has absolute value at most `0.02 · amplitude`.
- **Verification:** numerical — ensemble of seeds.
- **Class:** approximate (tolerance `0.02 · amplitude`)

```formal
statement := all(E, pair(array(wind_field), pair(v3, f64)), holds(array.len(fst(E)) == 10000)
    => holds(array.all([0, 1, 2], Cmp => f64.abs(array.fold(solver.fadd, 0.0, array.map(fst(E), W => amplitude(gust(W)) * forces.gust_component(W, Cmp, fst(snd(E)), snd(snd(E))))) / f64.of_int(array.len(fst(E))))
        =< 0.02 * amplitude(gust(array.at(fst(E), 0)))))).
evidence := sampled(gen.GustEnsemble, 1).
```

#### AC-PHY-023.3 — Gust components are bounded

- **Criterion:** Every gust component satisfies `|G_c| <= amplitude` for 100,000 random `(x, t)` and seeds, with no exception.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(T, pair(wind_field, pair(v3, f64)), holds(array.all([0, 1, 2], Cmp => f64.abs(amplitude(gust(fst(T))) * forces.gust_component(fst(T), Cmp, fst(snd(T)), snd(snd(T)))) =< amplitude(gust(fst(T)))))).
evidence := sampled(gen.WindSample, 100000).
```

### REQ-PHY-024 — Vegetation displacement field

- **Statement:** Vegetation cells follow the damped spring of `forces-fields.md` §6, with wind target, collider push and displacement clamp.
- **Priority:** must

#### AC-PHY-024.1 — Free oscillation period

- **Criterion:** A cell with `damping = 0`, `stiffness = 400` s⁻², no wind and no push, displaced by 0.01 m, oscillates with a period within 1% of
  `2π / 20`.
- **Verification:** numerical — measure zero crossings.
- **Class:** approximate (relative tolerance `1%`)

```formal
statement := holds((Sess is fixture.vegetation_field(400.0, 0.0, 0.0, v3.zero, 0.01), R is step_rate(config(state(Sess))),
        Xs is array.map(array.range(0, 2 * R), K => x(array.at(d(array.at(fields(sim.state_after(Sess, K)), 0)), 0))),
        P is array.zero_crossing_period(Xs, units.step_time(R)),
        f64.abs(P - 2.0 * math.pi / 20.0) =< 0.01 * (2.0 * math.pi / 20.0))).
evidence := concrete.
```

#### AC-PHY-024.2 — Wind target is approached

- **Criterion:** Under constant wind `W = (2, 0)` m/s with `wind_response = 0.05` s, `stiffness = 400` s⁻² and damping `5/s`, the cell displacement converges to
  `(0.1, 0)` m within 1% after 3 s.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1%`)

```formal
statement := holds((Sess is fixture.vegetation_field(400.0, 5.0, 0.05, v3.make(2.0, 0.0, 0.0), 0.0),
        S is sim.state_after(Sess, 3 * step_rate(config(state(Sess)))), D is array.at(d(array.at(fields(S), 0)), 0),
        f64.sqrt((x(D) - 0.1) * (x(D) - 0.1) + y(D) * y(D)) =< 0.01 * 0.1)).
evidence := concrete.
```

#### AC-PHY-024.3 — Displacement clamp holds

- **Criterion:** After every substep of 2000 steps with a random push, `|d| <= max_displacement` for every cell, 100% of substeps.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(R, scripted_run, holds(run_steps(R) == 2000)
    => holds(array.all(array.range(1, 2000 + 1), K => (S is sim.state_at(run_session(R), run_inputs(R), K),
        array.all(array.range(0, array.len(fields(sim.state_at(run_session(R), run_inputs(R), 0)))), Fi => case(kind(array.at(displacement_fields(config(S)), Fi)), [
            Vegetation(Pv) => array.all(d(array.at(fields(S), Fi)), D => f64.sqrt(x(D) * x(D) + y(D) * y(D)) =< max_displacement(Pv)),
            Water(_) => true ])))))).
evidence := universal.
```

### REQ-PHY-025 — Water height field

- **Statement:** Water follows the wave equation of `forces-fields.md` §7, with bodies as sources (`models.md` §8) and pokes as impulses, under the Courant
  limit `0.7`.
- **Priority:** must

#### AC-PHY-025.1 — Wave front speed

- **Criterion:** A single poke of 0.1 m at the centre of a 201 × 201 field with `wave_speed = 1.0` m/s and cell size `0.05` m has its front (the first cell whose
  height exceeds `1e-4` m) at distance `c · T` from the poke after `T = 1 s`, within 2 cells.
- **Verification:** numerical.
- **Class:** approximate (tolerance 2 cells)

```formal
statement := holds((Sess is fixture.single_poke_water(201, 201, 1.0, 0.05, 0.1), R is step_rate(config(state(Sess))),
        Eta is eta(array.at(fields(sim.state_after(Sess, R)), 0)),
        Hit is array.filter(array.range(0, 201 * 201), K => array.at(Eta, K) > 1.0e-4),
        array.len(Hit) > 0,
        Front is array.fold(solver.fmax, 0.0, array.map(Hit, K => 0.05 * f64.sqrt(f64.of_int(((K rem 201) - 100) * ((K rem 201) - 100) + ((K / 201) - 100) * ((K / 201) - 100))))),
        f64.abs(Front - 1.0 * 1.0) =< 2.0 * 0.05)).
evidence := concrete.
```

#### AC-PHY-025.2 — Total vertical momentum of the field is conserved

- **Criterion:** On a constructed displacement-field state with `damping = 0`, no bodies and no pokes after the first, the sum `Σ eta_v` of the cell vertical velocities is constant to a relative `1e-12` over 10,000 substeps.
- **Verification:** unit.
- **Class:** approximate (relative tolerance `1e-12`)

```formal
statement := holds((Sess is fixture.undamped_water_field(), S0 is state(Sess), Sum0 is array.fold(solver.fadd, 0.0, eta_v(array.at(fields(S0), 0))),
        array.all(array.range(1, 10000 / substeps(config(state(Sess))) + 1), K => (SK is sim.state_after(Sess, K),
            f64.abs(array.fold(solver.fadd, 0.0, eta_v(array.at(fields(SK), 0))) - Sum0) =< 1.0e-12 * f64.abs(Sum0))))).
evidence := concrete.
```

#### AC-PHY-025.3 — Courant limit rejects unstable fields

- **Criterion:** A water field with `wave_speed · h / cell_size > 0.7` is rejected with `err:sim.unstable_parameters` in 100% of cases.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Q, asset_probe, holds(array.any(displacement_fields(probe_config(Q)), Sp => case(kind(Sp), [
            Water(Pw) => wave_speed(Pw) * units.substep_length(step_rate(probe_config(Q)), substeps(probe_config(Q))) / cell_size(Sp) > 0.7,
            Vegetation(_) => false ]))
        and build.first_error(probe_state(Q), probe_actor(Q), probe_scope(Q), probe_config(Q)) == none)
    => holds(cmd:sim.init(probe_scope(Q), probe_config(Q), probe_actor(Q), probe_state(Q)) == Err("sim.unstable_parameters"))).
evidence := universal.
```

### REQ-PHY-026 — Trees bend in wind and recover

- **Statement:** A trunk or branch `BeamChain` built from bones bends under wind with a root pinned to the ground, and returns to rest after release
  (`models.md` §1, §10).
- **Priority:** must

#### AC-PHY-026.1 — Cantilever deflection

- **Criterion:** A straight chain of 16 segments of length `L = 0.1` m each with radius `r = 0.01` m, pinned at the root, with `E = 1e9` Pa, carries a constant transverse tip load `F`. For each `F` between 1 N and 10 N the tip deflection after settling is within 5% of `F (16 L)³ / (3 E I)` with `I = π r⁴ / 4` (`bodies.md` §6.1). The load is applied at step 0 and held. The tip is settled when its speed stays below `1e-4` m/s for 1 s; the test runs at `step_rate = 120` Hz with 4 substeps, and each segment uses the chain bending compliance of `bodies.md` §6.1.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `5%`)

```formal
statement := all(Fl, f64, holds(1.0 =< Fl and Fl =< 10.0) => holds((
        Sess is fixture.cantilever_chain(16, 0.1, 0.01, 1.0e9, Fl), R is step_rate(config(state(Sess))),
        Settled is array.filter(array.map(array.range(0, limit.max_steps_per_command - R), I => I + R), K => array.all(array.map(array.range(0, R), J => K - J), Q => solver.length(velocity(array.at(particles(sim.state_after(Sess, Q)), 16))) < 1.0e-4)),
        array.len(Settled) > 0,
        Tip is position(array.at(particles(sim.state_after(Sess, array.at(Settled, 0))), 16)),
        Tip0 is position(array.at(particles(state(Sess)), 16)),
        Ref is Fl * f64.pow(16.0 * 0.1, 3) / (3.0 * 1.0e9 * (math.pi * f64.pow(0.01, 4) / 4.0)),
        f64.abs(v3.distance(Tip, Tip0) - Ref) =< 0.05 * Ref))).
evidence := universal.
```

#### AC-PHY-026.2 — Root stays at the pin

- **Criterion:** The pinned root particle is within `1e-12` m of its pin position after every step of a 10,000-step wind run.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-12` m)

```formal
statement := holds((Sess is fixture.pinned_chain_in_wind(), Pin is array.at(anchor_targets(state(Sess)), 0),
        array.all(array.range(1, 10000 + 1), K => v3.distance(position(array.at(particles(sim.state_after(Sess, K)), 0)), Pin) =< 1.0e-12))).
evidence := concrete.
```

#### AC-PHY-026.3 — Elastic recovery time

- **Criterion:** The recovery criterion of `models.md` §10 is met within 3 s after release, in 100% of runs of the stated beam.
- **Verification:** replay — the recorded run is checked for the criterion.
- **Class:** approximate (ratio `0.02`)

```test
kind := replay.
given := [fixture.beam_release_recording(16, 0.1, 0.01, 1.0e9, none)].
do := [replay(fixture.beam_release_recording(16, 0.1, 0.01, 1.0e9, none))].
expect := [array.all(array.range(release_step + 3 * step_rate, recording_steps), K => models.rms_rest_distance(replayed_state(K), chain_body) =< 0.02 * models.rms_rest_distance(replayed_state(release_step), chain_body))].
```

### REQ-PHY-027 — Hair reacts to motion and wind

- **Statement:** A hair strand is a bending `ParticleChain` with a driven root, reacting to the root's motion and to wind, and damped (`models.md` §3).
- **Priority:** must

#### AC-PHY-027.1 — Strand settles after the root stops

- **Criterion:** A strand of 8 particles, segment length `0.01` m, radius `0.0005` m, particle mass `0.0002` kg, whose root follows a sinusoid of amplitude `0.02` m at `1` Hz along x for 1 s and then stops (gravity on, `step_rate = 120` Hz, 4 substeps), has its tip speed below 1% of its peak tip speed within 2 s after the stop, in every run of the stated parameters.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1%`)

```formal
statement := holds((Sess is fixture.hair_strand(8, 0.01, 0.0005, 0.0002, 0.02, 1.0), R is step_rate(config(state(Sess))), H is limit.max_steps_per_command,
        Peak is array.fold(solver.fmax, 0.0, array.map(array.range(0, H + 1), K => solver.length(velocity(array.at(particles(sim.state_after(Sess, K)), 7))))),
        array.all(array.range(3 * R, H + 1), K => solver.length(velocity(array.at(particles(sim.state_after(Sess, K)), 7))) < 0.01 * Peak))).
evidence := concrete.
```

#### AC-PHY-027.2 — Kinetic energy decays

- **Criterion:** For the strand of AC-PHY-027.1, the kinetic energy (`qry:sim.energy`, `queries.md` §2.2) falls by at least 90% within 3 s after the root stops.
- **Verification:** numerical.
- **Class:** approximate (ratio `0.1`)

```formal
statement := holds((Sess is fixture.hair_strand(8, 0.01, 0.0005, 0.0002, 0.02, 1.0), R is step_rate(config(state(Sess))), H is limit.max_steps_per_command,
        Ke0 is kinetic(sim.energy_report(sim.state_after(Sess, R))),
        array.all(array.range(4 * R, H + 1), K => kinetic(sim.energy_report(sim.state_after(Sess, K))) =< 0.1 * Ke0))).
evidence := concrete.
```

### REQ-PHY-028 — Bushes respond to a character collider

- **Statement:** Solid kinematic colliders push branch particles out with friction and no residual penetration, and the branches recover afterwards (`models.md` §4).
- **Priority:** must

#### AC-PHY-028.1 — No penetration of a kinematic capsule

- **Criterion:** While a kinematic capsule is moved through a bush in 1000 steps (`sim.move_collider` each step), no branch particle penetrates the capsule by more
  than `1e-6` m at the end of any step.
- **Verification:** property — scripted motion.
- **Class:** approximate (absolute tolerance `1e-6` m)

```formal
statement := all(R, scripted_run, holds(run_steps(R) == 1000)
    => holds(array.all(array.range(1, 1000 + 1), K => (S is sim.state_at(run_session(R), run_inputs(R), K), Nc is array.len(colliders(S)),
        array.all(array.range(0, Nc), B => array.all(array.range(0, Nc), C => ( case(follows(array.at(colliders(S), B)), [Particle(_) => true, _ => false])
              and case(shape(array.at(colliders(S), C)), [Capsule(_, _, _) => true, _ => false])
              -> 0.0 - fst(collider.separation(S, B, C)) =< 1.0e-6 ; true ))))))).
evidence := universal.
```

#### AC-PHY-028.2 — Branches recover after the character leaves

- **Criterion:** Five seconds after the capsule leaves the bush, every branch's rest-shape deviation is within 2% of its rest length.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `2%`)

```formal
statement := all(R, scripted_run, holds((S is sim.state_at(run_session(R), run_inputs(R), run_steps(R)),
        array.all(array.filter(bodies(run_session(R)), Bd => models.is_chain(Bd)), Br => models.rms_rest_distance(S, Br) =< 0.02 * models.chain_rest_length(Br))))).
evidence := universal.
```

#### AC-PHY-028.3 — A two-collider kinematic body moves as one body

- **Criterion:** A `Kinematic` rigid body with two `Capsule` colliders, moved for 600 steps by one `sim.move_collider` per step on the first
  collider along a scripted path, has after every step: a pose equal to `transform ∘ local⁻¹` of the addressed collider, bit for bit; the second
  collider's world transform equal to the body pose `∘ local`, bit for bit; and a linear velocity equal to `(p_new − p_old) / step_time`, bit for bit.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(R, scripted_run, holds(run_steps(R) == 600)
    => holds(array.all(array.range(1, 600 + 1), K => (
        S is sim.state_at(run_session(R), run_inputs(R), K), S0 is sim.state_at(run_session(R), run_inputs(R), K - 1),
        Rb is array.at(rigids(S), 0), Rb0 is array.at(rigids(S0), 0),
        case(array.at(map.get(run_inputs(R), K - 1), 0), [
            SetColliderTarget(Cid, Tf) =>
                pair(position(Rb), orientation(Rb)) == solver.body_pose_from_collider(Tf, local(array.at(colliders(S), Cid)))
                and collider.world(S, 1) == collider.place(position(Rb), orientation(Rb), local(array.at(colliders(S), 1)))
                and velocity(Rb) == bodies.kinematic_velocity(position(Rb), position(Rb0), units.step_time(step_rate(config(S)))),
            _ => false ]))))).
evidence := universal.
```

### REQ-PHY-029 — Cloth deforms under gravity and contact

- **Statement:** A `DeformableMesh` has stretch and bending from the membrane parameters, its pinned vertices stay fixed, and its vertices collide with solid colliders
  (`models.md` §5).
- **Priority:** must

#### AC-PHY-029.1 — Cloth strain under its own weight

- **Criterion:** A cloth of 32 × 32 vertices spanning `1.0` m × `1.0` m, total mass `0.5` kg, pinned along its top row, with `E = 1e9` Pa and thickness `0.002` m (`bodies.md` §6.1), has every edge strain within 1% of its rest length after settling, where settling is a maximum vertex speed below `1e-4` m/s.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1%`)

```formal
statement := holds((Sess is fixture.cloth(32, 32, 1.0, 1.0, 0.5, 1.0e9, 0.002), R is step_rate(config(state(Sess))),
        Settled is array.filter(array.map(array.range(0, limit.max_steps_per_command - R), I => I + R), K => array.all(array.map(array.range(0, R), J => K - J), Q => array.all(particles(sim.state_after(Sess, Q)), Pt => solver.length(velocity(Pt)) < 1.0e-4))),
        array.len(Settled) > 0, S is sim.state_after(Sess, array.at(Settled, 0)),
        array.all(models.cloth_edges(Sess), Ed => f64.abs(v3.distance(position(array.at(particles(S), fst(Ed))), position(array.at(particles(S), snd(Ed)))) - models.edge_rest_length(Sess, Ed))
            =< 0.01 * models.edge_rest_length(Sess, Ed)))).
evidence := concrete.
```

#### AC-PHY-029.2 — Pinned vertices do not move

- **Criterion:** Pinned vertices are within `1e-9` m of their rest positions after every step of a 2000-step run with contact.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` m)

```formal
statement := all(R, scripted_run, holds(run_steps(R) == 2000)
    => holds(array.all(array.range(1, 2000 + 1), K => (S is sim.state_at(run_session(R), run_inputs(R), K),
        array.all(pins(array.at(bodies(run_session(R)), 0)), Pn => v3.distance(position(array.at(particles(S), vertex(Pn))), position(array.at(particles(state(run_session(R))), vertex(Pn)))) =< 1.0e-9))))).
evidence := universal.
```

#### AC-PHY-029.3 — A pinned cloth vertex holds its build position bit for bit

- **Criterion:** In a cloth pinned along its top row (`PinSpec::Vertex`), every pinned vertex's position equals its build position bit for bit
  after each of 2000 steps with contact. `qry:sim.body` on the cloth's body lists one `AnchorRef::DeformablePin` per pin, in `pins` order. A
  `PinSpec::Point` on the cloth is refused with `err:physics.invalid_parameter` and `path` `pins[k]`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := (all(R, scripted_run, holds(run_steps(R) == 2000)
    => holds(array.all(array.range(1, 2000 + 1), K => (S is sim.state_at(run_session(R), run_inputs(R), K),
        array.all(pins(array.at(bodies(run_session(R)), 0)), Pn => position(array.at(particles(S), vertex(Pn))) == position(array.at(particles(state(run_session(R))), vertex(Pn))))))))
    & all(Q, asset_probe, holds(case(qry:sim.body(probe_body(Q), probe_actor(Q), probe_state(Q)),
        [Ok(Row) => array.map(pins(array.at(bodies(sim.session_of(probe_state(Q), probe_actor(Q))), 0)), Pn => DeformablePin(Pn)) == anchors(Row), Err(_) => false ])))
    & all(Q, asset_probe, holds(cmd:physics.body_set(probe_args(Q), probe_actor(Q), probe_state(Q)) == Err("physics.invalid_parameter")))).
evidence := [universal, universal, universal].
```

### REQ-PHY-030 — Flexible tails follow a driven base

- **Statement:** A tail is a bending `ParticleChain` whose root follows a RIG bone (`models.md` §6).
- **Priority:** must

#### AC-PHY-030.1 — The root equals its driver

- **Criterion:** The root particle equals the driver target of the step within `1e-12` m after every step, 100% of steps.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-12` m)

```formal
statement := all(R, scripted_run, holds(array.all(array.range(1, run_steps(R) + 1), K => (S is sim.state_at(run_session(R), run_inputs(R), K),
        case(array.at(map.get(run_inputs(R), K - 1), 0), [
            SetDriverTarget(Tp) => v3.distance(position(array.at(particles(S), 0)), Tp) =< 1.0e-12,
            _ => false ]))))).
evidence := universal.
```

#### AC-PHY-030.2 — The tip lags a sinusoidal drive

- **Criterion:** Six particles on an arc of radius `R = 0.5` m with the root driven sinusoidally, amplitude `0.05` m and frequency `1` Hz: the arc spans 0.5 rad, `E = 1e6` Pa, 120 Hz and 4 substeps. The curvature error is the maximum over interior particles of `|d − d0| / |d0|`, where `d = p0 − 2 p1 + p2` of the current positions and `d0` its rest value (`constraints.md` §3.6). The tip's peak displacement from its driven rest point is positive and smaller than the driver amplitude, and the curvature error stays within 5%.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `5%`)

```formal
statement := holds((Sess is fixture.tail_arc(6, 0.5, 0.5, 1.0e6, 0.05, 1.0), R is step_rate(config(state(Sess))),
        Root0 is position(array.at(particles(state(Sess)), 0)), Tip0 is position(array.at(particles(state(Sess)), 5)),
        Peak is array.fold(solver.fmax, 0.0, array.map(array.range(0, 2 * R + 1), K => v3.distance(position(array.at(particles(sim.state_after(Sess, K)), 5)),
            v3.add(Tip0, v3.sub(position(array.at(particles(sim.state_after(Sess, K)), 0)), Root0))))),
        0.0 < Peak and Peak < 0.05))
    & holds((Sess is fixture.tail_arc(6, 0.5, 0.5, 1.0e6, 0.05, 1.0), R is step_rate(config(state(Sess))),
        array.all(array.range(1, 2 * R + 1), K => (S is sim.state_after(Sess, K),
            array.all([1, 2, 3, 4], Ip => v3.distance(constraint.bending_d(position(array.at(particles(S), Ip - 1)), position(array.at(particles(S), Ip)), position(array.at(particles(S), Ip + 1))),
                    constraint.bending_d(position(array.at(particles(state(Sess)), Ip - 1)), position(array.at(particles(state(Sess)), Ip)), position(array.at(particles(state(Sess)), Ip + 1))))
                / solver.length(constraint.bending_d(position(array.at(particles(state(Sess)), Ip - 1)), position(array.at(particles(state(Sess)), Ip)), position(array.at(particles(state(Sess)), Ip + 1)))) =< 0.05))))).
evidence := [concrete, concrete].
```

### REQ-PHY-031 — Hanging vines break at their attachment and can be dragged

- **Statement:** A vine is a `ParticleChain` pinned to a host through an `Anchor` with a break force, and its attachment target can be moved (`models.md` §9.1, `commands.md`
  `sim.drag_attachment`).
- **Priority:** must

#### AC-PHY-031.1 — Attachment breaks at the threshold step

- **Criterion:** A vine attachment with `break_force = 5` N breaks at the first step where its force measure exceeds 5 N, in 100% of 100 scripted loads, with
  the event step equal to that step.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.vine_attachment(5.0), fixture.scripted_loads(100)].
do := [array.map(fixture.scripted_loads(100), L => solver.run_steps(bodies(fixture.vine_attachment(5.0)), constraint_keys(fixture.vine_attachment(5.0)), state(fixture.vine_attachment(5.0)), run_steps(L), run_inputs(L)))].
expect := [array.all(fixture.scripted_loads(100), L => array.any(run_events(L), E => E == ConstraintBroken(sim.first_break_step(L, 5.0))))].
```

#### AC-PHY-031.2 — Dragged attachment reaches its target

- **Criterion:** After `sim.drag_attachment` moves a pinned root target to a new point, the root reaches the target within `1e-6` m after 60 steps.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-6` m)

```formal
statement := all(Tg, v3, holds((Sess is fixture.vine_dragged(Tg), Root0 is position(array.at(particles(state(Sess)), 0)),
        ( v3.distance(Tg, Root0) =< models.chain_rest_length(array.at(bodies(Sess), 0))
          -> v3.distance(position(array.at(particles(sim.state_after(Sess, 60)), 0)), Tg) =< 1.0e-6 ; true )))).
evidence := universal.
```

### REQ-PHY-032 — Falling branches

- **Statement:** A rigid branch attached by a breakable `Hinge` falls freely after the hinge breaks, and comes to rest on colliders (`models.md` §9.2).
- **Priority:** must

#### AC-PHY-032.1 — Hinge breaks at the threshold and does not re-form

- **Criterion:** The branch's hinge breaks at the first step where the multiplier norm over `h²` exceeds 50 N, and no later step re-forms it, in 100% of scripted runs.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.branch_on_breakable_hinge(), fixture.scripted_loads(100)].
do := [array.map(fixture.scripted_loads(100), L => solver.run_steps(bodies(fixture.branch_on_breakable_hinge()), constraint_keys(fixture.branch_on_breakable_hinge()), state(fixture.branch_on_breakable_hinge()), run_steps(L), run_inputs(L)))].
expect := [array.all(fixture.scripted_loads(100), L => array.any(run_events(L), E => E == ConstraintBroken(sim.first_break_step(L, 50.0)))),
    array.all(fixture.scripted_loads(100), L => array.all(array.range(sim.first_break_step(L, 50.0), run_steps(L)), K => solver.breaks(hinge_state_at(L, K))))].
```

#### AC-PHY-032.2 — Free fall time after the break

- **Criterion:** A branch released from 2 m above a plane, with no contact before the plane, crosses the plane at time `t* = sqrt(2 · 2 / 9.81)` s, computed by linear interpolation between the two steps that bracket the crossing, within `5e-3` s.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `5e-3` s)

```formal
statement := holds((Sess is fixture.branch_above_plane(2.0), R is step_rate(config(state(Sess))),
        Ys is array.map(array.range(0, 2 * R), K => y(position(array.at(rigids(sim.state_after(Sess, K)), 0)))),
        Br is array.filter(array.range(0, 2 * R - 1), K => array.at(Ys, K) > 0.0 and array.at(Ys, K + 1) =< 0.0),
        array.len(Br) > 0, Kc is array.at(Br, 0),
        Tc is (f64.of_int(Kc) + array.at(Ys, Kc) / (array.at(Ys, Kc) - array.at(Ys, Kc + 1))) * units.step_time(R),
        f64.abs(Tc - f64.sqrt(2.0 * 2.0 / 9.81)) =< 5.0e-3)).
evidence := concrete.
```

#### AC-PHY-032.3 — Impact speed

- **Criterion:** The impact speed of AC-PHY-032.2 is within 5% of `sqrt(2 · 9.81 · 2)`.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `5%`)

```formal
statement := holds((Sess is fixture.branch_above_plane(2.0), R is step_rate(config(state(Sess))),
        Ys is array.map(array.range(0, 2 * R), K => y(position(array.at(rigids(sim.state_after(Sess, K)), 0)))),
        Br is array.filter(array.range(0, 2 * R - 1), K => array.at(Ys, K) > 0.0 and array.at(Ys, K + 1) =< 0.0),
        array.len(Br) > 0,
        V is solver.length(velocity(array.at(rigids(sim.state_after(Sess, array.at(Br, 0) + 1)), 0))),
        f64.abs(V - f64.sqrt(2.0 * 9.81 * 2.0)) =< 0.05 * f64.sqrt(2.0 * 9.81 * 2.0))).
evidence := concrete.
```

### REQ-PHY-033 — Sandbox commands and the session state machine

- **Statement:** The sandbox commands of `commands.md` §3 act on the session's simulation as stated, and the states of `sim-state.md` §6.1 hold.
- **Priority:** must

#### AC-PHY-033.1 — Reset restores the initial state

- **Criterion:** After `sim.init`, any sequence of `sim.step`, `sim.apply_force` and `sim.apply_impulse` commands, then `sim.reset`, yields a state hash equal to the hash
  right after `sim.init`, 100% of 100 random sequences.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.sandbox_app(), fixture.command_sequences(100)].
do := [array.map(fixture.command_sequences(100), Sq => app.apply_commands(fixture.sandbox_app(), Sq))].
expect := [array.all(fixture.command_sequences(100), Sq => sim.session_hash(app.apply_commands(fixture.sandbox_app(), array.concat(Sq, [cmd:sim.reset])), fixture.sandbox_actor()) == sim.session_hash(app.apply_commands(fixture.sandbox_app(), [cmd:sim.init]), fixture.sandbox_actor()))].
```

#### AC-PHY-033.2 — Every documented error case returns its code

- **Criterion:** For every sandbox command and each error code of its Errors field, a scripted invalid call returns exactly that code, 100% of the cases.
- **Verification:** unit — one table-driven test per command.
- **Class:** exact

```formal
statement := all(Rw, error_row, holds(table.call(Rw) == Err(table.code(Rw))))
    & all(Cm, sandbox_command, holds(array.all(table.error_codes(Cm), E => array.any(table.row_codes(Cm), Cd => Cd == E)))).
evidence := [exhaustive, exhaustive].
```

### REQ-PHY-034 — Applied impulses and forces have their exact effects

- **Statement:** An impulse `J` on a dynamic body changes its velocity by `J / m`; a constant force `F` applied for `k` steps changes velocity by `F · k · h_step / m` in the absence
  of other forces, where `h_step = 1 / step_rate` in the discrete sense of `solver.md` §2 (the dimensionally correct form of AC-PHY-034.2, `F · k / (m · step_rate)`, and of `solver.velocity_update` with `solver.acceleration(F, M) = F / M`).
- **Priority:** must

#### AC-PHY-034.1 — Impulse changes velocity by J over m

- **Criterion:** With gravity disabled, an impulse `J` applied before a step changes the body's velocity by `J / m` within a relative `1e-12`.
- **Verification:** unit.
- **Class:** approximate (relative tolerance `1e-12`)

```formal
statement := all(R, scripted_run, holds(pending(run_session(R)) == [ApplyImpulse(solver.rref(0), array.at(run_impulses(R), 0), None())]
        and array.len(force_fields(config(state(run_session(R))))) == 0)
    => holds((S0 is state(run_session(R)), S1 is sim.state_after(run_session(R), 1),
        M is solver.rigid_mass(bodies(run_session(R)), solver.rref(0)), J is array.at(run_impulses(R), 0),
        Dv is v3.sub(velocity(array.at(rigids(S1), 0)), velocity(array.at(rigids(S0), 0))),
        v3.distance(Dv, v3.div(J, M)) =< 1.0e-12 * solver.length(v3.div(J, M))))).
evidence := universal.
```

#### AC-PHY-034.2 — Constant force over k steps

- **Criterion:** A constant force applied for `k` steps with gravity disabled changes the velocity by `F · k / (m · step_rate)` within a relative `1e-9`, for `k` from 1 to 100.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1e-9`)

```formal
statement := all(R, scripted_run, holds(1 =< run_steps(R) and run_steps(R) =< 100
        and array.len(force_fields(config(state(run_session(R))))) == 0
        and array.any(pending(run_session(R)), Pi => case(Pi, [ApplyForce(_, _, Ks) => Ks == run_steps(R), _ => false])))
    => holds((S0 is state(run_session(R)), S1 is sim.state_after(run_session(R), run_steps(R)),
        M is solver.rigid_mass(bodies(run_session(R)), solver.rref(0)),
        Fv is case(array.at(pending(run_session(R)), 0), [ApplyForce(_, Fc, _) => Fc, _ => v3.zero]),
        Ref is v3.div(v3.scale(Fv, f64.of_int(run_steps(R))), M * f64.of_int(step_rate(config(S0)))),
        Dv is v3.sub(velocity(array.at(rigids(S1), 0)), velocity(array.at(rigids(S0), 0))),
        v3.distance(Dv, Ref) =< 1.0e-9 * solver.length(Ref)))).
evidence := universal.
```

### REQ-PHY-035 — Inspection queries are pure

- **Statement:** Every `qry:sim.*` and `qry:physics.*` query answers from the state without changing it, and reports the rows and values of `queries.md`.
- **Priority:** must

#### AC-PHY-035.1 — Queries leave the state unchanged

- **Criterion:** Over 1000 random queries issued against a running simulation, the state hash is unchanged after each query, 100%.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.running_sandbox_app(), fixture.random_queries(1000)].
do := [array.map(fixture.random_queries(1000), Qy => app.query(fixture.running_sandbox_app(), Qy))].
expect := [array.all(fixture.random_queries(1000), Qy => sim.session_hash(app.query(fixture.running_sandbox_app(), Qy), fixture.sandbox_actor()) == sim.session_hash(fixture.running_sandbox_app(), fixture.sandbox_actor()))].
```

#### AC-PHY-035.2 — Body rows equal body and particle count

- **Criterion:** `qry:sim.bodies` returns exactly `rigids.len() + particles.len()` rows, in 100% of simulations in a random set of 100.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Q, asset_probe, holds(case(qry:sim.bodies(probe_actor(Q), probe_state(Q)),
        [Ok(Rows) => array.len(Rows) == array.len(rigids(sim.sim_state_of(probe_state(Q), probe_actor(Q)))) + array.len(particles(sim.sim_state_of(probe_state(Q), probe_actor(Q)))),
         Err(_) => false ]))).
evidence := sampled(gen.RunningSimulation, 100).
```

### REQ-PHY-036 — Resource limits are enforced

- **Statement:** Every limit of `sim-state.md` §8 is enforced at the point it applies, returning its `limit_exceeded` code with the limit's name.
- **Priority:** must

#### AC-PHY-036.1 — Limit boundary

- **Criterion:** For every numeric limit in `sim-state.md` §8 that is checked at build or input time, the value at the limit is accepted and the value one above it is rejected,
  100% of limits.
- **Verification:** property — boundary values per limit.
- **Class:** exact

- **Formal:** ? AC-PHY-036.1 'For every numeric limit in sim-state.md section 8 that is checked at build or input time, the value at the limit is accepted and the value one above it is rejected': section 8 does not say which limits are checked at build or input time, nor which command or input probes each limit. Reading (a): the set is the limits whose 'Used by' names a data field or input (MIN_RADIUS .. MAX_APPLIED_STEPS) with the probe the field names; reading (b): a table of (limit, probe command, accepted value) added to section 8 and then checked exhaustively. Which?

#### AC-PHY-036.2 — Recording stops at its byte limit

- **Criterion:** A recording whose encoded size would exceed `MAX_RECORDING_BYTES` fails with `err:sim.limit_exceeded` at the step that would cross it, and the
  recording's stored size never exceeds the limit, 100% of runs.
- **Verification:** unit.
- **Class:** exact

```formal
statement := (all(P, asset_probe, holds(sim.recorded_bytes(probe_state(P), probe_actor(P), 1) > limit.max_recording_bytes
        => cmd:sim.step(1, probe_actor(P), probe_requester(P), probe_state(P)) == Err("sim.limit_exceeded")))
    & all(P, asset_probe, holds(case(cmd:sim.step(1, probe_actor(P), probe_requester(P), probe_state(P)),
        [Ok(Next) => sim.recorded_bytes(fst(Next), probe_actor(P), 0) =< limit.max_recording_bytes, Err(_) => true ])))).
evidence := [universal, universal].
```

### REQ-PHY-037 — Recording and exact replay

- **Statement:** A recording replays to the same checkpoints and events as the run that produced it, and a tampered recording is detected (`recording-modes.md` §2).
  Previews agree with the canonical values bit for bit after the quantization boundary of ADR-0016 (`recording-modes.md` §6, AC-PHY-037.3), with no tolerance.
- **Priority:** must

#### AC-PHY-037.1 — Replay reproduces the run

- **Criterion:** For 100 random recordings with random inputs and events, every checkpoint hash and every event of the replay equals the recorded ones, 100%.
- **Verification:** replay.
- **Class:** exact

```test
kind := replay.
given := [fixture.random_recordings(100)].
expect := [array.all(fixture.random_recordings(100), Rc => replay_checkpoint_hashes(Rc) == recorded_checkpoint_hashes(Rc) and replay_events(Rc) == recorded_events(Rc))].
```

#### AC-PHY-037.2 — A flipped input bit is detected

- **Criterion:** For 100 recordings, flipping one bit of one input value is detected by replay as `err:sim.replay_diverged` at or before the first checkpoint after the flipped step,
  or as `err:sim.recording_corrupt` from the hash check, 100%.
- **Verification:** replay.
- **Class:** exact

```test
kind := replay.
given := [fixture.recordings_with_one_flipped_input_bit(100)].
expect := [array.all(fixture.recordings_with_one_flipped_input_bit(100), Rc => replay_result(Rc) == Err("sim.replay_diverged") and replay_diverged_step(Rc) =< first_checkpoint_step_after(Rc, flipped_step(Rc)) or cmd:sim.replay(Rc) == Err("sim.recording_corrupt"))].
```

#### AC-PHY-037.3 — Preview agrees with canonical values

- **Criterion:** GPU-sampled vegetation displacement and water height equal the canonical values bit for bit for the scenes of TEST-PHY-052: each canonical value passes through the fixed-point quantization boundary of ADR-0016, and the GPU and canonical integer results are compared for equality.
- **Verification:** numerical.
- **Class:** exact

- **Formal:** ? AC-PHY-037.3 'GPU-sampled ... values equal the canonical values bit for bit ... each canonical value passes through the fixed-point quantization boundary of ADR-0016': no definition gives the quantisation of a displacement or height value (ADR-0016 states widths for raster positions, depth, normals and uv only) and the GPU-sampled value is outside the spec's definitions. Reading (a): a fixed-point format per field value (width and scale) is added to forces-fields.md section 10 and the statement compares quantise(canonical) with the quantised GPU integers; reading (b): the criterion is a golden-image test on the scenes G3 and G4, not a numerical one. Which, and what format?

#### AC-PHY-037.4 — Encoding round-trip

- **Criterion:** Every `SimRecording`, `BakedChannels` and `PhysicalDescription` of the golden scenes decodes (`encoding.md` §4) and re-encodes to byte-identical output, 100% of cases, and a decoder given one trailing byte fails with `err:physics.encoding_invalid` (`reason` = `non_canonical`, `encoding.md` §4).
- **Verification:** round-trip.
- **Class:** exact

```test
kind := round_trip.
given := [fixture.golden_scene_encodings()].
forward := dec.object.
backward := enc.object.
expect := [array.all(fixture.golden_scene_encodings(), Bs => enc.object(dec.object(Bs)) == Bs),
    array.all(fixture.golden_scene_encodings(), Bs => dec.object(array.push(Bs, 0)) == Err("physics.encoding_invalid"))].
```

### REQ-PHY-038 — Preview, baked and exportable results are distinct

- **Statement:** A preview lives only in the session, a bake is derived data, and a description has no state. Sandbox commands never change the project.
- **Priority:** must

#### AC-PHY-038.1 — Description has no state dependence

- **Criterion:** `qry:physics.describe` returns equal values before and after 1000 steps of a simulation of the same asset, 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, asset_probe, holds(qry:physics.describe(probe_project(P), probe_document(P), probe_asset(P), probe_actor(P), probe_state(P))
        == qry:physics.describe(probe_project(P), probe_document(P), probe_asset(P), probe_actor(P), sim.app_state_after_steps(probe_state(P), probe_actor(P), 1000)))).
evidence := universal.
```

#### AC-PHY-038.2 — Sandbox commands do not change the document

- **Criterion:** The content hash of the authored document is unchanged by every `sim.*` command in the sandbox test sequences, 100%. Stored recordings are written to the project store as immutable objects and create no revision (`recording-modes.md` §2.4).
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.sandbox_app(), fixture.sandbox_test_sequences()].
do := [array.map(fixture.sandbox_test_sequences(), Sq => app.apply_commands(fixture.sandbox_app(), Sq))].
expect := [array.all(fixture.sandbox_test_sequences(), Sq => document_hash(app.apply_commands(fixture.sandbox_app(), Sq)) == document_hash(fixture.sandbox_app())),
    array.all(fixture.sandbox_test_sequences(), Sq => revision_count(app.apply_commands(fixture.sandbox_app(), Sq)) == revision_count(fixture.sandbox_app()))].
```

### REQ-PHY-039 — Bake samples every step with integer times

- **Statement:** A bake of a recording has `N + 1` keys per channel for an `N`-step recording, inclusive of both ends, the key of step `s` at
  the integer time `time_us(s) = (2 · s · 1_000_000 + r) / (2 · r)` (round half up, `recording-modes.md` §3.2, with `r = step_rate`), and
  produces derived data only (`recording-modes.md` §4).
- **Priority:** must

#### AC-PHY-039.1 — Key count and round-half-up times

- **Criterion:** A bake of an `N`-step recording has `N + 1` keys per channel, inclusive of both ends. The key of step `s` has time `time_us(s) = (2 · s · 1_000_000 + r) / (2 · r)` in integer microseconds (`recording-modes.md` §3.2), for every step and every channel, 100%.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Q, asset_probe, holds(array.all(array.range(0, recorded_steps(Q) + 1), S => key_time_us(Q, S) == (2 * S * 1000000 + step_rate(probe_config(Q))) / (2 * step_rate(probe_config(Q)))))).
evidence := universal.
```

#### AC-PHY-039.2 — Chain rotation from rest to current direction

- **Criterion:** The quaternion of `recording-modes.md` §4.3 for 10,000 random rest and current unit direction pairs rotates the rest direction onto the current direction
  within `1e-12`.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-12`)

```formal
statement := all(Pr, pair(v3, v3), holds(v3.distance(quat.rotate(quat.normalize(quat.make(1.0 + v3.dot(fst(Pr), snd(Pr)), v3.cross(fst(Pr), snd(Pr)))), fst(Pr)), snd(Pr)) =< 1.0e-12)).
evidence := sampled(gen.UnitDirectionPair, 10000).
```

#### AC-PHY-039.3 — Every frame index maps to its step

- **Criterion:** For a recording with `initial.step = 0`, every frame index `k` from `0` to `1 000 000` inclusive satisfies
  `frame(time_us(k)) = k` (`recording-modes.md` §3.2) at each of the step rates `30`, `120`, `997` and `1000`, 100% of the
  `4 000 004` checks, with `frame` and `time_us` the integer formulas of `recording-modes.md` §3.2 in `i128` arithmetic.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, u32, holds(K =< 1000000) => all(Rt, u32, holds(array.any([30, 120, 997, 1000], X => X == Rt))
    => holds(((2 * K * 1000000 + Rt) / (2 * Rt) * Rt + 500000) / 1000000 == K))).
evidence := exhaustive.
```

#### AC-PHY-039.4 — Polyline chain bake targets its node

- **Criterion:** A bake of a `ChainSource::Polyline` chain produces exactly one `Translation` channel with target `BakeTarget::Node(owner)`
  and `N + 1` keys for an `N`-step recording; each key value is the left-to-right `f64` sum of the particle positions in index order divided
  by the particle count, mapped by `W_p⁻¹` of `recording-modes.md` §4.2a (bit for bit the mean when the owner is the asset root); no `Rotation`
  channel and no `Bone` target exist.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Q, asset_probe, holds((Bk is probe_bake(Q), Ch is array.at(channels(Bk), 0),
        array.len(channels(Bk)) == 1 and property(Ch) == Translation() and target(Ch) == Node(probe_owner(Q))
        and array.len(keys(Ch)) == probe_steps(Q) + 1)))
    & all(Q, asset_probe, holds(array.all(array.range(0, probe_steps(Q) + 1), S => (Sn is sim.state_after(probe_session(Q), S),
        value(array.at(keys(array.at(channels(probe_bake(Q)), 0)), S))
        == collider.to_local(probe_parent_world(Q), v3.div(array.fold(v3.add, v3.zero, array.map(particles(Sn), Pt => position(Pt))), f64.of_int(array.len(particles(Sn))))))))).
evidence := [universal, universal].
```

#### AC-PHY-039.5 — Baked node values replay to the body's centre of mass

- **Criterion:** A `Rigid` node under a parent that is at rest, simulated for 600 steps, is baked with `BakeTarget::Node`. Replaying each key as
  `W_p ∘ L` gives a node world transform whose image of the node-space centre of mass equals the simulated centre of mass within `1e-9` m at
  every key.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-9` m)

```formal
statement := holds((Sess is fixture.rigid_node_under_rest_parent(), Bk is bake.bake(Sess, 600),
        array.all(array.range(0, 601), S => v3.distance(collider.to_world(compose(parent_world_of(Bk), local_of(array.at(keys(array.at(channels(Bk), 0)), S))), node_com_in_node_space(Sess)),
            com_of(array.at(rigids(sim.state_after(Sess, S)), 0))) =< 1.0e-9))).
evidence := concrete.
```

### REQ-PHY-040 — Exportable physical description

- **Statement:** `qry:physics.describe` returns a `PhysicalDescription` with the parameters of the asset, with no state, and it round-trips through its canonical encoding
  (`recording-modes.md` §5).
- **Priority:** must

#### AC-PHY-040.1 — Round trip and equality

- **Criterion:** For 500 random assets, the description encodes and decodes to an equal value, and two builds of the same asset give equal descriptions, 100%.
- **Verification:** round-trip.
- **Class:** exact

```test
kind := round_trip.
given := [fixture.random_assets(500)].
forward := enc.physical_description.
backward := dec.physical_description.
expect := [array.all(fixture.random_assets(500), A => dec.physical_description(enc.physical_description(physics.description_of(fixture.sandbox_app(), document_of(A), A))) == physics.description_of(fixture.sandbox_app(), document_of(A), A)
    and physics.description_of(fixture.sandbox_app(), document_of(A), A) == physics.description_of(fixture.sandbox_app(), document_of(A), A))].
```

#### AC-PHY-040.2 — One body description per body

- **Criterion:** The description has exactly one `BodyDescription` per body of the built simulation, with the summary kind matching the body kind, 100% of assets.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(Q, asset_probe, holds((Init is sim.initialised_state(probe_state(Q), probe_actor(Q), probe_scope(Q), probe_config(Q)),
        Sess is sim.session_of(Init, probe_actor(Q)), Desc is physics.description_of(probe_state(Q), probe_document(Q), probe_asset(Q)),
        array.len(bodies(Desc)) == array.len(bodies(Sess))
        and array.all(array.range(0, array.len(bodies(Desc))), K => summary_kind(array.at(bodies(Desc), K)) == body_kind(array.at(bodies(Sess), K)))))).
evidence := universal.
```

### REQ-PHY-041 — Performance tiers and budgets

- **Statement:** The tiers and budgets of `performance.md` §3 and §4 hold. Field cost does not grow with blade count.
- **Priority:** must

#### AC-PHY-041.1 — Scene A step time

- **Criterion:** Scene A (`performance.md` §4) has a median (p50) step time of at most `1.5 ms` on the reference machine over 1000 steps.
- **Verification:** perf-regression.
- **Class:** approximate (bound `1.5 ms`)
```test
kind := perf_regression.
workload := "performance.md section 4 Scene A, step time in ms, 1000 steps".
hardware := "REF-ST".
percentile := 50.
threshold := 1.5.
runs := 1000.
```

#### AC-PHY-041.2 — Field work is per cell

- **Criterion:** The number of cell updates per substep of a field equals `nx · nz`, independent of the number of blades that sample it, 100% of configurations.
- **Verification:** perf-regression — counter of cell updates.
- **Class:** exact

```test
kind := counted.
workload := "performance.md section 4 Scene A, one substep, with 0 and with 256 hero blades".
unit := "cell_update".
threshold := exact(16384).
given := [fixture.field_configurations()].
expect := [array.all(fixture.field_configurations(), C => solver.field_cell_updates(state(C)) == array.at(dims(array.at(displacement_fields(config(state(C))), 0)), 0) * array.at(dims(array.at(displacement_fields(config(state(C))), 0)), 1))].
```

#### AC-PHY-041.3 — Scene A build time

- **Criterion:** Building scene A takes at most `50 ms` on the reference machine.
- **Verification:** perf-regression.
- **Class:** approximate (bound `50 ms`)
```test
kind := perf_regression.
workload := "performance.md section 4 Scene A build, build time in ms".
hardware := "REF-ST".
percentile := 95.
threshold := 50.
runs := 20.
pass_share := 100.
```

### REQ-PHY-042 — Undo of authored commands and the history boundary

- **Statement:** Each successful `physics.*` command is one undo step, and no `sim.*` command enters the history (`commands.md` §1.2).
- **Priority:** must

#### AC-PHY-042.1 — Undo restores the previous component

- **Criterion:** For 100 random sequences of `physics.*` commands followed by undo to the start, the document's physics components equal the initial ones, 100%.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.document_with_asset(), fixture.physics_command_sequences(100)].
do := [array.map(fixture.physics_command_sequences(100), Sq => app.undo_all(app.apply_commands(fixture.document_with_asset(), Sq)))].
expect := [array.all(fixture.physics_command_sequences(100), Sq => physics_components(app.undo_all(app.apply_commands(fixture.document_with_asset(), Sq))) == physics_components(fixture.document_with_asset()))].
```

#### AC-PHY-042.2 — Sandbox commands make no revision

- **Criterion:** The revision count is unchanged by every `sim.*` command except `sim.pin_baked`, 100%. A `sim.pin_baked` of a hash not yet pinned adds exactly one `Registry` revision with `undoable = false` and a repeated pin adds none (`recording-modes.md` §4.5).
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.sandbox_app(), fixture.sandbox_command_sequences(), fixture.unpinned_hash(), fixture.pinned_hash()].
do := [array.map(fixture.sandbox_command_sequences(), Sq => app.apply_commands(fixture.sandbox_app(), Sq)), cmd:sim.pin_baked(fixture.unpinned_hash()), cmd:sim.pin_baked(fixture.pinned_hash())].
expect := [array.all(fixture.sandbox_command_sequences(), Sq => revision_count(app.apply_commands(fixture.sandbox_app(), Sq)) == revision_count(fixture.sandbox_app())),
    revision_count(app.apply_commands(fixture.sandbox_app(), [cmd:sim.pin_baked(fixture.unpinned_hash())])) == revision_count(fixture.sandbox_app()) + 1,
    revision_count(app.apply_commands(fixture.sandbox_app(), [cmd:sim.pin_baked(fixture.pinned_hash())])) == revision_count(fixture.sandbox_app())].
```

### REQ-PHY-043 — Step counts, check reports and the run mode

- **Statement:** A session's steps depend only on the step counts it is given, which are recorded with the steps. `qry:physics.check` reports every build error in build
  order and changes nothing (`commands.md` `sim.play`, `queries.md`).
- **Priority:** must

#### AC-PHY-043.1 — Equal step counts give equal states

- **Criterion:** Two sessions given the same sequence of step counts (`sim.step`) with different tick timestamps end with equal state hashes, 100% of pairs.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture.sandbox_app(), fixture.step_count_sequences(100), fixture.tick_timestamps(2)].
do := [array.map(fixture.step_count_sequences(100), Sq => app.apply_commands(fixture.sandbox_app(), array.map(Sq, Cn => cmd:sim.step(Cn))))].
expect := [array.all(fixture.step_count_sequences(100), Sq => sim.session_hash(app.apply_commands_at(fixture.sandbox_app(), Sq, fixture.tick_timestamps(2)), fixture.sandbox_actor()) == sim.session_hash(app.apply_commands_at(fixture.sandbox_app(), Sq, fixture.tick_timestamps(2)), fixture.sandbox_actor()))].
```

#### AC-PHY-043.2 — Check lists all build errors in order

- **Criterion:** For 100 assets with several errors each, `qry:physics.check` lists the errors in build order and the session is unchanged, 100%.
- **Verification:** unit.
- **Class:** exact

- **Formal:** ? AC-PHY-043.2 'qry:physics.check lists the errors in build order and the session is unchanged': the spec defines the first build error (build.first_error) but no definition lists all build errors, so 'build order' has no function to compare the report with. Reading (a): add build.errors(State, Actor, Scope, Config) as the ordered list and state errors(report) == build.errors(..); reading (b): errors(report)[0] == build.first_error and the rest in the order of the build phases named in sim-state.md section 4.2. Which? 'Session unchanged' is the same question as AC-PHY-035.1 (queries return no next state).
