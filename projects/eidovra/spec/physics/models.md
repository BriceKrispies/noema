# Behaviour models

Owner: PHY. Requirements: REQ-PHY-026 to REQ-PHY-032. Each model states the body kinds, constraints, forces, parameters
and the observable response that its acceptance criteria measure. The models use only the entities of `bodies.md`,
`colliders.md`, `constraints.md` and `forces-fields.md`; no model adds a solver of its own.

Common rule for particle collisions: every particle of a chain or deformable mesh is a collision proxy, a `Sphere` of its
`radius` (for deformable vertices: `CLOTH_PROXY_RADIUS = 0.005` m, `sim-state.md` §8) owned by its body. Proxies collide with
solid colliders of other bodies (`colliders.md` §2) and with rigid bodies. Particles of the same chain or mesh do not
collide with each other. Their contact uses the particle's inverse mass as `w` (`solver.md` §5.1).

## 1. Wind bending of trees

- **Source.** Trunk and branches come from GRM output as bone chains (`synthesis/grammars/`, `ChainSource::Bones`). Each
  trunk or branch chain is a `BeamChain` whose particles sit at the bone heads; the last particle is the bone tail of the
  last bone.
- **Root.** The base particle of the trunk is `RootSpec::Pinned`, so the tree is anchored to the ground.
- **Material.** Wood preset for authored trees: `density = 600`, `youngs_modulus = 1.0e9`, `damping = 0.5`, friction 0.6 / 0.4,
  restitution 0.1. The default is `PhysicalMaterial::DEFAULT`; the preset is data, not a PHY default.
- **Wind.** `ForceField::Wind` acts on each particle with its radius `r` (`forces-fields.md` §4). Branch radii come from GRM.
- **Response.** Bending compliance (`bodies.md` §6.1) makes the chain deflect and recover. Under a steady wind the chain
  reaches a deflected equilibrium in which drag and elastic restoring forces balance. No sway is introduced by PHY; sway
  comes from the gusts (`forces-fields.md` §3).
- **Elastic recovery.** With the wind removed, the bending and stretch constraints restore the rest shape (§10).

## 2. Grass

Two tiers, chosen per asset by ENV's LOD policy (`performance.md` §3):

| Tier | Representation | Count | Physics |
|---|---|---|---|
| Field | one `FieldKind::Vegetation` cell per patch of blades | unbounded by PHY (limited by `MAX_FIELD_CELLS`) | spring field of `forces-fields.md` §6; blades bend by the sampled `d` |
| Hero | one `ParticleChain` per blade, 3 particles, `RootSpec::Pinned` | at most `MAX_HERO_BLADES = 256` per simulation | distance and bending constraints; wind drag with radius `0.001` m |

- The hero tier is the only per-blade simulation. A hero blade's `bending_compliance` is derived from E and r (bodies.md
  §6.1), with `youngs_modulus = 2.0e9` for grass.
- A field tier is GPU-friendly: its update is a per-cell operation with no neighbour dependency other than the wind and push
  sources, so the same arithmetic runs in a shader for the viewport; the canonical result is the CPU run (ADR-0004,
  `performance.md` §5).

## 3. Hair

- **Kind.** `ParticleChain` per strand, with bending (`bending_compliance` set), `particle_mass = 0.0002` kg,
  `radius = 0.0005` m, which is `MIN_RADIUS` (`sim-state.md` §8). Consequence of this radius: the drag area is `π r² = 7.85e-7` m²,
so the wind drag acceleration of a strand particle is about `2.4e-3 · |v_rel|²` m/s² (`½ · 1.225 · 7.85e-7 / 2e-4`). Wind moves a
strand weakly; the strand's motion comes mainly from its driven root and from contacts.
- **Root.** `RootSpec::Driven { bone: head bone }`: the root follows its `SetDriverTarget` input each step, which carries the head position of the RIG head bone (`bodies.md` §3.4).
  Head motion therefore enters the strand as inertia: a moving root pulls the strand because the non-root particles lag
  under their mass (the solver integrates the free particles in world space).
- **Wind** acts through `ForceField::Wind` per particle.
- **Damping.** Material `damping = 2.0` /s on the strand constraints gives the strand a settling time of the order of the
  damping time constant (AC-PHY-027.2 measures it).

## 4. Bushes responding to a character collider

- **Kind.** Branches of the bush are `BeamChain` bodies (as trees, §1) with a `Pinned` root on a `Static` ground anchor; the
  bush's leaves are not simulated.
- **Character.** The character is one `Kinematic` body whose colliders are `Capsule`s (legs, torso) with `Solid` role. Its
  pose is set by the sandbox `sim.move_collider` input on one of its colliders: that collider lands at the given transform and the
  other colliders are carried with the body (`sim-state.md` §4.2 step 4, `bodies.md` §3.2).
- **Contact.** Branch particles are proxies (§ common rule). When the character passes, contacts push the particles out with
  friction `static_friction` and `dynamic_friction` (`solver.md` §5.2). The branch then recovers by bending elasticity.
- **Recovery.** After the character leaves, the branch returns toward its rest shape; §10 gives the recovery criterion.

## 5. Cloth

- **Kind.** `DeformableMesh` with the node's `Geometry` mesh (GEO `Mesh3`). Edges are distance constraints with
  `alpha_stretch = ℓ_e² / (E t (A_L + A_R))` (`bodies.md` §6.1; `1/(E t)` on a uniform square grid), dihedrals are bending constraints with `alpha_bend = 1/(E t³/12)`.
