# 03 — Articulation: skeleton, skin, sockets, colliders and IK

Owner: GRM. Stages S4 to S8 of `02-pipeline.md` §2. This file fixes how the expanded segment list
of `01` §3 becomes bones, rest and bind poses, skin weights, sockets, collision proxies, IK chains,
IK targets, pole targets and foot contacts, and which joint limits each bone carries. The types
`Skeleton`, `Bone`, `BoneId`, `JointLimit`, `Pose`, `SkinWeights`, `Socket`, `IkChain`, `IkTarget`,
`PoleTarget`, `ContactPoint` are owned by RIG (`rigging/`); the types `Collider` and
`PhysicalMaterial` are owned by PHY. This file defines the values GRM supplies to them and the
rules that compute those values. Evaluation (forward kinematics, IK solving, skinning at runtime)
is RIG's and is not repeated here.

Conventions: lengths in metres (`f64`), angles in radians internally (degrees only in plan fields,
`01` §5.2). Every bone frame is bone-local (contracts.md §7.2): +X from head to tail at rest, +Y the
bone's up vector, +Z = X × Y.

---

## 1. Overview

Stage order used here: S4 Skeleton (§2, §3), S5 Skin (§4), S6 Sockets (§5), S7 Colliders (§6),
S8 IK (§7). Joint limits (§8) are attached to bones in S4. Section 9 states the structural contract
that makes the output animatable by an external engine. Section 10 states how the output keeps its
pixel appearance under movement.

Inputs of this file are the `ExpandedSegment` list (`01` §3.4), the `CreatureArtifacts` parts of
`02` §1, and the `CommonParams.joint_blend_m` value of `01` §1.

---

## 2. Skeleton: bones, rest pose and bind pose

### 2.1 One joint per copy, as a RIG SkeletonPlan

GRM emits a RIG `SkeletonPlan` (`rigging/generation.md` §1.1). It holds one `PlanJoint` per expanded
segment; joint index `i` equals the index of the segment in the expanded list, so joint order,
`ExpandedSegment` order and `StageRecord` order agree. RIG's `build_skeleton` creates the `Skeleton`.
The field mapping is fixed here:

| `PlanJoint` field (RIG) | Value |
|---|---|
| `name` (`RigName`) | the name of `02` §5.1: the semantic key with `.` replaced by `__`, then `_` and the expansion index; at most 64 bytes |
| `parent` | `ExpandedSegment.parent` (`None` for the root); RIG requires a smaller index, which `01` INV-GRM-002 gives |
| `head` | the origin of the rest transform `T_child` of `01` §3.1, in skeleton space after the ground shift of §3 |
| `direction` | `T_child · (1, 0, 0)` minus the origin, normalized (the bone's +X axis at rest) |
| `length` | `ExpandedSegment.length_m` (after jitter, `01` §5.4) |
| `roll` | the rotation about `direction` that brings the bone's +Y to `T_child · (0, 1, 0)`, in radians |
| `role` (`BoneRole`) | the mapping of the table below |
| `side` (`BoneSide`, RIG) | `Right` or `Left` from `ExpandedSegment.side` (`BodySide::Right` and `BodySide::Left`); `BodySide::None` maps to `Centre` |
| `ordinal` (`u16`) | the index of the joint among the joints with the same `(role, side)`, in expansion order; RIG requires `(role, side, ordinal)` unique, and this counter makes it so |
| `limit` | `Some(JointLimit)` from §8.1, always set, so RIG's role preset is never used |
| `limb` | `Some(PlanLimb)` on the first link of each IK chain, with the four fields of §7.5 (`chain_name`, `links`, `solver`, `pole`) |
| `contact_radius` (`f64`, ADR-0566) | for a `Foot` joint, `r_c(leaf)` of §7.3 for the leaf of its IK chain (`04` §5.4); `0` for every other joint. Finite, in the range `[0, RIG_BONE_LENGTH_MAX]` of ADR-0566; GRM never supplies a value outside that range |

The name of a chain is the `RigName` of its leaf joint (§7.5), so every chain name is unique within the skeleton.
The mapping from semantic keys to `RigName` (`02` §5.1) is the only name mapping; GRM never writes a second one.

`forward` of the plan is `(1, 0, 0)` and `up` is `(0, 1, 0)` (`01` §1.1 creature space). The skeleton
has one root joint (the trunk).

**Role mapping (BoneRole).** The role of a copy is derived from its `SegmentRole` and its place. The rows are tested
in order and the first row that matches gives the role. Only a `Limb` leaf with `IkRole::Foot` is a `Foot` joint, whatever
its extremity: a forward-kinematics leaf with a `Paw`, `Hoof` or `Tarsus` extremity has no IK role and is `Other`, so it
carries no contact point (§7.3).

| `SegmentRole` | `BoneRole` |
|---|---|
| `Trunk` (root only) | `Root` |
| `Spine`, `Abdomen`, `Thorax` | `Spine` |
| `Neck`, `Head`, `Tail`, `Ear` | `Neck`, `Head`, `Tail`, `Ear` |
| `Limb`, leaf with `IkRole::Foot` (any extremity) | `Foot` |
| `Limb`, leaf with `IkRole::Hand` | `Hand` |
| `Limb`, leaf with `IkRole::Tip` (the tentacle end of `07` §4), or leaf with no IK role | `Other` |
| `Limb`, first link of a chain or of a forward-kinematics limb, on a quadruped, biped, insect or reptile leg | `LegUpper` |
| `Limb`, first link, humanoid or biped arm | `ArmUpper` |
| `Limb`, middle link, leg | `LegLower` |
| `Limb`, middle link, arm | `ArmLower` |
| `Limb`, any other link, including every link of a fictional limb or of a tentacle that is not on a leg or arm row above | `Other` |
| `Wing`, `Antenna` | `Wing`, `Other` |
| `Fin` | `Fin` |
| `Mandible` | `Jaw` |
| `Horn`, `Crest`, `Accessory` | `Other` |

The bone's head is the origin of its rest transform. Its tail is `rest · (length, 0, 0)`.

### 2.2 Rest transform

`T_child` is computed by `01` §3.1 with `T_root = Translate(0, 0, 0) · Rot_Z(root_pitch)` for the
root copy (`01` §1.1). Every composition is `f64` multiplication and addition with `libm` sine and
cosine (contracts.md §10.3). A rest transform is stored once; no later stage recomputes it.

### 2.3 Bind pose

The bind pose of every bone equals its rest pose, bit for bit: `bind[i] = rest[i]`. RIG computes the
inverse bind matrices from the bind pose; GRM does not store them. Because bind equals rest, the
rest pose of the skeleton is the pose in which the skin was computed, and the identity pose is not a
valid bind pose unless the rest pose is the identity (it is never the identity for a creature with a
non-zero trunk length).

### 2.4 Rest pose record

The rest pose is a `Pose` (RIG) with one transform per bone, equal to `rest`. It is the pose stored
in `CreatureArtifacts.skeleton` and the reference pose of every clip that does not override a bone.

---

## 3. Ground placement

Ground placement is applied in S4 after all rest transforms are computed (`02` §2.4). The rule is:

```text
contact_radius(c)  = leaf c's extremity radius (§7.3); 0 when none
contacts_y         = { tail(c).y - contact_radius(c) : c is an IkRole::Foot leaf }
ground_y           = min(contacts_y)              if contacts_y is not empty     (rule Feet)
                   = min over bone tails of tail.y  otherwise                     (rule Tails)
every rest translation t of every bone:  t.y := t.y - ground_y
```

**Contact definition (ADR-0298, fixed for the whole area).** A contact point is the leaf's **tail** at rest.
Its contact radius `r_c(leaf)` is the depth of the lowest point of the leaf's extremity geometry below the tail
(`04` §5.4). Every primitive of the extremity lies at or above `tail.y - r_c`, so the lowest point of the geometry,
the lowest point of the contact sphere (§6) and `tail.y - r_c` are the same point. `ground_y` uses that quantity.

After the shift, for every creature with a foot, `min over Foot leaves of (tail.y - r_c)` is `0` within `1e-12` m,
and no extremity vertex of a Foot leaf lies below `y = -1e-12` m. These are the checks of AC-GRM-032.1. The trunk base of the root is then at `x = 0`, `z = 0`,
and `y = -ground_y`. `CreatureArtifacts.ground` (`02` §1) stores `ground_y` and which rule applied
(`Feet` or `Tails`).

A creature whose feet are above the ground at rest (for example a flying bird with no foot contact)
is still shifted by the second branch, so its lowest bone tail touches `y = 0`.

---

## 4. Skin weights (S5)

### 4.1 Skinned parts

Every `PartMesh` of kind `Body` is skinned. Every `PartMesh` of kind `Extremity` is rigid: all its
vertices carry weight 1 on its owner bone. The owner bone of a part is the bone of its copy.

### 4.2 Influence rule

Let `C` be the owner copy of a Body part, `P` its parent copy (none for the root) and `D_1..D_k` its
child copies. The candidate set is `S = {C, P, D_1..D_k}` (the parent and the children, not
grandchildren). For a vertex `v` of the part, with bone-local position `p` in `C`'s frame:

```text
q_B        = inverse(rest_B) · rest_C · p            position of v in B's frame, for B in S
d_B        = distance from q_B to the segment [0, L_B] on the X axis of B
             with L_B = length_m of B                  (the segment distance; q_B.x clamped to [0, L_B])
raw_C      = 1.0                                     the owner always has raw 1
raw_B      = max(0, 1 - d_B / b)     for B in S \ {C},  b = joint_blend_m
keep       = the bones with raw > 0, sorted by (raw descending, bone index ascending)
keep       = the first 4 of that order
w_B        = raw_B / sum over keep of raw, for B in keep
```

The four-influence limit is the RIG `SkinSlot` limit of `geometry/mesh3.md` (`SkinSlot.bones`
length 4). Vertices with fewer than four influences store zeros in the unused slots, with bone index
0 and weight 0. Weights are `f64` and their sum equals 1 within `1e-9`.

Consequences of the rule: a vertex whose distance to the joint is zero to both neighbours receives
weight 0.5 on each, so the joint is continuous; a vertex farther than `b` from every neighbour is
rigid to its owner; the blend never reaches a bone that is not adjacent in the tree.

### 4.3 Cost and determinism

Each vertex needs `1 + 1 + k` segment distances. The sort is over at most `1 + 1 + k` entries with a
total order (raw, then bone index), so the result does not depend on the vertex order. A step of the
S5 job is one copy (`02` §4.1), and every copy's weights depend on the rest transforms of its
neighbours only, never on other weights.

### 4.4 Dirty rule

The S5 hash of a copy includes its own S2 hash, its parent's and its children's S2 hashes, the
relative-transform inputs of those copies (`length_m`, `attach`, `splay`, `bend`), and `joint_blend_m`
(`02` §3.1). It does not include the S4 hash: the ground shift is a common translation and cancels in
every relative transform used by §4.2 (`02` §3.4). This is the same set `02` §3.3 names as the dirty
neighbourhood.

---

## 5. Sockets (S6)

A socket is a named attachment frame on a bone (`Socket`, RIG). Sockets have a semantic key that is
the copy's key followed by a suffix from the table below. The socket frame is given in bone-local
coordinates of the bone named.

| Suffix | Created for | Bone-local position | Frame |
|---|---|---|---|
| `head` | every copy | `(0, 0, 0)` | identity axes |
| `tip` | every copy | `(L, 0, 0)` | identity axes |
| `mid` | every copy | `(L/2, 0, 0)` | identity axes |
| `eye.left` | every `Head` copy (all Head specs are `Mirror::None`, `05` §1 rule 8) | `(0.70·L, 0.20·ry(0.70), -0.85·rz(0.70))` | identity axes |
| `eye.right` | the same copies | `(0.70·L, 0.20·ry(0.70), +0.85·rz(0.70))` | identity axes |
| `ground` | every `IkRole::Foot` leaf | `(L, 0, 0)` (the contact point, §3) | identity axes |

`ry(u)` and `rz(u)` are the profile radii at parameter `u` by the smoothstep interpolation of `02`
§2.3. The eyes are two sockets on one `Head` copy, not two mirrored copies, so the side is not in the
key: `eye.left` and `eye.right` are the names of the sockets, and the sign of `z` is fixed by the table.
Every Head copy of every family therefore carries two eye sockets (TEST-GRM-042).

Every socket key is `copy_key + "." + suffix`. The copy key plus suffix is unique per copy identity
(`01` §2.5); the socket's derived id uses node path `grm.sockets` and the copy's ancestor path (`02`
§5). Socket count: `3 · N + 2 · H + F` for `N` copies, `H` head copies and `F` foot leaves, bounded by
`RIG_MAX_SOCKETS` = 256 (`08` §3; `rigging/data-structures.md` §1).

Sockets are the attachment points for accessories and for the inspection of `09` §4, and for the export
manifest of EXP. They carry no weights and no collision.

---

## 6. Colliders (S7)

Collision proxies are `Collider` values of PHY. GRM emits only primitive colliders, which PHY defines
as capsules and spheres. GRM emits no mesh colliders and no boxes.

| Copy class | Collider | Geometry |
|---|---|---|
| Every Body copy with `length_m > 0` | capsule | end `a = (0,0,0)`, end `b = (L,0,0)`, radius `r = max over stations of max(ry_i, rz_i)` |
| Every `IkRole::Foot` leaf whose `contact_radius > 0` (REQ-GRM-035) | sphere | centre `(L, 0, 0)`, the contact point of §3 (the leaf tail), in the leaf frame; radius `r_c(leaf)` (`04` §5.4) |

The sphere's lowest point is `tail.y - r_c`, the ground rule's quantity (§3). A Foot leaf with `r_c = 0` has a
contact point and no sphere. Every extremity variant that a Foot leaf may carry (`Paw`, `Hoof`, `Tarsus`, `Tip`) has
`r_c > 0` (`04` §5.4), so in practice every Foot leaf has a sphere.

The capsule radius never falls below `0.0005` m (the lower bound of any radius, `01` §1). A Body copy
with a zero-length bone (not allowed by `08` §2, so only reachable through an error path) produces no
collider. The capsule of a parent covers the body of its children only where they overlap; GRM does
not merge colliders.

The collider key is the copy key with the suffix `.collide`; the foot sphere key is the leaf key with
`.contact`. Collider count is bounded by 256 (`08` §3).

Collision proxies carry no material. PHY applies its default `PhysicalMaterial` unless a later
authored override is attached by EDIT.

---

## 7. IK chains, targets, pole targets and contacts (S8)

### 7.1 Chain discovery

Chain-class roles are `{Limb, Wing, Antenna}` (`01` §3.3). A **chain root** is a chain-class copy
whose parent is not chain-class. A **chain** is a path of copies `root = c_0, c_1, …, c_{n-1}` in
which each `c_{i+1}` is the only chain-class child of `c_i`, and `c_{n-1}` is a leaf. A chain is an
**IK chain** when its leaf has `IkRole != None`. Each IK chain must satisfy:

- `2 <= n <= 8` (`08` §3). A chain of length 1 or greater than 8 with an IK role on its leaf fails
  with `err:grm.ik_chain_length`.
- Every non-leaf link has `IkRole::None`. A non-leaf with an IK role fails with
  `err:grm.ik_role_invalid`.
- A `Wing` or `Antenna` chain has no IK role. An IK role on a Wing or Antenna copy fails with
  `err:grm.ik_role_invalid`.
- The pairing table of IK roles and extremities is the only rule for role/extremity pairs:

| `IkRole` on the leaf | Allowed extremity | Target | Contact point | Pole sign |
|---|---|---|---|---|
| `None` | any, or none | none | none | none |
| `Foot` | `Paw`, `Hoof`, `Tarsus`, `Tip` | yes (§7.2) | yes (§7.3) | +1 |
| `Hand` | `Hand`, `Tip`, or none | yes | no | -1 |
| `Tip` | `Tip`, or none | yes | no | +1 |

Any other pairing fails with `err:grm.ik_role_invalid`. A `Hand` leaf with `fingers = 0` carries
`Tip`, which is the valid `Hand`/`Tip` pairing (`05` §2.1). A `Tip` leaf (the tentacle end of `07` §4)
is valid with `Tip`. Its target has the Tip radius and it emits no contact point, because only `Foot`
leaves do. Both rules have fixtures in `10` §2.

A Limb chain with no IK role at its leaf is a forward-kinematics chain: it has bones and skin but no
`IkChain`. That is the rule for the `Limb` links of a tentacle without a target (`07`).

### 7.2 IK target

For each IK chain `K` with leaf `c_{n-1}`:

RIG creates the target of each chain from the plan: the default target is the rest tip of the chain's last
link (`rigging/generation.md` §1.2 step 3). GRM therefore supplies no target value. The target is the leaf tail
after the ground shift of §3, which is the position of the rest pose. At rest the target coincides with the leaf
tail, so the rest pose satisfies every IK chain with zero error. The `IkRole` of the leaf selects the target kind
(`Foot`, `Hand` or `Tip`) through the pairing table of §7.1, and RIG's `Foot` joint role is given by §2.1.

### 7.3 Contact points

RIG creates one contact point for every joint with role `Foot` at its tail (`rigging/generation.md` §1.2 step 4),
for every `IkRole::Foot` leaf, including a `Tarsus` leaf (§7.1 table). `Tip` and `Hand` leaves have no contact point.
GRM's contact radius `r_c(leaf)` (`04` §5.4, ADR-0298) is the value that the ground rule (§3) and the foot sphere (§6)
use. GRM hands it to RIG in `PlanJoint.contact_radius` (§2.1): every `Foot` joint carries `r_c` of its leaf, and every
other joint carries 0. RIG copies that value to `ContactPoint.radius` (`rigging/generation.md` §1.2 step 4, ADR-0566),
so the ground of the built skeleton and the geometric checks of §3 use the same `r_c`. RIG's `threshold` of 0.002 m stays
the tolerance of the contact test and is not the radius.

A `Limb` leaf without an IK role gets no contact point, whatever its extremity: its `BoneRole` is `Other` (§2.1), RIG
gives no contact to a joint of another role, and it is not an `IkRole::Foot` leaf for §3. The contact count of a body is
therefore its number of `IkRole::Foot` leaves. A body whose only foot is a forward-kinematics `Paw` leaf has no contact
point and contributes no ground value (TEST-GRM-627).

`r_c(leaf)` is: `max(pad_radius_m, 0.4 · pad_radius_m + toe_radius_m)` for `Extremity::Paw`; `height_m` for
`Extremity::Hoof`; `radius_m` for `Extremity::Tip`; `max(shank radius, 0.3 · claw_len_m)` for `Extremity::Tarsus`
when it has claws, else the shank radius. Every other variant has `r_c = 0` and is never a Foot extremity (`04` §5.4).

### 7.4 Pole target

A pole target is emitted for every IK chain whose length `n >= 3`. It is placed at the joint between
`c_{j-1}` and `c_j`, where `j = floor(n / 2)`.

```text
joint   = head of c_j at rest (equal to the tail of c_{j-1})
root    = head of c_0 at rest
a       = target.position - root
â       = a / |a|                                       if |a| > 1e-12, else the +X axis
f       = (1, 0, 0)                                      creature forward
p       = f - (f · â) â
if |p| < 1e-9 then p = (0, 0, 1)                         chain axis parallel to forward
sign    = +1 for IkRole::Foot and Tip; -1 for IkRole::Hand (elbows point backward)
d       = sign · p / |p|
L_min   = min over the chain's links of length_m
PoleTarget.position = joint + d · 0.5 · L_min
```

The pole target is at rest, so it does not change the rest pose. Its direction is fixed by the chain's
forward projection, so a family's knees bend toward creature forward and its elbows backward. A chain
with `n = 2` has no pole target; its solver bends in the plane of the target and is RIG's choice of
two-bone solver (`rigging/`).

### 7.5 Chain record

GRM supplies one value for each IK chain: the `PlanLimb` of the chain's first link, in the `limb` field of its
`PlanJoint` (§2.1). The fields are those of RIG (`rigging/generation.md` §1.1), and nothing else of RIG's chain
record is set by GRM:

```rust
// Owned by RIG (rigging/generation.md §1.1). GRM fills one PlanLimb per IK chain.
pub struct PlanLimb {
    pub chain_name: RigName,           // RigName of the chain's leaf joint (§2.1); unique in the skeleton
    pub links: u8,                     // 2..=GRM_IK_LINKS_MAX (08 §3); the number of IK links n of §7.1. RIG_MAX_CHAIN_BONES is RIG's outer limit only
    pub solver: IkSolver,              // TwoBone when links = 2 (ik.md §4); Fabrik when links is 3 to 8
    pub pole: Option<PoleTarget>,      // §7.4; a skeleton-space point; Some when links >= 3, None otherwise
}
```

The pole direction is therefore carried by the point `PlanLimb.pole` that GRM supplies, not by a signed offset. RIG
uses the point verbatim (CI-RIG-03), so the sign rule of §7.4 (a `Hand` chain's pole points backward) is
expressible, and no pole offset is stored. The target and the contact point of each chain are RIG's, derived from
the plan (§7.2, §7.3). The target and contact are not GRM values.

The S8 hash of a chain (`02` §3.1) covers its copy records and the S4 hash, so a change to any link
recomputes the chain and nothing else.

---

## 8. Joint limits

### 8.1 Limit table

The design table below is stated in degrees, as authored ranges, relative to the rest pose. Each row
is mapped to exactly one RIG `JointLimit` variant (`rigging/data-structures.md` §3.2) in radians. The
RIG `JointLimit` is what `PlanJoint.limit` carries (§2.1). Flex rotates about bone-local Z (the plan's
`bend` plane), swing about bone-local Y, twist about bone-local X.

| Role (and position) | Design flex / swing / twist (deg) | RIG `JointLimit` (`limit` of §2.1) |
|---|---|---|
| `Trunk` (root) | ±20 / ±20 / ±20 | `Free`. A root bone may use only `Fixed` or `Free` (RIG §3.2). The ±20 values are not a RIG limit; they are the posing bounds that the animation layer of `ANI` applies, and this area records them only as the design table |
| `Spine`, `Abdomen`, `Thorax`, `Neck` | ±30 / ±30 / ±45 | `Ball { swing_y: 30°, swing_z: 30°, twist_min: -45°, twist_max: 45° }` |
| `Tail` | ±60 / ±60 / ±90 | `Ball { swing_y: 60°, swing_z: 60°, twist_min: -90°, twist_max: 90° }` |
| `Head` | flex ±45 / swing ±60 / twist ±45 | `Ball { swing_y: 60°, swing_z: 45°, twist_min: -45°, twist_max: 45° }` |
| `Limb`, chain root (proximal) | flex ±90 / swing ±45 / twist ±30 | `Ball { swing_y: 45°, swing_z: 85°, twist_min: -30°, twist_max: 30° }` (flex 90° mapped to 85°, see below) |
| `Limb`, chain link (not root) | flex ±150 / swing ±20 / twist ±10 | `Hinge { axis: Z, min: -150°, max: 150° }` for flex; swing and twist are not allowed for a link and are fixed at zero by `Hinge` |
| `Wing` (single row, root and link alike) | flex ±90 / swing ±30 / twist ±20 | `Ball { swing_y: 30°, swing_z: 85°, twist_min: -20°, twist_max: 20° }` (flex 90° mapped to 85°) |
| `Antenna` (single row, root and link alike) | flex ±60 / swing ±60 / twist ±180 | `Ball { swing_y: 60°, swing_z: 60°, twist_min: -180°, twist_max: 180° }` |
| `Mandible` | flex 0 / 45 | `Hinge { axis: Z, min: 0°, max: 45° }` |
| `Fin` | flex ±60 | `Hinge { axis: Z, min: -60°, max: 60° }` |
| `Ear`, `Horn`, `Crest`, `Accessory` | ±20 / ±20 / ±20 | `Ball { swing_y: 20°, swing_z: 20°, twist_min: -20°, twist_max: 20° }` |

Degrees in the RIG column are converted once by `deg * pi / 180` (`01` §5.2). In a RIG `Ball`,
`swing_z` is the half-angle of the cone about bone-local Z, which is the flex plane of this table, and
`swing_y` the half-angle about Y. RIG bounds both by `RIG_SWING_MAX` = 1.5 rad (about 85.9°). A design
flex or swing of 90° therefore maps to 85° (1.4835 rad). This is the only value changed from the design
table, and it applies to the chain-root Limb row and the Wing row. Rule R-LIMIT: every `Ball` value
satisfies `0 < swing_y, swing_z <= 1.5` and `twist_min <= 0 <= twist_max`; every `Hinge` satisfies
`min <= 0 <= max`, both within `[-pi, pi]`. The rows above satisfy R-LIMIT (checked by AC-GRM-039.1).

A limb chain root is the first link of a chain (§7.1), and a link is every other link. Non-chain Limb
copies (forward-kinematics limbs) use the chain-root row when they have no chain parent. These rows are chosen by
chain position and apply to every `Limb` copy whatever its `BoneRole` of §2.1, so the links of a tentacle (`Other`)
take the chain-root row at the root and the chain-link row elsewhere. `Wing` and
`Antenna` have one row each: chain position does not change their limit (REQ-GRM-039).

### 8.2 Rest inside limits

The rest pose has zero relative rotation on every axis by definition of §2, and every range of §8.1
contains zero. A validation error is therefore impossible for limits produced by this table; the
check is still performed by S8 and asserted by a test (`10`).

### 8.3 Constraint evaluation

RIG evaluates limits when it poses a skeleton: a flex, swing or twist outside the range is clamped to
the nearest bound. GRM does not evaluate limits; it only supplies them. The clamping rule belongs to
RIG and is recorded there.

---

## 9. Structural animatability contract

An external engine can animate a creature from the output of this file alone if and only if all of
the following hold. These are the invariants that EXP checks in its export validation. They are also
checked by S11 (`02` §2.5) on every run.

1. The bones form one tree: one root, every other bone has a parent with a smaller index (INV-GRM-002).
2. Bone names are the `RigName`s of `02` §5.1, which are unique because each carries the expansion index
   of its copy; the semantic key is the name's first part and is unique per copy identity (INV-GRM-003).
3. Every bone has a rest transform, a bind pose equal to it, and a joint limit from §8.1 as a RIG `JointLimit`.
4. Every Body vertex has between 1 and 4 influences; weights are non-negative and sum to 1 within
   `1e-9`; every influence index names a bone (INV-GRM-006).
5. Every IK chain's `links` are contiguous ancestors-to-descendants in the bone tree, have length
   `2..=8`, and the chain's target and pole are at rest positions (`10` TEST-GRM-047).
6. Every socket and collider names an existing bone.
7. Every bone length is at least `0.002` m (the lower bound of `SegmentSpec.length_m`); no bone has
   zero length.
8. No two bones have the same rest transform. Copies of one spec differ in their attach point or
   rotation: under one parent, `Spread::Along` gives distinct `t`, `Spread::Radial` gives distinct
   splay (`01` §3.2, REQ-GRM-012), and two copies of a `Bilateral` spec differ in `z` because the right
   offset has `z > 0` (`01` rule R-MIR). A plan that breaks this (for example `Spread::None` with
   `count > 1` is already invalid) fails S0.

Exporters receive the skeleton, skin, IK and limit values in these forms; the format layouts are
EXP's (`export/`). GRM adds no engine-specific naming.

---

## 10. Pixel appearance under movement

Pose changes move vertices, so the grammar gives three guarantees that keep the intentional pixel art
stable:

1. **Cells are attached to the rest surface.** Surface cells (`04` §2.1) are defined in the rest pose
   and move with the skin. A cell's role does not change with pose, so a stripe stays on its limb
   rather than sliding across it. The renderer's pixel grid is REN's (`rendering/`) and is applied to
   the posed result.
2. **Blend width is at least one pixel, when the plan allows it.** The design target is that the joint
   blend `joint_blend_m` is at least `1 / ppm` metres (one pixel at zoom 1), because a narrower blend
   produces single-pixel flicker at every joint during a walk cycle. The `joint_blend_m` range of `01`
   §1 is `[0.002, 0.05]` and does not depend on `ppm`, so at small `ppm` the target cannot always be
   met. A plan below the target is not rejected: it is reported with `GrmWarningCode::BlendBelowPixel`
   (warning, `08` §4). At the default `joint_blend_m = 0.02`, every family default is below the target
   for `ppm < 50`, so that warning is expected in every reference of `10` §2 and is listed there.
3. **Ring and cell counts depend only on rest sizes.** The number of rings and sides of a part (`02`
   §2.3) depends on `length_m`, the radii and `ppm`, and not on pose, so the mesh topology is the same
   in every pose. A renderer may cache per-part topology across a clip.

Pose-dependent rasterization artifacts (sub-pixel shimmer at silhouettes) are REN's responsibility
(`rendering/` and ART `pixel-rules.md`). GRM's contribution is the topology and the attachment
rules above.

---

## 11. Requirements

### REQ-GRM-030 — One bone per copy, named by semantic key
- **Statement:** The articulation shall contain exactly one `PlanJoint` per expanded segment, in expansion order, named by the `RigName` of `02` §5.1, with the parent relation of `01` §3.4, and the `(role, side, ordinal)` triples of its joints shall be unique (RIG `build_skeleton` requirement).
- **Priority:** must

#### AC-GRM-030.1 — Bone count and names
- **Criterion:** For every family and fictional reference plan in `10` §2, the joint count equals the expanded segment count; joint `i` has `name` equal to the `RigName` of `segments[i]` and `parent` equal to `segments[i].parent`; and no two joints share a `RigName` or a `(role, side, ordinal)` triple. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Sk is grm.skeleton(A), Js is joints(articulation(A)), Ss is segments(A),
        array.len(Js) == array.len(Ss)
        and array.all(array.range(0, array.len(Js)), I => name(array.get(Js, I)) == grm.rig_name(key(array.get(Ss, I)), I) and parent(array.get(Js, I)) == parent(array.get(Ss, I)))
        and (\+ array.has_repeat(array.map(Js, J => name(J))))
        and (\+ array.has_repeat(array.map(Js, J => [role(J), side(J), ordinal(J)])))))).
