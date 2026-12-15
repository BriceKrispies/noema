# Commands, queries and errors of the rigging area

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md). Generation
and solvers: [generation.md](generation.md), [ik.md](ik.md), [skinning.md](skinning.md).

This file defines the namespaces `rig`, `bone`, `ik`, `skin`, `socket` and `pose` (contracts §9.1). Every
command maps to a variant of `Command` by the mechanical rule of ARCH's `commands.md` §1.1 (for example
`cmd:bone.create` is `Command::Bone(BoneCommand::Create(..))`). Every query maps to the query enum of
its namespace. MCP tools and CLI forms are generated from these definitions (ADR-0010).

## 1. Conventions

### 1.1 Surfaces

Each command's `Surfaces` field names its MCP tool and CLI form, by these rules:

- MCP tool: `<namespace>_<verb>` with underscores, for example `bone_create` and `skin_auto_weights`.
- CLI: `eidovra <namespace> <verb>` with underscores replaced by hyphens, for example
  `eidovra skin auto-weights`.
- UI: the RIG inspector panel and its buttons, whose identifiers belong to UI (`_interfaces.md`). A
  command with no graphical control states `UI: none` with the reason.

### 1.2 Targets

Every document command names its target by `asset: Id<Asset>` and, when it concerns a node, `node:
Id<Node>`. The Skeleton, Skin and Sockets components are DATA's `Component` values on the node that carries
them. RIG commands replace or edit their payloads; adding or removing a component as a whole goes through
DATA's `component.*` commands.

### 1.3 Undo

A document command that changes a value is one undo step (PER: one revision per successful top-level
command). A failed command leaves the state unchanged (ARCH §4). Session commands (every `pose.*`
command, §4.6) are not undoable and produce no revision. Every authored command of this file that changes a document (the `rig`, `bone`, `ik`, `skin` and `socket` commands) has its history entry appended by the transition after success (ADR-1171, decision D1; owner rule 2). The session commands emit no `Store`.

### 1.4 Id allocation and provenance

A command that creates a bone or a socket allocates its `Id` from the project's id counters for the command's
replica (ADR-0201). IK chains and contact points have no `Id`: each is keyed by its `RigName` within its skeleton (ik.md §1). Payloads never carry ids of new entities. The created id is returned as the result. The
components written by a command have provenance `Authored` (ADR-0560). Generator output is not written by a
command: its ids are derived by the generator from a `DerivationKey` (generation.md §1.2), and it is never stored.

### 1.5 Skin and topology edits

Commands that change bone rest geometry, the bone set or the vertex count touch skin data. Each is one undo
step. Changing the vertex count is valid only together with `skin.remap_vertices` in one transaction
(REQ-RIG-033); the transaction is one undo step.

### 1.6 Single root

The single-root rule of ADR-0563 applies to every bone command: a command that would leave a skeleton without
exactly one root returns `err:rig.invalid_skeleton` (`rule = "root_count"`) before any change. A skeleton with zero bones is
not a valid state, so a command that would leave one returns `err:rig.invalid_skeleton` (`rule = "empty"`) before any change.
`cmd:bone.remove` of the last bone is therefore refused, and no command of this area stores a skeleton without bones. A stored
skeleton with zero bones, which only a component write outside this area can produce, is reported by `qry:rig.validate` as
rule `empty` (pixels-validation.md, rule V15), and every command on it returns `err:rig.invalid_skeleton` (`rule = "empty"`)
before any change (generation.md §3.2).

### 1.7 Routing

Every command payload carries `document: Id<Document>` (DATA) before `asset` and `node`, so that the session
routes a command to its document without a search (rulings-r1 R3.6). `cmd:pose.retarget` carries
`source_document` and `target_document`. Queries take `asset` and `node` only; the session resolves their
document (ADR-0564).

### 1.8 Command size

The canonical encoding of one command envelope is at most 4 MiB (rulings-r1 R2.11). The limits of §3 are sized
so that the largest RIG payload, `cmd:skin.set_weights` at its limits, stays below that bound.

## 2. Shared payload types

### type:Evaluation — Result of evaluating a skeleton with a pose

- **Owner:** RIG

```rust
/// Output of transform-fk.md §5 (step E5). Vectors are in export order (data-structures §4.3).
#[derive(Clone, Debug, PartialEq)]
pub struct Evaluation {
    pub pose: Pose,                       // the clamped pose P² (E4), with zero translation on enabled-chain links
    pub world: Vec<Affine3>,              // posed world transforms W², export order
    pub palette: Vec<Affine3>,            // M(b) of skinning.md §2, export order
    pub bones: Vec<Id<Bone>>,             // the export order itself, for lookup
    pub ik: Vec<IkReport>,                // one per enabled chain, ascending chain id
    pub limited: Vec<Id<Bone>>,           // bones whose rotation E4 changed, id order
}
```

### type:SolvedPose — Result of the IK post-process

- **Owner:** RIG

```rust
/// The projection of `Evaluation` onto the pose and the IK reports (transform-fk.md §5, `solve_ik`).
#[derive(Clone, Debug, PartialEq)]
pub struct SolvedPose {
    pub pose: Pose,
    pub ik: Vec<IkReport>,
}
```

### type:AutoWeightOptions — Options of automatic weights

- **Owner:** RIG

```rust
/// Only the vertex and bone limits of generation.md §3.2 apply. The struct is empty in version 1
/// and exists so that the payload shape is fixed for later additions (serialization.md §5, minor change).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AutoWeightOptions {}
```

### type:MeshSkeletonOptions — Options of a skeleton generated from a mesh

- **Owner:** RIG

```rust
/// `max_joints` in [2, RIG_FPGS_MAX_POINTS]; `min_branch` in [0.01, 0.5] as a fraction of the bounding diagonal.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct MeshSkeletonOptions {
    pub max_joints: u32,
    pub min_branch: f64,
}
```

### type:SkeletonSource — Generator input of a skeleton

- **Owner:** RIG

```rust
/// Input of the pure generators (generation.md). Used by the generator of a generated node (ADR-0560),
/// never as a command payload: `cmd:rig.generate_skeleton` accepts only the mesh source.
#[derive(Clone, Debug, PartialEq)]
pub enum SkeletonSource {
    Plan(SkeletonPlan),
    Mesh(MeshSkeletonOptions),
}
```

### type:FieldPatch — Replacement of an optional field

- **Owner:** RIG

```rust
/// Keep leaves the field, Clear removes it (a root bone has no parent; a chain has no pole),
/// Set replaces it. JSON: `null` for Keep, `"clear"` for Clear, `{"set": value}` for Set (REQ-RIG-082).
#[derive(Clone, Debug, PartialEq)]
pub enum FieldPatch<T> { Keep, Clear, Set(T) }
```

### type:BonePatch — Fields of a bone that a command replaces

- **Owner:** RIG

```rust
/// Every field follows the bone's own rules (data-structures §4.1). In JSON every field is present;
/// `null` keeps a plain optional field (ARCH commands §2 rule J4: no defaults), and `parent` uses FieldPatch.
#[derive(Clone, Debug, PartialEq)]
pub struct BonePatch {
    pub name: Option<RigName>,
    pub parent: FieldPatch<Id<Bone>>,
    pub head: Option<Vec3>,
    pub direction: Option<Vec3>,
    pub length: Option<f64>,
    pub roll: Option<f64>,
    pub role: Option<BoneRole>,
    pub side: Option<BoneSide>,
    pub ordinal: Option<u16>,
    pub joint: Option<JointLimit>,
}
```

### type:ChainPatch — Fields of an IK chain that a command replaces

- **Owner:** RIG

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ChainPatch {
    pub name: Option<RigName>,
    pub bones: Option<Vec<Id<Bone>>>,
    pub solver: Option<IkSolver>,
    pub target: Option<IkTarget>,
    pub pole: FieldPatch<PoleTarget>,
    pub weight: Option<f64>,
    pub iterations: Option<u32>,
    pub tolerance: Option<f64>,
}
```

### type:VertexWeights — One vertex of a bulk weight edit

- **Owner:** RIG

```rust
/// Raw weights; normalised by skinning.md §4.1 before storage.
#[derive(Clone, Debug, PartialEq)]
pub struct VertexWeights {
    pub vertex: u32,
    pub influences: Vec<(Id<Bone>, f64)>,   // len 1..=32 raw entries before normalisation
}
```

### type:PoseScope — Which bones a pose reset affects

- **Owner:** RIG

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PoseScope { All, Bones(Vec<Id<Bone>>) }
```

### type:DeformedMesh — Result of a skin evaluation

- **Owner:** RIG

```rust
/// Positions and normals in node-local space, in the vertex order of the Mesh3 (skinning.md §8).
#[derive(Clone, Debug, PartialEq)]
pub struct DeformedMesh {
    pub positions: Vec<Vec3>,
    pub normals: Vec<Vec3>,
}
```

### type:JointLimitStatus — Limit flag of one bone for one pose

- **Owner:** RIG

```rust
/// One entry per bone of the skeleton, in export order (data-structures §4.3). `violated` is true exactly when
/// the bone is in `Evaluation::limited` of `evaluate(skeleton, pose)`: step E4 set its `limited` flag (transform-fk §5).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct JointLimitStatus {
    pub bone: Id<Bone>,
    pub violated: bool,
}
```

### type:RigIssue — One finding of qry:rig.validate

- **Owner:** RIG

```rust
/// `rule` is a code V01 to V16 (pixels-validation.md §2) or a warning code of §4 of pixels-validation.md.
#[derive(Clone, Debug, PartialEq)]
pub struct RigIssue {
    pub rule: SmolStr,
    pub severity: IssueSeverity,
    pub bone: Option<Id<Bone>>,
    pub chain: Option<RigName>,
    pub message: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IssueSeverity { Error, Warning }
```

### type:BoneReferrer — Reference that holds a bone (`err:bone.in_use`)

- **Owner:** RIG

```rust
/// The rules are DATA's R08 (Skin bones), R09 (Sockets bones) and R10 (Colliders bones). A `Skin` is a component of a
/// node and has no id of its own, so it is named by its node; a socket is named by `Id<Socket>` and a collider by its
/// `Id<Collider>` (PHY, `Colliders` component).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BoneReferrer {
    Skin { node: Id<Node> },             // rule R08
    Socket { socket: Id<Socket> },       // rule R09
    Collider { collider: Id<Collider> }, // rule R10
}
```

### type:RigError — Typed error of RIG, one variant per err code of section 6

- **Owner:** RIG

