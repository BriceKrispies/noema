# Requirements: dimensionality, bodies, colliders

Owner: PHY. These requirements cover `dimensionality-units.md`, `bodies.md` and `colliders.md`. Verification methods and
classes follow `traceability/identifiers.md` §4–§5.

### REQ-PHY-001 — Simulation is three-dimensional world space

- **Statement:** The simulation integrates every body, particle and collider in full three-dimensional world space (Y up, ground at
  Y = 0). No projection or view parameter is an input of the simulation.
- **Priority:** must

#### AC-PHY-001.1 — Build and step signatures take no projection

- **Criterion:** The public signatures of `build_sim`, `sim_step` and `run_steps` contain no type from REN's projection or view
  family. Checked by the static analysis of the crate's public API: zero matches.
- **Verification:** static-analysis — grep and type check of the public signatures of `eidovra-physics`.
- **Class:** exact

```formal
statement := holds(array.all(["build_sim", "sim_step", "run_steps"], N =>
        array.count(api.signature_types(N), T => ren.projection_or_view_family(T)) == 0)).
evidence := static("grep and type check of the public signatures of eidovra-physics").
```

#### AC-PHY-001.2 — Motion along an axis leaves the orthogonal components unchanged

- **Criterion:** A free particle with initial velocity `(1, 0, 0)` m/s under gravity `(0, -9.81, 0)` keeps a z-velocity of exactly `0.0`
  and a z-position of exactly its initial value after 1000 steps, in `f64` equality.
- **Verification:** unit — run the step on the particle and compare the z components.
- **Class:** exact

```formal
statement := all(S, sim_session,
        holds(array.len(particles(state(S))) == 1 and array.len(rigids(state(S))) == 0
              and array.len(constraints(state(S))) == 0 and array.len(colliders(state(S))) == 0
              and inv_mass(array.at(particles(state(S)), 0)) > 0.0
              and velocity(array.at(particles(state(S)), 0)) == v3.make(1.0, 0.0, 0.0)
              and force_fields(config(state(S))) == [Gravity(v3.make(0.0, -9.81, 0.0))])
        => holds(case(solver.run_steps(bodies(S), constraint_keys(S), state(S), 1000, sim.no_input_map),
            [ Ok(R) => z(velocity(array.at(particles(fst(R)), 0))) == 0.0
                       and z(position(array.at(particles(fst(R)), 0))) == z(position(array.at(particles(state(S)), 0))),
              Err(_) => false ]))).
evidence := universal.
```

### REQ-PHY-002 — 2D-on-XZ collider forms are valid three-dimensional shapes

- **Statement:** A collider whose shape lies on the XZ plane with a declared Y extent (disc, horizontal capsule, four-vertex prism, convex
  polygon prism) is a valid collider that collides as a three-dimensional shape over its declared Y extent.
- **Priority:** must

#### AC-PHY-002.1 — Validation accepts valid 2D-on-XZ forms and rejects invalid polygons

- **Criterion:** Over 10,000 generated polygons, the validator accepts exactly those that have 3 to 32 distinct vertices, are convex with
  every turn left by more than `1e-12`, and have `y_min < y_max`. Each rejection is `err:physics.collider_invalid_shape`. 100% agreement.
- **Verification:** property — generated polygons against the rule of `colliders.md` §1.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, collider_add_args, all(Rp, replica_id,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.stored.exists(S, project(A), document(A))
              and asset.exists(S, document(A), asset(A)) and collider.owner_in_asset(S, document(A), asset(A), owner(A))
              and (\+ collider.plane_not_static(S, document(A), asset(A), owner(A), shape(A)))
              and (\+ collider.parameter_invalid(shape(A), local(A), material(A), layer(A), mask(A)))
              and asset.collider_count(S, document(A), asset(A)) < limit.max_colliders
              and case(shape(A), [ Prism(_, _, _) => true, _ => false ]))
        => holds(case(shape(A),
            [ Prism(Vs, Y0, Y1) => case(cmd:physics.collider_add(project(A), document(A), asset(A), owner(A), shape(A), local(A), role(A), material(A), layer(A), mask(A), Rp, S),
                  [ Ok(_) => ( 3 =< array.len(Vs) and array.len(Vs) =< 32 and (\+ array.has_repeat(Vs)) and Y0 < Y1
                    and array.all(array.range(0, array.len(Vs)), K => ( Pa is array.at(Vs, K),
                          Pb is array.at(Vs, ( K + 1 == array.len(Vs) -> 0 ; K + 1 )),
                          Pc is array.at(Vs, ( K + 2 =< array.len(Vs) - 1 -> K + 2 ; K + 2 - array.len(Vs) )),
                          ((y(Pb) - y(Pa)) * (x(Pc) - x(Pb))) - ((x(Pb) - x(Pa)) * (y(Pc) - y(Pb))) > 1.0e-12 ))
                    ),
                    Err(C) => (\+ ( 3 =< array.len(Vs) and array.len(Vs) =< 32 and (\+ array.has_repeat(Vs)) and Y0 < Y1
                    and array.all(array.range(0, array.len(Vs)), K => ( Pa is array.at(Vs, K),
                          Pb is array.at(Vs, ( K + 1 == array.len(Vs) -> 0 ; K + 1 )),
                          Pc is array.at(Vs, ( K + 2 =< array.len(Vs) - 1 -> K + 2 ; K + 2 - array.len(Vs) )),
                          ((y(Pb) - y(Pa)) * (x(Pc) - x(Pb))) - ((x(Pb) - x(Pa)) * (y(Pc) - y(Pb))) > 1.0e-12 ))
                    )) and C == "physics.collider_invalid_shape" ]),
              _ => false ]))))).
evidence := sampled(gen.PrismPayload, 10000).
```

#### AC-PHY-002.2 — A flat disc rests on a plane at its radius

- **Criterion:** A dynamic body with explicit `mass = 1.0` kg and a `Cylinder { radius: 0.1, half_height: 0.0 }` collider (a flat disc, zero height), dropped from 0.5 m above a `Plane { normal: (0,1,0), offset: 0 }` ground, comes to rest with its centre at `y = 0.0` within `1e-3` m after 2 s of simulation.
- **Verification:** numerical — run the scene and read the body's centre height at 2 s.
- **Class:** approximate (absolute tolerance `1e-3` m)

```formal
statement := all(S, sim_session,
        holds(array.len(rigids(state(S))) == 1
              and case(motion(array.at(bodies(bodies(S)), 0)), [ Dynamic() => true, _ => false ])
              and sim.body_mass(bodies(S), Rigid(0)) == 1.0
              and y(position(array.at(rigids(state(S)), 0))) == 0.5
              and velocity(array.at(rigids(state(S)), 0)) == v3.zero
              and array.any(colliders(state(S)), C => case(shape(C), [ Cylinder(Rc, Hc) => Rc == 0.1 and Hc == 0.0, _ => false ]))
              and array.any(colliders(state(S)), C => case(shape(C), [ Plane(Nn, Of) => Nn == v3.make(0.0, 1.0, 0.0) and Of == 0.0, _ => false ])))
        => holds(case(solver.run_steps(bodies(S), constraint_keys(S), state(S), 2 * step_rate(config(state(S))), sim.no_input_map),
            [ Ok(R) => f64.abs(y(position(array.at(rigids(fst(R)), 0))) - 0.0) =< 1.0e-3,
              Err(_) => false ]))).
