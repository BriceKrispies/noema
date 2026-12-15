# Simulation configuration, state, build, inputs and limits

Owner: PHY. Requirements: REQ-PHY-011, REQ-PHY-017, REQ-PHY-036, REQ-PHY-033. Storage: `SimState` lives in
`session` (live sandbox, contracts §3); recorded runs are `SimRecording` (derived, `recording-modes.md`).

## 1. SimConfig

### type:SimConfig — Time base, solver settings and environment of one simulation

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct SimConfig {
    pub step_rate: u32,                    // steps per second; default 120; range 30..=1000
    pub substeps: u32,                     // default 4; range 1..=16
    pub solver_iterations: u32,            // projection iterations per substep; default 1; range 1..=8
    pub max_speed: f64,                    // m/s; default 20.0; range (0, 100]
    pub force_fields: Vec<ForceField>,     // applied in list order; default: [Gravity { acceleration: (0, -9.81, 0) }]
    pub displacement_fields: Vec<DisplacementFieldSpec>,   // in index order; `FieldIndex` = position in this list
    pub self_collide_joints: bool,         // default false (colliders.md §2 rule 4)
}

impl SimConfig {
    pub fn default_config() -> SimConfig {
        SimConfig { step_rate: 120, substeps: 4, solver_iterations: 1, max_speed: 20.0,
                    force_fields: vec![ForceField::Gravity { acceleration: Vec3::new(0.0, -9.81, 0.0) }],
                    displacement_fields: Vec::new(), self_collide_joints: false }
    }
}
```

- Changing any field of `SimConfig` other than `force_fields` and `displacement_fields` resets the simulation: `sim.set_config` rebuilds
  the state at step 0 (`commands.md`). `force_fields` change through `SimInput::SetForceFields`. `displacement_fields` change only through
  `sim.set_config` (`commands.md` §3); no `SimInput` variant sets them, and the field state is rebuilt by the rule of `commands.md` §3.
- Validation: every range above, `max_speed` finite; `err:physics.invalid_parameter` with `path`.

## 2. SimState

### type:SimState — The complete dynamic state of one simulation

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct SimState {
    pub config: SimConfig,
    pub step: u64,                              // completed steps; simulation time = step / step_rate
    pub particles: Vec<ParticleState>,          // build order (sim-state.md §4)
    pub rigids: Vec<RigidState>,                // build order
    pub constraints: Vec<ConstraintState>,      // build order (the solve order is `solver.md` §3, not this order)
    pub colliders: Vec<ColliderState>,          // build order
    pub tick_accounted: i128,                   // µs × step_rate already run by ticks; set to now_us · step_rate at sim.play; kept by rebuilds (sandbox-control.md §1); covered by the hash
    pub bodies: BTreeMap<BodyId, u32>,          // stable body identity -> index in rigids or particles (sandbox-control.md §2)
    pub collider_ids: BTreeMap<ColliderId, u32>, // stable collider identity -> index in colliders (sandbox-control.md §2.1)
    pub anchor_ids: Vec<AnchorRef>,             // parallel to anchor_targets and anchor_rest (sandbox-control.md §2)
    pub anchor_targets: Vec<Vec3>,              // world targets of Anchor constraints, indexed by target_index (§4.2 step 7)
    pub anchor_rest: Vec<Vec3>,                 // build-time target of each anchor, restored by sim.drag_release (sandbox-control.md §4)
    pub driver_targets: BTreeMap<BodyRef, Vec3>, // latest SetDriverTarget per driven body; absent before the first input (bodies.md §3.4)
    pub trigger_overlaps: Vec<(u32, BodyRef)>,  // (trigger collider, body) pairs overlapping at the last step boundary, ascending (colliders.md §2 rule 5)
    pub fields: Vec<FieldState>,                // one per DisplacementFieldSpec, same order
    pub applied: Vec<AppliedForce>,             // constant forces with remaining steps
    pub diagnostics: Diagnostics,               // counters; not part of the physical state but part of the hash (determinism.md §4)
}

#[derive(Clone, Debug, PartialEq)]
pub struct ConstraintState {
    pub kind: ResolvedConstraint,               // `constraints.md` §1 with resolved indices
    pub break_force: Option<f64>,
    pub alive: bool,                            // false after breaking; never set back to true
    pub lambda: f64,                            // multiplier of the current substep (scalar constraints)
    pub max_force: f64,                         // largest force measure this step (constraints.md §4)
    pub rest_difference: Vec3,                  // Bending: d0 (constraints.md §3.6); zero otherwise
}

#[derive(Clone, Debug, PartialEq)]
pub struct ColliderState {
    pub shape: ColliderShape,
    pub role: ColliderRole,
    pub layer: u32,
    pub mask: u32,
    pub material: PhysicalMaterial,             // resolved: collider material, else body material, else the static default
    pub follows: ColliderFollow,                // what the collider's transform follows (§2, table of §4.2 step 4)
    pub local: Transform,                       // collider space -> owner body space: N⁻¹ ∘ Collider::local for a Rigid follow (bodies.md §3.5), else Collider::local
    pub base_world: Transform,                  // world transform of a `Fixed` collider at build: owner world ∘ Collider::local (§4.2 step 4)
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AppliedForce {
    pub body: BodyRef,
    pub force: Vec3,
    pub remaining_steps: u32,                   // decremented at the end of each step; removed at 0
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum BodyRef { Rigid(u32), Particle(u32) }

#[derive(Clone, Debug, PartialEq)]
pub struct FieldState {
    pub d: Vec<Vec2>,      // Vegetation: displacement per cell (row-major); empty for Water
    pub v: Vec<Vec2>,      // Vegetation: velocity per cell; empty for Water
    pub eta: Vec<f64>,     // Water: height per cell; empty for Vegetation
    pub eta_v: Vec<f64>,   // Water: vertical velocity per cell; empty for Vegetation
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Diagnostics {
    pub speed_clamps: u64,      // solver.md §2 step 10, cumulative
    pub tunnel_risk: u64,       // solver.md §6, cumulative
    pub constraint_breaks: u64, // cumulative
    pub penetration_clipped: u64, // colliders.md §4.2 step 3, cumulative
    pub degenerate_projections: u64, // solver.md §6, cumulative: projections skipped by the 1e-12 normalisation rule
}
```

