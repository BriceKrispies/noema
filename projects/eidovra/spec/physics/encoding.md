# Canonical encodings of hashed and stored types

Owner: PHY. Decision: ADR-0621 (framed encodings; derive-key hashes). Requirement: REQ-PHY-058. Test: TEST-PHY-113 and AC-PHY-058.1. Hash rules: `determinism.md` §4. Storage: `recording-modes.md` §2 (content-addressed objects).

## 1. Framing

Every encoded value is a frame:

```
frame   = tag: u8 | format_version: u16 | payload_len: u32 | payload: payload_len bytes
```

- All integers are little-endian. `u64` and `i128` fixed width. Lengths of `Vec`, `String` and `BTreeMap` are `u64` counts.
- `bool` is one byte, `0x00` or `0x01`; any other byte is a decode error. `Option<T>` is a `bool` followed by `T` when true.
- `f64` is its IEEE 754 bit pattern, little-endian, with `-0.0` written as `+0.0` (determinism.md §2 rule 9). NaN and infinities are
  invalid in every field and are rejected by the decoder.
- `Id<T>` is its `raw: u128` (16 bytes, little-endian; contracts §6). `ContentHash` is 32 bytes. `Vec2`, `Vec3`, `Quat` are their
  `f64` components in declaration order.
- A tuple is its positional fields in order, with no frame and no count (`(f64, f64)` is sixteen bytes). A fixed-length array (`[T; N]`) is its `N` elements in order with no count, and a `ContentHash` is its 32 bytes with no count (ADR-1167 follow-up, Q-E1 and Q-E2).
- Enums are a `u8` discriminant in declaration order, followed by the fields of the variant in declaration order.
- A struct without a row of its own in §2 is encoded as its fields in declaration order, with no frame of its own. A nested value
  (a field of a row) is encoded as its payload, without the frame of §1.
- `payload_len` must equal the number of bytes consumed by the payload decoder. A decoder reads the frame, decodes the payload, and
  rejects any trailing byte (`err:sim.recording_corrupt` for recordings; `err:physics.encoding_invalid` for other types).
- Canonical form: decoding then re-encoding returns the same bytes (ADR-0621). A decoder that accepts a non-canonical form (for
  example a `BTreeMap` with unsorted keys) rejects it.

## 2. Types

The row order and field order below are the Rust declaration order of the cited structs. A field present in a struct and absent
from its row, or the reverse, is a defect of this file (REQ-PHY-058, AC-PHY-058.2). A `hash` field of a struct is not part of its
payload: it is the content hash of the payload and is computed, not encoded.

| Tag | Type | `format_version` | Payload (in order) | Hash domain |
|---|---|---|---|---|
| `0x01` | `SimState` (`sim-state.md` §2) | 1 | `config: SimConfig`; `step: u64`; `particles: Vec<ParticleState>`; `rigids: Vec<RigidState>`; `constraints: Vec<ConstraintState>`; `colliders: Vec<ColliderState>`; `tick_accounted: i128`; `bodies: BTreeMap<BodyId, u32>`; `collider_ids: BTreeMap<ColliderId, u32>`; `anchor_ids: Vec<AnchorRef>`; `anchor_targets: Vec<Vec3>`; `anchor_rest: Vec<Vec3>`; `driver_targets: BTreeMap<BodyRef, Vec3>`; `trigger_overlaps: Vec<(u32, BodyRef)>`; `fields: Vec<FieldState>`; `applied: Vec<AppliedForce>`; `diagnostics: Diagnostics`. Maps are encoded as their entries in ascending key order. `ConstraintState` (each element): `kind: ResolvedConstraint`; `break_force: Option<f64>`; `alive: bool`; `lambda: f64`; `max_force: f64`; `rest_difference: Vec3`. `ColliderState` (each element): `shape: ColliderShape`; `role: ColliderRole`; `layer: u32`; `mask: u32`; `material: PhysicalMaterial`; `follows: ColliderFollow`; `local: Transform`; `base_world: Transform`. | `eidovra.phy.state.v1` |
| `0x02` | `SimRecording` (`recording-modes.md` §2) | 1 | `format_version: u32` (equal to the frame version 1; any other value is a decode error); `scope: SimScope`; `run: u64`; `bodies: Vec<BodyEntry>`; `config: SimConfig`; `initial: SimState`; `initial_hash: ContentHash`; `inputs: Vec<TimedInput>`; `end_step: u64`; `checkpoints: Vec<Checkpoint>`; `events: Vec<TimedEvent>`; `frames: Option<PositionFrames>`. `hash` is not in the payload (it is `ContentHash` of this row). | `eidovra.phy.recording.v1` |
| `0x03` | `BakedChannels` (`recording-modes.md` §4.2) | 1 | `recording_hash: ContentHash`; `selection_hash: ContentHash`; `channels: Vec<BakedChannel>` (each: `target: BakeTarget`; `property: BakedProperty`; `keys: Vec<BakedKey>`) | `eidovra.phy.baked.v1` |
| `0x04` | `PhysicalDescription` (`recording-modes.md` §5) | 1 | `solver: SolverSettings` (`step_rate: u32`; `substeps: u32`; `solver_iterations: u32`; `max_speed: f64`); `bodies: Vec<BodyDescription>` in build order; `colliders: Vec<ColliderDescription>` in build order; `constraints: Vec<ConstraintDescription>` in build order; `force_fields: Vec<ForceField>`; `displacement_fields: Vec<DisplacementFieldSpec>`. `hash` is not in the payload. | `eidovra.phy.description.v1` |
| `0x05` | `SimConfig` (`sim-state.md` §1) | 1 | `step_rate: u32`; `substeps: u32`; `solver_iterations: u32`; `max_speed: f64`; `force_fields: Vec<ForceField>`; `displacement_fields: Vec<DisplacementFieldSpec>`; `self_collide_joints: bool` | part of `0x01` |
| `0x06` | `RecordingEntry` (`queries.md` §2, `qry:sim.recordings`) | 1 | `hash: ContentHash`; `kind: RecordingKind` (`0` Recording; `1` Baked, followed by `recording: ContentHash` and `selection_hash: ContentHash`); `steps: u64`; `stored: StoreLocation` (`0` Object, `1` Derived, `2` Both) | listing only, not hashed |
| `0x07` | `PhysicsDefaults` | 1 | `material: PhysicalMaterial`; `force_fields: Vec<ForceField>` | `eidovra.phy.defaults.v1` |
| `0x08` | `SimJob` input of kind `Step` (`sim-jobs.md` §2) | 1 | `start_hash: ContentHash`; `steps: u64`; `captured_inputs: Vec<SimInput>`; `recording: Option<RecordingBuilder>`. The fields `job` (runtime id) and `kind` (the tag) are not in the payload. | `eidovra.phy.job.step.v1` |
| `0x09` | `SimJob` input of kind `Replay` (`sim-jobs.md` §2) | 1 | `recording: ContentHash` | `eidovra.phy.job.replay.v1` |
| `0x0A` | `SimJob` input of kind `Bake` (`sim-jobs.md` §2) | 1 | `recording: ContentHash`; `selection: BakeSelection` | `eidovra.phy.job.bake.v1` |
| `0x0B` | `StepOutput` (`sim-jobs.md` §2) | 1 | `state: SimState`; `events: Vec<TimedEvent>`; `recording: Option<RecordingBuilder>` | `eidovra.phy.job.step_output.v1` |
| `0x0C` | `ReplayResult` (`recording-modes.md` §2.2) | 1 | `final_state: SimState`; `final_hash: ContentHash`; `events: Vec<TimedEvent>` | `eidovra.phy.job.replay_result.v1` |
| `0x0D` | `RecordingBuilder` (`sim-jobs.md` §2) | 1 | `scope: SimScope`; `run: u64`; `bodies: Vec<BodyEntry>`; `config: SimConfig`; `initial: SimState`; `initial_hash: ContentHash`; `inputs: Vec<TimedInput>`; `checkpoints: Vec<Checkpoint>`; `events: Vec<TimedEvent>`; `frames: Option<PositionFrames>`; `end_step: u64` | `eidovra.phy.job.recording_builder.v1` |