evidence := universal.
```

### REQ-PHY-003 — Units and the time base are SI and fixed

- **Statement:** Every quantity uses the units of `dimensionality-units.md` §3. Simulation time is `step / step_rate`, and the substep length is
  `h = 1 / (step_rate · substeps)`. No variable timestep exists.
- **Priority:** must

#### AC-PHY-003.1 — Substep length is one correctly rounded quotient

- **Criterion:** For every `step_rate` in `30..=1000` and every `substeps` in `1..=16`, the stored `h` equals `1.0 / (step_rate as f64 * substeps as f64)`
  bit for bit. 971 × 16 = 15,536 combinations, 100% equal.
- **Verification:** exhaustive — all combinations.
- **Class:** exact

```formal
statement := all(R, range(u32, 30, 1000), all(M, range(u32, 1, 16),
        holds(units.substep_length(R, M) == 1.0 / (f64.of_int(R) * f64.of_int(M))))).
evidence := exhaustive.
```

#### AC-PHY-003.2 — Time of a step is its index over the rate

- **Criterion:** `qry:sim.state` reports `time_seconds` equal to `step as f64 / step_rate as f64` for every step in `0..=10000` at rate 120,
  bit for bit.
- **Verification:** exhaustive — every step index in range.
- **Class:** exact

```formal
statement := all(Q, pair(app_state, actor_id),
        holds(sim.exists(fst(Q), snd(Q))
              and step_rate(config(sim.sim_state_of(fst(Q), snd(Q)))) == 120
              and step(sim.sim_state_of(fst(Q), snd(Q))) =< 10000)
        => holds(case(qry:sim.state(snd(Q), fst(Q)),
            [ Ok(Sm) => time_seconds(Sm) == f64.of_int(step(sim.sim_state_of(fst(Q), snd(Q)))) / f64.of_int(step_rate(config(sim.sim_state_of(fst(Q), snd(Q))))),
              Err(_) => false ]))).
evidence := universal.
```

### REQ-PHY-004 — Every body kind compiles to a fixed set of entities

- **Statement:** Each `BodyKind` expands into rigid bodies, particles and constraints exactly as the table of `bodies.md` §3 states.
- **Priority:** must

#### AC-PHY-004.1 — Entity counts follow the table

- **Criterion:** For 500 generated assets with random kinds, the built counts equal the formulas of `bodies.md` §3: a chain of `n` particles
  yields `n − 1` distance constraints, plus `n − 2` bending constraints when bending is set, plus one anchor when pinned; a deformable mesh
  yields one distance constraint per unique edge. 100% of assets.
- **Verification:** property — generated assets against the table.
- **Class:** exact

```formal
statement := all(I, build_input,
        holds(array.len(nodes(I)) == 1 and array.len(constraints(array.at(nodes(I), 0))) == 0)
        => holds(case(build_sim(I),
            [ Ok(S) => case(body(array.at(nodes(I), 0)),
                  [ Some(Bd) => case(kind(Bd),
                        [ BeamChain(Ch) => ( array.count(constraints(S), C => case(kind(C), [ Distance(_, _, _, _, _) => true, _ => false ])) == chain.particle_count(Ch) - 1 and array.count(constraints(S), C => case(kind(C), [ Bending(_, _, _, _) => true, _ => false ])) == ( true -> chain.particle_count(Ch) - 2 ; 0 ) and array.count(constraints(S), C => case(kind(C), [ Anchor(_, _, _) => true, _ => false ])) == ( case(root(Ch), [ Pinned() => true, _ => false ]) -> 1 ; 0 ) ),
                          ParticleChain(Ch) => ( array.count(constraints(S), C => case(kind(C), [ Distance(_, _, _, _, _) => true, _ => false ])) == chain.particle_count(Ch) - 1 and array.count(constraints(S), C => case(kind(C), [ Bending(_, _, _, _) => true, _ => false ])) == ( case(bending_compliance(Ch), [ None() => false, _ => true ]) -> chain.particle_count(Ch) - 2 ; 0 ) and array.count(constraints(S), C => case(kind(C), [ Anchor(_, _, _) => true, _ => false ])) == ( case(root(Ch), [ Pinned() => true, _ => false ]) -> 1 ; 0 ) ),
                          DeformableMesh(_) => array.count(constraints(S), C => case(kind(C), [ Distance(_, _, _, _, _) => true, _ => false ])) == mesh3.unique_edge_count(option.value(mesh(array.at(nodes(I), 0)))),
                          _ => true ]),
                    None() => true ]),
              Err(_) => true ]))).
