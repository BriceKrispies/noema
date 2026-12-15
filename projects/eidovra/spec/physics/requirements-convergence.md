# Requirements: articulated and anchored bodies, wind bounds, joint mapping and run identity

Owner: PHY. These requirements cover `bodies.md` §3 and §5 (articulated and anchored bodies, joint table), `forces-fields.md` §4
(wind bounds), `recording-modes.md` §2.5 (run key and recording identity). They close round-3 deficiencies DEF-PHY-R1-007,
DEF-PHY-R2-523, DEF-PHY-R2-611 and DEF-PHY-R2-130.

### REQ-PHY-061 — Articulated bodies compile to one rigid body per bone and one joint per non-root bone

- **Statement:** An `Articulated` body compiles to one rigid body per bone of its root's subtree, in preorder, and to the joints of
  `bodies.md` §5 for each non-root bone. Each joint is measured as `constraints.md` §3.3 states, and a bone without a naming collider is refused.
- **Priority:** must

#### AC-PHY-061.1 — Entity and constraint counts per bone

- **Criterion:** For 1000 random bone trees of up to 32 bones with random accepted `JointLimit` values, the build gives as many rigid bodies as the
  bones of the subtree, zero particles, and constraints equal to the sum over non-root bones of 1 for `Hinge` and `Fixed`, 2 for `Ball` (`Ball` and
  `ConeTwist`) and 1 for `Free` (`Ball`), 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(I, build_input, holds(array.len(nodes(I)) == 1 and array.len(bones(I)) =< 32
          and case(body(array.at(nodes(I), 0)), [Some(Bd) => case(kind(Bd), [Articulated(Root) => array.any(bones(I), Bn => bone(Bn) == Root and case(parent(Bn), [None() => true, Some(_) => false])), _ => false]), None() => false]))
    => holds(case(build_sim(I),
         [ Ok(St) => array.len(rigids(St)) == array.len(bones(I)) and array.len(particles(St)) == 0
                     and array.len(constraints(St)) == array.len(array.filter(bones(I), Bn => case(parent(Bn), [Some(_) => case(joint(Bn), [Ball(_, _, _, _) => false, _ => true]), None() => false]))) + 2 * array.len(array.filter(bones(I), Bn => case(parent(Bn), [Some(_) => case(joint(Bn), [Ball(_, _, _, _) => true, _ => false]), None() => false]))),
           Err(_) => false ]))).
evidence := sampled(gen.ArticulatedBuildInput, 1000).
```

#### AC-PHY-061.2 — Joint anchors coincide and axes align at build

- **Criterion:** For the trees of AC-PHY-061.1, at build every `Hinge` and `Ball` of a joint has anchor residual
  `|x_a + R_a · a.local − x_b − R_b · b.local|` at most `1e-9` m, and every `Hinge` has alignment residuals `|(u_a × u_b) · p_j|` at most `1e-9` for
  `j = 1, 2` (`constraints.md` §3.3 steps 1 and 2), 100% of cases.
- **Verification:** property.
- **Class:** approximate (absolute tolerances `1e-9` m and `1e-9`)

```formal
statement := all(I, build_input, holds(array.len(nodes(I)) == 1 and array.len(bones(I)) =< 32
          and case(body(array.at(nodes(I), 0)), [Some(Bd) => case(kind(Bd), [Articulated(Root) => array.any(bones(I), Bn => bone(Bn) == Root and case(parent(Bn), [None() => true, Some(_) => false])), _ => false]), None() => false]))
    => holds(case(build_sim(I),
         [ Ok(St) => array.all(constraints(St), C => case(kind(C),
              [ Ball(A, B) => v3.distance(constraint.endpoint_point(St, A), constraint.endpoint_point(St, B)) =< 1.0e-9,
                _ => true ])),
           Err(_) => false ])))
  & all(I, build_input, holds(array.len(nodes(I)) == 1 and array.len(bones(I)) =< 32
          and case(body(array.at(nodes(I), 0)), [Some(Bd) => case(kind(Bd), [Articulated(Root) => array.any(bones(I), Bn => bone(Bn) == Root and case(parent(Bn), [None() => true, Some(_) => false])), _ => false]), None() => false]))
    => holds(case(build_sim(I),
         [ Ok(St) => array.all(constraints(St), C => case(kind(C),
              [ Hinge(A, B, AxA, AxB, _, _, _) =>
                  ( Ua is quat.rotate(constraint.endpoint_q(St, A), AxA), Ub is quat.rotate(constraint.endpoint_q(St, B), AxB),
                    Pb is collider.tangent_basis(Ua),
                    v3.distance(constraint.endpoint_point(St, A), constraint.endpoint_point(St, B)) =< 1.0e-9
                    and f64.abs(v3.dot(v3.cross(Ua, Ub), fst(Pb))) =< 1.0e-9 and f64.abs(v3.dot(v3.cross(Ua, Ub), snd(Pb))) =< 1.0e-9 ),
                _ => true ])),
           Err(_) => false ]))).