- `SimState::diagnostics` is included in `0x01` and therefore in the state hash (`determinism.md` §4); `Diagnostics` is five `u64` counters
  (`speed_clamps`, `tunnel_risk`, `constraint_breaks`, `penetration_clipped`, `degenerate_projections`, in that order).
- The `SimRun` job boundary (`architecture/effects-jobs.md` §3.2) is defined by rows `0x08` to `0x0D`. The input bytes of a job are
  the frame of its input row (`0x08`, `0x09` or `0x0A`); they are the job's cache key and the bytes handed to a worker. The output
  bytes are the frame of `0x0B`, `0x0C` or `0x03` (`BakedChannels` for `Bake`). A `Step` job's start state is not in its input bytes:
  it is named by `start_hash` and is held in `derived` (`sim-jobs.md` §2).
- `SimRecording::bodies` and `SimRecording::checkpoints` keep their `recording-modes.md` §2 names.
- `ResolvedConstraint` (row `0x01`, `ConstraintState::kind`) is an enum of §1: the discriminant in declaration order of `constraints.md` §1, then the fields of the variant in declaration order. `Distance` 0: `a`, `b`, `rest`, `alpha`, `damping`; `Spring` 1: `a`, `b`, `rest`, `stiffness`, `damping_force`; `Ball` 2: `a`, `b`; `Hinge` 3: `a`, `b`, `axis_a`, `axis_b`, `limit`, `alpha`, `rest`; `ConeTwist` 4: `a`, `b`, `axis`, `y_axis`, `z_axis`, `swing_y`, `swing_z`, `twist_min`, `twist_max`, `alpha`, `rest`; `Anchor` 5: `body`, `target_index`, `alpha`; `AngularLimit` 6: `body`, `reference`, `axis`, `min`, `max`, `alpha`; `Bending` 7: `p0`, `p1`, `p2`, `alpha`; `Dihedral` 8: `p`, `rest_angle`, `alpha`. The `rest: Quat` of `Hinge` and `ConeTwist` is the build rotation `Q0` of `constraints.md` §1 (ADR-1167 follow-up, Q12), the last field of its variant, and is part of the state hash. An `Endpoint` is `target` (`EndpointTarget`, discriminant `Particle` 0, `Rigid` 1, then the `u32`) and `local`.
- `SimInput` has no row of its own and is encoded as a nested value: the discriminant in declaration order (`ApplyForce` 0, `ApplyImpulse` 1, `SetColliderTarget` 2, `SetAnchorTarget` 3, `SetDriverTarget` 4, `SetForceFields` 5, `FieldPoke` 6, `ReleaseForces` 7, `ReleaseAnchor` 8), then its fields in declaration order (`sim-state.md` §5).

## 3. Hashes

```
ContentHash(T) = blake3::derive_key(domain(T), frame(T))       (ADR-0621; ruling R3.1)
```