evidence := sampled(gen.BuildInput, 500).
```

#### AC-PHY-004.2 — A beam chain without bending derives its compliance

- **Criterion:** `BeamChain` with `bending_compliance = None` builds with the bending compliance of `bodies.md` §6.1 for every segment,
  `alpha_bend = L³ / (2 · E · I)` with `E` the chain material's `youngs_modulus` and `r` the chain's `radius`; a `BeamChain` with
  `bending_compliance = -1.0` produces `err:physics.invalid_parameter` with `path` equal to `bending_compliance`.
- **Verification:** unit — build the valid and the invalid asset.
- **Class:** exact

```formal
statement := all(P, pair(physics_body, build_input),
        holds(case(kind(fst(P)), [ BeamChain(Ch) => case(bending_compliance(Ch), [ None() => true, _ => false ]), _ => false ]))
        => holds(case(kind(fst(P)),
            [ BeamChain(Ch) => case(build_sim(snd(P)),
                  [ Ok(S) => array.all(array.range(1, chain.particle_count(Ch) - 1), J =>
                        array.any(constraints(S), C => case(kind(C),
                            [ Bending(_, P1, _, Al) => P1 == J and Al == ((((v3.distance(position(array.at(particles(S), J - 1)), position(array.at(particles(S), J))) + v3.distance(position(array.at(particles(S), J)), position(array.at(particles(S), J + 1)))) / 2.0) * ((v3.distance(position(array.at(particles(S), J - 1)), position(array.at(particles(S), J))) + v3.distance(position(array.at(particles(S), J)), position(array.at(particles(S), J + 1)))) / 2.0)) * ((v3.distance(position(array.at(particles(S), J - 1)), position(array.at(particles(S), J))) + v3.distance(position(array.at(particles(S), J)), position(array.at(particles(S), J + 1)))) / 2.0)) / ((2.0 * youngs_modulus(material(fst(P)))) * ((math.pi * f64.pow(radius(array.at(particles(S), J)), 4)) / 4.0)),
                              _ => false ]))),
                    Err(_) => false ]),
              _ => false ])))
    & all(P, pair(physics_body, build_input),
        holds(case(kind(fst(P)), [ BeamChain(Ch) => case(bending_compliance(Ch), [ Some(Uniform(Bv)) => Bv == -1.0, _ => false ]), _ => false ]))
        => holds(case(build_sim(snd(P)),
            [ Err(InvalidParameter(Pa, _)) => array.at(Pa, array.len(Pa) - 1) == Field("bending_compliance"),
              _ => false ]))).
evidence := [universal, universal].
```

#### AC-PHY-004.3 — A rigid collider is placed at its node position at build

- **Criterion:** A `Rigid` node with world transform `W` (unit scale) and one `Box` collider whose `local.translation` is its centre has, after
  `build_sim`, a collider world centre equal to `W` applied to `local.translation`, bit for bit. The same node with a world scale of `2` is
  refused with `err:physics.invalid_parameter` and `path` `world`.
- **Verification:** unit — build the asset; compare the placed centre with the node-space formula of `bodies.md` §3.5.
- **Class:** exact

```formal
statement := all(I, build_input,
        holds(array.len(nodes(I)) == 1 and array.len(colliders(array.at(nodes(I), 0))) == 1
              and case(body(array.at(nodes(I), 0)), [ Some(Bd) => case(kind(Bd), [ Rigid() => true, _ => false ]), None() => false ])
              and case(shape(array.at(colliders(array.at(nodes(I), 0)), 0)), [ Box(_) => true, _ => false ])
              and scale(world(array.at(nodes(I), 0))) == v3.make(1.0, 1.0, 1.0))
        => holds(case(build_sim(I),
            [ Ok(S) => translation(collider.world(S, 0)) == collider.to_world(world(array.at(nodes(I), 0)), translation(local(array.at(colliders(array.at(nodes(I), 0)), 0)))),
              Err(_) => false ])))
    & all(I, build_input,
        holds(array.len(nodes(I)) == 1 and array.len(colliders(array.at(nodes(I), 0))) == 1
              and case(body(array.at(nodes(I), 0)), [ Some(Bd) => case(kind(Bd), [ Rigid() => true, _ => false ]), None() => false ])
              and case(shape(array.at(colliders(array.at(nodes(I), 0)), 0)), [ Box(_) => true, _ => false ])
              and scale(world(array.at(nodes(I), 0))) == v3.make(2.0, 2.0, 2.0))
        => holds(case(build_sim(I),
            [ Err(InvalidParameter(Pa, _)) => array.at(Pa, array.len(Pa) - 1) == Field("world"),
              _ => false ]))).
evidence := [universal, universal].
```

### REQ-PHY-005 — Mass follows density and explicit values

- **Statement:** A `FromDensity` mass is `density` times the total collider volume of the body; the volumes are those of `bodies.md` §4.1.
  An `Explicit` mass is used as given. Mass is positive and bounded.
- **Priority:** must

#### AC-PHY-005.1 — Primitive volumes match closed forms

- **Criterion:** For sphere, capsule, box, cylinder and prism (with polygon area by the shoelace formula), the computed volume matches the closed
  form of `bodies.md` §4.1 within a relative `1e-9` over 1000 random primitives.
- **Verification:** numerical — compare with the closed forms.
- **Class:** approximate (relative tolerance `1e-9`)

```formal
statement := all(Sh, collider_shape,
        holds(( case(Sh, [ Sphere(_) => true, Capsule(_, _, _) => true, Box(_) => true, Cylinder(_, _) => true, Prism(_, _, _) => true, _ => false ])
                -> f64.abs(collider.volume(Sh) - case(Sh,
            [ Sphere(R) => ((4.0 / 3.0) * math.pi) * f64.pow(R, 3),
              Capsule(A, Bq, R) => ((math.pi * (R * R)) * v3.distance(A, Bq)) + (((4.0 / 3.0) * math.pi) * f64.pow(R, 3)),
              Box(H) => ((8.0 * x(H)) * y(H)) * z(H),
              Cylinder(R, Hh) => ((math.pi * (R * R)) * 2.0) * Hh,
              Prism(Vs, Y0, Y1) => polygon.shoelace_area(Vs) * (Y1 - Y0),
              _ => 0.0 ])) =< 1.0e-9 * f64.abs(case(Sh,
            [ Sphere(R) => ((4.0 / 3.0) * math.pi) * f64.pow(R, 3),
              Capsule(A, Bq, R) => ((math.pi * (R * R)) * v3.distance(A, Bq)) + (((4.0 / 3.0) * math.pi) * f64.pow(R, 3)),
              Box(H) => ((8.0 * x(H)) * y(H)) * z(H),
              Cylinder(R, Hh) => ((math.pi * (R * R)) * 2.0) * Hh,
              Prism(Vs, Y0, Y1) => polygon.shoelace_area(Vs) * (Y1 - Y0),
              _ => 0.0 ]))
                ; true ))).
evidence := sampled(gen.PrimitiveShape, 1000).
```

#### AC-PHY-005.2 — Infinite-volume bodies do not take density mass

- **Criterion:** A `FromDensity` body with a `Plane` collider is rejected with `err:physics.infinite_volume` in 100% of cases.
- **Verification:** unit — one case per owner kind.
- **Class:** exact

```formal
statement := all(I, build_input,
        holds(array.any(nodes(I), Nd =>
            case(body(Nd), [ Some(Bd) => mass(Bd) == FromDensity() and array.any(colliders(Nd), Co => case(shape(Co), [ Plane(_, _) => true, _ => false ])),
                             None() => false ])))
        => holds(case(build_sim(I), [ Err(InfiniteVolume(_)) => true, _ => false ]))).
