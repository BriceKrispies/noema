# PHY — Physics and deformation

Owner: PHY. Area code `PHY`, requirement numbers 001 to 999, ADR numbers 0600 to 0649,
crate `eidovra-physics`, command namespaces `physics` and `sim`. Contract basis: `architecture/contracts.md`
(§3 state layers, §7 units and spaces, §8 time, §10 numerics, §12 randomness, §14 jobs). Interfaces to other
owners: `_interfaces.md`.

This document set is the complete specification of the physical representation of Eidovra assets, the
solver that advances it, the interactive sandbox that drives it, and the three ways its results leave the
core: preview, bake and exportable description. Every decision that an implementer would otherwise have to make
is made here, with its rationale in the linked ADR.

## Document map

| File | Contents |
|---|---|
| `index.md` | This file: the subsystem template sections and the glossary terms |
| `dimensionality-units.md` | Simulation dimension (3D), 2.5D justification, 2D-on-XZ authoring variants, units |
| `bodies.md` | `PhysicsBody`, `BodyKind`, body mass rules, particles, chains, deformable meshes, anchored bodies |
| `colliders.md` | `Collider`, `ColliderShape`, filters, broad phase, narrow phase, contact manifolds |
| `constraints.md` | `Constraint`, `ConstraintKind`, XPBD projection formulas, breaking |
| `solver.md` | Step loop, integration, substeps, solver iterations, contacts, friction, restitution, damping, ordering |
| `forces-fields.md` | `PhysicalMaterial`, `ForceField`, wind with seeded gusts, drag, `DisplacementField` |
| `models.md` | The specific models: tree, grass, hair, bush, cloth, tails, vines, falling branches, water |
| `sim-state.md` | `SimConfig`, `SimState`, stepping rules, stability, constants and limits |
| `determinism.md` | Bit-exact boundary, arithmetic rules, state hashing, ordering rules |
| `encoding.md` | Canonical bytes, format versions and decoders of hashed and stored types |
| `sim-jobs.md` | Simulation job lifecycle: start, capture, completion, cancel, failure |
| `recording-modes.md` | `SimRecording`, exact replay, preview / baked / exportable modes, bake output |
| `performance.md` | Scaling laws, LOD tiers, budgets, the inline/job split |
| `commands.md` | `physics.*` and `sim.*` commands with undo and surfaces |
| `queries.md` | `physics.*` and `sim.*` queries |
| `errors.md` | `err:physics.*` and `err:sim.*` codes |
| `requirements-model.md` | REQ/AC for dimensionality, bodies, colliders |
| `requirements-solver.md` | REQ/AC for solver, constraints, contacts, stability, determinism |
| `requirements-models.md` | REQ/AC for forces, the specific models, sandbox, recording, modes, performance |
| `requirements-extensions.md` | REQ/AC for articulated and anchored bodies, jobs, scene build, heightfields, recording persistence |
| `requirements-sandbox.md` | REQ/AC for sandbox identifiers and ticks, field and material defaults, ellipsoid and hull shapes, ConeTwist, canonical encoding |
| `requirements-convergence.md` | REQ/AC for articulated and anchored body compilation, the joint table mapping, wind bounds and run identity (round 3) |
| `sandbox-control.md` | Tick accounting, stable identifiers, per-boundary step index, drag release |
| `invariants.md` | INV-PHY definitions |
| `tests.md` | TEST-PHY definitions with the ACs they verify |
| `tests-r7.md` | TEST-PHY-140 to TEST-PHY-146 (round-7 convergence), with the ACs they verify |
| `tests-r11.md` | TEST-PHY-157 to TEST-PHY-161 (round-11 convergence), with the ACs they verify |
| `references.md` | External facts with URLs |
| `_interfaces.md` | Consumes / Provides / contract issues |