`frame(T)` is the full frame of §1, including the tag and version. The domain string is the one in §2 and changes with the
`format_version`: a version 2 of `SimState` uses `eidovra.phy.state.v2`. A recording's identity is `ContentHash(SimRecording)`.

## 4. Decoders and failure

| Condition | Result |
|---|---|
| Unknown tag, or a version other than the one listed | `err:physics.encoding_invalid` (`reason` = `unknown_tag` or `unsupported_version`) |
| Payload length mismatch, trailing byte, `bool` other than 0 or 1, NaN, infinity, unsorted map keys | `err:physics.encoding_invalid` (`reason` = `non_canonical`) |
| Stored recording fails its hash check on load | `err:sim.recording_corrupt` (`recording-modes.md` §2.4) |

Decoders never allocate beyond the `MAX_RECORDING_BYTES` bound of `sim-state.md` §8 for a single object.

## 5. Limits

- Encoded `SimRecording` is at most `MAX_RECORDING_BYTES` (512 MiB, `sim-state.md` §8). A recording that would exceed it is
  `err:sim.limit_exceeded` at store time.
- Each `Vec` count is checked against the corresponding `MAX_*` constant before allocation.

## 6. The encoder of `SimState`, `SimInput` and `RecordingBuilder` as definitions (WG-6754)

The blocks below restate §1 and the rows `0x01`, `0x08` and `0x0D` (with every row and type they use) as definitions over `array(u8)`, one block for each group of types. A value is the bytes of its payload; a Vec is a `u64` count and the elements in order; an `Option` is a `bool` and the value when true; an enum is a `u8` discriminant in declaration order and the fields of the variant; a struct is its fields in declaration order (§1). The readings the text leaves open are taken as written here and are rows of ledger WG-6754, each flagged where it changes the bytes:

- A tuple (`(f64, f64)` in `Hinge::limit`, `(u32, BodyRef)` in `trigger_overlaps`, `(K, V)` of a map entry) is its positional fields in order, with no frame and no count (§1; ADR-1167 follow-up, Q-E1, owner-approved 2026-12-12; row E1).
- A fixed-length array (`Dihedral::p`, `[u32; 4]`) is its elements in order, with no count, since the length is part of the type; a `ContentHash` is its 32 bytes, with no count (§1; ADR-1167 follow-up, Q-E2, owner-approved 2026-12-12; row E2).
- A `BTreeMap` is its `u64` count and its entries in ascending key order; the entry is the key then the value. The standard map of the language keeps its entries in the order of the key's structural comparison (`cmp`), which for `BodyId`, `ColliderId` and `BodyRef` is the derived `Ord` of the declaration, so the encoder reads `map.entries` in stored order (row E3).
- `Id<T>` is `raw: u128`, sixteen bytes little-endian (§1): the eight bytes of `lo` then the eight bytes of `hi` (`Id` is `hi: u64, lo: u64`). The big-endian `Id::to_bytes` of `data-model/identity.md` is another encoding and is not used here (row E4).
- `tick_accounted` is an `i128` (`sim-state.md` §2 and `sandbox-control.md` now declare it so, ADR-1167 follow-up, Q-E3), written as sixteen bytes two's complement (row E5).
- `f64` is `f64.bits` of the value with `-0.0` replaced by `+0.0` (`enc.nz`: the comparison `X == 0.0` holds for both zeros, so both give `+0.0`). `NaN` and the infinities are invalid in every field and never reach the encoder (`determinism.md` §5).

```noema enc.prims
def enc.empty :: array(u8).
enc.empty := array.empty().

def enc.join :: array(u8) -> array(u8) -> array(u8).
enc.join(A, B) := array.concat(A, B).

def enc.cat :: array(array(u8)) -> array(u8).
enc.cat(Xs) := array.fold(enc.join, enc.empty, Xs).

def enc.times256 :: int -> int -> int.
enc.times256(Acc, _) := Acc * 256.

def enc.pow256 :: int -> int.
enc.pow256(K) := array.fold(enc.times256, 1, array.range(0, K)).

def enc.wrap :: int -> int -> int.
enc.wrap(N, X) := ( X < 0 -> X + enc.pow256(N) ; X ).

def enc.byte_at :: int -> int -> u8.
enc.byte_at(X, K) := (X / enc.pow256(K)) rem 256.

def enc.le :: int -> int -> array(u8).
enc.le(N, X) := array.tabulate(N, K, enc.byte_at(enc.wrap(N, X), K)).

def enc.tag :: int -> array(u8).
enc.tag(N) := enc.le(1, N).

def enc.bool :: bool -> array(u8).
enc.bool(B) := ( B -> enc.tag(1) ; enc.tag(0) ).

def enc.u8 :: u8 -> array(u8).
enc.u8(X) := enc.le(1, X).

def enc.u32 :: u32 -> array(u8).
enc.u32(X) := enc.le(4, X).

def enc.u64 :: u64 -> array(u8).
enc.u64(X) := enc.le(8, X).

def enc.i128 :: int -> array(u8).
enc.i128(X) := enc.le(16, X).

def enc.count :: int -> array(u8).
enc.count(N) := enc.le(8, N).

def enc.nz :: f64 -> f64.
enc.nz(X) := ( X == 0.0 -> 0.0 ; X ).

def enc.f64 :: f64 -> array(u8).
enc.f64(X) := enc.le(8, f64.bits(enc.nz(X))).

def enc.id :: id(entity) -> array(u8).
enc.id(I) := enc.cat([ enc.le(8, lo(I)), enc.le(8, hi(I)) ]).

def enc.hash :: content_hash -> array(u8).
enc.hash(H) := case(H, [ ContentHash(B) => B ]).

def enc.frame :: int -> int -> array(u8) -> array(u8).
enc.frame(Tag, Version, Payload) := enc.cat([ enc.le(1, Tag), enc.le(2, Version), enc.le(4, array.len(Payload)), Payload ]).
```