evidence := universal.
```

### REQ-PHY-006 — The collider shape set is closed and validated

- **Statement:** `ColliderShape` is the closed set of `colliders.md` §1. Each variant is validated by the rules stated there.
- **Priority:** must

#### AC-PHY-006.1 — Validation rules agree with the stated rules

- **Criterion:** Over 10,000 random shape payloads, a payload is accepted exactly when the rules of `colliders.md` §1 hold (radii within
  `[MIN_RADIUS, MAX_RADIUS]`, capsule `a != b`, prism rules, non-zero volume for prisms). 100% agreement.
- **Verification:** property — random payloads against the rule table.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, collider_add_args, all(Rp, replica_id,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.stored.exists(S, project(A), document(A))
              and asset.exists(S, document(A), asset(A)) and collider.owner_in_asset(S, document(A), asset(A), owner(A))
              and (\+ collider.plane_not_static(S, document(A), asset(A), owner(A), shape(A)))
              and (\+ collider.parameter_invalid(shape(A), local(A), material(A), layer(A), mask(A)))
              and asset.collider_count(S, document(A), asset(A)) < limit.max_colliders)
        => holds(case(cmd:physics.collider_add(project(A), document(A), asset(A), owner(A), shape(A), local(A), role(A), material(A), layer(A), mask(A), Rp, S),
            [ Ok(_) => case(shape(A),
                  [ Sphere(R) => (limit.min_radius =< R and R =< limit.max_radius),
                    Capsule(Pa, Pb, R) => (Pa \== Pb and (limit.min_radius =< R and R =< limit.max_radius)),
                    Box(H) => ((limit.min_radius =< x(H) and x(H) =< limit.max_radius) and (limit.min_radius =< y(H) and y(H) =< limit.max_radius) and (limit.min_radius =< z(H) and z(H) =< limit.max_radius)),
                    Cylinder(R, Hh) => ((limit.min_radius =< R and R =< limit.max_radius) and Hh >= 0.0),
                    Prism(Vs, Y0, Y1) => ( 3 =< array.len(Vs) and array.len(Vs) =< 32 and (\+ array.has_repeat(Vs)) and Y0 < Y1
                    and array.all(array.range(0, array.len(Vs)), K => ( Pa is array.at(Vs, K),
                          Pb is array.at(Vs, ( K + 1 == array.len(Vs) -> 0 ; K + 1 )),
                          Pc is array.at(Vs, ( K + 2 =< array.len(Vs) - 1 -> K + 2 ; K + 2 - array.len(Vs) )),
                          ((y(Pb) - y(Pa)) * (x(Pc) - x(Pb))) - ((x(Pb) - x(Pa)) * (y(Pc) - y(Pb))) > 1.0e-12 ))
                    ),
                    Ellipsoid(Rs) => ((limit.min_radius =< x(Rs) and x(Rs) =< limit.max_radius) and (limit.min_radius =< y(Rs) and y(Rs) =< limit.max_radius) and (limit.min_radius =< z(Rs) and z(Rs) =< limit.max_radius)),
                    ConvexHull(Vs) => ( 4 =< array.len(Vs) and array.len(Vs) =< 32 and (\+ array.has_repeat(Vs))
                    and array.all(Vs, V => ((f64.finite(x(V)) and f64.abs(x(V)) =< limit.max_radius) and (f64.finite(y(V)) and f64.abs(y(V)) =< limit.max_radius) and (f64.finite(z(V)) and f64.abs(z(V)) =< limit.max_radius)))
                    and array.any(array.range(0, array.len(Vs)), I1 => array.any(array.range(I1 + 1, array.len(Vs)), I2 =>
                          array.any(array.range(I2 + 1, array.len(Vs)), I3 => array.any(array.range(I3 + 1, array.len(Vs)), I4 =>
                              v3.dot(v3.cross(v3.sub(array.at(Vs, I2), array.at(Vs, I1)), v3.sub(array.at(Vs, I3), array.at(Vs, I1))),
                                     v3.sub(array.at(Vs, I4), array.at(Vs, I1))) \== 0.0)))) ),
                    Plane(_, _) => true,
                    Heightfield(Nx, Nz, Cell, Hs) => ( 2 =< Nx and 2 =< Nz and Nx * Nz =< limit.max_heightfield_cells and 0.01 =< Cell and Cell =< 10.0
                    and array.len(Hs) == Nx * Nz
                    and array.all(Hs, Hh => (f64.finite(Hh) and f64.abs(Hh) =< limit.max_radius)) ) ]),
              Err(C) => (\+ case(shape(A),
                  [ Sphere(R) => (limit.min_radius =< R and R =< limit.max_radius),
                    Capsule(Pa, Pb, R) => (Pa \== Pb and (limit.min_radius =< R and R =< limit.max_radius)),
                    Box(H) => ((limit.min_radius =< x(H) and x(H) =< limit.max_radius) and (limit.min_radius =< y(H) and y(H) =< limit.max_radius) and (limit.min_radius =< z(H) and z(H) =< limit.max_radius)),
                    Cylinder(R, Hh) => ((limit.min_radius =< R and R =< limit.max_radius) and Hh >= 0.0),
                    Prism(Vs, Y0, Y1) => ( 3 =< array.len(Vs) and array.len(Vs) =< 32 and (\+ array.has_repeat(Vs)) and Y0 < Y1
                    and array.all(array.range(0, array.len(Vs)), K => ( Pa is array.at(Vs, K),
                          Pb is array.at(Vs, ( K + 1 == array.len(Vs) -> 0 ; K + 1 )),
                          Pc is array.at(Vs, ( K + 2 =< array.len(Vs) - 1 -> K + 2 ; K + 2 - array.len(Vs) )),
                          ((y(Pb) - y(Pa)) * (x(Pc) - x(Pb))) - ((x(Pb) - x(Pa)) * (y(Pc) - y(Pb))) > 1.0e-12 ))
                    ),
                    Ellipsoid(Rs) => ((limit.min_radius =< x(Rs) and x(Rs) =< limit.max_radius) and (limit.min_radius =< y(Rs) and y(Rs) =< limit.max_radius) and (limit.min_radius =< z(Rs) and z(Rs) =< limit.max_radius)),
                    ConvexHull(Vs) => ( 4 =< array.len(Vs) and array.len(Vs) =< 32 and (\+ array.has_repeat(Vs))
                    and array.all(Vs, V => ((f64.finite(x(V)) and f64.abs(x(V)) =< limit.max_radius) and (f64.finite(y(V)) and f64.abs(y(V)) =< limit.max_radius) and (f64.finite(z(V)) and f64.abs(z(V)) =< limit.max_radius)))
                    and array.any(array.range(0, array.len(Vs)), I1 => array.any(array.range(I1 + 1, array.len(Vs)), I2 =>
                          array.any(array.range(I2 + 1, array.len(Vs)), I3 => array.any(array.range(I3 + 1, array.len(Vs)), I4 =>
                              v3.dot(v3.cross(v3.sub(array.at(Vs, I2), array.at(Vs, I1)), v3.sub(array.at(Vs, I3), array.at(Vs, I1))),
                                     v3.sub(array.at(Vs, I4), array.at(Vs, I1))) \== 0.0)))) ),
                    Plane(_, _) => true,
                    Heightfield(Nx, Nz, Cell, Hs) => ( 2 =< Nx and 2 =< Nz and Nx * Nz =< limit.max_heightfield_cells and 0.01 =< Cell and Cell =< 10.0
                    and array.len(Hs) == Nx * Nz
                    and array.all(Hs, Hh => (f64.finite(Hh) and f64.abs(Hh) =< limit.max_radius)) ) ])) and (C == "physics.collider_invalid_shape" or C == "physics.degenerate_capsule") ]))))).
evidence := sampled(gen.ShapePayload, 10000).
```

