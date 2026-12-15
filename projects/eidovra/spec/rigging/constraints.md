# Bone constraints

Owner: RIG. Index: [index.md](index.md). Evaluation order is [transform-fk.md](transform-fk.md) §5; poses and bones are [data-structures.md](data-structures.md); IK is [ik.md](ik.md). Constraint influence is animatable (ANI target in
[../animation/unified-timeline.md](../animation/unified-timeline.md) §4).

Joint limits and IK chains already constrain a pose. This file adds the remaining relationships an animator expects from a rig: a bone that copies another's rotation or position, aims at a target, stays within a distance, follows a different parent for a while (hand to weapon), or turns by a mapped fraction of another bone's angle (twist helpers). They are
data on the skeleton, evaluated by a pure pass at a fixed place in the evaluation order, and they change the pose entries, never the rest geometry (ADR-1306).

## 1. Terms

- **Bone constraint** (`term:bone-constraint`): A stored rule that replaces a bone's posed world rotation or head position by a function of other bones, blended by an influence from 0 to 1.
- **Constraint influence** (`term:constraint-influence`): The blend, in permille, between the unconstrained and fully constrained result of a constraint; animatable.

## 2. Types

```rust
pub struct BoneConstraint {
    pub id: Id<BoneConstraint>,        // prefix bcn_
    pub name: RigName,                 // unique among the skeleton's constraints
    pub bone: Id<Bone>,                // the constrained bone
    pub enabled: bool,
    pub influence_permille: u32,       // 0 ..= 1000
    pub kind: ConstraintKind,
}

pub enum ConstraintKind {
    CopyRotation    { source: Id<Bone>, space: ConstraintSpace, twist_only: Option<BoneAxis>, offset: bool },
    CopyTranslation { source: Id<Bone>, space: ConstraintSpace, axes: [bool; 3], offset: bool },
    LookAt          { target: ConstraintTarget, forward: SignedAxis, up: SignedAxis, up_target: Option<ConstraintTarget> },
    LimitDistance   { target: ConstraintTarget, min: f64, max: f64 },       // metres; 0 <= min <= max <= RIG_REACH_MAX
    ChildOf         { parent: Id<Bone> },                                    // the bone follows `parent` as if it were its parent
    AngleMap        { source: Id<Bone>, source_axis: BoneAxis, dest_axis: BoneAxis, in_range: (f64, f64), out_range: (f64, f64) }, // radians
}

pub enum ConstraintSpace { World, Local }       // Local: the poses (r, t) of the two bones; World: world rotation / head
pub enum ConstraintTarget { Bone(Id<Bone>), Socket(Id<Socket>), Point(Vec3) }   // Point: skeleton space
pub enum BoneAxis { X, Y, Z }
pub struct SignedAxis { pub axis: BoneAxis, pub negative: bool }

pub struct Skeleton {
    // ... fields of data-structures.md §4.2 ...
    pub constraints: OrdMap<Id<BoneConstraint>, BoneConstraint>,   // at most RIG_MAX_CONSTRAINTS (256)
}
```

Constraints that read a bone (`source`, `parent`, `ConstraintTarget::Bone`) and the bone `bone` are bones of the same skeleton (DATA reference rule: Reject on bone removal, like skin bones, R08); a `Socket` target belongs to the same asset. A bone has no scale (ADR-0555), so no
constraint writes scale. The rotation axis `X` is the bone's own axis (`q · X` is the bone direction, transform-fk.md §2.2); `Y` and `Z` complete the frame.

## 3. Evaluation

The step E2c is inserted into transform-fk.md §5 between E2 (forward kinematics) and E3 (IK): **E2c — constraint pass.** (ADR-1306)