evidence := [sampled(gen.ArticulatedBuildInput, 1000), sampled(gen.ArticulatedBuildInput, 1000)].
```

#### AC-PHY-061.3 — Joint limit is honoured in motion

- **Criterion:** A chain of three articulated bones whose distal joint is a `Hinge` with limits `[−0.5, 0.5]` rad, driven by an `ApplyImpulse` on the
  distal bone, keeps the measured hinge angle within `[−0.5 − 1e-6, 0.5 + 1e-6]` rad after every step for 240 steps, with `solver_iterations = 8`, and the
  anchor residual of every joint stays at most `1e-5` m after every step, 100% of 100 random impulses.
- **Verification:** numerical.
- **Class:** approximate (absolute tolerances `1e-6` rad and `1e-5` m)

```formal
statement := all(S, sim_session,
    holds(solver_iterations(config(state(S))) == 8 and array.len(rigids(state(S))) == 3
          and array.any(pending(S), I => case(I, [ApplyImpulse(Rigid(2), _, _) => true, _ => false])))
    => holds(array.all(array.range(1, 241), K => ( Sk is sim.state_after(S, K),
         array.all(constraints(Sk), C => case(kind(C),
           [ Hinge(A, B, AxA, AxB, Lim, _, Q0) =>
               v3.distance(constraint.endpoint_point(Sk, A), constraint.endpoint_point(Sk, B)) =< 1.0e-5
               and case(Lim, [ Some(Pr) =>
                   ( Pr == pair(-0.5, 0.5) ->
                       ( Phi is constraint.hinge_angle(quat.mul(quat.conj(constraint.endpoint_q(Sk, A)), constraint.endpoint_q(Sk, B)), Q0, AxA),
                         -0.5 - 1.0e-6 =< Phi and Phi =< 0.5 + 1.0e-6 ) ; true ),
                 None() => true ]),
             Ball(A, B) => v3.distance(constraint.endpoint_point(Sk, A), constraint.endpoint_point(Sk, B)) =< 1.0e-5,
             _ => true ])))))).
evidence := sampled(gen.HingeChainSession, 100).
```

#### AC-PHY-061.4 — Missing collider is refused

- **Criterion:** An `Articulated` body with one bone that no `Collider` names fails the build with `err:physics.articulated_missing_collider`, with `bone`
  equal to that bone, and returns no simulation, 100% of 200 generated trees.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(I, build_input,
    holds(array.len(nodes(I)) == 1 and array.len(bones(I)) =< 32
          and case(body(array.at(nodes(I), 0)), [ Some(Bd) => case(kind(Bd), [ Articulated(Root) => array.any(bones(I), Bn => bone(Bn) == Root and parent(Bn) == None()), _ => false ]), None() => false ])
          and array.len(array.filter(bones(I), Bn => (\+ array.any(colliders(array.at(nodes(I), 0)), Cl => owner(Cl) == Bone(bone(Bn)))))) == 1)
    => holds((R is build_sim(I),
              Un is array.at(array.filter(bones(I), Bn => (\+ array.any(colliders(array.at(nodes(I), 0)), Cl => owner(Cl) == Bone(bone(Bn))))), 0),
              R == Err("physics.articulated_missing_collider") and err.detail(R, "bone") == bone(Un)))).
evidence := sampled(gen.ArticulatedUnnamedBone, 200).
```

#### AC-PHY-061.5 — Root bone not in the asset is refused

- **Criterion:** An `Articulated` body whose root names a bone the asset does not contain fails with `err:physics.bone_not_found`, with `bone` equal to the
  named id, and no simulation is created, 100% of 200 generated assets.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(I, build_input,
    holds(array.len(nodes(I)) == 1
          and case(body(array.at(nodes(I), 0)), [Some(Bd) => case(kind(Bd), [Articulated(Root) => (\+ array.any(bones(I), Bn => bone(Bn) == Root)), _ => false]), None() => false]))
    => holds((R is build_sim(I),
              case(body(array.at(nodes(I), 0)), [Some(Bd) => case(kind(Bd), [Articulated(Root) => R == Err("physics.bone_not_found") and err.detail(R, "bone") == Root, _ => false]), None() => false])))).