```rust
/// Each variant maps onto the `err:` code named in its doc comment and carries that code's `details`
/// keys (section 6). The `CommandError` of ARCH is built from it by the mapping of section 6.
#[derive(Clone, Debug, PartialEq)]
pub enum RigError {
    /// err:rig.no_skeleton
    NoSkeleton { asset: Id<Asset>, node: Id<Node> },
    /// err:rig.skeleton_exists
    SkeletonExists { asset: Id<Asset> },
    /// err:rig.invalid_skeleton
    InvalidSkeleton { rule: SmolStr, bones: Vec<Id<Bone>> },
    /// err:rig.limit_exceeded
    LimitExceeded { limit: u32, actual: u32, what: SmolStr },
    /// err:bone.not_found, err:bone.name_invalid, err:bone.name_taken, err:bone.parent_not_found,
    /// err:bone.invalid_geometry, err:bone.joint_invalid, err:bone.ordinal_taken, err:bone.skin_rebind_required, err:bone.in_use
    BoneNotFound { bone: Id<Bone> },
    BoneNameInvalid { reason: SmolStr },
    BoneNameTaken { name: RigName },
    BoneParentNotFound { parent: Id<Bone> },
    BoneInvalidGeometry { field: SmolStr },
    BoneJointInvalid { rule: SmolStr },
    BoneOrdinalTaken { role: BoneRole, side: BoneSide, ordinal: u16 },
    BoneSkinRebindRequired { asset: Id<Asset> },
    BoneInUse { referrers: Vec<(SmolStr, BoneReferrer)> },
    /// err:ik.chain_not_found, err:ik.chain_invalid, err:ik.name_invalid, err:ik.name_taken,
    /// err:ik.contact_not_found, err:ik.contact_invalid
    IkChainNotFound { chain: RigName },
    IkChainInvalid { rule: SmolStr, chain: Option<RigName> },
    IkNameInvalid { reason: SmolStr },
    IkNameTaken { name: RigName },
    IkContactNotFound { contact: RigName },
    IkContactInvalid { field: SmolStr, rule: SmolStr },
    /// err:skin.no_skeleton, err:skin.node_mismatch, err:skin.no_geometry, err:skin.no_skin, err:skin.vertex_out_of_range,
    /// err:skin.vertex_count_mismatch, err:skin.influence_invalid, err:skin.map_mismatch, err:skin.auto_failed
    SkinNoSkeleton { asset: Id<Asset> },
    SkinNodeMismatch { node: Id<Node>, skeleton_node: Id<Node> },
    SkinNoGeometry { node: Id<Node> },
    SkinNoSkin { asset: Id<Asset>, node: Id<Node> },
    SkinVertexOutOfRange { vertex: u32, count: u32 },
    SkinVertexCountMismatch { expected: u32, actual: u32 },
    SkinInfluenceInvalid { vertex: u32, rule: SmolStr },
    SkinMapMismatch { expected: u32, actual: u32 },
    SkinAutoFailed { rule: SmolStr },
    /// err:socket.not_found, err:socket.name_invalid, err:socket.name_taken, err:socket.bone_not_found, err:socket.frame_invalid
    SocketNotFound { socket: Id<Socket> },
    SocketNameInvalid { reason: SmolStr },
    SocketNameTaken { name: RigName },
    SocketBoneNotFound { bone: Id<Bone> },
    SocketFrameInvalid { field: SmolStr },
    /// err:pose.bone_not_found, err:pose.invalid_value, err:pose.retarget_incompatible, err:pose.gait_invalid,
    /// err:pose.other_skeleton
    PoseBoneNotFound { bone: Id<Bone> },
    PoseInvalidValue { field: SmolStr, rule: SmolStr },
    PoseRetargetIncompatible { rule: SmolStr },
    PoseGaitInvalid { rule: SmolStr },
    PoseOtherSkeleton { asset: Id<Asset>, node: Id<Node> },
}
```

## 3. Limits applied by all commands

| Quantity | Limit | Code on excess |
|---|---|---|
| Bones per skeleton | 256 | `err:rig.limit_exceeded` (`limit = 256`) |
| IK chains per skeleton | 64 | `err:rig.limit_exceeded` (`limit = 64`) |
| Contacts per skeleton | 32 | `err:rig.limit_exceeded` (`limit = 32`) |
| Sockets per asset | 256 | `err:rig.limit_exceeded` (`limit = 256`) |
| `VertexWeights` entries per `skin.set_weights` | 65 536 | `err:rig.limit_exceeded` (`limit = 65536`) |
| Raw influences per vertex | 32 | `err:skin.influence_invalid` (`rule = "too_many_raw"`) |
| Raw influences per `skin.set_weights` (sum over entries) | 131 072 | `err:rig.limit_exceeded` (`limit = 131072`) |

The named limits that the decision tables of this file use are declared here, once each (ADR-1116); the three automatic-weights rows are the constants `RIG_AUTO_WEIGHT_MAX_VERTICES`, `RIG_AUTO_MAX_BONES` and `RIG_JOB_VERTEX_THRESHOLD` of data-structures.md.

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.max_bones_per_skeleton` | `256` | bones | `REQ-RIG-080` |
| `limit.max_ik_chains_per_skeleton` | `64` | chains | `REQ-RIG-080` |
| `limit.max_contacts_per_skeleton` | `32` | contacts | `REQ-RIG-080` |
| `limit.max_sockets_per_asset` | `256` | sockets | `REQ-RIG-080` |
| `limit.max_weight_entries_per_command` | `65536` | entries | `REQ-RIG-080` |
| `limit.max_raw_influences_per_vertex` | `32` | influences | `REQ-RIG-080` |
| `limit.max_raw_influences_per_command` | `131072` | influences | `REQ-RIG-080` |
| `limit.rig_auto_weight_max_vertices` | `262144` | vertices | `REQ-RIG-042` |
| `limit.rig_auto_max_bones` | `64` | bones | `REQ-RIG-042` |
| `limit.rig_job_vertex_threshold` | `4096` | vertices | `REQ-RIG-042` |

Each limit is inclusive. A command that would exceed one returns the error before any change (REQ-RIG-080).

## 4. Commands

### 4.1 rig

### type:RigCommand — Payload enum of the `rig` namespace

- **Owner:** RIG

One variant per `cmd:rig.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum RigCommand {
    GenerateSkeleton { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, options: MeshSkeletonOptions },
    SetBindPose { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, pose: Pose },
}
```

### cmd:rig.generate_skeleton — Generate an authored skeleton for a node from its mesh

- **Satisfies:** REQ-RIG-040, REQ-RIG-041, REQ-RIG-080
- **Gating:** REQ-RIG-040, REQ-RIG-041, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.max_bones_per_skeleton
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, options: MeshSkeletonOptions }`. The asset must have no `Skeleton` component (DATA INV-DATA-016: at most one per asset). The node must carry a Geometry component. Plan skeletons are generator output and have no command (ADR-0560).
- **Result:** `()`. The `Skeleton` component, provenance `Authored`, is added to `node` (DATA component rules). Its bones and chains take counter ids; the result is the skeleton of generation.md §2 with the root at the node origin. The command has no root choice: `MeshSkeletonOptions` has no root field, and the root is the node origin by construction (ADR-0563, V13). The command never replaces a skeleton; to regenerate, the caller first removes the `Skeleton` component with DATA's `component.remove`, which is refused while a Skin, Sockets or Colliders reference the skeleton.
- **Errors:** `err:document.not_found`, `err:asset.not_found` and `err:node.not_found` (DATA's errors for an unknown document, asset or node, returned unchanged); `err:rig.skeleton_exists`; `err:rig.invalid_skeleton` (`rule` = `options`, `no_geometry`, `disconnected_mesh`, `too_few_vertices`, `degenerate_joint`); `err:rig.limit_exceeded`.
- **Undo:** One step. Restores the state before the component was added.
- **Surfaces:** MCP `rig_generate_skeleton`; CLI `eidovra rig generate-skeleton`; UI: the RIG inspector's "generate skeleton" action (UI names its control). An existing skeleton is never replaced by this command: it refuses with `err:rig.skeleton_exists`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-RIG-040` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-RIG-040` |
| 4 | `asset.has_skeleton_component(State, Asset)` | `err:rig.skeleton_exists` | `REQ-RIG-040`, `INV-DATA-016` |
| 5 | `generation.options_invalid(Options)` | `err:rig.invalid_skeleton` | `REQ-RIG-040`, `REQ-RIG-041` |
| 6 | `\+ node.has_geometry(State, Asset, Node)` | `err:rig.invalid_skeleton` | `REQ-RIG-040`, `REQ-RIG-041` |
| 7 | `mesh.vertex_count(State, Asset, Node) < 2` | `err:rig.invalid_skeleton` | `REQ-RIG-040`, `REQ-RIG-041` |
| 8 | `mesh.disconnected(State, Asset, Node)` | `err:rig.invalid_skeleton` | `REQ-RIG-040`, `REQ-RIG-041` |
| 9 | `generation.degenerate_joint(State, Asset, Node, Options)` | `err:rig.invalid_skeleton` | `REQ-RIG-040`, `REQ-RIG-041` |
| 10 | `generation.bone_count(State, Asset, Node, Options) > limit.max_bones_per_skeleton` | `err:rig.limit_exceeded` | `REQ-RIG-080` |
| 11 | `true` | `ok(rig.generated_state(State, Replica, Document, Asset, Node, Options), unit, [])` | `REQ-RIG-040`, `REQ-RIG-041` |

The `details.rule` of rows 6 to 9 is `no_geometry`, `too_few_vertices`, `disconnected_mesh` and `degenerate_joint`, in that order, and row 5 has `details.rule` = `options`. `generation.bone_count` is the number of bones `skeleton_from_mesh` produces (at most `max_joints`, so at most `RIG_FPGS_MAX_POINTS`, below `limit.max_bones_per_skeleton`: the row cannot hold when the options are in range). `generation.options_invalid(Options)` holds when `max_joints` is outside `[2, RIG_FPGS_MAX_POINTS]` or `min_branch` is outside `[0.01, 0.5]`, the ranges of `MeshSkeletonOptions` (section 2); it tests the payload alone, so it follows the skeleton-exists row and precedes the geometry rows.

### cmd:rig.set_bind_pose — Set the bind pose of a skeleton

- **Satisfies:** REQ-RIG-004, REQ-RIG-080
- **Gating:** REQ-RIG-004, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, pose: Pose }`. `pose.ik` must be empty (AC-RIG-004.2). The bind pose is checked in two stated steps, in this order, and the first failure refuses the command before any change. Step 1 applies the value checks of E1 of transform-fk.md §5 without its division step, in E1's order: every translation and every rotation component is finite (else `err:pose.invalid_value`, `field` = `translation` or `rotation`, `rule` = `non_finite`); every rotation satisfies `| |r| − 1 | ≤ GEO_EPS_UNIT` (else `field` = `rotation`, `rule` = `unit_band`); a ball-limited bone whose rotation has `d.x ≤ 0` fails with `rule` = `swing_beyond_90`. The stored rotation is the value given, not divided by its norm. Step 2 applies rule V12 (pixels-validation.md §2) to bone ids and the empty `ik` map. V12 is not run through the chain-key check of E1, so a chain key in the bind pose is reported as `bind_ik` and never as `err:ik.chain_not_found`.
- **Result:** `()`. `Skeleton::bind_pose` is replaced by `pose`.
- **Refusal on a skinned skeleton.** When the asset's Skeleton has a `Skin` component, the command returns `err:bone.skin_rebind_required` before any change. A new bind pose would move the skinned mesh without changing its vertices. The rest-geometry edits that keep the mesh still are `cmd:bone.update` with `keep_skin_fixed = true` (ADR-0554). The UI control "keep skin fixed" maps to that flag, not to this command.

This command has no keep-skin-fixed field, and it does not need one (ADR-0564). A bind-pose change on a skinned skeleton
is refused whatever the caller sends, because the bind world transforms are the frame the skin was authored in;
transform-fk.md §6 keeps them only for rest edits, which are `cmd:bone.update`. A caller that wants the pose
as rest geometry edits the bones with that command instead.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:pose.invalid_value` (`field`, `rule`), `err:pose.bone_not_found`, `err:rig.invalid_skeleton` (`rule = "bind_ik"`), `err:bone.skin_rebind_required`.
- **Undo:** One step.
- **Surfaces:** MCP `rig_set_bind_pose`; CLI `eidovra rig set-bind-pose`; UI: the inspector's "set bind pose from current pose" action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-004` |
| 5 | `pose.value_invalid(State, Asset, Node, Pose)` | `err:pose.invalid_value` | `REQ-RIG-004`, `REQ-RIG-080` |
| 6 | `pose.names_missing_bone(State, Asset, Node, Pose)` | `err:pose.bone_not_found` | `REQ-RIG-004` |
| 7 | `\+ pose.ik_empty(Pose)` | `err:rig.invalid_skeleton` | `REQ-RIG-004`, `AC-RIG-004.2` |
| 8 | `skeleton.has_skin(State, Asset, Node)` | `err:bone.skin_rebind_required` | `REQ-RIG-004`, `ADR-0554` |
| 9 | `true` | `ok(rig.bind_pose_state(State, Asset, Node, Pose), unit, [])` | `REQ-RIG-004`, `REQ-RIG-080` |