1. Build the dependency graph: an edge from `parent(b)` to `b` for every bone, and from every bone a constraint of `b` reads to `b`. The graph must be acyclic (INV-RIG-004, checked by validation rule V17 and by every constraint command: `err:bone.constraint_cycle`).
2. Visit bones in topological order of that graph, ties broken by the export order (data-structures.md §4.3). With no constraints the order is the export order.
3. For a visited bone with enabled constraints, apply them **in the order of their ids** (`Id<BoneConstraint>` ascending, which is creation order), each reading the world transforms current at its turn. A constraint computes a target world rotation `R*` or head `h*` (§4); the new value is the blend
   `R' = slerp(R, R*, w)` (shortest arc, normalised) or `h' = h + w · (h* − h)`, with `w = influence_permille / 1000` and `R`, `h` the bone's current world rotation and head. The bone's pose is updated by the inverse of §2:
   `r' = conj(R_rest(b)) ⊗ conj(q_world(parent)) ⊗ R'` (the same expression as the E4 input of transform-fk.md §5) for a rotation, and the pose translation `t'` that places the head at `h'` (the inverse of `p_local` of §2.1: `t' = conj(R_rest(b)) · (conj(q_world(parent)) · (h' − p_world(parent)) − head(b))`)
   for a position. After each constraint the world transforms of the bone and then of its subtree are recomputed by §2.2 before the next constraint or bone reads them.
4. A bone that is a link of an **enabled IK chain** cannot be the constrained bone of an enabled constraint (the solver would overwrite it): validation rule V18 refuses it (`err:bone.constraint_on_ik_link`); a constraint may read an IK link as its source (the IK result of the previous frame is not read: E3 runs after E2c, so a source in a chain shows its FK value).
5. E3 (IK), E4 (limits) and E5 follow unchanged. Limits therefore clamp constrained rotations (INV-RIG-002 holds).

The pass is a pure function of the skeleton and the pose and reads no clock or random value (REQ-RIG-011 extended).

## 4. The six kinds

Notation: `R_s`, `h_s` are the source's current world rotation and head; `R`, `h` those of the constrained bone; `R_rest` rotations are the parent-relative rest rotations of transform-fk.md §1.2.

| Kind | Target value | Rules |
|---|---|---|
| `CopyRotation` `World` | `R* = R_s`; with `offset`, `R* = R_s ⊗ conj(R_s,rest) ⊗ R_rest-world(b)`, the rotation of the source away from its rest world rotation applied to the bone's rest world rotation | `twist_only = Some(a)`: `R*` is `R` with its twist about the bone's axis `a` replaced by the twist of `R*` about `a` (swing-twist decomposition of data-structures.md §3.3); the swing of `R` is kept |
| `CopyRotation` `Local` | the pose rotation of `b` becomes the pose rotation of the source (`r* = r_s`); with `offset`, `r* = r ⊗ r_s` | the same `twist_only` rule on `r*` |
| `CopyTranslation` | `World`: `h* = h` with each axis `i` where `axes[i]` is true replaced by `h_s[i]` (skeleton-space axes); with `offset`, the replaced component is `h[i] + (h_s[i] − h_s,rest[i])` | `Local`: the pose translation `t` takes `t_s` on the selected axes |
| `LookAt` | `R*` rotates `R` by the shortest arc that takes `R · forward` to the unit vector from `h` to the target head `T`, then, when `up_target` is given, twists about the aim direction so `R · up` lies in the plane of the aim and the up target (when it does not, i.e. the vectors are parallel within `GEO_EPS_DIR`, the twist is not applied) | a target at distance below `RIG_EPS_FRAME` from `h` leaves `R` unchanged (no error) |
| `LimitDistance` | `d = |h − T|`; `h* = T + (h − T) · (clamp(d, min, max) / d)` for `d > RIG_EPS_FRAME`, else `h* = h` | positions only |
| `ChildOf` | `W* = W(parent) ∘ inverse(W_rest(parent)) ∘ W_rest(b) ∘ [r, t]`, with `W_rest` the rest world transforms (the pose with every entry identity) and `[r, t]` the bone's own pose transform; `R*` and `h*` are the rotation and head of `W*` | the bone moves with `parent` as if re-parented while its own pose still applies on top; at influence 1000 the real parent's motion no longer reaches the bone, and below 1000 the two follow in proportion |
| `AngleMap` | rotation of the bone about `dest_axis` is set to `out(a)` where `a` is the angle of the source's local pose rotation about `source_axis` (its twist about that axis, radians in `(−π, π]`), and `out(a) = out_lo + (clamp(a, in_lo, in_hi) − in_lo) · (out_hi − out_lo) / (in_hi − in_lo)` | `in_lo < in_hi` required; the result rotation is `R_rest ⊗ rot(dest_axis, out(a))` in the parent frame, so a twist helper can turn by half the forearm twist (`out_range = in_range / 2`) |

Every formula uses `+ − × ÷`, `sqrt` and the transcendental functions of contracts §10 rule 3, in the order written, so results are bit-identical across platforms.

