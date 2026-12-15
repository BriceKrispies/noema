# Rigging data structures

Owner: RIG. Index: [index.md](index.md). Interfaces: [_interfaces.md](_interfaces.md).

This file defines every RIG-owned value type, the constants that bound them, and the structural
requirements every skeleton, bone, joint limit, pose, socket, contact point and skin payload must
satisfy at rest. Behaviour (evaluation, solving, deforming) is in the other RIG files. Persistence
encoding is DATA's (`data-model/components.md`, `data-model/serialization.md`); the Rust types below
are the in-memory form, and DATA's canonical encoding maps them field by field in declaration order.

Conventions used throughout RIG:

- All domain values are `f64` (contracts §10). Angles are radians. Lengths are metres.
- Skeleton space is the object space of the node that carries the `Skeleton` component (contracts
  §7.2 "Object"). Every position stored in a skeleton, a socket, a contact point or an IK target that
  is not explicitly bone-local is in skeleton space.
- Bone-local space follows contracts §7.2: origin at the bone head, +X from head to tail, +Y the
  bone's up vector at rest, +Z = X × Y. The up vector at rest is defined by `R_rest` of transform-fk.md §1.2.
- Quaternions are unit quaternions `(x, y, z, w)`, written `q = w + xi + yj + zk`. Rotation of a
  vector by `q` is `q v q*`. `canon(q)` negates `q` when the first non-zero component of `(w, x, y, z)` is
  negative; `q` and `−q` are the same rotation. `normalize(p) = p / sqrt(p · p)`.
- Identifiers `Id<T>` and their prefixes (`bon_` for `Bone`, `sck_` for `Socket`) are DATA's
  (`data-model/prefixes.md`, ADR-0200). `BoneId` is the alias `Id<Bone>` (section 4.1). `IkChain` and `ContactPoint`
  have no `Id`: they are keyed by `RigName` inside their skeleton (ik.md §1).
- Rust-level shapes in this area are the shape of the code that Noema emits from the Noema definitions of
  RIG (ADR-0015). `OrdMap`, `SmolStr` and `Vec` name Noema's ordered map, short string and list; `Vec3`, `Quat`,
  `Transform` and `Affine3` are GEO's own types (rulings-r1 R1.3). No RIG type holds a third-party crate type.
- Reductions. There is no exemption from the core reduction rule: every reduction over a list whose
  length varies (a sum, an extremum, a covariance, a mean) is `fixed_tree_reduce(items, op)` (contracts §10.5,
  ADR-1065, ADR-1075, performance/parallelism.md §2). Its tree is `ReductionTree::new(items.len())`, so the
  tree shape depends only on the number of terms `n` of that list. For `n ≤ 1024` (`CHUNK_LEN`) the tree is one
  chunk, which `fixed_tree_reduce` folds from left to right in list order. RIG reductions and their term counts:
  the palette sums of skinning.md §3 (`m ≤ 4`); the normalisation sum of skinning.md §4.1 (the kept entries,
  at most 4); the composed-origin sum of skinning.md §5 (`k ≤ 16`); the bone extremum of generation.md §3.1
  (at most `RIG_MAX_BONES` = 256 terms); the vertex mean and covariance of generation.md §2.3 (`V` terms,
  the full tree when `V > 1024`). A sum over a fixed number of components (a dot product, a vector, a
  quaternion) is written in component order.
- Routing. Every command payload of this area carries `document: Id<Document>` (DATA) before `asset` and
  `node`, so that routing never searches (rulings-r1 R3.6; commands.md §1.7).

## 1. Constants

Every numeric limit and tolerance used by RIG is named here once. Other RIG files refer to these
names.