```noema enc.geometry
def enc.v3 :: v3 -> array(u8).
enc.v3(V) := enc.cat([ enc.f64(x(V)), enc.f64(y(V)), enc.f64(z(V)) ]).

def enc.vec2 :: vec2 -> array(u8).
enc.vec2(V) := enc.cat([ enc.f64(x(V)), enc.f64(y(V)) ]).

def enc.quat :: quat -> array(u8).
enc.quat(Q) := enc.cat([ enc.f64(x(Q)), enc.f64(y(Q)), enc.f64(z(Q)), enc.f64(w(Q)) ]).

def enc.transform :: transform -> array(u8).
enc.transform(T) := enc.cat([ enc.v3(translation(T)), enc.quat(rotation(T)), enc.v3(scale(T)) ]).

def enc.aabb3 :: aabb3 -> array(u8).
enc.aabb3(B) := enc.cat([ enc.v3(min(B)), enc.v3(max(B)) ]).

def enc.rigid_pose :: rigid_pose -> array(u8).
enc.rigid_pose(P) := enc.cat([ enc.v3(position(P)), enc.quat(rotation(P)) ]).

def enc.fixed_u32 :: array(u32) -> array(u8).
enc.fixed_u32(Xs) := enc.cat(array.map(enc.u32, Xs)).

def enc.vec_v3 :: array(v3) -> array(u8).
enc.vec_v3(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.v3, Xs)) ]).

def enc.vec_vec2 :: array(vec2) -> array(u8).
enc.vec_vec2(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.vec2, Xs)) ]).

def enc.vec_f64 :: array(f64) -> array(u8).
enc.vec_f64(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.f64, Xs)) ]).

def enc.vec_u32 :: array(u32) -> array(u8).
enc.vec_u32(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.u32, Xs)) ]).

def enc.vec_rigid_pose :: array(rigid_pose) -> array(u8).
enc.vec_rigid_pose(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.rigid_pose, Xs)) ]).

def enc.opt_v3 :: option(v3) -> array(u8).
enc.opt_v3(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.v3(X) ]) ]).

def enc.opt_f64 :: option(f64) -> array(u8).
enc.opt_f64(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.f64(X) ]) ]).

def enc.opt_u32 :: option(u32) -> array(u8).
enc.opt_u32(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.u32(X) ]) ]).

def enc.opt_aabb3 :: option(aabb3) -> array(u8).
enc.opt_aabb3(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.aabb3(X) ]) ]).

def enc.vec_vec_vec2 :: array(array(vec2)) -> array(u8).
enc.vec_vec_vec2(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.vec_vec2, Xs)) ]).

def enc.limit :: pair(f64, f64) -> array(u8).
enc.limit(L) := enc.cat([ enc.f64(fst(L)), enc.f64(snd(L)) ]).


def enc.opt_limit :: option(pair(f64, f64)) -> array(u8).
enc.opt_limit(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.limit(X) ]) ]).
```

```noema enc.config
def enc.gust_spec :: gust_spec -> array(u8).
enc.gust_spec(G) := enc.cat([ enc.f64(amplitude(G)), enc.f64(frequency(G)), enc.f64(spatial_scale(G)), enc.u8(octaves(G)) ]).

def enc.seed :: seed -> array(u8).
enc.seed(S) := case(S, [ Seed(N) => enc.u64(N) ]).

def enc.wind_field :: wind_field -> array(u8).
enc.wind_field(W) := enc.cat([ enc.v3(base_velocity(W)), enc.gust_spec(gust(W)), enc.seed(seed(W)), enc.f64(air_density(W)), enc.f64(drag_coefficient(W)), enc.opt_aabb3(bounds(W)) ]).

def enc.force_field :: force_field -> array(u8).
enc.force_field(F) :=
    case(F, [ Gravity(A) => enc.cat([ enc.tag(0), enc.v3(A) ]),
              Wind(W) => enc.cat([ enc.tag(1), enc.wind_field(W) ]),
              LinearDrag(C) => enc.cat([ enc.tag(2), enc.f64(C) ]) ]).

def enc.vegetation_params :: vegetation_params -> array(u8).
enc.vegetation_params(P) := enc.cat([ enc.f64(stiffness(P)), enc.f64(damping(P)), enc.f64(wind_response(P)), enc.f64(push_gain(P)), enc.f64(push_radius(P)), enc.f64(max_displacement(P)), enc.f64(blade_height(P)) ]).

def enc.water_params :: water_params -> array(u8).
enc.water_params(P) := enc.cat([ enc.f64(wave_speed(P)), enc.f64(damping(P)) ]).

def enc.field_kind :: field_kind -> array(u8).
enc.field_kind(K) :=
    case(K, [ Vegetation(P) => enc.cat([ enc.tag(0), enc.vegetation_params(P) ]),
              Water(P) => enc.cat([ enc.tag(1), enc.water_params(P) ]) ]).

def enc.displacement_field_spec :: displacement_field_spec -> array(u8).
enc.displacement_field_spec(D) := enc.cat([ enc.vec2(origin(D)), enc.f64(cell_size(D)), enc.vec_u32(dims(D)), enc.field_kind(kind(D)) ]).

def enc.vec_force_field :: array(force_field) -> array(u8).
enc.vec_force_field(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.force_field, Xs)) ]).

def enc.vec_displacement_field_spec :: array(displacement_field_spec) -> array(u8).
enc.vec_displacement_field_spec(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.displacement_field_spec, Xs)) ]).

def enc.sim_config :: sim_config -> array(u8).
enc.sim_config(C) :=
    enc.cat([ enc.u32(step_rate(C)), enc.u32(substeps(C)), enc.u32(solver_iterations(C)), enc.f64(max_speed(C)),
              enc.vec_force_field(force_fields(C)), enc.vec_displacement_field_spec(displacement_fields(C)), enc.bool(self_collide_joints(C)) ]).
```

