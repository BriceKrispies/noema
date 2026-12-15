# Requirements: the formulas written out for the step (ADR-1167)

Owner: PHY. These requirements check the formulas that ADR-1167 and its follow-up added to `solver.md`, `forces-fields.md`, `colliders.md` and
`constraints.md`. Each one has a property, a bounded check or a worked example, so the formula is checked and not only stated.

### REQ-PHY-071 — The gust noise interpolation is the nested linear interpolation

- **Statement:** `forces.interpolate` combines the sixteen lattice corner values by `lerp(a, b, u) = a + (b - a) * u` in four rounds, over x, then y, then z,
  then t (`forces-fields.md` section 10.1, ADR-1167 decision 1).
- **Priority:** must

#### AC-PHY-071.1 — A worked example is exact

- **Criterion:** With the corner values `c[K] = K` for `K = 0..15` (the offset of x the lowest bit of `K`), `forces.interpolate(c, 0.5, 0.5, 0.5, 0.5)` is `7.5` bit for bit
  (every intermediate value is a dyadic rational, so no rounding occurs), and `forces.interpolate(c, 0.25, 0.0, 0.0, 0.0)` is `0.25` bit for bit.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(forces.interpolate([0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0, 13.0, 14.0, 15.0], 0.5, 0.5, 0.5, 0.5) == 7.5
        and forces.interpolate([0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0, 13.0, 14.0, 15.0], 0.25, 0.0, 0.0, 0.0) == 0.25).
evidence := concrete.
```

#### AC-PHY-071.2 — The corner values are reproduced

- **Criterion:** For 10,000 random corner arrays with values in `[-1, 1]` and every one of the sixteen choices of `(u_x, u_y, u_z, u_t)` in `{0, 1}^4`, the result differs from
  the corner value of that choice by at most `2e-15`. With `u = 0` along every axis the result is the corner `c[0]` bit for bit.
- **Verification:** property.
- **Class:** approximate (absolute tolerance `2e-15`)

```formal
statement := all(C, array(f64), holds(array.len(C) == 16 and array.all(C, X => -1.0 =< X and X =< 1.0))
        => holds(array.all(array.range(0, 16), K => f64.abs(forces.interpolate(C, f64.of_int(K rem 2), f64.of_int((K / 2) rem 2), f64.of_int((K / 4) rem 2), f64.of_int(K / 8)) - array.at(C, K)) =< 2.0e-15)
            and forces.interpolate(C, 0.0, 0.0, 0.0, 0.0) == array.at(C, 0))).
evidence := sampled(gen.CornerArray, 10000).
```

#### AC-PHY-071.3 — The interpolation is linear along each axis

- **Criterion:** For 10,000 random corner arrays and random `u` in `[0, 1]` for the three other axes, the value as a function of the fourth `u` differs from the straight line
  through its values at `0` and `1` by at most `2e-15`, for each of the four axes; the result lies in `[-1, 1]` up to `2e-15`.
- **Verification:** property.
- **Class:** approximate (absolute tolerance `2e-15`)

```formal
statement := all(P, pair(array(f64), array(f64)),
        holds(array.len(fst(P)) == 16 and array.all(fst(P), X => -1.0 =< X and X =< 1.0)
            and array.len(snd(P)) == 4 and array.all(snd(P), X => 0.0 =< X and X =< 1.0))
        => holds(array.all([0, 1, 2, 3], A => f64.abs(forces.interpolate(fst(P), array.at(snd(P), 0), array.at(snd(P), 1), array.at(snd(P), 2), array.at(snd(P), 3)) - forces.lerp(forces.interpolate(fst(P), array.at(array.set(snd(P), A, 0.0), 0), array.at(array.set(snd(P), A, 0.0), 1), array.at(array.set(snd(P), A, 0.0), 2), array.at(array.set(snd(P), A, 0.0), 3)), forces.interpolate(fst(P), array.at(array.set(snd(P), A, 1.0), 0), array.at(array.set(snd(P), A, 1.0), 1), array.at(array.set(snd(P), A, 1.0), 2), array.at(array.set(snd(P), A, 1.0), 3)), array.at(snd(P), A))) =< 2.0e-15)
            and -1.0 - 2.0e-15 =< forces.interpolate(fst(P), array.at(snd(P), 0), array.at(snd(P), 1), array.at(snd(P), 2), array.at(snd(P), 3)) and forces.interpolate(fst(P), array.at(snd(P), 0), array.at(snd(P), 1), array.at(snd(P), 2), array.at(snd(P), 3)) =< 1.0 + 2.0e-15)).
evidence := sampled(gen.CornerAndPoint, 10000).
```

### REQ-PHY-077 — A `Fixed` collider has no body in a contact

- **Statement:** `ContactManifold::body_a`, `ContactManifold::body_b`, `ContactView` and `SimEvent::Contact` carry `Option<BodyRef>`: a `Fixed` collider gives `None`, a collider that
  follows a body gives `Some` of that body (`colliders.md` section 5, ADR-1167 decision 5).
- **Priority:** must

#### AC-PHY-077.1 — Fixed gives none, a body gives some

- **Criterion:** A dynamic sphere resting on a `Fixed` plane gives a manifold with `body_a = Some(Rigid(0))` and `body_b = None`, the `Contact` event of the step with the same two values, and
  the `ContactView` of `qry:sim.contacts` with the same two values; two dynamic bodies give `Some` on both sides; 100% of 100 random scenes.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [fixture("dynamic-sphere-on-fixed-plane"), fixture("two-dynamic-bodies"), generated(100, "random scenes")].
do := [cmd:sim.step(1), collider.manifolds, solver.contact_events, qry:sim.contacts()].
expect := [body_a(manifold) == Some(Rigid(0)), body_b(manifold) == None(), body_a(contact_event) == body_a(manifold), body_b(contact_event) == body_b(manifold), body_a(contact_view) == body_a(manifold), body_b(contact_view) == body_b(manifold), two_dynamic_bodies_give_Some_on_both_sides].
```

### REQ-PHY-078 — Only a distance constraint and a spring damp

- **Statement:** `Distance` has the field `damping` and `Spring` damps by `damping_force`; `Anchor`, `Bending`, `Dihedral`, `Ball`, `Hinge`, `ConeTwist` and `AngularLimit` have no `damping`
  field (`constraints.md` section 5, ADR-1167 decision 7).
- **Priority:** must

#### AC-PHY-078.1 — A worked damping application

- **Criterion:** A `Distance` with `damping = 10` between two free particles with `w_a + w_b = 1` kg⁻¹, relative normal velocity `1` m/s, at `h = 0.01` s has `f = min(1, 10 · 0.01) = 0.1`
  and the relative normal velocity `0.9` m/s after one damping application (`constraints.md` section 5 steps 1 to 3), within `1e-12` m/s. With `damping = 0` the velocities are unchanged bit for bit.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-12` m/s)

```formal
statement := holds(constraint.damping_factor(10.0, 0.01) == 0.1
        and f64.abs(v3.dot(v3.sub(constraint.damped_va(v3.make(0.5,0.0,0.0), 0.5, constraint.damping_lambda(constraint.damping_factor(10.0, 0.01), 1.0, 0.5, 0.5), v3.make(1.0,0.0,0.0)), constraint.damped_vb(v3.make(-0.5,0.0,0.0), 0.5, constraint.damping_lambda(constraint.damping_factor(10.0, 0.01), 1.0, 0.5, 0.5), v3.make(1.0,0.0,0.0))), v3.make(1.0,0.0,0.0)) - 0.9) =< 1.0e-12
        and constraint.damped_va(v3.make(0.5,0.0,0.0), 0.5, constraint.damping_lambda(constraint.damping_factor(0.0, 0.01), 1.0, 0.5, 0.5), v3.make(1.0,0.0,0.0)) == v3.make(0.5,0.0,0.0)
        and constraint.damped_vb(v3.make(-0.5,0.0,0.0), 0.5, constraint.damping_lambda(constraint.damping_factor(0.0, 0.01), 1.0, 0.5, 0.5), v3.make(1.0,0.0,0.0)) == v3.make(-0.5,0.0,0.0)).
evidence := concrete.
```

#### AC-PHY-078.2 — The other kinds do not damp

- **Criterion:** For each of `Anchor`, `Bending`, `Dihedral`, `Ball`, `Hinge`, `ConeTwist` and `AngularLimit`, the damping stage of a substep (`solver.constraints_damped`) leaves every linear and angular velocity
  unchanged bit for bit, for 1000 random states each.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(K, constraint_kind, all(S, sim_state,
        holds(solver.rank_of(K) == 1 or solver.rank_of(K) == 2
            or (particles(solver.constraints_damped(S, solver.h_of(S))) == particles(S)
                and rigids(solver.constraints_damped(S, solver.h_of(S))) == rigids(S))))).
evidence := sampled_each(gen.SimStateOfKind, 1000).
```

### REQ-PHY-079 — The friction displacement is shared through the weights and arms of the normal projection

- **Statement:** The friction displacement `Δ` of one contact point is applied with `u = Δ / (w_a + w_b)`: side `a` moves by `w_a · u` and rotates by `inv_inertia_world · (r_a × u)`, side `b` moves by
  `−w_b · u` and rotates by `inv_inertia_world · (r_b × (−u))`; a pair with `w_a + w_b = 0` is unchanged (`solver.md` section 5.2, ADR-1167 decision 6).
- **Priority:** must

#### AC-PHY-079.1 — The relative linear correction is exactly Δ

- **Criterion:** For two free particles with `w_a = w_b = 1` and `Δ = (-0.2, 0, 0)`, the position of `a` changes by `(-0.1, 0, 0)` and that of `b` by `(0.1, 0, 0)`, so `x_a − x_b` changes by `Δ` within `1e-15`. For
  `w_a = 2`, `w_b = 0.5` the change of `x_a − x_b` is `Δ` within `1e-15`. For random `w_a`, `w_b` with `w_a + w_b > 0` and random `Δ`, 10,000 times, the change of `x_a − x_b` is `Δ` within `1e-12 · |Δ|`.
- **Verification:** property.
- **Class:** approximate (relative tolerance `1e-12`)

```formal
statement := holds(solver.length(v3.sub(v3.sub(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 1.0 + 1.0), 1.0), v3.neg(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 1.0 + 1.0), 1.0))), v3.make(-0.2,0.0,0.0))) =< 1.0e-15
        and solver.length(v3.sub(v3.sub(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 2.0 + 0.5), 2.0), v3.neg(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 2.0 + 0.5), 0.5))), v3.make(-0.2,0.0,0.0))) =< 1.0e-15)
    & all(P, pair(f64, pair(f64, v3)), holds(fst(P) + fst(snd(P)) > 0.0)
        => holds(solver.length(v3.sub(v3.sub(v3.scale(v3.div(snd(snd(P)), fst(P) + fst(snd(P))), fst(P)), v3.neg(v3.scale(v3.div(snd(snd(P)), fst(P) + fst(snd(P))), fst(snd(P))))), snd(snd(P)))) =< 1.0e-12 * solver.length(snd(snd(P))))).
evidence := [concrete, sampled(gen.WeightsDelta, 10000)].
```

#### AC-PHY-079.2 — A fixed side takes no share

- **Criterion:** With side `a` a `Fixed` collider (`w_a = 0`) and `w_b = 0.5`, `Δ = (-0.2, 0, 0)` moves `b` by `(0.2, 0, 0)`, within `1e-15`: the change of `x_a − x_b` is `Δ`, and `a` does not move. With `w_a + w_b = 0` the state is unchanged bit for bit.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-15` m)

```formal
statement := holds(solver.length(v3.sub(v3.neg(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 0.0 + 0.5), 0.5)), v3.make(0.2,0.0,0.0))) =< 1.0e-15
        and solver.length(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 0.0 + 0.5), 0.0)) == 0.0
        and solver.length(v3.sub(v3.sub(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 0.0 + 0.5), 0.0), v3.neg(v3.scale(v3.div(v3.make(-0.2,0.0,0.0), 0.0 + 0.5), 0.5))), v3.make(-0.2,0.0,0.0))) =< 1.0e-15)
    & all(P, pair(sim_state, pair(contact_manifold, v3)),
        holds(collider.inv_mass_of(fst(P), collider_a(fst(snd(P)))) + collider.inv_mass_of(fst(P), collider_b(fst(snd(P)))) == 0.0)
        => holds(solver.friction_apply(fst(P), solver.start_of(fst(P)), fst(snd(P)), 0, snd(snd(P))) == fst(P))).
evidence := [concrete, universal].
```

#### AC-PHY-079.3 — The rotational part of a worked example

- **Criterion:** A rigid side `a` with `inv_inertia_world = identity`, arm `r_a = (0, 1, 0)`, `w_a = w_b = 1` and `Δ = (-0.2, 0, 0)` has `u = (-0.1, 0, 0)` and the rotation vector `Δθ = r_a × u = (0, 0, 0.1)` within `1e-15` rad.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-15` rad)

```formal
statement := holds(solver.length(v3.sub(solver.inv_inertia_apply(quat.identity(), v3.make(1.0,1.0,1.0), v3.cross(v3.make(0.0,1.0,0.0), v3.make(-0.1,0.0,0.0))), v3.make(0.0,0.0,0.1))) =< 1.0e-15).
evidence := concrete.
```

### REQ-PHY-080 — The tunnel risk count compares the displacement per substep with the thickness

- **Statement:** A body counts one `tunnel_risk` in a substep when `speed · h` exceeds the thickness of its collider, the thickness of a shape being its smallest width, and that of a particle `2 · radius`
  (`solver.md` section 9.1, ADR-1167 decision 8).
- **Priority:** must

#### AC-PHY-080.1 — Thickness of each shape, worked examples

