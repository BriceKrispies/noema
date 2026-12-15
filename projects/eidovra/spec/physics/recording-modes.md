# Recording, replay, and the three result modes

Owner: PHY. Decisions: ADR-0604 (recording = initial state + timed inputs + hash checkpoints), ADR-0608 (bake produces derived
data; materialisation belongs to the owners of clips and documents), ADR-0609 (exportable description carries parameters, not
state), ADR-0622 (pinned baked channels). Requirements: REQ-PHY-035 to REQ-PHY-040, REQ-PHY-067. Replay exactness depends on `determinism.md`.

## 1. The three modes

| Mode | What it is | Where it lives | Persisted | Changes the project |
|---|---|---|---|---|
| Preview | A live `SimState` advanced by `sim.*` commands | `session` (contracts §3) | No | No |
| Baked | A `SimRecording` and `BakedChannels` made from a run | `derived`, content-addressed | Only as a derived cache (contracts §3) | Only through an explicit insertion by the owner of the target (§4.3) |
| Exportable description | Static physical parameters, without state | Produced on demand by `qry:physics.describe` | Through EXP, as part of a compiled package | No |

A preview is never exported directly; a bake is never a preview; a description contains no state. The three are distinct
types, so no code can confuse them.

## 2. SimRecording

### type:SimRecording — A replayable record of a simulation run

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct SimRecording {
    pub format_version: u32,                   // 1
    pub scope: SimScope,                       // the asset or scene the run was built from (`commands.md` §1.3)
    pub run: u64,                              // `SimRunKey::run` of the session run the recording started in (§2.5)
    pub bodies: Vec<BodyEntry>,                // body table in build order (§2.4)
    pub config: SimConfig,
    pub initial: SimState,                     // the state at the first recorded step (step field = its start step)
    pub initial_hash: ContentHash,             // state_hash(initial) (determinism.md §4)
    pub inputs: Vec<TimedInput>,               // ascending by step, then by list order within a step
    pub end_step: u64,                         // exclusive; the run covers steps [initial.step, end_step)
    pub checkpoints: Vec<Checkpoint>,          // at every step s with s % CHECKPOINT_INTERVAL == 0 and at end_step
    pub events: Vec<TimedEvent>,               // every event, ascending by step
    pub frames: Option<PositionFrames>,        // present when recorded with frames (§3)
    pub hash: ContentHash,                     // hash of the canonical encoding of all fields above, in declaration order
}

#[derive(Clone, Debug, PartialEq)]
pub struct TimedInput { pub step: u64, pub input: SimInput }

#[derive(Clone, Debug, PartialEq)]
pub struct TimedEvent { pub step: u64, pub event: SimEvent }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Checkpoint { pub step: u64, pub state_hash: ContentHash }