evidence := sampled(gen.ArticulatedRootMissing, 200).
```

### REQ-PHY-062 — Anchored bodies are static and supply pins

- **Statement:** An `Anchored` body compiles to one `Static` rigid body with no particles and no constraint of its own. Its pins are world points
  `transform ∘ local` that `Anchor` constraints of other bodies read (`bodies.md` §3.3).
- **Priority:** must

#### AC-PHY-062.1 — Anchored body has the static shape

- **Criterion:** For 200 random `Anchored` bodies with up to 8 pins, the build gives exactly one rigid body with motion `Static`, `inv_mass = 0.0`, zero
  `inv_inertia_body` components, no particles, and no constraint owned by that body, 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(C, pair(sim_session, build_input),
    holds(array.len(nodes(snd(C))) == 1 and array.len(constraints(array.at(nodes(snd(C)), 0))) == 0
          and case(body(array.at(nodes(snd(C)), 0)), [Some(Bd) => case(kind(Bd), [Anchored(Pins) => array.len(Pins) =< 8, _ => false]), None() => false]) and build_sim(snd(C)) == Ok(state(fst(C))))
    => holds(array.len(rigids(state(fst(C)))) == 1 and body.motion(bodies(fst(C)), 0) == Static()
             and inv_mass(array.at(rigids(state(fst(C))), 0)) == 0.0
             and inv_inertia_body(array.at(rigids(state(fst(C))), 0)) == v3.zero
             and array.len(particles(state(fst(C)))) == 0 and array.len(constraints(state(fst(C)))) == 0)).
evidence := sampled(gen.AnchoredSession, 200).
```

#### AC-PHY-062.2 — Pin target starts at the pin's world point

- **Criterion:** For an `Anchor` with `ConstraintRef::Anchor { pin_index }` on a pin with local point `local` of an `Anchored` body at a random transform
  `T`, the built `anchor_targets[target_index]` equals `T ∘ local` within `1e-12` m, 100% of 500 cases.
- **Verification:** unit.
- **Class:** approximate (absolute tolerance `1e-12` m)
- **Formal:** ? AC-PHY-062.2 compares `anchor_targets[target_index]` with `T ∘ local`, but the specification gives no definition that maps an authored `ConstraintRef::Anchor { pin_index }` to the built `target_index` (only the prose of `constraints.md:90`: "its position in the authored order of `Anchor` constraints") and no `def` of the transform application `T ∘ local` for a `Transform`. Readings: (a) the authored `Anchor` constraints of the input in list order, the `k`-th one having `target_index` `k`; (b) read `target_index` from the built `Anchor(Body, TargetIndex, Alpha)` whose `body` is the constrained endpoint. Recommendation: (a), with `T ∘ local` as `v3.add(position, quat.rotate(orientation, local))` of the `Anchored` node's world transform. Reversible.

#### AC-PHY-062.3 — Pin index out of range is refused

- **Criterion:** A `ConstraintRef::Anchor { pin_index }` whose index is not a pin of the Anchored body fails the build with `err:physics.invalid_parameter`
  and `path` `pins[pin_index]`, 100% of 200 generated cases.
- **Verification:** unit.
- **Class:** exact
- **Formal:** ? AC-PHY-062.3 does not say at which entry point the pin index is refused. The authored `ConstraintRef::Anchor { pin_index }` is held by the arguments of `cmd:physics.constraint_add` (`constraints.md:105`) and resolved by `build_sim` (`constraints.md:90`, `bodies.md:413`: `err:physics.invalid_parameter` with `path` `pins[k]`); the specification has no definition that lists the pins of the Anchored body that a given authored `Anchor` constraint names, and the `path` value is the text `pins[k]` while `PathSegment` (`commands.md:263`) has `Field` and `Index` segments. Readings: (a) refused by `build_sim`, `err.detail(R, "path") == [Field("pins"), Index(K)]`; (b) refused already by the command at add time with the same code and path. Recommendation: (a), because the pins exist only in the build input. Reversible.

#### AC-PHY-062.4 — Pins do not move

- **Criterion:** After 1000 steps of a scene containing a `Static` `Anchored` body, the world point of every pin equals its build value bit for bit, 100%
  of 100 random scenes.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(S, sim_session,
    holds(array.any(rigids(state(S)), R => inv_mass(R) == 0.0))
    => holds((S1 is sim.state_after(S, 1000),
              array.all(array.range(0, array.len(rigids(state(S)))), I =>
                ( body.motion(bodies(S), I) == Static() ->
                    ( position(array.at(rigids(S1), I)) == position(array.at(rigids(state(S)), I))
                      and orientation(array.at(rigids(S1), I)) == orientation(array.at(rigids(state(S)), I)) )
                  ; true ))))).