### type:ColliderFollow — What a collider's transform is attached to

- **Owner:** PHY

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ColliderFollow {
    /// Placed at `base_world`.
    Fixed,
    /// Follows the transform of the rigid body with this index.
    Rigid(u32),
    /// Follows the position of the particle with this index; the collider takes translation only.
    Particle(u32),
}
```

- `ResolvedConstraint` is the `ConstraintKind` of `constraints.md` §1 with `Endpoint` values; it is defined by `constraints.md`
  (§1) and listed here by name.

```rust
pub type ResolvedConstraint = ConstraintKind;
```
- `Vec2`, `Vec3`, `Transform`, `Quat` are GEO types.
- `SimState` never stores a NaN or infinity (`determinism.md` §5).

## 3. SimEvent

### type:SimEvent — Something that happened at a step boundary

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum SimEvent {
    ConstraintBroken { constraint: u32, step: u64, force: f64 },
    Contact { body_a: Option<BodyRef>, body_b: Option<BodyRef>, step: u64, points: u8, normal_impulse: f64 },
    TriggerEntered { collider: u32, body: BodyRef, step: u64 },
    TriggerLeft { collider: u32, body: BodyRef, step: u64 },
}
```

- Events are returned by `sim_step` and appended to the session's event log by the command that ran the step. Their order is
  the order of the pair list (`colliders.md` §3.2) and the constraint index, which is the build order.
- `Contact` is emitted for pairs whose manifold is non-empty at the step's start. `normal_impulse` is the sum of the normal
  multipliers over the manifold points of that pair, summed over the substeps of the step and divided by `h` (N·s; `models.md` §11).
- `TriggerEntered` and `TriggerLeft` are emitted when a (trigger collider, body) pair enters or leaves `trigger_overlaps` at a
  step boundary (§2, `colliders.md` §2 rule 5). Their `step` is `n+1` for the boundary `n+1` whose end-of-step-`n` poses produced
  them (`solver.md` §1 step 5c). Their order is the order of the sorted pairs.

## 4. Build

### 4.1 Input