evidence := exhaustive.
```

### REQ-GRM-031 — Bind pose equals rest pose
- **Statement:** The bind pose of every bone shall equal its rest pose bit for bit, and the rest pose shall be computed by the formulas of `01` §3.1 and §2.2.
- **Priority:** must

#### AC-GRM-031.1 — Bit equality of bind and rest
- **Criterion:** For every bone of every reference artifact set, the bind transform's components equal the rest transform's components as `f64` bit patterns. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, reference_input,
        fk.world(grm.skeleton(grm.artifacts(R)), bind_pose(grm.skeleton(grm.artifacts(R))))
        ~~ fk.world(grm.skeleton(grm.artifacts(R)), pose.rest())).
evidence := exhaustive.
```

### REQ-GRM-032 — Ground placement
- **Statement:** After S4 the lowest foot contact shall lie on the ground plane, and the rule of §3 shall choose `ground_y` deterministically.
- **Priority:** must

#### AC-GRM-032.1 — Foot contacts at zero height
- **Criterion:** For every reference artifact set with at least one Foot leaf, `min over Foot leaves of (tail.y - r_c)` after the shift is in `[-1e-12, 1e-12]` m, and no vertex of any extremity of a Foot leaf has `y < -1e-12` m. The first quantity is the lowest point of the contact sphere and of the foot geometry (§3, ADR-0298). The built skeleton's `ContactPoint.radius` of every Foot contact equals the `PlanJoint.contact_radius` that GRM set, which equals `r_c` of its leaf, exactly (ADR-0566); every other joint has `contact_radius = 0`. Approximate, tolerance 1e-12 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Sk is grm.skeleton(A), Js is joints(articulation(A)), Ss is segments(A),
        Fs is array.filter(array.range(0, array.len(Js)), I => ik(array.get(Ss, I)) == Foot()),
        ( array.len(Fs) >= 1
          -> ( case(gen.ground_y(array.map(Fs, I => y(vec3.add(head(array.get(Js, I)), vec3.scale(length(array.get(Js, I)), direction(array.get(Js, I)))))), array.map(Fs, I => grm.r_c(extremity(array.get(Ss, I)), length_m(array.get(Ss, I))))),
                    [Some(M) => f64.abs(M) =< 1.0e-12, None() => false])
               and array.all(Fs, I => array.all(grm.extremity_vertices(A, I), V => y(V) >= -1.0e-12))
               and array.all(Fs, I => radius(map.get(contacts(Sk), str.concat(name(array.get(Js, I)), "_contact"))) == contact_radius(array.get(Js, I))
                                      and contact_radius(array.get(Js, I)) == grm.r_c(extremity(array.get(Ss, I)), length_m(array.get(Ss, I))))
               and array.all(array.filter(array.range(0, array.len(Js)), I => (\+ ik(array.get(Ss, I)) == Foot())), I => contact_radius(array.get(Js, I)) == 0.0) )
          ; true )))).