The ADRs for this area are `spec/decisions/ADR-0600.md` to `ADR-0627.md` (ADR-0616 to ADR-0621 added in round 2, ADR-0622 and ADR-0623 in round 4,
ADR-0624 to ADR-0627 in round 11; ADR-0613 is superseded in part by ADR-0616, and the unit of ADR-0616's `now` is fixed by ADR-0624).

## 1. Purpose

PHY defines the physical part of an asset: which nodes move, how they collide, what joins them, what
forces act on them, and how a simulation advances in fixed steps to a state that can be inspected, recorded,
replayed, baked into animation channels, or described to a runtime engine. PHY also defines how the
deformation of a recorded run is applied at render time (REN consumes it).

## 2. Scope

In scope:

- Physical data attached to nodes: `PhysicsBody` (component key `PhysicsBody`), `Collider` (key `Colliders`),
  `Constraint` (key `Constraints`), `PhysicalMaterial`.
- Simulation dimension, units and the 2.5D rule for authored colliders.
- The solver (XPBD), the integration and timestep rules, the collision pipeline.
- Forces: gravity, wind (seeded gusts), drag, impulses and forces applied through the sandbox.
- Displacement fields for vegetation and water.
- The specific behaviour models listed in brief section 11, with their parameters.
- The sandbox commands and queries, recording, replay, bake, and the exportable description.
- Determinism, performance scaling and limits for every PHY structure.

Out of scope (owned elsewhere): the node tree and component storage (DATA), the skeleton, bones, joint limits
and sockets that PHY reads (RIG), the animation channel model that baked keys are inserted into (ANI), the
render pipeline that draws the deformation (REN), the export package format (EXP), the scene and terrain
objects that host simulations (ENV), the viewport controls (UI), and the persistence of undo (PER).

## 3. Responsibilities

- Define every PHY type, command, query and error code, with Rust types and exact field semantics.
- Define one solver for every body kind (XPBD) and the exact order of operations within a step.
- Define the determinism boundary and the state hash that proves it.
- Define the resource limits that keep simulations bounded.
- Define the three result modes and the data each produces.

## 4. Explicit non-responsibilities

- PHY does not draw anything. Pixel output of deformation is REN's job; PHY supplies recorded positions.
- PHY does not evaluate skeleton poses or IK (RIG). It reads the rest pose and the pose it is given.
- PHY does not insert keys into clips. It produces `BakedChannels`; ANI and EDIT perform the insertion (see
  `recording-modes.md` §4).
- PHY does not persist simulation runs. Recordings are derived data (contracts §3.1); they are cached by
  content hash and reproduced by replay.
- PHY does not perform continuous collision detection against meshes of arbitrary topology. Mesh-versus-mesh
  contact is out of scope; contacts use the primitive shapes of `colliders.md`.
- PHY does not model fluids beyond the water height field of `models.md` §8.

## 5. Dependencies

Listed in `_interfaces.md`. Summary: GEO (`Vec3`, `Quat`, `Transform`, `Aabb3`, `Polyline`, `Mesh3`), DATA
(node and component storage, `ContentHash`, reference rules), RIG (`Skeleton`, `Bone`, `JointLimit`, `Pose`),
ANI (channel targets), ENV (scene hosting), ARCH (`Command`, `QueryRequest`, `Effect`, `JobKind::SimRun`,
`Seed`, `StreamKey`), PER (revisions and undo), REN (consumes `SimRecording` for deformation), EXP (embeds
`PhysicalDescription`), MCP (generated tools).

## 6. Data structures

Defined in `dimensionality-units.md` (units), `bodies.md`, `colliders.md`, `constraints.md`,
`forces-fields.md` (materials, fields), `sim-state.md` (`SimConfig`, `SimState`) and `recording-modes.md`
(`SimRecording`, `BakedChannels`, `PhysicalDescription`).

## 7. Public interfaces

- Commands: `physics.*` (authored data, undoable) and `sim.*` (sandbox and recording, session or derived) in
  `commands.md`.
- Queries: `qry:physics.*` and `qry:sim.*` in `queries.md`.
- The step function used by `transition` and by `SimRun` jobs: `sim_step` in `solver.md` §2.
- Result types consumed by REN (`SimRecording` frames) and EXP (`PhysicalDescription`).

## 8. Functional transformations

- `build_sim(asset_physics, config, seed) -> Result<SimState, PhysError>` (`sim-state.md` §4): the only
  constructor of a `SimState`. It enumerates bodies, colliders and constraints in stable-id order.
- `sim_step(state, inputs) -> Result<SimState, PhysError>` (`solver.md` §2): one fixed step, pure.
- `run_steps(state, n, inputs_by_step) -> Result<(SimState, Vec<SimEvent>), PhysError>` (`solver.md` §9).
- `replay(recording) -> Result<ReplayResult, PhysError>` (`recording-modes.md` §2).
- `bake(recording, selection) -> Result<BakedChannels, PhysError>` (`recording-modes.md` §4).
- `describe(asset_physics) -> PhysicalDescription` (`recording-modes.md` §5).

## 9. Algorithms

Each algorithm names its own section: broad phase and narrow phase (`colliders.md` §3 to §6), XPBD projection
(`constraints.md` §2 and `solver.md` §3), wind noise (`forces-fields.md` §3), wave equation
(`models.md` §8), spring-field update (`models.md` §7), state hashing (`determinism.md` §4).

## 10. State transitions

`SimState` changes only inside `sim_step` and the sandbox commands listed in `commands.md`. The sandbox
states are `Stopped`, `Paused`, `Running` and `Recording`, defined in `sim-state.md` §6. Recording is
orthogonal to pause and run state.

## 11. Mathematical semantics

Positions and velocities are `f64` vectors in metres and metres per second. The solver's constraint formulas
are in `constraints.md` §2 and are the XPBD equations of Müller, Macklin, Chentanez, Jeschke and Kim (2020 and
2016; see `references.md`). The wind model, the wave model and the spring-field model are defined in closed
form in `forces-fields.md` and `models.md`. Every formula uses only correctly rounded operations and `sqrt`,
per contracts §10.2; there are no transcendental functions in the step (`determinism.md` §2).

## 12. Invariants

`invariants.md` (INV-PHY-001 to INV-PHY-015).

## 13. Error behaviour

Every command and query lists its errors. Errors are typed values (`errors.md`). A step that would make the
state non-finite returns `err:sim.nonfinite_state` and the caller keeps its previous state (contracts §4).
No PHY code panics on reachable input.

## 14. Edge cases

Handled inline in each file and collected in `requirements-model.md` and `requirements-solver.md` under the
edge-case ACs: zero-length chains, zero mass, degenerate prisms, coincident endpoints, empty scenes,
constraints whose endpoints share one body, colliders with zero radius, fields with zero cells, and
recordings of zero steps.

## 15. Resource constraints

Numeric limits are in `sim-state.md` §8 and enforced by REQ-PHY-036. Performance budgets are in
`performance.md`.

## 16. Platform considerations

The simulation is platform-neutral: native x86-64, native aarch64 and wasm32 must produce identical state hashes
(contracts §10, REQ-PHY-019). Browser builds run the same step inside the same worker pool as jobs
(contracts §14, ADR-0005). No platform API is called from the step.

## 17. Security considerations

Simulation input is data: every numeric field is validated for finiteness and range before a step (`errors.md`).
Recording files are untrusted input on load: the replay verifies the recorded hash of the initial state and every
checkpoint, and rejects a mismatch (`recording-modes.md` §2). Limits in `sim-state.md` §8 bound memory use on
hostile input. Commands that change sandbox state are subject to the capability of the actor
(`security/`, SEC) through the generic command gate; PHY declares no capability of its own.

## 18. Interaction behaviour

The sandbox commands in `commands.md` §2 and §3 are the complete interaction vocabulary. A collider move is a preview
followed by one `sim.move_collider` on release, with the final transform (`frontend/viewport/manipulation.md` §3.4,
ADR-0995). The body drag streams `sim.drag_attachment`, at most once per UI frame and capped at 120 per second per
drag (ADR-0977); it is the only streamed sandbox input. Every per-boundary input names its target by a stable
identifier (`BodyId`, `AnchorRef`, `ColliderId`, `sandbox-control.md` §2) and carries `at_step`. The sandbox stays
responsive because one inline command advances at most `INLINE_STEP_LIMIT` steps (`performance.md` §3).

## 19. Testing requirements

`tests.md` and `tests-r7.md` list every TEST-PHY id. Stacked-change rules apply: agents run cheap checks only, the coordinator runs
the suites (contracts and `tools/`).

## 20. Acceptance criteria

Each REQ carries its ACs in `requirements-model.md`, `requirements-solver.md` and `requirements-models.md`.

## Terms

- **Preview simulation** (`term:phy-preview`): A live sandbox run held in `session` state, advanced by `sim.step`,
  never persisted in the project and never part of an export. See `recording-modes.md` §1.
- **Baked simulation** (`term:phy-baked`): A recording, plus the channels derived from it, stored as derived data
  and inserted into animation clips only by an explicit bake. See `recording-modes.md` §4.
- **Runtime physical description** (`term:phy-description`): Static parameters of an asset's physical behaviour,
  without state, embedded by EXP for an engine to reconstruct. See `recording-modes.md` §5.
- **XPBD** (`term:xpbd`): Extended position-based dynamics; constraints are projected on positions with a
  compliance-dependent multiplier so that results do not depend on the stiffness scale of the step.
- **Compliance** (`term:compliance`): The inverse stiffness `alpha` of a constraint, in metres per newton; zero
  is a rigid constraint.
- **Displacement field** (`term:displacement-field`): A regular grid of per-cell displacement and velocity that
  drives many vegetation blades or a water surface without one simulated body per blade.
- **Sweep and prune** (`term:sweep-and-prune`): The broad-phase method that sorts bounding intervals along one axis
  and reports overlapping pairs; PHY uses it with a fixed sort key.
- **Gust field** (`term:gust-field`): A wind component given by seeded value noise in space and time, with zero mean.

## References

See `references.md`.