## 5. Commands and queries (namespace `bone`)

### cmd:bone.constraint_add — Add a constraint

- **Satisfies:** REQ-RIG-100
- **Payload:** `BoneCommand::ConstraintAdd` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, constraint: ConstraintValue }`, with `ConstraintValue` the fields of `BoneConstraint` without `id`.
- **Result:** `Id<BoneConstraint>`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:bone.not_found`, `err:bone.constraint_invalid` (`field`, `reason`), `err:bone.constraint_cycle`, `err:bone.constraint_on_ik_link`, `err:bone.constraint_limit_exceeded`, `err:bone.name_invalid`.
- **Undo:** One step removes the constraint.
- **Surfaces:** MCP `bone_constraint_add`; CLI `eidovra bone constraint add`; UI `ui:panel.anim_constraints` ("Add constraint" menu).

Gates, in order: the skeleton exists; the name satisfies RigName and is unique among the constraints; the constrained bone and every referenced bone or socket exist in the asset; the numbers of §2 are valid and finite (`min <= max`, `in_lo < in_hi`, `0 <= influence <= 1000`); the dependency graph with the new edges is acyclic; the constrained bone is not a link of an enabled IK chain; the count is below `RIG_MAX_CONSTRAINTS`.

### cmd:bone.constraint_update — Replace a constraint's fields

- **Satisfies:** REQ-RIG-100
- **Payload:** `BoneCommand::ConstraintUpdate` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, constraint: Id<BoneConstraint>, value: ConstraintValue }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:bone.constraint_not_found`, `err:bone.not_found`, `err:bone.constraint_invalid`, `err:bone.constraint_cycle`, `err:bone.constraint_on_ik_link`, `err:bone.name_invalid`.
- **Undo:** One step restores the previous value.
- **Surfaces:** MCP `bone_constraint_update`; CLI `eidovra bone constraint update`; UI `ui:panel.anim_constraints` (every field), `ui:panel.viewport` (constraint gizmo handles).

An influence drag sends one command on release (REQ-UI-1300 rule).

### cmd:bone.constraint_remove — Remove a constraint

- **Satisfies:** REQ-RIG-100
- **Payload:** `BoneCommand::ConstraintRemove` — `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, constraint: Id<BoneConstraint> }`.
- **Result:** `()`.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:bone.constraint_not_found`, `err:bone.constraint_in_use` (a clip channel targets its influence; the referrers are listed, DATA reference rule Reject).
- **Undo:** One step restores the constraint.
- **Surfaces:** MCP `bone_constraint_remove`; CLI `eidovra bone constraint remove`; UI `ui:panel.anim_constraints` (Delete, context menu).

### qry:bone.constraint_status — Evaluate constraints for a pose