```noema enc.bodies
def enc.body_ref :: body_ref -> array(u8).
enc.body_ref(B) := case(B, [ Rigid(I) => enc.cat([ enc.tag(0), enc.u32(I) ]), Particle(I) => enc.cat([ enc.tag(1), enc.u32(I) ]) ]).

def enc.body_part :: body_part -> array(u8).
enc.body_part(P) :=
    case(P, [ Whole() => enc.tag(0), Bone(I) => enc.cat([ enc.tag(1), enc.id(I) ]), Particle(I) => enc.cat([ enc.tag(2), enc.u32(I) ]) ]).

def enc.body_id :: body_id -> array(u8).
enc.body_id(B) := enc.cat([ enc.id(owner(B)), enc.body_part(part(B)) ]).

def enc.collider_id :: collider_id -> array(u8).
enc.collider_id(C) := enc.cat([ enc.opt_u32(instance(C)), enc.id(collider(C)) ]).

def enc.anchor_ref :: anchor_ref -> array(u8).
enc.anchor_ref(A) :=
    case(A, [ Constraint(I) => enc.cat([ enc.tag(0), enc.id(I) ]),
              DeformablePin(N, P) => enc.cat([ enc.tag(1), enc.id(N), enc.u32(P) ]),
              RootPinned(N) => enc.cat([ enc.tag(2), enc.id(N) ]) ]).

def enc.particle_state :: particle_state -> array(u8).
enc.particle_state(P) := enc.cat([ enc.v3(position(P)), enc.v3(velocity(P)), enc.f64(inv_mass(P)), enc.f64(radius(P)) ]).

def enc.rigid_state :: rigid_state -> array(u8).
enc.rigid_state(R) :=
    enc.cat([ enc.v3(position(R)), enc.quat(orientation(R)), enc.v3(velocity(R)), enc.v3(angular_velocity(R)), enc.f64(inv_mass(R)), enc.v3(inv_inertia_body(R)) ]).

def enc.applied_force :: applied_force -> array(u8).
enc.applied_force(A) := enc.cat([ enc.body_ref(body(A)), enc.v3(force(A)), enc.u32(remaining_steps(A)) ]).

def enc.field_state :: field_state -> array(u8).
enc.field_state(F) := enc.cat([ enc.vec_vec2(d(F)), enc.vec_vec2(v(F)), enc.vec_f64(eta(F)), enc.vec_f64(eta_v(F)) ]).

def enc.diagnostics :: diagnostics -> array(u8).
enc.diagnostics(D) := enc.cat([ enc.u64(speed_clamps(D)), enc.u64(tunnel_risk(D)), enc.u64(constraint_breaks(D)), enc.u64(penetration_clipped(D)), enc.u64(degenerate_projections(D)) ]).

def enc.body_entry_origin :: body_origin -> array(u8).
enc.body_entry_origin(O) :=
    case(O, [ Rigid() => enc.tag(0), Anchored() => enc.tag(1), ArticulatedBone(I) => enc.cat([ enc.tag(2), enc.id(I) ]), Chain() => enc.tag(3), Mesh() => enc.tag(4) ]).

def enc.body_entry :: body_entry -> array(u8).
enc.body_entry(E) := enc.cat([ enc.body_ref(body(E)), enc.id(owner(E)), enc.body_entry_origin(origin(E)), enc.u32(first_particle(E)), enc.u32(particle_count(E)) ]).

def enc.map_entry_body :: pair(body_id, u32) -> array(u8).
enc.map_entry_body(E) := enc.cat([ enc.body_id(fst(E)), enc.u32(snd(E)) ]).

def enc.map_entry_collider :: pair(collider_id, u32) -> array(u8).
enc.map_entry_collider(E) := enc.cat([ enc.collider_id(fst(E)), enc.u32(snd(E)) ]).

def enc.map_entry_driver :: pair(body_ref, v3) -> array(u8).
enc.map_entry_driver(E) := enc.cat([ enc.body_ref(fst(E)), enc.v3(snd(E)) ]).

def enc.trigger_overlap :: pair(u32, body_ref) -> array(u8).
enc.trigger_overlap(E) := enc.cat([ enc.u32(fst(E)), enc.body_ref(snd(E)) ]).

def enc.vec_particle_state :: array(particle_state) -> array(u8).
enc.vec_particle_state(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.particle_state, Xs)) ]).

def enc.vec_rigid_state :: array(rigid_state) -> array(u8).
enc.vec_rigid_state(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.rigid_state, Xs)) ]).

def enc.vec_anchor_ref :: array(anchor_ref) -> array(u8).
enc.vec_anchor_ref(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.anchor_ref, Xs)) ]).

def enc.vec_field_state :: array(field_state) -> array(u8).
enc.vec_field_state(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.field_state, Xs)) ]).

def enc.vec_applied_force :: array(applied_force) -> array(u8).
enc.vec_applied_force(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.applied_force, Xs)) ]).

def enc.vec_body_entry :: array(body_entry) -> array(u8).
enc.vec_body_entry(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.body_entry, Xs)) ]).

def enc.vec_trigger_overlap :: array(pair(u32, body_ref)) -> array(u8).
enc.vec_trigger_overlap(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.trigger_overlap, Xs)) ]).

def enc.map_body :: map(body_id, u32) -> array(u8).
enc.map_body(M) := enc.cat([ enc.count(map.size(M)), enc.cat(array.map(enc.map_entry_body, map.entries(M))) ]).

def enc.map_collider :: map(collider_id, u32) -> array(u8).
enc.map_collider(M) := enc.cat([ enc.count(map.size(M)), enc.cat(array.map(enc.map_entry_collider, map.entries(M))) ]).

def enc.map_driver :: map(body_ref, v3) -> array(u8).
enc.map_driver(M) := enc.cat([ enc.count(map.size(M)), enc.cat(array.map(enc.map_entry_driver, map.entries(M))) ]).
```