- **Criterion:** `collider.thickness` is `Some(0.1)` for a `Sphere` or `Capsule` of radius `0.05`; `Some(0.02)` for a `Box` of half extents `(0.5, 0.01, 0.5)`; `Some(0.0)` for a `Cylinder` with `half_height = 0`; `Some(0.5)`
  for the `Prism` of the unit square with `y_min = 0`, `y_max = 0.5`; `Some(1.4142135623730951)` within `2e-16` for the `Prism` of the triangle `(0,0), (2,0), (0,2)` with `y_min = 0`, `y_max = 10`; `None()` for a `Plane` and
  a `Heightfield`.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `2e-16` m)

```formal
statement := holds(case(collider.thickness(Sphere(0.05)), [ Some(Th) => f64.abs(Th - 0.1) =< 2.0e-16, None() => false ])
        and case(collider.thickness(Capsule(v3.zero, v3.make(0.0, 1.0, 0.0), 0.05)), [ Some(Th) => f64.abs(Th - 0.1) =< 2.0e-16, None() => false ])
        and case(collider.thickness(Box(v3.make(0.5, 0.01, 0.5))), [ Some(Th) => f64.abs(Th - 0.02) =< 2.0e-16, None() => false ])
        and case(collider.thickness(Cylinder(1.0, 0.0)), [ Some(Th) => f64.abs(Th - 0.0) =< 2.0e-16, None() => false ])
        and case(collider.thickness(Prism([Vec2(0.0, 0.0), Vec2(1.0, 0.0), Vec2(1.0, 1.0), Vec2(0.0, 1.0)], 0.0, 0.5)), [ Some(Th) => f64.abs(Th - 0.5) =< 2.0e-16, None() => false ])
        and case(collider.thickness(Prism([Vec2(0.0, 0.0), Vec2(2.0, 0.0), Vec2(0.0, 2.0)], 0.0, 10.0)), [ Some(Th) => f64.abs(Th - 1.4142135623730951) =< 2.0e-16, None() => false ])
        and case(collider.thickness(Plane(v3.make(0.0, 1.0, 0.0), 0.0)), [ None() => true, Some(_) => false ])
        and case(collider.thickness(Heightfield(2, 2, 1.0, [0.0, 0.0, 0.0, 0.0])), [ None() => true, Some(_) => false ])).
evidence := concrete.
```

#### AC-PHY-080.2 — The count

- **Criterion:** At `h = 1/480` s, a sphere of radius `0.05` moving at `60` m/s counts one (`60 · h = 0.125 > 0.1`), at `40` m/s counts none (`0.0833 < 0.1`); a box of half extents `(0.5, 0.01, 0.5)` at `12` m/s counts one, at `8` m/s
  none; a static body counts none. The counts add to `Diagnostics::tunnel_risk`, and no pose or velocity changes.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(solver.exceeds(1.0 / 480.0, 60.0, collider.thickness(Sphere(0.05))) == 1
        and solver.exceeds(1.0 / 480.0, 40.0, collider.thickness(Sphere(0.05))) == 0
        and solver.exceeds(1.0 / 480.0, 12.0, collider.thickness(Box(v3.make(0.5, 0.01, 0.5)))) == 1
        and solver.exceeds(1.0 / 480.0, 8.0, collider.thickness(Box(v3.make(0.5, 0.01, 0.5)))) == 0
        and solver.exceeds(1.0 / 480.0, 0.0, collider.thickness(Sphere(0.05))) == 0)
    & all(S, sim_state, holds(tunnel_risk(diagnostics(solver.tunnel_counted(S, 1.0 / 480.0))) == tunnel_risk(diagnostics(S)) + solver.tunnel_risk_added(S, 1.0 / 480.0)
        and particles(solver.tunnel_counted(S, 1.0 / 480.0)) == particles(S)
        and rigids(solver.tunnel_counted(S, 1.0 / 480.0)) == rigids(S))).
evidence := [concrete, universal].
```

### REQ-PHY-081 — The constraint order reads the session's key table

- **Statement:** The projection order of each iteration is the sorted order of `(rank(kind), origin, id_key)` read from `SimSession::constraint_keys`, which holds one key per constraint and is not hashed
  and not recorded (`solver.md` section 3, `commands.md` type `ConstraintKeyTable`, ADR-1167 decision 9).
- **Priority:** must

#### AC-PHY-081.1 — A worked order

- **Criterion:** For the constraints `[Anchor generated (1, 0), Distance authored id 5, Distance authored id 3, Anchor authored id 5, Distance generated (0, 2)]`, `solver.constraint_sequence` is `[3, 0, 2, 1, 4]`: the authored
  anchor before the generated one, the authored distances by `Id` (3 then 5), the generated distance last.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(array.sort(array.range(0, 5), solver.constraint_before([Generated(1, 0), Authored(Id(0, 5)), Authored(Id(0, 3)), Authored(Id(0, 5)), Generated(0, 2)],
            [ConstraintState(Anchor(Endpoint(Rigid(0), v3.zero), 0, 0.0), None(), true, 0.0, 0.0, v3.zero), ConstraintState(Distance(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), 1.0, 0.0, 0.0), None(), true, 0.0, 0.0, v3.zero), ConstraintState(Distance(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), 1.0, 0.0, 0.0), None(), true, 0.0, 0.0, v3.zero), ConstraintState(Anchor(Endpoint(Rigid(0), v3.zero), 0, 0.0), None(), true, 0.0, 0.0, v3.zero), ConstraintState(Distance(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), 1.0, 0.0, 0.0), None(), true, 0.0, 0.0, v3.zero)])) == [3, 0, 2, 1, 4]).
evidence := concrete.
```

#### AC-PHY-081.2 — The order is a total order independent of the array order

- **Criterion:** For 1000 random constraint sets with distinct keys, shuffling the array order (and the key table with it) gives the same sequence of keys, and the sequence is strictly increasing in the key. The state hash
  after a step of a scene is equal whether the table is present in the session or rebuilt from the build input, and the encoding of `SimState` has no key table.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, pair(pair(sim_state, constraint_key_table), array(int)),
        holds(array.len(keys(snd(fst(P)))) == array.len(constraints(fst(fst(P)))) and array.len(snd(P)) == array.len(constraints(fst(fst(P))))
            and array.len(array.dedup(keys(snd(fst(P))))) == array.len(keys(snd(fst(P)))) and array.sort(snd(P)) == array.range(0, array.len(snd(P))))
        => holds(array.map(I => array.at(keys(ConstraintKeyTable(array.map(K => array.at(keys(snd(fst(P))), array.at(snd(P), K)), array.range(0, array.len(snd(P)))))), I), solver.constraint_sequence(ConstraintKeyTable(array.map(K => array.at(keys(snd(fst(P))), array.at(snd(P), K)), array.range(0, array.len(snd(P))))), sim_state.with_constraints(fst(fst(P)), array.map(K => array.at(constraints(fst(fst(P))), array.at(snd(P), K)), array.range(0, array.len(snd(P))))))) == array.map(I => array.at(keys(snd(fst(P))), I), solver.constraint_sequence(snd(fst(P)), fst(fst(P))))
            and array.all(array.range(0, array.len(solver.constraint_sequence(snd(fst(P)), fst(fst(P)))) - 1), I => solver.constraint_before(keys(snd(fst(P))), constraints(fst(fst(P))), array.at(solver.constraint_sequence(snd(fst(P)), fst(fst(P))), I), array.at(solver.constraint_sequence(snd(fst(P)), fst(fst(P))), I + 1)))))
    & all(Q, pair(sim_session, sim_session),
        holds(state(fst(Q)) == state(snd(Q)) and bodies(fst(Q)) == bodies(snd(Q)) and pending(fst(Q)) == pending(snd(Q))
            and solver.constraint_sequence(constraint_keys(fst(Q)), state(fst(Q))) == solver.constraint_sequence(constraint_keys(snd(Q)), state(snd(Q))))
        => holds(enc.state_hash(sim.state_after(fst(Q), 1)) == enc.state_hash(sim.state_after(snd(Q), 1)))).
evidence := [sampled(gen.KeyedConstraintSet, 1000), universal].
```

### REQ-PHY-082 — A particle uses `inv_mass`, never a mass

- **Statement:** For a particle the acceleration is `a = F · inv_mass` with gravity entering as the acceleration `g · gravity_scale`; the drag divisor is `1 + (h · c) · inv_mass`; an impulse changes the velocity by
  `impulse · inv_mass` (`solver.md` section 12.6b, ADR-1167 follow-up, ADR-1166).
- **Priority:** must

#### AC-PHY-082.1 — Worked examples

- **Criterion:** A particle with `inv_mass = 0.5` and an applied force `(2, 0, 0)` with no field has `a = (1, 0, 0)`. With a `Gravity { g = (0, -9.81, 0) }` field and `gravity_scale = 1.0` the gravity term of `a` is `(0, -9.81, 0)` bit for bit
  for `inv_mass = 0.5` and for `inv_mass = 2.0`. A `LinearDrag { c = 4 }` at `h = 0.5` with `inv_mass = 0.25` divides the velocity `(3, 0, 0)` by `1.5`, giving `(2, 0, 0)`. An impulse `(1, 0, 0)` with `inv_mass = 0.25` changes
  the velocity by `(0.25, 0, 0)`; all bit for bit.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(solver.acceleration(v3.make(2.0,0.0,0.0), 0.5) == v3.make(1.0,0.0,0.0)
        and forces.field_accel(0.5, 1.0, 0.0, v3.zero, v3.zero, 0.0, Gravity(v3.make(0.0,-9.81,0.0))) == v3.make(0.0,-9.81,0.0)
        and forces.field_accel(2.0, 1.0, 0.0, v3.zero, v3.zero, 0.0, Gravity(v3.make(0.0,-9.81,0.0))) == v3.make(0.0,-9.81,0.0)
        and solver.particle_drag_damped(v3.make(3.0,0.0,0.0), 0.5, 4.0, ParticleState(v3.zero, v3.zero, 0.25, 0.1)) == v3.make(2.0,0.0,0.0)
        and solver.particle_impulse_velocity(ParticleState(v3.zero, v3.zero, 0.25, 0.1), v3.make(1.0,0.0,0.0)) == v3.make(0.25,0.0,0.0)).
evidence := concrete.
```

#### AC-PHY-082.2 — A pinned particle is unchanged and drag never reverses

- **Criterion:** A particle with `inv_mass = 0.0` keeps its velocity bit for bit under the force, drag and impulse stages of a step. For 10,000 random `h >= 0`, `c >= 0`, `inv_mass >= 0` the drag divisor `1 + (h · c) · inv_mass` is at least `1`,
  and the drag stage never changes the sign of a velocity component and never increases its magnitude.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(T, body_table, all(S, sim_state, all(H, f64, all(Tm, f64, all(J, v3,
        holds(array.all(array.range(0, array.len(particles(S))), I => inv_mass(array.at(particles(S), I)) \== 0.0 or velocity(array.at(particles(solver.forced_state(T, S, H, Tm)), I)) == velocity(array.at(particles(S), I)))
            and array.all(array.range(0, array.len(particles(S))), I => inv_mass(array.at(particles(S), I)) \== 0.0 or velocity(array.at(particles(solver.damped_state(T, S, H)), I)) == velocity(array.at(particles(S), I)))
            and array.all(array.range(0, array.len(particles(S))), I => inv_mass(array.at(particles(S), I)) \== 0.0 or velocity(array.at(particles(solver.apply_impulse(T, S, Particle(I), J, None())), I)) == velocity(array.at(particles(S), I))))))))) 
    & all(P, pair(f64, pair(f64, pair(f64, v3))),
        holds(0.0 =< fst(P) and 0.0 =< fst(snd(P)) and 0.0 =< fst(snd(snd(P))))
        => holds(1.0 + (fst(P) * fst(snd(P))) * fst(snd(snd(P))) >= 1.0
            and array.all([0, 1, 2], K => constraint.component(solver.particle_drag_damped(snd(snd(snd(P))), fst(P), fst(snd(P)), ParticleState(v3.zero, v3.zero, fst(snd(snd(P))), 0.1)), K) * constraint.component(snd(snd(snd(P))), K) >= 0.0
                and f64.abs(constraint.component(solver.particle_drag_damped(snd(snd(snd(P))), fst(P), fst(snd(P)), ParticleState(v3.zero, v3.zero, fst(snd(snd(P))), 0.1)), K)) =< f64.abs(constraint.component(snd(snd(snd(P))), K))))).