evidence := sampled(gen.StaticAnchoredSession, 100).
```

### REQ-PHY-063 — A wind field with bounds acts only inside them

- **Statement:** A `WindField` whose `bounds` is `Some(b)` acts on a dynamic entity only when its position lies in `b`, boundaries included
  (`forces-fields.md` §4). `bounds = None` acts everywhere.
- **Priority:** must

#### AC-PHY-063.1 — Inclusive boundary

- **Criterion:** A particle of mass `0.01` kg and radius `0.01` m whose position lies exactly on the maximum face of `b` receives the wind force of
  `forces-fields.md` §4 at every step. The same particle moved `1e-12` m beyond that face receives exactly zero force from that field. 100% of 1000 random
  bounds `b` and random wind parameters.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(C, pair(wind_field, pair(v3, f64)),
    holds(case(bounds(fst(C)), [Some(Bx) => case(Bx, [Aabb3(Lo, Hi) => x(Hi) + 1.0e-12 > x(Hi)]), None() => false]) and snd(snd(C)) >= 0.0)
    => holds((W is fst(C), V is fst(snd(C)), Tm is snd(snd(C)), A is forces.particle_area(0.01),
              case(bounds(W), [ Some(Bx) => case(Bx, [ Aabb3(Lo, Hi) =>
                  ( Rel is v3.sub(forces.wind_velocity(W, Hi, Tm), V),
                    K is ((((0.5 * air_density(W)) * drag_coefficient(W)) * A) * f64.sqrt(v3.dot(Rel, Rel))),
                    forces.wind_force(W, A, Hi, V, Tm) == v3.scale(Rel, K)
                    and forces.wind_force(W, A, v3.make(x(Hi) + 1.0e-12, y(Hi), z(Hi)), V, Tm) == v3.zero ) ]),
                None() => false ])))).
evidence := sampled(gen.WindBoundsCase, 1000).
```

### REQ-PHY-064 — Ball joints map to cone-twist limits with RIG parameters unchanged

- **Statement:** Every joint of a bone maps to the constraints of `bodies.md` §5 with the RIG parameters passed unchanged (ruling R6.8).
- **Priority:** must

#### AC-PHY-064.1 — Parameters pass unchanged through the joint table

- **Criterion:** For 10,000 generated accepted `JointLimit` values, the constraints built for the bone equal the table of `bodies.md` §5: `Ball` gives one
  `Ball` and one `ConeTwist` whose `axis`, `y_axis` and `z_axis` are the bone-local X, Y and Z axes and whose `swing_y`, `swing_z`, `twist_min` and `twist_max`
  equal the RIG fields bit for bit; `Fixed` gives one `Hinge` with limit `(0.0, 0.0)` about the bone-local Y axis; `Free` gives one `Ball` only. 100% of
  cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(I, build_input,
    holds(array.len(nodes(I)) == 1 and array.len(bones(I)) == 2
          and case(body(array.at(nodes(I), 0)), [Some(Bd) => case(kind(Bd), [Articulated(_) => true, _ => false]), None() => false])
          and array.any(bones(I), Bn => parent(Bn) == None()))
    => holds(case(build_sim(I),
         [ Ok(St) =>
             ( J is joint(array.at(array.filter(bones(I), Bn => case(parent(Bn), [Some(_) => true, None() => false])), 0)),
               case(J,
                 [ Ball(Sy, Sz, Tmin, Tmax) =>
                     array.len(constraints(St)) == 2
                     and case(kind(array.at(constraints(St), 0)), [Ball(_, _) => true, _ => false])
                     and case(kind(array.at(constraints(St), 1)),
                           [ ConeTwist(_, _, Ax, Ay, Az, Sy2, Sz2, Tmin2, Tmax2, _, _) =>
                               Ax == v3.make(1.0, 0.0, 0.0) and Ay == v3.make(0.0, 1.0, 0.0) and Az == v3.make(0.0, 0.0, 1.0)
                               and Sy2 == Sy and Sz2 == Sz and Tmin2 == Tmin and Tmax2 == Tmax,
                             _ => false ]),
                   Fixed() =>
                     array.len(constraints(St)) == 1
                     and case(kind(array.at(constraints(St), 0)),
                           [ Hinge(_, _, AxA, AxB, Lim, _, _) => AxA == v3.make(0.0, 1.0, 0.0) and AxB == v3.make(0.0, 1.0, 0.0) and Lim == Some(pair(0.0, 0.0)), _ => false ]),
                   Free() =>
                     array.len(constraints(St)) == 1 and case(kind(array.at(constraints(St), 0)), [Ball(_, _) => true, _ => false]),
                   _ => true ])),
           Err(_) => false ]))).
evidence := sampled(gen.JointLimitBuildInput, 10000).
```

### REQ-PHY-065 — A live run is keyed by SimRunKey and a recording by its content hash

- **Statement:** A live run is addressed by `SimRunKey` and its `StepIndex`, and a stored recording by its `hash`, with its `run` field naming the run it
  came from (`recording-modes.md` §2.5). No recording has an authored id.
- **Priority:** must

#### AC-PHY-065.1 — Run index advances and the recording carries it

- **Criterion:** For 100 random session histories of one to five `sim.init` and `sim.load_recording` commands, the run index increases by one at each of
  them, and a recording started in run `r` has `SimRecording::run = r`, 100% of cases.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [Hist is generated(100, array(cmd)), array.len(Hist) >= 1, array.len(Hist) =< 5, array.all(Hist, Cm => case(Cm, [sim.init(_) => true, sim.load_recording(_) => true, _ => false]))].
do := [Run is array.fold(apply_cmd, Session0, Hist)].
expect := [array.all(array.range(0, array.len(Hist)), J => sim.run_key(session_after(J + 1)) == sim.run_key(session_after(J)) + 1),
           array.all(array.range(1, array.len(Hist) + 1), J => run(recording_started_in(session_after(J))) == sim.run_key(session_after(J)))].
```