```noema enc.constraints
def enc.endpoint_target :: endpoint_target -> array(u8).
enc.endpoint_target(T) := case(T, [ Particle(I) => enc.cat([ enc.tag(0), enc.u32(I) ]), Rigid(I) => enc.cat([ enc.tag(1), enc.u32(I) ]) ]).

def enc.endpoint :: endpoint -> array(u8).
enc.endpoint(E) := enc.cat([ enc.endpoint_target(target(E)), enc.v3(local(E)) ]).

def enc.opt_endpoint :: option(endpoint) -> array(u8).
enc.opt_endpoint(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.endpoint(X) ]) ]).

def enc.constraint_kind :: constraint_kind -> array(u8).
enc.constraint_kind(K) :=
    case(K, [
        Distance(A, B, Rest, Alpha, Damping) => enc.cat([ enc.tag(0), enc.endpoint(A), enc.endpoint(B), enc.f64(Rest), enc.f64(Alpha), enc.f64(Damping) ]),
        Spring(A, B, Rest, Stiffness, DampingForce) => enc.cat([ enc.tag(1), enc.endpoint(A), enc.endpoint(B), enc.f64(Rest), enc.f64(Stiffness), enc.f64(DampingForce) ]),
        Ball(A, B) => enc.cat([ enc.tag(2), enc.endpoint(A), enc.endpoint(B) ]),
        Hinge(A, B, AxisA, AxisB, Limit, Alpha, Rest) => enc.cat([ enc.tag(3), enc.endpoint(A), enc.endpoint(B), enc.v3(AxisA), enc.v3(AxisB), enc.opt_limit(Limit), enc.f64(Alpha), enc.quat(Rest) ]),
        ConeTwist(A, B, Axis, Y, Z, SwingY, SwingZ, TwistMin, TwistMax, Alpha, Rest) =>
            enc.cat([ enc.tag(4), enc.endpoint(A), enc.endpoint(B), enc.v3(Axis), enc.v3(Y), enc.v3(Z), enc.f64(SwingY), enc.f64(SwingZ), enc.f64(TwistMin), enc.f64(TwistMax), enc.f64(Alpha), enc.quat(Rest) ]),
        Anchor(Body, TargetIndex, Alpha) => enc.cat([ enc.tag(5), enc.endpoint(Body), enc.u32(TargetIndex), enc.f64(Alpha) ]),
        AngularLimit(Body, Reference, Axis, Min, Max, Alpha) => enc.cat([ enc.tag(6), enc.endpoint(Body), enc.opt_endpoint(Reference), enc.v3(Axis), enc.f64(Min), enc.f64(Max), enc.f64(Alpha) ]),
        Bending(P0, P1, P2, Alpha) => enc.cat([ enc.tag(7), enc.u32(P0), enc.u32(P1), enc.u32(P2), enc.f64(Alpha) ]),
        Dihedral(P, RestAngle, Alpha) => enc.cat([ enc.tag(8), enc.fixed_u32(P), enc.f64(RestAngle), enc.f64(Alpha) ]) ]).

def enc.constraint_state :: constraint_state -> array(u8).
enc.constraint_state(C) :=
    enc.cat([ enc.constraint_kind(kind(C)), enc.opt_f64(break_force(C)), enc.bool(alive(C)), enc.f64(lambda(C)), enc.f64(max_force(C)), enc.v3(rest_difference(C)) ]).

def enc.vec_constraint_state :: array(constraint_state) -> array(u8).
enc.vec_constraint_state(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.constraint_state, Xs)) ]).
```