| Name | Value | Unit | Meaning |
|---|---|---|---|
| `RIG_MAX_BONES` | `256` | bones per skeleton | Export index is a `u8` (§6 of skinning.md), so 256 is the hard maximum. |
| `RIG_MAX_IK_CHAINS` | `64` | chains per skeleton | Chains are solved in key order (commands.md, `cmd:ik.chain_create`). |
| `RIG_MAX_CHAIN_BONES` | `32` | bones per chain | Links of one IK chain, root to end effector. |
| `RIG_MAX_SOCKETS` | `256` | sockets per asset | Counted over all `Sockets` components of the asset. |
| `RIG_MAX_CONTACTS` | `32` | contact points per skeleton | Foot and ground contacts. |
| `RIG_MAX_NAME_BYTES` | `64` | bytes | Bone, chain, socket and contact names. |
| `RIG_NAME_GRAMMAR` | `[a-z][a-z0-9_]*` | regular expression | Name grammar for all RIG names. |
| `RIG_BONE_LENGTH_MIN` | `1e-3` | m | Shorter bones are zero-length for RIG. |
| `RIG_BONE_LENGTH_MAX` | `1e4` | m | Equal to `SHAPE_DIM_MAX` of GEO. |
| `RIG_SWING_MAX` | `1.5` | rad | Largest accepted swing half-angle on either axis of a ball joint (just below pi/2; transform-fk.md §3.3). |
| `RIG_TWIST_LIMIT` | `pi` | rad | Twist limits lie in `[-pi, pi]`. |
| `RIG_EPS_ANGLE` | `1e-12` | rad | A rotation angle or a vector length below this value is degenerate. |
| `RIG_EPS_FRAME` | `1e-9` | m | Tolerance for "the same point" in skeleton space (IK reach tests, socket frames, root origin). |
| `RIG_IK_DEFAULT_ITERATIONS` | `64` | iterations | Default for `IkChain::iterations`. |
| `RIG_IK_MAX_ITERATIONS` | `256` | iterations | Largest accepted `IkChain::iterations`. |
| `RIG_IK_DEFAULT_TOLERANCE` | `1e-7` | m | Default for `IkChain::tolerance`. |
| `RIG_IK_TOLERANCE_RANGE` | `[1e-9, 1e-3]` | m | Accepted range of `IkChain::tolerance`. |
| `RIG_SKIN_MAX_INFLUENCES` | `4` | influences per vertex | Hard limit (REQ-RIG-031, ADR-0558). |
| `RIG_SKIN_RAW_MAX_INFLUENCES` | `32` | raw entries per vertex | Largest raw list accepted by a write before normalisation (commands.md §3). |
| `RIG_SKIN_WEIGHT_SUM` | `65535` | integer | Sum of exported quantized weights per vertex (REQ-RIG-032). |
| `RIG_SKIN_WEIGHT_SUM_TOLERANCE` | `1e-12` | dimensionless | Equal to GEO `GEO_EPS_WEIGHT`; weight sums are checked against 1 within it. |
| `RIG_SKIN_SET_MAX_RAW_INFLUENCES` | `131072` | raw influences per `cmd:skin.set_weights` | Sum of the influence-list lengths of all entries of one command. A raw influence is 24 bytes in canonical encoding (16-byte `Id<Bone>`, 8-byte `f64`), so 131072 entries take 3 145 728 bytes, and with 8 bytes of header per entry (at most 65 536 entries) the command stays below the 4 MiB envelope limit (rulings-r1 R2.11). |
| `RIG_AUTO_WEIGHT_MAX_VERTICES` | `262144` | vertices | Largest mesh accepted by `cmd:skin.auto_weights` in one command, inline and as a job (generation.md section 3.2, ADR-0567). `MAX_MESH_VERTICES` is not admitted by automatic weights. |
| `RIG_AUTO_MAX_BONES` | `64` | bones | Largest skeleton accepted by automatic weights. |
| `RIG_JOB_VERTEX_THRESHOLD` | `4096` | vertices | `cmd:skin.auto_weights` runs as an `Effect::Job` at or above this vertex count and inline below it (commands.md §4.4; ADR-1063, ADR-0471). The skin evaluation query is never a job: it runs inline, bounded by `MAX_MESH_VERTICES` (skinning.md §9; ADR-0564). |
| `RIG_FPGS_MAX_POINTS` | `64` | joints | Upper bound of the farthest-point skeleton of automatic generation (generation.md). |
| `RIG_GAIT_MIN_LEGS` | `2` | legs | Locomotion generator accepts 2 to 8 legs. |
| `RIG_GAIT_MAX_LEGS` | `8` | legs | See above. |
| `RIG_GAIT_CYCLE_STEPS_MIN` | `8` | simulation steps | Shortest gait cycle. Accepted cycle lengths are multiples of 4 (retarget-locomotion.md §3.3). |
| `RIG_GAIT_CYCLE_STEPS_MAX` | `65536` | simulation steps | Longest gait cycle. |
| `RIG_GAIT_MAX_STEP` | `1048576` | simulation steps | Largest step accepted by `qry:pose.locomotion` (ADR-0562). |

Names and their grammar are validated by `RigName::new` (§2.1). The constant `RIG_SWING_MAX` is
below `pi/2` because the swing parametrisation of transform-fk.md §3.3 needs the tangent of each swing
angle to be finite.

## 2. Names and sides

### 2.1 RigName

#### type:RigName — Validated name of a bone, chain, socket or contact point

- **Owner:** RIG

```rust
/// Lowercase ASCII identifier, `[a-z][a-z0-9_]*`, at most RIG_MAX_NAME_BYTES bytes.
/// Uniqueness is per skeleton for bones, chains and contact points, and per asset for sockets.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct RigName(SmolStr);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RigNameError { Empty, TooLong, BadCharacter, BadStart }

impl RigName {
    pub fn new(text: &str) -> Result<RigName, RigNameError>;
    pub fn as_str(&self) -> &str;
}
```

Rules:

| Rule | Statement |
|---|---|
| N1 | `new` accepts a string exactly when it is 1 to 64 bytes long and matches `[a-z][a-z0-9_]*`. Empty input gives `Empty`; length above 64 gives `TooLong`; a first character outside `[a-z]` gives `BadStart`; any other byte outside the grammar gives `BadCharacter`. |
| N2 | Comparison and ordering are bytewise on the UTF-8 text, which for this grammar is ASCII order. |
| N3 | The mapping `RigNameError` → `err:bone.name_invalid` (or `err:ik.name_invalid`, `err:socket.name_invalid` by the owning command) is in commands.md §6. |

### REQ-RIG-007 — Names follow one grammar and one length bound

- **Statement:** `RigName::new` accepts exactly the strings of rule N1 and reports the first failing rule with the error of §2.1.
- **Priority:** must

#### AC-RIG-007.1 — Grammar acceptance

- **Criterion:** For 100,000 generated strings of length 0 to 80 over the alphabet `[a-z0-9_A-Z-. ]`, `RigName::new` accepts a string exactly when it is 1 to 64 bytes long and matches `[a-z][a-z0-9_]*`, and the reported error is the first failing rule in the order `Empty`, `TooLong`, `BadStart`, `BadCharacter`, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(S, str,
        holds(result.is_ok(rig_name.new(S)) == (str.byte_len(S) >= 1 and str.byte_len(S) =< 64 and str.matches(S, "[a-z][a-z0-9_]*")))
        & (holds(\+ result.is_ok(rig_name.new(S)))
           => holds(result.error(rig_name.new(S))
                    == ( str.byte_len(S) == 0 -> Empty()
                       ; str.byte_len(S) > 64 -> TooLong()
                       ; (\+ str.matches(str.slice(S, 0, 1), "[a-z]")) -> BadStart()
                       ; BadCharacter() )))).