evidence := [universal, sampled(gen.DragCase, 10000)].
```

### REQ-PHY-072 — The rotation-only projections use the stated gradients and weights

- **Statement:** The axis alignment and the limit of `Hinge`, `AngularLimit` and the swing and twist of `ConeTwist` project with the gradients `g_i = ∂C / ∂θ_i` and the weights `g_iᵀ I_i⁻¹ g_i`
  of `constraints.md` section 9 (ADR-1167 decision 2).
- **Priority:** must

#### AC-PHY-072.1 — The gradients are the derivatives of the constraint values

- **Criterion:** For 10,000 random orientations and random unit axes, each gradient of the table of `constraints.md` section 9 (hinge alignment for `a` and `b`, the angle gradients, the swing component
  gradients) differs from the central finite difference of `C` under a world rotation of the body about each coordinate axis, with step `1e-6` rad, by at most `1e-8`.
- **Verification:** property.
- **Class:** approximate (absolute tolerance `1e-8`)

```formal
statement := all(P, pair(pair(quat, quat), pair(v3, v3)), holds(f64.abs(solver.length(fst(snd(P))) - 1.0) =< 1.0e-12 and f64.abs(solver.length(snd(snd(P))) - 1.0) =< 1.0e-12 and f64.abs(math.sqrt(quat.dot(fst(fst(P)), fst(fst(P)))) - 1.0) =< 1.0e-12 and f64.abs(math.sqrt(quat.dot(snd(fst(P)), snd(fst(P)))) - 1.0) =< 1.0e-12)
        => holds(array.all([0, 1, 2], K => f64.abs(v3.dot(constraint.align_grad_a(quat.rotate(fst(fst(P)), fst(snd(P))), quat.rotate(snd(fst(P)), snd(snd(P))), fst(collider.tangent_basis(quat.rotate(fst(fst(P)), fst(snd(P)))))), constraint.v3_make_e(K)) - (((v3.dot(v3.cross(quat.rotate(quat.mul(quat.make(math.cos(1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(1.0e-6 / 2.0))), fst(fst(P))), fst(snd(P))), quat.rotate(snd(fst(P)), snd(snd(P)))), fst(collider.tangent_basis(quat.rotate(fst(fst(P)), fst(snd(P))))))) - (v3.dot(v3.cross(quat.rotate(quat.mul(quat.make(math.cos(-1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(-1.0e-6 / 2.0))), fst(fst(P))), fst(snd(P))), quat.rotate(snd(fst(P)), snd(snd(P)))), fst(collider.tangent_basis(quat.rotate(fst(fst(P)), fst(snd(P)))))))) / 2.0e-6)) =< 1.0e-8 and f64.abs(v3.dot(constraint.align_grad_b(quat.rotate(fst(fst(P)), fst(snd(P))), quat.rotate(snd(fst(P)), snd(snd(P))), fst(collider.tangent_basis(quat.rotate(fst(fst(P)), fst(snd(P)))))), constraint.v3_make_e(K)) - (((v3.dot(v3.cross(quat.rotate(fst(fst(P)), fst(snd(P))), quat.rotate(quat.mul(quat.make(math.cos(1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(1.0e-6 / 2.0))), snd(fst(P))), snd(snd(P)))), fst(collider.tangent_basis(quat.rotate(fst(fst(P)), fst(snd(P))))))) - (v3.dot(v3.cross(quat.rotate(fst(fst(P)), fst(snd(P))), quat.rotate(quat.mul(quat.make(math.cos(-1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(-1.0e-6 / 2.0))), snd(fst(P))), snd(snd(P)))), fst(collider.tangent_basis(quat.rotate(fst(fst(P)), fst(snd(P)))))))) / 2.0e-6)) =< 1.0e-8 and f64.abs(v3.dot(v3.neg(quat.rotate(fst(fst(P)), fst(snd(P)))), constraint.v3_make_e(K)) - (((constraint.angular_phi(quat.mul(quat.make(math.cos(1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(1.0e-6 / 2.0))), fst(fst(P))), snd(fst(P)), fst(snd(P)))) - (constraint.angular_phi(quat.mul(quat.make(math.cos(-1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(-1.0e-6 / 2.0))), fst(fst(P))), snd(fst(P)), fst(snd(P))))) / 2.0e-6)) =< 1.0e-8 and f64.abs(v3.dot(quat.rotate(fst(fst(P)), fst(snd(P))), constraint.v3_make_e(K)) - (((constraint.angular_phi(fst(fst(P)), quat.mul(quat.make(math.cos(1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(1.0e-6 / 2.0))), snd(fst(P))), fst(snd(P)))) - (constraint.angular_phi(fst(fst(P)), quat.mul(quat.make(math.cos(-1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(-1.0e-6 / 2.0))), snd(fst(P))), fst(snd(P))))) / 2.0e-6)) =< 1.0e-8
            and (constraint.cone_swing(quat.mul(quat.conj(fst(fst(P))), snd(fst(P))), quat.identity(), fst(snd(P)), fst(collider.tangent_basis(fst(snd(P)))), snd(collider.tangent_basis(fst(snd(P)))), 0.3, 0.4) == None() or (array.all([0, 1, 2], J => f64.abs(v3.dot(v3.neg(quat.rotate(fst(fst(P)), constraint.v3_make_e(J))), constraint.v3_make_e(K)) - (((constraint.component(option.value(constraint.cone_swing(quat.mul(quat.conj(fst(fst(P))), quat.mul(quat.make(math.cos(1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(1.0e-6 / 2.0))), snd(fst(P)))), quat.identity(), fst(snd(P)), fst(collider.tangent_basis(fst(snd(P)))), snd(collider.tangent_basis(fst(snd(P)))), 0.3, 0.4)), J)) - (constraint.component(option.value(constraint.cone_swing(quat.mul(quat.conj(fst(fst(P))), quat.mul(quat.make(math.cos(-1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(-1.0e-6 / 2.0))), snd(fst(P)))), quat.identity(), fst(snd(P)), fst(collider.tangent_basis(fst(snd(P)))), snd(collider.tangent_basis(fst(snd(P)))), 0.3, 0.4)), J))) / 2.0e-6)) =< 1.0e-8) and array.all([0, 1, 2], J => f64.abs(v3.dot(quat.rotate(fst(fst(P)), constraint.v3_make_e(J)), constraint.v3_make_e(K)) - (((constraint.component(option.value(constraint.cone_swing(quat.mul(quat.conj(quat.mul(quat.make(math.cos(1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(1.0e-6 / 2.0))), fst(fst(P)))), snd(fst(P))), quat.identity(), fst(snd(P)), fst(collider.tangent_basis(fst(snd(P)))), snd(collider.tangent_basis(fst(snd(P)))), 0.3, 0.4)), J)) - (constraint.component(option.value(constraint.cone_swing(quat.mul(quat.conj(quat.mul(quat.make(math.cos(-1.0e-6 / 2.0), v3.scale(constraint.v3_make_e(K), math.sin(-1.0e-6 / 2.0))), fst(fst(P)))), snd(fst(P))), quat.identity(), fst(snd(P)), fst(collider.tangent_basis(fst(snd(P)))), snd(collider.tangent_basis(fst(snd(P)))), 0.3, 0.4)), J))) / 2.0e-6)) =< 1.0e-8)))))).
