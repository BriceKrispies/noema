# Requirements: solver, constraints, contacts, stability, determinism

Owner: PHY. These requirements cover `solver.md`, `constraints.md`, `sim-state.md` (build and inputs) and `determinism.md`.

### REQ-PHY-011 — Fixed-step integration

- **Statement:** One `sim.step` advances the state by exactly one fixed step of `substeps` substeps of length `h`. The result depends only on the
  state and the inputs, never on wall-clock time.
- **Priority:** must

#### AC-PHY-011.1 — Step counting and clock independence

- **Criterion:** After `k` steps the state's `step` equals `k`. Two runs with the same inputs and the same step counts but different tick
  timestamps have equal state hashes after 1000 steps, 100% of runs.
- **Verification:** integration — two sessions with different timestamps.
- **Class:** exact

```test
kind := integration.
given := [sim.exists(State, Actor), NowA \== NowB, sim_on_tick(State, NowA, Cmd) == Ok(pair(StateA0, _)), sim_on_tick(State, NowB, Cmd) == Ok(pair(StateB0, _))].
do := [StateA is sim.stepped_state(StateA0, Actor, 1000), StateB is sim.stepped_state(StateB0, Actor, 1000)].
expect := [array.all(array.range(0, 1001), K => sim.step_index_after(StateA0, Actor, K) == step(sim.sim_state_of(StateA0, Actor)) + K),
           enc.state_hash(sim.sim_state_of(StateA, Actor)) == enc.state_hash(sim.sim_state_of(StateB, Actor))].
```

#### AC-PHY-011.2 — Free fall matches the discrete scheme

- **Criterion:** A free particle released from rest under gravity `g = −9.81` m/s² at `step_rate = 120`, `substeps = 4` has, after 1 s, a velocity
  within `1e-9` relative of `g · 1 s` and a height drop within `5e-3` relative of `½ |g| · 1 s²` (the symplectic scheme gives a height drop of
  `½ |g| t² (1 + 1/N)` for `N = 480` substeps, a relative excess of `1/N`, which the tolerance covers).
- **Verification:** numerical — run and compare.
- **Class:** approximate (relative tolerances `1e-9` and `5e-3`)

```formal
statement := all(S, sim_session, holds(array.len(particles(state(S))) == 1 and array.len(rigids(state(S))) == 0 and array.len(constraints(state(S))) == 0
        and inv_mass(array.at(particles(state(S)), 0)) > 0.0 and velocity(array.at(particles(state(S)), 0)) == v3.zero
        and step_rate(config(state(S))) == 120 and substeps(config(state(S))) == 4
        and force_fields(config(state(S))) == [Gravity(v3.make(0.0, -9.81, 0.0))] and array.len(pending(S)) == 0
        and body.gravity_scale(bodies(S), 0) == 1.0 and body.linear_damping(bodies(S), 0) == 0.0)
    => holds((P0 is array.at(particles(state(S)), 0), P1 is array.at(particles(sim.state_after(S, 120)), 0),
              f64.abs(y(velocity(P1)) - (-9.81) * 1.0) =< 1.0e-9 * f64.abs(-9.81 * 1.0)
              and f64.abs((y(position(P0)) - y(position(P1))) - 0.5 * 9.81 * 1.0 * 1.0) =< 5.0e-3 * (0.5 * 9.81 * 1.0 * 1.0)))).
evidence := universal.
```

### REQ-PHY-012 — XPBD projection

- **Statement:** Every constraint is projected by the XPBD update of `constraints.md` §2, with the multiplier reset at the start of each substep and
  a zero denominator producing no correction.
- **Priority:** must

#### AC-PHY-012.1 — A single rigid distance constraint is satisfied by one projection

- **Criterion:** For two free particles joined by one `Distance` with `alpha = 0`, one substep with one iteration leaves `|x_a − x_b| − rest` within
  `1e-12` m, for 10,000 random starting configurations.
- **Verification:** numerical — random configurations.
- **Class:** approximate (absolute tolerance `1e-12` m)

```formal
statement := all(S, sim_session,
    holds(array.len(particles(state(S))) == 2 and array.all(particles(state(S)), P => inv_mass(P) > 0.0)
          and array.len(constraints(state(S))) == 1 and substeps(config(state(S))) == 1 and solver_iterations(config(state(S))) == 1 and array.len(pending(S)) == 0)
    => holds(case(kind(array.at(constraints(state(S)), 0)),
         [ Distance(A, B, R, Al, _) =>
             ( Al == 0.0 -> ( S1 is sim.state_after(S, 1),
                              f64.abs(v3.distance(constraint.endpoint_point(S1, A), constraint.endpoint_point(S1, B)) - R) =< 1.0e-12 ) ; true ),
           _ => true ]))).
evidence := sampled(gen.DistancePairSession, 10000).
```

#### AC-PHY-012.2 — Multipliers reset every substep

- **Criterion:** At the start of every substep of 1000 steps of a scene with 200 constraints, every `lambda` is exactly `0.0`.
- **Verification:** property — instrumented run.
- **Class:** exact

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 200)
    => holds(array.all(array.range(0, 1000), K => ( Sk is sim.state_after(S, K),
         Zk is sim_state.with_constraints(Sk, array.map(Cs => constraint_state.with_lambda(Cs, 0.0), constraints(Sk))),
         enc.state_hash(sim.state_after(sim_session.with_state(S, Sk), 1)) == enc.state_hash(sim.state_after(sim_session.with_state(S, Zk), 1)) )))).
evidence := universal.
```

### REQ-PHY-013 — The six constraint kinds behave as specified

- **Statement:** `Distance`, `Spring`, `Hinge`, `Anchor`, `AngularLimit`, `Bending` and `Dihedral` act as stated in `constraints.md` §3.
- **Priority:** must

#### AC-PHY-013.1 — Hard distance holds

- **Criterion:** With `alpha = 0`, `| |x_a − x_b| − rest | <= 1e-9` m after every step of a 1000-step random scene with distance constraints.
- **Verification:** property — random scenes.
- **Class:** approximate (absolute tolerance `1e-9` m)

```formal
statement := all(S, sim_session,
    holds(array.any(constraints(state(S)), C => case(kind(C), [Distance(_, _, _, _, _) => true, _ => false])))
    => holds(array.all(array.range(1, 1001), K => ( Sk is sim.state_after(S, K),
         array.all(constraints(Sk), C => case(kind(C),
           [ Distance(A, B, R, Al, _) => ( Al == 0.0 -> f64.abs(v3.distance(constraint.endpoint_point(Sk, A), constraint.endpoint_point(Sk, B)) - R) =< 1.0e-9 ; true ),
             _ => true ])))))).