evidence := sampled(gen.RigNameText, 100000).
```

### 2.2 BoneSide

#### type:BoneSide — Left/right designation of a bone

- **Owner:** RIG

```rust
/// Declaration order is the canonical order (serialization.md). Centre is the default.
/// The name is BoneSide so that it does not share an identifier with the side of other areas.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum BoneSide { Centre, Left, Right }
```

### 2.3 BoneRole

#### type:BoneRole — Closed role vocabulary of bones

- **Owner:** RIG

```rust
/// Closed vocabulary. Retargeting (retarget-locomotion.md section 1) and anatomical presets
/// (pixels-validation.md section 3) key on it. Declaration order is canonical.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum BoneRole {
    Root,       // the single bone of the skeleton's root joint; exactly one per non-empty skeleton (REQ-RIG-001)
    Spine,      // torso segment
    Neck,
    Head,
    Tail,       // any tail segment
    Jaw,
    Ear,
    LegUpper,   // proximal limb segment of a leg (thigh, upper arm of a quadruped leg)
    LegLower,   // distal limb segment before the foot
    Foot,       // last segment of a leg, carries the foot contact
    ArmUpper,
    ArmLower,
    Hand,
    Wing,
    Fin,
    Trunk,
    Other,      // any bone without a more specific role
}
```

The role is an authored attribute of the bone. It is independent of the `role.*` semantic tags of
DATA (`data-model/components.md` §5); DATA tags are on nodes and never change a bone's role.

## 3. Joint limits

### 3.1 HingeAxis

#### type:HingeAxis — Bone-local axis of a hinge joint

- **Owner:** RIG

```rust
/// A hinge rotates about a bone-local axis perpendicular to the bone's +X axis. Only Y and Z exist.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HingeAxis { Y, Z }
```

### 3.2 JointLimit

#### type:JointLimit — Rotational limit of a bone relative to its parent frame

- **Owner:** RIG

```rust
/// Limits apply to the rotation `r` of the bone's pose in its own rest frame (transform-fk.md section 2):
/// the child bone's rotation relative to the parent's posed frame, expressed in the bone-local frame.
/// All angles are radians. A root bone (no parent) may use only Free or Fixed.
#[derive(Clone, Debug, PartialEq)]
pub enum JointLimit {
    /// No rotational degree of freedom. The pose rotation is forced to the identity.
    Fixed,
    /// One rotational degree of freedom about a bone-local axis.
    /// Requires `-pi <= min <= max <= pi` and `max - min <= 2*pi` (always true for this range).
    Hinge { axis: HingeAxis, min: f64, max: f64 },
    /// Swing-twist ball joint (transform-fk.md section 3.3).
    /// `swing_y` and `swing_z` are the half-angles of the elliptical swing cone, each in (0, RIG_SWING_MAX].
    /// `twist_min <= twist_max`, both in [-pi, pi].
    Ball { swing_y: f64, swing_z: f64, twist_min: f64, twist_max: f64 },
    /// Unconstrained rotation. Valid on any bone; used for root bones and for free-floating helper bones.
    Free,
}
```

### REQ-RIG-003 — Joint limits are one of four closed forms with validated ranges

- **Statement:** Every bone carries exactly one `JointLimit`. Its variant and its numeric fields lie in the ranges of §3.2, a root bone's limit is `Fixed` or `Free` only, and every limit maps to the physics constraint of §3.4 with the same parameters.
- **Priority:** must

#### AC-RIG-003.1 — Ranges accepted and rejected exactly

- **Criterion:** For 100,000 generated `JointLimit` values with fields drawn uniformly from `[-4, 4]` radians (and `[-1, 3]` for swing half-angles), the validator accepts a value exactly when its variant rule of §3.2 holds (hinge: `min <= max` and both in `[-pi, pi]`; ball: `0 < swing_y, swing_z <= RIG_SWING_MAX` and `twist_min <= twist_max` both in `[-pi, pi]`), in 100% of cases. Rejections report `err:bone.joint_invalid`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(J, joint_limit,
        (holds(joint.is_hinge(J))
         => holds(result.is_ok(rig.validate_joint(J))
                  == (min(J) =< max(J) and (0.0 - math.pi) =< min(J) and min(J) =< math.pi
                      and (0.0 - math.pi) =< max(J) and max(J) =< math.pi)))
        & (holds(joint.is_ball(J))
           => holds(result.is_ok(rig.validate_joint(J))
                    == (0.0 < swing_y(J) and swing_y(J) =< rig.swing_max and 0.0 < swing_z(J) and swing_z(J) =< rig.swing_max
                        and twist_min(J) =< twist_max(J)
                        and (0.0 - math.pi) =< twist_min(J) and twist_min(J) =< math.pi
                        and (0.0 - math.pi) =< twist_max(J) and twist_max(J) =< math.pi)))
        & (holds(\+ result.is_ok(rig.validate_joint(J)))
           => holds(result.error(rig.validate_joint(J)) == Err("bone.joint_invalid")))).
evidence := sampled(gen.JointLimitUniform, 100000).
```

#### AC-RIG-003.2 — Root bone limits

- **Criterion:** A bone without a parent whose limit is `Hinge` or `Ball` is rejected with `err:bone.joint_invalid`, and the same bone with `Fixed` or `Free` is accepted, in 100% of 1,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, bone,
        holds(parent(B) == None())
        => ((holds(joint.is_hinge(joint(B)) or joint.is_ball(joint(B)))
             => holds(rig.validate_bone(B) == Err("bone.joint_invalid")))
            & (holds(joint.is_fixed(joint(B)) or joint.is_free(joint(B)))
               => holds(result.is_ok(rig.validate_bone(B)))))).