#### AC-PHY-006.2 — Planes require static owners

- **Criterion:** A `Plane` on a `Dynamic` or `Kinematic` owner is rejected with `err:physics.plane_requires_static` in 100% of cases.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(S, app_state, all(A, collider_add_args, all(Rp, replica_id,
        holds(project.exists(S, project(A)) and project.open.exists(S, project(A)) and document.stored.exists(S, project(A), document(A))
              and asset.exists(S, document(A), asset(A)) and collider.owner_in_asset(S, document(A), asset(A), owner(A))
              and case(shape(A), [ Plane(_, _) => true, _ => false ])
              and collider.plane_not_static(S, document(A), asset(A), owner(A), shape(A)))
        => holds(cmd:physics.collider_add(project(A), document(A), asset(A), owner(A), shape(A), local(A), role(A), material(A), layer(A), mask(A), Rp, S) == Err("physics.plane_requires_static"))))).
evidence := universal.
```

#### AC-PHY-006.3 — Collider placements have unit scale

- **Criterion:** Over 10,000 random placements with a scale component drawn from `{0.5, 1.0, 2.0, −1.0}` (all three axes), a build is accepted exactly
  when every scale component is `1.0`, and a refused build gives `err:physics.collider_invalid_shape` with `path` `local`. A sphere of
  radius `r` placed with unit scale has the bounding interval of §3.1 for radius `r`.
- **Verification:** property — random placements against the rule.
- **Class:** exact

```formal
statement := all(I, build_input,
        holds(array.len(nodes(I)) == 1 and array.len(colliders(array.at(nodes(I), 0))) == 1)
        => holds(case(build_sim(I), [ Ok(_) => true, Err(_) => false ])
                 == (x(scale(local(array.at(colliders(array.at(nodes(I), 0)), 0)))) == 1.0 and y(scale(local(array.at(colliders(array.at(nodes(I), 0)), 0)))) == 1.0 and z(scale(local(array.at(colliders(array.at(nodes(I), 0)), 0)))) == 1.0)))
    & all(I, build_input,
        holds(array.len(nodes(I)) == 1 and array.len(colliders(array.at(nodes(I), 0))) == 1
              and (\+ (x(scale(local(array.at(colliders(array.at(nodes(I), 0)), 0)))) == 1.0 and y(scale(local(array.at(colliders(array.at(nodes(I), 0)), 0)))) == 1.0 and z(scale(local(array.at(colliders(array.at(nodes(I), 0)), 0)))) == 1.0)))
        => holds(case(build_sim(I),
            [ Err(ColliderInvalidShape(Pa)) => array.at(Pa, array.len(Pa) - 1) == Field("local"),
              _ => false ])))
    & all(I, build_input,
        holds(array.len(nodes(I)) == 1 and array.len(colliders(array.at(nodes(I), 0))) == 1
              and case(shape(array.at(colliders(array.at(nodes(I), 0)), 0)), [ Sphere(_) => true, _ => false ])
              and scale(local(array.at(colliders(array.at(nodes(I), 0)), 0))) == v3.make(1.0, 1.0, 1.0))
        => holds(case(build_sim(I),
            [ Ok(S) => case(shape(array.at(colliders(array.at(nodes(I), 0)), 0)),
                  [ Sphere(R) => collider.box_of(S, collider.margin_of(S), 0)
                                 == Some(collider.centred_box(translation(collider.world(S, 0)), v3.make(R + collider.margin_of(S), R + collider.margin_of(S), R + collider.margin_of(S)))),
                    _ => false ]),
              Err(_) => false ]))).
evidence := [sampled(gen.ColliderPlacement, 10000), sampled(gen.ColliderPlacement, 10000), universal].
```

### REQ-PHY-007 — Pair rules, layers and triggers

- **Statement:** Two colliders form a candidate pair exactly when the layer, mask, body, static and joint rules of `colliders.md` §2 hold.
  Triggers produce events and no response.
- **Priority:** must

#### AC-PHY-007.1 — Candidate pairs agree with the rule table

- **Criterion:** Over every pair of colliders in a set of 64 colliders with all combinations of owner kinds and layer and mask values drawn from
  the 4-bit set, the candidate relation equals the rule relation of `colliders.md` §2. Exhaustive over the owner-kind and layer-pair space; 100%.
- **Verification:** exhaustive — all combinations of the enumerated kinds and masks.
- **Class:** exact
- **Formal:** ? The candidate side is settled (membership in `collider.broad_pairs(S)` for a set whose colliders pairwise overlap, against `collider.contact_pair(S, I, J)` of `colliders.md:599-607`), but the set the criterion ranges over is not determined by the text: "a set of 64 colliders with all combinations of owner kinds and layer and mask values drawn from the 4-bit set" does not state the number of owner kinds nor which of the layer and mask combinations the 64 colliders take (every combination of a 4-bit layer and a 4-bit mask alone is 256 pairs of values, and the product with the owner kinds is larger than 64), and `exhaustive` needs a finite type that the text does not name. No other spec text fixes it (`colliders.md` section 2 states the rule table, not a test fixture). Readings: (a) 64 = 4 owner kinds times 16 layer values with one fixed mask; (b) 64 colliders drawn from the product of owner kinds, layers and masks, every pair of them checked. Recommendation: (a) if the owner confirms the four owner kinds; the block then ranges over a finite type `pair(owner_kind, u32)` with `exhaustive`. Reversible: the block only; it needs the owner's choice of fixture.

#### AC-PHY-007.2 — A trigger reports entry and exit once and gives no response

- **Criterion:** A dynamic sphere passing through a trigger box enters once and leaves once: exactly one `TriggerEntered` and one `TriggerLeft`
  event, and the sphere's velocity is unchanged by the trigger (equal to a run without the trigger, bit for bit).
- **Verification:** integration — scene run with and without the trigger.
- **Class:** exact

```test
kind := integration.
given := [scene(dynamic_sphere, trigger_box(role(Trigger())), sphere_passes_through(trigger_box))].
do := [solver.run_steps(Table, Keys, State, Steps, sim.no_input_map), solver.run_steps(Table, Keys, state_without_trigger, Steps, sim.no_input_map)].
expect := [array.count(events_with_trigger, E => case(E, [ TriggerEntered(_, _, _) => true, _ => false ])) == 1, array.count(events_with_trigger, E => case(E, [ TriggerLeft(_, _, _) => true, _ => false ])) == 1, velocity(sphere_with_trigger) == velocity(sphere_without_trigger)].
```

#### AC-PHY-007.3 — Trigger overlap is hashed

- **Criterion:** Two runs that differ only in whether a trigger overlaps a body at a step produce different `state_hash` values at that step, 100% of cases over 200 random scenes, and equal values when the overlap sets are equal.
- **Verification:** unit.
- **Class:** exact

```formal
statement := all(P, pair(sim_state, sim_state),
        holds(sim_state.with_trigger_overlaps(fst(P), []) == sim_state.with_trigger_overlaps(snd(P), []))
        => ((holds(trigger_overlaps(fst(P)) \== trigger_overlaps(snd(P))) => holds(enc.state_hash(fst(P)) \== enc.state_hash(snd(P))))
            & (holds(trigger_overlaps(fst(P)) == trigger_overlaps(snd(P))) => holds(enc.state_hash(fst(P)) == enc.state_hash(snd(P)))))).