evidence := universal.
```

#### AC-PHY-013.2 — Spring deflection under static load

- **Criterion:** A spring of stiffness `k = 200` N/m carrying a static load `F = 2` N settles to a deflection of `F / k = 0.01` m within 1% after 3 s of
  damped motion.
- **Verification:** numerical — run to steady state.
- **Class:** approximate (relative tolerance `1%`)

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 1 and array.len(force_fields(config(state(S)))) == 0
          and array.any(pending(S), I => case(I, [ApplyForce(_, F, Steps) => solver.length(F) == 2.0 and Steps >= 3 * step_rate(config(state(S))), _ => false])))
    => holds((S1 is sim.state_after(S, 3 * step_rate(config(state(S)))), C1 is array.at(constraints(S1), 0),
              case(kind(C1),
                [ Spring(A, B, Rest, Stiff, Dmp) =>
                    ( (Stiff == 200.0 and Dmp == 0.0 and body.linear_damping(bodies(S), 1) == 2.0 and sim.body_mass(bodies(S), Rigid(1)) == 1.0) ->
                        ( Ext is v3.distance(constraint.endpoint_point(S1, A), constraint.endpoint_point(S1, B)) - Rest,
                          f64.abs(Ext - 2.0 / 200.0) =< 0.01 * (2.0 / 200.0) )
                      ; true ),
                  _ => true ])))).
evidence := universal.
```

#### AC-PHY-013.3 — Anchor pins hold

- **Criterion:** With `alpha = 0`, the anchored point of the body stays within `1e-9` m of the target after every step, with the target moved by
  `sim.drag_attachment` to 100 random positions.
- **Verification:** property.
- **Class:** approximate (absolute tolerance `1e-9` m)
- **Formal:** ? AC-PHY-013.3 does not say how many steps follow each of the 100 moves, whether the 100 moves are one run or 100 runs, or how `sim.drag_attachment` positions are drawn: the quantifier "after every step" ranges over an unstated window. Readings: (a) one session, one `cmd:sim.drag_attachment` per window of `step_rate` steps, the bound checked at every step of every window; (b) one session per move, one window each. Recommendation: (a), checked as `v3.distance(constraint.endpoint_point(S, B), array.at(anchor_targets(S), TargetIndex)) =< 1.0e-9` for the `Anchor(Body, TargetIndex, Alpha)` with `Alpha == 0.0`. Reversible.

#### AC-PHY-013.4 — Angular limits hold

- **Criterion:** An `AngularLimit` with `min = −0.5` and `max = 0.5` rad keeps the measured angle within `[−0.5 − 1e-6, 0.5 + 1e-6]` rad after
  every step of a driven swing of 2000 steps.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-6` rad)

```formal
statement := all(S, sim_session,
    holds(array.any(constraints(state(S)), C => case(kind(C), [AngularLimit(_, _, _, Mn, Mx, _) => Mn == -0.5 and Mx == 0.5, _ => false])))
    => holds(array.all(array.range(1, 2001), K => ( Sk is sim.state_after(S, K),
         array.all(constraints(Sk), C => case(kind(C),
           [ AngularLimit(B, Ref, Ax, Mn, Mx, _) =>
               ( (Mn == -0.5 and Mx == 0.5) ->
                   ( Phi is constraint.angular_phi(case(Ref, [None() => quat.identity, Some(E) => constraint.endpoint_q(Sk, E)]), constraint.endpoint_q(Sk, B), Ax),
                     -0.5 - 1.0e-6 =< Phi and Phi =< 0.5 + 1.0e-6 ) ; true ),
             _ => true ])))))).
evidence := universal.
```

#### AC-PHY-013.5 — Dihedral gradients agree with finite differences

- **Criterion:** For 10,000 random quadruples, each of the four analytic gradients of the dihedral constraint agrees with the central finite difference
  (step `1e-7` m) to a relative error `1e-6`.
- **Verification:** numerical — finite-difference check.
- **Class:** approximate (relative tolerance `1e-6`)

```formal
statement := all(P, array(v3), holds(array.len(P) == 4)
    => holds(array.all(array.range(0, 4), G =>
         ( E is v3.sub(array.at(P, 1), array.at(P, 0)), E1 is v3.sub(array.at(P, 2), array.at(P, 0)), E2 is v3.sub(array.at(P, 3), array.at(P, 0)),
           N1 is v3.cross(E, E1), N2 is v3.cross(E, E2),
           G2 is constraint.dihedral_grad_p2(E, N1), G3 is constraint.dihedral_grad_p3(E, N2),
           S2 is constraint.dihedral_s(E1, E), S3 is constraint.dihedral_s(E2, E),
           An is array.at([constraint.dihedral_grad_p0(S2, S3, G2, G3), constraint.dihedral_grad_p1(S2, S3, G2, G3), G2, G3], G),
           Ds is array.map(K => ( Pp is array.set(P, G, v3.add(array.at(P, G), v3.scale(constraint.v3_make_e(K), 1.0e-7))),
                                  Pm is array.set(P, G, v3.sub(array.at(P, G), v3.scale(constraint.v3_make_e(K), 1.0e-7))),
                                  (case(constraint.dihedral_phi(array.at(Pp, 0), array.at(Pp, 1), array.at(Pp, 2), array.at(Pp, 3)), [Some(F) => F, None() => 0.0]) - case(constraint.dihedral_phi(array.at(Pm, 0), array.at(Pm, 1), array.at(Pm, 2), array.at(Pm, 3)), [Some(F) => F, None() => 0.0])) / (2.0 * 1.0e-7) ), array.range(0, 3)),
           Fd is v3.make(array.at(Ds, 0), array.at(Ds, 1), array.at(Ds, 2)),
           solver.length(v3.sub(An, Fd)) =< 1.0e-6 * solver.length(Fd) )))).
evidence := sampled(gen.DihedralConfig, 10000).
```

#### AC-PHY-013.6 — Bending keeps the rest second difference

- **Criterion:** A chain built straight is perturbed by 1 cm at its midpoint, then run with no external force for 2 s; the second difference of every
  interior triple returns within `1e-4` m of its rest value.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-4` m)