Row 5 is step 1 of the Payload line (the value checks of E1 of transform-fk.md section 5 without its division step, in E1's order: finite, unit band, `swing_beyond_90`; `details.field` and `details.rule` as the Payload line states), rows 6 and 7 are step 2, rule V12 applied to bone ids and to the empty `ik` map; row 7 has `details.rule = bind_ik`, and a chain key is reported as `bind_ik` and never as `err:ik.chain_not_found`. The skinned-skeleton refusal (row 8) follows, as the section lists it after the two steps.

### 4.2 bone

### type:BoneCommand — Payload enum of the `bone` namespace

- **Owner:** RIG

One variant per `cmd:bone.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum BoneCommand {
    Create { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: RigName, parent: Option<Id<Bone>>, head: Vec3, direction: Vec3, length: f64, roll: f64, role: BoneRole, side: BoneSide, ordinal: u16, joint: JointLimit },
    Update { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, bone: Id<Bone>, patch: BonePatch, keep_skin_fixed: bool },
    Remove { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, bone: Id<Bone>, confirm_lose: u32 },
}
```

### cmd:bone.create — Add a bone

- **Satisfies:** REQ-RIG-001, REQ-RIG-002, REQ-RIG-003, REQ-RIG-080
- **Gating:** REQ-RIG-001, REQ-RIG-002, REQ-RIG-003, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.max_bones_per_skeleton
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: RigName, parent: Option<Id<Bone>>, head: Vec3, direction: Vec3, length: f64, roll: f64, role: BoneRole, side: BoneSide, ordinal: u16, joint: JointLimit }`. A `parent` of `None` is allowed only when the skeleton has no bone yet (V15).
- **Result:** `Id<Bone>`, the new bone's id.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:bone.name_invalid`, `err:bone.name_taken`, `err:bone.parent_not_found`, `err:bone.invalid_geometry`, `err:bone.joint_invalid`, `err:bone.ordinal_taken`, `err:rig.limit_exceeded`, `err:rig.invalid_skeleton` (`rule = "root_count"`), `err:rig.invalid_skeleton` (`rule = "root_offset"`, a root bone whose head is not at the origin).
- **Undo:** One step.
- **Surfaces:** MCP `bone_create`; CLI `eidovra bone create`; UI: the bone list's "add bone" action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-001` |
| 5 | `\+ rig.name_ok(Name)` | `err:bone.name_invalid` | `REQ-RIG-002` |
| 6 | `skeleton.has_bone_named(State, Asset, Node, Name)` | `err:bone.name_taken` | `REQ-RIG-002` |
| 7 | `option.is_some(Parent) and \+ skeleton.has_bone(State, Asset, Node, option.get(Parent))` | `err:bone.parent_not_found` | `REQ-RIG-001` |
| 8 | `bone.geometry_invalid(Head, Direction, Length, Roll)` | `err:bone.invalid_geometry` | `REQ-RIG-002` |
| 9 | `bone.joint_invalid(Joint, Direction, Roll)` | `err:bone.joint_invalid` | `REQ-RIG-003` |
| 10 | `skeleton.ordinal_taken(State, Asset, Node, Role, Side, Ordinal)` | `err:bone.ordinal_taken` | `REQ-RIG-002` |
| 11 | `skeleton.bone_count(State, Asset, Node) >= limit.max_bones_per_skeleton` | `err:rig.limit_exceeded` | `REQ-RIG-080` |
| 12 | `option.is_none(Parent) and skeleton.bone_count(State, Asset, Node) > 0` | `err:rig.invalid_skeleton` | `REQ-RIG-001` |
| 13 | `option.is_none(Parent) and Head \== v3.zero` | `err:rig.invalid_skeleton` | `REQ-RIG-001` |
| 14 | `true` | `ok(bone.created_state(State, Replica, Document, Asset, Node, Name, Parent, Head, Direction, Length, Roll, Role, Side, Ordinal, Joint), bone.created_id(State, Replica), [])` | `REQ-RIG-001`, `REQ-RIG-002`, `REQ-RIG-003`, `REQ-RIG-080` |

`details.rule` of the two `err:rig.invalid_skeleton` rows is `root_count` (a `None` parent when the skeleton already has a bone, V15) and `root_offset` (a root bone whose head is not at the origin), in the order of the Errors field.

### cmd:bone.update — Replace fields of a bone

- **Satisfies:** REQ-RIG-002, REQ-RIG-003, REQ-RIG-013, REQ-RIG-080
- **Gating:** REQ-RIG-002, REQ-RIG-003, REQ-RIG-013, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, bone: Id<Bone>, patch: BonePatch, keep_skin_fixed: bool }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:bone.not_found`, `err:bone.name_invalid`, `err:bone.name_taken`, `err:bone.parent_not_found`, `err:bone.invalid_geometry`, `err:bone.joint_invalid`, `err:bone.ordinal_taken`, `err:bone.skin_rebind_required`, `err:rig.invalid_skeleton` (`rule` = `parent_cycle`, `root_count`, `root_offset`), `err:ik.chain_invalid` (`rule` as in ik.md §2, `chain` = the first failing chain in ascending RigName order).
- **Undo:** One step. When `keep_skin_fixed` is true and the patch changes rest geometry, the bind pose is recomputed by transform-fk.md §6 in the same step.
- **Surfaces:** MCP `bone_update`; CLI `eidovra bone update`; UI: the bone inspector fields.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-002` |
| 5 | `\+ skeleton.has_bone(State, Asset, Node, Bone)` | `err:bone.not_found` | `REQ-RIG-002` |
| 6 | `option.is_some(patch.name(Patch)) and \+ rig.name_ok(option.get(patch.name(Patch)))` | `err:bone.name_invalid` | `REQ-RIG-002` |
| 7 | `option.is_some(patch.name(Patch)) and skeleton.other_bone_named(State, Asset, Node, Bone, option.get(patch.name(Patch)))` | `err:bone.name_taken` | `REQ-RIG-002` |
| 8 | `patch.parent_given_missing(State, Asset, Node, Patch)` | `err:bone.parent_not_found` | `REQ-RIG-002` |
| 9 | `patch.geometry_invalid(State, Asset, Node, Bone, Patch)` | `err:bone.invalid_geometry` | `REQ-RIG-002` |
| 10 | `patch.joint_invalid(State, Asset, Node, Bone, Patch)` | `err:bone.joint_invalid` | `REQ-RIG-003` |
| 11 | `patch.ordinal_taken(State, Asset, Node, Bone, Patch)` | `err:bone.ordinal_taken` | `REQ-RIG-002` |
| 12 | `patch.changes_rest(Patch) and skeleton.has_skin(State, Asset, Node) and KeepSkinFixed == false` | `err:bone.skin_rebind_required` | `REQ-RIG-013`, `ADR-0554` |
| 13 | `patch.creates_cycle(State, Asset, Node, Bone, Patch)` | `err:rig.invalid_skeleton` | `REQ-RIG-002` |
| 14 | `patch.clears_parent(Patch) and skeleton.other_root_exists(State, Asset, Node, Bone)` | `err:rig.invalid_skeleton` | `REQ-RIG-002` |
| 15 | `patch.moves_root_head_off_origin(State, Asset, Node, Bone, Patch)` | `err:rig.invalid_skeleton` | `REQ-RIG-002` |
| 16 | `patch.first_failing_chain(State, Asset, Node, Bone, Patch) \== None()` | `err:ik.chain_invalid` | `REQ-RIG-013` |
| 17 | `true` | `ok(bone.updated_state(State, Document, Asset, Node, Bone, Patch, KeepSkinFixed), unit, [])` | `REQ-RIG-002`, `REQ-RIG-003`, `REQ-RIG-013`, `REQ-RIG-080` |

The three `err:rig.invalid_skeleton` rows carry `details.rule` = `parent_cycle`, `root_count` and `root_offset`, in the order of the Errors field. `patch.changes_rest(Patch)` holds when the patch changes `head`, `direction`, `length`, `roll` or `parent` (rule 1 of the section); `patch.moves_root_head_off_origin` is rule 4. `patch.first_failing_chain` re-validates every chain of the skeleton after the patch by rules C1 to C8 and O1 (rule 3), and the first failing chain in ascending `RigName` order is `details.chain`. When `KeepSkinFixed` is true and the patch changes rest geometry, `bone.updated_state` also recomputes the bind pose by transform-fk.md section 6 in the same step. A stored skeleton without the bone is `err:bone.not_found`; a node without a skeleton is `err:rig.no_skeleton`, which the table tests first.

Rules:

1. A patch that changes `head`, `direction`, `length`, `roll` or `parent` on a skeleton with a `Skin` component requires
   `keep_skin_fixed = true`; otherwise the command returns `err:bone.skin_rebind_required` before any change.
2. A `parent` change that would create a cycle is `err:rig.invalid_skeleton` (`rule = "parent_cycle"`). Setting the parent
   to `Clear` makes the bone a root; it is refused with `rule = "root_count"` when another root exists.
3. After the patch, every chain of the skeleton is re-validated by rules C1 to C8 and O1 (ik.md §2). The first failing chain in ascending
   RigName order refuses the command with `err:ik.chain_invalid`, and the chain is not removed. A patch that changes a link's head,
   length or parent is therefore refused whenever it breaks contiguity (C2, C3); the caller removes or rebuilds the chain first.
4. A patch that changes a rest value of the root bone (`head`, `direction` or `length`) requires `head` to stay at the origin
   (rule `root_offset`).

### cmd:bone.remove — Remove a bone and its subtree

- **Satisfies:** REQ-RIG-001, REQ-RIG-080
- **Gating:** REQ-RIG-001, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, bone: Id<Bone>, confirm_lose: u32 }`. `confirm_lose` is the number of items the cascade removes, the sum of the counts the dry run reports by kind: IK chains and contact points naming a removed bone, and session and bind pose entries of removed bones.
- **Result:** `()`. The bone and every descendant (DATA reference R23, Cascade) are removed. IK chains and contact points that name a removed bone are removed in the same step. Session pose entries of removed bones are removed. The bind pose entries of removed bones (`Skeleton::bind_pose.bones`) are removed in the same step, so no entry of a removed bone remains and `qry:rig.validate` reports no V12 error. No other command removes a bone id; DATA's removal of the `Skeleton` component removes its whole bind pose with it.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:bone.not_found`, `err:bone.in_use`, `err:rig.invalid_skeleton` (`rule = "empty"`, when the removal would leave zero bones; section 1.6), `err:destructive.confirm_mismatch` (`expected`, `actual`). `err:bone.in_use` lists, in `details.referrers`, each `{ rule, id }` for a Skin (R08), Sockets (R09) or Colliders (R10) reference to a bone of the subtree, where `id` is the `BoneReferrer` of section 2 (the skin influence entry, the socket id, the collider id); nothing is removed in that case.
- **Undo:** One undo step restores the removed bones with their chains, contacts and pose entries.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always, because every removal cascades to the bone's subtree; removes the IK chains, contact points and pose entries that name a removed bone; the dry run reports the counts by kind and the ids in ascending order.
- **Surfaces:** MCP `bone_remove`; CLI `eidovra bone remove`; UI: the bone list's remove action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-001` |
| 5 | `\+ skeleton.has_bone(State, Asset, Node, Bone)` | `err:bone.not_found` | `REQ-RIG-001` |
| 6 | `bone.subtree_referrers(State, Asset, Node, Bone) \== []` | `err:bone.in_use` | `REQ-RIG-001` |
| 7 | `skeleton.bone_count(State, Asset, Node) - bone.subtree_size(State, Asset, Node, Bone) < 1` | `err:rig.invalid_skeleton` | `REQ-RIG-001` |
| 8 | `ConfirmLose \== destructive.dry_run_count(State, Document, Asset, Node, Bone)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 9 | `true` | `ok(bone.removed_state(State, Document, Asset, Node, Bone), unit, [])` | `REQ-RIG-001`, `REQ-RIG-080` |

The row that would leave zero bones has `details.rule` = `empty`. `bone.removed_state` removes the bone and every descendant, the IK chains and contact points that name a removed bone, the session pose entries and the bind pose entries of removed bones, in one step (Result line).

### 4.3 ik

### type:IkCommand — Payload enum of the `ik` namespace

- **Owner:** RIG

One variant per `cmd:ik.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum IkCommand {
    ChainCreate { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: RigName, bones: Vec<Id<Bone>>, solver: IkSolver, target: IkTarget, pole: Option<PoleTarget>, weight: f64, iterations: u32, tolerance: f64 },
    ChainUpdate { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, chain: RigName, patch: ChainPatch },
    ChainRemove { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, chain: RigName },
    ContactSet { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, contact: Option<RigName>, name: RigName, bone: Id<Bone>, offset: Vec3, chain: Option<RigName>, threshold: f64, radius: f64 },
    ContactRemove { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, contact: RigName },
}
```

### cmd:ik.chain_create — Add an IK chain

- **Satisfies:** REQ-RIG-020, REQ-RIG-021, REQ-RIG-022, REQ-RIG-080
- **Gating:** REQ-RIG-020, REQ-RIG-021, REQ-RIG-022, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.max_ik_chains_per_skeleton
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: RigName, bones: Vec<Id<Bone>>, solver: IkSolver, target: IkTarget, pole: Option<PoleTarget>, weight: f64, iterations: u32, tolerance: f64 }`.
- **Result:** `RigName`, the name of the new chain. The name is its key in the skeleton (ik.md §1); chains have no `Id`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:ik.name_invalid`, `err:ik.name_taken`, `err:ik.chain_invalid` (`rule` per ik.md §2, rules C1 to C8 and O1), `err:rig.limit_exceeded`.
- **Undo:** One step.
- **Surfaces:** MCP `ik_chain_create`; CLI `eidovra ik chain-create`; UI: the IK panel's "new chain" action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-020` |
| 5 | `\+ rig.name_ok(Name)` | `err:ik.name_invalid` | `REQ-RIG-020` |
| 6 | `skeleton.has_chain_or_contact_named(State, Asset, Node, Name)` | `err:ik.name_taken` | `REQ-RIG-020` |
| 7 | `chain.invalid(State, Asset, Node, Bones, Solver, Target, Pole, Weight, Iterations, Tolerance)` | `err:ik.chain_invalid` | `REQ-RIG-020`, `REQ-RIG-021`, `REQ-RIG-022` |
| 8 | `skeleton.chain_count(State, Asset, Node) >= limit.max_ik_chains_per_skeleton` | `err:rig.limit_exceeded` | `REQ-RIG-080` |
| 9 | `true` | `ok(ik.chain_created_state(State, Document, Asset, Node, Name, Bones, Solver, Target, Pole, Weight, Iterations, Tolerance), Name, [])` | `REQ-RIG-020`, `REQ-RIG-021`, `REQ-RIG-022`, `REQ-RIG-080` |