evidence := sampled(gen.ParentlessBone, 1000).
```

#### AC-RIG-003.3 — Physics mapping is exact

- **Criterion:** For 10,000 generated accepted `JointLimit` values, the mapping of §3.4 produces a physics constraint whose parameters equal the RIG fields one for one (the hinge axis, `min`, `max`; the swing half-angles, `twist_min`, `twist_max`; `Fixed` as a locked rotation; `Free` as no rotational constraint), in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(J, joint_limit,
        holds(result.is_ok(rig.validate_joint(J)))
        => ((holds(joint.is_fixed(J)) => holds(rig.physics_constraint(J) == LockedRotation()))
            & (holds(joint.is_hinge(J)) => holds(rig.physics_constraint(J) == SingleAxisAngularLimit(axis(J), min(J), max(J))))
            & (holds(joint.is_ball(J)) => holds(rig.physics_constraint(J) == ConeTwistLimit(swing_y(J), swing_z(J), twist_min(J), twist_max(J))))
            & (holds(joint.is_free(J)) => holds(rig.physics_constraint(J) == NoRotationalConstraint())))).
evidence := sampled(gen.AcceptedJointLimit, 10000).
```

### 3.3 Swing-twist decomposition

The swing-twist decomposition used by `Ball` limits is defined in transform-fk.md §3.3 and is not
restated here. The only structural rule in this file is the bound `RIG_SWING_MAX <= 1.5`, which keeps
every swing direction in the open half-space where its tangent parametrisation is valid.

### 3.4 Mapping to physics constraints

PHY (`physics/bodies.md`) receives the joint limit of every articulated bone as one constraint. The mapping is:

| `JointLimit` | Physics constraint | Parameters passed unchanged |
|---|---|---|
| `Fixed` | Locked rotation (three degrees of freedom removed) | none |
| `Hinge { axis, min, max }` | Single-axis angular limit about the bone-local `axis` | `axis`, `min`, `max` |
| `Ball { swing_y, swing_z, twist_min, twist_max }` | Cone-twist limit with the swing ellipse of transform-fk.md §3.3 | `swing_y`, `swing_z`, `twist_min`, `twist_max` |
| `Free` | No rotational constraint | none |

The mapping is one to one: no approximation is introduced, so a `Ball` limit is never reduced to a
hinge. PHY must accept the cone-twist parameters in the definition of transform-fk.md §3.3 (requested in
`_interfaces.md`, Consumes, PHY).

## 4. Bones and skeletons

### 4.1 Bone and BoneId

#### type:BoneId — Identifier of a bone

- **Owner:** RIG

```rust
/// Alias. Bones are entities addressed by `Id<Bone>` (prefix `bon`, DATA). There is no second bone id type.
pub type BoneId = Id<Bone>;
```

#### type:Bone — One bone of a skeleton

- **Owner:** RIG

```rust
/// A bone is an entity addressed by `Id<Bone>` (prefix `bon`). Its rest geometry is authored in the
/// parent's bone-local frame (for the root: skeleton space). The rest rotation is derived, not stored
/// (transform-fk.md section 1.2), so there is one representation of the rest frame.
#[derive(Clone, Debug, PartialEq)]
pub struct Bone {
    pub name: RigName,                 // unique within the skeleton
    pub parent: Option<Id<Bone>>,      // DATA reference R23: Cascade on removal; same skeleton; None only for the root
    pub head: Vec3,                    // metres; parent bone-local frame (skeleton space for the root)
    pub direction: Vec3,               // unit, same frame as `head`; |direction| = 1 within GEO_EPS_UNIT
    pub roll: f64,                     // radians in (-pi, pi]; rotation about the bone's +X after alignment (transform-fk.md §1.2)
    pub length: f64,                   // metres, in [RIG_BONE_LENGTH_MIN, RIG_BONE_LENGTH_MAX]
    pub role: BoneRole,
    pub side: BoneSide,
    pub ordinal: u16,                  // unique among bones of the same (role, side); retargeting key
    pub joint: JointLimit,             // limit of this bone's rotation relative to its parent
}
```

The tail is derived: `tail = head + length * (rest_rotation * X)` where `rest_rotation` is the
rest rotation of transform-fk.md §1.2. `direction` is stored, not the tail, so that a bone whose
length is changed keeps its head and direction, which is what a rig editor expects.

### REQ-RIG-002 — Bone rest geometry is finite and non-degenerate

- **Statement:** Every bone has a finite head, a unit direction, a finite roll and a length in `[RIG_BONE_LENGTH_MIN, RIG_BONE_LENGTH_MAX]`. A zero-length bone, a non-unit direction or a non-finite value is never stored.
- **Priority:** must

#### AC-RIG-002.1 — Length bounds

- **Criterion:** For 100,000 generated lengths in `[0, 2e4]` m, the validator accepts a length exactly when it lies in `[1e-3, 1e4]`, in 100% of cases. Rejections report `err:bone.invalid_geometry` with `details.field = "length"`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(B, bone,
        holds(0.0 =< length(B) and length(B) =< 2.0e4)
        => (holds(result.is_ok(rig.validate_bone(B)) == (length(B) >= 1.0e-3 and length(B) =< 1.0e4))
            & (holds(\+ result.is_ok(rig.validate_bone(B)))
               => holds(rig.validate_bone(B) == Err("bone.invalid_geometry")
                        and err.detail(rig.validate_bone(B), "field") == "length")))).
evidence := sampled(gen.BoneWithLength, 100000).
```

#### AC-RIG-002.2 — Direction normalisation

- **Criterion:** A direction whose length differs from 1 by more than `GEO_EPS_UNIT` (1e-12) is rejected with `err:bone.invalid_geometry`, `details.field = "direction"`; a direction within tolerance is accepted. For 10,000 generated directions the decision agrees with that rule in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, bone,
        (holds(f64.abs(vec3.length(direction(B)) - 1.0) > geo.eps_unit)
         => holds(rig.validate_bone(B) == Err("bone.invalid_geometry")
                  and err.detail(rig.validate_bone(B), "field") == "direction"))
        & (holds(f64.abs(vec3.length(direction(B)) - 1.0) =< geo.eps_unit)
           => holds(result.is_ok(rig.validate_bone(B))))).
evidence := sampled(gen.BoneWithDirection, 10000).
```

### 4.2 Skeleton

#### type:Skeleton — Bones, limits, IK chains, contact points and the bind pose of one asset

- **Owner:** RIG