#### AC-PHY-065.2 — Recording identity is its content hash

- **Criterion:** For a stored recording, `hash` equals `ContentHash(SimRecording)` = `blake3::derive_key` of the `SimRecording` domain over the
  framed canonical encoding of every other field in declaration order (`encoding.md` §3, `recording-modes.md` §2.5), and changing one field of the recording changes `hash`, 100% of 1000 random single-field mutations.
- **Verification:** round-trip.
- **Class:** exact

```test
kind := round_trip.
given := [Rec is generated(1000, sim_recording), Mut is single_field_mutation(Rec)].
forward := hash(Rec).
backward := blake3.derive_key("SimRecording", enc.frame(fields_in_declaration_order(Rec))).
expect := [hash(Rec) == blake3.derive_key("SimRecording", enc.frame(fields_in_declaration_order(Rec))), hash(Mut) \== hash(Rec)].
```

### REQ-PHY-066 — Flexible beams and particle chains are body kinds with fixed entity sets

- **Statement:** `BodyKind::BeamChain` (flexible beam) and `BodyKind::ParticleChain` (particle chain) are the physics body kinds for flexible
  beams and particle chains (`bodies.md` §2 and §3). Each compiles to a fixed set of particles and constraints, and a chain that does not meet
  its validation rules is refused. Grammar outputs that need these kinds reference this requirement; the physical definition is PHY's.
- **Priority:** must

#### AC-PHY-066.1 — Entity counts of the two chain kinds

- **Criterion:** For 10,000 random chains with `n` particles, `2 <= n <= MAX_CHAIN_PARTICLES` (`sim-state.md` §8), and root `Free`, `Pinned` or
  `Driven`: a built `BeamChain` has `n` particles, `n - 1` `Distance` constraints, `max(0, n - 2)` `Bending` constraints and one `Anchor` if the root is
  `Pinned`. A built `ParticleChain` has `n` particles, `n - 1` `Distance` constraints, `max(0, n - 2)` `Bending` constraints if `bending_compliance` is
  `Some` and none otherwise, and one `Anchor` if the root is `Pinned`. No other constraint kind is generated, 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(I, build_input,
    holds(array.len(nodes(I)) == 1)
    => holds(case(body(array.at(nodes(I), 0)),
         [ Some(Bd) => case(kind(Bd),
             [ BeamChain(Sp) => ( N is case(source(Sp), [Polyline(Pl) => array.len(points(Pl)), Bones(Bs) => array.len(Bs) + 1]),
                 ( (2 =< N and N =< limit.max_chain_particles) ->
                     case(build_sim(I),
                       [ Ok(St) =>
                           ( Nd is array.len(array.filter(constraints(St), C => case(kind(C), [Distance(_, _, _, _, _) => true, _ => false]))), Nb is array.len(array.filter(constraints(St), C => case(kind(C), [Bending(_, _, _, _) => true, _ => false]))), Na is array.len(array.filter(constraints(St), C => case(kind(C), [Anchor(_, _, _) => true, _ => false]))),
                             array.len(particles(St)) == N and Nd == N - 1
                             and Nb == ( (true) -> ( N > 2 -> N - 2 ; 0 ) ; 0 )
                             and Na == ( root(Sp) == Pinned() -> 1 ; 0 )
                             and array.len(constraints(St)) == Nd + Nb + Na ),
                         Err(_) => false ])
                   ; true ) ),
               ParticleChain(Sp) => ( N is case(source(Sp), [Polyline(Pl) => array.len(points(Pl)), Bones(Bs) => array.len(Bs) + 1]),
                 ( (2 =< N and N =< limit.max_chain_particles) ->
                     case(build_sim(I),
                       [ Ok(St) =>
                           ( Nd is array.len(array.filter(constraints(St), C => case(kind(C), [Distance(_, _, _, _, _) => true, _ => false]))), Nb is array.len(array.filter(constraints(St), C => case(kind(C), [Bending(_, _, _, _) => true, _ => false]))), Na is array.len(array.filter(constraints(St), C => case(kind(C), [Anchor(_, _, _) => true, _ => false]))),
                             array.len(particles(St)) == N and Nd == N - 1
                             and Nb == ( (case(bending_compliance(Sp), [Some(_) => true, None() => false])) -> ( N > 2 -> N - 2 ; 0 ) ; 0 )
                             and Na == ( root(Sp) == Pinned() -> 1 ; 0 )
                             and array.len(constraints(St)) == Nd + Nb + Na ),
                         Err(_) => false ])
                   ; true ) ),
               _ => true ]),
           None() => true ]))).