The `chain.invalid` row is the first failing rule of C1 to C8 and O1 (ik.md section 2), which is `details.rule`.

### cmd:ik.chain_update — Replace fields of an IK chain

- **Satisfies:** REQ-RIG-020, REQ-RIG-021, REQ-RIG-080
- **Gating:** REQ-RIG-020, REQ-RIG-021, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, chain: RigName, patch: ChainPatch }`. `chain` is the chain's current name.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:ik.chain_not_found`, `err:ik.name_invalid`, `err:ik.name_taken`, `err:ik.chain_invalid`.
- **Undo:** One step.
- **Surfaces:** MCP `ik_chain_update`; CLI `eidovra ik chain-update`; UI: the IK panel's chain fields.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-020` |
| 5 | `\+ skeleton.has_chain(State, Asset, Node, Chain)` | `err:ik.chain_not_found` | `REQ-RIG-020` |
| 6 | `option.is_some(patch.name(Patch)) and \+ rig.name_ok(option.get(patch.name(Patch)))` | `err:ik.name_invalid` | `REQ-RIG-020` |
| 7 | `option.is_some(patch.name(Patch)) and skeleton.other_chain_or_contact_named(State, Asset, Node, Chain, option.get(patch.name(Patch)))` | `err:ik.name_taken` | `REQ-RIG-020` |
| 8 | `chain.patched_invalid(State, Asset, Node, Chain, Patch)` | `err:ik.chain_invalid` | `REQ-RIG-020`, `REQ-RIG-021` |
| 9 | `true` | `ok(ik.chain_updated_state(State, Document, Asset, Node, Chain, Patch), unit, [])` | `REQ-RIG-020`, `REQ-RIG-021`, `REQ-RIG-080` |

### cmd:ik.chain_remove — Remove an IK chain

- **Satisfies:** REQ-RIG-080
- **Gating:** REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, chain: RigName }`.
- **Result:** `()`. Contact points that name the chain lose the reference (`chain = None`); session pose entries of the chain are removed.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:ik.chain_not_found`.
- **Undo:** One step.
- **Surfaces:** MCP `ik_chain_remove`; CLI `eidovra ik chain-remove`; UI: the IK panel's remove action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-080` |
| 5 | `\+ skeleton.has_chain(State, Asset, Node, Chain)` | `err:ik.chain_not_found` | `REQ-RIG-080` |
| 6 | `true` | `ok(ik.chain_removed_state(State, Document, Asset, Node, Chain), unit, [])` | `REQ-RIG-080` |

### cmd:ik.contact_set — Create or replace a contact point

- **Satisfies:** REQ-RIG-006, REQ-RIG-080
- **Gating:** REQ-RIG-006, REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.max_contacts_per_skeleton
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, contact: Option<RigName>, name: RigName, bone: Id<Bone>, offset: Vec3, chain: Option<RigName>, threshold: f64, radius: f64 }`. `contact` is the current name of the contact being replaced; `None` creates a contact. `name` is the stored name. `chain` names the chain this contact drives, and at most one contact of a skeleton may name a given chain (rule V09, pixels-validation.md §2; `rule` = `chain_taken` otherwise). `radius` is the foot contact radius of data-structures.md §6.2 (in `[0, RIG_BONE_LENGTH_MAX]` metres), stored as given; `threshold` is the contact tolerance and is not the radius.
- **Result:** `RigName`, the name of the stored contact.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:ik.contact_not_found`, `err:ik.contact_invalid` (`field`, `rule`; `field` = `chain`, `rule` = `chain_taken` for a second contact on one chain), `err:ik.name_invalid`, `err:ik.name_taken`, `err:bone.not_found`, `err:ik.chain_not_found`, `err:rig.limit_exceeded`.
- **Undo:** One step.
- **Surfaces:** MCP `ik_contact_set`; CLI `eidovra ik contact-set`; UI: the contact list.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-006` |
| 5 | `option.is_some(Contact) and \+ skeleton.has_contact(State, Asset, Node, option.get(Contact))` | `err:ik.contact_not_found` | `REQ-RIG-006` |
| 6 | `contact.field_invalid(State, Asset, Node, Contact, Bone, Offset, Chain, Threshold, Radius)` | `err:ik.contact_invalid` | `REQ-RIG-006` |
| 7 | `\+ rig.name_ok(Name)` | `err:ik.name_invalid` | `REQ-RIG-006` |
| 8 | `skeleton.other_chain_or_contact_named_for(State, Asset, Node, Contact, Name)` | `err:ik.name_taken` | `REQ-RIG-006` |
| 9 | `\+ skeleton.has_bone(State, Asset, Node, Bone)` | `err:bone.not_found` | `REQ-RIG-006` |
| 10 | `option.is_some(Chain) and \+ skeleton.has_chain(State, Asset, Node, option.get(Chain))` | `err:ik.chain_not_found` | `REQ-RIG-006` |
| 11 | `option.is_none(Contact) and skeleton.contact_count(State, Asset, Node) >= limit.max_contacts_per_skeleton` | `err:rig.limit_exceeded` | `REQ-RIG-080` |
| 12 | `true` | `ok(ik.contact_set_state(State, Document, Asset, Node, Contact, Name, Bone, Offset, Chain, Threshold, Radius), Name, [])` | `REQ-RIG-006`, `REQ-RIG-080` |

`contact.field_invalid` holds when rule V09 fails: `offset` not finite, `threshold` outside `[1e-6, 1e-1]`, `radius` not finite or outside `[0, RIG_BONE_LENGTH_MAX]`, or a second contact naming the chain (`field` = `chain`, `rule` = `chain_taken`). The bone and chain existence of V09 are the bone and chain rows of the table, with their own codes, as the Errors field lists them.

### cmd:ik.contact_remove — Remove a contact point

- **Satisfies:** REQ-RIG-080
- **Gating:** REQ-RIG-080, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, contact: RigName }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:ik.contact_not_found`.
- **Undo:** One step.
- **Surfaces:** MCP `ik_contact_remove`; CLI `eidovra ik contact-remove`; UI: the contact list's remove action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-080` |
| 5 | `\+ skeleton.has_contact(State, Asset, Node, Contact)` | `err:ik.contact_not_found` | `REQ-RIG-080` |
| 6 | `true` | `ok(ik.contact_removed_state(State, Document, Asset, Node, Contact), unit, [])` | `REQ-RIG-080` |

### 4.4 skin

### type:SkinCommand — Payload enum of the `skin` namespace

- **Owner:** RIG

One variant per `cmd:skin.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SkinCommand {
    AutoWeights { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, options: AutoWeightOptions, confirm_lose: u32 },
    SetWeights { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, entries: Vec<VertexWeights> },
    RemapVertices { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, vertex_maps: Vec<VertexMap> },
}
```

### cmd:skin.auto_weights — Compute authored skin weights from the mesh and the skeleton

- **Satisfies:** REQ-RIG-042, REQ-RIG-031, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-042, REQ-RIG-031, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** eff:Job
- **Limits:** limit.rig_auto_weight_max_vertices, limit.rig_auto_max_bones, limit.rig_job_vertex_threshold
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, options: AutoWeightOptions, confirm_lose: u32 }`. `confirm_lose` is the number of influence entries (vertex and bone pairs) of the node's current `Skin` that the result replaces, the count the dry run reports; it is 0 when the node has no Skin.
- **Result:** `()`. The `Skin` component of `node`, provenance `Authored`, is replaced by the computed `SkinWeights` (DATA component rules). No other component changes.
- **Job path.** At or above `RIG_JOB_VERTEX_THRESHOLD` vertices the computation is an `Effect::Job` of kind `RigAutoWeights`
  (ARCH `JobKind`, `_interfaces.md`). Its request carries the canonical bytes of the mesh, the skeleton bind pose and
  bones, and the `ContentHash` of each. The command returns `()` at once, and no state changes until the job's
  `EffectResult` arrives. When the result arrives:
  - if the current `ContentHash` of the mesh and of the skeleton equal the hashes of the request, the result is installed
    as one undo step, with one revision;
  - if they differ (the asset changed since the request), the result is discarded and the state is unchanged. The discard
    is reported as a diagnostic with `err:skin.auto_failed` (`rule = "stale_input"`);
  - if the job fails or is cancelled, the state is unchanged and the result carries `err:skin.auto_failed` (`rule = "job_failed"` or `"job_cancelled"`).
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:skin.no_skeleton`, `err:skin.node_mismatch` (`node` is not the node carrying the `Skeleton`; section 6), `err:rig.invalid_skeleton` (`rule` = `empty`), `err:skin.auto_failed` (`rule` = `limit`, `no_geometry`, `stale_input`, `job_failed`, `job_cancelled`), `err:skin.vertex_count_mismatch`, `err:destructive.confirm_mismatch` (`expected`, `actual`).
- **Undo:** One undo step restores the replaced `Skin`, its hand-painted weights included.
- **Guard:** destructive, architecture/derived-content.md section 6.7: the guard applies always, because the result replaces the node's whole `Skin`, hand-painted weights included; removes every influence entry of the replaced `Skin`; the dry run reports the counts by kind (influence entries per bone) and the ids in ascending order.
- **Surfaces:** MCP `skin_auto_weights`; CLI `eidovra skin auto-weights`; UI: the skin panel's "auto weights" action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:skin.no_skeleton` | `REQ-RIG-042` |
| 5 | `\+ skeleton.on_node(State, Asset, Node)` | `err:skin.node_mismatch` | `REQ-RIG-042` |
| 6 | `skeleton.bone_count(State, Asset, Node) < 1` | `err:rig.invalid_skeleton` | `REQ-RIG-042`, `REQ-RIG-083` |
| 7 | `\+ node.has_geometry(State, Asset, Node)` | `err:skin.auto_failed` | `REQ-RIG-042` |
| 8 | `mesh.vertex_count(State, Asset, Node) > limit.rig_auto_weight_max_vertices or skeleton.bone_count(State, Asset, Node) > limit.rig_auto_max_bones` | `err:skin.auto_failed` | `REQ-RIG-042`, `REQ-RIG-083` |
| 9 | `skin.exists_with_other_count(State, Asset, Node)` | `err:skin.vertex_count_mismatch` | `REQ-RIG-031` |
| 10 | `ConfirmLose \== destructive.dry_run_count(State, Document, Asset, Node)` | `err:destructive.confirm_mismatch` | `REQ-ARCH-209` |
| 11 | `mesh.vertex_count(State, Asset, Node) >= limit.rig_job_vertex_threshold` | `ok(State, unit, [Job(RigAutoWeights(mesh.hash(State, Asset, Node), skeleton.hash(State, Asset, Node)))])` | `REQ-RIG-042`, `REQ-RIG-080`, `ADR-1063` |
| 12 | `true` | `ok(skin.auto_weights_state(State, Document, Asset, Node, Options), unit, [])` | `REQ-RIG-042`, `REQ-RIG-031`, `REQ-RIG-083` |