```noema enc.colliders
def enc.collider_shape :: collider_shape -> array(u8).
enc.collider_shape(S) :=
    case(S, [
        Sphere(R) => enc.cat([ enc.tag(0), enc.f64(R) ]),
        Capsule(A, B, R) => enc.cat([ enc.tag(1), enc.v3(A), enc.v3(B), enc.f64(R) ]),
        Box(H) => enc.cat([ enc.tag(2), enc.v3(H) ]),
        Cylinder(R, Hh) => enc.cat([ enc.tag(3), enc.f64(R), enc.f64(Hh) ]),
        Prism(Vs, Y0, Y1) => enc.cat([ enc.tag(4), enc.vec_vec2(Vs), enc.f64(Y0), enc.f64(Y1) ]),
        Ellipsoid(Rd) => enc.cat([ enc.tag(5), enc.v3(Rd) ]),
        ConvexHull(Vs) => enc.cat([ enc.tag(6), enc.vec_v3(Vs) ]),
        Plane(N, O) => enc.cat([ enc.tag(7), enc.v3(N), enc.f64(O) ]),
        Heightfield(Nx, Nz, Cell, Hs) => enc.cat([ enc.tag(8), enc.u32(Nx), enc.u32(Nz), enc.f64(Cell), enc.vec_f64(Hs) ]) ]).

def enc.collider_role :: collider_role -> array(u8).
enc.collider_role(R) := case(R, [ Solid() => enc.tag(0), Trigger() => enc.tag(1) ]).

def enc.physical_material :: physical_material -> array(u8).
enc.physical_material(M) :=
    enc.cat([ enc.f64(density(M)), enc.f64(youngs_modulus(M)), enc.f64(damping(M)), enc.f64(static_friction(M)), enc.f64(dynamic_friction(M)), enc.f64(restitution(M)), enc.f64(thickness(M)) ]).

def enc.collider_follow :: collider_follow -> array(u8).
enc.collider_follow(F) := case(F, [ Fixed() => enc.tag(0), Rigid(I) => enc.cat([ enc.tag(1), enc.u32(I) ]), Particle(I) => enc.cat([ enc.tag(2), enc.u32(I) ]) ]).

def enc.collider_state :: collider_state -> array(u8).
enc.collider_state(C) :=
    enc.cat([ enc.collider_shape(shape(C)), enc.collider_role(role(C)), enc.u32(layer(C)), enc.u32(mask(C)), enc.physical_material(material(C)),
              enc.collider_follow(follows(C)), enc.transform(local(C)), enc.transform(base_world(C)) ]).

def enc.vec_collider_state :: array(collider_state) -> array(u8).
enc.vec_collider_state(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.collider_state, Xs)) ]).
```

```noema enc.sim_state
def enc.sim_state :: sim_state -> array(u8).
enc.sim_state(S) :=
    enc.cat([ enc.sim_config(config(S)), enc.u64(step(S)), enc.vec_particle_state(particles(S)), enc.vec_rigid_state(rigids(S)),
              enc.vec_constraint_state(constraints(S)), enc.vec_collider_state(colliders(S)), enc.i128(tick_accounted(S)),
              enc.map_body(bodies(S)), enc.map_collider(collider_ids(S)), enc.vec_anchor_ref(anchor_ids(S)),
              enc.vec_v3(anchor_targets(S)), enc.vec_v3(anchor_rest(S)), enc.map_driver(driver_targets(S)),
              enc.vec_trigger_overlap(trigger_overlaps(S)), enc.vec_field_state(fields(S)), enc.vec_applied_force(applied(S)),
              enc.diagnostics(diagnostics(S)) ]).

def enc.sim_state_frame :: sim_state -> array(u8).
enc.sim_state_frame(S) := enc.frame(1, 1, enc.sim_state(S)).

def enc.state_hash :: sim_state -> content_hash.
enc.state_hash(S) := ContentHash(std.hash.blake3_derive_key("eidovra.phy.state.v1", enc.sim_state_frame(S))).
```

```noema enc.sim_input
def enc.sim_input :: sim_input -> array(u8).
enc.sim_input(I) :=
    case(I, [
        ApplyForce(B, F, Steps) => enc.cat([ enc.tag(0), enc.body_ref(B), enc.v3(F), enc.u32(Steps) ]),
        ApplyImpulse(B, J, At) => enc.cat([ enc.tag(1), enc.body_ref(B), enc.v3(J), enc.opt_v3(At) ]),
        SetColliderTarget(C, T) => enc.cat([ enc.tag(2), enc.u32(C), enc.transform(T) ]),
        SetAnchorTarget(T, P) => enc.cat([ enc.tag(3), enc.u32(T), enc.v3(P) ]),
        SetDriverTarget(B, P) => enc.cat([ enc.tag(4), enc.body_ref(B), enc.v3(P) ]),
        SetForceFields(Fs) => enc.cat([ enc.tag(5), enc.vec_force_field(Fs) ]),
        FieldPoke(F, Cell, Amount) => enc.cat([ enc.tag(6), enc.u32(F), enc.vec_u32(Cell), enc.f64(Amount) ]),
        ReleaseForces() => enc.tag(7),
        ReleaseAnchor(T) => enc.cat([ enc.tag(8), enc.u32(T) ]) ]).

def enc.vec_sim_input :: array(sim_input) -> array(u8).
enc.vec_sim_input(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.sim_input, Xs)) ]).
```