evidence := sampled(gen.SimStatePair, 200).
```

#### AC-PHY-007.4 — A pinned particle on a Static plane is not admitted

- **Criterion:** A chain particle with `inv_mass = 0` (pinned) placed on a `Static` `Plane` produces no candidate pair and no manifold, so the
  pinned particle stays at its build position bit for bit for 300 steps, every state field is finite, and `degenerate_projections` stays 0.
- **Verification:** integration — scene run.
- **Class:** exact

```test
kind := integration.
given := [scene(chain_particle(inv_mass(0.0)), static_plane)].
do := [collider.broad_pairs(State0), collider.manifolds(State0), solver.run_steps(Table, Keys, State0, 300, sim.no_input_map)].
expect := [collider.broad_pairs(State0) == [], collider.manifolds(State0) == Ok([]), position(array.at(particles(State300), 0)) == position(array.at(particles(State0), 0)), solver.state_finite(State300), degenerate_projections(diagnostics(State300)) == 0].
```

#### AC-PHY-007.5 — A trigger entry is reported at the boundary its overlap first holds

- **Criterion:** For 1000 random crossings of a dynamic sphere through a trigger box, the `TriggerEntered` event has `step = n+1` where `n+1` is
  the first boundary at which the separation `s < 0` holds on the poses at the end of step `n` (recomputed from the recorded states by an
  independent evaluation), and `TriggerLeft` has the first later boundary at which it does not hold. No other trigger event occurs.
- **Verification:** property — independent recomputation of the trigger pass (`solver.md` §1 step 5c).
- **Class:** exact

```formal
statement := all(X, pair(sim_session, pair(pair(u32, u32), pair(body_ref, u64))),
        holds(( S is fst(X), Tr is fst(fst(snd(X))), Cb is snd(fst(snd(X))), Br is fst(snd(snd(X))), Steps is snd(snd(snd(X))),
                case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Steps, sim.no_input_map),
                    [ Ok(R) => array.filter(E => case(E, [ TriggerEntered(_, _, _) => true, TriggerLeft(_, _, _) => true, _ => false ]), snd(R))
                               == ( array.len(array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => fst(collider.separation(fst(R2), Tr, Cb)) < 0.0, Err(_) => false ]), array.range(1, Steps + 1))) == 0 -> []
                                  ; array.len(array.filter(Bq => Bq > array.at(array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => fst(collider.separation(fst(R2), Tr, Cb)) < 0.0, Err(_) => false ]), array.range(1, Steps + 1)), 0), array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => (\+ (fst(collider.separation(fst(R2), Tr, Cb)) < 0.0)), Err(_) => false ]), array.range(1, Steps + 1)))) == 0 -> [ TriggerEntered(Tr, Br, array.at(array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => fst(collider.separation(fst(R2), Tr, Cb)) < 0.0, Err(_) => false ]), array.range(1, Steps + 1)), 0)) ]
                                  ; [ TriggerEntered(Tr, Br, array.at(array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => fst(collider.separation(fst(R2), Tr, Cb)) < 0.0, Err(_) => false ]), array.range(1, Steps + 1)), 0)), TriggerLeft(Tr, Br, array.at(array.filter(Bq => Bq > array.at(array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => fst(collider.separation(fst(R2), Tr, Cb)) < 0.0, Err(_) => false ]), array.range(1, Steps + 1)), 0), array.filter(Bq => case(solver.run_steps(bodies(S), constraint_keys(S), state(S), Bq, sim.no_input_map), [ Ok(R2) => (\+ (fst(collider.separation(fst(R2), Tr, Cb)) < 0.0)), Err(_) => false ]), array.range(1, Steps + 1))), 0)) ] ),
                      Err(_) => false ]) ))).
evidence := sampled(gen.TriggerCrossing, 1000).
```

### REQ-PHY-008 — The broad phase is deterministic sweep and prune

- **Statement:** The broad phase reports exactly the pairs whose bounding intervals overlap on all three axes, in the order of `colliders.md` §3.2,
  independent of the order in which colliders were supplied.
- **Priority:** must

#### AC-PHY-008.1 — The sweep equals brute force

- **Criterion:** For 1000 random scenes of up to 300 colliders, the sweep's pair list equals the list of pairs found by an all-pairs overlap
  test, element for element. 100% equal.
- **Verification:** property — random scenes, reference all-pairs test.
- **Class:** exact

```formal
statement := all(S, sim_state,
        holds(array.len(colliders(S)) =< 300)
        => holds(collider.broad_pairs(S)
                 == array.filter(collider.admitted(S), array.filter(Q => ( collider.is_plane(array.at(colliders(S), fst(Q))) or collider.is_plane(array.at(colliders(S), snd(Q)))
               or case(collider.box_of(S, collider.margin_of(S), fst(Q)),
                    [ Some(Ba) => case(collider.box_of(S, collider.margin_of(S), snd(Q)),
                          [ Some(Bb) => (x(fst(Ba)) =< x(snd(Bb)) and x(fst(Bb)) =< x(snd(Ba))
                                         and y(fst(Ba)) =< y(snd(Bb)) and y(fst(Bb)) =< y(snd(Ba))
                                         and z(fst(Ba)) =< z(snd(Bb)) and z(fst(Bb)) =< z(snd(Ba))),
                            None() => false ]),
                      None() => false ]) ), array.fold(collider.cat_pairs, [], array.map(I => array.map(J => pair(I, J), array.range(I + 1, array.len(colliders(S)))), array.range(0, array.len(colliders(S))))))))).