The no-geometry row and the limit row carry `details.rule` = `no_geometry` and `limit`. The rules `stale_input`, `job_failed` and `job_cancelled` of `err:skin.auto_failed` are outcomes of the job's `EffectResult` (Job path of the section), not of this command, so no row has them. The job row is the job path: at or above `RIG_JOB_VERTEX_THRESHOLD` vertices the command returns `()` at once and changes no state until the result arrives; the last row is the inline path. The Errors field does not say which of the no-geometry row and the count-mismatch row is checked first when both hold, and lists `err:skin.vertex_count_mismatch` last; the rows follow the Errors field. When the result is installed, the transition appends its history entry (ADR-1171, decision D1); the job row itself emits only the `Job` effect.

### cmd:skin.set_weights — Set influences of vertices

- **Satisfies:** REQ-RIG-031, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-031, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.max_raw_influences_per_vertex, limit.max_weight_entries_per_command, limit.max_raw_influences_per_command
- **Generator:** gen.SkinSetWeights
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, entries: Vec<VertexWeights> }`. Entries are applied in list order; a repeated vertex keeps its last entry.
- **Result:** `()`. Vertices not listed keep their influences. When the node has a Skeleton but no `Skin`, the command creates the Skin (provenance `Authored`): every vertex not listed receives the fresh-vertex influence of skinning.md §5, the nearest bone with weight 1, so that INV-RIG-003 holds for every vertex.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:skin.no_skeleton` (the asset has no `Skeleton` component), `err:skin.node_mismatch` (`node` is not the node carrying the `Skeleton`; the skin shares the skeleton's object space only on that node, skinning.md §0), `err:skin.no_geometry` (the node has no Geometry), `err:rig.invalid_skeleton` (`rule` = `empty`), `err:skin.vertex_out_of_range` (`vertex`, `count`), `err:skin.influence_invalid` (`vertex`, `rule`), `err:bone.not_found`, `err:rig.limit_exceeded`.
- **Undo:** One step.
- **Surfaces:** MCP `skin_set_weights`; CLI `eidovra skin set-weights` (reads a JSON file); UI: weight painting tools (UI names them).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:skin.no_skeleton` | `REQ-RIG-031` |
| 5 | `\+ skeleton.on_node(State, Asset, Node)` | `err:skin.node_mismatch` | `REQ-RIG-031` |
| 6 | `\+ node.has_geometry(State, Asset, Node)` | `err:skin.no_geometry` | `REQ-RIG-031` |
| 7 | `skeleton.bone_count(State, Asset, Node) < 1` | `err:rig.invalid_skeleton` | `REQ-RIG-031` |
| 8 | `weights.vertex_out_of_range(State, Asset, Node, Entries)` | `err:skin.vertex_out_of_range` | `REQ-RIG-031` |
| 9 | `weights.influence_invalid(Entries, limit.max_raw_influences_per_vertex)` | `err:skin.influence_invalid` | `REQ-RIG-031`, `REQ-RIG-080` |
| 10 | `weights.names_missing_bone(State, Asset, Node, Entries)` | `err:bone.not_found` | `REQ-RIG-031` |
| 11 | `array.len(Entries) > limit.max_weight_entries_per_command or weights.raw_total(Entries) > limit.max_raw_influences_per_command` | `err:rig.limit_exceeded` | `REQ-RIG-080` |
| 12 | `true` | `ok(skin.weights_set_state(State, Document, Asset, Node, Entries), unit, [])` | `REQ-RIG-031`, `REQ-RIG-080`, `REQ-RIG-083` |

The `skeleton.bone_count` row has `details.rule` = `empty`. `weights.influence_invalid` covers the raw list rules of skinning.md section 4.1 and `rule = "too_many_raw"` for more than 32 raw influences of one vertex. The limit row is checked after the content rows, in the order of the Errors field; section 3 says a limit error is returned "before any change", which the row also does. The text does not order the count limits against the content rows, and the rows follow the Errors field, as section 8 states.
```noema gen.SkinSetWeights
def gen.Influences :: u64 -> u64 -> array(id(bone)) -> u64 -> array(tuple(id(bone), f64)).
gen.Influences(Seed, Case, Bones, N) :=
    array.tabulate(N, fn(K) => Pair(rand.pick(seed.derive(Seed, "bone", K), Case, Bones),
                                    f64.from_int(rand.range(seed.derive(Seed, "weight", K), Case, 1, 1000)) / 1000.0)).

def gen.VertexWeights :: u64 -> u64 -> array(id(bone)) -> u64 -> vertex_weights.
gen.VertexWeights(Seed, Case, Bones, VertexCount) :=
    VertexWeights(rand.range(seed.derive(Seed, "vertex"), Case, 0, VertexCount - 1),
        gen.Influences(seed.derive(Seed, "influences"), Case, Bones, rand.range(seed.derive(Seed, "count"), Case, 1, limit.max_raw_influences_per_vertex))).

def gen.SkinSetWeights :: u64 -> u64 -> array(id(bone)) -> u64 -> array(vertex_weights).
gen.SkinSetWeights(Seed, Case, Bones, VertexCount) :=
    array.tabulate(rand.range(seed.derive(Seed, "entries"), Case, 1, 64),
                   fn(K) => gen.VertexWeights(seed.derive(Seed, "entry", K), Case, Bones, VertexCount)).
```

The generator draws entry lists of 1 to 64 entries, each naming a vertex below `VertexCount` (a repeated vertex is possible and keeps its last entry, as the Payload line says) with 1 to `limit.max_raw_influences_per_vertex` raw influences on bones of `Bones`, each weight a thousandth between 0.001 and 1.0. The totals stay below `limit.max_weight_entries_per_command` and `limit.max_raw_influences_per_command`; the refusal cases are tables of explicit values. The indexed sub-seed `seed.derive(S, "name", K)` and `array.tabulate` are those of `traceability/mechanical-forms.md` section 7.

### cmd:skin.remap_vertices — Carry skin through a topology edit

- **Satisfies:** REQ-RIG-033, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-033, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, vertex_maps: Vec<VertexMap> }`. `VertexMap` is GEO's (`mesh3.md`). `vertex_maps` is the level chain of one topology edit, in level order: one map for a single-level edit, and `level_maps` of a multi-level subdivision (subdivision.md, ADR-0314) with `vertex_maps[l].new_count = vertex_maps[l + 1].old_count`.
- **Result:** `()`. The skin's vertex list is replaced by the merge of skinning.md §5, computed over the composed chain (ADR-0567). When the node has a Skeleton but no `Skin`, there are no influence lists to merge: the command validates the chain, changes nothing and creates no `Skin`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:skin.no_skeleton`, `err:skin.node_mismatch` (checked after `err:skin.no_skeleton`), `err:skin.no_geometry` (the node has no Geometry; checked after `err:skin.node_mismatch`), `err:skin.map_mismatch` (`expected`, `actual`; also when `vertex_maps` is empty or two consecutive maps of the chain do not match), `err:skin.influence_invalid`.
- **Undo:** One step, grouped with the GEO command in the same transaction (ADR-0308).
- **Surfaces:** MCP `skin_remap_vertices` (issued by the caller in the same `txn.apply` as the GEO command); CLI: none (carried by `eidovra batch`); UI: none (the geometry panel issues it with the geometry command).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:skin.no_skeleton` | `REQ-RIG-033` |
| 5 | `\+ skeleton.on_node(State, Asset, Node)` | `err:skin.node_mismatch` | `REQ-RIG-033` |
| 6 | `\+ node.has_geometry(State, Asset, Node)` | `err:skin.no_geometry` | `REQ-RIG-033` |
| 7 | `remap.chain_mismatch(State, Asset, Node, VertexMaps)` | `err:skin.map_mismatch` | `REQ-RIG-033` |
| 8 | `remap.influence_invalid(State, Asset, Node, VertexMaps)` | `err:skin.influence_invalid` | `REQ-RIG-033` |
| 9 | `true` | `ok(skin.remapped_state(State, Document, Asset, Node, VertexMaps), unit, [])` | `REQ-RIG-033`, `REQ-RIG-083`, `ADR-0567` |

`remap.chain_mismatch` holds when `VertexMaps` is empty, when the `old_count` of the first map differs from the current vertex count, when two consecutive maps do not satisfy `VertexMaps[l].new_count = VertexMaps[l + 1].old_count`, or when a map that is not the last of the chain holds a fresh vertex (an empty `origin` entry; skinning.md section 5 allows fresh vertices only in the final map). The details of `err:skin.map_mismatch` are `expected` and `actual`, taken from the first class that applies, in the order of this sentence: for a first `old_count` that differs, `expected` is the current vertex count and `actual` is that `old_count`; for consecutive maps that do not match at the first such `l`, `expected` is `VertexMaps[l].new_count` and `actual` is `VertexMaps[l + 1].old_count`; for a fresh vertex in an intermediate map, at the first such level `l`, `expected` is `l` and `actual` is `l + 1` (the level whose map holds the fresh vertex, and the level that follows it; AC-RIG-033.2).

```noema remap.chain
def remap.is_empty_origin :: array(pair(u32, f64)) -> bool.
remap.is_empty_origin(Origin) := array.len(Origin) == 0.

def remap.has_fresh :: vertex_map -> bool.
remap.has_fresh(Map) := array.any(origin(Map), remap.is_empty_origin).

def remap.first_link :: array(vertex_map) -> u64 -> u64.
remap.first_link(Maps, L) :=
    (   L + 1 >= array.len(Maps) -> array.len(Maps)
    ;   new_count(array.at(Maps, L)) \== old_count(array.at(Maps, L + 1)) -> L
    ;   remap.first_link(Maps, L + 1) ).

def remap.first_fresh :: array(vertex_map) -> u64 -> u64.
remap.first_fresh(Maps, L) :=
    (   L + 1 >= array.len(Maps) -> array.len(Maps)
    ;   remap.has_fresh(array.at(Maps, L)) -> L
    ;   remap.first_fresh(Maps, L + 1) ).

def remap.expected :: u64 -> array(vertex_map) -> u64.
remap.expected(Count, Maps) :=
    (   old_count(array.at(Maps, 0)) \== Count -> Count
    ;   remap.first_link(Maps, 0) < array.len(Maps) -> new_count(array.at(Maps, remap.first_link(Maps, 0)))
    ;   remap.first_fresh(Maps, 0) ).

def remap.actual :: u64 -> array(vertex_map) -> u64.
remap.actual(Count, Maps) :=
    (   old_count(array.at(Maps, 0)) \== Count -> old_count(array.at(Maps, 0))
    ;   remap.first_link(Maps, 0) < array.len(Maps) -> old_count(array.at(Maps, remap.first_link(Maps, 0) + 1))
    ;   remap.first_fresh(Maps, 0) + 1 ).

def remap.chain_mismatch :: app_state -> id(asset) -> id(node) -> array(vertex_map) -> bool.
remap.chain_mismatch(State, Asset, Node, Maps) :=
    array.len(Maps) == 0
    or old_count(array.at(Maps, 0)) \== node.vertex_count(State, Asset, Node)
    or remap.first_link(Maps, 0) < array.len(Maps)
    or remap.first_fresh(Maps, 0) < array.len(Maps).
```

The block restates the four classes of the sentence above. A level is the index of a map in the chain. `remap.first_link` and `remap.first_fresh` return the length of the chain when there is no such level. The details are not defined for an empty chain, which carries no level. When the node has a Skeleton but no Skin the outcome state is `State` itself and no Skin is created (Result line); the success row has the same history entry appended in that case, as every successful authored command does (ADR-1171, decision D1).

### 4.5 socket

### type:SocketCommand — Payload enum of the `socket` namespace

- **Owner:** RIG

One variant per `cmd:socket.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SocketCommand {
    Create { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: RigName, bone: Id<Bone>, local: Transform },
    Update { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, socket: Id<Socket>, name: Option<RigName>, bone: Option<Id<Bone>>, local: Option<Transform> },
    Remove { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, socket: Id<Socket> },
}
```

### cmd:socket.create — Add a socket

- **Satisfies:** REQ-RIG-005, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-005, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** limit.max_sockets_per_asset
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, name: RigName, bone: Id<Bone>, local: Transform }`.
- **Result:** `Id<Socket>`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:socket.name_invalid`, `err:socket.name_taken`, `err:socket.bone_not_found`, `err:socket.frame_invalid` (`field`), `err:rig.limit_exceeded`.
- **Undo:** One step.
- **Surfaces:** MCP `socket_create`; CLI `eidovra socket create`; UI: the socket list's "add socket".

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-005` |
| 5 | `\+ rig.name_ok(Name)` | `err:socket.name_invalid` | `REQ-RIG-005` |
| 6 | `asset.has_socket_named(State, Asset, Name)` | `err:socket.name_taken` | `REQ-RIG-005` |
| 7 | `\+ skeleton.has_bone(State, Asset, Node, Bone)` | `err:socket.bone_not_found` | `REQ-RIG-005` |
| 8 | `socket.frame_invalid(Local)` | `err:socket.frame_invalid` | `REQ-RIG-005` |
| 9 | `asset.socket_count(State, Asset) >= limit.max_sockets_per_asset` | `err:rig.limit_exceeded` | `REQ-RIG-080` |
| 10 | `true` | `ok(socket.created_state(State, Replica, Document, Asset, Node, Name, Bone, Local), socket.created_id(State, Replica), [])` | `REQ-RIG-005`, `REQ-RIG-080`, `REQ-RIG-083` |

### cmd:socket.update — Replace fields of a socket

- **Satisfies:** REQ-RIG-005, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-005, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, socket: Id<Socket>, name: Option<RigName>, bone: Option<Id<Bone>>, local: Option<Transform> }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:socket.not_found`, `err:socket.name_invalid`, `err:socket.name_taken`, `err:socket.bone_not_found`, `err:socket.frame_invalid`.
- **Undo:** One step.
- **Surfaces:** MCP `socket_update`; CLI `eidovra socket update`; UI: the socket inspector.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_socket(State, Asset, Socket)` | `err:socket.not_found` | `REQ-RIG-005` |
| 5 | `option.is_some(Bone) and \+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-005` |
| 6 | `option.is_some(Name) and \+ rig.name_ok(option.get(Name))` | `err:socket.name_invalid` | `REQ-RIG-005` |
| 7 | `option.is_some(Name) and asset.other_socket_named(State, Asset, Socket, option.get(Name))` | `err:socket.name_taken` | `REQ-RIG-005` |
| 8 | `option.is_some(Bone) and \+ skeleton.has_bone(State, Asset, Node, option.get(Bone))` | `err:socket.bone_not_found` | `REQ-RIG-005` |
| 9 | `option.is_some(Local) and socket.frame_invalid(option.get(Local))` | `err:socket.frame_invalid` | `REQ-RIG-005` |
| 10 | `true` | `ok(socket.updated_state(State, Document, Asset, Node, Socket, Name, Bone, Local), unit, [])` | `REQ-RIG-005`, `REQ-RIG-080`, `REQ-RIG-083` |