evidence := sampled(gen.OrientationAxes, 10000).
```

#### AC-PHY-072.2 — A worked angular limit

- **Criterion:** A static body `a` (`inv_inertia_body = 0`) and a body `b` with `inv_inertia_body = (1, 1, 1)` and the identity orientation turned about the world axis `(0, 0, 1)` by `0.8` rad, an `AngularLimit` of `b` with no reference,
  `axis = (0, 0, 1)`, `min = -0.5`, `max = 0.5`, `alpha = 0`. The first projection has `C = 0.8 − 0.5 = 0.3`, `g_b = (0, 0, 1)`, weight `1`, `Δλ = −0.3`, `Δθ = (0, 0, −0.3)`. The quaternion update of `constraints.md` section 2 gives
  `q = (cos 0.4 + 0.15 sin 0.4, 0, 0, sin 0.4 − 0.15 cos 0.4)` before normalisation, an angle of `2 · atan(0.251259 / 0.979474) = 0.5022` rad (the update turns by `0.3` to within `θ³ / 12 ≈ 2.2e-3`), so the angle about the axis is
  `0.5022` within `2e-4` rad after one projection, and `0.5` within `1e-8` rad after two.
- **Verification:** numerical — run and compare.
- **Class:** approximate (absolute tolerance `2e-4` rad after one projection, `1e-8` rad after two)

```formal
statement := holds(f64.abs(constraint.angular_c(constraint.angular_phi(quat.identity(), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.make(0.0,0.0,1.0)), -0.5, 0.5) - 0.3) =< 1.0e-12
        and f64.abs(xpbd.delta_lambda(constraint.angular_c(constraint.angular_phi(quat.identity(), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, 0.0, 1.0) - (-0.3)) =< 1.0e-12
        and solver.length(v3.sub(v3.scale(v3.make(0.0,0.0,1.0), xpbd.delta_lambda(constraint.angular_c(constraint.angular_phi(quat.identity(), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, 0.0, 1.0)), v3.make(0.0,0.0,-0.3))) =< 1.0e-12
        and f64.abs(quat.z(quat.add(quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), quat.scale(quat.mul(quat.pure(v3.make(0.0,0.0,-0.3)), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4)))), 0.5))) - (math.sin(0.4) - 0.15 * math.cos(0.4))) =< 1.0e-12
        and f64.abs(quat.w(quat.add(quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), quat.scale(quat.mul(quat.pure(v3.make(0.0,0.0,-0.3)), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4)))), 0.5))) - (math.cos(0.4) + 0.15 * math.sin(0.4))) =< 1.0e-12
        and f64.abs(constraint.angular_phi(quat.identity(), constraint.rotate_by(quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.scale(v3.make(0.0,0.0,1.0), xpbd.delta_lambda(constraint.angular_c(constraint.angular_phi(quat.identity(), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, 0.0, 1.0))), v3.make(0.0,0.0,1.0)) - 0.5022) =< 2.0e-4
        and f64.abs(constraint.angular_phi(quat.identity(), constraint.rotate_by(constraint.rotate_by(quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.scale(v3.make(0.0,0.0,1.0), xpbd.delta_lambda(constraint.angular_c(constraint.angular_phi(quat.identity(), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, 0.0, 1.0))), v3.scale(v3.make(0.0,0.0,1.0), xpbd.delta_lambda(constraint.angular_c(constraint.angular_phi(quat.identity(), constraint.rotate_by(quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.scale(v3.make(0.0,0.0,1.0), xpbd.delta_lambda(constraint.angular_c(constraint.angular_phi(quat.identity(), quat.make(math.cos(0.4), v3.make(0.0,0.0,math.sin(0.4))), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, 0.0, 1.0))), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, 0.0, 1.0))), v3.make(0.0,0.0,1.0)) - 0.5) =< 1.0e-8).
evidence := concrete.
```

#### AC-PHY-072.3 — A satisfied limit projects nothing

- **Criterion:** For 1000 random states with `φ` inside `[min, max]` (hinge limit, angular limit, cone-twist twist), the projection leaves the orientations bit for bit and sets the multiplier of the component to `0`.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, pair(sim_state, array(f64)), holds(array.len(rigids(fst(P))) >= 2 and array.len(snd(P)) >= 6 and -0.5 =< constraint.hinge_angle(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity(), v3.make(0.0,0.0,1.0)) and constraint.hinge_angle(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity(), v3.make(0.0,0.0,1.0)) =< 0.5) => holds(rigids(fst(constraint.rot_inequality(fst(P), solver.h_of(fst(P)), constraint.angular_c(constraint.hinge_angle(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity(), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), quat.rotate(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero)), v3.make(0.0,0.0,1.0)), snd(P), 5))) == rigids(fst(P)) and array.at(snd(constraint.rot_inequality(fst(P), solver.h_of(fst(P)), constraint.angular_c(constraint.hinge_angle(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity(), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), quat.rotate(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero)), v3.make(0.0,0.0,1.0)), snd(P), 5)), 5) == 0.0))
    & all(P, pair(sim_state, array(f64)), holds(array.len(rigids(fst(P))) >= 2 and array.len(snd(P)) >= 6 and -0.5 =< constraint.angular_phi(quat.identity(), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero)), v3.make(0.0,0.0,1.0)) and constraint.angular_phi(quat.identity(), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero)), v3.make(0.0,0.0,1.0)) =< 0.5) => holds(rigids(fst(constraint.rot_inequality1(fst(P), solver.h_of(fst(P)), constraint.angular_c(constraint.angular_phi(quat.identity(), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero)), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, Endpoint(Rigid(1), v3.zero), v3.make(0.0,0.0,1.0), snd(P), 0))) == rigids(fst(P)) and array.at(snd(constraint.rot_inequality1(fst(P), solver.h_of(fst(P)), constraint.angular_c(constraint.angular_phi(quat.identity(), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero)), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, Endpoint(Rigid(1), v3.zero), v3.make(0.0,0.0,1.0), snd(P), 0)), 0) == 0.0))
    & all(P, pair(sim_state, array(f64)), holds(array.len(rigids(fst(P))) >= 2 and array.len(snd(P)) >= 6 and -0.5 =< constraint.cone_twist_angle(constraint.cone_tau(constraint.cone_d(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity()), v3.make(0.0,0.0,1.0)), v3.make(0.0,0.0,1.0)) and constraint.cone_twist_angle(constraint.cone_tau(constraint.cone_d(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity()), v3.make(0.0,0.0,1.0)), v3.make(0.0,0.0,1.0)) =< 0.5) => holds(rigids(fst(constraint.rot_inequality(fst(P), solver.h_of(fst(P)), constraint.angular_c(constraint.cone_twist_angle(constraint.cone_tau(constraint.cone_d(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity()), v3.make(0.0,0.0,1.0)), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), quat.rotate(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero)), v3.make(0.0,0.0,1.0)), snd(P), 3))) == rigids(fst(P)) and array.at(snd(constraint.rot_inequality(fst(P), solver.h_of(fst(P)), constraint.angular_c(constraint.cone_twist_angle(constraint.cone_tau(constraint.cone_d(quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero))), quat.identity()), v3.make(0.0,0.0,1.0)), v3.make(0.0,0.0,1.0)), -0.5, 0.5), 0.0, Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), quat.rotate(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero)), v3.make(0.0,0.0,1.0)), snd(P), 3)), 3) == 0.0)).
evidence := [sampled(gen.LimitState, 1000), sampled(gen.LimitState, 1000), sampled(gen.LimitState, 1000)].
```

#### AC-PHY-072.4 — A hinge alignment error is removed

- **Criterion:** For 1000 random hinges with `alpha = 0` whose axes `u_a`, `u_b` differ by an angle up to `0.3` rad, two projections of the alignment (`j = 1`, `2`) with `solver_iterations = 8` iterations reduce
  `|u_a × u_b|` to below `1e-6`, and the coincidence and the limit are unchanged within `1e-12` when no limit is set.
- **Verification:** numerical — run and compare.
- **Class:** approximate (absolute tolerance `1e-6`)

```formal
statement := all(S, sim_state,
        holds(case(kind(array.at(constraints(S), 0)),
            [ Hinge(A, B, AxA, AxB, Lim, Al, Rest) =>
                (\+ (case(Lim, [ None() => true, Some(_) => false ]) and Al == 0.0 and solver.length(v3.sub(constraint.endpoint_point(S, A), constraint.endpoint_point(S, B))) =< 1.0e-12
                    and f64.acos(v3.dot(quat.rotate(constraint.endpoint_q(S, A), AxA), quat.rotate(constraint.endpoint_q(S, B), AxB))) =< 0.3))
                or (solver.length(v3.cross(quat.rotate(constraint.endpoint_q(fst(array.fold(solver.project_one(solver.h_of(S)), pair(S, array.map(I => solver.zero_lams(array.at(constraints(S), I)), array.range(0, array.len(constraints(S))))), array.map(I => 0, array.range(0, 8)))), A), AxA), quat.rotate(constraint.endpoint_q(fst(array.fold(solver.project_one(solver.h_of(S)), pair(S, array.map(I => solver.zero_lams(array.at(constraints(S), I)), array.range(0, array.len(constraints(S))))), array.map(I => 0, array.range(0, 8)))), B), AxB))) < 1.0e-6
                    and solver.length(v3.sub(constraint.endpoint_point(fst(array.fold(solver.project_one(solver.h_of(S)), pair(S, array.map(I => solver.zero_lams(array.at(constraints(S), I)), array.range(0, array.len(constraints(S))))), array.map(I => 0, array.range(0, 8)))), A), constraint.endpoint_point(fst(array.fold(solver.project_one(solver.h_of(S)), pair(S, array.map(I => solver.zero_lams(array.at(constraints(S), I)), array.range(0, array.len(constraints(S))))), array.map(I => 0, array.range(0, 8)))), B))) =< 1.0e-12
                    and array.at(array.at(snd(array.fold(solver.project_one(solver.h_of(S)), pair(S, array.map(I => solver.zero_lams(array.at(constraints(S), I)), array.range(0, array.len(constraints(S))))), array.map(I => 0, array.range(0, 8)))), 0), 5) == 0.0),
              _ => true ]))).
evidence := sampled(gen.HingeScene, 1000).
```

### REQ-PHY-073 — The closest points of two segments satisfy the optimality conditions

- **Statement:** `narrow.capsule_pair` computes the closest points of the segments by the algorithm of Ericson 2005 section 5.1.9 with the order and the parallel rule of `colliders.md` section 10.5 (ADR-1167 decision 3).
- **Priority:** must

#### AC-PHY-073.1 — Worked examples

- **Criterion:** (1) Segments `(0,0,0)–(2,0,0)` and `(1,1,0)–(1,3,0)` with radii `0.25` and `0.25` give `s = 0.5`, `t = 0`, `p = (1,0,0)`, `q = (1,1,0)`, separation `0.5` and normal `(0,−1,0)`, bit for bit
  (all values are dyadic). (2) The skew segments `(−1,0,0)–(1,0,0)` and `(0,−1,1)–(0,1,1)` with radii `0` give `s = t = 0.5`, separation `1` and normal `(0,0,−1)`. (3) The parallel segments `(0,0,0)–(1,0,0)` and `(0,1,0)–(2,1,0)` give
  `s = 0`, `t = 0`, `p = (0,0,0)`, `q = (0,1,0)`, separation `1` (the rule "endpoint `a` of the first segment"). (4) The crossing segments `(0,0,0)–(2,0,0)` and `(1,0,−1)–(1,0,1)` with radii `0.25` and `0.25` give `p = q = (1,0,0)`, separation `−0.5` and the normal `(0,1,0)`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(1.0,1.0,0.0), v3.make(1.0,3.0,0.0)) == pair(0.5, 0.0) and v3.add(v3.make(0.0,0.0,0.0), v3.scale(v3.sub(v3.make(2.0,0.0,0.0), v3.make(0.0,0.0,0.0)), fst(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(1.0,1.0,0.0), v3.make(1.0,3.0,0.0))))) == v3.make(1.0,0.0,0.0) and v3.add(v3.make(1.0,1.0,0.0), v3.scale(v3.sub(v3.make(1.0,3.0,0.0), v3.make(1.0,1.0,0.0)), snd(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(1.0,1.0,0.0), v3.make(1.0,3.0,0.0))))) == v3.make(1.0,1.0,0.0) and fst(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), 0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(1.0,1.0,0.0), v3.make(1.0,3.0,0.0), 0.25))) == 0.5 and snd(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), 0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(1.0,1.0,0.0), v3.make(1.0,3.0,0.0), 0.25))) == v3.make(0.0,-1.0,0.0)
        and narrow.seg_params(v3.make(-1.0,0.0,0.0), v3.make(1.0,0.0,0.0), v3.make(0.0,-1.0,1.0), v3.make(0.0,1.0,1.0)) == pair(0.5, 0.5) and v3.add(v3.make(-1.0,0.0,0.0), v3.scale(v3.sub(v3.make(1.0,0.0,0.0), v3.make(-1.0,0.0,0.0)), fst(narrow.seg_params(v3.make(-1.0,0.0,0.0), v3.make(1.0,0.0,0.0), v3.make(0.0,-1.0,1.0), v3.make(0.0,1.0,1.0))))) == v3.make(0.0,0.0,0.0) and v3.add(v3.make(0.0,-1.0,1.0), v3.scale(v3.sub(v3.make(0.0,1.0,1.0), v3.make(0.0,-1.0,1.0)), snd(narrow.seg_params(v3.make(-1.0,0.0,0.0), v3.make(1.0,0.0,0.0), v3.make(0.0,-1.0,1.0), v3.make(0.0,1.0,1.0))))) == v3.make(0.0,0.0,1.0) and fst(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(-1.0,0.0,0.0), v3.make(1.0,0.0,0.0), 0.0), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,-1.0,1.0), v3.make(0.0,1.0,1.0), 0.0))) == 1.0 and snd(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(-1.0,0.0,0.0), v3.make(1.0,0.0,0.0), 0.0), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,-1.0,1.0), v3.make(0.0,1.0,1.0), 0.0))) == v3.make(0.0,0.0,-1.0)
        and narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(1.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(2.0,1.0,0.0)) == pair(0.0, 0.0) and v3.add(v3.make(0.0,0.0,0.0), v3.scale(v3.sub(v3.make(1.0,0.0,0.0), v3.make(0.0,0.0,0.0)), fst(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(1.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(2.0,1.0,0.0))))) == v3.make(0.0,0.0,0.0) and v3.add(v3.make(0.0,1.0,0.0), v3.scale(v3.sub(v3.make(2.0,1.0,0.0), v3.make(0.0,1.0,0.0)), snd(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(1.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(2.0,1.0,0.0))))) == v3.make(0.0,1.0,0.0) and fst(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,0.0,0.0), v3.make(1.0,0.0,0.0), 0.0), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,1.0,0.0), v3.make(2.0,1.0,0.0), 0.0))) == 1.0
        and narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(1.0,0.0,-1.0), v3.make(1.0,0.0,1.0)) == pair(0.5, 0.5) and v3.add(v3.make(0.0,0.0,0.0), v3.scale(v3.sub(v3.make(2.0,0.0,0.0), v3.make(0.0,0.0,0.0)), fst(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(1.0,0.0,-1.0), v3.make(1.0,0.0,1.0))))) == v3.make(1.0,0.0,0.0) and v3.add(v3.make(1.0,0.0,-1.0), v3.scale(v3.sub(v3.make(1.0,0.0,1.0), v3.make(1.0,0.0,-1.0)), snd(narrow.seg_params(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(1.0,0.0,-1.0), v3.make(1.0,0.0,1.0))))) == v3.make(1.0,0.0,0.0) and fst(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), 0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(1.0,0.0,-1.0), v3.make(1.0,0.0,1.0), 0.25))) == -0.5 and snd(narrow.capsule_pair(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), 0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Capsule(v3.make(1.0,0.0,-1.0), v3.make(1.0,0.0,1.0), 0.25))) == v3.make(0.0,1.0,0.0)).
evidence := concrete.
```

#### AC-PHY-073.2 — The closest points satisfy the segment optimality conditions

- **Criterion:** For 10,000 random non-degenerate segment pairs, with `p`, `q` the closest points and `s`, `t` their parameters: `0 ≤ s ≤ 1`, `0 ≤ t ≤ 1`; `(p − q) · d1` is `0` within `1e-9 · |d1| |p − q|` when `0 < s < 1`, `≤ 0` when `s = 0` and `≥ 0` when `s = 1`, up to the same tolerance; and
  likewise `(q − p) · d2` for `t`; and `|p − q|` is no larger than the distance of any of 100 random parameter pairs `(s', t')` plus `1e-12`.
- **Verification:** property.
- **Class:** approximate (tolerances above)

```formal
statement := all(P, pair(pair(pair(v3, v3), pair(v3, v3)), array(pair(f64, f64))),
        holds(solver.length(v3.sub(snd(fst(fst(P))), fst(fst(fst(P))))) > 0.0 and solver.length(v3.sub(snd(snd(fst(P))), fst(snd(fst(P))))) > 0.0 and array.len(snd(P)) == 100
            and array.all(snd(P), X => 0.0 =< fst(X) and fst(X) =< 1.0 and 0.0 =< snd(X) and snd(X) =< 1.0))
        => holds(0.0 =< fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) and fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) =< 1.0 and 0.0 =< snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) and snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) =< 1.0
            and ((\+ (0.0 < fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) and fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) < 1.0)) or f64.abs(v3.dot(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))))) =< 1.0e-9 * solver.length(v3.sub(snd(fst(fst(P))), fst(fst(fst(P))))) * solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))))))
            and (fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) \== 0.0 or v3.dot(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), v3.sub(snd(fst(fst(P))), fst(fst(fst(P))))) =< 1.0e-9 * solver.length(v3.sub(snd(fst(fst(P))), fst(fst(fst(P))))) * solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))))))
            and (fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) \== 1.0 or v3.dot(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), v3.sub(snd(fst(fst(P))), fst(fst(fst(P))))) >= 0.0 - (1.0e-9 * solver.length(v3.sub(snd(fst(fst(P))), fst(fst(fst(P))))) * solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))))))
            and ((\+ (0.0 < snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) and snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) < 1.0)) or f64.abs(v3.dot(v3.sub(v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))))) =< 1.0e-9 * solver.length(v3.sub(snd(snd(fst(P))), fst(snd(fst(P))))) * solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))))))
            and (snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) \== 0.0 or v3.dot(v3.sub(v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), v3.sub(snd(snd(fst(P))), fst(snd(fst(P))))) =< 1.0e-9 * solver.length(v3.sub(snd(snd(fst(P))), fst(snd(fst(P))))) * solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))))))
            and (snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) \== 1.0 or v3.dot(v3.sub(v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), v3.sub(snd(snd(fst(P))), fst(snd(fst(P))))) >= 0.0 - (1.0e-9 * solver.length(v3.sub(snd(snd(fst(P))), fst(snd(fst(P))))) * solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))))))
            and array.all(snd(P), X => solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(narrow.seg_params(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))))))) =< solver.length(v3.sub(v3.add(fst(fst(fst(P))), v3.scale(v3.sub(snd(fst(fst(P))), fst(fst(fst(P)))), fst(X))), v3.add(fst(snd(fst(P))), v3.scale(v3.sub(snd(snd(fst(P))), fst(snd(fst(P)))), snd(X))))) + 1.0e-12))).
evidence := sampled(gen.SegmentPairWithParams, 10000).
```

### REQ-PHY-074 — GJK reports separation exactly when the support distance is positive

- **Statement:** For two convex colliders, `narrow.gjk_epa` returns a positive separation exactly when the Minkowski difference does not contain the origin, with the distance of the nearest feature, within the stated tolerances (`colliders.md` section 10.5, ADR-1167 decision 3).
- **Priority:** must

#### AC-PHY-074.1 — Worked examples

- **Criterion:** Two boxes of half extents `(0.5, 0.5, 0.5)`, the first at the origin, the second at `(2, 0, 0)`, no rotation: separation `1` and normal `(−1, 0, 0)` within `1e-12`. The second at `(0.75, 0, 0)`: separation `−0.25` and normal `(−1, 0, 0)` within `1e-10`. A box and a sphere of radius `0.5`
  at `(1.5, 0, 0)`: separation `0.5` within `1e-12`. Two identical boxes at the same place: the second iteration finds the origin on the simplex (a zero search direction), exactly one degenerate projection is counted, the simplex is completed by the fixed directions, and the separation is `−1` within `1e-10` with a normal that has one component of absolute value `1` within `1e-10`.
- **Verification:** unit.
- **Class:** approximate (absolute tolerances above)

```formal
statement := holds(f64.abs(fst(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(2.0,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))) - 1.0) =< 1.0e-12 and solver.length(v3.sub(snd(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(2.0,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))), v3.make(-1.0,0.0,0.0))) =< 1.0e-12
        and f64.abs(fst(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(0.75,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))) - (-0.25)) =< 1.0e-10 and solver.length(v3.sub(snd(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(0.75,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))), v3.make(-1.0,0.0,0.0))) =< 1.0e-10
        and f64.abs(fst(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(1.5,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.5))) - 0.5) =< 1.0e-12
        and fst(narrow.gjk_counts(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))) == 1
        and f64.abs(fst(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))) - (-1.0)) =< 1.0e-10
        and array.any([0, 1, 2], K => f64.abs(f64.abs(constraint.component(snd(narrow.gjk_epa(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))), K)) - 1.0) =< 1.0e-10)).