evidence := exhaustive.
```

#### AC-GRM-032.2 — Tails rule for footless bodies
- **Criterion:** For a fish or a footless fictional plan (`ground.rule = Tails`), the minimum bone-tail `y` equals 0 within 1e-12 m and `CreatureArtifacts.ground.ground_y` equals the value subtracted in §3. Approximate, tolerance 1e-12 m.
- **Verification:** unit
- **Class:** approximate

```formal
statement := all(A, creature_artifacts,
        holds(rule(ground(A)) == Tails())
        => holds((Js is joints(articulation(A)),
                  Ys is array.map(Js, J => y(vec3.add(head(J), vec3.scale(length(J), direction(J))))),
                  array.all(Ys, Yv => Yv >= -1.0e-12) and array.any(Ys, Yv => f64.abs(Yv) =< 1.0e-12)
                  and f64.abs(ground_y(ground(A)) + y(head(array.get(Js, 0)))) =< 1.0e-12))).
evidence := universal.
```

### REQ-GRM-033 — Skin weights are a normalized, bounded, local blend
- **Statement:** Every Body vertex shall have at most four influences, drawn only from its owner, its parent and its children, with weights from §4.2 that sum to 1.
- **Priority:** must

#### AC-GRM-033.1 — Weight sums and counts
- **Criterion:** For every Body vertex of every reference artifact set, the number of nonzero influences is between 1 and 4, every influence index belongs to the owner, parent or children of the part's copy, and the weights sum to 1 within `1e-9`. Approximate, tolerance 1e-9.
- **Verification:** exhaustive
- **Class:** approximate

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Ss is segments(A),
        array.all(array.range(0, array.len(Ss)), I => (Near is array.filter(array.range(0, array.len(Ss)), K => K == I or parent(array.get(Ss, K)) == Some(I) or parent(array.get(Ss, I)) == Some(K)),
            array.all(grm.body_influences(A, I), L =>
                array.len(array.filter(L, X => weight(X) > 0.0)) >= 1
                and array.len(array.filter(L, X => weight(X) > 0.0)) =< 4
                and array.all(L, X => array.any(Near, K => bone(X) == grm.bone_id(A, K)))
                and f64.abs(array.sum_in_order(array.map(L, X => weight(X))) - 1.0) =< 1.0e-9)))))).
evidence := exhaustive.
```