```formal
statement := all(C, pair(sim_session, int),
    holds(array.len(rigids(state(fst(C)))) == 0 and array.len(force_fields(config(state(fst(C))))) == 0 and array.len(pending(fst(C))) == 0
          and snd(C) >= 2 * step_rate(config(state(fst(C))))
          and array.any(array.range(1, array.len(particles(state(fst(C)))) - 1), M =>
                2 * M == array.len(particles(state(fst(C)))) - 1
                and f64.abs(solver.length(constraint.bending_d(position(array.at(particles(state(fst(C))), M - 1)), position(array.at(particles(state(fst(C))), M)),
                                                                position(array.at(particles(state(fst(C))), M + 1)))) - 0.02) =< 1.0e-12))
    => holds(array.all(array.range(2 * step_rate(config(state(fst(C)))), snd(C) + 1), K =>
         ( Sk is sim.state_after(fst(C), K),
           array.all(constraints(Sk), Cs => case(kind(Cs),
             [ Bending(P0, P1, P2, _) =>
                 solver.length(v3.sub(constraint.bending_d(position(array.at(particles(Sk), P0)), position(array.at(particles(Sk), P1)), position(array.at(particles(Sk), P2))),
                                      rest_difference(Cs))) =< 1.0e-4,
               _ => true ])) )))).
evidence := universal.
```

#### AC-PHY-013.7 — Inverted dihedral is detected by sign

- **Criterion:** A four-particle dihedral in its rest configuration, mirrored through the plane of its first three particles, has signed angle `phi` equal to the negative of its rest angle within `1e-9` rad, and its constraint residual is equal to `wrap(phi − rest)` with the stated sign, 100% of cases over 200 random configurations.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` rad)

```formal
statement := all(P, array(v3), holds(array.len(P) == 4)
    => holds((P0 is array.at(P, 0), P1 is array.at(P, 1), P2 is array.at(P, 2), P3 is array.at(P, 3),
              N1 is v3.cross(v3.sub(P1, P0), v3.sub(P2, P0)),
              Pm is v3.sub(P3, v3.scale(N1, (2.0 * v3.dot(v3.sub(P3, P0), N1)) / v3.dot(N1, N1))),
              case(constraint.dihedral_phi(P0, P1, P2, P3),
                [ Some(F0) => case(constraint.dihedral_phi(P0, P1, P2, Pm),
                                [ Some(Fm) => f64.abs(Fm - (0.0 - F0)) =< 1.0e-9 and constraint.dihedral_c(Fm, F0) == constraint.wrap(Fm - F0),
                                  None() => false ]),
                  None() => true ])))).
evidence := sampled(gen.DihedralConfig, 200).
```

#### AC-PHY-013.8 — Angular limit near pi

- **Criterion:** An `AngularLimit` with limits `[−π, π − 0.01]` and a relative rotation of `π − 0.005` rad is projected to the limit, not to the opposite side, and the residual after one projection is below `1e-9` rad, 100% of cases over 200 random axes.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` rad)

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 1)
    => holds((S0 is state(S), C is array.at(constraints(S0), 0),
              case(kind(C),
                [ AngularLimit(B, Ref, Ax, Mn, Mx, _) =>
                    ( (Mn == 0.0 - math.pi and Mx == math.pi - 0.01
                       and f64.abs(constraint.angular_phi(case(Ref, [None() => quat.identity, Some(E) => constraint.endpoint_q(S0, E)]), constraint.endpoint_q(S0, B), Ax) - (math.pi - 0.005)) =< 1.0e-9) ->
                        ( S1 is fst(constraint.project_rotational(S0, solver.h_of(S0), kind(C), constraint.rest_rotation(C), solver.zero_lams(C))),
                          Phi1 is constraint.angular_phi(case(Ref, [None() => quat.identity, Some(E) => constraint.endpoint_q(S1, E)]), constraint.endpoint_q(S1, B), Ax),
                          f64.abs(Phi1 - (math.pi - 0.01)) < 1.0e-9 and f64.abs(constraint.angular_c(Phi1, Mn, Mx)) < 1.0e-9 )
                      ; true ),
                  _ => true ])))).
evidence := sampled(gen.AngularLimitSession, 200).
```

#### AC-PHY-013.9 — Hinge limit is measured from the build pose

- **Criterion:** A `Hinge` with limit `[−0.5, 0.5]` rad (measured from the build pose, where `phi = 0`) is rotated by the test harness, applied after the build pose, to `−1.0` rad about its axis; after projection `phi` equals `−0.5` rad within `1e-9` rad, and at build `phi` is `0` with no projection, 100% of cases.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` rad)

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 1)
    => holds((S0 is state(S), C is array.at(constraints(S0), 0),
              case(kind(C),
                [ Hinge(A, B, AxA, AxB, Lim, Al, Q0) => case(Lim, [ Some(Pr) =>
                    ( Pr == pair(-0.5, 0.5) ->
                        ( Ra is constraint.endpoint_q(S0, A), Rb is constraint.endpoint_q(S0, B),
                          Phi0 is constraint.hinge_angle(quat.mul(quat.conj(Ra), Rb), Q0, AxA),
                          S1 is sim_state.with_rigids(S0, array.set(rigids(S0), constraint.rigid_index(target(B)), rigid_state.with_pose(array.at(rigids(S0), constraint.rigid_index(target(B))), position(array.at(rigids(S0), constraint.rigid_index(target(B)))), quat.mul(quat.mul(Ra, quat.from_axis_angle(AxA, -1.0)), Q0)))),
                          S2 is fst(constraint.project_rotational(S1, solver.h_of(S1), kind(C), constraint.rest_rotation(C), solver.zero_lams(C))),
                          Phi2 is constraint.hinge_angle(quat.mul(quat.conj(Ra), constraint.endpoint_q(S2, B)), Q0, AxA),
                          f64.abs(Phi0) =< 1.0e-9 and constraint.angular_c(Phi0, fst(Pr), snd(Pr)) == 0.0
                          and f64.abs(Phi2 - (-0.5)) =< 1.0e-9 )
                      ; true ) , None() => true ]),
                  _ => true ])))).