evidence := concrete.
```

#### AC-PHY-074.2 — The verdict agrees with the sign of the support distance

- **Criterion:** For 10,000 random pairs of boxes, ellipsoids, cylinders and convex hulls with random poses, and 200 random unit directions `d` for each, let `g(d) = d · (support_A(−d) − support_B(d))` (the gap of the plane perpendicular to `d`): the separation is at least `max_d g(d) − 1e-9`, and is positive when `max_d g(d) > 1e-9`. When a point inside both shapes is known (a sampled
  point of the pair) the separation is `≤ 1e-9`. For the sphere–sphere subset run through GJK the separation equals `|c_a − c_b| − (r_a + r_b)` within `1e-9`.
- **Verification:** property.
- **Class:** approximate (tolerance `1e-9`)

```formal
statement := all(P, pair(pair(pair(transform, collider_shape), pair(transform, collider_shape)), array(v3)), holds(array.len(snd(P)) == 200 and array.all(snd(P), D => f64.abs(solver.length(D) - 1.0) =< 1.0e-12))
        => holds(fst(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) >= array.fold(solver.fmax, v3.dot(array.at(snd(P), 0), v3.sub(collider.support(fst(fst(fst(P))), snd(fst(fst(P))), v3.neg(array.at(snd(P), 0))), collider.support(fst(snd(fst(P))), snd(snd(fst(P))), array.at(snd(P), 0)))), array.map(D => v3.dot(D, v3.sub(collider.support(fst(fst(fst(P))), snd(fst(fst(P))), v3.neg(D)), collider.support(fst(snd(fst(P))), snd(snd(fst(P))), D))), snd(P))) - 1.0e-9 and (array.fold(solver.fmax, v3.dot(array.at(snd(P), 0), v3.sub(collider.support(fst(fst(fst(P))), snd(fst(fst(P))), v3.neg(array.at(snd(P), 0))), collider.support(fst(snd(fst(P))), snd(snd(fst(P))), array.at(snd(P), 0)))), array.map(D => v3.dot(D, v3.sub(collider.support(fst(fst(fst(P))), snd(fst(fst(P))), v3.neg(D)), collider.support(fst(snd(fst(P))), snd(snd(fst(P))), D))), snd(P))) =< 1.0e-9 or fst(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) > 0.0)))
    & all(Q, pair(pair(pair(transform, collider_shape), pair(transform, collider_shape)), v3), holds(fst(narrow.gjk_epa(fst(fst(fst(Q))), snd(fst(fst(Q))), fst(snd(fst(Q))), snd(snd(fst(Q))))) =< 1.0e-9))
    & all(Q, pair(pair(v3, f64), pair(v3, f64)),
        holds(f64.abs(fst(narrow.gjk_epa(Transform(fst(fst(Q)), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(snd(fst(Q))), Transform(fst(snd(Q)), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(snd(snd(Q)))))
            - (solver.length(v3.sub(fst(fst(Q)), fst(snd(Q)))) - (snd(fst(Q)) + snd(snd(Q))))) =< 1.0e-9)).
evidence := [sampled(gen.ConvexPairDirections, 10000), sampled(gen.ConvexPairWithInnerPoint, 10000), sampled(gen.SpherePair, 10000)].
```

### REQ-PHY-075 — EPA terminates within its cap and reports the penetration depth

- **Statement:** EPA stops after at most `EPA_MAX_ITER = 64` iterations, returning the nearest face of the polytope, with the depth at most the depth of any separating translation along a tested direction (`colliders.md` section 10.5).
- **Priority:** must

#### AC-PHY-075.1 — Termination and depth

- **Criterion:** For 10,000 random overlapping pairs the number of EPA iterations is at most 64, the reported depth `δ` is non-negative, the pair translated by `δ · n` has separation within `1e-6` of `0` or more (checked by GJK), and the depth is no larger than the depth along any of 100 random directions plus `1e-6`.
  Pairs that reach the cap count one `penetration_clipped`; none of the worked examples of AC-PHY-074.1 does.
- **Verification:** property.
- **Class:** approximate (tolerance `1e-6`)

```formal
statement := holds(limit.epa_max_iter == 64 and narrow.epa_hit_cap(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(2.0,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5))) == false and narrow.epa_hit_cap(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(0.75,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5))) == false and narrow.epa_hit_cap(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.make(1.5,0.0,0.0), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.5)) == false and narrow.epa_hit_cap(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5))) == false)
    & all(P, pair(pair(pair(transform, collider_shape), pair(transform, collider_shape)), array(v3)), holds(array.len(snd(P)) == 200 and array.all(snd(P), D => f64.abs(solver.length(D) - 1.0) =< 1.0e-12) and fst(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) < 0.0)
        => holds((0.0 - fst(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))) >= 0.0 and fst(narrow.gjk_epa(Transform(v3.add(translation(fst(fst(fst(P)))), v3.scale(snd(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))), (0.0 - fst(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))))), rotation(fst(fst(fst(P)))), scale(fst(fst(fst(P))))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) >= -1.0e-6
            and array.all(snd(P), D => (0.0 - fst(narrow.gjk_epa(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))))) =< (0.0 - (v3.dot(D, v3.sub(collider.support(fst(fst(fst(P))), snd(fst(fst(P))), v3.neg(D)), collider.support(fst(snd(fst(P))), snd(snd(fst(P))), D))))) + 1.0e-6)
            and narrow.epa_iterations(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P)))) =< limit.epa_max_iter
            and ((\+ narrow.epa_hit_cap(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) or snd(narrow.gjk_counts(fst(fst(fst(P))), snd(fst(fst(P))), fst(snd(fst(P))), snd(snd(fst(P))))) == 1))).
evidence := [concrete, sampled(gen.OverlappingPairDirections, 10000)].
```

### REQ-PHY-076 — A heightfield contact is found in the heightfield's frame, in a stated order

- **Statement:** The candidate test of a convex collider against a heightfield runs in the frame of the heightfield, the points being ordered by `t` (`colliders.md` section 10.6, ADR-1167 decision 4).
- **Priority:** must

#### AC-PHY-076.1 — A rotated heightfield gives the candidates of its own frame

- **Criterion:** A flat heightfield (`nx = nz = 4`, `cell_m = 1`, all heights `0`) and a sphere of radius `0.1` at the heightfield-local point `(1.5, 0.05, 1.5)` with `max_speed = 0` (so `collider.margin_of = 0.002`): the local box is `[1.398, 1.602]` in x and z, the only candidate cell is `(1, 1)` and the candidate triangles are `t = 8` and `t = 9`; the step gives two manifolds in the order `t = 8`, `t = 9`,
  each with separation `−0.05` and normal `(0, 1, 0)` in the frame of the heightfield, within `1e-9`. When the heightfield and the sphere are both carried by the same rigid transform (a rotation of `0.7` rad about Y, a rotation of `0.7` rad about X, a translation `(3, −2, 5)`) the candidate list is `[8, 9]` bit for bit and the manifolds have the same separations within `1e-9` and the carried normals.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-9` m on points, exact on the candidate list)

```formal
statement := holds(f64.abs(x(fst(collider.hf_local_box(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), option.value(collider.box(Transform(v3.make(1.5,0.05,1.5), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.1), 0.002))))) - 1.398) =< 1.0e-12 and f64.abs(x(snd(collider.hf_local_box(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), option.value(collider.box(Transform(v3.make(1.5,0.05,1.5), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.1), 0.002))))) - 1.602) =< 1.0e-12
            and f64.abs(z(fst(collider.hf_local_box(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), option.value(collider.box(Transform(v3.make(1.5,0.05,1.5), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.1), 0.002))))) - 1.398) =< 1.0e-12 and f64.abs(z(snd(collider.hf_local_box(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), option.value(collider.box(Transform(v3.make(1.5,0.05,1.5), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.1), 0.002))))) - 1.602) =< 1.0e-12
            and collider.hf_cells(4, 4, 1.0, collider.hf_local_box(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), option.value(collider.box(Transform(v3.make(1.5,0.05,1.5), quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.1), 0.002)))) == [pair(1, 1)]
            and collider.hf_cell_tris(4, pair(1, 1)) == [8, 9]
            and collider.hf_cells(4, 4, 1.0, collider.hf_local_box(Transform(v3.make(3.0, -2.0, 5.0), quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))), v3.make(1.0, 1.0, 1.0)), option.value(collider.box(Transform(collider.to_world(Transform(v3.make(3.0, -2.0, 5.0), quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))), v3.make(1.0, 1.0, 1.0)), v3.make(1.5, 0.05, 1.5)), quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))), v3.make(1.0, 1.0, 1.0)), Sphere(0.1), 0.002)))) == [pair(1, 1)])
    & all(Q, pair(sim_state, sim_state),
        holds(case(shape(array.at(colliders(fst(Q)), 0)), [ Sphere(R) => R == 0.1, _ => false ]) and case(shape(array.at(colliders(fst(Q)), 1)), [ Heightfield(Nx, Nz, Cell, Hs) => Nx == 4 and Nz == 4 and Cell == 1.0 and array.len(Hs) == 16 and array.fold(solver.fmax, 0.0, Hs) == 0.0 and array.fold(solver.fmin, 0.0, Hs) == 0.0, _ => false ]) and translation(collider.world(fst(Q), 0)) == v3.make(1.5,0.05,1.5) and rotation(collider.world(fst(Q), 0)) == quat.identity() and scale(collider.world(fst(Q), 0)) == v3.make(1.0, 1.0, 1.0) and translation(collider.world(fst(Q), 1)) == v3.zero and rotation(collider.world(fst(Q), 1)) == quat.identity() and scale(collider.world(fst(Q), 1)) == v3.make(1.0, 1.0, 1.0) and max_speed(config(fst(Q))) == 0.0 and case(shape(array.at(colliders(snd(Q)), 0)), [ Sphere(R) => R == 0.1, _ => false ]) and case(shape(array.at(colliders(snd(Q)), 1)), [ Heightfield(Nx, Nz, Cell, Hs) => Nx == 4 and Nz == 4 and Cell == 1.0 and array.len(Hs) == 16 and array.fold(solver.fmax, 0.0, Hs) == 0.0 and array.fold(solver.fmin, 0.0, Hs) == 0.0, _ => false ]) and translation(collider.world(snd(Q), 0)) == collider.to_world(Transform(v3.make(3.0, -2.0, 5.0), quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))), v3.make(1.0, 1.0, 1.0)), v3.make(1.5, 0.05, 1.5)) and rotation(collider.world(snd(Q), 0)) == quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))) and scale(collider.world(snd(Q), 0)) == v3.make(1.0, 1.0, 1.0) and translation(collider.world(snd(Q), 1)) == v3.make(3.0, -2.0, 5.0) and rotation(collider.world(snd(Q), 1)) == quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))) and scale(collider.world(snd(Q), 1)) == v3.make(1.0, 1.0, 1.0) and max_speed(config(snd(Q))) == 0.0)
        => holds(collider.hf_candidates(fst(Q), 0, 1, 4, 4, 1.0) == [8, 9]
            and collider.hf_candidates(snd(Q), 0, 1, 4, 4, 1.0) == [8, 9]
            and array.len(case(collider.heightfield_manifolds(fst(Q), 0, 1), [Ok(Ms) => Ms, Err(_) => []])) == 2
            and array.all(case(collider.heightfield_manifolds(fst(Q), 0, 1), [Ok(Ms) => Ms, Err(_) => []]), M => solver.length(v3.sub(normal(M), v3.make(0.0,1.0,0.0))) =< 1.0e-9
                and array.all(points(M), Pt => f64.abs(separation(Pt) - (-0.05)) =< 1.0e-9))
            and array.len(case(collider.heightfield_manifolds(snd(Q), 0, 1), [Ok(Ms) => Ms, Err(_) => []])) == 2
            and array.all(case(collider.heightfield_manifolds(snd(Q), 0, 1), [Ok(Ms) => Ms, Err(_) => []]), M => solver.length(v3.sub(normal(M), quat.rotate(quat.mul(quat.make(math.cos(0.35), v3.make(math.sin(0.35), 0.0, 0.0)), quat.make(math.cos(0.35), v3.make(0.0, math.sin(0.35), 0.0))), v3.make(0.0, 1.0, 0.0)))) =< 1.0e-9
                and array.all(points(M), Pt => f64.abs(separation(Pt) - (-0.05)) =< 1.0e-9)))).
evidence := [concrete, universal].
```

#### AC-PHY-076.2 — The order and the limit

- **Criterion:** For 1000 random convex colliders over a random heightfield the manifolds are in ascending `t`; a collider whose box meets more than `4096` triangles gives `err:sim.limit_exceeded`, and one with exactly `4096` does not.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, pair(sim_state, pair(int, int)),
        holds(case(shape(array.at(colliders(fst(P)), snd(snd(P)))),
            [ Heightfield(Nx, Nz, Cell, Hs) =>
                array.all(array.range(0, array.len(collider.hf_candidates(fst(P), fst(snd(P)), snd(snd(P)), Nx, Nz, Cell)) - 1), I => array.at(collider.hf_candidates(fst(P), fst(snd(P)), snd(snd(P)), Nx, Nz, Cell), I) < array.at(collider.hf_candidates(fst(P), fst(snd(P)), snd(snd(P)), Nx, Nz, Cell), I + 1))
                and (array.len(collider.hf_candidates(fst(P), fst(snd(P)), snd(snd(P)), Nx, Nz, Cell)) =< limit.max_heightfield_candidates or collider.heightfield_manifolds(fst(P), fst(snd(P)), snd(snd(P))) == Err("sim.limit_exceeded"))
                and (array.len(collider.hf_candidates(fst(P), fst(snd(P)), snd(snd(P)), Nx, Nz, Cell)) \== limit.max_heightfield_candidates or collider.heightfield_manifolds(fst(P), fst(snd(P)), snd(snd(P))) \== Err("sim.limit_exceeded")),
              _ => true ]))).
