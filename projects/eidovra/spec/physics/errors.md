# Errors

Owner: PHY. Contract basis: `architecture/contracts.md` §16 (`CommandError { code, message, path, details }`). Each code below is an
`err:` identifier in the `physics` or `sim` namespace. Commands and queries list the codes they return (`commands.md`, `queries.md`).
Errors are values; no PHY code panics on reachable input (INV-PHY-010).

## 1. Typed error

### type:PhysError — Typed error of PHY, one variant per code

- **Owner:** PHY

```rust
/// One variant per `err:` code of §2. `details` is the typed payload that serializes to `CommandError::details` (contracts §16).
#[derive(Clone, Debug, PartialEq)]
pub enum PhysError {
    InvalidParameter { path: Vec<PathSegment>, value: Option<f64> },
    ColliderInvalidShape { path: Vec<PathSegment> },
    DegenerateCapsule,
    PlaneRequiresStatic,
    ColliderOwnerNotFound { owner: ColliderOwner },
    ColliderNotFound { collider: Id<Collider> },
    DegenerateChain { body_index: u32 },
    DegenerateInertia { body_index: u32 },
    InfiniteVolume { node: Id<Node> },
    ArticulatedMissingCollider { bone: Id<Bone> },
    BoneNotFound { bone: Id<Bone> },
    ConstraintEndpointNotFound { path: Vec<PathSegment> },
    ConstraintSameEndpoint { constraint: Id<Constraint> },
    ConstraintNotFound { constraint: Id<Constraint> },
    BodyNotFound { node: Id<Node> },
    EncodingInvalid { reason: &'static str },
    LimitExceeded { limit: &'static str, value: u64, max: u64 },
    NotInitialised,
    NonfiniteState { step: u64, quantity: &'static str },
    StepFailed { step: u64, cause: Box<PhysError> },
    InputOutOfRange { index: u32, value: u64, max: u64 },
    InputInvalid { index: u32, path: Vec<PathSegment> },
    SimBodyNotFound { body: BodyId },
    SimBodyRefNotFound { body: BodyRef },
    BodyNotDynamic { body: BodyRef },
    ColliderNotKinematic { collider: u32 },
    AnchorNotFound { anchor: AnchorRef },
    FieldNotFound { field: u32 },
    FieldCellOutOfRange { field: u32, cell: [u32; 2] },
    UnstableParameters { check: &'static str, value: f64, limit: f64 },
    RecordingActive,
    RecordingInactive { hash: ContentHash },
    RecordingCorrupt { reason: &'static str },
    ReplayDiverged { step: u64 },
    BodyNotDriven { body: BodyRef },
    JobActive { job: JobId },
    Running,
    SimLimitExceeded { limit: &'static str, value: u64, max: u64 },
    SimColliderNotFound { collider: ColliderId },
    BakedInactive { hash: ContentHash },
    BakedCorrupt { reason: &'static str },
}
```