evidence := universal.
```

#### AC-PHY-013.10 — Hinge limit ignores the swing component

- **Criterion:** A `Hinge` with `axis_a = axis_b` and limit `[−0.5, 0.5]` rad is built at pose `Q0`. The harness sets the child's orientation to
  `R_b = R_a ⊗ s ⊗ t ⊗ Q0` (applied after the build pose), where `R_a` is the build orientation of the parent, `t` is a rotation of `+0.3` rad about
  `axis_a` and `s` is a rotation of `0.4` rad about a unit axis perpendicular to `axis_a`. The measured hinge angle `φ` equals `0.3` rad within `1e-9` rad.
  With `t` of `+0.8` rad and the same `s`, `φ` is `0.8` rad before projection, and the projection of the limit moves it to `0.5` rad within `1e-6` rad.
  100% of 200 random axes.
- **Verification:** unit.
- **Class:** approximate (absolute tolerances `1e-9` rad and `1e-6` rad)

```formal
statement := all(C0, pair(sim_session, v3),
    holds(array.len(constraints(state(fst(C0)))) == 1)
    => holds((S0 is state(fst(C0)), C is array.at(constraints(S0), 0),
              case(kind(C),
                [ Hinge(A, B, AxA, AxB, Lim, Al, Q0) => case(Lim, [ Some(Pr) =>
                    ( (AxA == AxB and Pr == pair(-0.5, 0.5) and solver.length(v3.cross(AxA, snd(C0))) > 0.0) ->
                        ( Ra is constraint.endpoint_q(S0, A),
                          Sw is quat.from_axis_angle(v3.div(v3.cross(AxA, snd(C0)), solver.length(v3.cross(AxA, snd(C0)))), 0.4),
                          S1 is sim_state.with_rigids(S0, array.set(rigids(S0), constraint.rigid_index(target(B)), rigid_state.with_pose(array.at(rigids(S0), constraint.rigid_index(target(B))), position(array.at(rigids(S0), constraint.rigid_index(target(B)))), quat.mul(quat.mul(quat.mul(Ra, Sw), quat.from_axis_angle(AxA, 0.3)), Q0)))),
                          S2 is sim_state.with_rigids(S0, array.set(rigids(S0), constraint.rigid_index(target(B)), rigid_state.with_pose(array.at(rigids(S0), constraint.rigid_index(target(B))), position(array.at(rigids(S0), constraint.rigid_index(target(B)))), quat.mul(quat.mul(quat.mul(Ra, Sw), quat.from_axis_angle(AxA, 0.8)), Q0)))),
                          S3 is fst(constraint.project_rotational(S2, solver.h_of(S2), kind(C), constraint.rest_rotation(C), solver.zero_lams(C))),
                          Phi1 is constraint.hinge_angle(quat.mul(quat.conj(Ra), constraint.endpoint_q(S1, B)), Q0, AxA),
                          Phi2 is constraint.hinge_angle(quat.mul(quat.conj(Ra), constraint.endpoint_q(S2, B)), Q0, AxA),
                          Phi3 is constraint.hinge_angle(quat.mul(quat.conj(Ra), constraint.endpoint_q(S3, B)), Q0, AxA),
                          f64.abs(Phi1 - 0.3) =< 1.0e-9 and f64.abs(Phi2 - 0.8) =< 1.0e-9 and f64.abs(Phi3 - 0.5) =< 1.0e-6 )
                      ; true ) , None() => true ]),
                  _ => true ])))).
evidence := sampled(gen.HingeSessionAndVector, 200).
```

#### AC-PHY-013.11 — Hinge limit has the RIG sign and zero

- **Criterion:** For 200 random articulated hinges whose `JointLimit` is `Hinge` with `min = −0.5` and `max = 0.5` rad about a bone-local axis, the
  harness sets the child body orientation to the rest orientation turned by `+0.6` rad about that joint axis in the child's body frame. The measured
  `φ` equals `+0.6` rad within `1e-9` rad before projection, and after projection equals `+0.5` rad within `1e-9` rad. With `−0.6` rad, `φ` is `−0.6`
  rad and the projection gives `−0.5` rad. At the RIG rest pose `φ` is `0` exactly.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` rad)

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 1)
    => holds((S0 is state(S), C is array.at(constraints(S0), 0),
              case(kind(C),
                [ Hinge(A, B, AxA, AxB, Lim, Al, Q0) => case(Lim, [ Some(Pr) =>
                    ( Pr == pair(-0.5, 0.5) ->
                        ( Ra is constraint.endpoint_q(S0, A), Rb is constraint.endpoint_q(S0, B),
                          constraint.hinge_angle(quat.mul(quat.conj(Ra), Rb), Q0, AxB) == 0.0
                          and array.all([pair(0.6, 0.5), pair(-0.6, -0.5)], T =>
                                ( S1 is sim_state.with_rigids(S0, array.set(rigids(S0), constraint.rigid_index(target(B)), rigid_state.with_pose(array.at(rigids(S0), constraint.rigid_index(target(B))), position(array.at(rigids(S0), constraint.rigid_index(target(B)))), quat.mul(Rb, quat.from_axis_angle(AxB, fst(T)))))),
                                  S2 is fst(constraint.project_rotational(S1, solver.h_of(S1), kind(C), constraint.rest_rotation(C), solver.zero_lams(C))),
                                  f64.abs(constraint.hinge_angle(quat.mul(quat.conj(Ra), constraint.endpoint_q(S1, B)), Q0, AxB) - fst(T)) =< 1.0e-9
                                  and f64.abs(constraint.hinge_angle(quat.mul(quat.conj(Ra), constraint.endpoint_q(S2, B)), Q0, AxB) - snd(T)) =< 1.0e-9 )) )
                      ; true ) , None() => true ]),
                  _ => true ])))).
evidence := sampled(gen.ArticulatedHingeSession, 200).
```

#### AC-PHY-013.12 — Angular limit near minus pi

- **Criterion:** An `AngularLimit` with limits `[−2.9, −2.7]` rad and a relative rotation of `−3.0` rad about its axis is projected to `−2.9` rad, the lower
  limit, within `1e-9` rad after one projection, and not to the branch at `+3.28` rad, 100% of 200 random axes.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` rad)

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 1)
    => holds((S0 is state(S), C is array.at(constraints(S0), 0),
              case(kind(C),
                [ AngularLimit(B, Ref, Ax, Mn, Mx, _) =>
                    ( (Mn == -2.9 and Mx == -2.7
                       and f64.abs(constraint.angular_phi(case(Ref, [None() => quat.identity, Some(E) => constraint.endpoint_q(S0, E)]), constraint.endpoint_q(S0, B), Ax) - (-3.0)) =< 1.0e-9) ->
                        ( S1 is fst(constraint.project_rotational(S0, solver.h_of(S0), kind(C), constraint.rest_rotation(C), solver.zero_lams(C))),
                          Phi1 is constraint.angular_phi(case(Ref, [None() => quat.identity, Some(E) => constraint.endpoint_q(S1, E)]), constraint.endpoint_q(S1, B), Ax),
                          f64.abs(Phi1 - (-2.9)) =< 1.0e-9 and f64.abs(Phi1 - (2.0 * math.pi - 3.0)) > 1.0e-9 )
                      ; true ),
                  _ => true ])))).