evidence := sampled(gen.ConvexHeightfieldCase, 1000).
```

### REQ-PHY-083 — The build rotation of a hinge or cone-twist is stored with the kind and is zero at build

- **Statement:** The resolved `Hinge` and `ConeTwist` carry `rest = Q0 = conj(R_a) ⊗ R_b` of the build orientations, computed once at build and hashed with the kind; the rotational constraint value is `0` at the build state (`constraints.md` section 1 and 3.3, `sim-state.md` section 4.2 step 6; ADR-1167 follow-up, Q12).
- **Priority:** must

#### AC-PHY-083.1 — Identity for aligned bodies and zero at build

- **Criterion:** Two rigid bodies built with the same orientation give `rest = (1, 0, 0, 0)` bit for bit; bodies built with `R_a = identity` and `R_b` a rotation of `0.6` rad about `y` give `rest = (cos 0.3, 0, sin 0.3, 0)` within `1e-15`. For a `Hinge` with `limit = Some((-0.5, 0.5))` built in either pose, `D = Q ⊗ conj(Q0)` of section 3.3 is the identity at the build state, the hinge angle `φ` is `0`, and `constraint.hinge_rot` projects nothing at the build state (no displacement, multiplier `0`). The same holds for a `ConeTwist`: the swing and twist components are `0` at the build state. A kind without `rest` (every other kind) reads the identity.
- **Verification:** unit.
- **Class:** approximate (tolerance `1e-15` on the quaternion), exact on the identity case

```formal
statement := holds(quat.mul(quat.conj(Quat(0.5, 0.5, 0.5, 0.5)), Quat(0.5, 0.5, 0.5, 0.5)) == quat.identity()
        and f64.abs(quat.x(quat.mul(quat.conj(quat.identity()), quat.make(math.cos(0.3), v3.make(0.0, math.sin(0.3), 0.0)))) - 0.0) =< 1.0e-15 and f64.abs(quat.y(quat.mul(quat.conj(quat.identity()), quat.make(math.cos(0.3), v3.make(0.0, math.sin(0.3), 0.0)))) - math.sin(0.3)) =< 1.0e-15 and f64.abs(quat.z(quat.mul(quat.conj(quat.identity()), quat.make(math.cos(0.3), v3.make(0.0, math.sin(0.3), 0.0)))) - 0.0) =< 1.0e-15 and f64.abs(quat.w(quat.mul(quat.conj(quat.identity()), quat.make(math.cos(0.3), v3.make(0.0, math.sin(0.3), 0.0)))) - math.cos(0.3)) =< 1.0e-15)
    & all(P, pair(quat, quat), holds(f64.abs(quat.dot(fst(P), fst(P)) - 1.0) =< 1.0e-12 and f64.abs(quat.dot(snd(P), snd(P)) - 1.0) =< 1.0e-12)
        => holds(f64.abs(quat.x(quat.mul(quat.mul(quat.conj(fst(P)), snd(P)), quat.conj(quat.mul(quat.conj(fst(P)), snd(P))))) - 0.0) =< 1.0e-15 and f64.abs(quat.y(quat.mul(quat.mul(quat.conj(fst(P)), snd(P)), quat.conj(quat.mul(quat.conj(fst(P)), snd(P))))) - 0.0) =< 1.0e-15 and f64.abs(quat.z(quat.mul(quat.mul(quat.conj(fst(P)), snd(P)), quat.conj(quat.mul(quat.conj(fst(P)), snd(P))))) - 0.0) =< 1.0e-15 and f64.abs(quat.w(quat.mul(quat.mul(quat.conj(fst(P)), snd(P)), quat.conj(quat.mul(quat.conj(fst(P)), snd(P))))) - 1.0) =< 1.0e-15
            and f64.abs(constraint.hinge_angle(quat.mul(quat.conj(fst(P)), snd(P)), quat.mul(quat.conj(fst(P)), snd(P)), v3.make(0.0, 1.0, 0.0))) =< 1.0e-15
            and case(constraint.cone_swing(quat.mul(quat.conj(fst(P)), snd(P)), quat.mul(quat.conj(fst(P)), snd(P)), v3.make(0.0, 1.0, 0.0), fst(collider.tangent_basis(v3.make(0.0, 1.0, 0.0))), snd(collider.tangent_basis(v3.make(0.0, 1.0, 0.0))), 0.3, 0.4), [ None() => true, Some(_) => false ])
            and f64.abs(constraint.cone_twist_angle(constraint.cone_tau(constraint.cone_d(quat.mul(quat.conj(fst(P)), snd(P)), quat.mul(quat.conj(fst(P)), snd(P))), v3.make(0.0, 1.0, 0.0)), v3.make(0.0, 1.0, 0.0))) =< 1.0e-15))
    & all(K, constraint_kind, holds(case(K, [ Hinge(_, _, _, _, _, _, _) => true, ConeTwist(_, _, _, _, _, _, _, _, _, _, _) => true,
            _ => constraint.rest_rotation(ConstraintState(K, None(), true, 0.0, 0.0, v3.zero)) == quat.identity() ])))
    & all(P, pair(sim_state, array(f64)),
        holds(array.len(rigids(fst(P))) >= 2 and array.len(snd(P)) >= 6 and array.len(constraints(fst(P))) >= 1
            and constraint.rest_rotation(array.at(constraints(fst(P)), 0)) == quat.mul(quat.conj(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero))), constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero)))
            and solver.length(v3.cross(quat.rotate(constraint.endpoint_q(fst(P), Endpoint(Rigid(0), v3.zero)), v3.make(0.0, 1.0, 0.0)), quat.rotate(constraint.endpoint_q(fst(P), Endpoint(Rigid(1), v3.zero)), v3.make(0.0, 1.0, 0.0)))) =< 1.0e-15)
        => holds(rigids(fst(constraint.hinge_rot(fst(P), solver.h_of(fst(P)), Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 1.0, 0.0), Some(pair(-0.5, 0.5)), 0.0, constraint.rest_rotation(array.at(constraints(fst(P)), 0)), snd(P)))) == rigids(fst(P)) and array.at(snd(constraint.hinge_rot(fst(P), solver.h_of(fst(P)), Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 1.0, 0.0), Some(pair(-0.5, 0.5)), 0.0, constraint.rest_rotation(array.at(constraints(fst(P)), 0)), snd(P))), 5) == 0.0)).
evidence := [concrete, universal, universal, universal].
```

#### AC-PHY-083.2 — The field is part of the hash and never changes in a step

- **Criterion:** Two states equal except for `rest` of one `Hinge` have different state hashes; after 100 steps `rest` of every constraint is bit-identical to its value at build.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(P, pair(sim_state, quat),
        holds(array.len(constraints(fst(P))) >= 1
            and case(kind(array.at(constraints(fst(P)), 0)), [ Hinge(A, B, Xa, Xb, L, Al, R) => R == snd(P) or enc.state_hash(fst(P)) \== enc.state_hash(sim_state.with_constraints(fst(P), array.set(constraints(fst(P)), 0, ConstraintState(Hinge(A, B, Xa, Xb, L, Al, snd(P)), break_force(array.at(constraints(fst(P)), 0)), alive(array.at(constraints(fst(P)), 0)), lambda(array.at(constraints(fst(P)), 0)), max_force(array.at(constraints(fst(P)), 0)), rest_difference(array.at(constraints(fst(P)), 0)))))), _ => true ])))
    & all(Q, sim_session, holds(array.map(constraint.rest_rotation, constraints(sim.state_after(Q, 100))) == array.map(constraint.rest_rotation, constraints(state(Q))))).
evidence := [universal, universal].
```

### REQ-PHY-084 — The thickness of a convex hull is its exact minimum width

- **Statement:** `collider.hull_thickness` is the smallest distance between two parallel planes enclosing the vertices, found over the face directions and edge-pair directions in the index order of `solver.md` section 9.1 (ADR-1167 follow-up, Q11).
- **Priority:** must

#### AC-PHY-084.1 — Worked examples

- **Criterion:** (1) The unit cube, vertices `(0|1, 0|1, 0|1)`: thickness `1` bit for bit. (2) The regular tetrahedron `(1,1,1)`, `(1,-1,-1)`, `(-1,1,-1)`, `(-1,-1,1)` (edge `2√2`): thickness `2` bit for bit, attained by the edge pair `(v_0 v_1)`, `(v_2 v_3)` with the direction `(1, 0, 0)` (its face width is `4/√3 = 2.3094010767585`, larger); scaled to edge `1` it is `1/√2 = 0.7071067811865476` within `1e-15` relative. A build that tested only faces would give `2.309`, so this example exercises the edge pairs. (3) The corner tetrahedron `(0,0,0)`, `(2,0,0)`, `(0,1,0)`, `(0,0,1)`: thickness `2/3 = 0.6666666666666666` within `1e-15` relative (the face `x + 2y + 2z = 2` has the height `2/3`; the faces `x = 0`, `y = 0`, `z = 0` have `2`, `1`, `1`; the three edge pairs give `0.7071`, `0.8944`, `0.8944`).
- **Verification:** unit.
- **Class:** exact for 1 and 2, approximate (relative `1e-15`) for the scaled tetrahedron and the corner tetrahedron

```formal
statement := holds(collider.hull_thickness([v3.make(0.0,0.0,0.0), v3.make(0.0,0.0,1.0), v3.make(0.0,1.0,0.0), v3.make(0.0,1.0,1.0), v3.make(1.0,0.0,0.0), v3.make(1.0,0.0,1.0), v3.make(1.0,1.0,0.0), v3.make(1.0,1.0,1.0)]) == 1.0
        and collider.hull_thickness([v3.make(1.0,1.0,1.0), v3.make(1.0,-1.0,-1.0), v3.make(-1.0,1.0,-1.0), v3.make(-1.0,-1.0,1.0)]) == 2.0
        and collider.hw_width([v3.make(1.0,1.0,1.0), v3.make(1.0,-1.0,-1.0), v3.make(-1.0,1.0,-1.0), v3.make(-1.0,-1.0,1.0)], v3.make(1.0, 0.0, 0.0)) == 2.0
        and f64.abs(collider.hw_faces([v3.make(1.0,1.0,1.0), v3.make(1.0,-1.0,-1.0), v3.make(-1.0,1.0,-1.0), v3.make(-1.0,-1.0,1.0)], 1.0e300) - (4.0 / math.sqrt(3.0))) =< 1.0e-12 * (4.0 / math.sqrt(3.0))
        and f64.abs(collider.hull_thickness(array.map(V => v3.scale(V, 1.0 / (2.0 * math.sqrt(2.0))), [v3.make(1.0,1.0,1.0), v3.make(1.0,-1.0,-1.0), v3.make(-1.0,1.0,-1.0), v3.make(-1.0,-1.0,1.0)])) - 0.7071067811865476) =< 1.0e-15 * 0.7071067811865476
        and f64.abs(collider.hull_thickness([v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(0.0,0.0,1.0)]) - 0.6666666666666666) =< 1.0e-15 * 0.6666666666666666
        and f64.abs(collider.hw_width([v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(0.0,0.0,1.0)], v3.div(v3.make(1.0, 2.0, 2.0), 3.0)) - (2.0 / 3.0)) =< 1.0e-15 * (2.0 / 3.0)
        and f64.abs(collider.hw_faces([v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(0.0,0.0,1.0)], 1.0e300) - (2.0 / 3.0)) =< 1.0e-15 * (2.0 / 3.0)
        and f64.abs(collider.hw_edges([v3.make(0.0,0.0,0.0), v3.make(2.0,0.0,0.0), v3.make(0.0,1.0,0.0), v3.make(0.0,0.0,1.0)], 1.0e300) - 0.7071) =< 1.0e-4).
evidence := concrete.
```

#### AC-PHY-084.2 — Invariance and optimality

- **Criterion:** For 1000 random hulls of 4 to 32 vertices: the thickness is the same, within `1e-12` relative, after a random rigid transform of the vertices; the thickness is at most the width along each of 1000 random unit directions; and it is at least `0` and at most the face width of any hull face.
- **Verification:** property.
- **Class:** approximate (relative `1e-12`)

```formal
statement := all(P, pair(array(v3), pair(pair(quat, v3), array(v3))),
        holds(array.len(fst(P)) >= 4 and array.len(fst(P)) =< 32 and array.len(snd(snd(P))) == 1000
            and f64.abs(math.sqrt(quat.dot(fst(fst(snd(P))), fst(fst(snd(P))))) - 1.0) =< 1.0e-12
            and array.all(snd(snd(P)), D => f64.abs(solver.length(D) - 1.0) =< 1.0e-12))
        => holds(f64.abs(collider.hull_thickness(fst(P)) - collider.hull_thickness(array.map(V => v3.add(quat.rotate(fst(fst(snd(P))), V), snd(fst(snd(P)))), fst(P)))) =< 1.0e-12 * collider.hull_thickness(fst(P))
            and array.all(snd(snd(P)), D => collider.hull_thickness(fst(P)) =< collider.hw_width(fst(P), D))
            and 0.0 =< collider.hull_thickness(fst(P)) and collider.hull_thickness(fst(P)) =< collider.hw_faces(fst(P), 1.0e300))).
evidence := sampled(gen.Hull, 1000).
```

### REQ-PHY-085 — The encoder blocks produce the bytes of the worked examples

- **Statement:** The definitions of `encoding.md` section 6 (`enc.*`) encode `SimState`, `SimInput` and `RecordingBuilder` by the rules of section 1 and the rows `0x01`, `0x08` and `0x0D`, bit for bit (ADR-0621, WG-6754).
- **Priority:** must

#### AC-PHY-085.1 — Primitives and nested values