evidence := sampled(gen.SceneState, 1000).
```

#### AC-PHY-008.2 — Input order does not change the pair list

- **Criterion:** For 100 random permutations of the collider input list (with ids fixed), the output pair list is identical.
- **Verification:** property — permutations of the input.
- **Class:** exact

```formal
statement := all(C, pair(build_input, build_input),
        holds(build.permutation_of(fst(C), snd(C)))
        => holds(case(build_sim(fst(C)),
            [ Ok(S1) => case(build_sim(snd(C)),
                  [ Ok(S2) => collider.broad_pairs(S1) == collider.broad_pairs(S2), Err(_) => false ]),
              Err(_) => true ]))).
evidence := sampled(gen.PermutedBuildInput, 100).
```

### REQ-PHY-009 — The narrow phase is analytic for spheres and capsules and GJK/EPA otherwise

- **Statement:** Sphere and capsule pairs use the analytic separations of `colliders.md` §4.1. All other convex pairs use GJK and EPA
  (`colliders.md` §4.2) with the caps and tolerances stated there.
- **Priority:** must

#### AC-PHY-009.1 — Analytic separations match a sampled reference

- **Criterion:** For 10,000 random sphere and capsule pairs, the analytic separation matches the reference distance (minimum over a dense
  sampling of both segments refined by ternary search, `1e-12` m) within `1e-9` m.
- **Verification:** numerical — compare against the reference.
- **Class:** approximate (absolute tolerance `1e-9` m)

```formal
statement := all(X, pair(pair(transform, collider_shape), pair(transform, collider_shape)),
        holds((
                ( (collider.is_round(snd(fst(X))) and collider.is_round(snd(snd(X))))
                  -> f64.abs(fst(collider.convex_sep(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X)))) - narrow.reference_separation(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X)))) =< 1.0e-9
                  ; true ) ))).
evidence := sampled(gen.SphereCapsulePair, 10000).
```

#### AC-PHY-009.2 — GJK and EPA agree with the separating-axis reference for boxes

- **Criterion:** For 10,000 random overlapping pairs of oriented boxes, the EPA depth matches the separating-axis (SAT) minimum-overlap depth within
  `1e-6` m, and the EPA normal matches the SAT axis within `1e-6` rad.
- **Verification:** numerical — SAT reference implementation in the test code.
- **Class:** approximate (tolerances as stated)

```formal
statement := all(X, pair(pair(transform, collider_shape), pair(transform, collider_shape)),
        holds((
                f64.abs((0.0 - fst(narrow.gjk_epa(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X))))) - fst(narrow.sat_min_overlap(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X))))) =< 1.0e-6
                and f64.acos(v3.dot(snd(narrow.gjk_epa(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X)))), snd(narrow.sat_min_overlap(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X)))))) =< 1.0e-6 ))).
evidence := sampled(gen.OverlappingBoxPair, 10000).
```

#### AC-PHY-009.3 — Caps are enforced and reported

- **Criterion:** No GJK run exceeds `GJK_MAX_ITER` and no EPA run exceeds `EPA_MAX_ITER` iterations, and `penetration_clipped` increments exactly
  when the EPA cap is reached before convergence, in 100% of runs over 10,000 random pairs.
- **Verification:** unit — instrumented run.
- **Class:** exact

```formal
statement := all(X, pair(pair(transform, collider_shape), pair(transform, collider_shape)),
        holds(narrow.gjk_iterations(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X))) =< limit.gjk_max_iter and narrow.epa_iterations(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X))) =< limit.epa_max_iter
              and snd(narrow.gjk_counts(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X)))) == ( narrow.epa_hit_cap(fst(fst(X)), snd(fst(X)), fst(snd(X)), snd(snd(X))) -> 1 ; 0 ))).
evidence := sampled(gen.OverlappingConvexPair, 10000).
```

### REQ-PHY-010 — Contact manifolds have at most four distinct points

- **Statement:** A contact manifold has at most `MAX_CONTACTS_PER_PAIR` points, deduplicated and ordered as `colliders.md` §5.1 states, and
  linearised per substep as `colliders.md` §5.2 states.
- **Priority:** must

#### AC-PHY-010.1 — Manifold size and spacing

- **Criterion:** Over 10,000 random convex pairs in contact, every manifold has between 1 and 4 points and no two points are closer than `1e-6` m.
- **Verification:** property — random contact pairs.
- **Class:** exact

```formal
statement := all(S, sim_state,
        holds(array.all(colliders(S), Cs => (\+ collider.is_plane(Cs)) and (\+ collider.is_heightfield(Cs))))
        => holds(case(collider.manifolds(S),
            [ Ok(Ms) => array.all(Ms, M =>
                  1 =< array.len(points(M)) and array.len(points(M)) =< limit.max_contacts_per_pair
                  and array.all(array.range(0, array.len(points(M))), I =>
                        array.all(array.range(I + 1, array.len(points(M))), J =>
                            v3.distance(position(array.at(points(M), I)), position(array.at(points(M), J))) >= 1.0e-6))),
              Err(_) => false ]))).