evidence := sampled(gen.AngularLimitSession, 200).
```

### REQ-PHY-014 — Constraints break at a force threshold and never re-form

- **Statement:** A constraint with `break_force` is removed at the step boundary where its force measure exceeds `break_force`, and stays removed for
  the rest of the simulation.
- **Priority:** must

#### AC-PHY-014.1 — Break occurs at the first step over the threshold

- **Criterion:** A `Distance` with `break_force = F` loaded by a constant force `2F` breaks at the first step where its force measure exceeds `F`, the
  `ConstraintBroken` event carries that step, and `alive` is `false` thereafter in 100% of runs over 100 random loads.
- **Verification:** integration — scripted loads.
- **Class:** exact

```test
kind := integration.
given := [Load is generated(100, f64), array.len(constraints(State0)) == 1, kind(array.at(constraints(State0), 0)) == Distance(A, B, R, Al, D),
          break_force(array.at(constraints(State0), 0)) == Some(F), pending(Session) == [ApplyForce(Body, Force, Steps)], solver.length(Force) == 2.0 * F].
do := [Run is solver.run_steps(Bodies, Keys, State0, Steps, sim.no_input_map)].
expect := [array.all(array.range(1, FirstK), J => alive(array.at(constraints(sim.state_after(Session, J)), 0)) and (\+ constraint.breaks(max_force(array.at(constraints(sim.state_after(Session, J)), 0)), F))),
           constraint.breaks(max_force(array.at(constraints(sim.state_after(Session, FirstK)), 0)), F),
           array.any(Events, Ev => case(Ev, [ConstraintBroken(0, FirstK, _) => true, _ => false])),
           array.all(array.range(FirstK, Steps + 1), J => (\+ alive(array.at(constraints(sim.state_after(Session, J)), 0))))].
```

#### AC-PHY-014.2 — Breaks replay identically

- **Criterion:** For 1000 random breaking scenarios, a recording replays with the same break steps and forces (`replay`, `recording-modes.md` §2.2), 100%.
- **Verification:** replay.
- **Class:** exact

```test
kind := replay.
given := [Recording is generated(1000, sim_recording), replay(Recording) == Ok(Out)].
expect := [array.filter(events(Out), T => case(event(T), [ConstraintBroken(_, _, _) => true, _ => false]))
             == array.filter(events(Recording), T => case(event(T), [ConstraintBroken(_, _, _) => true, _ => false]))].
```

### REQ-PHY-015 — Contacts: non-penetration, Coulomb friction and restitution

- **Statement:** Contacts are non-penetrating at the end of a step. Friction follows `solver.md` §5.2 with combined coefficients. Restitution applies only above
  the threshold of `solver.md` §5.3.
- **Priority:** must

#### AC-PHY-015.1 — No residual penetration

- **Criterion:** For 10,000 random drops of a box onto a plane, the deepest penetration at the end of each step after the first 2 s is at most `1e-6` m.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerance `1e-6` m)

```formal
statement := all(C, pair(sim_session, int),
    holds(array.len(rigids(state(fst(C)))) == 1 and array.len(colliders(state(fst(C)))) == 2)
    => holds(array.all(array.range(2 * step_rate(config(state(fst(C)))) + 1, snd(C) + 1), K =>
         case(collider.manifolds(sim.state_after(fst(C), K)),
           [ Ok(Ms) => array.all(Ms, M => array.all(points(M), Pt => separation(Pt) >= 0.0 - 1.0e-6)),
             Err(_) => false ])))).
evidence := sampled(gen.BoxDropRun, 10000).
```

#### AC-PHY-015.2 — Sliding friction deceleration

- **Criterion:** A box with dynamic friction `0.4` sliding on a plane with combined dynamic friction `0.4` decelerates at `0.4 · g` within 1% over 1 s of sliding.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1%`)

```formal
statement := all(S, sim_session,
    holds(array.len(rigids(state(S))) == 1 and array.len(pending(S)) == 0 and array.len(force_fields(config(state(S)))) == 1
          and array.all(force_fields(config(state(S))), F => case(F, [Gravity(_) => true, _ => false])))
    => holds((S0 is state(S), S1 is sim.state_after(S, step_rate(config(S0))),
              G is case(array.at(force_fields(config(S0)), 0), [Gravity(Acc) => solver.length(Acc)]),
              V0 is solver.length(v3.make(x(velocity(array.at(rigids(S0), 0))), 0.0, z(velocity(array.at(rigids(S0), 0))))),
              V1 is solver.length(v3.make(x(velocity(array.at(rigids(S1), 0))), 0.0, z(velocity(array.at(rigids(S1), 0))))),
              ( ( case(collider.manifolds(S0), [Ok(Ms) => array.all(Ms, M => dynamic_friction(M) == 0.4), Err(_) => false]) and V1 > 0.0 )
                -> f64.abs((V0 - V1) / 1.0 - 0.4 * G) =< 0.01 * (0.4 * G) ; true )))).
evidence := universal.
```

#### AC-PHY-015.3 — Restitution once per step

- **Criterion:** With one contact of restitution `0.9` and damping `0`, a body approaching a static plane at `0.1` m/s (below `RESTITUTION_THRESHOLD = 0.2` m/s) has normal velocity `0.0` after the step within `1e-9` m/s. At `1.0` m/s it rebounds at `0.9` times the approach speed within `1e-9` m/s. The rebound is applied once, at the end of the step, to the reference velocity `v_n0` of `solver.md` §5.3, not in each substep.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` m/s)

```formal
statement := all(S, sim_session,
    holds(array.len(rigids(state(S))) == 1 and array.len(colliders(state(S))) == 2 and array.len(pending(S)) == 0 and body.linear_damping(bodies(S), 0) == 0.0)
    => holds((S0 is state(S), S1 is sim.state_after(S, 1),
              case(collider.manifolds(S0),
                [ Ok(Ms0) => case(collider.manifolds(S1),
                    [ Ok(Ms1) =>
                        ( (array.len(Ms0) == 1 and array.len(Ms1) == 1 and restitution(array.at(Ms0, 0)) == 0.9) ->
                            ( Vn0 is solver.relative_normal_velocity(S0, solver.start_of(S0), array.at(Ms0, 0)),
                              Vn1 is solver.relative_normal_velocity(S1, solver.start_of(S1), array.at(Ms1, 0)),
                              ( Vn0 == -0.1 -> (f64.abs(Vn1 - 0.0) =< 1.0e-9 and case(solver.restitution_target(0.9, 0.9, Vn0), [ None() => true, Some(_) => false ])) ; true )
                              and ( Vn0 == -1.0 -> (f64.abs(Vn1 - 0.9 * 1.0) =< 1.0e-9 and case(solver.restitution_target(0.9, 0.9, Vn0), [ Some(Tg) => Tg == 0.9 * 1.0, None() => false ])) ; true ) )
                          ; true ),
                      Err(_) => false ]),
                  Err(_) => false ])))).