evidence := sampled(gen.ChainBuildInput, 10000).
```

#### AC-PHY-066.2 — Validation of chain parameters

- **Criterion:** A `BeamChain` with `bending_compliance = None` is accepted and derives its bending compliance (`bodies.md` §6.1). A chain
  with a present `bending_compliance` that is not finite or is `<= 0` is refused with `err:physics.invalid_parameter` and `path`
  `bending_compliance`. A chain with fewer than two particles, or with a zero-length segment, is refused with `err:physics.degenerate_chain`.
  These refusals hold for 100% of 1000 random invalid chains of each kind, and a valid chain of the same parameters is accepted in 100% of cases.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(I, build_input, holds(array.len(nodes(I)) == 1)
    => holds(case(body(array.at(nodes(I), 0)),
         [ Some(Bd) => case(kind(Bd),
             [ BeamChain(Sp) =>
                 ( case(source(Sp), [ Polyline(Pl) => true, Bones(Bs) => false ])
                   and case(bending_compliance(Sp), [ Some(_) => false, None() => true ])
                   and case(radius(Sp), [ Uniform(_) => true, PerElement(_) => false ])
                   and (\+ case(source(Sp), [ Polyline(Pl) => ( array.len(points(Pl)) < 2 or array.any(array.range(0, array.len(points(Pl)) - 1), K => v3.distance(array.at(points(Pl), K), array.at(points(Pl), K + 1)) == 0.0) ), Bones(Bs) => false ])) ->
                     case(build_sim(I),
                       [ Ok(St) => case(radius(Sp), [ Uniform(Rd) =>
                            array.all(constraints(St), Cs => case(kind(Cs),
                              [ Bending(P0, P1, P2, Al) =>
                                  ( L is (v3.distance(position(array.at(particles(St), P0)), position(array.at(particles(St), P1)))
                                          + v3.distance(position(array.at(particles(St), P1)), position(array.at(particles(St), P2)))) / 2.0,
                                    Want is (2.0 * f64.pow(L, 3)) / (math.pi * youngs_modulus(material(Bd)) * f64.pow(Rd, 4)),
                                    f64.abs(Al - Want) =< 1.0e-12 * f64.abs(Want) ),
                                _ => true ])),
                          PerElement(_) => true ]),
                         Err(_) => false ])
                 ; true ),
               _ => true ]),
           None() => true ])))
  & all(I, build_input, holds(array.len(nodes(I)) == 1)
    => holds(case(body(array.at(nodes(I), 0)), [ Some(Bd) => case(kind(Bd), [ BeamChain(Sp) => ( R is build_sim(I), ( case(bending_compliance(Sp), [ Some(Cv) => case(Cv, [ Uniform(V) => ((\+ f64.finite(V)) or V =< 0.0), PerElement(Vs) => array.any(Vs, V => ((\+ f64.finite(V)) or V =< 0.0)) ]), None() => false ]) -> ( R == Err("physics.invalid_parameter") and err.detail(R, "path") == "bending_compliance" ) ; true ) ), ParticleChain(Sp) => ( R is build_sim(I), ( case(bending_compliance(Sp), [ Some(Cv) => case(Cv, [ Uniform(V) => ((\+ f64.finite(V)) or V =< 0.0), PerElement(Vs) => array.any(Vs, V => ((\+ f64.finite(V)) or V =< 0.0)) ]), None() => false ]) -> ( R == Err("physics.invalid_parameter") and err.detail(R, "path") == "bending_compliance" ) ; true ) ), _ => true ]), None() => true ])))
  & all(I, build_input, holds(array.len(nodes(I)) == 1)
    => holds(case(body(array.at(nodes(I), 0)), [ Some(Bd) => case(kind(Bd), [ BeamChain(Sp) => ( case(source(Sp), [ Polyline(Pl) => ( array.len(points(Pl)) < 2 or array.any(array.range(0, array.len(points(Pl)) - 1), K => v3.distance(array.at(points(Pl), K), array.at(points(Pl), K + 1)) == 0.0) ), Bones(Bs) => false ]) -> build_sim(I) == Err("physics.degenerate_chain") ; true ), ParticleChain(Sp) => ( case(source(Sp), [ Polyline(Pl) => ( array.len(points(Pl)) < 2 or array.any(array.range(0, array.len(points(Pl)) - 1), K => v3.distance(array.at(points(Pl), K), array.at(points(Pl), K + 1)) == 0.0) ), Bones(Bs) => false ]) -> build_sim(I) == Err("physics.degenerate_chain") ; true ), _ => true ]), None() => true ])))
  & all(I, build_input, holds(array.len(nodes(I)) == 1)
    => holds(case(body(array.at(nodes(I), 0)), [ Some(Bd) => case(kind(Bd), [ BeamChain(Sp) => ( ( (\+ case(source(Sp), [ Polyline(Pl) => ( array.len(points(Pl)) < 2 or array.any(array.range(0, array.len(points(Pl)) - 1), K => v3.distance(array.at(points(Pl), K), array.at(points(Pl), K + 1)) == 0.0) ), Bones(Bs) => false ])) and (\+ case(bending_compliance(Sp), [ Some(Cv) => case(Cv, [ Uniform(V) => ((\+ f64.finite(V)) or V =< 0.0), PerElement(Vs) => array.any(Vs, V => ((\+ f64.finite(V)) or V =< 0.0)) ]), None() => false ])) and case(source(Sp), [ Polyline(Pl) => true, Bones(Bs) => false ]) ) -> case(build_sim(I), [ Ok(_) => true, Err(_) => false ]) ; true ), ParticleChain(Sp) => ( ( (\+ case(source(Sp), [ Polyline(Pl) => ( array.len(points(Pl)) < 2 or array.any(array.range(0, array.len(points(Pl)) - 1), K => v3.distance(array.at(points(Pl), K), array.at(points(Pl), K + 1)) == 0.0) ), Bones(Bs) => false ])) and (\+ case(bending_compliance(Sp), [ Some(Cv) => case(Cv, [ Uniform(V) => ((\+ f64.finite(V)) or V =< 0.0), PerElement(Vs) => array.any(Vs, V => ((\+ f64.finite(V)) or V =< 0.0)) ]), None() => false ])) and case(source(Sp), [ Polyline(Pl) => true, Bones(Bs) => false ]) ) -> case(build_sim(I), [ Ok(_) => true, Err(_) => false ]) ; true ), _ => true ]), None() => true ]))).
evidence := [sampled(gen.ChainBuildInput, 1000), sampled(gen.InvalidBendingChainInput, 1000), sampled(gen.DegenerateChainInput, 1000), sampled(gen.ChainBuildInput, 1000)].
```