```rust
/// Payload of the `Skeleton` component (DATA: at most one per asset, on any node of the asset).
/// Bones form a forest with exactly one root when non-empty (REQ-RIG-001); the set is keyed by `Id<Bone>`,
/// so iteration order is the id order, and the export order of section 4.3 is derived from it.
#[derive(Clone, Debug, PartialEq)]
pub struct Skeleton {
    pub bones: OrdMap<Id<Bone>, Bone>,
    pub ik_chains: OrdMap<RigName, IkChain>,     // keyed by the chain's name (ik.md section 1)
    pub contacts: OrdMap<RigName, ContactPoint>, // keyed by the contact's name
    pub bind_pose: Pose,               // the pose at which the skin's vertices are authored (REQ-RIG-004)
}
```

`bones` has at most `RIG_MAX_BONES` entries, `ik_chains` at most `RIG_MAX_IK_CHAINS`, `contacts` at most
`RIG_MAX_CONTACTS`. Bone names are unique within `bones`. Chain and contact names share one namespace within the
skeleton: a name is used by at most one chain or contact, and each map key equals the `name` field of its value. `bind_pose.bones` contains only ids of `bones`. `bind_pose.ik` is empty (REQ-RIG-004, AC-RIG-004.2).

A skeleton made from a point chain (the joint chain of synthesis) is built by `Skeleton::chain`, defined in
generation.md §1.3 with its validation and error rules. It takes caller-derived ids (ADR-0560) and returns this type.

### 4.3 Canonical bone order

The **export order** of a skeleton is a total order on its bones: depth-first pre-order over the
forest, with roots taken in ascending `Id<Bone>` order and the children of each bone taken in
ascending `Id<Bone>` order. The position of a bone in this order is its **export index** (`u8`,
below `RIG_MAX_BONES`). The order depends only on the stored ids and parent pointers, so two equal
skeletons have equal export orders on every platform. Export indices are derived values: they are never
stored, and a bone insertion or removal may change them (ADR-0563). The export order is the only order of
bone siblings: RIG stores no sibling field and provides no sibling reordering command, so a UI that offers
reordering siblings has no RIG operation behind it (DEF-RIG-R1-146).

### REQ-RIG-001 — A skeleton is a bounded tree with unique names and a total order

- **Statement:** The bones of a non-empty skeleton form a tree under `parent` with exactly one root (the bone whose `parent` is `None`). A non-empty set of bones with no parentless bone has a parent cycle (AC-RIG-001.1, V03); two or more parentless bones are a root-count violation (AC-RIG-001.5, V15). A skeleton with zero bones is an `empty` violation (V15, commands.md §1.6). Names are unique. The export order of §4.3 is defined for every valid skeleton and is a bijection onto `0..bones.len()`.
- **Priority:** must

#### AC-RIG-001.1 — No parent cycles

- **Criterion:** For 10,000 random parent assignments over up to 256 bones, the validator reports `err:rig.invalid_skeleton` with `details.rule = "parent_cycle"` exactly for the assignments that contain a cycle, in 100% of cases; a cycle is reported with the bone ids of one cycle in `details.bones`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(A, rig.parent_assignment,
        holds(array.len(map.keys(bones(A))) =< 256)
        => (holds(rig.has_parent_cycle(A)
                  == (rig.validate_skeleton(A) == Err("rig.invalid_skeleton")
                      and err.detail(rig.validate_skeleton(A), "rule") == "parent_cycle"))
            & (holds(rig.has_parent_cycle(A))
               => holds(rig.is_parent_cycle(A, err.detail(rig.validate_skeleton(A), "bones")))))).
evidence := sampled(gen.ParentAssignment, 10000).
```

#### AC-RIG-001.2 — Bounded counts

- **Criterion:** A skeleton with 257 bones, 65 IK chains or 33 contact points is rejected with `err:rig.limit_exceeded` and `details.limit` equal to 256, 64 or 32 respectively, in 100% of 1,000 trials; exactly 256 bones, 64 chains and 32 contacts are accepted.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton + 1, 0, 0)) == Err("rig.limit_exceeded")
        and err.detail(rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton + 1, 0, 0)), "limit") == 256
        and rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton, limit.max_ik_chains_per_skeleton + 1, 0)) == Err("rig.limit_exceeded")
        and err.detail(rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton, limit.max_ik_chains_per_skeleton + 1, 0)), "limit") == 64
        and rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton, 0, limit.max_contacts_per_skeleton + 1)) == Err("rig.limit_exceeded")
        and err.detail(rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton, 0, limit.max_contacts_per_skeleton + 1)), "limit") == 32
        and result.is_ok(rig.validate_skeleton(rig.skeleton_with_counts(limit.max_bones_per_skeleton, limit.max_ik_chains_per_skeleton, limit.max_contacts_per_skeleton)))).
evidence := concrete.
```

#### AC-RIG-001.3 — Unique names

- **Criterion:** Two bones with the same `RigName` in one skeleton are rejected with `err:bone.name_taken`, and two distinct names are accepted, in 100% of 10,000 generated pairs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.bone_pair,
        (holds(name(bone_a(P)) == name(bone_b(P)))
         => holds(rig.validate_skeleton(rig.skeleton_of_bones([bone_a(P), bone_b(P)])) == Err("bone.name_taken")))
        & (holds(name(bone_a(P)) \== name(bone_b(P)))
           => holds(result.is_ok(rig.validate_skeleton(rig.skeleton_of_bones([bone_a(P), bone_b(P)])))))).