#### AC-GRM-033.2 — Joint continuity
- **Criterion:** At a joint where the child copy's head lies on the parent's tip, the weights of a vertex placed at the joint point are 0.5 for the parent and 0.5 for the child within `1e-9`. Approximate, tolerance 1e-9.
- **Verification:** unit
- **Class:** approximate

```formal
statement := all(A, creature_artifacts, holds((Ss is segments(A),
        array.all(array.filter(array.range(0, array.len(Ss)), I =>
                    case(parent(array.get(Ss, I)), [Some(_) => true, None() => false])
                    and attach_t(array.get(Ss, I)) == 1.0 and attach_offset_m(array.get(Ss, I)) == [0.0, 0.0, 0.0]),
                  I => (Ws is grm.influences_at(A, I, Vec3(0.0, 0.0, 0.0)),
                        case(parent(array.get(Ss, I)), [Some(Pi) =>
                            f64.abs(skin.weight_of(Ws, grm.bone_id(A, Pi)) - 0.5) =< 1.0e-9
                            and f64.abs(skin.weight_of(Ws, grm.bone_id(A, I)) - 0.5) =< 1.0e-9,
                          None() => false])))))).
evidence := universal.
```

#### AC-GRM-033.3 — Extremities are rigid
- **Criterion:** Every vertex of every Extremity part has exactly one influence, on its owner, with weight 1. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Ss is segments(A),
        array.all(array.filter(array.range(0, array.len(Ss)), I => case(extremity(array.get(Ss, I)), [Some(_) => true, None() => false])),
                  I => array.all(grm.extremity_influences(A, I), L =>
                        array.len(L) == 1
                        and bone(array.get(L, 0)) == grm.bone_id(A, I)
                        and weight(array.get(L, 0)) == 1.0))))).