```rust
pub struct BuildInput {
    pub config: SimConfig,
    pub nodes: Vec<NodePhysics>,         // sorted by node Id raw value (ascending); one entry per node with physics
    pub bones: Vec<RestBone>,            // the RIG bones of the asset, sorted by bone Id raw value
}

pub struct NodePhysics {
    pub node: Id<Node>,                  // DATA
    pub world: Transform,                // DATA world transform of the node at rest (`data-model/asset-node.md` §4); for a node with a body its scale
                                         // must be unit (`err:physics.invalid_parameter`, `path` `world`), and its placement is bodies.md §3.5
    pub body: Option<PhysicsBody>,
    pub colliders: Vec<Collider>,        // sorted by collider Id raw value
    pub constraints: Vec<Constraint>,    // sorted by constraint Id raw value
    pub mesh: Option<Mesh3>,             // GEO mesh of the node's Geometry component, for DeformableMesh
}

pub struct RestBone {
    pub bone: Id<Bone>,                  // RIG
    pub parent: Option<Id<Bone>>,
    pub head: Vec3,                      // rest position, world (RIG)
    pub tail: Vec3,
    pub rest: Quat,                      // RIG world rest rotation of the bone (`rigging/transform-fk.md` §2.2); the bone frame at rest is (head, rest)
    pub joint: JointLimit,               // RIG `JointLimit` of this bone (`rigging/data-structures.md` §3.2); the root bone is Fixed or Free.
                                         // Mapped to constraints by `bodies.md` §5. Its zero is the RIG rest pose and its sign is that of
                                         // `constraints.md` §3.3 step 3 (right-hand rule about the bone-local axis).
}
```

### 4.2 Function

```rust
pub fn build_sim(input: &BuildInput) -> Result<SimState, PhysError>;
```

Steps, each deterministic:

1. Validate `config` (§1). Compute `h`.
2. **Bodies.** For each `NodePhysics` with `body = Some(b)`, in node order: expand by kind (`bodies.md` §3 table) and assign body
   indices in build order (`solver.md` §4). `Articulated` expands the bones in preorder from `root`. Each expansion yields rigid
   states (§2 `RigidState`) and particle states. The placement of a rigid body or bone (its position, orientation and the local
   transforms of its colliders) is `bodies.md` §3.5.
3. **Masses and inertia.** `bodies.md` §4. Errors `err:physics.invalid_parameter`, `err:physics.infinite_volume`,
   `err:physics.degenerate_inertia` as there.
4. **Colliders.** For each collider in collider Id order, `follows` is resolved from the owner by this table:

   | Owner | Resolved from | `follows` | Transform each step |
   |---|---|---|---|
   | `Node(n)` | `n` has a `Rigid` body (`Dynamic`, `Kinematic` or `Static`) | `Rigid(index)` | body transform `∘ local` |
   | `Node(n)` | `n` has an `Anchored` body | `Rigid(index)` of its `Static` body | body transform `∘ local` |
   | `Node(n)` | `n` has a chain or deformable body, or no body | `Fixed` | `base_world` |
   | `Bone(b)` | `b` is a bone of an `Articulated` body | `Rigid(index)` of the bone's rigid body | rigid transform `∘ local` |
   | `Bone(b)` | `b` is the head of particle `i` of a `ChainSource::Bones` chain | `Particle(i)` | particle position `∘ local` (translation only) |
   | `Bone(b)` | `b` is in the asset but in no body | `Fixed` | `base_world` |
   | any | the node or bone is not in the asset | none | build error `err:physics.collider_owner_not_found` |

   Kinematic bodies: a `SetColliderTarget` input (§5) names a collider whose owner body is `Kinematic` and sets the pose of that
   body, not of the collider alone: the body transform becomes `transform ∘ local⁻¹` (`local` of the collider, body space), so the
   addressed collider lands at `transform` and every other collider of the body follows the body. A `SetColliderTarget` on a collider
   of a `Dynamic`, `Static`, `Fixed` or `Particle`-followed collider is `err:sim.collider_not_kinematic`. `Plane` and `Heightfield`
   colliders require a `Static` owner (`colliders.md` §7). Resolved material: the collider's, else the body's, else `PhysicalMaterial::DEFAULT`.