evidence := universal.
```

#### AC-PHY-015.4 — Penetration at the speed clamp

- **Criterion:** A sphere moving at `max_speed` toward a static plane, from a start whose separation is `CONTACT_MARGIN + MOTION_MARGIN`, has a manifold point at the start of the step and a separation at the end of the step not below `−CONTACT_MARGIN`, 100% of cases (ADR-0611).
- **Verification:** numerical.
- **Class:** exact

```formal
statement := all(S, sim_session,
    holds(array.len(rigids(state(S))) == 1 and array.len(colliders(state(S))) == 2 and array.len(pending(S)) == 0
          and solver.length(velocity(array.at(rigids(state(S)), 0))) == max_speed(config(state(S)))
          and fst(collider.separation(state(S), 0, 1)) == collider.margin_of(state(S)))
    => holds((S0 is state(S), S1 is sim.state_after(S, 1),
              case(collider.manifolds(S0),
                [ Ok(Ms) => array.any(Ms, M => array.len(points(M)) > 0) and fst(collider.separation(S1, 0, 1)) >= 0.0 - limit.contact_margin,
                  Err(_) => false ])))).
evidence := universal.
```

### REQ-PHY-016 — Damping and elastic recovery

- **Statement:** Linear and angular damping follow the implicit form of `solver.md` §2 step 3. Constraint damping follows `constraints.md` §5. A deflected
  chain recovers its rest shape as `models.md` §10 states.
- **Priority:** must

#### AC-PHY-016.1 — Linear damping decays velocity by the exact factor

- **Criterion:** A free particle with `linear_damping = c` and no force has, after `N` substeps, velocity `v0 / (1 + h c)^N` in `f64` within a relative `1e-12`
  (`h` the substep length; the velocity is damped once per substep).
- **Verification:** unit.
- **Class:** approximate (relative tolerance `1e-12`)

```formal
statement := all(C, pair(sim_session, int),
    holds(array.len(particles(state(fst(C)))) == 1 and array.len(rigids(state(fst(C)))) == 0 and array.len(constraints(state(fst(C)))) == 0
          and array.len(force_fields(config(state(fst(C))))) == 0 and array.len(pending(fst(C))) == 0 and array.len(applied(state(fst(C)))) == 0 and snd(C) >= 0)
    => holds((S0 is state(fst(C)), V0 is velocity(array.at(particles(S0), 0)),
              V1 is velocity(array.at(particles(sim.state_after(fst(C), snd(C))), 0)),
              H is solver.h_of(S0), Cd is body.linear_damping(bodies(fst(C)), 0), N is snd(C) * substeps(config(S0)),
              Ref is v3.div(V0, f64.pow(1.0 + H * Cd, N)),
              solver.length(v3.sub(V1, Ref)) =< 1.0e-12 * solver.length(Ref)))).
evidence := universal.
```

#### AC-PHY-016.2 — Elastic recovery within the stated time

- **Criterion:** The beam of `models.md` §10 recovers to `e(t) <= 0.02 · e(0)` within 3 s of simulated time after release, in 100% of runs with the stated
  parameters.
- **Verification:** numerical.
- **Class:** approximate (ratio `0.02`)

```formal
statement := all(C, pair(pair(sim_session, sim_session), int),
    holds(array.len(rigids(state(fst(fst(C))))) == 0
          and array.len(particles(state(fst(fst(C))))) == array.len(particles(state(snd(fst(C)))))
          and array.all(force_fields(config(state(fst(fst(C))))), F => case(F, [Wind(_) => false, _ => true]))
          and array.len(pending(fst(fst(C)))) == 0 and snd(C) >= 3 * step_rate(config(state(fst(fst(C))))))
    => holds(array.all(array.range(3 * step_rate(config(state(fst(fst(C))))), snd(C) + 1), K =>
         f64.sqrt(x(array.fold(v3.add, v3.zero, array.map(I => v3.make(v3.dot(v3.sub(position(array.at(particles(sim.state_after(fst(fst(C)), K)), I)), position(array.at(particles(state(snd(fst(C)))), I))), v3.sub(position(array.at(particles(sim.state_after(fst(fst(C)), K)), I)), position(array.at(particles(state(snd(fst(C)))), I)))), 0.0, 0.0), array.range(0, array.len(particles(sim.state_after(fst(fst(C)), K))))))) / f64.of_int(array.len(particles(sim.state_after(fst(fst(C)), K))))) =< 0.02 * f64.sqrt(x(array.fold(v3.add, v3.zero, array.map(I => v3.make(v3.dot(v3.sub(position(array.at(particles(state(fst(fst(C)))), I)), position(array.at(particles(state(snd(fst(C)))), I))), v3.sub(position(array.at(particles(state(fst(fst(C)))), I)), position(array.at(particles(state(snd(fst(C)))), I)))), 0.0, 0.0), array.range(0, array.len(particles(state(fst(fst(C))))))))) / f64.of_int(array.len(particles(state(fst(fst(C)))))))))).
evidence := universal.
```

#### AC-PHY-016.3 — Elastic energy of a single spring at rest

- **Criterion:** A `Spring` with stiffness `200` N/m and rest length `1.0` m joins a `Static` body and a dynamic body of mass `1` kg. Gravity is absent
  (`force_fields` empty), `linear_damping = 2` s⁻¹ and `damping_force = 0`. A constant `ApplyForce` of `20` N along the spring axis, pulling away from the
  anchor, runs for `1200` steps. The body is at extension `0.1` m within a relative `2e-3`, the spring multiplier `λ / h²` equals `20` N within a relative
  `2e-3`, and `EnergyReport::elastic` equals `½ · 200 · 0.1² = 1.0` J within a relative `2e-3` (`queries.md` §2.2), 100% of runs.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `2e-3`)

```formal
statement := all(S, sim_session,
    holds(array.len(constraints(state(S))) == 1 and array.len(force_fields(config(state(S)))) == 0
          and array.any(pending(S), I => case(I, [ApplyForce(_, F, 1200) => solver.length(F) == 20.0, _ => false])))
    => holds((S0 is state(S), S1 is sim.state_after(S, 1200), C1 is array.at(constraints(S1), 0), H is solver.h_of(S0),
              case(kind(C1),
                [ Spring(A, B, Rest, Stiff, Dmp) =>
                    ( (Stiff == 200.0 and Rest == 1.0 and Dmp == 0.0 and body.linear_damping(bodies(S), 1) == 2.0) ->
                        ( Ext is v3.distance(constraint.endpoint_point(S1, A), constraint.endpoint_point(S1, B)) - Rest,
                          Lam is lambda(C1) / (H * H),
                          En is sim.elastic_term(1.0 / Stiff, Lam * Lam),
                          f64.abs(Ext - 0.1) =< 2.0e-3 * 0.1 and f64.abs(Lam - 20.0) =< 2.0e-3 * 20.0
                          and f64.abs(En - 0.5 * 200.0 * 0.1 * 0.1) =< 2.0e-3 * (0.5 * 200.0 * 0.1 * 0.1) )
                      ; true ),
                  _ => true ])))).