### cmd:socket.remove — Remove a socket

- **Satisfies:** REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, socket: Id<Socket> }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:socket.not_found`.
- **Undo:** One step.
- **Surfaces:** MCP `socket_remove`; CLI `eidovra socket remove`; UI: the socket list's remove action.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_socket(State, Asset, Socket)` | `err:socket.not_found` | `REQ-RIG-080` |
| 5 | `true` | `ok(socket.removed_state(State, Document, Asset, Node, Socket), unit, [])` | `REQ-RIG-080`, `REQ-RIG-083` |

### 4.6 pose

Pose commands act on the session's `PoseEdit` (data-structures §5.4), which holds one pose for one
skeleton. They are session commands (no undo, no revision). A pose becomes document content only through
animation keys, which the caller writes with ANI's commands from `qry:pose.session`. The session field
`SessionState::pose_edit` is requested from ARCH (`_interfaces.md`, CI-RIG-02).

**One-skeleton rule (per document).** The session holds at most one `PoseEdit` per open document (rulings-r1 R4.1),
and the `PoseEdit` names its skeleton by `(asset, node)`. A pose command that names another skeleton of the document
returns `err:pose.other_skeleton` (`asset` and `node` of the held `PoseEdit`) and changes nothing. A pose command that
finds no `PoseEdit` creates one at `Pose::rest()` for the skeleton it names. `qry:pose.session` returns `None` for a
skeleton other than the held one. The `document` field routes the command to its session (commands.md §1.7).

### type:PoseCommand — Payload enum of the `pose` namespace

- **Owner:** RIG

One variant per `cmd:pose.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PoseCommand {
    SetBone { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, bone: Id<Bone>, rotation: Quat, translation: Vec3 },
    SetIkTarget { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, chain: RigName, state: IkTargetState },
    Reset { document: Id<Document>, asset: Id<Asset>, node: Id<Node>, scope: PoseScope },
    Retarget { source_document: Id<Document>, source_asset: Id<Asset>, source_node: Id<Node>, source_pose: Pose, target_document: Id<Document>, target_asset: Id<Asset>, target_node: Id<Node> },
}
```

### cmd:pose.set_bone — Set one bone's pose in the session

- **Satisfies:** REQ-RIG-011, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-011, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, bone: Id<Bone>, rotation: Quat, translation: Vec3 }`. The one-skeleton rule applies. The rotation is normalised within `GEO_EPS_UNIT` as E1 requires.
- **Result:** `()`. The session pose entry of `bone` is the normalised rotation and the translation. The entry of a link of an enabled chain keeps its translation, which E2 ignores.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:pose.other_skeleton`, `err:pose.bone_not_found`, `err:pose.invalid_value` (`field`, `rule`): a non-finite value, a rotation outside the unit band, or a ball-limited bone whose rotation has `d.x ≤ 0` (`field = "rotation"`, `rule = "swing_beyond_90"`).
- **Undo:** None (session).
- **Surfaces:** MCP `pose_set_bone`; CLI: none (batch only); UI: the pose editor's bone handles.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-011` |
| 5 | `pose.other_skeleton_held(State, Document, Asset, Node)` | `err:pose.other_skeleton` | `REQ-RIG-080` |
| 6 | `\+ skeleton.has_bone(State, Asset, Node, Bone)` | `err:pose.bone_not_found` | `REQ-RIG-011` |
| 7 | `pose.entry_invalid(State, Asset, Node, Bone, Rotation, Translation)` | `err:pose.invalid_value` | `REQ-RIG-011` |
| 8 | `true` | `ok(pose.bone_set_state(State, Document, Asset, Node, Bone, Rotation, Translation), unit, [])` | `REQ-RIG-011`, `REQ-RIG-080`, `REQ-RIG-083` |

`pose.entry_invalid` is the value check of E1: a non-finite value, a rotation outside the unit band, or a ball-limited bone whose rotation has `d.x <= 0` (`details.field` = `rotation`, `rule` = `swing_beyond_90`). The bone check precedes the value check, in the order the Errors field lists them: the lookups come first. The outcome stores the rotation divided by its norm, as E1 states; session commands have no effects and record no revision, so `Effects` is none.

### cmd:pose.set_ik_target — Set one chain's target in the session

- **Satisfies:** REQ-RIG-020, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-020, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, chain: RigName, state: IkTargetState }`.
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:pose.other_skeleton`, `err:ik.chain_not_found`, `err:pose.invalid_value` (`field`, `rule`). A non-finite orientation component, or an orientation whose norm is outside `GEO_EPS_UNIT` of 1, is `field` = `orientation`, `rule` = `orientation_unit` (ik.md §2, rule O1). The orientation is checked, never normalised.
- **Undo:** None (session).
- **Surfaces:** MCP `pose_set_ik_target`; CLI: none; UI: the IK target handles.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-020` |
| 5 | `pose.other_skeleton_held(State, Document, Asset, Node)` | `err:pose.other_skeleton` | `REQ-RIG-080` |
| 6 | `\+ skeleton.has_chain(State, Asset, Node, Chain)` | `err:ik.chain_not_found` | `REQ-RIG-020` |
| 7 | `pose.target_state_invalid(StateArg)` | `err:pose.invalid_value` | `REQ-RIG-020` |
| 8 | `true` | `ok(pose.ik_target_set_state(State, Document, Asset, Node, Chain, StateArg), unit, [])` | `REQ-RIG-020`, `REQ-RIG-080`, `REQ-RIG-083` |

`pose.target_state_invalid` holds for a non-finite orientation component, or an orientation whose norm is outside `GEO_EPS_UNIT` of 1 (`details.field` = `orientation`, `rule` = `orientation_unit`, ik.md section 2, rule O1); the orientation is checked, never normalised. The payload field `state` is the variable `TargetState` in this table, because `State` is the application state.

### cmd:pose.reset — Reset session pose entries to rest

- **Satisfies:** REQ-RIG-004, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-004, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, asset: Id<Asset>, node: Id<Node>, scope: PoseScope }`.
- **Result:** `()`. `All` sets the session pose to `Pose::rest()`. `Bones` removes the listed bone entries. The one-skeleton rule applies.
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:pose.other_skeleton`, `err:pose.bone_not_found`.
- **Undo:** None (session).
- **Surfaces:** MCP `pose_reset`; CLI: none; UI: the pose editor's reset.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `\+ asset.exists(State, Document, Asset)` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `\+ node.exists(State, Document, Asset, Node)` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-004` |
| 5 | `pose.other_skeleton_held(State, Document, Asset, Node)` | `err:pose.other_skeleton` | `REQ-RIG-080` |
| 6 | `pose.scope_is_bones(Scope) and pose.scope_names_missing_bone(State, Asset, Node, Scope)` | `err:pose.bone_not_found` | `REQ-RIG-004` |
| 7 | `true` | `ok(pose.reset_state(State, Document, Asset, Node, Scope), unit, [])` | `REQ-RIG-004`, `REQ-RIG-080`, `REQ-RIG-083` |

### cmd:pose.retarget — Retarget a pose onto another skeleton