evidence := sampled(gen.BonePair, 10000).
```

#### AC-RIG-001.4 — Export order is a bijection

- **Criterion:** For 10,000 random trees of 1 to 256 bones with one root, the export order is a permutation of the bone set (each id once), each root precedes its descendants, and siblings appear in ascending id order, in 100% of trees.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, rig.tree_skeleton,
        holds(array.sort(array.map(id, export_order(T))) == map.keys(bones(T)))
        & (all(I, u64, all(J, u64,
              holds(I < array.len(export_order(T)) and J < array.len(export_order(T))
                    and parent(array.at(export_order(T), I)) == Some(id(array.at(export_order(T), J))))
              => holds(J < I)))
        & all(I, u64, all(J, u64,
              holds(I < J and J < array.len(export_order(T))
                    and parent(array.at(export_order(T), I)) == parent(array.at(export_order(T), J)))
              => holds(id(array.at(export_order(T), I)) < id(array.at(export_order(T), J))))))).
evidence := sampled(gen.TreeSkeleton1To256Bones, 10000).
```

#### AC-RIG-001.5 — Exactly one root

- **Criterion:** For 10,000 random skeletons with 1 to 256 bones, a skeleton with two or more bones whose `parent` is `None` is reported by V15 with `err:rig.invalid_skeleton` and `details.rule = "root_count"`; a skeleton with no bone whose `parent` is `None` is reported by V03 with `err:rig.invalid_skeleton` and `details.rule = "parent_cycle"`, because every bone then has a parent and the parent pointers contain a cycle (AC-RIG-001.1); a skeleton with exactly one such bone is reported by neither. A `bone.create` with `parent = None` on a skeleton that already has a root is refused with `root_count` before any change. All outcomes hold in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, rig.skeleton_1_to_256_bones,
        (holds(rig.root_count(S) >= 2)
         => holds(rig.has_issue(S, "V15", "root_count")))
        & (holds(rig.root_count(S) == 0)
           => holds(rig.has_issue(S, "V03", "parent_cycle")))
        & (holds(rig.root_count(S) == 1)
           => holds((\+ rig.has_issue(S, "V15", "root_count")) and (\+ rig.has_issue(S, "V03", "parent_cycle")))))
    & all(C, rig.second_root_case,
        holds(cmd:bone.create(state(C), document(C), asset(C), node(C), bone_spec(C)) == Err("rig.invalid_skeleton")
              and err.detail(cmd:bone.create(state(C), document(C), asset(C), node(C), bone_spec(C)), "rule") == "root_count"
              and state_after(cmd:bone.create(state(C), document(C), asset(C), node(C), bone_spec(C))) == state(C))).
evidence := [sampled(gen.Skeleton1To256Bones, 10000), sampled(gen.SecondRootCase, 10000)].
```

### 4.4 Bone roles of the sample presets

The role vocabulary of §2.3 is closed. Presets for default joint limits and default length ratios are
given per role in pixels-validation.md §3.1.

**Entity declaration.** The bones of a skeleton are an entity under the skeleton component of a node
(`data-model/asset-node.md`; `architecture/state-model.md` section 11): `bone.exists(S, D, A, N, B)`, `bone.get`, `bone.ids(S, D, A, N)`.

```noema rig.entities
entity bone :: [of(bone), in(skeleton, [bones]), code("bone.not_found")].
```

## 5. Poses

### 5.1 BonePose

#### type:BonePose — Rotation and translation of one bone relative to its rest frame

- **Owner:** RIG

```rust
/// The local transform of a bone relative to its rest local frame (transform-fk.md section 2.1).
/// There is no scale: bone lengths are fixed, and non-uniform or negative scale is not representable
/// (ADR-0555). The quaternion is a unit quaternion within GEO_EPS_UNIT.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BonePose {
    pub rotation: Quat,       // unit; GEO's f64 quaternion (rulings-r1 R1.3; no third-party type)
    pub translation: Vec3,    // metres, in the bone-local frame of the rest pose
}

impl BonePose {
    pub const IDENTITY: BonePose;   // rotation = identity quaternion, translation = zero
}
```

### 5.2 IkTargetState

#### type:IkTargetState — Pose-level override of one IK chain's target

- **Owner:** RIG

```rust
/// Values that replace an `IkChain`'s authored target for one evaluation. All positions are in skeleton
/// space (section 1 conventions). `weight` replaces `IkChain::weight` when present in the pose.
#[derive(Clone, Debug, PartialEq)]
pub struct IkTargetState {
    pub position: Vec3,               // end-effector target, skeleton space, metres
    pub orientation: Option<Quat>,    // end-effector orientation target; None leaves orientation free
    pub pole: Option<Vec3>,           // pole target position, skeleton space; None uses the chain's pole rule
    pub weight: f64,                  // in [0, 1]
    pub enabled: bool,                // false: the chain is not solved for this pose
}
```

### 5.3 Pose

#### type:Pose — Local transforms of bones and IK target overrides

- **Owner:** RIG

```rust
/// A pose is a value. A bone absent from `bones` has `BonePose::IDENTITY`. A chain absent from `ik`
/// uses its authored target. Poses are never stored in the document except through animation keys
/// (ANI); the session holds one editable pose (RIG session type `PoseEdit`, section 5.4).
#[derive(Clone, Debug, PartialEq)]
pub struct Pose {
    pub bones: OrdMap<Id<Bone>, BonePose>,
    pub ik: OrdMap<RigName, IkTargetState>,         // keyed by chain name (ik.md section 1)
}

impl Pose {
    /// The rest pose: empty maps, so every bone is at its rest local transform. A function, not a constant,
    /// because the maps are heap-allocated and cannot be built in a const context.
    pub fn rest() -> Pose;
}
```

### REQ-RIG-004 — Rest pose and bind pose are distinct, defined values

- **Statement:** The rest pose of a skeleton is `Pose::rest()`: every bone at its authored rest local transform. The bind pose is `Skeleton::bind_pose`, the pose in which the skin's rest positions are authored. Skinning uses the bind pose to compute inverse bind transforms (skinning.md §2).
- **Priority:** must

#### AC-RIG-004.1 — Rest is identity

- **Criterion:** For 10,000 generated skeletons, evaluating `Pose::rest()` gives, for every bone, a world transform equal to the product of the rest local transforms along its ancestry (transform-fk.md §2), within `GEO_EPS_UNIT` on every component, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12 on each matrix component)

```formal
statement := all(S, rig.skeleton_1_to_256_bones, all(I, u64,
        holds(I < array.len(bones(result.ok(fk.evaluate(S, pose.rest())))))
        => holds(rigid.matrix_max_abs_diff(
                     array.at(world(result.ok(fk.evaluate(S, pose.rest()))), I),
                     rig.rest_local_product(S, array.at(bones(result.ok(fk.evaluate(S, pose.rest()))), I))) =< geo.eps_unit))).