evidence := universal.
```

### REQ-PHY-017 — Stability checks and speed control

- **Statement:** Build-time stability checks of `sim-state.md` §6.2 reject unstable parameters. The speed clamp and tunnel diagnostic of `solver.md` §2 step 10 and
  §6 are applied and counted.
- **Priority:** must

#### AC-PHY-017.1 — Stability checks reject exactly the unstable configurations

- **Criterion:** Over 10,000 random vegetation and water configurations, a configuration is rejected with `err:sim.unstable_parameters` exactly when
  `stiffness · h² > 1`, `damping · h > 1` (vegetation) or `wave_speed · h / cell_size > 0.7` (water), 100% agreement.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(Cfg, sim_config,
    holds(array.len(displacement_fields(Cfg)) == 1
          and case(kind(array.at(displacement_fields(Cfg), 0)), [Vegetation(P) => true, _ => false]))
    => holds((H is units.substep_length(step_rate(Cfg), substeps(Cfg)),
              case(kind(array.at(displacement_fields(Cfg), 0)),
                [ Vegetation(P) => (build_sim(BuildInput(Cfg, [], [])) == Err("sim.unstable_parameters")) == (stiffness(P) * H * H > 1.0 or damping(P) * H > 1.0), _ => true ]))))
    & all(Cfg, sim_config,
    holds(array.len(displacement_fields(Cfg)) == 1
          and case(kind(array.at(displacement_fields(Cfg), 0)), [Water(W) => true, _ => false]))
    => holds((H is units.substep_length(step_rate(Cfg), substeps(Cfg)),
              case(kind(array.at(displacement_fields(Cfg), 0)),
                [ Water(W) => (build_sim(BuildInput(Cfg, [], [])) == Err("sim.unstable_parameters")) == (wave_speed(W) * H / cell_size(array.at(displacement_fields(Cfg), 0)) > 0.7), _ => true ])))).
evidence := [sampled(gen.VegetationConfig, 10000), sampled(gen.WaterConfig, 10000)].
```

#### AC-PHY-017.2 — Speed clamp holds and is counted

- **Criterion:** After every substep of 1000 steps of a high-energy scene, every body's speed is at most `max_speed`, and `speed_clamps` equals the number of
  clamp events counted by the instrumented run, 100% of substeps.
- **Verification:** property — instrumented run.
- **Class:** exact
- **Formal:** ? AC-PHY-017.2 states the bound "after every substep" and a count "equal to the number of clamp events counted by the instrumented run": `solver.sim_step` and `sim.state_after` expose the state only at step boundaries, `speed_clamps(diagnostics(S))` is cumulative per step (`sim-state.md:108`), and the "instrumented run" counter is not a definition of the specification. Readings: (a) the bound `solver.length(velocity(P)) =< max_speed(config(S))` for every particle and rigid body of `sim.state_after(S, K)` at every `K` in `array.range(1, 1001)`, and `speed_clamps` non-decreasing and equal to the number of substeps in which `solver.speed_exceeds` held (a recount of `solver.clamped_velocity`); (b) as (a) plus a per-substep hook on `solver.substep`. (a) checks fewer instants than the text. Recommendation: (a) with the text of the criterion changed to "after every step". Reversible.

#### AC-PHY-017.3 — Wind drag bound

- **Criterion:** A strand configuration with `h · k · (|W|max + max_speed) / m` above 1 is refused at build with `err:sim.unstable_parameters` and `check` equal to `wind_drag`, and the same configuration with the bound at most 1 is accepted, 100% of 200 random parameter sets.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(I, build_input,
    holds(array.len(nodes(I)) == 1 and array.len(force_fields(config(I))) == 1)
    => holds((Cfg is config(I),
              case(array.at(force_fields(Cfg), 0),
                [ Wind(W) =>
                    case(body(array.at(nodes(I), 0)),
                      [ Some(Bd) => case(kind(Bd),
                          [ ParticleChain(Sp) =>
                              case(radius(Sp),
                                [ Uniform(R) =>
                                    ( Bound is units.substep_length(step_rate(Cfg), substeps(Cfg))
                                               * (0.5 * air_density(W) * drag_coefficient(W) * forces.particle_area(R))
                                               * (solver.length(base_velocity(W)) + f64.sqrt(3.0) * amplitude(gust(W)) + max_speed(Cfg))
                                               / particle_mass(Sp),
                                      ( Bound > 1.0 -> (build_sim(I) == Err("sim.unstable_parameters") and err.detail(build_sim(I), "check") == "wind_drag") ; true )
                                      and ( Bound =< 1.0 -> case(build_sim(I), [Ok(_) => true, Err(_) => false]) ; true ) ),
                                  _ => true ]),
                            _ => true ]),
                        None() => true ]),
                  _ => true ])))).
evidence := sampled(gen.StrandBuildInput, 200).
```

### REQ-PHY-018 — Constraint and body order is canonical

- **Statement:** The solve order of constraints and bodies is the order of `solver.md` §3 and §4, independent of insertion order.
- **Priority:** must

#### AC-PHY-018.1 — Insertion order does not change the result

- **Criterion:** For 100 random permutations of the authored constraint list (ids fixed), the state hash after 500 steps is the same in every run.
- **Verification:** property — permutations.
- **Class:** exact

```formal
statement := all(C, pair(sim_session, array(int)),
    holds(array.len(snd(C)) == array.len(constraints(state(fst(C))))
          and array.all(array.range(0, array.len(snd(C))), I => array.any(snd(C), J => J == I)))
    => holds((S is fst(C), P is snd(C), S0 is state(S), Inp is map.insert(sim.no_input_map, step(S0), pending(S)),
              S0p is sim_state.with_constraints(S0, array.map(I => array.at(constraints(S0), I), P)),
              Kp is ConstraintKeyTable(array.map(I => array.at(keys(constraint_keys(S)), I), P)),
              case(solver.run_steps(bodies(S), constraint_keys(S), S0, 500, Inp),
                [ Ok(Ra) => case(solver.run_steps(bodies(S), Kp, S0p, 500, Inp),
                    [ Ok(Rb) => particles(fst(Ra)) == particles(fst(Rb)) and rigids(fst(Ra)) == rigids(fst(Rb))
                                and array.all(array.range(0, array.len(P)), I => array.at(constraints(fst(Rb)), I) == array.at(constraints(fst(Ra)), array.at(P, I))),
                      Err(_) => false ]),
                  Err(_) => false ])))).