- **Criterion:** The table of `encoding.md` section 6.1 holds byte for byte: `enc.f64(-0.0) = enc.f64(0.0)` (eight zero bytes), `enc.f64(1.0) = 000000000000f03f`, `enc.f64(-9.81) = 1f85eb51b89e23c0`, `enc.i128(-1)` is sixteen `ff`, `enc.frame(1, 1, [])` is `01 0100 00000000`, the nested inputs and the 62-byte default `SimConfig`.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(enc.f64(-0.0) == enc.f64(0.0) and enc.f64(0.0) == enc.cat([ [0, 0, 0, 0, 0, 0, 0, 0] ])
        and enc.f64(1.0) == enc.cat([ [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xf0, 0x3f] ])
        and enc.f64(-9.81) == enc.cat([ [0x1f, 0x85, 0xeb, 0x51, 0xb8, 0x9e, 0x23, 0xc0] ])
        and enc.i128(-1) == enc.cat([ [0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff] ])
        and enc.frame(1, 1, []) == enc.cat([ [1, 1, 0, 0, 0, 0, 0] ])
        and enc.sim_input(ReleaseForces()) == enc.cat([ [7] ])
        and enc.sim_input(ApplyForce(Rigid(2), v3.make(1.0, 0.0, 0.0), 3)) == enc.cat([ [0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xf0, 0x3f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00] ])
        and enc.sim_config(SimConfig(120, 4, 1, 20.0, [Gravity(v3.make(0.0, -9.81, 0.0))], [], false)) == enc.cat([ [0x78, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x34, 0x40, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1f, 0x85, 0xeb, 0x51, 0xb8, 0x9e, 0x23, 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00] ])).
evidence := concrete.
```

#### AC-PHY-085.2 — A whole state

- **Criterion:** The state of the default configuration at step 0 with every Vec and map empty and zero diagnostics has a payload of 230 bytes: the 62 bytes of the configuration, `step` (8 bytes), the four counts of the particles, rigids, constraints and colliders (32 bytes), `tick_accounted` (16 bytes), the nine counts of `bodies`, `collider_ids`, `anchor_ids`, `anchor_targets`, `anchor_rest`, `driver_targets`, `trigger_overlaps`, `fields` and `applied` (72 bytes) and the five diagnostics counters (40 bytes); its frame is 237 bytes and begins `01 0100 e6000000`. (Sum: 62 + 8 + 32 + 16 + 72 + 40 = 230.)
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(array.len(enc.sim_state(SimState(SimConfig(120, 4, 1, 20.0, [Gravity(v3.make(0.0, -9.81, 0.0))], [], false), 0, [], [], [], [], 0, map.empty(), map.empty(), [], [], [], map.empty(), [], [], [], Diagnostics(0, 0, 0, 0, 0)))) == 230
        and array.len(enc.sim_config(SimConfig(120, 4, 1, 20.0, [Gravity(v3.make(0.0, -9.81, 0.0))], [], false))) == 62
        and array.len(enc.u64(0)) == 8
        and array.len(enc.cat(array.map(I => enc.count(0), array.range(0, 4)))) == 32
        and array.len(enc.i128(0)) == 16
        and array.len(enc.cat(array.map(I => enc.count(0), array.range(0, 9)))) == 72
        and array.len(enc.diagnostics(Diagnostics(0, 0, 0, 0, 0))) == 40
        and array.len(enc.sim_state_frame(SimState(SimConfig(120, 4, 1, 20.0, [Gravity(v3.make(0.0, -9.81, 0.0))], [], false), 0, [], [], [], [], 0, map.empty(), map.empty(), [], [], [], map.empty(), [], [], [], Diagnostics(0, 0, 0, 0, 0)))) == 237
        and array.take(enc.sim_state_frame(SimState(SimConfig(120, 4, 1, 20.0, [Gravity(v3.make(0.0, -9.81, 0.0))], [], false), 0, [], [], [], [], 0, map.empty(), map.empty(), [], [], [], map.empty(), [], [], [], Diagnostics(0, 0, 0, 0, 0))), 7) == [1, 1, 0, 0xe6, 0, 0, 0]).
evidence := concrete.
```

#### AC-PHY-085.3 — Canonical order and no extra byte

- **Criterion:** For 1000 random states, `enc.sim_state` is equal for two states that differ only in the insertion order of the entries of a map; changing any one field of any struct changes the bytes; the frame length field equals the payload length.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(P, pair(sim_state, sim_state), holds(fst(P) == snd(P)) => holds(enc.sim_state(fst(P)) == enc.sim_state(snd(P))))
    & all(P, pair(sim_state, sim_state), holds(fst(P) \== snd(P)) => holds(enc.sim_state(fst(P)) \== enc.sim_state(snd(P))))
    & all(S, sim_state, holds(array.len(enc.sim_state_frame(S)) == 7 + array.len(enc.sim_state(S))
        and array.at(enc.sim_state_frame(S), 3) + 256 * array.at(enc.sim_state_frame(S), 4) + 65536 * array.at(enc.sim_state_frame(S), 5) + 16777216 * array.at(enc.sim_state_frame(S), 6) == array.len(enc.sim_state(S)))).
evidence := [sampled(gen.SimStateInsertionOrders, 1000), sampled(gen.SimStateOneFieldApart, 1000), sampled(gen.SimState, 1000)].
```

#### AC-PHY-085.4 — Tuples, fixed arrays, hashes and a wide `tick_accounted`

- **Criterion:** A `Hinge` limit `Some((-0.5, 0.5))` encodes as `01 000000000000e0bf 000000000000e03f` (17 bytes: the option tag, then two `f64` with no frame and no count); a `Dihedral` array `p = [1, 2, 3, 4]` encodes as `01000000 02000000 03000000 04000000` (16 bytes, no count); a `ContentHash` encodes as exactly its 32 bytes; `tick_accounted = 2^63 + 5 = 9223372036854775813` encodes as `0500000000000080 0000000000000000` (16 bytes), and `-1` as sixteen `ff`. The bytes were worked out by hand and checked with an independent encoder (Python `struct`), not with the blocks.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(enc.opt_limit(Some(pair(-0.5, 0.5))) == enc.cat([ [0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xe0, 0xbf, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xe0, 0x3f] ])
        and enc.fixed_u32([1, 2, 3, 4]) == enc.cat([ [0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00] ])
        and enc.hash(ContentHash([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31])) == enc.cat([ [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31] ])
        and enc.i128(9223372036854775813) == enc.cat([ [0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00] ])
        and enc.i128(-1) == enc.cat([ [0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff] ])).
evidence := concrete.
```

### REQ-PHY-086 — The rows match the declarations, including the build rotation of a hinge

- **Statement:** The field list of each row of `encoding.md` equals its Rust declaration in name, order and type (AC-PHY-058.2); the resolved `Hinge` and `ConeTwist` encode `rest` after `alpha`, and `ConstraintState` has no `damping`, `ColliderState` no `target` (ADR-1167 follow-up, Q12; WG-6754).
- **Priority:** must

#### AC-PHY-086.1 — Hinge and cone-twist

- **Criterion:** A `Hinge` with `rest = (1, 0, 0, 0)` encodes as discriminant `03`, the two endpoints, `axis_a`, `axis_b`, `limit`, `alpha` and then the 32 bytes of `rest` (the quaternion is encoded in the order `x, y, z, w`, so the identity is twenty-four zero bytes then `000000000000f03f`); a `ConeTwist` ends the same way after `alpha`. Two states equal except for `rest` of one `Hinge` have different state hashes.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(array.at(enc.constraint_kind(Hinge(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), None(), 0.25, quat.identity())), 0) == 3 and array.all(array.range(0, 32), K => array.at(enc.constraint_kind(Hinge(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), None(), 0.25, quat.identity())), array.len(enc.constraint_kind(Hinge(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), None(), 0.25, quat.identity()))) - 32 + K) == array.at([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xf0, 0x3f], K)) and array.all(array.range(0, 8), K => array.at(enc.constraint_kind(Hinge(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), None(), 0.25, quat.identity())), array.len(enc.constraint_kind(Hinge(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), None(), 0.25, quat.identity()))) - 40 + K) == array.at(enc.f64(0.25), K)) and array.all(array.range(0, 32), K => array.at(enc.constraint_kind(ConeTwist(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(1.0, 0.0, 0.0), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), 0.3, 0.4, -0.5, 0.5, 0.25, quat.identity())), array.len(enc.constraint_kind(ConeTwist(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(1.0, 0.0, 0.0), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), 0.3, 0.4, -0.5, 0.5, 0.25, quat.identity()))) - 32 + K) == array.at([0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xf0, 0x3f], K)) and array.all(array.range(0, 8), K => array.at(enc.constraint_kind(ConeTwist(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(1.0, 0.0, 0.0), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), 0.3, 0.4, -0.5, 0.5, 0.25, quat.identity())), array.len(enc.constraint_kind(ConeTwist(Endpoint(Rigid(0), v3.zero), Endpoint(Rigid(1), v3.zero), v3.make(1.0, 0.0, 0.0), v3.make(0.0, 1.0, 0.0), v3.make(0.0, 0.0, 1.0), 0.3, 0.4, -0.5, 0.5, 0.25, quat.identity()))) - 40 + K) == array.at(enc.f64(0.25), K)))
    & all(P, pair(sim_state, quat),
        holds(array.len(constraints(fst(P))) >= 1
            and case(kind(array.at(constraints(fst(P)), 0)), [ Hinge(A, B, Xa, Xb, L, Al, R) => R == snd(P) or enc.state_hash(fst(P)) \== enc.state_hash(sim_state.with_constraints(fst(P), array.set(constraints(fst(P)), 0, ConstraintState(Hinge(A, B, Xa, Xb, L, Al, snd(P)), break_force(array.at(constraints(fst(P)), 0)), alive(array.at(constraints(fst(P)), 0)), lambda(array.at(constraints(fst(P)), 0)), max_force(array.at(constraints(fst(P)), 0)), rest_difference(array.at(constraints(fst(P)), 0)))))), _ => true ]))).
evidence := [concrete, universal].
```

### REQ-PHY-087 — A sphere centred in a box leaves through the face of the smallest half extent

- **Statement:** For a `Sphere` and a `Box` with coincident centres the separation is `−(r + h_k)` and the normal (from `B` toward `A`) is the positive world direction of the box axis `k` of the smallest half extent when the sphere is `A` and its negation when the box is `A`, the lower index on a tie (`colliders.md` section 10.5; ADR-1167 follow-up, Q-E4, owner-approved 2026-12-12).
- **Priority:** must

#### AC-PHY-087.1 — Worked examples and the tie

- **Criterion:** (1) Sphere `r = 0.25`, box half extents `(0.5, 2, 3)`, no rotation: separation `−0.75` and normal `(1, 0, 0)`, bit for bit. (2) Half extents `(2, 0.5, 0.5)`: `k = 1` (the tie of `y` and `z` goes to the lower index), separation `−0.75`, normal `(0, 1, 0)`. (3) Half extents `(1, 1, 1)`: `k = 0`, normal `(1, 0, 0)`. (4) Half extents `(2, 3, 0.5)` rotated by `π/2` about `y` (exact quaternion `(0, √½, 0, √½)`): `k = 2`, the normal is the rotated `z` axis, `(1, 0, 0)` within `1e-15`. In examples 1 to 4 the sphere is collider `A`. (5) Example 1 with the pair swapped (the box `A`, the sphere `B`): the same separation and the normal `(−1, 0, 0)`, bit for bit, so the sphere leaves along `+x` in both orders. In each case one `degenerate_projections` is counted and the result is finite. A sphere centred in a tall narrow box (`(0.1, 5, 0.1)`) leaves through the side, normal `(1, 0, 0)` and separation `−(r + 0.1)`; this consequence was accepted by the owner.
- **Verification:** unit.
- **Class:** exact for 1 to 3, approximate (`1e-15`) for 4

```formal
statement := holds(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0))))) == -0.75 and snd(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0))))) == v3.make(1.0,0.0,0.0) and fst(snd(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0))))) == 1 and f64.finite(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0))))))
        and fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 0.5, 0.5))))) == -0.75 and snd(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 0.5, 0.5))))) == v3.make(0.0,1.0,0.0) and fst(snd(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 0.5, 0.5))))) == 1 and f64.finite(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 0.5, 0.5))))))
        and fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(1.0, 1.0, 1.0))))) == -1.25 and snd(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(1.0, 1.0, 1.0))))) == v3.make(1.0,0.0,0.0) and fst(snd(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(1.0, 1.0, 1.0))))) == 1 and f64.finite(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(1.0, 1.0, 1.0))))))
        and fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, Quat(0.0, math.sqrt(0.5), 0.0, math.sqrt(0.5)), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 3.0, 0.5))))) == -0.75 and solver.length(v3.sub(snd(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, Quat(0.0, math.sqrt(0.5), 0.0, math.sqrt(0.5)), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 3.0, 0.5))))), v3.make(1.0,0.0,0.0))) =< 1.0e-15 and fst(snd(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, Quat(0.0, math.sqrt(0.5), 0.0, math.sqrt(0.5)), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 3.0, 0.5))))) == 1 and f64.finite(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, Quat(0.0, math.sqrt(0.5), 0.0, math.sqrt(0.5)), v3.make(1.0, 1.0, 1.0)), Box(v3.make(2.0, 3.0, 0.5))))))
        and fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25)))) == -0.75 and snd(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25)))) == v3.make(-1.0,0.0,0.0) and fst(snd(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25)))) == 1 and f64.finite(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 2.0, 3.0)), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25)))))
        and fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.1, 5.0, 0.1))))) == -0.35 and snd(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.1, 5.0, 0.1))))) == v3.make(1.0,0.0,0.0) and fst(snd(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.1, 5.0, 0.1))))) == 1 and f64.finite(fst(fst(narrow.gjk_full(Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Sphere(0.25), Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.1, 5.0, 0.1))))))).