evidence := sampled(gen.Skeleton, 10000).
```

#### AC-RIG-004.2 — Bind pose entries are bones of the skeleton

- **Criterion:** A bind pose containing a bone id absent from `bones` is rejected with `err:pose.bone_not_found`, and a bind pose whose `ik` map is non-empty is rejected with `err:rig.invalid_skeleton` (`details.rule = "bind_ik"`), in 100% of 1,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.bind_pose_case,
        (holds(pose.names_missing_bone(state(C), asset(C), node(C), pose(C)) and (\+ pose.value_invalid(state(C), asset(C), node(C), pose(C))))
         => holds(cmd:rig.set_bind_pose(state(C), document(C), asset(C), node(C), pose(C)) == Err("pose.bone_not_found")))
        & (holds((\+ pose.names_missing_bone(state(C), asset(C), node(C), pose(C))) and (\+ pose.value_invalid(state(C), asset(C), node(C), pose(C))) and (\+ map.is_empty(ik(pose(C)))))
           => holds(cmd:rig.set_bind_pose(state(C), document(C), asset(C), node(C), pose(C)) == Err("rig.invalid_skeleton")
                    and err.detail(cmd:rig.set_bind_pose(state(C), document(C), asset(C), node(C), pose(C)), "rule") == "bind_ik"))).
evidence := sampled(gen.BindPoseCase, 1000).
```

### 5.4 PoseEdit

#### type:PoseEdit — Session state of the pose being edited

- **Owner:** RIG

```rust
/// Held in the session, at most one per open document (rulings-r1 R4.1; commands.md section 4.6 (one-skeleton rule)). Not undoable.
/// `asset` and `node` name the skeleton the pose belongs to. `pose` is evaluated against that skeleton.
#[derive(Clone, Debug, PartialEq)]
pub struct PoseEdit {
    pub asset: Id<Asset>,        // DATA
    pub node: Id<Node>,         // DATA: the node carrying the Skeleton component
    pub pose: Pose,
}
```

## 6. Sockets and contact points

### 6.1 Socket

#### type:Socket — Attachment frame rigidly attached to a bone

- **Owner:** RIG

```rust
/// Stored as the payload of `Component::Sockets` (DATA). `bone` names a bone of the asset's Skeleton
/// (DATA reference R09; Reject on removal). `local` is the socket frame in the bone-local frame.
/// Its scale must be 1 in every component (no scale), enforced by `validate`.
#[derive(Clone, Debug, PartialEq)]
pub struct Socket {
    pub name: RigName,          // unique within the asset's sockets
    pub bone: Id<Bone>,
    pub local: Transform,       // GEO Transform; scale = (1, 1, 1)
}
```

### REQ-RIG-005 — Sockets are rigid frames on existing bones

- **Statement:** Every socket names a bone of the asset's skeleton and carries a rigid local frame. Its world frame is the bone's world transform composed with `local` (transform-fk.md §4).
- **Priority:** must

#### AC-RIG-005.1 — Socket validity

- **Criterion:** A socket whose bone id is absent from the asset's skeleton is rejected with `err:socket.bone_not_found`; a socket whose `local.scale` is not `(1, 1, 1)` within `GEO_EPS_UNIT`, or whose `local.rotation` is non-unit, is rejected with `err:socket.frame_invalid`. For 10,000 generated sockets the decision agrees with that rule in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, rig.socket_case,
        (holds(\+ array.any(array.map(id, export_order(skeleton(K))), Same(bone(socket(K)))))
         => holds(rig.validate_socket(skeleton(K), socket(K)) == Err("socket.bone_not_found")))
        & (holds(array.any(array.map(id, export_order(skeleton(K))), Same(bone(socket(K))))
                 and (vec3.length(vec3.sub(scale(local(socket(K))), Vec3(1.0, 1.0, 1.0))) > geo.eps_unit
                      or f64.abs(quat.length(rotation(local(socket(K)))) - 1.0) > geo.eps_unit))
           => holds(rig.validate_socket(skeleton(K), socket(K)) == Err("socket.frame_invalid")))).