evidence := exhaustive.
```

### REQ-GRM-034 — Sockets follow the table
- **Statement:** Sockets shall be created exactly for the rows of the §5 table, with the stated positions.
- **Priority:** must

#### AC-GRM-034.1 — Socket set and positions
- **Criterion:** For each reference copy, the sockets with suffix `head`, `tip` and `mid` exist and their positions equal the table values within `1e-12` m. Approximate, tolerance 1e-12 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Js is joints(articulation(A)), Ss is segments(A),
        array.all(array.range(0, array.len(Ss)), I =>
            array.len(array.filter(sockets(A), K => name(K) == grm.rig_name(str.concat(str.concat(key(array.get(Ss, I)), "."), "head"), I))) == 1 and array.all(array.filter(sockets(A), K => name(K) == grm.rig_name(str.concat(str.concat(key(array.get(Ss, I)), "."), "head"), I)), K => vec3.length(vec3.sub(translation(local(K)), Vec3(0.0, 0.0, 0.0))) =< 1.0e-12)
            and array.len(array.filter(sockets(A), K => name(K) == grm.rig_name(str.concat(str.concat(key(array.get(Ss, I)), "."), "tip"), I))) == 1 and array.all(array.filter(sockets(A), K => name(K) == grm.rig_name(str.concat(str.concat(key(array.get(Ss, I)), "."), "tip"), I)), K => vec3.length(vec3.sub(translation(local(K)), Vec3(length(array.get(Js, I)), 0.0, 0.0))) =< 1.0e-12)
            and array.len(array.filter(sockets(A), K => name(K) == grm.rig_name(str.concat(str.concat(key(array.get(Ss, I)), "."), "mid"), I))) == 1 and array.all(array.filter(sockets(A), K => name(K) == grm.rig_name(str.concat(str.concat(key(array.get(Ss, I)), "."), "mid"), I)), K => vec3.length(vec3.sub(translation(local(K)), Vec3(length(array.get(Js, I)) / 2.0, 0.0, 0.0))) =< 1.0e-12))))).
evidence := exhaustive.
```

### REQ-GRM-035 — Collision proxies are primitive and bounded
- **Statement:** Colliders shall be capsules for Body copies and spheres for Foot leaves whose `contact_radius > 0`, as §6 states (a Foot leaf with `contact_radius = 0` has a contact point and no sphere), and shall not exceed the budget of `08` §3.
- **Priority:** must

#### AC-GRM-035.1 — Collider geometry and count
- **Criterion:** Every collider of a reference artifact set is a capsule or a sphere with radius at least `0.0005` m, every sphere belongs to a Foot leaf with `contact_radius > 0`, and the collider count is at most 256. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Js is joints(articulation(A)), Ss is segments(A),
        array.all(colliders(A), K =>
            case(shape(K), [Capsule(_, _, Rd) => Rd >= 0.0005,
                            Sphere(Rd) => Rd >= 0.0005
                                and case(owner(K), [Bone(B) => array.any(array.filter(array.range(0, array.len(Js)), I => ik(array.get(Ss, I)) == Foot()), I => grm.bone_id(A, I) == B and contact_radius(array.get(Js, I)) > 0.0),
                                                    Node(_) => false]),
                            _ => false])))))
    & all(R, reference_input, holds(array.len(colliders(grm.artifacts(R))) =< limit.grm_fauna_max_colliders)).
evidence := [exhaustive, exhaustive].
```

### REQ-GRM-036 — IK chain formation and validation
- **Statement:** IK chains shall be formed by the rules of §7.1, and invalid role placements shall be rejected with the codes of `08` §2.
- **Priority:** must

#### AC-GRM-036.1 — Length and role rules
- **Criterion:** A chain of length 1 with an IK role fails with `err:grm.ik_chain_length`; a chain of length 9 fails with the same code; an IK role on a non-leaf fails with `err:grm.ik_role_invalid`; a Foot role on a Hand-extremity leaf fails with `err:grm.ik_role_invalid`; a Hand role on a Tip-extremity leaf passes; a Tip role on a Tip-extremity leaf passes and emits a target and no contact point; a Tip role on a Paw leaf fails with `err:grm.ik_role_invalid`. The pairing table of §7.1 is exhaustively tested (4 roles × 8 extremity kinds plus none). Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(grm.run(grm.chain_input(1, [Foot()], Some(Paw()))) == Err("grm.ik_chain_length")
        and grm.run(grm.chain_input(9, [None(), None(), None(), None(), None(), None(), None(), None(), Foot()], Some(Paw()))) == Err("grm.ik_chain_length")
        and grm.run(grm.chain_input(3, [Foot(), None(), None()], Some(Paw()))) == Err("grm.ik_role_invalid")
        and grm.run(grm.chain_input(3, [None(), None(), Foot()], Some(Hand()))) == Err("grm.ik_role_invalid")
        and case(grm.run(grm.chain_input(3, [None(), None(), Hand()], Some(Tip()))), [Ok(_) => true, Err(_) => false])
        and case(grm.run(grm.chain_input(3, [None(), None(), Tip()], Some(Tip()))),
                 [Ok(A) => map.size(ik_chains(grm.skeleton(A))) == 1 and map.size(contacts(grm.skeleton(A))) == 0,
                  Err(_) => false])
        and grm.run(grm.chain_input(3, [None(), None(), Tip()], Some(Paw()))) == Err("grm.ik_role_invalid"))
    & all(Rl, ik_role, all(K, option(extremity_kind),
        holds(( case(Rl, [None() => true,
                          Foot() => case(K, [Some(Paw()) => true, Some(Hoof()) => true, Some(Tarsus()) => true, Some(Tip()) => true, _ => false]),
                          Hand() => case(K, [Some(Hand()) => true, Some(Tip()) => true, None() => true, _ => false]),
                          Tip() => case(K, [Some(Tip()) => true, None() => true, _ => false])])
                -> case(grm.run(grm.chain_input(3, [None(), None(), Rl], K)), [Ok(_) => true, Err(_) => false])
                ;  grm.run(grm.chain_input(3, [None(), None(), Rl], K)) == Err("grm.ik_role_invalid") )))).
evidence := [concrete, exhaustive].
```

### REQ-GRM-037 — Targets and pole targets at rest
- **Statement:** Every IK target shall coincide with its leaf tail at rest, and every pole target shall be placed by the rule of §7.4.
- **Priority:** must

#### AC-GRM-037.1 — Target at rest
- **Criterion:** For every IK chain, `|target.position - leaf tail| <= 1e-12` m. Approximate, tolerance 1e-12 m.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(A, creature_artifacts, holds((Sk is grm.skeleton(A), W is fk.world(Sk, pose.rest()),
        array.all(map.values(ik_chains(Sk)), C => (B is array.get(bones(C), array.len(bones(C)) - 1),
            ik.error(map.get(W, B), length(map.get(bones(Sk), B)), position(target(C))) =< 1.0e-12))))).