evidence := concrete.
```

### REQ-PHY-088 — The step job is identified, keyed and recorded by the architecture encoders

- **Statement:** The input of a `Step` job is `Inline` of the frame `0x08` up to `JOB_INPUT_INLINE_MAX` and `ByHash` above it; its cache key is `memo_key(JobOutput(SimRun), input)`; its id is `derive_job_id` of `EffectId { actor, command, index }`; and a step with a recording appends its inputs, events, checkpoints and frames to the builder (`commands.md` `cmd:sim.step`; `incremental-computation.md` section 1.1; `effects-jobs.md` section 3.1; `recording-modes.md` sections 2.1 and 3.1; ADR-1163, ADR-1164; WG-6764).
- **Priority:** must

#### AC-PHY-088.1 — The canonical encoders and their worked examples

- **Criterion:** The blocks `canon.postcard`, `memo.key` and `job.id` produce the bytes of the tables of `incremental-computation.md` section 1.1 (the two `V-CACHE-KEY` rows and the varints) and of `effects-jobs.md` section 3.1 (two `derive_job_id` values), and the block of `commands.md` produces the 57-byte frame and the key of its worked example. The bytes were worked out by an independent Python encoder (`tools/eidovra-spec/worked_bytes.py`, a BLAKE3 construction checked against the published vectors), not by the blocks, and `translate.py selftest` recomputes them.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(canon.varint(0) == enc.cat([ [0] ]) and canon.varint(127) == enc.cat([ [0x7f] ]) and canon.varint(128) == enc.cat([ [0x80, 0x01] ]) and canon.varint(300) == enc.cat([ [0xac, 0x02] ]) and canon.varint(16384) == enc.cat([ [0x80, 0x80, 0x01] ])
        and memo.derived_kind(JobOutput(SimRun())) == enc.cat([ [0, 2] ])
        and enc.hash(memo.key(JobOutput(GeneratorEval()), Inline([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]))) == enc.cat([ [0x8d, 0xdd, 0xbc, 0x37, 0x59, 0x57, 0x56, 0x6b, 0x85, 0x41, 0x65, 0x06, 0x2a, 0xa2, 0x45, 0x5f, 0x8b, 0x26, 0x14, 0x24, 0x85, 0x36, 0xcd, 0x1a, 0x9f, 0x78, 0xf6, 0xe7, 0xaf, 0x14, 0x85, 0x59] ])
        and enc.hash(memo.key(JobOutput(Compile()), ByHash(ContentHash([171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171, 171])))) == enc.cat([ [0xd7, 0x13, 0x41, 0xa9, 0x2d, 0x5e, 0x4a, 0xcf, 0xf6, 0x9a, 0x35, 0xdc, 0x78, 0xc4, 0x3b, 0xfc, 0x29, 0x5a, 0xa9, 0x6a, 0xdf, 0xe3, 0x9b, 0x23, 0xba, 0x58, 0x76, 0x45, 0x20, 0x5f, 0x01, 0x4a] ])
        and job.canon_effect_id(EffectId(ActorId("user"), CommandId(1), 0)) == enc.cat([ [0x04, 0x75, 0x73, 0x65, 0x72, 0x01, 0x00] ])
        and (job.id_hi_payload(job.id_hash(EffectId(ActorId("user"), CommandId(1), 0))) \/ 9223372036854775808) == 13667384932859877232 and job.id_lo(job.id_hash(EffectId(ActorId("user"), CommandId(1), 0))) == 11334743338331271403
        and job.canon_effect_id(EffectId(ActorId("a.b-1"), CommandId(300), 2)) == enc.cat([ [0x05, 0x61, 0x2e, 0x62, 0x2d, 0x31, 0xac, 0x02, 0x02] ])
        and (job.id_hi_payload(job.id_hash(EffectId(ActorId("a.b-1"), CommandId(300), 2))) \/ 9223372036854775808) == 13033333032376683497 and job.id_lo(job.id_hash(EffectId(ActorId("a.b-1"), CommandId(300), 2))) == 17314401370939331720
        and enc.step_job_input(ContentHash([17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17]), 3, [ReleaseForces()], None()) == enc.cat([ [0x08, 0x01, 0x00, 0x32, 0x00, 0x00, 0x00, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x07, 0x00] ])
        and enc.hash(memo.key(JobOutput(SimRun()), job.input_of(enc.step_job_input(ContentHash([17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17, 17]), 3, [ReleaseForces()], None())))) == enc.cat([ [0xfe, 0xf5, 0x5b, 0x90, 0xda, 0x23, 0xbe, 0x24, 0x46, 0xd5, 0x5f, 0x39, 0x7d, 0x97, 0xb9, 0xaf, 0x9d, 0x9f, 0x48, 0x9f, 0x50, 0xd3, 0xbb, 0x4a, 0x0b, 0x34, 0x0e, 0x4f, 0xed, 0x27, 0x97, 0x7c] ])).
evidence := concrete.
```

#### AC-PHY-088.2 — The input rule

- **Criterion:** An input of exactly `JOB_INPUT_INLINE_MAX` (67108864) bytes is `Inline`; an input of one byte more is `ByHash` of the plain `blake3::hash` of those bytes, wrapped as a `ContentHash` (ADR-1170, question Q-A1).
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(limit.arch_job_input_inline_max == 67108864
        and job.inline_max == limit.arch_job_input_inline_max
        and job.input_of(job.zero_bytes(limit.arch_job_input_inline_max)) == Inline(job.zero_bytes(limit.arch_job_input_inline_max))
        and job.input_of(job.zero_bytes(limit.arch_job_input_inline_max + 1)) == ByHash(ContentHash(std.hash.blake3(job.zero_bytes(limit.arch_job_input_inline_max + 1))))).
evidence := concrete.
```

#### AC-PHY-088.3 — The recording append

- **Criterion:** A 250-step run from step 100 with a recording and frames, with two pending inputs, appends two `TimedInput` at step 100 in list order, one `TimedEvent` per event with the step the event carries, checkpoints at steps 120 and 240 (not at 100 and not at 350) each with the `state_hash` of the state after 20 and 140 steps, and 250 frames (frame `k` the state after `k` steps of the run) to the positions, the rigid poses and the cell displacements; `end_step` becomes 350. The state after `k` steps is the state a run of `k` steps from the same session state returns.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(P, pair(pair(sim_session, array(sim_event)), recording_builder), holds(step(state(fst(fst(P)))) == 100 and array.len(pending(fst(fst(P)))) == 2 and array.len(sim.run_offsets(fst(fst(P)), sim.state_after(fst(fst(P)), 250))) == 250 and case(frames(snd(P)), [ None() => false, Some(_) => true ]))
        => holds(inputs(sim.recording_extended(fst(fst(P)), sim.state_after(fst(fst(P)), 250), snd(fst(P)), snd(P))) == array.concat(inputs(snd(P)), [sim.timed_input_at(100, array.at(pending(fst(fst(P))), 0)), sim.timed_input_at(100, array.at(pending(fst(fst(P))), 1))])
            and events(sim.recording_extended(fst(fst(P)), sim.state_after(fst(fst(P)), 250), snd(fst(P)), snd(P))) == array.concat(events(snd(P)), array.map(sim.timed, snd(fst(P))))
            and array.all(snd(fst(P)), E => step(sim.timed(E)) == sim.event_step(E))
            and checkpoints(sim.recording_extended(fst(fst(P)), sim.state_after(fst(fst(P)), 250), snd(fst(P)), snd(P))) == array.concat(checkpoints(snd(P)), [sim.checkpoint_at(fst(fst(P)), 20), sim.checkpoint_at(fst(fst(P)), 140)])
            and end_step(sim.recording_extended(fst(fst(P)), sim.state_after(fst(fst(P)), 250), snd(fst(P)), snd(P))) == 350
            and array.len(positions(option.value(frames(sim.recording_extended(fst(fst(P)), sim.state_after(fst(fst(P)), 250), snd(fst(P)), snd(P)))))) == array.len(positions(option.value(frames(snd(P))))) + (250 * particle_count(option.value(frames(snd(P)))))
            and array.len(rigid_poses(option.value(frames(sim.recording_extended(fst(fst(P)), sim.state_after(fst(fst(P)), 250), snd(fst(P)), snd(P)))))) == array.len(rigid_poses(option.value(frames(snd(P))))) + (250 * rigid_count(option.value(frames(snd(P)))))))
    & all(Q, pair(app_state, pair(actor_id, int)),
        holds(case(sim.run_result(fst(Q), fst(snd(Q)), snd(snd(Q))),
            [ Ok(Rr) => fst(Rr) == sim.state_after(map.get(sim(session(fst(Q))), fst(snd(Q))), snd(snd(Q))), Err(_) => true ]))).
evidence := [universal, universal].
```

#### AC-PHY-088.4 — The first checkpoint of a recording

- **Criterion:** `sim.record_start` at step 240 writes the checkpoint `(240, state_hash(state))` into the new builder; at step 241 it writes none; `initial_hash = state_hash(initial)`, `end_step = 240` (resp. 241), `inputs` and `events` are empty, and with `frames = true` the builder holds frame 0 (the particle positions, the rigid poses and the cells `d` of the state at the start), with `frames = false` it holds none. ADR-1170, question Q-R1.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(P, pair(sim_session, bool),
        holds((step(state(fst(P))) \== 240 or (array.len(checkpoints(sim.started_builder(fst(P), snd(P)))) == 1 and step(array.at(checkpoints(sim.started_builder(fst(P), snd(P))), 0)) == 240
                and state_hash(array.at(checkpoints(sim.started_builder(fst(P), snd(P))), 0)) == enc.state_hash(state(fst(P))) and end_step(sim.started_builder(fst(P), snd(P))) == 240))
            and (step(state(fst(P))) \== 241 or (array.len(checkpoints(sim.started_builder(fst(P), snd(P)))) == 0 and end_step(sim.started_builder(fst(P), snd(P))) == 241))
            and initial_hash(sim.started_builder(fst(P), snd(P))) == enc.state_hash(state(fst(P)))
            and array.len(inputs(sim.started_builder(fst(P), snd(P)))) == 0 and array.len(events(sim.started_builder(fst(P), snd(P)))) == 0
            and (snd(P) \== true or frames(sim.started_builder(fst(P), snd(P))) == sim.start_frames(state(fst(P)), true))
            and (snd(P) \== false or case(frames(sim.started_builder(fst(P), snd(P))), [ None() => true, Some(_) => false ])))).
evidence := universal.
```

#### AC-PHY-088.5 — The recording size limit after a run

- **Criterion:** The counted size of a builder is `array.len` of the encoding of its `frames`, `inputs` and `events` (`enc.opt_position_frames`, `enc.vec_timed_input`, `enc.vec_timed_event`). Worked case: a builder with no frames and no inputs, whose events make the counted size `536870912 - 26 = 536870886` bytes (the two counts are 8 bytes each and the tag of the absent frames is 1 byte, so the events take 536870869 bytes), takes one `TriggerEntered(c, Rigid(b), step)` event in a one-step run: a timed `TriggerEntered` is 8 (step) + 1 (discriminant) + 4 (collider) + 5 (body reference) + 8 (step) = 26 bytes, so the extended size is `536870912`, equal to `MAX_RECORDING_BYTES`, and the step is accepted. The same run with a builder 1 byte larger gives `536870913` and `sim.step` returns `err:sim.limit_exceeded`, with the session, the pending queue and the recording unchanged. A run without a recording is never refused by this row. ADR-1170, question Q-R2.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(limit.max_recording_bytes == 536870912 and array.len(enc.timed_event(sim.timed(TriggerEntered(7, Rigid(3), 5)))) == 26 and 536870912 - 26 == 536870886)
    & all(P, pair(pair(sim_session, sim_state), recording_builder),
        holds(case(frames(snd(P)), [ None() => true, Some(_) => false ]) and array.len(inputs(snd(P))) == 0 and array.len(events(snd(P))) >= 0
            and sim.recording_bytes(Some(snd(P))) == 536870886)
        => holds(sim.recording_bytes(Some(sim.recording_extended(fst(fst(P)), snd(fst(P)), [TriggerEntered(7, Rigid(3), 5)], snd(P)))) == limit.max_recording_bytes))
    & all(P, pair(pair(sim_session, sim_state), recording_builder),
        holds(case(frames(snd(P)), [ None() => true, Some(_) => false ]) and array.len(inputs(snd(P))) == 0 and sim.recording_bytes(Some(snd(P))) == 536870887)
        => holds(sim.recording_bytes(Some(sim.recording_extended(fst(fst(P)), snd(fst(P)), [TriggerEntered(7, Rigid(3), 5)], snd(P)))) == limit.max_recording_bytes + 1)).
evidence := [concrete, universal, universal].
```

#### AC-PHY-088.6 — `sim.step` is not part of a transaction

- **Criterion:** `txn.apply` of a list that holds `sim.step` at index `i` returns `err:txn.command_not_allowed` with path `[Index(i)]`, with no state change and no effect (AC-ARCH-032.3); the same `sim.step` issued on its own is accepted and, when it starts a job, the job id is `derive_job_id` of `EffectId { actor, command, index: 0 }` with `command` the id of that command. ADR-1170, question Q-A2.
- **Verification:** unit.
- **Class:** exact

```formal
statement := holds(txn.is_sim_step(Sim(Step(SimStepArgs(1)))))
    & all(Cs, array(command), all(I, int, holds((\+ (0 =< I and I < array.len(Cs) and txn.is_sim_step(array.at(Cs, I)))) or txn.has_sim_step(Cs))))
    & all(A, actor_id, all(C, command_id, holds(sim.step_job_id(A, C) == job.derive_id(EffectId(A, C, 0)) and index(sim.step_effect(A, C)) == 0))).
evidence := [concrete, universal, universal].
```