```noema enc.recording
def enc.sim_event :: sim_event -> array(u8).
enc.sim_event(E) :=
    case(E, [
        ConstraintBroken(C, Step, Force) => enc.cat([ enc.tag(0), enc.u32(C), enc.u64(Step), enc.f64(Force) ]),
        Contact(A, B, Step, Points, Impulse) => enc.cat([ enc.tag(1), enc.opt_body_ref(A), enc.opt_body_ref(B), enc.u64(Step), enc.u8(Points), enc.f64(Impulse) ]),
        TriggerEntered(C, B, Step) => enc.cat([ enc.tag(2), enc.u32(C), enc.body_ref(B), enc.u64(Step) ]),
        TriggerLeft(C, B, Step) => enc.cat([ enc.tag(3), enc.u32(C), enc.body_ref(B), enc.u64(Step) ]) ]).

def enc.opt_body_ref :: option(body_ref) -> array(u8).
enc.opt_body_ref(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.body_ref(X) ]) ]).

def enc.sim_scope :: sim_scope -> array(u8).
enc.sim_scope(S) := case(S, [ Asset(I) => enc.cat([ enc.tag(0), enc.id(I) ]), Scene(I) => enc.cat([ enc.tag(1), enc.id(I) ]) ]).

def enc.timed_input :: timed_input -> array(u8).
enc.timed_input(T) := enc.cat([ enc.u64(step(T)), enc.sim_input(input(T)) ]).

def enc.checkpoint :: checkpoint -> array(u8).
enc.checkpoint(C) := enc.cat([ enc.u64(step(C)), enc.hash(state_hash(C)) ]).

def enc.timed_event :: timed_event -> array(u8).
enc.timed_event(T) := enc.cat([ enc.u64(step(T)), enc.sim_event(event(T)) ]).

def enc.position_frames :: position_frames -> array(u8).
enc.position_frames(P) :=
    enc.cat([ enc.u32(stride(P)), enc.u32(particle_count(P)), enc.vec_v3(positions(P)), enc.u32(rigid_count(P)), enc.vec_rigid_pose(rigid_poses(P)), enc.vec_vec_vec2(fields(P)) ]).

def enc.vec_timed_input :: array(timed_input) -> array(u8).
enc.vec_timed_input(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.timed_input, Xs)) ]).

def enc.vec_checkpoint :: array(checkpoint) -> array(u8).
enc.vec_checkpoint(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.checkpoint, Xs)) ]).

def enc.vec_timed_event :: array(timed_event) -> array(u8).
enc.vec_timed_event(Xs) := enc.cat([ enc.count(array.len(Xs)), enc.cat(array.map(enc.timed_event, Xs)) ]).

def enc.opt_position_frames :: option(position_frames) -> array(u8).
enc.opt_position_frames(O) := case(O, [ None() => enc.tag(0), Some(X) => enc.cat([ enc.tag(1), enc.position_frames(X) ]) ]).

def enc.recording_builder :: recording_builder -> array(u8).
enc.recording_builder(B) :=
    enc.cat([ enc.sim_scope(scope(B)), enc.u64(run(B)), enc.vec_body_entry(bodies(B)), enc.sim_config(config(B)), enc.sim_state(initial(B)),
              enc.hash(initial_hash(B)), enc.vec_timed_input(inputs(B)), enc.vec_checkpoint(checkpoints(B)), enc.vec_timed_event(events(B)),
              enc.opt_position_frames(frames(B)), enc.u64(end_step(B)) ]).

def enc.recording_builder_frame :: recording_builder -> array(u8).
enc.recording_builder_frame(B) := enc.frame(13, 1, enc.recording_builder(B)).

def enc.opt_recording_builder :: option(recording_builder) -> array(u8).
enc.opt_recording_builder(O) := case(O, [ None() => enc.tag(0), Some(B) => enc.cat([ enc.tag(1), enc.recording_builder(B) ]) ]).

def enc.step_job_input :: content_hash -> u64 -> array(sim_input) -> option(recording_builder) -> array(u8).
enc.step_job_input(Start, Steps, Inputs, Rec) :=
    enc.frame(8, 1, enc.cat([ enc.hash(Start), enc.u64(Steps), enc.vec_sim_input(Inputs), enc.opt_recording_builder(Rec) ])).

def enc.replay_job_input :: content_hash -> array(u8).
enc.replay_job_input(Recording) := enc.frame(9, 1, enc.hash(Recording)).

def enc.bake_selection :: bake_selection -> array(u8).
enc.bake_selection(Sel) := enc.cat([ enc.vec_u32(bodies(Sel)), enc.vec_u32(chains(Sel)) ]).

def enc.bake_job_input :: content_hash -> bake_selection -> array(u8).
enc.bake_job_input(Recording, Sel) := enc.frame(10, 1, enc.cat([ enc.hash(Recording), enc.bake_selection(Sel) ])).
```

The hash of a state is `enc.state_hash`, the BLAKE3 derive-key hash of the frame with the context of row `0x01` (§3, `eidovra.phy.state.v1`); it is the `start_hash` of a `Step` job (`sim-jobs.md` §2) and the `state_hash` of a checkpoint. `std.hash.blake3_derive_key(Context, Bytes)` is the standard-library function of WG-6753: it takes the context string and the bytes and returns the 32 bytes of the hash as `array(u8)`.

### 6.1 Worked examples

| Value | Bytes (hexadecimal) |
|---|---|
| `enc.f64(-0.0)` and `enc.f64(0.0)` | `0000000000000000` |
| `enc.f64(1.0)` | `000000000000f03f` |
| `enc.f64(-9.81)` | `1f85eb51b89e23c0` |
| `enc.i128(-1)` | `ffffffffffffffffffffffffffffffff` |
| a `Hinge` limit `Some((-0.5, 0.5))` (17 bytes, Q-E1) | `01` `000000000000e0bf` `000000000000e03f` |
| a `Dihedral` `p = [1, 2, 3, 4]` (16 bytes, no count, Q-E2) | `01000000` `02000000` `03000000` `04000000` |
| a `ContentHash` (Q-E2) | its 32 bytes, nothing else (length 32) |
| `enc.i128` of `tick_accounted = 2^63 + 5` (Q-E3) | `0500000000000080` `0000000000000000` |
| `enc.frame(1, 1, [])` | `010100` `00000000` |
| `enc.sim_input(ReleaseForces())` | `07` |
| `enc.sim_input(ApplyForce(Rigid(2), (1, 0, 0), 3))` (34 bytes) | `00` `00` `02000000` `000000000000f03f` `0000000000000000` `0000000000000000` `03000000` |
| `enc.sim_config(default_config())` (62 bytes) | `78000000` `04000000` `01000000` `0000000000003440` `0100000000000000` `00` `0000000000000000` `1f85eb51b89e23c0` `0000000000000000` `0000000000000000` `00` |