- **Satisfies:** REQ-RIG-100, REQ-RIG-101
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, asset: Id<Asset>, node: Id<Node>, pose: Option<Pose> }` (absent: the session pose).
- **Result:** `Vec<ConstraintStatus { constraint: Id<BoneConstraint>, applied_permille: u32, effective: bool, clamped: bool, message: Option<ConstraintNote> }>` in evaluation order. `applied_permille` is 0 for a disabled constraint; `effective` is false when the constraint changed nothing (for example `LookAt` at zero distance, `LimitDistance` already inside); `clamped` is true when the E4 limit then changed the constrained bone.
- **Errors:** err:project.not_found, err:validate.project_not_open, err:document.not_found, err:asset.not_found, err:node.not_found, `err:rig.no_skeleton`, `err:pose.bone_not_found`.

`qry:rig.evaluate` returns the evaluated skeleton with E2c applied; its `Evaluation` gains the same status list.

## 6. Limits

| Name | Value | Unit | Enforced by | Error |
|---|---|---|---|---|
| `RIG_MAX_CONSTRAINTS` | 256 | constraints per skeleton | `bone.constraint_add` | `err:bone.constraint_limit_exceeded` |
| `RIG_REACH_MAX` | 1,000,000 | metres | `LimitDistance` | `err:bone.constraint_invalid` |

## 7. Requirements

### REQ-RIG-100 — Constraints are stored data with a fixed evaluation step

- **Statement:** Bone constraints are stored on the skeleton, validated at ingestion (references, ranges, acyclic dependencies, not on enabled IK links), and evaluated in the step E2c in dependency order, with the blend of §3, before IK and before limits.
- **Priority:** must

#### AC-RIG-100.1 — Gates

- **Criterion:** `cmd:bone.constraint_add` is refused with `err:bone.constraint_cycle` when the source is a descendant of the constrained bone or the two constraints would read each other, with `err:bone.constraint_on_ik_link` when the bone is a link of an enabled chain, with `err:bone.constraint_invalid` for `min > max` or `in_lo >= in_hi` or an influence above 1000, and with `err:bone.constraint_limit_exceeded` for the 257th; in each case the skeleton is unchanged.
- **Verification:** unit
- **Class:** exact

#### AC-RIG-100.2 — Order

- **Criterion:** For 1,000 generated acyclic constraint sets, the E2c visiting order is a topological order of the dependency graph and equals the export order when the set is empty; for a bone with three constraints, they are applied in ascending id order (checked by a recording of application order).
- **Verification:** property
- **Class:** exact

### REQ-RIG-101 — Each kind computes its stated target

- **Statement:** The six kinds of §4 compute their target rotation or head by the stated formulas, blended by influence, and the result still satisfies every joint limit.
- **Priority:** must

#### AC-RIG-101.1 — Worked cases

- **Criterion:** (a) `CopyRotation` World with influence 1000 on a bone whose source has world rotation 90 degrees about Z yields a bone world rotation of 90 degrees about Z within 1.0e-12; with influence 500, 45 degrees. (b) `LookAt` with forward `+X` from head (0,0,0) at target (0,2,0) yields world rotation 90 degrees about Z. (c) `LimitDistance` with `max` 1.0 and the head 3.0 from the target yields a head at distance 1.0 along the same ray. (d) `AngleMap` with `in_range` (−π, π) and `out_range` (−π/2, π/2) and a source twist of 1.0 rad yields a destination rotation of 0.5 rad. (e) `CopyTranslation` on axes (true, false, true) with source head (1, 2, 3) and bone head (9, 9, 9) yields (1, 9, 3).
- **Verification:** numerical
- **Class:** approximate

#### AC-RIG-101.2 — Limits still hold

- **Criterion:** For 1,000 generated skeletons with joint limits, constraints of all six kinds and random poses, every evaluated pose satisfies every limit (INV-RIG-002) and the constrained bone's `clamped` flag is true exactly when E4 changed it.
- **Verification:** property
- **Class:** exact

#### AC-RIG-101.3 — Influence zero is the unconstrained pose

- **Criterion:** With every constraint at influence 0, or disabled, `qry:rig.evaluate` equals the evaluation of the same skeleton without constraints, with zero differences in every world transform.
- **Verification:** property
- **Class:** exact

### INV-RIG-004 — The constraint dependency graph is acyclic

- **Statement:** For every stored skeleton, the graph of §3 step 1 has no cycle, and no enabled constraint targets a link of an enabled IK chain.
- **Verification:** property

### TEST-RIG-100 — Constraint gates and order
- **Verifies:** AC-RIG-100.1, AC-RIG-100.2, INV-RIG-004
- **Method:** property

### TEST-RIG-101 — Constraint kinds
- **Verifies:** AC-RIG-101.1, AC-RIG-101.2, AC-RIG-101.3
- **Method:** numerical

## Errors added by this file

Every code is defined by one table row (identifiers.md §3.2); the other errors of the commands above are defined by the owners named in their `Errors` fields.

| Code | Meaning | Details | Refers to |
|---|---|---|---|
| `err:bone.constraint_not_found` | No constraint with that id in the skeleton. | `constraint` | REQ-RIG-100 |
| `err:bone.constraint_invalid` | A constraint field is out of range or not finite. | `field`, `reason` | REQ-RIG-100 |
| `err:bone.constraint_cycle` | The constraint would make a cycle in the bone dependency graph. | `bone`, `source` | REQ-RIG-100 |
| `err:bone.constraint_on_ik_link` | The constrained bone is a link of an enabled IK chain. | `bone`, `chain` | REQ-RIG-100 |
| `err:bone.constraint_limit_exceeded` | The skeleton holds `RIG_MAX_CONSTRAINTS` constraints. | `limit` | REQ-RIG-100 |
| `err:bone.constraint_in_use` | A clip channel targets the constraint influence. | `referrers` | REQ-RIG-100 |