- **Satisfies:** REQ-RIG-050, REQ-RIG-051, REQ-RIG-080, REQ-RIG-083
- **Gating:** REQ-RIG-050, REQ-RIG-051, REQ-RIG-080, REQ-RIG-083, REQ-DATA-034
- **Effects:** none
- **Limits:** none
- **Payload:** `{ source_document: Id<Document>, source_asset: Id<Asset>, source_node: Id<Node>, source_pose: Pose, target_document: Id<Document>, target_asset: Id<Asset>, target_node: Id<Node> }`.
- **Result:** `()`. The session `PoseEdit` becomes `retarget_pose(RetargetMap::new(source, target), source_pose)` for the target skeleton (retarget-locomotion.md §1.2, §2). The held `PoseEdit`, if any, must name the target skeleton (one-skeleton rule).
- **Errors:** `err:document.not_found`, `err:asset.not_found`, `err:node.not_found`, `err:rig.no_skeleton`, `err:pose.other_skeleton`, `err:pose.bone_not_found`, `err:ik.chain_not_found`, `err:pose.invalid_value` (`field`, `rule`), `err:pose.retarget_incompatible` (`rule`: `zero_height`, `no_pairs`). The source pose is validated against the source skeleton by the checks of E1 of transform-fk.md §5, without its division step, before the transfer (retarget-locomotion.md §2.1).
- **Undo:** None (session).
- **Surfaces:** MCP `pose_retarget`; CLI: none; UI: the retarget menu of the pose editor.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ open_document.exists(State, SourceDocument)) or (\+ open_document.exists(State, TargetDocument))` | `err:document.not_found` | `REQ-DATA-034` |
| 2 | `(\+ asset.exists(State, SourceDocument, SourceAsset)) or (\+ asset.exists(State, TargetDocument, TargetAsset))` | `err:asset.not_found` | `REQ-DATA-034` |
| 3 | `(\+ node.exists(State, SourceDocument, SourceAsset, SourceNode)) or (\+ node.exists(State, TargetDocument, TargetAsset, TargetNode))` | `err:node.not_found` | `REQ-DATA-034` |
| 4 | `(\+ asset.has_skeleton(State, SourceAsset, SourceNode)) or (\+ asset.has_skeleton(State, TargetAsset, TargetNode))` | `err:rig.no_skeleton` | `REQ-RIG-050` |
| 5 | `pose.other_skeleton_held(State, TargetDocument, TargetAsset, TargetNode)` | `err:pose.other_skeleton` | `REQ-RIG-050`, `REQ-RIG-080` |
| 6 | `pose.names_missing_bone(State, SourceAsset, SourceNode, SourcePose)` | `err:pose.bone_not_found` | `REQ-RIG-050` |
| 7 | `pose.names_missing_chain(State, SourceAsset, SourceNode, SourcePose)` | `err:ik.chain_not_found` | `REQ-RIG-050` |
| 8 | `pose.value_invalid(State, SourceAsset, SourceNode, SourcePose)` | `err:pose.invalid_value` | `REQ-RIG-050` |
| 9 | `retarget.incompatible(State, SourceAsset, SourceNode, TargetAsset, TargetNode)` | `err:pose.retarget_incompatible` | `REQ-RIG-050`, `REQ-RIG-051` |
| 10 | `true` | `ok(pose.retargeted_state(State, TargetDocument, TargetAsset, TargetNode, SourceAsset, SourceNode, SourcePose), unit, [])` | `REQ-RIG-050`, `REQ-RIG-051`, `REQ-RIG-080`, `REQ-RIG-083` |

`retarget.incompatible` carries `details.rule` = `zero_height` or `no_pairs` (retarget-locomotion.md sections 1.2 and 2). The Errors field lists `err:pose.retarget_incompatible` first; its checks need both skeletons and the validated source pose, so the table puts it after them (derived: the pairing of retarget-locomotion.md section 2 is computed from the skeletons, and the source pose is validated "before the transfer"). `pose.other_skeleton_held` is tested against the target skeleton, the one the held `PoseEdit` must name (Result line).

## 5. Queries

### type:RigQuery — Payload enum of the `rig` namespace

- **Owner:** RIG

One variant per `qry:rig.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum RigQuery {
    Validate { asset: Id<Asset>, node: Id<Node> },
    Evaluate { asset: Id<Asset>, node: Id<Node>, pose: Pose },
    RetargetMap { source_asset: Id<Asset>, source_node: Id<Node>, target_asset: Id<Asset>, target_node: Id<Node> },
}
```

### qry:rig.validate — Validate a skeleton and its skin

- **Satisfies:** REQ-RIG-072, REQ-RIG-081
- **Gating:** REQ-RIG-072, REQ-RIG-081
- **Limits:** none
- **Parameters:** `{ asset: Id<Asset>, node: Id<Node> }`.
- **Result:** `Vec<RigIssue>` (§2), in rule order then id order. Errors and warnings of pixels-validation.md §2 and §4.
- **Errors:** `err:rig.no_skeleton`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-072` |
| 2 | `true` | `ok(rig.issues(State, Asset, Node))` | `REQ-RIG-072`, `REQ-RIG-081` |

### qry:rig.evaluate — Evaluate a skeleton with a pose

- **Satisfies:** REQ-RIG-010, REQ-RIG-011, REQ-RIG-081
- **Gating:** REQ-RIG-010, REQ-RIG-011, REQ-RIG-081
- **Limits:** none
- **Parameters:** `{ asset: Id<Asset>, node: Id<Node>, pose: Pose }`. `pose = Pose::rest()` evaluates the rest pose.
- **Result:** `Evaluation` (§2).
- **Errors:** `err:rig.no_skeleton`, `err:pose.bone_not_found`, `err:ik.chain_not_found`, `err:pose.invalid_value`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-010` |
| 2 | `pose.names_missing_bone(State, Asset, Node, Pose)` | `err:pose.bone_not_found` | `REQ-RIG-011` |
| 3 | `pose.names_missing_chain(State, Asset, Node, Pose)` | `err:ik.chain_not_found` | `REQ-RIG-011` |
| 4 | `pose.value_invalid(State, Asset, Node, Pose)` | `err:pose.invalid_value` | `REQ-RIG-011` |
| 5 | `true` | `ok(rig.evaluation(State, Asset, Node, Pose))` | `REQ-RIG-010`, `REQ-RIG-011`, `REQ-RIG-081` |

Rows 2 to 4 are the checks of step E1 of transform-fk.md section 5, applied in the order the Errors field lists them: the bone check, the chain check, then the value checks.

### qry:rig.retarget_map — Pair the bones of a source and a destination skeleton

- **Satisfies:** REQ-RIG-050, REQ-RIG-081
- **Gating:** REQ-RIG-050, REQ-RIG-081
- **Limits:** none
- **Parameters:** `{ source_asset: Id<Asset>, source_node: Id<Node>, target_asset: Id<Asset>, target_node: Id<Node> }`. The target is the destination of the map.
- **Result:** `RetargetMap` (retarget-locomotion.md §1.2), oriented source → destination.
- **Errors:** `err:rig.no_skeleton`, `err:pose.retarget_incompatible` (`rule`: `zero_height`, `no_pairs`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `(\+ asset.has_skeleton(State, SourceAsset, SourceNode)) or (\+ asset.has_skeleton(State, TargetAsset, TargetNode))` | `err:rig.no_skeleton` | `REQ-RIG-050` |
| 2 | `retarget.incompatible(State, SourceAsset, SourceNode, TargetAsset, TargetNode)` | `err:pose.retarget_incompatible` | `REQ-RIG-050` |
| 3 | `true` | `ok(retarget.map_of(State, SourceAsset, SourceNode, TargetAsset, TargetNode))` | `REQ-RIG-050`, `REQ-RIG-081` |

### type:SkinQuery — Payload enum of the `skin` namespace

- **Owner:** RIG

One variant per `qry:skin.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum SkinQuery {
    Deform { asset: Id<Asset>, node: Id<Node>, pose: Pose },
}
```

### qry:skin.deform — Deform the skin for a pose

- **Satisfies:** REQ-RIG-030, REQ-RIG-081, REQ-RIG-083
- **Gating:** REQ-RIG-030, REQ-RIG-081, REQ-RIG-083
- **Limits:** none
- **Parameters:** `{ asset: Id<Asset>, node: Id<Node>, pose: Pose }`.
- **Result:** `DeformedMesh` (§2).
- **Errors:** `err:skin.no_skeleton`, `err:skin.node_mismatch`, `err:skin.no_geometry`, `err:skin.no_skin`, `err:skin.vertex_count_mismatch`, `err:pose.bone_not_found`, `err:ik.chain_not_found`, `err:pose.invalid_value`. Checked in this order: the asset's skeleton, that the node is the skeleton's node, the node's Geometry, the node's `Skin`, the vertex count, then the pose by E1 of transform-fk.md §5.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:skin.no_skeleton` | `REQ-RIG-030` |
| 2 | `\+ skeleton.on_node(State, Asset, Node)` | `err:skin.node_mismatch` | `REQ-RIG-030` |
| 3 | `\+ node.has_geometry(State, Asset, Node)` | `err:skin.no_geometry` | `REQ-RIG-030` |
| 4 | `\+ node.has_skin(State, Asset, Node)` | `err:skin.no_skin` | `REQ-RIG-030` |
| 5 | `skin.vertex_count(State, Asset, Node) \== mesh.vertex_count(State, Asset, Node)` | `err:skin.vertex_count_mismatch` | `REQ-RIG-030` |
| 6 | `pose.names_missing_bone(State, Asset, Node, Pose)` | `err:pose.bone_not_found` | `REQ-RIG-030` |
| 7 | `pose.names_missing_chain(State, Asset, Node, Pose)` | `err:ik.chain_not_found` | `REQ-RIG-030` |
| 8 | `pose.value_invalid(State, Asset, Node, Pose)` | `err:pose.invalid_value` | `REQ-RIG-030` |
| 9 | `true` | `ok(skin.deformed_mesh(State, Asset, Node, Pose))` | `REQ-RIG-030`, `REQ-RIG-081`, `REQ-RIG-083` |

The order of rows 1 to 8 is the one the Errors field states: the skeleton, that the node is the skeleton's node, the Geometry, the `Skin`, the vertex count, then the pose by E1.

### type:PoseQuery — Payload enum of the `pose` namespace

- **Owner:** RIG

One variant per `qry:pose.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum PoseQuery {
    Session { asset: Id<Asset>, node: Id<Node> },
    LimitStatus { asset: Id<Asset>, node: Id<Node>, pose: Pose },
    Locomotion { asset: Id<Asset>, node: Id<Node>, gait: GaitSpec, step: u64 },
}
```

### qry:pose.session — Read the session pose

- **Satisfies:** REQ-RIG-081
- **Gating:** REQ-RIG-081
- **Limits:** none
- **Parameters:** `{ asset: Id<Asset>, node: Id<Node> }`.
- **Result:** `Option<Pose>`; `None` when the session holds no `PoseEdit` for that skeleton.
- **Errors:** `err:rig.no_skeleton`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-081` |
| 2 | `true` | `ok(pose.held_for(State, Asset, Node))` | `REQ-RIG-081` |

### qry:pose.limit_status — Joint limit flags of a pose

- **Satisfies:** REQ-RIG-081, REQ-RIG-083
- **Gating:** REQ-RIG-081, REQ-RIG-083
- **Limits:** none
- **Parameters:** `{ asset: Id<Asset>, node: Id<Node>, pose: Pose }`. The pose is validated by E1 of transform-fk.md §5.
- **Result:** `Vec<JointLimitStatus>` (§2), one entry per bone in export order; `violated` as defined there. Used by the viewport to draw violated limits (frontend viewport, CI-UI-18).
- **Errors:** `err:rig.no_skeleton`, `err:pose.bone_not_found`, `err:ik.chain_not_found`, `err:pose.invalid_value`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-081` |
| 2 | `pose.names_missing_bone(State, Asset, Node, Pose)` | `err:pose.bone_not_found` | `REQ-RIG-081` |
| 3 | `pose.names_missing_chain(State, Asset, Node, Pose)` | `err:ik.chain_not_found` | `REQ-RIG-081` |
| 4 | `pose.value_invalid(State, Asset, Node, Pose)` | `err:pose.invalid_value` | `REQ-RIG-081` |
| 5 | `true` | `ok(pose.limit_statuses(State, Asset, Node, Pose))` | `REQ-RIG-081`, `REQ-RIG-083` |