### REQ-PHY-067 — A baked channel set is pinned in the project store

- **Statement:** `sim.pin_baked` makes a `BakedChannels` object a project object: the canonical object is stored in the project store under its hash, and
  a root is added to the project's pin table, so that ANI's Recorded drivers can reference it by hash (`recording-modes.md` §4.5, ADR-0622). Adding a pin records one non-undoable `Registry` revision (REQ-PER-122). Evaluation
  of a Recorded driver never reads the derived store.
- **Priority:** must

#### AC-PHY-067.1 — Pin stores the canonical object once

- **Criterion:** For 100 random bakes of recordings of the golden scenes, after `sim.pin_baked` the project store holds one object keyed by `baked`, whose
  bytes are the canonical encoding of the `BakedChannels` and whose hash equals `baked`. The first pin adds one non-undoable `Registry` revision on the `project` branch whose root holds the hash in `pins`. A second pin of the same hash changes neither the store nor the
  pin table and records no revision, 100% of cases.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [Baked is generated(100, baked_channels_of_golden_recording), Project is project_open(State), array.len(Pins0) == array.len(project_root.pins(State, Project))].
do := [R1 is cmd:sim.pin_baked(Project, hash(Baked)), R2 is cmd:sim.pin_baked(Project, hash(Baked))].
expect := [map.get(store(R1), hash(Baked)) == Some(canonical_encoding(Baked)), hash_of(canonical_encoding(Baked)) == hash(Baked),
           R1 == Ok(BakedPinned(hash(Baked))), array.len(project_root.pins(R1, Project)) == array.len(Pins0) + 1, revisions(R1) == revisions(State) + 1,
           store(R2) == store(R1), project_root.pins(R2, Project) == project_root.pins(R1, Project), revisions(R2) == revisions(R1)].
```

#### AC-PHY-067.2 — Refusals leave the project unchanged

- **Criterion:** For 100 random hashes present in neither `derived` nor the project store, `sim.pin_baked` returns `err:sim.baked_inactive` with `details.hash`.
  For 100 stored objects with one flipped byte, it returns `err:sim.baked_corrupt`. In both cases the project store, the pin table and the revision count are unchanged, 100%. A pin that would exceed `MAX_PINS_PER_PROJECT` returns `err:project.pin_limit` with `details.limit` and changes nothing.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [Absent is generated(100, content_hash), Flipped is generated(100, stored_object_with_one_flipped_byte), Full is pin_table_with(max_pins_per_project)].
do := [R is cmd:sim.pin_baked(Project, Baked)].
expect := [R == Err("sim.baked_inactive") and err.detail(R, "hash") == Absent, R == Err("sim.baked_corrupt"),
           R == Err("project.pin_limit") and err.detail(R, "limit") == max_pins_per_project,
           store(R) == store(State), project_root.pins(R, Project) == project_root.pins(State, Project), revisions(R) == revisions(State)].
```

#### AC-PHY-067.3 — Evaluation is independent of derived eviction

- **Criterion:** For a pinned `BakedChannels` referenced by a Recorded driver, dropping its copy from `derived` leaves the value of the driver equal at each of
  1000 sample times, the sample times being the integer times of the driver's keys and their midpoints (`animation/drivers.md` §2.1), 100% of cases.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [Driver is recorded_driver(baked_hash(Baked)), Times is array.filter(sample_times(Driver), T => true), array.len(Times) == 1000].