/// Interval of checkpoints in steps: 120 (one second at the default rate).
pub const CHECKPOINT_INTERVAL: u64 = 120;
```

### 2.1 Recording

- `sim.record_start { frames }` sets the recording flag. The recording starts from the current state (`initial`) and its hash.
- Each `sim.step` appends its inputs (with their step index) to `inputs` and each event to `events`. A checkpoint is appended at every step `s` that is a multiple of `CHECKPOINT_INTERVAL`, and at `end_step`, the step at which `sim.record_stop` closes the record.
- `sim.record_stop` closes the record at `end_step` and returns the `SimRecording`. It is stored as an immutable object of the project store under its `hash`, with no revision (§2.4), and a copy is cached in `derived`.
- The size of a recording is bounded: `MAX_RECORDING_BYTES` (512 MiB) counts the encoded `frames`, `inputs` and `events`. The
  command that would exceed it fails with `err:sim.limit_exceeded` (`details.limit = MAX_RECORDING_BYTES`) before the step runs.

```noema recording.checkpoint
def recording.is_checkpoint :: u64 -> u64 -> bool.
recording.is_checkpoint(Step, EndStep) := (Step rem 120) == 0 or Step == EndStep.
```

The literal `120` is `CHECKPOINT_INTERVAL`; `rem` is used on non-negative operands only. The predicate is the one of the field comment of `checkpoints` ("at every step `s` with `s % CHECKPOINT_INTERVAL == 0` and at `end_step`"), and §2.1 states it in the same terms.

### 2.2 Replay

```rust
pub fn replay(recording: &SimRecording) -> Result<ReplayResult, PhysError>;
pub struct ReplayResult { pub final_state: SimState, pub final_hash: ContentHash, pub events: Vec<TimedEvent> }
```

1. Verify `initial_hash == state_hash(initial)`, else `err:sim.recording_corrupt`.
2. Verify `hash` equals the hash of the record's encoding, else `err:sim.recording_corrupt`.
3. Run from `initial`: for each step `s` in `[initial.step, end_step)`, apply `inputs` of step `s` (in list order), run `sim_step`.
4. At each checkpoint step, compare `state_hash(state)` with the recorded checkpoint; the first mismatch returns
   `err:sim.replay_diverged` with `details.step`.
5. Compare the produced events with `events`, element by element; any difference is `err:sim.replay_diverged`.
6. Return `ReplayResult`. The final hash equals the hash at `end_step` recorded in the last checkpoint.

Exactness (REQ-PHY-037): a replay on the same target reproduces every checkpoint and every event; the same holds across the three
targets of `determinism.md` §6 for the golden scenes.

### 2.3 Loading untrusted records

A recording loaded from a file is untrusted. The replay checks in §2.2 steps 1 and 2 happen before any simulation work. Inputs that
reference a body, collider, field or target that does not exist are `err:sim.body_not_found` and the like at the step they are applied.
A recording whose `end_step < initial.step` or whose `inputs` contain a step outside the range is `err:sim.recording_corrupt`.

### 2.4 Body table, persistence and reload

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct BodyEntry {
    pub body: BodyRef,                 // the body, in build order of §4.2 of `sim-state.md`
    pub owner: Id<Node>,               // DATA node that carries the body
    pub origin: BodyOrigin,
    pub first_particle: u32,           // first particle index; 0 for rigid bodies
    pub particle_count: u32,           // particles of the body; 0 for rigid bodies
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BodyOrigin { Rigid, Anchored, ArticulatedBone(Id<Bone>), Chain, Mesh }
```

- A body table entry exists for every rigid body and every particle body. Its order is the build order, so `BodyRef` indices
  of the table equal those of `SimState`.
- Persistence: `sim.record_stop` writes the canonical encoding of the `SimRecording` (`encoding.md` §2) into the project store
  as an immutable object keyed by its `hash`. This writes no revision and changes no document (PER). `derived` may keep a copy.
- Lookup order of `replay`, `bake`, `sim.load_recording` and `qry:sim.recording_info`: `derived`, then the project store.
  If neither holds the hash, the result is `err:sim.recording_inactive`. A recording read from the store is untrusted and
  checked as in §2.3.

### 2.5 Run key and recording identity

- A recording has no authored id and no id prefix: `srn` is not allocated (rulings-r1 R3.5). The identity of a stored recording is
  its `hash` field, the hash of the canonical encoding of every other field in declaration order (§2, `encoding.md` §2).
- A live run is addressed by the run key `SimRunKey(pub u64)`, the `run` index of the session. `SimSession` holds the run index,
  starting at 1 at the first `sim.init` of the session, and increments it at every later `sim.init` and at every `sim.load_recording`
  that starts a session. It is session state, not persisted. The pair `(SimRunKey, StepIndex)` addresses the live state, where
  `StepIndex` is `SimState::step` (contracts §7.1).
- `sim.record_start` copies the run index into `SimRecording::run`. Two recordings of one run share `run` and differ in `hash`
  when their contents differ. Recordings are looked up by `hash` only (§2.4).