evidence := sampled(gen.SocketCase, 10000).
```

### 6.2 ContactPoint

#### type:ContactPoint — Foot or ground contact used by IK targets and locomotion

- **Owner:** RIG

```rust
/// A point on a bone that touches the ground when its chain is planted. Contact points are part of
/// the Skeleton payload (they describe where the feet of a rig touch), not of the node tree.
#[derive(Clone, Debug, PartialEq)]
pub struct ContactPoint {
    pub name: RigName,                  // unique within the skeleton
    pub bone: Id<Bone>,                 // same skeleton
    pub offset: Vec3,                   // metres, bone-local frame
    pub chain: Option<RigName>,         // the chain whose target this contact drives, if any; at most one contact names a given chain (rule V09)
    pub threshold: f64,                 // metres, in [1e-6, 1e-1]; see locomotion (retarget-locomotion.md section 4.3)
    pub radius: f64,                    // metres, in [0, RIG_BONE_LENGTH_MAX]; contact radius r_c of the foot (generation.md section 1.2 step 4)
}
```

### REQ-RIG-006 — Contact points reference bones and chains of their own skeleton

- **Statement:** A contact point names a bone of its skeleton, and a chain of its skeleton when one is given; no other contact of the skeleton names that chain. `offset` is finite. `threshold` lies in `[1e-6, 1e-1]` metres. `radius` is finite and lies in `[0, RIG_BONE_LENGTH_MAX]` metres. The radius is separate from the threshold: the threshold is the tolerance of the contact test, and the radius is the depth of the foot geometry below the contact point, which fixes the ground of the skeleton (generation.md section 1.2 step 4).
- **Priority:** must

#### AC-RIG-006.1 — Contact references and bounds

- **Criterion:** For 10,000 generated contact points, the validator accepts a contact exactly when its bone (and chain, if given) belongs to the skeleton, no other contact of the skeleton names the same chain (`rule` = `chain_taken`, `field` = `chain`), `offset` is finite, `threshold` is in `[1e-6, 1e-1]` and `radius` is finite and in `[0, RIG_BONE_LENGTH_MAX]`. Rejections report `err:ik.contact_invalid` with the failing field in `details.field`. Decision agreement is 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, rig.contact_case,
        holds(result.is_ok(rig.validate_contact(skeleton(K), contact(K)))
              == (array.any(array.map(id, export_order(skeleton(K))), Same(bone(contact(K))))
                  and (chain(contact(K)) == None() or rig.has_chain(skeleton(K), option.get(chain(contact(K)))))
                  and (\+ rig.other_contact_names_chain(skeleton(K), contact(K)))
                  and vec3.finite(offset(contact(K)))
                  and threshold(contact(K)) >= 1.0e-6 and threshold(contact(K)) =< 1.0e-1
                  and f64.finite(radius(contact(K))) and radius(contact(K)) >= 0.0 and radius(contact(K)) =< rig.bone_length_max))
        & (holds(\+ result.is_ok(rig.validate_contact(skeleton(K), contact(K))))
           => holds(rig.validate_contact(skeleton(K), contact(K)) == Err("ik.contact_invalid")
                    and (err.detail(rig.validate_contact(skeleton(K), contact(K)), "field") == "bone"
                         => (\+ array.any(array.map(id, export_order(skeleton(K))), Same(bone(contact(K))))))
                    and (err.detail(rig.validate_contact(skeleton(K), contact(K)), "field") == "chain"
                         => ((chain(contact(K)) \== None() and \+ rig.has_chain(skeleton(K), option.get(chain(contact(K)))))
                             or rig.other_contact_names_chain(skeleton(K), contact(K))))
                    and (err.detail(rig.validate_contact(skeleton(K), contact(K)), "field") == "offset"
                         => (\+ vec3.finite(offset(contact(K)))))
                    and (err.detail(rig.validate_contact(skeleton(K), contact(K)), "field") == "threshold"
                         => (threshold(contact(K)) < 1.0e-6 or threshold(contact(K)) > 1.0e-1))
                    and (err.detail(rig.validate_contact(skeleton(K), contact(K)), "field") == "radius"
                         => ((\+ f64.finite(radius(contact(K)))) or radius(contact(K)) < 0.0 or radius(contact(K)) > rig.bone_length_max))
                    and (rig.other_contact_names_chain(skeleton(K), contact(K))
                         => (err.detail(rig.validate_contact(skeleton(K), contact(K)), "rule") == "chain_taken"
                             and err.detail(rig.validate_contact(skeleton(K), contact(K)), "field") == "chain"))))).
evidence := sampled(gen.ContactCase, 10000).
```

## 7. Skin weights

### 7.1 SkinInfluence and SkinWeights

#### type:SkinInfluence — One bone influence of one vertex

- **Owner:** RIG

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SkinInfluence {
    pub bone: Id<Bone>,        // DATA reference R08: Reject on bone removal; same skeleton
    pub weight: f64,           // in [0, 1]
}
```

#### type:SkinWeights — Per-vertex bone influences of one mesh

- **Owner:** RIG

```rust
/// Payload of `Component::Skin` (DATA). `vertices[i]` belongs to vertex `i` of the Geometry's Mesh3
/// (the node's `Geometry` component, GEO). Its length equals the mesh's vertex count, checked by
/// `validate` and kept equal by `remap` (skinning.md section 5).
/// Each influence list is sorted by ascending `Id<Bone>` (ADR-0563); the export sorts it by export index.
#[derive(Clone, Debug, PartialEq)]
pub struct SkinWeights {
    pub vertices: Vec<Vec<SkinInfluence>>,
}
```

Per-vertex rules are in REQ-RIG-031. Mesh3 carries no skin (ADR-0308); this struct is the only
representation of skin weights. Its provenance is `Authored` when a command wrote it and never `Generated`
(ADR-0560).

The storage shape above is the only representation of skin weights. Its invariants are REQ-RIG-031
and INV-RIG-003 (skinning.md).

## 8. Limits recap

| Quantity | Limit | Enforced by |
|---|---|---|
| Bones | `RIG_MAX_BONES` = 256 | `qry:rig.validate` (V04), every bone command |
| Roots of a non-empty skeleton | exactly 1 | V15, every bone command |
| IK chains | `RIG_MAX_IK_CHAINS` = 64 | `ik.chain_create` |
| Chain links | `RIG_MAX_CHAIN_BONES` = 32 | `ik.chain_create`, `ik.chain_update` |
| Sockets per asset | `RIG_MAX_SOCKETS` = 256 | `socket.create` |
| Contacts per skeleton | `RIG_MAX_CONTACTS` = 32 | `ik.contact_set` |
| Influences per vertex | 4 | `skin.set_weights`, `skin.auto_weights`, `qry:rig.validate` (V11) |
| Raw influences per `skin.set_weights` | `RIG_SKIN_SET_MAX_RAW_INFLUENCES` = 131 072 | `skin.set_weights` |
| Gait step | `RIG_GAIT_MAX_STEP` = 1 048 576 | `qry:pose.locomotion` |

## Testing requirements

TEST-RIG-001 to TEST-RIG-003 in [tests.md](tests.md). INV-RIG-003 is in [skinning.md](skinning.md).