5. **Constraints.** Authored constraints in constraint Id order; resolve every `ConstraintRef` (`err:physics.constraint_endpoint_not_found`
   if the node or bone is not in the input, `err:physics.constraint_same_endpoint` if both endpoints name one entity). Generated
   constraints follow the expansion table of `bodies.md` §3 and `constraints.md` §1.
6. **Rest values.** For each `Bending` constraint, `rest_difference = p0 − 2 p1 + p2` of the build positions. For each `Dihedral`,
   `rest_angle` is the build-pose dihedral angle when the authored rest angle is absent. For each `Hinge` and `ConeTwist`, `rest = Q0 = conj(R_a) ⊗ R_b` of the build orientations of its two rigid endpoints, normalised, negated when its scalar part is negative (`constraints.md` section 3.3; ADR-1167 follow-up, Q12).
7. **Anchor targets.** `anchor_targets` has one entry per `Anchor` constraint, in three groups: (a) one per `RootSpec::Pinned` root,
   in body build order; (b) one per `DeformableMesh` pin, in body build order and then in `DeformableSpec::pins` order; (c) one per
   authored `Anchor`, in constraint Id order. A constraint's `target_index` is its position in this list. Each entry starts at the
   build-time world position of its pin (`bodies.md` §3.3): the first particle for a Pinned root, the particle of the vertex for a
   `DeformableMesh` pin (`PinSpec::Vertex(i)`, particle `i`). A `DeformableMesh` pin that is `PinSpec::Point` is refused, and two pins that
   name one vertex are refused, both with `err:physics.invalid_parameter` and `path` `pins[k]`. The generated `Anchor` of a group (a) or (b)
   pin has `alpha = 0`, no break force, and the rank and origin of `solver.md` §3.
   `anchor_ids` is parallel to it: an entry of group (a) is `AnchorRef::RootPinned { node }` (`node` the owner of the chain body), an
   entry of group (b) is `AnchorRef::DeformablePin { node, pin_index }` (`node` the owner, `pin_index` the position in `pins`, ADR-0626),
   and an entry of group (c) is `AnchorRef::Constraint(id)`. Each `anchor_targets` entry has exactly one `AnchorRef`.
8. **Fields.** `displacement_fields` are allocated with zero state (`forces-fields.md` §5.2). Water `eta` starts at zero.
9. **Stability and limits.** §6 and §8. Any violation aborts the build; no partial state is returned.
10. Return the state with `step = 0` and zeroed diagnostics.

The build is a pure function of `BuildInput`. Iteration over `NodePhysics` uses the given order; no hash-ordered collection is
read (`determinism.md` §3).

### 4.3 Errors

`err:physics.*` and `err:sim.*` codes listed in `errors.md`. Every error is returned with a `path` into the authored data
(`path` segments: node, component, index), so an MCP client can locate the offending item.

### 4.4 Scene build

A `Scene` simulation is built from a `SceneBuildInput`, which ENV assembles from the scene's instances and scene colliders
(`environments/`). It is a plain input value; `build_scene` is a pure function of it.

```rust
pub struct SceneBuildInput {
    pub config: SimConfig,
    pub instances: Vec<InstanceBuild>,        // in ENV's instance order (ENV `scene` rules)
    pub scene_colliders: Vec<SceneCollider>,  // ascending by id
}

pub struct InstanceBuild {
    pub instance: Id<SceneObject>,            // ENV
    pub transform: Transform,                 // instance space to scene space
    pub nodes: Vec<NodePhysics>,              // the asset's nodes (§4.1), in the order of §4.1
    pub bones: Vec<RestBone>,                 // the asset's bones (§4.1)
}

pub struct SceneCollider {
    pub id: Id<Collider>,                     // allocated by ENV (prefix `col`, DATA)
    pub shape: ColliderShape,                 // `Plane` or `Heightfield` only (colliders.md §7)
    pub world: Transform,                     // scene space
    pub role: ColliderRole,
    pub material: Option<PhysicalMaterial>,
    pub layer: u32,
    pub mask: u32,
}
```

Build order of a scene, applied on top of §4.2:

1. Instances in list order. For each instance, `NodePhysics::world` is composed as `instance.transform ∘ node.world`, and the
   instance's bodies, particles and constraints are numbered by §4.2 steps 2 to 7 inside that instance. Body and particle indices
   of an instance follow the indices of all earlier instances.
2. Scene colliders follow all instance colliders, in ascending id order. Each has a `Static` owner and `ColliderFollow::Fixed`.
   Scene colliders are never `Kinematic`, so `SetColliderTarget` cannot name them.
3. Constraints resolve only inside their own instance (DATA rule R11). Anchor targets follow §4.2 step 7 over all instances in
   the order above.
4. **Owner object of a collider.** The build records for every collider index the object id of the instance it was built from:
   `collider_objects[i] = Some(instance)` for a collider of `InstanceBuild::instance` (ENV's `SceneObject` id, `environments/interaction-physics.md` §6),
   and `None` for a scene collider and for every collider of an asset-scope or document-scope build (§4.2). The table lives in the session beside
   `SimState`; it is derived from the build input, so it is not part of the state hash and not recorded. It gives each `TriggerEntered` entry of a
   step the owner object of its trigger collider (`TriggerEntry` in `commands.md` `cmd:sim.step`; DEF-PHY-R7-841).

## 5. SimInput

### type:SimInput — One input applied at the start of a step

- **Owner:** PHY

```rust
/// Inputs of one step. Applied in list order (`solver.md` §1 step 1). Each variant is validated before the step runs;
/// a failing input aborts the step with its index in the error (`errors.md`, err:sim.input_invalid).
#[derive(Clone, Debug, PartialEq)]
pub enum SimInput {
    /// Constant force on a body for `steps` steps, starting this step. `1 <= steps <= MAX_APPLIED_STEPS`.
    ApplyForce { body: BodyRef, force: Vec3, steps: u32 },
    /// Instantaneous change of linear velocity `impulse / m` for a rigid body and `impulse · inv_mass` for a particle (ADR-1167 follow-up); with `at` given, also of angular velocity from the lever arm.
    ApplyImpulse { body: BodyRef, impulse: Vec3, at: Option<Vec3> },
    /// Sets the pose of the `Kinematic` body that owns `collider` so that the collider lands at `transform`, held for this and
    /// following steps until changed (§4.2 step 4). Index; `sim.move_collider` resolves its ColliderId (sandbox-control.md §2.1).
    SetColliderTarget { collider: u32, transform: Transform },
    /// Moves an Anchor target. Anchor constraints pull their bodies toward it from the step on.
    SetAnchorTarget { target: u32, position: Vec3 },
    /// Position of a driven root (bodies.md §3.4), in world metres.
    SetDriverTarget { body: BodyRef, position: Vec3 },
    /// Replaces `SimConfig::force_fields`. Takes effect for this step.
    SetForceFields(Vec<ForceField>),
    /// Adds `amount` metres to the height of one water cell at the start of the step (`forces-fields.md` §7).
    FieldPoke { field: u32, cell: [u32; 2], amount: f64 },
    /// Removes every `AppliedForce`.
    ReleaseForces,
    /// Sets one anchor target back to `anchor_rest[target]` (sandbox-control.md §4, ADR-0618).
    ReleaseAnchor { target: u32 },
}
```

- `body: BodyRef` indices must exist (`err:sim.body_not_found`). `ApplyForce` on a non-dynamic body is an error
  (`err:sim.body_not_dynamic`). `ApplyImpulse` likewise.
- `SetColliderTarget` on a collider whose owner body is not `Kinematic` is `err:sim.collider_not_kinematic`. At most one
  `SetColliderTarget` names a given body in one step; a second one is `err:sim.input_invalid` with its index.
- `SetDriverTarget` names the particle of a `Driven` root (`bodies.md` §3.4). Any other body is `err:sim.body_not_driven`.
  The caller produces one `SetDriverTarget` per driven root per step when it moves the root; the last value holds.
- `ApplyForce` with `|force| > MAX_FORCE_ACCELERATION · mass` is `err:sim.input_invalid`. The bound is checked when the command
  is accepted (`commands.md` `sim.apply_force`), not at the step, so an accepted command never fails later.

## 6. Sandbox state and stability

### 6.1 Session states

| State | Meaning | Entered by | Left by |
|---|---|---|---|
| `Stopped` | No simulation exists in the session | initial; `sim.stop` | `sim.init` |
| `Paused` | A built `SimState`; steps only by `sim.step` | `sim.init`, `sim.pause`, `sim.reset` | `sim.play`, `sim.stop` |
| `Running` | Steps requested by `Tick` commands (`commands.md` `sim.play`) | `sim.play` | `sim.pause`, `sim.stop` |

Recording (`recording-modes.md` §2) is a flag independent of the three states. `sim.set_config` and `sim.reset` are refused while
recording is active except that `sim.reset` ends it (`err:sim.recording_active`). A running simulation job (`sim-jobs.md`) is a
second flag, independent of the states and of recording: while it is set, every sandbox command that changes the session is
refused with `err:sim.job_active`.

### 6.2 Build-time stability checks

| Check | Condition | Error |
|---|---|---|
| Grass spring | `stiffness · h² <= 1` and `damping · h <= 1` for each vegetation field | `err:sim.unstable_parameters` |
| Water wave | `wave_speed · h / cell_size <= 0.7` for each water field | `err:sim.unstable_parameters` |
| Mass ratio | Over the dynamic rigid bodies and particles, the largest mass divided by the smallest mass is at most `1e4` | `err:sim.unstable_parameters` |
| Wind drag | For each `Wind` field and each dynamic body or particle with mass `m` and drag area `A`: `h · k · (|W|max + max_speed) / m <= 1`, where `k = ½ · air_density · drag_coefficient · A` and `|W|max = |base_velocity| + sqrt(3) · amplitude` | `err:sim.unstable_parameters` with `check` `wind_drag` |
| Compliance | Every compliance `alpha >= 0` and finite | `err:physics.invalid_parameter` |

## 7. Speed and tunnel diagnostics

`max_speed` is a clamp (`solver.md` §2 step 10); the clamp count and the `tunnel_risk` count are in `Diagnostics`. Neither changes
the physical rules; they are reported.

## 8. Constants and limits

| Name | Value | Used by |
|---|---|---|
| `MIN_RADIUS` | `0.0005` m | collider and particle radii |
| `MAX_RADIUS` | `100.0` m | collider radii and half extents |
| `MAX_BODY_MASS` | `1.0e6` kg | `MassSpec`, `total_mass` |
| `MAX_STIFFNESS` | `1.0e6` N/m | `Spring` |
| `MAX_BREAK_FORCE` | `1.0e9` N | `Constraint::break_force` |
| `CONTACT_MARGIN` | `0.002` m | `colliders.md` §3.1 |
| `MAX_CONTACTS_PER_PAIR` | `4` | `colliders.md` §5 |
| `GJK_MAX_ITER` | `64` | `colliders.md` §4.2 |
| `EPA_MAX_ITER` | `64` | `colliders.md` §4.2 |
| `RESTITUTION_THRESHOLD` | `0.2` m/s | `solver.md` §5.3 |
| `MAX_PARTICLES` | `65536` | per simulation |
| `MAX_RIGID_BODIES` | `4096` | per simulation |
| `MAX_CONSTRAINTS` | `262144` | per simulation, all kinds |
| `MAX_COLLIDERS` | `1024` | per simulation |
| `MAX_CHAIN_PARTICLES` | `512` | one chain |
| `MAX_FORCE_FIELDS` | `16` | `SimConfig::force_fields` |
| `MAX_FIELD_CELLS` | `262144` | per displacement field (512 × 512) |
| `MAX_DISPLACEMENT_FIELDS` | `8` | `SimConfig::displacement_fields` |
| `MAX_HERO_BLADES` | `256` | `performance.md` §3 |
| `MAX_STEPS_PER_COMMAND` | `36000` | one `sim.step` or `run_steps` call (5 minutes at 120 Hz) |
| `INLINE_STEP_LIMIT` | `5` | steps run inside a command; more are a job (`performance.md` §2; 5 × 1.5 ms fits the 8 ms inline budget) |
| `INLINE_PARTICLE_LIMIT` | `4096` | particles above which steps are a job (`performance.md` §2) |
| `INLINE_CONSTRAINT_LIMIT` | `16384` | constraints above which steps are a job (`performance.md` §2) |
| `MAX_APPLIED_STEPS` | `36000` | `SimInput::ApplyForce::steps` |
| `MAX_EVENTS_PER_STEP` | `4096` | `SimEvent`s of one step |
| `MAX_RECORDING_BYTES` | `536870912` (512 MiB) | `recording-modes.md` §2 |
| `CLOTH_PROXY_RADIUS` | `0.005` m | `models.md` common rule |
| `MANIFOLD_DEPTH_WINDOW` | `0.01` m | `colliders.md` §5.1 step 4: points deeper than the deepest by more than this are dropped |
| `MAX_FLOW_SPEED` | `5.0` m/s | `forces-fields.md` §7a: `\|flow\| <= MAX_FLOW_SPEED` |
| `DEFAULT_MAX_SPEED` | `20.0` m/s | `SimConfig` default |
| `MAX_FORCE_ACCELERATION` | `1.0e4` m/s² | applied forces divided by mass, checked when the command is accepted |
| `MOTION_MARGIN` | `2 · max_speed / step_rate` m (a formula, not a fixed value) | broad phase and manifold admission (`colliders.md` §3.1, §5.1; ADR-0611) |
| `MAX_QUERY_ROWS` | `65536` | rows of one query result (`queries.md` §3) |
| `MAX_HEIGHTFIELD_CELLS` | `262144` | cells of one `Heightfield` (512 × 512) |
| `MAX_HEIGHTFIELD_CANDIDATES` | `4096` | heightfield triangles tested against one collider in one step (`colliders.md` §4.4) |
| `MAX_CONVEX_HULL_VERTICES` | `32` | `ColliderShape::ConvexHull` (`colliders.md` §1, ADR-0617) |
| `MAX_MANIFOLDS` | `65536` | contact manifolds of one step, over all pairs and heightfield triangles |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.max_colliders` | `1024` | colliders | `REQ-PHY-006` |
| `limit.max_constraints` | `262144` | constraints | `REQ-PHY-013` |
| `limit.max_force_fields` | `16` | fields | `REQ-PHY-022` |
| `limit.max_steps_per_command` | `36000` | steps | `REQ-PHY-033` |
| `limit.inline_step_limit` | `5` | steps | `REQ-PHY-011` |
| `limit.inline_particle_limit` | `4096` | particles | `REQ-PHY-011` |
| `limit.inline_constraint_limit` | `16384` | constraints | `REQ-PHY-011` |
| `limit.max_applied_steps` | `36000` | steps | `REQ-PHY-032` |
| `limit.max_events_per_step` | `4096` | events | `REQ-PHY-035` |
| `limit.max_recording_bytes` | `536870912` | bytes | `REQ-PHY-037` |
| `limit.max_query_rows` | `65536` | rows | `REQ-PHY-035` |
| `limit.max_force_acceleration` | `10000` | m/s2 | `REQ-PHY-032` |
| `limit.contact_margin` | `0.002` | m | `REQ-PHY-009` |
| `limit.gjk_max_iter` | `64` | iterations | `REQ-PHY-009` |
| `limit.epa_max_iter` | `64` | iterations | `REQ-PHY-009` |
| `limit.max_chain_particles` | `512` | particles | `REQ-PHY-066` |
| `limit.max_heightfield_cells` | `262144` | cells | `REQ-PHY-047` |
| `limit.max_heightfield_candidates` | `4096` | triangles | `REQ-PHY-047` |
| `limit.max_particles` | `65536` | particles | `REQ-PHY-036` |
| `limit.max_rigid_bodies` | `4096` | bodies | `REQ-PHY-036` |
| `limit.max_manifolds` | `65536` | manifolds | `REQ-PHY-010` |
| `limit.max_flow_speed` | `5.0` | m/s | `REQ-PHY-063` |
| `limit.max_radius` | `100.0` | m | `REQ-PHY-006` |
| `limit.min_radius` | `0.0005` | m | `REQ-PHY-006` |
| `limit.max_contacts_per_pair` | `4` | contacts | `REQ-PHY-010` |

A command or query that would exceed a limit returns `err:physics.limit_exceeded` (build time) or `err:sim.limit_exceeded`
(run time), with `details.limit` naming the constant and `details.value` the requested value.