- The domain lifecycle pair `(Id<SimRecording>, StepIndex)` of `domain/lifecycle.md` §1.2 is replaced by `(SimRunKey, StepIndex)`
  under this rule (DEF-PHY-R2-130).

### cmd:sim.load_recording — Enter a session from a stored recording

- **Satisfies:** REQ-PHY-048
- **Gating:** REQ-PHY-048
- **Effects:** none
- **Limits:** none
- **Payload:** `LoadRecordingArgs { recording: ContentHash }` (`commands.md` §1.4)
- **Result:** `SimReceipt::Initialised { bodies, particles, constraints, colliders }`, counted from `initial`
- **Errors:** `err:sim.recording_inactive`, `err:sim.recording_corrupt`, `err:sim.recording_active`, `err:sim.job_active`, `err:physics.encoding_invalid` (the stored record fails the decoder rules of `encoding.md` §4; `reason`)
- **Undo:** None: session state.
- **Surfaces:** MCP tool `sim_load_recording`; CLI `eidovra sim load-recording`. UI: the load action of the recordings list.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ recording.found(State, Actor, Recording)` | `err:sim.recording_inactive` | `REQ-PHY-048` |
| 2 | `recording.hash_mismatch(State, Recording)` | `err:sim.recording_corrupt` | `REQ-PHY-048` |
| 3 | `sim.recording_active(State, Actor)` | `err:sim.recording_active` | `REQ-PHY-048` |
| 4 | `sim.job_active(State, Actor)` | `err:sim.job_active` | `REQ-PHY-048` |
| 5 | `recording.decoder_rule_failed(State, Recording)` | `err:physics.encoding_invalid` | `REQ-PHY-048` |
| 6 | `true` | `ok(sim.loaded_state(State, Actor, Recording), sim.initialised_receipt(State, recording.scope(State, Recording), recording.config(State, Recording)), [])` | `REQ-PHY-048` |

`details.reason` of row 5 names the decoder rule of encoding.md section 4. The new session has the recording's scope, `initial` state and config, mode `Paused`, no pending inputs, an empty event log and no recording flag, and replaces any existing session simulation only when no job and no recording is active (rows 3 and 4).

The new session has scope `recording.scope`, state `recording.initial`, config `recording.config`, mode `Paused`, no pending
inputs, an empty event log and no recording flag. It replaces any existing session simulation only when no job and no recording
is active.

## 3. Frames for deformation

### type:PositionFrames — Recorded particle positions per step

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct PositionFrames {
    pub stride: u32,                    // 1 for deformation sources (§3.2); the field is kept for future use and must be 1 in version 1
    pub particle_count: u32,            // particles of the simulation at recording time
    pub positions: Vec<Vec3>,           // frame-major: frame k occupies [k * particle_count, (k + 1) * particle_count), step initial.step + k
    pub rigid_count: u32,               // rigid bodies of the simulation at recording time, in build order
    pub rigid_poses: Vec<RigidPose>,    // frame-major: frame k occupies [k * rigid_count, (k + 1) * rigid_count)
    pub fields: Vec<Vec<Vec2>>,         // per vegetation field, cell displacement per frame (frame-major); empty vectors for water fields
}
```

### type:RigidPose — The pose of one rigid body in one frame

- **Owner:** PHY

A `Vec3` and a `Quat` (56 bytes per frame, section 3.1).

```rust
pub struct RigidPose { pub position: Vec3, pub rotation: Quat }
```

### 3.1 Layout

- Frame `k` holds the particle positions at the **start** of step `initial.step + k`, i.e. after `k` steps. Frame 0 is the initial
  state.
- Memory: `particle_count · 24 + rigid_count · 56` bytes per frame (a `RigidPose` is a `Vec3` and a `Quat`), plus the vegetation cell values; `MAX_RECORDING_BYTES` bounds the total.

### 3.2 Mapping to render time

Times are integer microseconds (`TimeUs` of ANI, `i64`). Let `r = step_rate` and let `s` be an absolute step index. All
arithmetic is in `i128`, with floor division:

