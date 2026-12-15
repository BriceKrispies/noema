# Ledger WG-6755: the physics step restated as blocks (`solver.sim_step`)

The blocks are in `spec/physics/solver.md` section 12, `colliders.md` section 10, `forces-fields.md` section 10 and
`constraints.md` section 8. The rows are reversible readings taken where the prose is silent (the literal reading); each can
be changed by editing the block that states it. The questions at the end are the points left as named holes.

## Readings taken

| # | Point | Reading | Source |
|---|---|---|---|
| S1 | The argument `I` of the ADR-1165 accessors | The integer index of the table entry, `body.index(Table, B)` of a `BodyRef` `B`; every read goes through a wrapper of `solver.body_params` (`rigid_mass`, `gravity_scale_of`, ...), so the argument is stated once. A driven particle is recognised by `body.driven` as well as by its driver target. The type of the table is `body_table` (WG-6756 defines it). | ADR-1165; solver.md section 12.1 |
| S2 | `ApplyForce` | Appends an `AppliedForce` at the end of `applied`, with the given step count. | sim-state.md section 3; solver.md section 1 step 1 |
| S3 | The point of an impulse | `at` is a world point; the arm is `at - position`. | sim-state.md `SimInput::ApplyImpulse` |
| S4 | The inverse inertia in world space | `rotate(q, diag * rotate(conj q, v))`. | solver.md section 2 |
| S5 | A collider as the target of a rigid body | The body pose is `transform o local^-1`, for unit scale. | bodies.md section 3.4 |
| S6 | Velocity of a kinematic or driven body | Zero when the pose is unchanged, else the pose change over `step_time`; a driven root is recognised by its membership in `driver_targets`. | bodies.md sections 3.2, 3.4 |
| S7 | `max` and `min` on `f64` | Exact comparison; a tie returns the first operand (`solver.fmax`, `solver.fmin`). | solver.md section 5.1 |
| S8 | The water source term | Once per collider of a non-static body, `eta += h * kappa * max(0, v_y)` with `kappa = 1.0`, for each cell whose centre is inside the XZ extent of the collider box, when the box bottom is below the surface of the cell under the body centre. | models.md section 8 |
| S9 | `s_k(j)` | Linearised with the step-start arms and `x_start`; `Delta theta` is `bodies.rotation_vector(q * conj(q_start))`. | colliders.md section 5.2 |
| S10 | The arm in the rotational part and the friction displacement | Rotated by `q * conj(q_start)`. | solver.md section 5.1 |
| S11 | Restitution point | The first (deepest) point of the manifold. | solver.md section 5.3 |
| S12 | Constraint damping | Direction `n` from `p_a - p_b` at the current positions; effective inverse masses `w` along `n` with the rotational term; point velocity `v + omega x r`; a zero length is not damped. | constraints.md sections 3.1, 5 |
| S13 | Orientation renormalisation | After every iteration, for every rigid body with `inv_mass > 0`. | solver.md section 2 |
| S14 | Trigger pass | A direct test of every pair (the sweep only prunes), end-of-step poses; a body with several overlapping colliders gives one pair; particles are sphere proxies; the set is sorted by `(collider, body)`, `Rigid` before `Particle`. | colliders.md section 2 rule 5 |
| S15 | Event order and step | `Contact` events, then trigger events, then `ConstraintBroken`; every event has `step = n + 1`; `normal_impulse` is the sum over substeps and points of the multipliers, divided by `h`. | sim-state.md section 3; solver.md section 1 step 5c |
| S16 | `max_force` | Reset to zero at the start of the step; per substep it becomes the larger of itself and `|lambda| / h^2`. | sim-state.md section 2 |
| F1 | The applied-force sum | A left fold of `v3.add` from the zero vector. | forces-fields.md section 3 |
| F2 | Drag area of a particle | `math.pi * (r * r)`. | forces-fields.md section 4 |
| F3 | Wind in a vegetation cell | The sum of every `Wind` field, zero if none, at the cell centre with `y = 0`, bounds ignored. | models.md section 7 |
| F4 | Blade clamp | `v - dhat * (v . dhat)`. | models.md section 7 |
| C1 | Result of a degenerate distance or dihedral | `option`: `None()` skips the projection (counted as degenerate). | constraints.md sections 3, 6 |
| C2 | A rigid displacement | The linear part uses `inv_mass`; the generalised `w` is used only in the denominator. | constraints.md section 2 |
| K1 | The rotation matrix | Columns are `rotate(q, e_k)`. | colliders.md section 3 |
| K2 | A collider that follows a particle | Identity rotation; the world transform is `(x + t_local, q_local)`. | colliders.md section 2 |
| K3 | The Cylinder box | Literal; a tilted cylinder can be missed (a possible spec defect). | colliders.md section 3 |
| K4 | Prism support ties | By vertex index, `y_min` before `y_max`. | colliders.md section 4.2 |
| K5 | Ellipsoid product order | As the support text reads, component by component. | colliders.md section 4.2 |
| K9 | Adjacent bodies | A Hinge, Ball or ConeTwist constraint that names both bodies. | colliders.md section 2 rule 4 |
| K10 | Plane pairs | Merged into the sweep pairs before the final `(i, j)` sort. | colliders.md section 3.2 |
| K11 | Plane or heightfield pairs | The plane or heightfield is always side `b`. | colliders.md section 4.1 |
| K12 | Plane normal and separation | The normal is the world normal; the separation is computed in plane-local space. | colliders.md section 4.1 |
| K13 | Separation of a point | `n . (qA - qB)`. | colliders.md section 5.1 |
| K14 | "within 1e-6" | `<=`. | colliders.md section 5.1 |
| S17 | Friction displacement sharing | The displacement `Delta` is split by `Delta / (w_a + w_b)`, side a by `w_a`, side b by `-w_b`; `w_a + w_b = 0` changes nothing. | solver.md section 12.9, ADR-1167 decision 6 |
| S18 | Tunnel threshold | The collider thickness replaces the radius of the earlier text (section 9.1); particles use `2 * radius`; a rigid body uses the minimum over its solid colliders. | solver.md sections 6 and 9.1, ADR-1167 decision 8 |
| C3 | Hinge basis | Computed once per projection from the build rotation and the current orientations, not per iteration. | constraints.md section 9 |
| C4 | Cone-twist `D` order | The cone-twist reads the swing axes in the order of the authored basis; the hinge reads its own. | constraints.md section 9 |
| C5 | AngularLimit axis | Taken in the reference frame when a reference body is named, else in world space (`rot_inequality1`). | constraints.md section 9 |
| G1 | GJK with a zero search direction | Counted as one degenerate projection; the simplex is completed by the six fixed directions and EPA runs; a flat difference gives separation 0 and the centre-difference normal. | colliders.md section 10.5, ADR-1167 decision 3 |
| H1 | Heightfield support ties | The first of the six points of `H_t` with the largest dot product. | colliders.md section 10.6, ADR-1167 decision 4 |