evidence := universal.
```

#### AC-GRM-037.2 — Pole direction
- **Criterion:** For every chain with three links, the pole position minus the joint equals `0.5 · L_min · d` within `1e-12` m, where `d` is unit length and has a non-negative dot product with `+X` for Foot leaves and non-positive for Hand leaves when the chain axis is not parallel to `+X`. Approximate, tolerance 1e-12.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(A, creature_artifacts, holds((Sk is grm.skeleton(A), W is fk.world(Sk, pose.rest()),
        Js is joints(articulation(A)), Ss is segments(A),
        array.all(array.filter(map.values(ik_chains(Sk)), C => array.len(bones(C)) == 3), C =>
            (B0 is array.get(bones(C), 0),
             Joint is ik.eval_tip(map.get(W, B0), length(map.get(bones(Sk), B0))),
             Ls is array.map(bones(C), B => length(map.get(bones(Sk), B))),
             V is vec3.sub(position(pole(C)), Joint),
             Leaf is array.get(array.filter(array.range(0, array.len(Js)), K => name(array.get(Js, K)) == name(C)), 0),
             Av is vec3.sub(position(target(C)), translation(map.get(W, B0))),
             Ah is ( vec3.length(Av) > 1.0e-12 -> vec3.scale(1.0 / vec3.length(Av), Av) ; Vec3(1.0, 0.0, 0.0) ),
             Pp is vec3.sub(Vec3(1.0, 0.0, 0.0), vec3.scale(vec3.dot(Vec3(1.0, 0.0, 0.0), Ah), Ah)),
             array.any(Ls, Lmin => array.all(Ls, Lw => Lw >= Lmin) and f64.abs(vec3.length(V) - 0.5 * Lmin) =< 1.0e-12)
             and ( vec3.length(Pp) < 1.0e-9
                   -> true
                   ;  ( ik(array.get(Ss, Leaf)) == Foot() -> vec3.dot(V, Vec3(1.0, 0.0, 0.0)) >= 0.0
                        ; ( ik(array.get(Ss, Leaf)) == Hand() -> vec3.dot(V, Vec3(1.0, 0.0, 0.0)) =< 0.0 ; true ) ) )))))).
evidence := universal.
```

### REQ-GRM-038 — Contact points
- **Statement:** Every Foot leaf shall have one contact point at its tail in the built skeleton, and its contact radius `r_c` shall equal the value of `04` §5.4 as ADR-0298 defines it.
- **Priority:** must

#### AC-GRM-038.1 — One contact per foot leaf
- **Criterion:** The number of Foot joints of `articulation` equals the number of Foot leaves, the skeleton built from it by RIG has one contact point per Foot joint at the joint's tail (`rigging/generation.md` §1.2 step 4), each leaf's `r_c` equals the value of `04` §5.4 for its extremity, and the `ContactPoint.radius` of each contact of the built skeleton equals that `r_c` exactly. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Sk is grm.skeleton(A), Js is joints(articulation(A)), Ss is segments(A),
        Fj is array.filter(array.range(0, array.len(Js)), I => role(array.get(Js, I)) == Foot()),
        Fl is array.filter(array.range(0, array.len(Js)), I => ik(array.get(Ss, I)) == Foot()),
        array.len(Fj) == array.len(Fl)
        and map.size(contacts(Sk)) == array.len(Fj)
        and array.all(Fj, I => (Ct is map.get(contacts(Sk), str.concat(name(array.get(Js, I)), "_contact")),
                                bone(Ct) == grm.bone_id(A, I) and offset(Ct) == Vec3(length(array.get(Js, I)), 0.0, 0.0)))
        and array.all(Fl, I => (Rc is grm.r_c(extremity(array.get(Ss, I)), length_m(array.get(Ss, I))),
                                contact_radius(array.get(Js, I)) == Rc
                                and radius(map.get(contacts(Sk), str.concat(name(array.get(Js, I)), "_contact"))) == Rc))))).
evidence := exhaustive.
```

### REQ-GRM-039 — Joint limits from the role table
- **Statement:** Every bone shall carry the limit row of §8.1 selected by its role and chain position, and every row shall contain zero.
- **Priority:** must

#### AC-GRM-039.1 — Limit rows
- **Criterion:** For every joint, `limit` is `Some` and equals the RIG `JointLimit` of the §8.1 row selected for its role and chain position, with the radian conversion of §8.1; each `Hinge` and `Ball` satisfies rule R-LIMIT (§8.1); a root joint's limit is `Free` or `Fixed`. Exact.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(R, reference_input, holds((A is grm.artifacts(R), Js is joints(articulation(A)), Ss is segments(A),
        array.all(array.range(0, array.len(Js)), I =>
            limit(array.get(Js, I)) == Some(case(role(array.get(Ss, I)), [Trunk() => Free(),
              Spine() => Ball((30.0 * math.pi / 180.0), (30.0 * math.pi / 180.0), (-45.0 * math.pi / 180.0), (45.0 * math.pi / 180.0)), Abdomen() => Ball((30.0 * math.pi / 180.0), (30.0 * math.pi / 180.0), (-45.0 * math.pi / 180.0), (45.0 * math.pi / 180.0)), Thorax() => Ball((30.0 * math.pi / 180.0), (30.0 * math.pi / 180.0), (-45.0 * math.pi / 180.0), (45.0 * math.pi / 180.0)), Neck() => Ball((30.0 * math.pi / 180.0), (30.0 * math.pi / 180.0), (-45.0 * math.pi / 180.0), (45.0 * math.pi / 180.0)),
              Tail() => Ball((60.0 * math.pi / 180.0), (60.0 * math.pi / 180.0), (-90.0 * math.pi / 180.0), (90.0 * math.pi / 180.0)),
              Head() => Ball((60.0 * math.pi / 180.0), (45.0 * math.pi / 180.0), (-45.0 * math.pi / 180.0), (45.0 * math.pi / 180.0)),
              Limb() => ( case(parent(array.get(Ss, I)), [Some(Pi) => case(role(array.get(Ss, Pi)), [Limb() => false, Wing() => false, Antenna() => false, _ => true]), None() => true])
                          -> Ball((45.0 * math.pi / 180.0), (85.0 * math.pi / 180.0), (-30.0 * math.pi / 180.0), (30.0 * math.pi / 180.0)) ; Hinge(Z(), (-150.0 * math.pi / 180.0), (150.0 * math.pi / 180.0)) ),
              Wing() => Ball((30.0 * math.pi / 180.0), (85.0 * math.pi / 180.0), (-20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0)),
              Antenna() => Ball((60.0 * math.pi / 180.0), (60.0 * math.pi / 180.0), (-180.0 * math.pi / 180.0), (180.0 * math.pi / 180.0)),
              Mandible() => Hinge(Z(), (0.0 * math.pi / 180.0), (45.0 * math.pi / 180.0)),
              Fin() => Hinge(Z(), (-60.0 * math.pi / 180.0), (60.0 * math.pi / 180.0)),
              Ear() => Ball((20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0), (-20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0)), Horn() => Ball((20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0), (-20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0)), Crest() => Ball((20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0), (-20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0)), Accessory() => Ball((20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0), (-20.0 * math.pi / 180.0), (20.0 * math.pi / 180.0))]))
            and case(limit(array.get(Js, I)), [Some(Lm) => case(Lm,
                    [Ball(Sy, Sz, Tn, Tx) => Sy > 0.0 and Sy =< 1.5 and Sz > 0.0 and Sz =< 1.5 and Tn =< 0.0 and 0.0 =< Tx,
                     Hinge(_, Mn, Mx) => Mn =< 0.0 and 0.0 =< Mx and Mn >= (0.0 - math.pi) and Mx =< math.pi,
                     _ => true]),
                  None() => false])
            and ( parent(array.get(Ss, I)) == None() -> (limit(array.get(Js, I)) == Some(Free()) or limit(array.get(Js, I)) == Some(Fixed())) ; true))))).
evidence := exhaustive.
```