do := [Before is array.map(T => driver_value(State, Driver, T), Times), After is array.map(T => driver_value(derived_dropped(State, baked_hash(Baked)), Driver, T), Times)].
expect := [Before == After].
```

### REQ-PHY-068 — Colliders have stable identifiers used by the sandbox commands and queries

- **Statement:** Every collider of a build has a `ColliderId` (`sandbox-control.md` §2.1) that is the same across rebuilds of the same authored data. `sim.move_collider`
  names its collider by that id, and `qry:sim.colliders` lists every collider with its id and its index, so no client has to guess an index.
- **Priority:** must

#### AC-PHY-068.1 — Identifiers survive rebuilds

- **Criterion:** For 1000 random authored assets and scenes, two builds of the same data give the same map from `ColliderId` to index, and adding one collider to
  an asset leaves the ids and the relative order of its other colliders unchanged, 100% of cases.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(I, build_input,
    holds(case(build_sim(I), [Ok(_) => true, Err(_) => false]))
    => holds(case(build_sim(I), [Ok(S1) => case(build_sim(I), [Ok(S2) => collider_ids(S1) == collider_ids(S2), Err(_) => false]), Err(_) => false])))
  & all(C, pair(pair(build_input, build_input), int),
    holds((I1 is fst(fst(C)), I2 is snd(fst(C)), K is snd(C),
           array.len(nodes(I1)) == array.len(nodes(I2))
           and array.all(array.range(0, array.len(nodes(I1))), J => ( J == K or array.at(nodes(I2), J) == array.at(nodes(I1), J) ))
           and array.len(colliders(array.at(nodes(I2), K))) == array.len(colliders(array.at(nodes(I1), K))) + 1
           and array.all(colliders(array.at(nodes(I1), K)), X => array.any(colliders(array.at(nodes(I2), K)), Y => Y == X))))
    => holds(case(build_sim(fst(fst(C))),
         [ Ok(S1) => case(build_sim(snd(fst(C))),
             [ Ok(S2) => array.all(map.keys(collider_ids(S1)), A => case(map.get(collider_ids(S2), A), [Some(_) => true, None() => false])
                           and array.all(map.keys(collider_ids(S1)), Bq =>
                                 (case(map.get(collider_ids(S1), A), [Some(Ia) => Ia, None() => 0]) < case(map.get(collider_ids(S1), Bq), [Some(Ib) => Ib, None() => 0]))
                                 == (case(map.get(collider_ids(S2), A), [Some(Ja) => Ja, None() => 0]) < case(map.get(collider_ids(S2), Bq), [Some(Jb) => Jb, None() => 0])))),
               Err(_) => false ]),
           Err(_) => false ]))).
evidence := [sampled(gen.BuildInput, 1000), sampled(gen.BuildInputWithAddedCollider, 1000)].
```

#### AC-PHY-068.2 — Move resolves the id and refuses an unknown one

- **Criterion:** For 1000 random `sim.move_collider` commands, a command whose `ColliderId` is in the build table moves the collider with that index. A command whose
  id is not in the table is refused with `err:sim.collider_not_found` and leaves the session unchanged, 100% of cases.
- **Verification:** integration.
- **Class:** exact

```test
kind := integration.
given := [Cmds is generated(1000, cmd:sim.move_collider), sim.exists(State, Actor)].
do := [R is array.map(Cm => Cm(State), Cmds)].
expect := [array.all(Cmds, Cm => ( map.has(collider_ids(sim.sim_state_of(State, Actor)), collider(Cm)) -> moved_index(Cm(State)) == map.get(collider_ids(sim.sim_state_of(State, Actor)), collider(Cm)) ; Cm(State) == Err("sim.collider_not_found") and state_after_refusal(Cm) == State))].
```

#### AC-PHY-068.3 — The listing matches the build

- **Criterion:** For 1000 random builds, `qry:sim.colliders` returns every collider exactly once, and each entry's `index` equals `SimState::collider_ids` of its `id`,
  100% of cases.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(C, pair(app_state, actor_id),
    holds(sim.exists(fst(C), snd(C)))
    => holds((Es is sim.collider_entries(fst(C), snd(C)), St is sim.sim_state_of(fst(C), snd(C)),
              array.len(Es) == array.len(colliders(St))
              and array.all(array.range(0, array.len(colliders(St))), I => array.len(array.filter(Es, E => index(E) == I)) == 1)
              and array.all(Es, E => array.len(array.filter(Es, F => id(F) == id(E))) == 1))))
  & all(C, pair(app_state, actor_id),
    holds(sim.exists(fst(C), snd(C)))
    => holds(array.all(sim.collider_entries(fst(C), snd(C)), E =>
         map.get(collider_ids(sim.sim_state_of(fst(C), snd(C))), id(E)) == Some(index(E))))).
evidence := [sampled(gen.SimBuild, 1000), sampled(gen.SimBuild, 1000)].
```