- **Pins.** `DeformableSpec::pins` holds the attached vertices (for example the top row of a cloak), each a `PinSpec::Vertex`
  that becomes an `Anchor` with `alpha = 0` whose target is the vertex's build position (`sim-state.md` §4.2 step 7). A
  `PinSpec::Point` is refused on a `DeformableMesh`.
- **Mass.** `total_mass` split equally over vertices.
- **Contact.** Vertex proxies with radius `CLOTH_PROXY_RADIUS` collide with solid colliders (a character's capsule).
- **Clothing deformation** (brief section 11) is the resulting vertex positions; REN consumes them through a recording
  (`rendering/pipeline.md`, S1 PoseDeform).

## 6. Flexible tails

- **Kind.** `ParticleChain` with bending, `RootSpec::Driven { bone: base-of-tail bone }`, driven by its `SetDriverTarget` input (the head of the base bone in the RIG pose).
- **Response.** The tail lags behind the body's motion because its free particles are integrated in world space; the
  bending constraint keeps the curvature near its rest value (`constraints.md` §3.6) and damps the swing.
- **Parameters.** Tail radius and length from the GRM tail chain; no extra parameters.

## 7. Displacement field for vegetation at scale

The model is `forces-fields.md` §6. Its observable response: a cell displaced by a collider returns toward the wind target
`d_w` with a damped oscillation of period `2π / sqrt(stiffness)` modulated by damping (AC-PHY-024.2).

## 8. Water height field

- **Kind.** `FieldKind::Water` over the water area (ENV terrain, `environments/`), with `forces-fields.md` §7 as the update.
- **Bodies on water.** For every `Kinematic` or `Dynamic` body with a `Solid` collider whose world AABB minimum Y is below the
  surface height `eta` of the cell under its centre, the source term per substep is
  `eta_cell += h · κ · max(0, v_y)` for every cell whose centre lies inside the body's XZ AABB, with `κ = 1.0` (dimensionless,
  surface displacement per unit vertical speed). This is applied after the velocity update of the body in the same substep.
- **Cell and order.** The cell of a body is the cell containing its centre, `floor((x − origin) / cell_size)` per axis, clamped
  to the grid. The source is applied after the body velocity update and before the field update of the same substep
  (`solver.md` §2 step 2b). Buoyancy and body drag on water are not modelled; this is a stated limit of the model.
- **Impulses.** `FieldPoke` (sandbox, `sim-state.md` §5) is the direct form.
- **Output.** The surface is `eta` per cell; REN draws the water mesh at `y = eta`, and the recorded `eta` frames are the
  water deformation source (`recording-modes.md` §3.2).

## 9. Hanging vines and falling branches

### 9.1 Hanging vines

- **Kind.** `ParticleChain` with bending and gravity, and `RootSpec::Free`. The root particle is attached to an `Anchored` pin
  of the host structure (a trunk or a ceiling) by an authored `Anchor` constraint: body = the root particle
  (`ConstraintRef::Node` with `particle: Some(0)`), target = that pin (`ConstraintRef::Anchor`), and `break_force = 5.0` N
  (`constraints.md` §1, §3.4). `RootSpec::Pinned` is not used, because its pin is unbreakable (`bodies.md` §2).
- **Break.** The attachment breaks at its own `Anchor` by the rule of `constraints.md` §4. A vine pulled off its host breaks at
  that attachment only; the remaining chain falls under gravity and comes to rest on colliders.

### 9.2 Falling branches

- **Kind.** A `Rigid` branch body, with `FromDensity` mass from its branch collider, joined by a `Hinge` with
  `break_force = 50.0` N to an `Anchored` collar body (one `Static` rigid body) placed on the trunk. A `Hinge` endpoint is always a
  rigid body (`constraints.md` §3.3), so a trunk particle cannot be an endpoint. The collar is static and does not follow the
  trunk's bending; this is a stated limit of the model. The break force is the Euclidean norm of the component multipliers over
  `h²` (`constraints.md` §4).
- **Fall.** When the hinge breaks, the branch is free: gravity and wind act on it, contacts with the ground and other
  colliders resolve it, and it comes to rest. The break event `SimEvent::ConstraintBroken` is recorded (`recording-modes.md`).
- **Threshold choice.** Breaking uses the force of the substep multipliers, so a sustained load above the threshold breaks the
  joint within one step.

## 10. Elastic recovery

- **Definition.** Elastic recovery is the return of a deformed chain toward its rest shape after the deforming input is
  removed, driven by the stretch and bending constraints and damped by `material.damping`.
- **Measure.** For a `BeamChain` deflected by a fixed transverse displacement of its tip and then released with no wind, let
  `e(t)` be the RMS particle distance to the rest shape. Recovery means `e(t) <= 0.02 · e(0)` after a finite time. The
  acceptance criterion measures that time (AC-PHY-026.3).
- **No plastic model.** PHY has no plastic deformation; a chain returns to its rest shape. Permanent deformation of authored
  shapes is an authoring operation (`rigging/`, rest pose change), not a simulation result.

## 11. Contact forces and impulses

- **Contact forces** are not stored as forces. The contact force of a point is `λ / h²`, where `λ` is its normal multiplier in the
  substep (`constraints.md` §4). The contact impulse of a step is the sum of `λ_j / h` over its substeps `j`, in N·s;
  `qry:sim.contacts` returns it as `normal_impulse` (`queries.md`, `sim-state.md` §3).
- **Applied impulses** enter as `SimInput::ApplyImpulse` (`sim-state.md` §5) and change velocities directly, once, at the step
  they are applied.