evidence := sampled(gen.ConstraintPermutation, 100).
```

### REQ-PHY-019 — Bit-exact determinism across targets

- **Statement:** For a fixed state and fixed inputs, the step returns bit-identical states and events on native x86-64, native aarch64 and wasm32, as
  `determinism.md` §1 states.
- **Priority:** must

#### AC-PHY-019.1 — Golden scenes agree on every target

- **Criterion:** The state hashes of the eleven golden scenes G1 to G11 (TEST-PHY-040 to TEST-PHY-044 and TEST-PHY-114 to TEST-PHY-119) after their last step equal the recorded golden hashes on all three
  targets, 100% of scenes.
- **Verification:** conformance — the cross-target harness of VER.
- **Class:** exact

```test
kind := conformance.
given := [Scenes is [g1, g2, g3, g4, g5, g6, g7, g8, g9, g10, g11], Hash is (G => enc.state_hash(sim.state_after(G, golden_steps(G))))].
reference := [x86_64, aarch64, wasm32].
expect := [array.all(Scenes, G => Hash(G) == golden_hash(G))].
```

#### AC-PHY-019.2 — No forbidden arithmetic in the crate

- **Criterion:** The lint run on `eidovra-physics` reports zero uses of `mul_add`, `powi`, `powf`, `hypot`, `exp`, `ln`, or any method of `determinism.md`
  §2 outside the `eidovra_math` wrapper.
- **Verification:** static-analysis — `clippy::disallowed_methods`.
- **Class:** exact

```formal
statement := holds(array.all(["mul_add", "powi", "powf", "hypot", "exp", "ln"], M => static.uses("eidovra-physics", M) == 0))
    & holds(array.all(static.methods_outside("eidovra-physics", "eidovra_math"), M => array.any(["sqrt", "atan2", "tan", "floor", "fract", "total_cmp"], A => A == M))).
evidence := [static("clippy::disallowed_methods over eidovra-physics for mul_add, powi, powf, hypot, exp and ln"), static("clippy::disallowed_methods over eidovra-physics against the allowed methods of determinism.md section 2, the eidovra_math wrapper excluded")].
```

### REQ-PHY-020 — Inputs are applied in list order and the split of inline and job execution does not change results

- **Statement:** The inputs of a step are applied in list order at the start of the step. A run of steps gives the same result inline or as a job.
- **Priority:** must

#### AC-PHY-020.1 — Input order is list order

- **Criterion:** Two impulses `J1`, `J2` on the same body applied in one step in list order `[J1, J2]` give a velocity equal to `(J1 + J2) / m` plus the gravity contribution, computed in `f64` in the summation order of `[J1, J2]` (the reference sum taken in list order) and compared with a tolerance of `1e-9` relative, 100% of cases over 1000 random pairs.
- **Verification:** unit.
- **Class:** approximate (relative tolerance `1e-9`)

```formal
statement := all(C, pair(sim_session, pair(v3, v3)),
    holds(array.len(particles(state(fst(C)))) == 1 and array.len(rigids(state(fst(C)))) == 0 and array.len(constraints(state(fst(C)))) == 0
          and array.len(pending(fst(C))) == 0 and body.linear_damping(bodies(fst(C)), 0) == 0.0)
    => holds((Sess is fst(C), S0 is state(Sess), J1 is fst(snd(C)), J2 is snd(snd(C)), M is sim.body_mass(bodies(Sess), Particle(0)),
              Withj is solver.sim_step(bodies(Sess), constraint_keys(Sess), S0, [ApplyImpulse(Particle(0), J1, None()), ApplyImpulse(Particle(0), J2, None())]),
              Without is solver.sim_step(bodies(Sess), constraint_keys(Sess), S0, []),
              case(Withj, [ Ok(Ra) => case(Without, [ Ok(Rb) =>
                    ( Ref is v3.add(velocity(array.at(particles(fst(Rb)), 0)), v3.div(v3.add(J1, J2), M)),
                      solver.length(v3.sub(velocity(array.at(particles(fst(Ra)), 0)), Ref)) =< 1.0e-9 * solver.length(Ref) ),
                    Err(_) => false ]),
                  Err(_) => false ])))).
evidence := sampled(gen.ImpulsePairSession, 1000).
```

#### AC-PHY-020.2 — Inline and job runs agree

- **Criterion:** 40 steps run as eight inline commands of 5 steps each, and 40 steps run as one job (`sim-jobs.md`), give equal state hashes, 100% of cases over 100 random scenes.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [Session is generated(100, sim_session), sim.exists(State, Actor)].
do := [Inline is array.fold(Acc, _ => sim.stepped_state(Acc, Actor, 5), State, array.range(0, 8)),
       Job is sim.job_started_state(State, Actor, 40, Cmd)].
expect := [enc.state_hash(sim.sim_state_of(Inline, Actor)) == enc.state_hash(sim.sim_state_of(Job, Actor))].
```

### REQ-PHY-021 — Non-finite values are rejected

- **Statement:** NaN and infinity never enter a state. Inputs and authored values are checked before use, and a step that would produce a non-finite
  value returns an error with the caller's state unchanged.
- **Priority:** must

#### AC-PHY-021.1 — Injected non-finite inputs are rejected

- **Criterion:** For 10,000 random injections of NaN or infinity into every numeric field of every input and authored payload, every injection returns an
  error and the state hash is unchanged, 100% of injections.
- **Verification:** fuzz — generated non-finite payloads.
- **Class:** exact
- **Formal:** ? AC-PHY-021.1 injects NaN or infinity "into every numeric field of every input and authored payload" and requires "an error" with the state hash unchanged, but the specification gives no single predicate or error code for it: an input rejected at `solver.apply_input` and an authored payload rejected at `build_sim` carry different codes (`err:sim.nonfinite_state` of `errors.md:97` is for a substep result, `err:physics.invalid_parameter` for authored fields), the finite checks are per type (`v3.finite`, `quat.finite`, `solver.state_finite`), and "state hash unchanged" is a property of the command transition (the state is a value). Readings: (a) any `Err` for each injection, with `enc.state_hash(state)` of the session unchanged; (b) the specific code per entry point. Recommendation: (b), one row per entry point of the decision tables, since (a) accepts a wrong code. Reversible.