### qry:pose.locomotion — Sample a procedural gait at a step

- **Satisfies:** REQ-RIG-060, REQ-RIG-061, REQ-RIG-062, REQ-RIG-081
- **Gating:** REQ-RIG-060, REQ-RIG-061, REQ-RIG-062, REQ-RIG-081
- **Limits:** none
- **Parameters:** `{ asset: Id<Asset>, node: Id<Node>, gait: GaitSpec, step: u64 }`. `step < RIG_GAIT_MAX_STEP`.
- **Result:** `Pose` at simulation step `step` (retarget-locomotion.md §4.4).
- **Errors:** `err:pose.gait_invalid` (`rule`), `err:rig.no_skeleton`, `err:ik.chain_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `gait.invalid(Gait, Step)` | `err:pose.gait_invalid` | `REQ-RIG-060`, `REQ-RIG-062` |
| 2 | `\+ asset.has_skeleton(State, Asset, Node)` | `err:rig.no_skeleton` | `REQ-RIG-060` |
| 3 | `gait.names_missing_chain(State, Asset, Node, Gait)` | `err:ik.chain_not_found` | `REQ-RIG-061` |
| 4 | `gait.leg_not_foot(State, Asset, Node, Gait)` | `err:pose.gait_invalid` | `REQ-RIG-060`, `REQ-RIG-061` |
| 5 | `true` | `ok(pose.locomotion_pose(State, Asset, Node, Gait, Step))` | `REQ-RIG-060`, `REQ-RIG-061`, `REQ-RIG-062`, `REQ-RIG-081` |

`gait.invalid` holds when a gait parameter that is checked without the skeleton fails section 3.3 of retarget-locomotion.md (every rule of the table except `leg_chain`) or `Step >= RIG_GAIT_MAX_STEP`; `details.rule` names the failing rule. The rule `leg_chain` needs the skeleton, so it is split over rows 3 and 4 (AC-RIG-063.1): a `legs[i].chain` that is not in the skeleton is `err:ik.chain_not_found` (row 3), and a chain that is in the skeleton and whose last link is not a foot is `err:pose.gait_invalid` with `details.rule = leg_chain` (row 4). Both follow the skeleton check of row 2, so a gait that fails `leg_chain` and another rule of section 3.3 reports the other rule.

```noema gait.chain_checks
def gait.chain_absent_from :: skeleton -> array(leg) -> u64 -> bool.
gait.chain_absent_from(Skel, Legs, I) :=
    (   I >= array.len(Legs) -> false
    ;   (\+ rig.has_chain(Skel, chain(array.at(Legs, I)))) -> true
    ;   gait.chain_absent_from(Skel, Legs, I + 1) ).

def gait.names_missing_chain :: app_state -> id(asset) -> id(node) -> gait_spec -> bool.
gait.names_missing_chain(State, Asset, Node, Gait) :=
    gait.chain_absent_from(skeleton.of(State, Asset, Node), legs(Gait), 0).

def gait.foot_missing_from :: skeleton -> array(leg) -> u64 -> bool.
gait.foot_missing_from(Skel, Legs, I) :=
    (   I >= array.len(Legs) -> false
    ;   (\+ rig.chain_ends_in_foot(Skel, chain(array.at(Legs, I)))) -> true
    ;   gait.foot_missing_from(Skel, Legs, I + 1) ).

def gait.leg_not_foot :: app_state -> id(asset) -> id(node) -> gait_spec -> bool.
gait.leg_not_foot(State, Asset, Node, Gait) :=
    gait.foot_missing_from(skeleton.of(State, Asset, Node), legs(Gait), 0).
```

The block is rows 3 and 4: a leg is checked against the skeleton of the node. `rig.chain_ends_in_foot` is the predicate "the last link of the chain is a foot" of the table of retarget-locomotion.md section 3.3.

## 6. Errors

Each row is one `err:` code. `details` lists the keys that the code carries (ARCH `commands.md` §4, rule
E3). Codes are owned by RIG and returned through `RigError` (§2), which maps one-to-one onto them.

| Code | Meaning | details keys |
|---|---|---|
| `err:rig.no_skeleton` | The node or asset has no `Skeleton` component. | `asset`, `node` |
| `err:rig.skeleton_exists` | The asset already has a `Skeleton`. | `asset` |
| `err:rig.invalid_skeleton` | A skeleton-level rule failed: `parent_cycle`, `root_count`, `root_offset`, `bind_ik`, `empty` (zero bones, section 1.6); for generation `options` (the ranges of `MeshSkeletonOptions`, section 2), `no_geometry`, `disconnected_mesh`, `too_few_vertices`, `degenerate_joint`; for plans the plan rules of generation.md §1.2 (`root_count`, `parent_index`, `joint_count`, `names`, `role_ordinal`, `length`, `direction`, `contact_radius`, `links_range`, `limb_path`, `limb_end`); for `Skeleton::chain` `too_few_points`, `names_count`, `root_offset` (generation.md §1.3). | `rule`, `bones` |
| `err:rig.limit_exceeded` | A count limit of section 3 was exceeded. | `limit`, `actual`, `what` |
| `err:bone.not_found` | The bone id is not in the skeleton. | `bone` |
| `err:bone.name_invalid` | The name fails `RigName`. | `reason` |
| `err:bone.name_taken` | The name is used by another bone. | `name` |
| `err:bone.parent_not_found` | The parent id is not in the skeleton. | `parent` |
| `err:bone.invalid_geometry` | A head, direction, length or roll is not finite or out of range. | `field` |
| `err:bone.joint_invalid` | A joint limit fails REQ-RIG-003 or V14 (`rule = "rest_outside_limit"`). | `rule` |
| `err:bone.ordinal_taken` | `(role, side, ordinal)` is used by another bone. | `role`, `side`, `ordinal` |
| `err:bone.skin_rebind_required` | A rest change on a skinned skeleton without `keep_skin_fixed`, or a bind-pose change on a skinned skeleton. | `asset` |
| `err:bone.in_use` | A Skin, Sockets or Colliders reference holds the bone. | `referrers` (`BoneReferrer` list, section 2) |
| `err:ik.chain_not_found` | The chain name is not a chain of the skeleton, or a pose entry names a chain that is not (transform-fk.md §5, E1). | `chain` |
| `err:ik.chain_invalid` | A chain rule C1 to C8 or O1 failed. | `rule`, `chain` |
| `err:ik.name_invalid` | The chain or contact name fails `RigName`. | `reason` |
| `err:ik.name_taken` | The name is used by another chain or contact. | `name` |
| `err:ik.contact_not_found` | The contact name is not a contact of the skeleton. | `contact` |
| `err:ik.contact_invalid` | A contact rule V09 failed. | `field`, `rule` |
| `err:skin.no_skeleton` | The asset has no `Skeleton` component. | `asset` |
| `err:skin.no_geometry` | The node has no Geometry component, so it has no vertices to skin. | `node` |
| `err:skin.no_skin` | The node has no `Skin` component, so it has no weights to evaluate. | `asset`, `node` |
| `err:skin.node_mismatch` | The node is not the node that carries the asset's `Skeleton` component. A skin and its skeleton share one object space only on that node (skinning.md §0; stored form DEF-DATA-R11-811). | `node`, `skeleton_node` |
| `err:skin.vertex_out_of_range` | A vertex index is not below the mesh's vertex count. | `vertex`, `count` |
| `err:skin.vertex_count_mismatch` | The skin's vertex count differs from the mesh's. | `expected`, `actual` |
| `err:skin.influence_invalid` | A raw or stored influence list fails normalisation or INV-RIG-003. | `vertex`, `rule` |
| `err:skin.map_mismatch` | A `VertexMap` chain is empty, its first `old_count` differs from the current vertex count, two consecutive maps do not match, or a map that is not the last holds a fresh vertex. | `expected`, `actual` (`remap.expected`, `remap.actual`; section 4.4) |
| `err:skin.auto_failed` | Automatic weights or skeleton generation cannot run, or an automatic result is discarded: `limit`, `no_geometry`, `stale_input`, `job_failed`, `job_cancelled`. | `rule` |
| `err:socket.not_found` | The socket id is not in the asset. | `socket` |
| `err:socket.name_invalid` | The name fails `RigName`. | `reason` |
| `err:socket.name_taken` | The name is used by another socket of the asset. | `name` |
| `err:socket.bone_not_found` | The socket's bone is not in the asset's skeleton. | `bone` |
| `err:socket.frame_invalid` | A socket frame is not rigid with unit scale. | `field` |
| `err:pose.bone_not_found` | A pose entry names a bone that is not in the skeleton. | `bone` |
| `err:pose.other_skeleton` | The document's session `PoseEdit` names another skeleton (one-skeleton rule, section 4.6). | `asset`, `node` |
| `err:pose.invalid_value` | A pose value is not finite, a rotation is outside the unit band, a weight is out of range, a ball-limited rotation has swing of 90 degrees or more, or an IK target orientation is not finite or not unit (`field` = `orientation`, `rule` = `orientation_unit`). | `field`, `rule` |
| `err:pose.retarget_incompatible` | Retargeting has no pairs or zero height (source or destination). | `rule` |
| `err:pose.gait_invalid` | A gait parameter fails §3.3 of retarget-locomotion.md, or the step is at or above `RIG_GAIT_MAX_STEP`. | `rule` |

The `details.bones` value of `err:rig.invalid_skeleton` with `rule = "parent_cycle"` lists one cycle.

`err:document.not_found`, `err:asset.not_found` and `err:node.not_found` are DATA's codes (REQ-DATA-034, REQ-DATA-029), returned unchanged by every command of this file; they are the first three rows of each command table.

## 7. Requirements

The acceptance criteria of the commands and queries of this file (REQ-RIG-080 to REQ-RIG-083) are in
[command-criteria.md](command-criteria.md), which is part of this area.

## Testing requirements

TEST-RIG-021 to TEST-RIG-025 in [tests.md](tests.md).

## 8. Decision tables

The decision tables of this file are the mechanical form of ADR-1116 (`traceability/mechanical-forms.md` section 3): the rows are tested in order, the first row whose `When` holds decides, and the last row is `true`. The prose above each table stays and is the text the table restates; a disagreement between them is a deficiency. In a table, a payload field is its capitalised name (`Document`, `Clip`), `State` is the application state before the command, and `Replica` is the replica of the command envelope, which `alloc_authored` uses. A name with dots (`clip.in_document`, `binding.exists`) is a check that the `Errors` text of the section describes in words, and `<noun>.<verb>_state(State, ..)` is the state that the section's Algorithm, Result or Undo text builds from `State`; neither is defined further here, and a translator reads the section text for what each one does. Where an error code carries a `rule` in its `Errors` field (`err:rig.invalid_skeleton`, `err:bone.joint_invalid`), the rule is the one the guard of the row names, and the rows of one code are in the order of the `Errors` field.

The decisions that shape these tables are these, and no table leaves a choice open:

- Every command table starts with the DATA gates: `err:document.not_found`, then `err:asset.not_found` and `err:node.not_found` (REQ-DATA-034). The `err:rig.no_skeleton` row follows them where a command names a skeleton it does not test first (`cmd:bone.update`, `cmd:bone.remove`, `cmd:ik.chain_update`, `cmd:ik.chain_remove`, `cmd:ik.contact_remove`, `cmd:socket.create` and, for a given bone, `cmd:socket.update`).
- Where several checks fail, the rows follow the order of the `Errors` field, and the lookups of a named bone, chain or socket come before the value checks of the same command.
- Every authored command that changes a document has its history entry appended by the transition after success (ADR-1171, decision D1); the session commands (`pose.*`) and the queries emit no Store.
- `err:rig.invalid_skeleton` with `rule` = `options` refuses a `MeshSkeletonOptions` outside its ranges.
- The indexed sub-seed `seed.derive(S, "name", K)` and `array.tabulate` are the forms of `traceability/mechanical-forms.md` section 7.