## Questions for the coordinator

| # | Hole | What is missing | Options | Recommendation |
|---|---|---|---|---|
| Q1 | `forces.interpolate` | The 4-linear interpolation of the gust noise: the form of the lerp and the order of combination are not stated (they change the bits). | (a) nested lerp `a + (b - a) * u` over x, y, z, t in that order; (b) weighted sum of the 16 corner products. | (a) |
| Q2 | `constraint.project_rotational` | The rotational gradient and generalised `w` of the rotation-only projections (Hinge alignment and limit, AngularLimit, ConeTwist swing and twist) are not stated. | Write the Jacobian rows in constraints.md; or restate from the cited XPBD paper with the formulas in the spec. | State the formulas in constraints.md section 2 for rotations. |
| Q3 | `narrow.capsule_pair`, `narrow.gjk_epa` | The closest points of capsules (Ericson) and GJK and EPA are cited, not stated; tolerances, iteration caps and where a zero direction counts as a degenerate projection are not given. | Restate the algorithms in colliders.md with caps and tolerances; or pin a reference implementation as a differential oracle. | Restate with explicit caps. |
| Q4 | `collider.heightfield_manifolds` | The frame of the XZ candidate test (world box against the heightfield frame when the heightfield is rotated) and the ordering of its points. | World box; or the heightfield frame. | The heightfield frame. |
| Q5 | `collider.fixed_body_ref` | A `Fixed` collider has no `BodyRef`, though `ContactManifold` and `SimEvent::Contact` carry one. | A reserved ref (a sentinel variant); or `option(body_ref)` in both types. | `option(body_ref)`. |
| Q6 | `solver.friction_apply` | How the friction displacement `Delta` is shared between the two sides and turned into rotation ("through the same `w` weights and arms") is not stated. | Same weights as the normal projection: linear `w_i * Delta`, rotational `I^-1 (r x Delta)`; or linear only. | The first. |
| Q7 | `constraint.damp_other` | Constraint damping names the "constraint direction" only for Distance and Spring; Anchor, Bending, Dihedral, Ball, Hinge, ConeTwist and AngularLimit have none. | Not damped; damp per component of the gradient; remove `damping` from those kinds. | Remove `damping` from the kinds with no direction, or state the component rule. |
| Q8 | `solver.tunnel_risk_added` | The condition that counts a `tunnel_risk` is not stated. | Speed times `h` above the collider thickness; or never counted. | State the condition in solver.md section 9. |
| Q9 | `solver.constraint_sequence` | The projection order of section 3 needs, for each constraint, whether it is authored or generated and its `Id` or build index; `ConstraintState` holds neither. | A key table in the session, like ADR-1165; or fix the build order as the order of the array. | The key table. |
| Q10 | `solver.particle_acceleration`, `solver.particle_drag_damped`, `solver.particle_impulse_velocity` | solver.md section 2 states a particle's acceleration as `F / m`, gravity as `m * g * gravity_scale`, the drag division as `1 + h * c / m` and `ApplyImpulse` as `impulse / m`, but a particle has no mass (ADR-1166) and no text states these in `inv_mass`. The forms differ in the last bit and the bits are hashed. | (a) state the particle formulas in `inv_mass`: `a = F * inv_mass` with gravity entering as the acceleration `g * gravity_scale`, `1 + (h * c) * inv_mass`, `impulse * inv_mass`; (b) derive `m = 1 / inv_mass` (ADR-1166 declines this for the force bound). | (a), written into solver.md section 2 and sim-state.md section 3. |