```
time_us(s)   = (2 · s · 1_000_000 + r) / (2 · r)            time of step s, rounded to the nearest microsecond
frame(t_us)  = (t_us · r + 500_000) / 1_000_000 − initial.step   frame at time t_us, rounded to the nearest step
```

Because `|time_us(s) · r / 1e6 − s| <= r / 2e6 <= 5e-4`, `frame(time_us(s)) = s − initial.step` holds for every step. Both mappings are integer formulas with floor division, so no floating-point rounding enters them (ADR-0016); the exactness claim is the integer statement, checked by AC-PHY-039.3 over every frame index of the stated range. REN's
deformation source reads `frame(time_us)` (`rendering/pipeline.md` §4). A time after the last frame clamps to the last frame, and
a time before the first frame clamps to frame 0. `stride` is 1 in version 1.

Mapping to vertices: a `DeformableMesh` body takes the particles of its body table entry. Vertex `v` of its mesh is particle
`first_particle + v`, in object space (`rendering/pipeline.md` S1 unchanged otherwise). A rigid body takes its `RigidPose` of the
frame, at the index of its rigid body among the rigid bodies of the table.

## 4. Baked simulation

### 4.1 Sampling

`bake(recording, selection) -> Result<BakedChannels, PhysError>` replays the recording (§2.2) and samples the state at every
step `s` of `[initial.step, end_step]`, inclusive. A bake of an `N`-step recording therefore has `N + 1` keys per channel, the key
of step `s` at time `time_us(s)` of §3.2. `TimeUs` is `i64`. Sampling every step gives exact sampling of the simulated motion;
ANI owns any later reduction of keys (curve fitting or thinning), and PHY does not perform one.

### 4.2 Types

### type:BakedChannels — Channels produced from a recording

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct BakedChannels {
    pub recording_hash: ContentHash,           // the SimRecording this was baked from
    pub selection_hash: ContentHash,           // hash of the BakeSelection (below)
    pub channels: Vec<BakedChannel>,           // ascending by (target, property)
}