evidence := sampled(gen.ContactingConvexPair, 10000).
```

#### AC-PHY-010.2 — A resting box settles to zero separation

- **Criterion:** A box with half extent `0.1` m under gravity resting on a plane has 4 manifold points after 2 s, and every point's separation is
  within `1e-6` m of zero.
- **Verification:** numerical — run the scene.
- **Class:** approximate (tolerance `1e-6` m)

```formal
statement := all(S, sim_session,
        holds(array.len(rigids(state(S))) == 1
              and case(motion(array.at(bodies(bodies(S)), 0)), [ Dynamic() => true, _ => false ])
              and y(position(array.at(rigids(state(S)), 0))) == 0.1
              and array.any(colliders(state(S)), C => case(shape(C), [ Box(H) => H == v3.make(0.1, 0.1, 0.1), _ => false ]))
              and array.any(colliders(state(S)), C => case(shape(C), [ Plane(_, _) => true, _ => false ]))
              and array.any(force_fields(config(state(S))), F => case(F, [ Gravity(_) => true, _ => false ])))
        => holds(case(solver.run_steps(bodies(S), constraint_keys(S), state(S), 2 * step_rate(config(state(S))), sim.no_input_map),
            [ Ok(R) => case(collider.manifolds(fst(R)),
                  [ Ok(Ms) => array.len(array.fold(collider.cat_points, [], array.map(M => points(M), Ms))) == 4
                              and array.all(array.fold(collider.cat_points, [], array.map(M => points(M), Ms)), P => f64.abs(separation(P)) =< 1.0e-6),
                    Err(_) => false ]),
              Err(_) => false ]))).
evidence := universal.
```

#### AC-PHY-010.5 — Worked two-box contact manifold

- **Criterion:** For the two boxes of `colliders.md` §5.1 (A centred at `(0, 0.95, 0)`, B centred at the origin, both with half extents
  `(0.5, 0.5, 0.5)`), the manifold is exactly `[(0.5, 0.475, 0.5), (0.5, 0.475, −0.5), (−0.5, 0.475, 0.5)]` with normal
  `(0, 1, 0)`, and the first point is the deepest point `p0`.
- **Verification:** numerical — one step of the pair.
- **Class:** exact

```formal
statement := holds(array.map(Pt => fst(Pt), collider.points_of(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), snd(collider.convex_sep(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))))) == [v3.make(0.5, 0.475, 0.5), v3.make(0.5, 0.475, -0.5), v3.make(-0.5, 0.475, 0.5)]
        and snd(collider.convex_sep(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)))) == v3.make(0.0, 1.0, 0.0)
        and fst(array.at(collider.points_of(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), snd(collider.convex_sep(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5))))), 0)) == v3.scale(v3.add(collider.support(Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), snd(collider.convex_sep(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5))))), collider.support(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), v3.neg(snd(collider.convex_sep(Transform(v3.make(0.0, 0.95, 0.0), quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5)), Transform(v3.zero, quat.identity, v3.make(1.0, 1.0, 1.0)), Box(v3.make(0.5, 0.5, 0.5))))))), 0.5)).
evidence := concrete.
```

#### AC-PHY-010.3 — Resting normal impulse equals weight

- **Criterion:** A box at rest on a static plane for 1 s under gravity `g` has the sum of `normal_impulse` over its contacts per step equal to `m |g| / step_rate` within a relative `1e-6`, from the step where it settles.
- **Verification:** numerical.
- **Class:** approximate (relative tolerance `1e-6`)

```formal
statement := all(S, sim_session,
        holds(array.len(rigids(state(S))) == 1
              and case(motion(array.at(bodies(bodies(S)), 0)), [ Dynamic() => true, _ => false ])
              and velocity(array.at(rigids(state(S)), 0)) == v3.zero
              and angular_velocity(array.at(rigids(state(S)), 0)) == v3.zero
              and array.len(force_fields(config(state(S)))) == 1
              and case(array.at(force_fields(config(state(S))), 0), [ Gravity(_) => true, _ => false ])
              and array.any(colliders(state(S)), C => case(shape(C), [ Box(H) => y(position(array.at(rigids(state(S)), 0))) == y(H), _ => false ]))
              and array.any(colliders(state(S)), C => case(shape(C), [ Plane(Nn, Of) => Nn == v3.make(0.0, 1.0, 0.0) and Of == 0.0, _ => false ])))
        => holds(case(solver.run_steps(bodies(S), constraint_keys(S), state(S), 1 * step_rate(config(state(S))), sim.no_input_map),
            [ Ok(R) => array.all(array.range(1, step_rate(config(state(S))) + 1), K =>
                  f64.abs(array.fold(solver.fadd, 0.0, array.map(E => case(E, [ Contact(_, _, _, _, Ni) => Ni, _ => 0.0 ]), array.filter(E => case(E, [ Contact(_, _, St, _, _) => St == K, _ => false ]), snd(R)))) - ((sim.body_mass(bodies(S), Rigid(0)) * case(array.at(force_fields(config(state(S))), 0), [ Gravity(Ac) => solver.length(Ac), _ => 0.0 ])) / f64.of_int(step_rate(config(state(S)))))) =< 1.0e-6 * ((sim.body_mass(bodies(S), Rigid(0)) * case(array.at(force_fields(config(state(S))), 0), [ Gravity(Ac) => solver.length(Ac), _ => 0.0 ])) / f64.of_int(step_rate(config(state(S)))))),
              Err(_) => false ]))).
evidence := universal.
```

#### AC-PHY-010.4 — Manifold per shape

- **Criterion:** A `Box` or `Prism` against a `Static` `Plane` produces at most four manifold points, taken from its four lowest vertices by the rule of `colliders.md` §5.1, and a `Sphere` produces exactly one point, 100% of cases over 500 random poses.
- **Verification:** property.
- **Class:** exact

```formal
statement := all(S, sim_state,
        holds(array.len(colliders(S)) == 2
              and case(shape(array.at(colliders(S), 1)), [ Plane(_, _) => true, _ => false ])
              and fst(collider.separation(S, 0, 1)) < collider.margin_of(S))
        => holds(case(collider.pair_manifold(S, 0, 1),
            [ [ M ] => case(shape(array.at(colliders(S), 0)),
                  [ Box(H) => array.len(points(M)) =< 4
                              and array.map(separation, points(M))
                                  == array.take(array.sort(array.map(snd, array.map(collider.vertex_candidate(collider.world(S, 0), shape(array.at(colliders(S), 0)), collider.world(S, 1), shape(array.at(colliders(S), 1)), snd(collider.separation(S, 0, 1))), collider.to_world_all(collider.world(S, 0), collider.box_corners(H))))), 4),
                    Prism(Vs, Y0, Y1) => array.len(points(M)) =< 4
                              and array.map(separation, points(M))
                                  == array.take(array.sort(array.map(snd, array.map(collider.vertex_candidate(collider.world(S, 0), shape(array.at(colliders(S), 0)), collider.world(S, 1), shape(array.at(colliders(S), 1)), snd(collider.separation(S, 0, 1))), collider.to_world_all(collider.world(S, 0), collider.prism_interleaved(Vs, Y0, Y1))))), 4),
                    Sphere(_) => array.len(points(M)) == 1,
                    _ => true ]),
              _ => false ]))).
evidence := sampled(gen.BodyPlanePose, 500).
```