- `PathSegment` is the ARCH type of contracts §16. `ContentHash` is DATA's. `Box`, `&'static str` are plain Rust.
- `PhysError::code()` returns the `err:` identifier of the variant: exhaustive `match` with no wildcard arm (ARCH enforcement rule).
  The map is one to one for each code, except where a code has two identifier forms, which are two variants with one code:
  `SimBodyNotFound` and `SimBodyRefNotFound` both map to `err:sim.body_not_found`. `LimitExceeded` maps to `err:physics.limit_exceeded`
  (build time) and `SimLimitExceeded` to `err:sim.limit_exceeded` (run time).
- The `details` JSON of a `PhysError` has the fields of the variant with the snake_case names above.

## 2. Codes

### 2.1 `physics` namespace (authored data and build)

| Code | Meaning | Details |
|---|---|---|
| `err:physics.invalid_parameter` | A numeric or enumerated parameter is non-finite, out of range, or inconsistent with another field. | `path`, `value` |
| `err:physics.collider_invalid_shape` | A collider shape violates `colliders.md` §1 (radius, extents, polygon convexity or count, zero volume). | `path` |
| `err:physics.degenerate_capsule` | A capsule has `a == b`; use a sphere. | none |
| `err:physics.plane_requires_static` | A `Plane` collider is attached to a non-static owner. | none |
| `err:physics.collider_owner_not_found` | The collider's owner node or bone is not in the asset. | `owner` |
| `err:physics.collider_not_found` | The collider id is not in the asset. | `collider` |
| `err:physics.degenerate_chain` | A chain has fewer than two particles, or a zero-length segment. | `body_index` |
| `err:physics.degenerate_inertia` | A dynamic body has a zero principal inertia after diagonalisation. | `body_index` |
| `err:physics.infinite_volume` | `FromDensity` mass with an infinite-volume (`Plane`) collider. | `node` |
| `err:physics.articulated_missing_collider` | An `Articulated` bone has no collider that names it. | `bone` |
| `err:physics.bone_not_found` | A bone named by an `Articulated` root, a `Driven` root, or a `ChainSource::Bones` chain is not a bone of the asset. | `bone` |
| `err:physics.constraint_endpoint_not_found` | A constraint names a node, bone or pin that the asset does not contain. | `path` |
| `err:physics.constraint_same_endpoint` | Both endpoints of a constraint name the same entity. | `constraint` |
| `err:physics.constraint_not_found` | The constraint id is not in the asset. | `constraint` |
| `err:physics.encoding_invalid` | A canonical encoding fails its decoder rules (encoding.md §4). | `reason` |
| `err:physics.body_not_found` | The node has no `PhysicsBody` to remove. | `node` |
| `err:physics.limit_exceeded` | An authored count or value exceeds a limit of `sim-state.md` §8. | `limit`, `value`, `max` |

### 2.2 `sim` namespace (run time, sandbox and recordings)

| Code | Meaning | Details |
|---|---|---|
| `err:sim.not_initialised` | A sandbox command or query needs a session simulation and none exists. | none |
| `err:sim.nonfinite_state` | A substep produced NaN or infinity (`determinism.md` §5). The step's result is discarded. | `step`, `quantity` |
| `err:sim.step_failed` | A step of `run_steps` failed; the cause is nested. | `step`, `cause` |
| `err:sim.input_out_of_range` | An input index, step count, step key or query limit is outside its allowed range. | `index`, `value`, `max` |
| `err:sim.input_invalid` | An input is malformed (non-finite number, or a value above a per-input bound). | `index`, `path` |
| `err:sim.body_not_found` | A `BodyId` (sandbox-control.md §2) of a sandbox command is not in the build table (`SimBodyNotFound`, details `body` of type `BodyId`), or a `BodyRef` index of a `SimInput` is not (`SimBodyRefNotFound`, details `body` of type `BodyRef`). | `body` |
| `err:sim.body_not_dynamic` | A force or impulse targets a kinematic or static body. | `body` |
| `err:sim.collider_not_kinematic` | A collider move targets a collider that is not kinematic or that is fixed. | `collider` |
| `err:sim.anchor_not_found` | An `AnchorRef` (sandbox-control.md §2) is not in the build table. An anchor target index outside the table is `err:sim.input_out_of_range` instead. | `anchor` (type `AnchorRef`) |
| `err:sim.collider_not_found` | A `ColliderId` (sandbox-control.md §2.1) is not in the build table. | `collider` |
| `err:sim.baked_inactive` | A `BakedChannels` hash given to `sim.pin_baked` is in neither `derived` nor the project store. | `hash` |
| `err:sim.baked_corrupt` | A stored `BakedChannels` object does not hash to its key or does not decode. | `reason` |
| `err:sim.field_not_found` | A displacement field index is not in the simulation. | `field` |
| `err:sim.field_cell_out_of_range` | A water cell index is outside the field's dimensions. | `field`, `cell` |
| `err:sim.unstable_parameters` | A build-time stability check failed (`sim-state.md` §6.2). | `check`, `value`, `limit` |
| `err:sim.limit_exceeded` | A run-time limit (events per step, query rows, recording bytes) is exceeded. | `limit`, `value`, `max` |
| `err:sim.recording_active` | The command cannot run while a recording is active. | none |
| `err:sim.recording_inactive` | No recording is active, or the referenced recording is in neither `derived` nor the project store (`recording-modes.md` §2.4). | `hash` |
| `err:sim.recording_corrupt` | A recording's hash or initial-state hash does not match, or the record is inconsistent. | `reason` |
| `err:sim.replay_diverged` | A replay produced a checkpoint or event different from the record. | `step` |
| `err:sim.body_not_driven` | A `SetDriverTarget` names a body that is not the particle of a `Driven` root. | `body` |
| `err:sim.running` | A description edit or asset-defaults edit is refused while the sandbox session is `Running` (sandbox-control.md §5). | none |
| `err:sim.job_active` | A sandbox command that changes the session, or a second job, was issued while a simulation job is running (`sim-jobs.md`). | `job` |

### 2.3 Codes of other owners used by PHY commands

PHY commands also return codes of other owners, listed in each command's Errors field with the owner in parentheses: project,
document and asset gates (PER, DATA), node lookup (DATA), scene lookup (ENV), and `err:validate.project_not_open` (DATA). PHY defines
none of them.

## 3. Mapping rules

- The `path` of a build error locates the authored item: node id, component key, collection index. The MCP client uses it to point at
  the item.
- A build error aborts the whole build (`sim-state.md` §4.2); `qry:physics.check` returns all build errors in build order instead.
- A run-time error returns the caller's state unchanged (contracts §4) and, for `sim.step`, the index of the failing input or step.