#[derive(Clone, Debug, PartialEq)]
pub struct BakedChannel {
    pub target: BakeTarget,
    pub property: BakedProperty,
    pub keys: Vec<BakedKey>,                   // ascending by time; N + 1 keys for an N-step recording (§4.1)
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BakeTarget { Node(Id<Node>), Bone(Id<Bone>) }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BakedProperty { Translation, Rotation }

#[derive(Clone, Debug, PartialEq)]
pub struct BakedKey { pub time_us: i64, pub value: BakedValue }

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum BakedValue { Vec3(Vec3), Quat(Quat) }

#[derive(Clone, Debug, PartialEq)]
pub struct BakeSelection {
    pub bodies: Vec<u32>,                      // rigid bodies: Translation (node origin, or bone head for an ArticulatedBone) and Rotation, in the frames of §4.2a; the target is Node for a Rigid or Anchored body and Bone for an ArticulatedBone (§2.4)
    pub chains: Vec<u32>,                      // chain body indices: each particle is a bone head (ChainSource::Bones) and gets Translation,
                                               // with Rotation from the rest direction of its bone to its segment (§4.3)
}
```

Selection rules. Each index of `bodies` names a rigid body whose `BodyOrigin` is `Rigid`, `Anchored` or `ArticulatedBone`. It bakes
`Translation` and `Rotation` of that body, with target `BakeTarget::Node(owner)` for `Rigid` and `Anchored` bodies and
`BakeTarget::Bone(b)` for `ArticulatedBone(b)`. The values follow the frames of §4.2a. Each index of `chains` names a chain body
(`BodyOrigin::Chain`) and bakes by §4.3. An index of `bodies` that names a chain or mesh body, or an index of `chains` that names any
other body, is `err:physics.invalid_parameter` with `path` `selection`. A body index that does not exist is `err:sim.body_not_found`.

### 4.2a Frames of baked values

A baked value is relative to the parent in the simulated pose, so replaying it under the same parent motion reproduces the simulated
motion, and on the rest asset it reproduces the rest pose. `W_p` is the parent's world transform in the simulation: for a node target,
the parent node's body frame when it has a body, else its rest world transform (`data-model/asset-node.md` §4); identity for the asset
root. For a bone target, `W_p` is the posed bone frame of the parent bone, and identity for the root bone.

- **`BakeTarget::Node(n)`** (`Translation` and `Rotation`): the parent-space local transform `L = W_p⁻¹ ∘ W_n` of node `n`, the
  `NodeTransform` of `data-model/asset-node.md` (`type:NodeTransform`), read as `TransformPart` values (`animation/model.md`). `W_n = B ∘ N⁻¹` is the node's
  world transform from the body transform `B` and body frame `N` of `bodies.md` §3.5. `Translation` is the node origin, not the centre of
  mass; replaying `W_p ∘ L` places the centre of mass at `B.translation` (AC-PHY-039.5). `Rotation` is the rotation of `L`.
- **`BakeTarget::Bone(b)`** (`BonePose` values, RIG `rigging/data-structures.md` §5.1, `BonePart`): let `F = B ∘ N_b⁻¹` be the posed bone
  frame, `L = W_p⁻¹ ∘ F` its parent-space transform, and `L_rest` the same value at the rest pose (`RestBone::head` and `RestBone::rest`,
  `sim-state.md` §4.1). Then `rotation r = conj(L_rest.rotation) ⊗ L.rotation` and `translation t = conj(L_rest.rotation) · (L.translation −
  L_rest.translation)`. This is the inverse of RIG's `q_local = R_rest ⊗ r`, `p_local = head + R_rest · t`. The translation is the posed head,
  not the centre of mass. At rest, `r` is the identity and `t` is zero, up to rounding.

### 4.3 Chain bake rules

- A `ChainSource::Bones` chain has one bone per segment. Bone `i` has head `p_i` (particle `i`) and, posed, the frame
  `F_i = (p_i, q_i ⊗ rest_i)`, where `rest_i` is `RestBone::rest` and `q_i` is the shortest-arc quaternion from the rest direction
  `u_rest = rest_i · X` to the current segment direction `u_cur = normalize(p_{i+1} − p_i)`:
  `q_i = normalize(1 + u_rest·u_cur, u_rest × u_cur)` (scalar first); when `1 + u_rest·u_cur < 1e-12`, `q_i` is the half turn about the axis
  of `colliders.md` §5.1 applied to `u_rest`. Particle `i` that is the head of bone `i` bakes `Translation` and `Rotation` to
  `BakeTarget::Bone(bone i)` by the bone rule of §4.2a, with `W_p` the posed frame `F_{i−1}` (identity for bone 0).
- The last particle `n` is the tail of the last bone. It bakes `Translation` only, to `BakeTarget::Bone` of the last bone, with the value
  `t = conj(rest_last) · ((p_n − p_{n−1}) − (tail_rest − head_rest))`, the posed segment vector minus the rest segment vector in the bone's
  rest frame.
- A `ChainSource::Polyline` chain bakes translations only: one `Translation` channel per chain, with target `BakeTarget::Node(owner)`,
  where `owner` is the node of the chain body (`BodyEntry::owner`, §2.4). Its key `i` is the arithmetic mean of the particle positions,
  summed left to right in particle index order in `f64` and divided by the particle count, then mapped to the parent space of §4.2a
  (`W_p⁻¹`; the identity for the asset root). Criterion AC-PHY-039.4. It has no `Rotation` channel and no bone target.

### 4.4 Ownership of the insertion

PHY produces `BakedChannels` as derived data. Writing them into a clip is a command of the owner of the target clip: ANI `clip.*` and
`key.*` commands take `BakedChannels` by content hash, and EDIT's `bake.*` commands materialise derived values into the project when the
user requests it (contracts §3, "materialized into `project` only by an explicit bake"). PHY defines no command that writes a clip.
The one write PHY makes to project data is the pin of §4.5, which stores the object and creates a root; it changes no document.

### 4.5 Pinned baked channels

A Recorded driver of ANI is project data and is evaluated from the project store only (contracts §3, ADR-0017, ADR-0660, ADR-0669), so the
`BakedChannels` it reads must be pinned there. The pin is the command below; it is the only path by which a baked object enters the project store.

### cmd:sim.pin_baked — Pin a baked channel set in the project store

- **Satisfies:** REQ-PHY-067
- **Gating:** REQ-PHY-067
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `PinBakedArgs { project: Id<Project>, baked: ContentHash }`
- **Result:** `SimReceipt::BakedPinned { hash }`, where `hash` is `baked`. When the pin table did not hold `baked`, the command also records one `Registry` revision on the `project` branch (see Undo); when it already held it, no revision is recorded.
- **Errors:** `err:validate.project_not_open` (DATA), `err:project.not_found` (PER), `err:sim.baked_inactive` (`baked` is in neither `derived` nor the project store; `details.hash`), `err:sim.baked_corrupt` (the object does not hash to `baked`, or does not decode; `details.reason`), `err:project.pin_limit` (PER; the pin would exceed `MAX_PINS_PER_PROJECT`; `details.limit`)
- **Undo:** None: `undoable = false`. The pin table is the hashed field `ProjectRoot::pins`, so a new pin is a root change that PER records as one `Registry` revision (pins are GC roots and stay `Registry`, `persistence/history-undo.md` §2.1) on the `project` branch (`persistence/object-model.md` §3.2, ADR-0875, REQ-PER-122); no authored document changes. A repeated pin of a held hash writes nothing and records no revision. Unlike `sim.record_stop`, this command is not revision-free.
- **Surfaces:** MCP tool `sim_pin_baked`; CLI `eidovra sim pin-baked`. UI: the pin action of a bake's entry in the recordings list.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `AC-ARCH-160.1` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `AC-ARCH-160.1` |
| 3 | `\+ baked.found(State, Project, Baked)` | `err:sim.baked_inactive` | `REQ-PHY-067` |
| 4 | `baked.hash_mismatch_or_undecodable(State, Baked)` | `err:sim.baked_corrupt` | `REQ-PHY-067` |
| 5 | `project.pin_held(State, Project, Baked)` | `ok(State, BakedPinned(Baked), [])` | `REQ-PHY-067` |
| 6 | `project.pin_table_full(State, Project)` | `err:project.pin_limit` | `REQ-PHY-067` |
| 7 | `true` | `ok(project.pinned_state(State, Project, Baked), BakedPinned(Baked), [Store(pin_baked(Baked, baked.store_missing(State, Project, Baked)))])` | `REQ-PHY-067` |

Row 7 adds `ObjectRef<BakedChannels> { hash: Baked }` to `ProjectRoot::pins` and records one non-undoable `Registry` revision, its project history entry being appended by the transition (ADR-1171, decisions D1 and D4); the encoding is written into the project store only when the store does not hold it (`baked.store_missing`). A repeated pin of a held hash (row 5) writes nothing and records no revision. The Errors field lists the project gate codes `err:validate.project_not_open` and `err:project.not_found`; rows 1 and 2 are the gate of AC-ARCH-160.1.

```rust
pub struct PinBakedArgs { pub project: Id<Project>, pub baked: ContentHash }
```

Algorithm:

1. Run the project gates. Look up `baked` in `derived`, then in the project store (the order of §2.4).
2. If neither holds it, return `err:sim.baked_inactive`.
3. Take the canonical encoding of the `BakedChannels` (`encoding.md` §2) and check that its derive-key hash equals `baked`
   (`encoding.md` §4 decoding rules). A mismatch or a decoding failure is `err:sim.baked_corrupt`.
4. Write the encoding into the project store as an immutable object keyed by `baked`. If the store already holds it, nothing is written.
5. If the pin table already holds `baked`, stop: nothing changes. If it holds `MAX_PINS_PER_PROJECT` pins, return `err:project.pin_limit` with `details.limit`. Otherwise add the root `ObjectRef<BakedChannels> { hash: baked }` to the project's pin table, `ProjectRoot::pins` (PER, `persistence/object-model.md`
   §2), and record one non-undoable `Registry` revision on the `project` branch (REQ-PER-122).

A pin root is released by PER at the first revision whose resulting documents no longer name the hash in any `ContentHash` field
(ANI `references.md` row A14). PHY defines no unpin command. ANI reads a pinned object by its hash from the project store, and
the derived store is never consulted for a Recorded driver (ADR-0669, ADR-0660). A Recorded driver whose object is not pinned is refused
by ANI with `err:anim.recording_not_pinned` before it is stored.

## 5. Exportable physical description

### type:PhysicalDescription — Static physical parameters of an asset

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct PhysicalDescription {
    pub solver: SolverSettings,
    pub bodies: Vec<BodyDescription>,           // build order
    pub colliders: Vec<ColliderDescription>,    // build order
    pub constraints: Vec<ConstraintDescription>,// build order
    pub force_fields: Vec<ForceField>,          // the SimConfig defaults
    pub displacement_fields: Vec<DisplacementFieldSpec>,
    pub hash: ContentHash,                      // of the canonical encoding of this value
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SolverSettings { pub step_rate: u32, pub substeps: u32, pub solver_iterations: u32, pub max_speed: f64 }

#[derive(Clone, Debug, PartialEq)]
pub struct BodyDescription {
    pub owner: Id<Node>,
    pub motion: MotionType,
    pub summary: BodySummary,                   // Rigid | Articulated { root: Id<Bone> } | Chain { particles: u32, bending: bool } | Mesh { vertices: u32 } | Anchored
    pub mass: f64,                              // kg (for chains and meshes: the total)
    pub inertia_diagonal: Vec3,                 // principal values in the body frame; zero for non-dynamic bodies
    pub drag_area: f64,
    pub material: PhysicalMaterial,
}

#[derive(Clone, Debug, PartialEq)]
pub enum BodySummary {
    Rigid,
    Articulated { root: Id<Bone> },
    Chain { particles: u32, bending: bool },
    Mesh { vertices: u32 },
    Anchored,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ColliderDescription {
    pub owner: ColliderOwner,
    pub shape: ColliderShape,
    pub local: Transform,
    pub role: ColliderRole,
    pub layer: u32,
    pub mask: u32,
    pub material: Option<PhysicalMaterial>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ConstraintDescription {
    pub kind: ConstraintKind,                   // authored form (`constraints.md` §1 with ConstraintRef resolved at build)
    pub break_force: Option<f64>,
}
```

- `describe(asset) -> PhysicalDescription` is a pure function of the authored data and the rest pose. It contains no `SimState`, no
  step index and no diagnostics. Its `hash` is the content hash of the canonical encoding (`determinism.md` §4 conventions).
- EXP embeds the description in its compiled package, in EXP's format (`export/`, `_interfaces.md`). An engine reconstructs the bodies,
  colliders and constraints from it. The engine is not required to reproduce PHY's results bit for bit; it is required to honour the
  same parameters (`export/`).

## 6. Preview fidelity

- A preview is the canonical CPU run (`determinism.md` §1). The viewport may draw the vegetation and water previews on the GPU
  (`rendering/`, ADR-0004). The GPU's sampled values equal the canonical field values bit for bit after the quantization boundary of
  ADR-0016 (criterion AC-PHY-037.3, class `exact`, no tolerance). A viewport without the GPU capability draws the canonical values
  instead; this is the missing-capability fallback of `contracts.md` §13 and not a correctness fallback.