**Q10 answered (coordinator, 2026-12-12):** option (a), restated in `solver.md` section 12.6b (REQ-PHY-082) and recorded in the follow-up of ADR-1167.

**Q1 to Q9 answered (owner, ADR-1167):** restated as blocks in `forces-fields.md` 10.1, `constraints.md` 9, `colliders.md` 10.5 and 10.6, `solver.md` 3, 9.1 and 12.9, with requirements REQ-PHY-071 to REQ-PHY-082. Two pieces stay named holes:

| Q | Hole | Question | Options | Recommendation |
|---|---|---|---|---|
| Q11 | `collider.hull_thickness` | The smallest width of a `ConvexHull` (the smallest distance between two parallel supporting planes) is not stated as an algorithm, and its exact value needs the hull's face and edge-pair enumeration, whose tie order and tolerance the text does not give. | (a) The minimum over the hull's face planes of the width along the face normal, plus the edge-pair directions `e_i x e_j`, enumerated in index order, ties to the lower index. (b) Faces only (an upper bound, exact for most solids). (c) A hull never counts a tunnel risk. | (a): it is the definition in section 9.1, and the enumeration is the standard rotating-calipers width. Needs the owner's decision because the value feeds the hashed `tunnel_risk` count. |
| Q12 | `constraint.rest_rotation` | The build value `Q0` (the relative rotation of the two bodies when the hinge or cone-twist was built) is used by the projection of constraints.md section 9, but no state field stores it. | (a) A field on the resolved kind (`Hinge` and `ConeTwist` carry `rest: quat`, set at build). (b) A new `ConstraintState` field. (c) Recompute it from the authored basis at every step. | (a): it is part of the constraint's definition, hashed with it and unchanged by the step; needs the owner's decision because it changes the state hash layout. |

**Q11 and Q12 answered (owner, 2026-12-12), option (a) of each:** Q11 `collider.hull_thickness` is the exact minimum width over face widths and edge-pair widths in index order (solver.md 9.1, REQ-PHY-084). Q12 `Q0` is a field `rest` of the resolved `Hinge` and `ConeTwist`, computed at build and hashed with the kind (constraints.md 1, REQ-PHY-083). Source note for Q11: the face / edge-pair characterisation of the minimum width is attributed to Houle and Toussaint, IEEE TPAMI 10(5), 1988 (2D certain; the 3D statement is from memory of that paper and was not checked against its text, so the spec derives it in place instead of relying on it). Row Q11a: the candidate directions are enumerated from vertex indices (all triples, all pairs of pairs), a superset of the hull's faces and edge pairs with the same minimum, so no hull construction is needed; threshold `1e-12` on the cross product length; strict `<` ties.