### REQ-GRM-040 — Structural animatability contract
- **Statement:** Every artifact set shall satisfy the eight conditions of §9.
- **Priority:** must

#### AC-GRM-040.1 — Contract checks pass on every reference set
- **Criterion:** S11 reports zero errors of the §9 checks for every reference artifact set in `10` §2, and each condition is exercised by at least one negative fixture in `10`. Exact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [["ref-humanoid-default", "ref-quadruped-default", "ref-quad-patterned", "ref-biped-default", "ref-bird-default", "ref-fish-default", "ref-insect-hexapod", "ref-reptile-default", "ref-fict-hexapod", "ref-fict-tentacles", "ref-fict-segmented", "ref-quadruped-hoof"], ["neg-contract-1", "neg-contract-2", "neg-contract-3", "neg-contract-4", "neg-contract-5", "neg-contract-6", "neg-contract-7", "neg-contract-8"]].
do := [grm.run("ref-humanoid-default"), grm.run("ref-quadruped-default"), grm.run("ref-quad-patterned"), grm.run("ref-biped-default"), grm.run("ref-bird-default"), grm.run("ref-fish-default"), grm.run("ref-insect-hexapod"), grm.run("ref-reptile-default"), grm.run("ref-fict-hexapod"), grm.run("ref-fict-tentacles"), grm.run("ref-fict-segmented"), grm.run("ref-quadruped-hoof"), grm.run("neg-contract-1"), grm.run("neg-contract-2"), grm.run("neg-contract-3"), grm.run("neg-contract-4"), grm.run("neg-contract-5"), grm.run("neg-contract-6"), grm.run("neg-contract-7"), grm.run("neg-contract-8")].
expect := [array.len(array.filter(diagnostics(grm.artifacts("ref-humanoid-default")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-quadruped-default")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-quad-patterned")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-biped-default")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-bird-default")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-fish-default")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-insect-hexapod")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-reptile-default")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-fict-hexapod")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-fict-tentacles")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-fict-segmented")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0, array.len(array.filter(diagnostics(grm.artifacts("ref-quadruped-hoof")), D => severity(D) == Error() and stage(D) == S11Assemble())) == 0,
          grm.run("neg-contract-1") == Err("grm.internal"), grm.run("neg-contract-2") == Err("grm.internal"), grm.run("neg-contract-3") == Err("grm.internal"), grm.run("neg-contract-4") == Err("grm.internal"), grm.run("neg-contract-5") == Err("grm.internal"), grm.run("neg-contract-6") == Err("grm.internal"), grm.run("neg-contract-7") == Err("grm.internal"), grm.run("neg-contract-8") == Err("grm.internal")].
```

### REQ-GRM-041 — Cells and joint blend are pixel-stable
- **Statement:** Pattern cells shall be defined on the rest surface, and the joint blend width shall be at least one pixel at the art direction's pixels per metre.
- **Priority:** must

#### AC-GRM-041.1 — Blend width in pixels
- **Criterion:** For every plan with `joint_blend_m * ppm < 1.0`, S11 emits warning `GrmWarningCode::BlendBelowPixel`, and for every plan with `joint_blend_m * ppm >= 1.0` it emits none. Exact.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(I, grammar_input, holds(case(grm.run(I),
        [Ok(A) => array.any(diagnostics(A), D => code(D) == Warning(BlendBelowPixel()))
                  == (joint_blend_m(common(plan(I))) * pixels_per_metre(art(I)) < 1.0),
         Err(_) => true]))).
evidence := universal.
```

#### AC-GRM-041.2 — Blend changes skin, not topology
- **Criterion:** For two inputs that differ only in `joint_blend_m` (for example 0.02 and 0.03), the index buffer of every Body part is bit-identical, and the skin weights of at least one vertex differ. Exact.
- **Verification:** property
- **Class:** exact

```formal
statement := all(X, grammar_input_pair_differing_only_in_joint_blend, holds((
        A1 is grm.artifacts(first(X)), A2 is grm.artifacts(second(X)),
        array.len(parts(A1)) == array.len(parts(A2))
        and array.all(array.range(0, array.len(parts(A1))), K =>
              case(kind(array.get(parts(A1), K)),
                   [Body() => triangles(mesh(array.get(parts(A1), K))) == triangles(mesh(array.get(parts(A2), K))),
                    _ => true]))
        and (\+ (vertices(skin(A1)) == vertices(skin(A2))))))).
evidence := universal.
```

---

## 12. Invariants

### INV-GRM-006 — Skin influence bound
- **Statement:** Every Body vertex has between 1 and 4 influences whose indices name bones of its owner, parent or children, and whose weights sum to 1 within `1e-9`.
- **Verification:** property

```formal
statement := all(A, creature_artifacts, holds((Ss is segments(A),
        array.all(array.range(0, array.len(Ss)), I => (Near is array.filter(array.range(0, array.len(Ss)), K => K == I or parent(array.get(Ss, K)) == Some(I) or parent(array.get(Ss, I)) == Some(K)),
            array.all(grm.body_influences(A, I), L =>
                array.len(array.filter(L, X => weight(X) > 0.0)) >= 1
                and array.len(array.filter(L, X => weight(X) > 0.0)) =< 4
                and array.all(L, X => array.any(Near, K => bone(X) == grm.bone_id(A, K)))
                and f64.abs(array.sum_in_order(array.map(L, X => weight(X))) - 1.0) =< 1.0e-9)))))).
evidence := universal.
```

### INV-GRM-007 — IK chains are ancestor chains
- **Statement:** For every IK chain, `links` lists bone indices that form a parent chain, root first, with length between 2 and 8 and every link in the chain class.
- **Verification:** property

```formal
statement := all(A, creature_artifacts, holds((Sk is grm.skeleton(A), Ss is segments(A),
        array.all(map.values(ik_chains(Sk)), C =>
            array.len(bones(C)) >= limit.grm_fauna_min_ik_links and array.len(bones(C)) =< limit.grm_fauna_max_ik_links
            and array.all(array.range(1, array.len(bones(C))), K =>
                  parent(map.get(bones(Sk), array.get(bones(C), K))) == Some(array.get(bones(C), K - 1)))
            and array.all(bones(C), B => array.any(array.range(0, array.len(Ss)), I =>
                  grm.bone_id(A, I) == B
                  and case(role(array.get(Ss, I)), [Limb() => true, Wing() => true, Antenna() => true, _ => false]))))))).
evidence := universal.
```

---

## 13. Terms

- **Skin blend** (`term:skin-blend`): The weight transition between a bone and its neighbours over a width `joint_blend_m` around a joint (§4).
- **Contact point** (`term:contact-point`): The rest point of a foot's end, with the radius of its pad, at which an IK target rests on the ground (§7.3).
- **Pole target** (`term:pole-target`): The rest point that orients the bend plane of a three-link IK chain (§7.4).

## 14. Decisions

- ADR-0282 — bones, bind pose and joint limits are the grammar's outputs; evaluation is RIG's.
- ADR-0298 — contact points at the leaf tail and the contact radius as the foot depth (§3, §6, §7.3).
- ADR-0283 — skin weights by a bounded distance blend to the tree neighbours, four influences maximum.
