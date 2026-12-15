# Retargeting and procedural locomotion

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md). Evaluation:
[transform-fk.md](transform-fk.md). Solvers: [ik.md](ik.md). Commands and queries: [commands.md](commands.md).

Retargeting moves a pose or a clip from one skeleton to another. Locomotion generates a pose sequence for an
articulated asset with N legs. Both are pure functions. Neither changes a document; a caller stores the
result through animation keys (ANI) or the session pose (commands.md, `pose.*`). There is one retarget
definition in the specification: the `RetargetMap` of section 1.2, which ANI consumes for `clip.retarget` and
which `pose.retarget` also uses (section 2).

## 1. Bone mapping by role

### 1.1 Key

The mapping key of a bone is `(role, side, ordinal)` (data-structures §4.1). Within one skeleton the key
is unique (REQ-RIG-001 and validation rule V06 of pixels-validation.md §2 are the uniqueness rules). A
key is the only way bones are matched across skeletons: names are authored text and are not used.

### 1.2 RetargetMap

The map is always oriented **source → destination**. Its source is the skeleton the clip or the pose was made
for; its destination is the skeleton that receives it.

#### type:RetargetMap — Mapping from a source skeleton to a destination skeleton

- **Owner:** RIG

```rust
/// Built by `RetargetMap::new`. Keys are source ids; values are destination ids. Pure value.
#[derive(Clone, Debug, PartialEq)]
pub struct RetargetMap {
    pub bones: OrdMap<Id<Bone>, Id<Bone>>,                 // source bone -> destination bone with the same key
    pub rest_deltas: OrdMap<Id<Bone>, Quat>,               // source bone -> conj(R_rest_src) ⊗ R_rest_dst, for mapped bones
    pub chains: OrdMap<RigName, RigName>,                  // source chain name -> destination chain name, with the same name and link keys
    pub node: Option<(Id<Node>, Id<Node>)>,                // (source skeleton node, destination skeleton node)
    pub scale: f64,                                        // H_dst / H_src of section 1.3
    pub unmapped_source: Vec<Id<Bone>>,                    // source bones without a destination of the same key, id order
    pub unmapped_destination: Vec<Id<Bone>>,               // destination bones without a source of the same key, id order
}

impl RetargetMap {
    /// Pairs the two skeletons (section 1.3 gives the errors).
    pub fn new(source: &Skeleton, source_node: Id<Node>, destination: &Skeleton, destination_node: Id<Node>)
        -> Result<RetargetMap, RigError>;
    pub fn map_bone(&self, source: Id<Bone>) -> Option<Id<Bone>>;        // destination bone, or None
    pub fn map_node(&self, source: Id<Node>) -> Option<Id<Node>>;       // destination node, or None
    pub fn map_chain(&self, source: &RigName) -> Option<RigName>;       // destination chain name, or None
    pub fn rest_delta(&self, source: Id<Bone>) -> Quat;                 // identity for an unmapped bone
    pub fn scale(&self) -> f64;
}
```

Rules:

| Rule | Statement |
|---|---|
| M1 | `bones` contains one entry for every source bone whose key exists in the destination, and no other entry. Each pair has equal keys. |
| M2 | `rest_deltas[s] = canon(normalize(conj(R_rest_src(s)) ⊗ R_rest_dst(map_bone(s))))`, using the parent-relative rest rotation of transform-fk.md §1.2 for both bones, with `canon` and `normalize` of data-structures.md §0. This is the only rest delta of the specification. |
| M3 | `chains[c]` is defined when the destination has a chain with the same `RigName` whose links have the same keys, link by link, as the links of `c`. Otherwise `c` has no entry. |
| M4 | `node` is `Some((source_node, destination_node))`. `map_node` returns the destination node only for the source skeleton node; every other node maps to `None`. |
| M5 | `map_bone(s)` is `None` exactly when `s` is not in `bones`. `rest_delta(s)` is the identity for such bones. |

The direction of M1 to M5 is the only retarget direction in the specification. `qry:rig.retarget_map` returns this value
(commands.md §5), and ANI's `clip.retarget` takes it as `map` (`animation/clip-commands.md`).

### 1.3 Proportion scale

With `up = (0, 1, 0)` and the bind-pose world transforms of each skeleton, the height of a skeleton is

```text
H = max_b ( tail_world_b · up ) − min_b ( head_world_b · up )
```

over all bones of the skeleton. `scale = H_destination / H_source`. If `H_source < RIG_BONE_LENGTH_MIN` **or**
`H_destination < RIG_BONE_LENGTH_MIN`, `RetargetMap::new` fails with `err:pose.retarget_incompatible` and
`details.rule = "zero_height"`. If `bones` is empty, it fails with `details.rule = "no_pairs"`.

**Notation of the formula blocks of this file.** The notation of the formula blocks of transform-fk.md and ik.md applies: arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `A²` is `A * A`; `vec3.*`, `quat.*` and `math.*` are the operations of GEO and the elementary functions of contracts §10 rule 3, `fk.compose`, `fk.inverse` and `fk.local` are the blocks `fk.world` and `fk.rest_edit` of transform-fk.md, and `math.round_half_even` converts `f64` to an integer by round half to even (contracts §10 rule 7). `f64.of_int` converts an integer of at most 2^53 exactly, `array.sort(A, Before)` is a sort by the strict order `Before`, and `array.fold1(A, Op)` is the left-to-right fold that starts from the first element, `((t_1 + t_2) + t_3) + t_4`, which is `fixed_tree_reduce` for at most 1024 terms (data-structures.md §0). The block and the text beside it must agree.


```noema retarget.map
def retarget.canon :: quat -> quat.
retarget.canon(Quat(X, Y, Z, W)) :=
    (   W < 0 or (W == 0 and (X < 0 or (X == 0 and (Y < 0 or (Y == 0 and Z < 0))))) -> Quat(-X, -Y, -Z, -W)
    ;   Quat(X, Y, Z, W) ).

def retarget.rest_delta :: quat -> quat -> quat.
retarget.rest_delta(RestSrc, RestDst) := retarget.canon(quat.normalize(quat.mul(quat.conj(RestSrc), RestDst))).

def retarget.height :: array(vec3) -> array(vec3) -> f64.
retarget.height(Heads, Tails) :=
    array.fold1(array.map(retarget.up, Tails), math.max) - array.fold1(array.map(retarget.up, Heads), math.min).

def retarget.up :: vec3 -> f64.
retarget.up(V) := vec3.dot(V, Vec3(0, 1, 0)).

def retarget.scale :: f64 -> f64 -> result(f64, err).
retarget.scale(HSrc, HDst) :=
    (   HSrc < rig.bone_length_min or HDst < rig.bone_length_min -> Err(err:pose.retarget_incompatible)
    ;   Ok(HDst / HSrc) ).
```

The block restates M2 and §1.3. `canon` negates `q` when the first non-zero component of `(w, x, y, z)` is negative (data-structures.md §0). `H` is the maximum over all bones of `tail_world · up` minus the minimum over all bones of `head_world · up`, each folded left to right in export order (at most 256 terms), with `up = (0, 1, 0)`, and `scale = H_destination / H_source`, refused with `zero_height` when either height is below `RIG_BONE_LENGTH_MIN`. The `no_pairs` refusal (an empty `bones` map) is a count test and is not restated.

### 1.4 Rest value

```rust
/// The rest value of a bone target: the identity pose entry, so rotation is identity and translation zero.
pub fn rest_value(skeleton: &Skeleton, bone: Id<Bone>) -> Option<BonePose>;   // Some(BonePose::IDENTITY) when the bone is in the skeleton
```

### REQ-RIG-050 — Retarget maps match bones by role, side and ordinal, with a proportion scale

- **Statement:** `RetargetMap::new` pairs every source bone with the destination bone of the same `(role, side, ordinal)` key, reports every unpaired bone, sets the scale of §1.3, and fails with the rules of §1.3 for an incompatible pair.
- **Priority:** must

#### AC-RIG-050.1 — Pairing is exact

- **Criterion:** For 10,000 random source and destination skeletons that share a random subset of keys, `bones` contains exactly the source bones whose key exists in the destination, `unmapped_source` and `unmapped_destination` partition the remainder of each side, and every pair has equal keys, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.skeleton_pair_shared_keys, all(M, retarget_map,
        holds(M == result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P))))
        => (holds(map.keys(bones(M)) == array.filter(rig.has_key_of(destination(P)), map.keys(bones(source(P))))
                  and array.sort(array.concat(map.keys(bones(M)), unmapped_source(M))) == map.keys(bones(source(P)))
                  and array.sort(array.concat(map.values(bones(M)), unmapped_destination(M))) == map.keys(bones(destination(P))))
            & all(S, id(bone),
                holds(map.has(bones(M), S))
                => holds(bone_key(map.get(bones(source(P)), S)) == bone_key(map.get(bones(destination(P)), map.get(bones(M), S)))))))).
evidence := sampled(gen.SkeletonPairSharedKeys, 10000).
```

#### AC-RIG-050.2 — Scale and zero height

- **Criterion:** For 10,000 random skeleton pairs, `scale` equals `H_destination / H_source` within 1e-12 relative, and a skeleton mapped to itself has `scale = 1` exactly. A pair in which the destination has height below `RIG_BONE_LENGTH_MIN` (a zero-height target, as well as a zero-height source) fails with `err:pose.retarget_incompatible` and `rule = "zero_height"`, in 100% of 1,000 generated cases each.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12 relative)

```formal
statement := all(P, rig.skeleton_pair,
        holds(retarget.height(rig.rest_heads(source(P)), rig.rest_tails(source(P))) >= rig.bone_length_min
              and retarget.height(rig.rest_heads(destination(P)), rig.rest_tails(destination(P))) >= rig.bone_length_min)
        => holds(f64.abs(scale(result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P))))
                         - retarget.height(rig.rest_heads(destination(P)), rig.rest_tails(destination(P)))
                           / retarget.height(rig.rest_heads(source(P)), rig.rest_tails(source(P))))
                 =< 1.0e-12 * f64.abs(retarget.height(rig.rest_heads(destination(P)), rig.rest_tails(destination(P)))
                                      / retarget.height(rig.rest_heads(source(P)), rig.rest_tails(source(P))))))
    & all(S, rig.skeleton_case,
        holds(retarget.height(rig.rest_heads(skeleton(S)), rig.rest_tails(skeleton(S))) >= rig.bone_length_min)
        => holds(scale(result.ok(retarget.map_new(skeleton(S), node(S), skeleton(S), node(S)))) == 1.0))
    & all(P, rig.skeleton_pair,
        holds(retarget.height(rig.rest_heads(destination(P)), rig.rest_tails(destination(P))) < rig.bone_length_min)
        => holds(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)) == Err("pose.retarget_incompatible")
                 and err.detail(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)), "rule") == "zero_height"))
    & all(P, rig.skeleton_pair,
        holds(retarget.height(rig.rest_heads(source(P)), rig.rest_tails(source(P))) < rig.bone_length_min)
        => holds(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)) == Err("pose.retarget_incompatible")
                 and err.detail(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)), "rule") == "zero_height")).
evidence := [sampled(gen.SkeletonPair, 10000), sampled(gen.SkeletonCase, 10000), sampled(gen.SkeletonPairZeroHeightTarget, 1000), sampled(gen.SkeletonPairZeroHeightSource, 1000)].
```

#### AC-RIG-050.3 — Rest deltas and map direction

- **Criterion:** For 10,000 random pairs, `rest_delta(s)` equals `canon(normalize(conj(R_rest_src(s)) ⊗ R_rest_dst(map_bone(s))))` (M2) within 1e-12 on each component, and `map_bone` maps a source id to a destination id, never the reverse, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(P, rig.skeleton_pair, all(M, retarget_map, all(S, id(bone),
        holds(M == result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)))
              and map.has(bones(M), S))
        => holds(map.has(bones(source(P)), S)
                 and map.has(bones(destination(P)), map.get(bones(M), S))
                 and quat.max_component_diff(
                         map.get(rest_deltas(M), S),
                         retarget.rest_delta(fk.rest_rotation(map.get(bones(source(P)), S)),
                                             fk.rest_rotation(map.get(bones(destination(P)), map.get(bones(M), S))))) =< 1.0e-12)))).
evidence := sampled(gen.SkeletonPair, 10000).
```

## 2. Pose transfer

### 2.1 Rule

`retarget_pose(map, source_pose) -> Result<Pose, RigError>` transfers the entries of the source pose that the map pairs. For each
source bone `s` with a destination `d = map_bone(s)`, in the destination's export order:

```text
δ     = rest_delta(s)                               // M2: canon(normalize(conj(R_rest_src(s)) ⊗ R_rest_dst(map_bone(s))))
r_d   = retarget_rotation(r_s, δ)                             // = normalize(conj(δ) ⊗ r_s), the rotation rule below
t_d   = scale · rotate( conj(δ), t_s )              // bone-local translation, scaled, expressed in the destination rest frame
```

The single rotation rule of the specification is `retarget_rotation(q, δ) = normalize(conj(δ) ⊗ q)`, where `⊗` is the
Hamilton product in the operand order `conj(δ)` first, `q` second, with the component operations of GEO's quaternion
product, and `normalize` is the rule of data-structures.md §0 (division by `sqrt(p · p)`, the dot product summed in
component order). `δ` is canonical, because M2 applies `canon`; the product is **not** canonicalised afterwards, so
`r_d` carries the sign of the product. No other normalisation is applied on either side of the retarget.

This is the rule that preserves world rotation. With the composition `q_local = R_rest ⊗ r` of transform-fk.md §2.1 and
`δ = conj(R_rest_src) ⊗ R_rest_dst` (M2, up to `canon` and `normalize`), `conj(δ) = conj(R_rest_dst) ⊗ R_rest_src`, so the
destination world rotation is `R_rest_dst ⊗ conj(δ) ⊗ r_s = R_rest_src ⊗ r_s`, the source world rotation. The translation
rule uses the same `conj(δ)` for the same reason. AC-RIG-051.6 checks this for unequal rest rotations.

The rotation of ANI's `BoneTransform` rotation rule (`animation/retarget-onion-playback.md` §1.1) must be this same
function with the same `δ`, with the operand order of this section; ANI owns that citation and adopts this order
(DEF-ANI-R11-810).

`source_pose` is first validated against the source skeleton by the checks of E1 of transform-fk.md §5, **with the division step of
E1 omitted**, in E1's order: every rotation must be finite and satisfy `| |r| − 1 | ≤ GEO_EPS_UNIT` (else `err:pose.invalid_value`,
`field = "rotation"`); every bone id must be present (else `err:pose.bone_not_found`); every `Pose::ik` key must be a chain of the
skeleton (else `err:ik.chain_not_found`, with `chain` as E1 defines it); a ball-limited bone whose rotation has `d.x ≤ 0` is
`err:pose.invalid_value` (`rule = "swing_beyond_90"`). A failure is returned and no transfer runs. A rotation that passes is used
**exactly as stored**: `r_s` in the rule above is the stored value, not divided by its norm. This is the only treatment of the source
rotation in the retarget, and the animation side (retarget-onion-playback.md §1.1) uses the same treatment of the stored key, so both
sides start from identical bits.

`r_s` and `t_s` are the source entry of `s` (identity when absent). Destination bones with no source pair have no entry, which
is the identity pose entry, so their world transform is their rest transform. The source `Pose::ik` entries are
not transferred; the destination's authored chain targets apply. The root translation is the source root translation, scaled and
expressed in the destination rest frame by the rule above.

Because the rule is local, an unmapped bone between two mapped bones contributes its rest transform, which is the
identity pose entry under the same rule. The evaluated world transform of a mapped bone is therefore defined for
every destination skeleton.

`rotate(q, v)` is the vector part of `(q ⊗ (v, 0)) ⊗ conj(q)` for a unit `q`. The translation rule adds the rotation
`conj(δ)` that ANI's translation rule omits (`_interfaces.md`, CI-RIG-06).

```noema retarget.pose
def retarget.rotate :: quat -> vec3 -> vec3.
retarget.rotate(Q, Vec3(X, Y, Z)) :=
    Quat(Rx, Ry, Rz, _) is quat.mul(quat.mul(Q, Quat(X, Y, Z, 0)), quat.conj(Q)),
    Vec3(Rx, Ry, Rz).

def retarget.rotation :: quat -> quat -> quat.
retarget.rotation(Q, Delta) := quat.normalize(quat.mul(quat.conj(Delta), Q)).

def retarget.translation :: f64 -> quat -> vec3 -> vec3.
retarget.translation(Scale, Delta, T) := vec3.scale(Scale, retarget.rotate(quat.conj(Delta), T)).

def retarget.entry :: f64 -> quat -> bone_pose -> bone_pose.
retarget.entry(Scale, Delta, BonePose(R, T)) :=
    BonePose(retarget.rotation(R, Delta), retarget.translation(Scale, Delta, T)).
```

The block restates §2.1 for one mapped bone: `r_d = normalize(conj(δ) ⊗ r_s)` with the stored `r_s` (neither divided by its norm nor canonicalised, and the product not canonicalised either) and `t_d = scale · rotate(conj(δ), t_s)`, where `rotate(q, v)` is the vector part of `(q ⊗ (v, 0)) ⊗ conj(q)` as the text defines it. That definition is written out in the block and is not `quat.rotate` (GEO's `mul_vec3`, used for `q · v` in transform-fk.md): the two agree in exact arithmetic and may differ in the last bit in `f64`, so each keeps its own use. Retargeting, and the retarget adapter of ANI, use `rotate` as defined here (AC-RIG-051.5 compares their bits); transform-fk.md uses `q · v`. A source bone absent from the pose has the identity entry, and the unmapped destination bones have no entry, as the text says.

### REQ-RIG-051 — Pose transfer preserves relative rotations and expresses translations in the destination rest frame

- **Statement:** `retarget_pose` applies the rule of §2.1 to every pair of the map, produces a pose whose rotations keep every mapped bone's source world rotation, expressed in the destination's rest frames, and whose translations are the scaled source translations in the destination rest frame.
- **Priority:** must

#### AC-RIG-051.1 — Identity on the same skeleton

- **Criterion:** For 10,000 random skeletons and random poses whose non-root translations are zero, retargeting a pose to the same skeleton returns the input pose's bone rotations within 1e-12 and its translations within 1e-12 (scale 1), in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.retarget_same_skeleton_case, all(M, retarget_map, all(Q, pose,
        holds(M == result.ok(retarget.map_new(skeleton(C), node(C), skeleton(C), node(C)))
              and array.all(rig.non_root_translations(skeleton(C), pose(C)), vec3.is_zero)
              and Q == result.ok(retarget.retarget_pose(M, pose(C))))
        => all(B, id(bone),
             holds(map.has(bones(pose(C)), B))
             => holds(quat.max_component_diff(rotation(map.get(bones(Q), B)), rotation(map.get(bones(pose(C)), B))) =< 1.0e-12
                      and vec3.length(vec3.sub(translation(map.get(bones(Q), B)), translation(map.get(bones(pose(C)), B)))) =< 1.0e-12))))).
evidence := sampled(gen.RetargetSameSkeletonCase, 10000).
```

#### AC-RIG-051.2 — Equal rest orientation transfers rotations unchanged

- **Criterion:** For 10,000 random pairs of skeletons with identical rest rotations for all mapped bones (different lengths and heads), and with every bone mapped, the evaluated destination world rotation of each bone equals the evaluated source world rotation of its pair within 1e-12, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(P, rig.skeleton_pair_identical_mapped_rest_case, all(M, retarget_map, all(Q, pose,
        holds(M == result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)))
              and unmapped_source(M) == []
              and Q == result.ok(retarget.retarget_pose(M, pose(P))))
        => all(S, id(bone),
             holds(map.has(bones(M), S))
             => holds(quat.max_component_diff(rig.evaluated_world_rotation(destination(P), Q, map.get(bones(M), S)),
                                              rig.evaluated_world_rotation(source(P), pose(P), S)) =< 1.0e-12))))).
evidence := sampled(gen.RetargetIdenticalRestCase, 10000).
```

#### AC-RIG-051.3 — Root translation scales in world space

- **Criterion:** For 10,000 random pairs of skeletons with random root rest orientations and random source root translations, the world displacement of the destination root bone's pose origin (`R_rest_dst(root) · t_d` in skeleton space) equals `scale` times the world displacement of the source root bone's pose origin (`R_rest_src(root) · t_s`), within 1e-12 on each coordinate, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(P, rig.retarget_root_translation_case, all(M, retarget_map, all(Q, pose,
        holds(M == result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)))
              and Q == result.ok(retarget.retarget_pose(M, pose(P))))
        => holds(vec3.max_component_diff(
                     quat.rotate(fk.rest_rotation(array.at(export_order(destination(P)), 0)),
                                 translation(pose.entry(Q, id(array.at(export_order(destination(P)), 0))))),
                     vec3.scale(scale(M),
                                quat.rotate(fk.rest_rotation(array.at(export_order(source(P)), 0)),
                                            translation(pose.entry(pose(P), id(array.at(export_order(source(P)), 0))))))) =< 1.0e-12)))).
evidence := sampled(gen.RetargetRootTranslationCase, 10000).
```

#### AC-RIG-051.4 — Unmapped intermediate bone

- **Criterion:** For 10,000 random destination chains `root → mid → leaf` in which `mid` is unmapped and `root` and `leaf` are mapped, the evaluated world rotation of `leaf` after `retarget_pose` equals the evaluated world rotation of `leaf` in the same destination evaluated with the entry of `mid` set to `BonePose::IDENTITY`, within 1e-12, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.retarget_chain_case, all(M, retarget_map, all(Q, pose,
        holds(M == result.ok(retarget.map_new(source(C), source_node(C), destination(C), destination_node(C)))
              and Q == result.ok(retarget.retarget_pose(M, pose(C)))
              and (\+ array.any(map.values(bones(M)), Same(mid(C))))
              and array.any(map.values(bones(M)), Same(root(C)))
              and array.any(map.values(bones(M)), Same(leaf(C))))
        => holds(quat.max_component_diff(rig.evaluated_world_rotation(destination(C), Q, leaf(C)),
                                         rig.evaluated_world_rotation(destination(C), pose.with_entry(Q, mid(C), BonePose(Quat(0.0, 0.0, 0.0, 1.0), Vec3(0.0, 0.0, 0.0))), leaf(C))) =< 1.0e-12)))).
evidence := sampled(gen.RetargetChainCase, 10000).
```

#### AC-RIG-051.5 — One retarget definition for the clip and the session

- **Criterion:** For 10,000 random source skeletons, destination skeletons with compatible heights and random source poses that pass the checks of §2.1 (non-root translations random), `retarget_pose(map, pose)` on the map of `qry:rig.retarget_map` gives, for every mapped bone `s`, the destination `Pose` entry of `map_bone(s)` whose rotation and translation are bit-identical to the rotation and translation that ANI's `clip.retarget` stores in the retargeted key of `map_bone(s)` for a one-key clip holding the same source pose and the same `RetargetMap`, in 100% of cases. The compared bit-level results are the `f64` bit patterns of the four rotation components (`x, y, z, w`) and of the three translation components of those two values, and nothing else. On both sides the rotation is `retarget_rotation(q, δ)` of §2.1 with `q` the stored source rotation, that is `normalize(conj(δ) ⊗ q)` with no division of `q` by its norm and no canonicalisation of the product (the same `f64` operations in the same order, `conj(δ)` first and `q` second), and the translation is `scale × rotate(conj(δ), t)`, with `δ = rest_delta(s)` read from the same map and the operation order of §2.1; the translation rule is the one of §2.1 with `conj(δ)`, which ANI adopts (rulings-r1 R6.8; `animation/_interfaces.md`). The check runs in TEST-RIG-025 through the animation adapter.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, rig.retarget_definition_case, all(M, retarget_map, all(Q, pose,
        holds(M == result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)))
              and Q == result.ok(retarget.retarget_pose(M, pose(P))))
        => all(S, id(bone),
             holds(map.has(bones(M), S))
             => holds(f64.bits_list(rig.bone_pose_components(pose.entry(Q, map.get(bones(M), S))))
                      == f64.bits_list(rig.bone_pose_components(clip.retargeted_key(clip.one_key_from_pose(pose(P)), M, map.get(bones(M), S))))))))).
evidence := sampled(gen.RetargetDefinitionCase, 10000).
```

#### AC-RIG-051.6 — World rotation is preserved for unequal rest rotations

- **Criterion:** For 10,000 random pairs of skeletons with the same bone tree (every source bone mapped to the destination bone with the same parent key), with rest rotations that differ per bone, and with random unit pose rotations on every bone, the evaluated destination world rotation of each bone after `retarget_pose` (transform-fk.md §5, E1 to E5, world rotation `R_dst(parent) ⊗ R_rest_dst(b) ⊗ r_d`) equals the evaluated source world rotation of its pair, with `canon` applied to both quaternions before comparison, within 1e-12 on each component, in 100% of cases. The source rotation is the stored value, as in §2.1.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(P, rig.retarget_same_tree_case, all(M, retarget_map, all(Q, pose,
        holds(M == result.ok(retarget.map_new(source(P), source_node(P), destination(P), destination_node(P)))
              and Q == result.ok(retarget.retarget_pose(M, pose(P))))
        => all(S, id(bone),
             holds(map.has(bones(M), S))
             => holds(quat.max_component_diff(retarget.canon(rig.evaluated_world_rotation(destination(P), Q, map.get(bones(M), S))),
                                              retarget.canon(rig.evaluated_world_rotation(source(P), pose(P), S))) =< 1.0e-12))))).
evidence := sampled(gen.RetargetSameTreeCase, 10000).
```

## 3. Gait specification

### 3.1 Types

#### type:GaitSpec — Parameters of a procedural gait

- **Owner:** RIG

```rust
/// All lengths in metres, all times in simulation steps (contracts §7.1: simulation time is
/// step_index / step_rate). No wall clock is read.
#[derive(Clone, Debug, PartialEq)]
pub struct GaitSpec {
    pub preset: GaitPreset,
    pub legs: Vec<LegPhase>,         // len RIG_GAIT_MIN_LEGS..=RIG_GAIT_MAX_LEGS; chains of the skeleton
    pub cycle_steps: u32,            // in [RIG_GAIT_CYCLE_STEPS_MIN, RIG_GAIT_CYCLE_STEPS_MAX], a multiple of 4 (§3.3)
    pub step_rate: u32,              // steps per second, in [1, 1000]
    pub stride: f64,                 // metres of body travel per cycle, in (0, 10]
    pub step_height: f64,            // metres of foot lift at mid-swing, in [0, 1]
    pub duty: f64,                   // stance fraction of the cycle, in (0, 1)
    pub bob: f64,                    // metres of body dip, in [0, 1]
    pub heading: Vec3,               // unit, y = 0, skeleton space
    pub step_threshold: f64,         // metres in [1e-6, 10]; overridden per leg by its contact point threshold
}

#[derive(Clone, Debug, PartialEq)]
pub struct LegPhase {
    pub chain: RigName,              // a chain of the skeleton whose last link is the foot
    pub phase: f64,                  // in [0, 1)
    pub rest_offset: Vec3,           // finite, skeleton space: the chain's end effector at Pose::rest() (section 3.2)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GaitPreset { Walk, Trot, Custom }
```

### 3.2 Presets

`Walk` and `Trot` assign phases from the legs' order and fix `duty` (table below). A `Walk` or `Trot` spec whose
stored `phase` or `duty` differs from the table is refused with `preset_mismatch` (section 3.3), so each quantity has
one value. `Custom` uses `phase` and `duty` as given.

| Preset | Phase of leg `i` (in `legs` order, `N` legs) | Duty |
|---|---|---|
| `Walk` | `i / N` | 0.75 |
| `Trot` | `N` even; legs are listed as consecutive pairs `(2p, 2p+1)` that move together; both legs of pair `p` have phase `p / (N/2)` | 0.5 |
| `Custom` | as given | as given |

`Trot` with odd `N` is rejected with `err:pose.gait_invalid` (`details.rule = "trot_pairs"`).

**Field sources.** `legs[i].rest_offset` is the skeleton-space end effector of `legs[i].chain` at `Pose::rest()`:
the point `p_world(end) + length(end) · (q_world(end) · X)` of ik.md section 4.7 (`X` is the bone-local +X axis), read
from the `Evaluation` that `qry:rig.evaluate` returns for `Pose::rest()`. The caller computes it and supplies it; the
gait query never derives it. Because the root rest head is the node origin (rule V13), `body(0) = 0` puts the body root
at the skeleton origin, so `T_i(0) = rest_offset_i` holds at rest. `GaitSpec` has no optional fields: every field of
section 3.1 is supplied.

### 3.3 Validation

| Field | Rule | `details.rule` |
|---|---|---|
| `legs` | length in `[2, 8]` | `leg_count` |
| `legs[i].chain` | in the skeleton (a chain that is not is `err:ik.chain_not_found`, commands.md `qry:pose.locomotion` row 3), last link a foot (`leg_chain`) | `leg_chain` |
| `legs[i].phase` | in `[0, 1)` | `phase_range` |
| `legs[i].rest_offset` | finite components | `rest_offset_finite` |
| `cycle_steps` | in `[8, 65536]` | `cycle_range` |
| `cycle_steps` | a multiple of 4 (so that `φ = 1/4` and `φ = 3/4` are samples of §4.1, and the bob bounds of §4.2 are reached) | `cycle_multiple` |
| `step_rate` | in `[1, 1000]` | `step_rate_range` |
| `stride` | in `(0, 10]` | `stride_range` |
| `step_height` | in `[0, 1]` | `step_height_range` |
| `duty` | in `(0, 1)` | `duty_range` |
| `bob` | in `[0, 1]` | `bob_range` |
| `heading` | finite, `y = 0` exactly, `| |heading| − 1 | ≤ GEO_EPS_UNIT` | `heading_y`, `heading_not_unit` |
| `step_threshold` | in `[1e-6, 10]` | `threshold_range` |
| `preset = Trot` | number of legs even | `trot_pairs` |
| `preset` is `Walk` or `Trot` | each `legs[i].phase` equals the section 3.2 phase of leg `i` (`i / N` for Walk; `p / (N/2)` for both legs of pair `p` for Trot), and `duty` equals the section 3.2 duty; equality is exact on `f64` | `preset_mismatch` |

All failures return `err:pose.gait_invalid`. The step argument of `qry:pose.locomotion` must be below
`RIG_GAIT_MAX_STEP` (rule `step_too_large`).

```noema gait.validate
def gait.preset_phase :: preset -> u64 -> u64 -> f64.
gait.preset_phase(Walk(), I, N) := f64.of_int(I) / f64.of_int(N).
gait.preset_phase(Trot(), I, N) := f64.of_int(I / 2) / f64.of_int(N / 2).

def gait.preset_duty :: preset -> f64.
gait.preset_duty(Walk()) := 0.75.
gait.preset_duty(Trot()) := 0.5.

def gait.validate :: gait_spec -> result(gait_spec, str).
gait.validate(Spec) :=
    (   array.len(legs(Spec)) < 2 or array.len(legs(Spec)) > 8 -> Err("leg_count")
    ;   array.any(gait.phase_outside, legs(Spec)) -> Err("phase_range")
    ;   array.any(gait.offset_not_finite, legs(Spec)) -> Err("rest_offset_finite")
    ;   cycle_steps(Spec) < 8 or cycle_steps(Spec) > 65536 -> Err("cycle_range")
    ;   cycle_steps(Spec) rem 4 \== 0 -> Err("cycle_multiple")
    ;   step_rate(Spec) < 1 or step_rate(Spec) > 1000 -> Err("step_rate_range")
    ;   (\+ (stride(Spec) > 0 and stride(Spec) =< 10)) -> Err("stride_range")
    ;   (\+ (step_height(Spec) >= 0 and step_height(Spec) =< 1)) -> Err("step_height_range")
    ;   (\+ (duty(Spec) > 0 and duty(Spec) < 1)) -> Err("duty_range")
    ;   (\+ (bob(Spec) >= 0 and bob(Spec) =< 1)) -> Err("bob_range")
    ;   y(heading(Spec)) \== 0 -> Err("heading_y")
    ;   (\+ math.abs(vec3.length(heading(Spec)) - 1) =< geo.eps_unit) -> Err("heading_not_unit")
    ;   (\+ (step_threshold(Spec) >= 1e-6 and step_threshold(Spec) =< 10)) -> Err("threshold_range")
    ;   preset(Spec) == Trot() and array.len(legs(Spec)) rem 2 \== 0 -> Err("trot_pairs")
    ;   gait.preset_mismatch(Spec) -> Err("preset_mismatch")
    ;   Ok(Spec) ).
```

The block restates the table of §3.3 in the order of that table (the order of the table of §5 is the same), skipping `leg_chain`, which needs the skeleton (it is row 4 of `qry:pose.locomotion`, and a chain absent from the skeleton is row 3). The comparisons are written as the accepted interval negated, so a non-finite scalar, which satisfies no interval, is refused with that rule of the scalar; `heading_not_unit` is written the same way (`| |heading| − 1 | ≤ GEO_EPS_UNIT` is the accepted form of §3.3), and the table of §5 is read the same way: a `heading_not_unit` refusal is the negation of the accepted interval, so a non-finite norm is refused, as the rule text of §5 states. `heading_y` is the exact test `y ≠ 0`. The preset phase of leg `i` is `i / N` for `Walk` and `p / (N / 2)` with `p = i / 2` (integer quotient) for `Trot`, each one `f64` division of exact integers, and `gait.preset_mismatch` is the exact `f64` equality of every leg phase and of the duty with those values (0.75 for `Walk`, 0.5 for `Trot`, the `f64` nearest the decimal). A `Custom` preset is never a mismatch.

## 4. Simulation of the gait

### 4.1 Clock

For step `n = 0, 1, 2, …` (simulation time `n / step_rate` seconds), the cycle phase is

```text
φ(n) = (n mod cycle_steps) / cycle_steps          // exact rational arithmetic on integers, then one f64 division
```

and the cycle index is `⌊n / cycle_steps⌋`. The body root advances linearly:

```text
body(n) = heading · stride · n / cycle_steps     // n / cycle_steps in f64
```

### 4.2 Body bob

The vertical body offset is two dips per cycle:

```text
bob(n) = −bob · (1 − cos(4π·φ(n))) / 2                 // in [−bob, 0]
```

The offset is applied to the root bone as its bone-local translation
`t_root = conj(R_rest(root)) · (body(n) + (0, bob(n), 0))`, with the root's pose rotation identity.

### 4.3 Leg state machine

Each leg `i` has a phase clock `φ_i(n) = frac(φ(n) − phase_i)`, a threshold `θ_i` (the threshold of the chain's contact
point when one exists, else `step_threshold`), and a target `T_i(n) = body(n) + rest_offset_i`. Its state is one of:

- **Stance**, with a `planted_i` point;
- **Swing**, with a kind (`Phase` or `Early`), a start point `P_s`, a start step `n_start`, and, for an early swing, its duration `D`.

**Duration.** `D = max(1, round_half_even((1 − duty) · cycle_steps))`. The minimum of one step is the rule that
removes the division by zero of an early swing whose duty is close to 1 (ADR-0562).

**Initial state at step 0.** `planted_i = T_i(0) = rest_offset_i` (because `body(0) = 0`), and the leg is in Stance.

**Step `n`, in this order:**

1. **Landing.** A leg in an early swing whose `n ≥ n_start + D` lands: it is in Stance with `planted_i = T_i(n)`.
   A leg in a phase swing whose `φ_i(n) < duty` lands the same way. (A phase swing is active while `φ_i(n) ∈ [duty, 1)`.)
2. **Start, for each leg in Stance**, the first rule that applies starts a swing; a leg in Swing starts nothing:
   - (a) **Phase start:** `φ_i(n) ∈ [duty, 1)` and (`n = 0` or `φ_i(n − 1) < duty`). The swing kind is `Phase`,
     `P_s = planted_i`, `n_start = n`.
   - (b) **Early start:** `|planted_i − T_i(n)| > θ_i`. The swing kind is `Early`, `P_s = planted_i`, `n_start = n`.
3. **Foot.** For a leg in Stance the foot is `planted_i`. For an early swing active at step `n` (`n_start ≤ n < n_start + D`),
   `s = (n − n_start) / D`. For a phase swing, `s = (φ_i(n) − duty) / (1 − duty)`.

**Overlap rules.** A swing starts only from Stance, so the swings of one leg never overlap. A phase start at a step `n`
with `n_start ≤ n < n_start + D` of an early swing does not happen; the early swing continues to its end, and the phase
window of that cycle is consumed by it. A phase window that opens at the landing step of an early swing is not covered
by this rule: the early swing is no longer active at that step, so the leg is in Stance at step 2 and clause (a) applies,
because `φ_i(n − 1) < duty` holds by the definition of the window's opening. Worked case: `duty` 0.75, `cycle_steps` 8,
leg phase 0, an early swing that starts at step 4 (`|planted − T(4)| > θ`) lands at step 6, where `φ(6) = 0.75` opens the
phase window. The swings are Early from step 4 (active at steps 4 and 5, landing at step 6) and Phase from step 6
(active at steps 6 and 7, landing at step 8, where `φ(8) = 0 < duty`), and no other swing.

**Swing trajectory.** With start point `P_s`, progress `s ∈ [0, 1)`, and target `T = T_i(n)`:

```text
h(s)    = s² · (3 − 2s)                               // smoothstep
x(s)    = P_s + (T − P_s) · h(s)
lift(s) = step_height · sin(π · s)                    // along the body's up axis (0, 1, 0)
foot(n) = x(s) + (0, lift(s), 0)
```

The foot position is the IK target of the leg's chain at step `n`. A swing lands on `T_i(n_land)`: the foot moves to the
target at the landing step, so a landed foot is planted at the point where it lands.

### 4.4 Output

For each step, the gait produces a `Pose` with:

- the root bone translation of §4.2 and identity rotation;
- for each leg chain, an `IkTargetState` with `position = foot(n)` (or `planted_i` in Stance), `enabled = true`,
  `weight = 1`, `orientation = None`, `pole = None`;
- no other entries.

The gait's state at step `n` is a pure function of the spec and `n`: the simulation runs from step 0 with the rules
above, and the state (planted points, modes, swing starts) is recomputed by that fixed procedure. The query
`qry:pose.locomotion` returns the pose for one requested step; to obtain step `n` it runs the procedure from step 0 to
`n` (no cache is read). The request is refused when `n ≥ RIG_GAIT_MAX_STEP` (ADR-0562), which bounds the work of
one query. The work is `O(n · L)` for `L` legs, with `n < 1 048 576` and `L ≤ 8`, so it is a bounded inline query
(rulings-r1 R2.8, ADR-0564); the refusal is made before any step is simulated, so a refused request costs nothing.

One call returns one step. A caller that needs several steps issues one `qry:pose.locomotion` per step.

### REQ-RIG-060 — The gait cycle has the phase offsets and duty of its preset

- **Statement:** The phase-swing windows of §4.3 follow the preset's phases and duty exactly, and the gait is periodic in the cycle when no early swing occurs.
- **Priority:** must

#### AC-RIG-060.1 — Swing counts per step

- **Criterion:** For a `Walk` spec with 4 legs and a `Trot` spec with 4 legs (presets of §3.2), with `step_threshold = 10` so that no early swing occurs, the number of legs in phase swing at each step is at most 1 for Walk and at most 2 for Trot, and the set of legs in phase swing at each step equals the set of legs `i` with `frac(φ(n) − phase_i) ≥ duty`, in 100% of steps over 10,000 random cycles.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, gait.walk_or_trot_four_leg_cycle_case, all(N, u64,
        holds(N < cycle_steps(spec(G)) and step_threshold(spec(G)) == 10.0 and array.len(legs(spec(G))) == 4)
        => ((holds(preset(spec(G)) == Walk())
             => holds(array.len(array.filter(gait.swinging_at(spec(G), N), legs(spec(G)))) =< 1))
            & (holds(preset(spec(G)) == Trot())
               => holds(array.len(array.filter(gait.swinging_at(spec(G), N), legs(spec(G)))) =< 2))
            & all(I, u64,
                holds(I < array.len(legs(spec(G))))
                => holds(gait.in_swing(gait.state_at(spec(G), array.at(legs(spec(G)), I), gait.leg_threshold(spec(G), array.at(legs(spec(G)), I)), N))
                         == (gait.leg_phase(spec(G), array.at(legs(spec(G)), I), N) >= duty(spec(G)))))))).
evidence := sampled(gen.WalkOrTrotFourLegCycle, 10000).
```

#### AC-RIG-060.2 — Periodicity in steady state

- **Criterion:** For 1,000 random gait specs without early swing, and for every step `n ≥ cycle_steps`, the pose at step `n + cycle_steps` differs from the pose at step `n` only in the root translation and in the `IkTargetState` positions of the legs, and every position and root translation differs by exactly `stride · heading`, within 1e-12, in 100% of cases. Steps below `cycle_steps` are excluded because the initial state of §4.3 is not yet a cycle state.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(G, gait.steady_state_case, all(N, u64, all(P0, pose, all(P1, pose,
        holds(N >= cycle_steps(gait(G))
              and P0 == result.ok(qry:pose.locomotion(asset(G), node(G), gait(G), N, state(G)))
              and P1 == result.ok(qry:pose.locomotion(asset(G), node(G), gait(G), N + cycle_steps(gait(G)), state(G))))
        => (holds(map.keys(bones(P1)) == map.keys(bones(P0)) and map.keys(ik(P1)) == map.keys(ik(P0)))
            & all(B, id(bone),
                holds(map.has(bones(P0), B))
                => holds(rotation(map.get(bones(P1), B)) == rotation(map.get(bones(P0), B))))
            & all(B, id(bone),
                holds(map.has(bones(P0), B) and B \== id(array.at(export_order(skeleton.of(state(G), asset(G), node(G))), 0)))
                => holds(translation(map.get(bones(P1), B)) == translation(map.get(bones(P0), B))))
            & holds(vec3.max_component_diff(
                        vec3.sub(translation(pose.entry(P1, id(array.at(export_order(skeleton.of(state(G), asset(G), node(G))), 0)))),
                                 translation(pose.entry(P0, id(array.at(export_order(skeleton.of(state(G), asset(G), node(G))), 0))))),
                        vec3.scale(stride(gait(G)), heading(gait(G)))) =< 1.0e-12)
            & all(K, rig_name,
                holds(map.has(ik(P0), K))
                => holds(vec3.max_component_diff(
                             vec3.sub(position(map.get(ik(P1), K)), position(map.get(ik(P0), K))),
                             vec3.scale(stride(gait(G)), heading(gait(G)))) =< 1.0e-12
                         and ik.with_position(map.get(ik(P1), K), position(map.get(ik(P0), K))) == map.get(ik(P0), K)))))))).
evidence := sampled(gen.GaitSteadyStateCase, 1000).
```

### REQ-RIG-061 — A foot that drifts past its threshold starts a step

- **Statement:** A leg in stance whose planted foot lies more than its threshold from its target starts an early swing at that step, as §4.3 defines, and every early swing lasts exactly its duration `D`.
- **Priority:** must

#### AC-RIG-061.1 — Trigger and duration

- **Criterion:** For 10,000 random gait runs, every step at which a stance leg's distance to its target exceeds its threshold, and at which no phase start applies, is a step at which that leg is in swing with kind `Early` at the same step, in 100% of cases; and every early swing is active for exactly `D` steps, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, gait.run_case, all(I, u64, all(N, u64, all(Pl, vec3,
        holds(I < array.len(legs(spec(G))) and N < steps(G)
              and gait.land(spec(G), array.at(legs(spec(G)), I), N, gait.state_before_step(spec(G), array.at(legs(spec(G)), I), N))
                  == Stance(Pl)
              and vec3.length(vec3.sub(Pl, gait.target(spec(G), array.at(legs(spec(G)), I), N))) > gait.leg_threshold(spec(G), array.at(legs(spec(G)), I))
              and (\+ (gait.in_window(spec(G), gait.leg_phase(spec(G), array.at(legs(spec(G)), I), N))
                       and (N == 0 or gait.leg_phase(spec(G), array.at(legs(spec(G)), I), N - 1) < duty(spec(G))))))
        => holds(gait.state_at(spec(G), array.at(legs(spec(G)), I), gait.leg_threshold(spec(G), array.at(legs(spec(G)), I)), N)
                 == Swing(Early(), Pl, N))))))
    & all(G, gait.run_case, all(I, u64, all(N0, u64, all(Pl, vec3,
        holds(I < array.len(legs(spec(G))) and N0 + gait.duration(duty(spec(G)), cycle_steps(spec(G))) =< steps(G)
              and gait.state_at(spec(G), array.at(legs(spec(G)), I), gait.leg_threshold(spec(G), array.at(legs(spec(G)), I)), N0) == Swing(Early(), Pl, N0))
        => (all(K, u64,
              holds(K < gait.duration(duty(spec(G)), cycle_steps(spec(G))))
              => holds(gait.state_at(spec(G), array.at(legs(spec(G)), I), gait.leg_threshold(spec(G), array.at(legs(spec(G)), I)), N0 + K) == Swing(Early(), Pl, N0)))
            & holds(gait.state_at(spec(G), array.at(legs(spec(G)), I), gait.leg_threshold(spec(G), array.at(legs(spec(G)), I)), N0 + gait.duration(duty(spec(G)), cycle_steps(spec(G))))
                    \== Swing(Early(), Pl, N0))))))).
evidence := [sampled(gen.GaitRun, 10000), sampled(gen.GaitRun, 10000)].
```

#### AC-RIG-061.2 — Exhaustive initial phases and overlaps

- **Criterion:** For every combination of `duty` in `{0.05, 0.5, 0.95, 0.999}`, `cycle_steps` in `{8, 9, 16}`, leg phases taken from a grid of 8 values in `[0, 1)`, and `step_threshold` in `{1e-6, 0.5, 10}`, the procedure of §4.3 never divides by zero, never starts a swing from Swing, and each leg is in exactly one state at each step, in 100% of the combinations over 1,000 steps each. The worked case of §4.3 (duty 0.75, `cycle_steps` 8, leg phase 0, `θ` below `|planted − T(4)|`) has exactly the swings Early from step 4 to landing at step 6 and Phase from step 6 to landing at step 8, in 100% of runs.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(D, gait.duty_choice, all(C, gait.cycle_choice, all(P, gait.phase_grid_choice, all(TH, gait.threshold_choice, all(N, u64,
        holds(N < 1000)
        => (holds(gait.duration(D, C) >= 1 and (1.0 - D) > 0.0 and C >= 1)
            & holds(gait.is_stance(gait.state_at(gait.single_leg_spec(D, C, P, TH), gait.the_leg(P), TH, N))
                    \== gait.is_swing(gait.state_at(gait.single_leg_spec(D, C, P, TH), gait.the_leg(P), TH, N)))
            & holds((\+ (gait.is_swing(gait.state_at(gait.single_leg_spec(D, C, P, TH), gait.the_leg(P), TH, N))
                       and gait.swing_start(gait.state_at(gait.single_leg_spec(D, C, P, TH), gait.the_leg(P), TH, N)) == N))
                   or gait.is_stance(gait.land(gait.single_leg_spec(D, C, P, TH), gait.the_leg(P), N,
                                               gait.state_before_step(gait.single_leg_spec(D, C, P, TH), gait.the_leg(P), N))))))))))
    & all(S, gait.worked_case_spec, all(Th, f64,
        holds(vec3.length(vec3.sub(rest_offset(gait.the_leg(0.0)), gait.target(S, gait.the_leg(0.0), 3))) =< Th
              and Th < vec3.length(vec3.sub(rest_offset(gait.the_leg(0.0)), gait.target(S, gait.the_leg(0.0), 4))))
        => holds(gait.state_at(S, gait.the_leg(0.0), Th, 3) == Stance(rest_offset(gait.the_leg(0.0)))
                 and gait.state_at(S, gait.the_leg(0.0), Th, 4) == Swing(Early(), rest_offset(gait.the_leg(0.0)), 4)
                 and gait.state_at(S, gait.the_leg(0.0), Th, 5) == Swing(Early(), rest_offset(gait.the_leg(0.0)), 4)
                 and gait.state_at(S, gait.the_leg(0.0), Th, 6) == Swing(Phase(), gait.target(S, gait.the_leg(0.0), 6), 6)
                 and gait.state_at(S, gait.the_leg(0.0), Th, 7) == Swing(Phase(), gait.target(S, gait.the_leg(0.0), 6), 6)
                 and gait.state_at(S, gait.the_leg(0.0), Th, 8) == Stance(gait.target(S, gait.the_leg(0.0), 8))))).
evidence := [exhaustive, universal].
```

### REQ-RIG-062 — Body bob is bounded and has two dips per cycle

- **Statement:** The vertical body offset of §4.2 lies in `[−bob, 0]`, reaches both bounds within each cycle, and has two equal minima per cycle. The reach of `−bob` needs `φ = 1/4` and `φ = 3/4` among the samples of §4.1, which holds for every accepted cycle length because §3.3 admits only multiples of 4.
- **Priority:** should

#### AC-RIG-062.1 — Bounds and count

- **Criterion:** For 1,000 random gait specs whose `cycle_steps` is drawn from the multiples of 4 in `[8, 65536]` and whose `bob` lies in `(0, 1]` (at `bob = 0` the offset is constantly 0 and has no local minimum), over one cycle the minimum of `bob(n)` equals `−bob` and the maximum equals 0, within 1e-12, and the count of local minima equals 2 in 100% of cases. Because `φ(n) = 1/4` is sampled exactly (`n = cycle_steps / 4`, an exact `f64` value), the minimum is exact in every case.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```noema gait.clock
def gait.phase :: u64 -> u64 -> f64.
gait.phase(N, Cycle) := f64.of_int(N rem Cycle) / f64.of_int(Cycle).

def gait.bob :: f64 -> f64 -> f64.
gait.bob(Bob, Phi) := -Bob * (1 - math.cos(4 * math.pi * Phi)) / 2.

def gait.duration :: f64 -> u64 -> u64.
gait.duration(Duty, Cycle) := math.max(1, math.round_half_even((1 - Duty) * f64.of_int(Cycle))).

def gait.smoothstep :: f64 -> f64.
gait.smoothstep(S) := S * S * (3 - 2 * S).

def gait.swing_foot :: vec3 -> vec3 -> f64 -> f64 -> vec3.
gait.swing_foot(Ps, T, S, StepHeight) :=
    H is gait.smoothstep(S),
    X is vec3.add(Ps, vec3.scale(H, vec3.sub(T, Ps))),
    vec3.add(X, Vec3(0, StepHeight * math.sin(math.pi * S), 0)).
```

The block restates §4.1 to §4.3 where the text fixes the order of the operations. `φ(n)` is the exact integer `n mod cycle_steps` converted to `f64` and divided once by `cycle_steps` as `f64` (the text: "exact rational arithmetic on integers, then one `f64` division"). `bob(n) = −bob · (1 − cos(4π · φ)) / 2` is read left to right: `((−bob) · (1 − cos((4 · π) · φ))) / 2`. `D = max(1, round_half_even((1 − duty) · cycle_steps))`, the product taken in `f64`. The swing trajectory is `h(s) = (s · s) · (3 − 2 · s)`, `x(s) = P_s + (T − P_s) · h(s)` and `foot = x(s) + (0, step_height · sin(π · s), 0)`.

The body position is `gait.body(Spec, N) = (heading · stride) · (n / cycle_steps)`, in the block `gait.legs` below: the quotient `n / cycle_steps` is one `f64` division, and the vector `heading · stride` is multiplied by it. The fractional part `gait.frac(X) = X − floor(X)` is returned as `0` when that result is `1` (the subtraction gives `1` for a small negative `X`), so `φ_i(n)` lies in `[0, 1)`; `math.floor(X)` is the largest integer not above `X`, an exact `f64`.

```noema gait.legs
def gait.body :: gait_spec -> u64 -> vec3.
gait.body(Spec, N) :=
    vec3.scale(f64.of_int(N) / f64.of_int(cycle_steps(Spec)), vec3.scale(stride(Spec), heading(Spec))).

def gait.frac :: f64 -> f64.
gait.frac(X) :=
    F is X - math.floor(X),
    ( F == 1 -> 0 ; F ).

def gait.target :: gait_spec -> leg -> u64 -> vec3.
gait.target(Spec, Leg, N) := vec3.add(gait.body(Spec, N), rest_offset(Leg)).

def gait.leg_phase :: gait_spec -> leg -> u64 -> f64.
gait.leg_phase(Spec, Leg, N) :=
    gait.frac(gait.phase(N, cycle_steps(Spec)) - phase(Leg)).

def gait.in_window :: gait_spec -> f64 -> bool.
gait.in_window(Spec, Phi) := Phi >= duty(Spec) and Phi < 1.

def gait.land :: gait_spec -> leg -> u64 -> leg_state -> leg_state.
gait.land(Spec, Leg, N, St) :=
    case(St, [Stance(_) => St,
              Swing(Early(), Ps, NStart) =>
                  ( N >= NStart + gait.duration(duty(Spec), cycle_steps(Spec)) -> Stance(gait.target(Spec, Leg, N))
                  ; St ),
              Swing(Phase(), Ps, NStart) =>
                  ( gait.leg_phase(Spec, Leg, N) < duty(Spec) -> Stance(gait.target(Spec, Leg, N))
                  ; St )]).

def gait.start :: gait_spec -> leg -> f64 -> u64 -> leg_state -> leg_state.
gait.start(Spec, Leg, Theta, N, St) :=
    case(St, [Swing(_, _, _) => St,
              Stance(Planted) =>
                  ( gait.in_window(Spec, gait.leg_phase(Spec, Leg, N))
                    and (N == 0 or gait.leg_phase(Spec, Leg, N - 1) < duty(Spec)) -> Swing(Phase(), Planted, N)
                  ; vec3.length(vec3.sub(Planted, gait.target(Spec, Leg, N))) > Theta -> Swing(Early(), Planted, N)
                  ; St )]).

def gait.advance :: gait_spec -> leg -> f64 -> u64 -> leg_state -> leg_state.
gait.advance(Spec, Leg, Theta, N, St) := gait.start(Spec, Leg, Theta, N, gait.land(Spec, Leg, N, St)).

def gait.foot :: gait_spec -> leg -> u64 -> leg_state -> vec3.
gait.foot(Spec, Leg, N, Stance(Planted)) := Planted.
gait.foot(Spec, Leg, N, Swing(Early(), Ps, NStart)) :=
    gait.swing_foot(Ps, gait.target(Spec, Leg, N),
                    f64.of_int(N - NStart) / f64.of_int(gait.duration(duty(Spec), cycle_steps(Spec))),
                    step_height(Spec)).
gait.foot(Spec, Leg, N, Swing(Phase(), Ps, NStart)) :=
    gait.swing_foot(Ps, gait.target(Spec, Leg, N),
                    (gait.leg_phase(Spec, Leg, N) - duty(Spec)) / (1 - duty(Spec)),
                    step_height(Spec)).
```

The block restates the leg state machine of §4.3 for one leg at step `n`, in the order the text gives: landing first (an early swing lands when `n ≥ n_start + D`, a phase swing when `φ_i(n) < duty`, both planting the foot at `T_i(n)`), then the start rules for a leg in stance, the phase start (a) before the early start (b), then the foot. The phase start needs `φ_i(n) ∈ [duty, 1)` and either `n = 0` or `φ_i(n − 1) < duty`; the early start needs `|planted − T_i(n)| > θ_i`, with `θ_i` the threshold of the leg (the contact point's threshold or `step_threshold`). The progress of an early swing is `(n − n_start) / D` and of a phase swing `(φ_i(n) − duty) / (1 − duty)`, one `f64` division each. A swing never starts from a swing, because `gait.start` leaves a leg in `Swing` unchanged, and the initial state at step 0 is `Stance(rest_offset_i)`. The overlap rules and the worked case of §4.3 are consequences of these clauses and are not restated.

```formal
statement := all(G, gait.cycle_multiple_of_4_case,
        holds(cycle_steps(spec(G)) rem 4 == 0 and cycle_steps(spec(G)) >= 8 and cycle_steps(spec(G)) =< 65536
              and bob(spec(G)) > 0.0 and bob(spec(G)) =< 1.0)
        => holds(f64.abs(array.fold1(array.map(gait.bob_sample(bob(spec(G)), cycle_steps(spec(G))), array.range(0, cycle_steps(spec(G)))), math.min)
                         - (0.0 - bob(spec(G)))) =< 1.0e-12
                 and f64.abs(array.fold1(array.map(gait.bob_sample(bob(spec(G)), cycle_steps(spec(G))), array.range(0, cycle_steps(spec(G)))), math.max) - 0.0) =< 1.0e-12
                 and array.len(array.filter(gait.is_local_min(bob(spec(G)), cycle_steps(spec(G))), array.range(0, cycle_steps(spec(G))))) == 2)).
evidence := sampled(gen.GaitSpecCycleMultipleOf4, 1000).
```

### 4.5 Keying a pose into a clip

`cmd:anim.key_pose` writes `PoseEntry` values whose `ChannelTarget` and `ChannelValue` ANI defines
(animation/model.md, animation/anim-commands.md). RIG defines the correspondence from the fields of a `Pose` to those
targets. No command or query converts a `Pose` into entries: the caller that issues `cmd:anim.key_pose` (an agent, the
CLI or a test harness) performs the conversion and chooses the clip's `Channel` ids. The rules are:

| Pose field | `ChannelTarget` | `ChannelValue` | Entry written when |
|---|---|---|---|
| `bones[b].translation` (Vec3, bone-local rest frame) | `BoneTransform { bone: b, part: Translation }` | `Vec3`, same value | `b` has a `BonePose` and the clip has that channel |
| `bones[b].rotation` (unit Quat) | `BoneTransform { bone: b, part: Rotation }` | `Quat`, same value | `b` has a `BonePose` and the clip has that channel |
| `ik[c].position` (Vec3, skeleton space, metres) | `IkTarget { chain: c, part: Position }` | `Vec3`, same value | `c` is enabled and the clip has that channel |
| `ik[c].weight` (f64 in `[0, 1]`) | `IkTarget { chain: c, part: Weight }` | `Scalar`, same value | `c` is enabled and the clip has that channel |

- A channel the clip lacks receives no entry. The entry list is a function of the pose and of the channel ids the caller
  chose.
- `IkTargetState::orientation` and `IkTargetState::pole` have no `ChannelTarget` and are never keyed.
- Values are copied without scaling, reframing or rounding. The rules of `anim.key_pose` (animation/drivers.md section 4)
  then apply unchanged.
- The gait pose of section 4.4 yields the root `Translation` entry and, for each leg chain, a `Position` and a `Weight`
  entry when the clip has those channels.
- Worked count: a clip holding only the four leg `IkTarget` `Position` channels receives exactly four entries per gait pose (one per leg
  chain), and no root `Translation` or `Weight` entry, because the clip lacks those channels. A caller that adds the root
  `Translation` channel and the four `Weight` channels receives nine entries per pose.

### REQ-RIG-064 — A pose keys into a clip through one fixed correspondence

- **Statement:** The table of section 4.5 is the only correspondence between the fields of a `Pose` and the channel
  values of `cmd:anim.key_pose`. Values are copied unchanged, and no field outside the table is keyed.
- **Priority:** must

#### AC-RIG-064.1 — The correspondence is exact

- **Criterion:** For 10,000 random poses (bone entries; IK states with enabled and disabled chains; orientations and poles
  present or absent) and clips holding a channel for every target of the pose, the entries of the table of section 4.5
  contain one translation and one rotation entry per bone entry, and one position and one weight entry per enabled chain,
  and nothing else; each value equals its pose field bit for bit, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.pose_clip_case,
        holds(array.len(pose.key_entries(pose(C), clip(C)))
              == 2 * map.len(bones(pose(C))) + 2 * array.len(array.filter(ik.state_enabled, map.values(ik(pose(C))))))
        & all(B, id(bone),
            holds(map.has(bones(pose(C)), B))
            => holds(array.any(pose.key_entries(pose(C), clip(C)), Same(PoseEntry(BoneTransform(B, Translation()), Vec3Value(translation(map.get(bones(pose(C)), B))))))
                     and array.any(pose.key_entries(pose(C), clip(C)), Same(PoseEntry(BoneTransform(B, Rotation()), QuatValue(rotation(map.get(bones(pose(C)), B))))))))
        & all(K, rig_name,
            holds(map.has(ik(pose(C)), K) and enabled(map.get(ik(pose(C)), K)))
            => holds(array.any(pose.key_entries(pose(C), clip(C)), Same(PoseEntry(IkTarget(K, Position()), Vec3Value(position(map.get(ik(pose(C)), K))))))
                     and array.any(pose.key_entries(pose(C), clip(C)), Same(PoseEntry(IkTarget(K, Weight()), ScalarValue(weight(map.get(ik(pose(C)), K))))))))).
evidence := sampled(gen.PoseClipCase, 10000).
```

## 5. Errors of locomotion

Every failure is `err:pose.gait_invalid` with the `details.rule` below. The rules of §3.3 are checked in table order,
and the first failing rule is reported.

| `details.rule` | Condition |
|---|---|
| `leg_count` | `legs` has fewer than 2 or more than 8 entries |
| `leg_chain` | a `legs[i].chain` is in the skeleton and its last link is not a foot (a chain that is not in the skeleton is `err:ik.chain_not_found`, not a rule of this table; commands.md `qry:pose.locomotion` rows 3 and 4) |
| `phase_range` | a `legs[i].phase` is outside `[0, 1)` |
| `rest_offset_finite` | a component of a `legs[i].rest_offset` is not finite |
| `cycle_range` | `cycle_steps` is outside `[8, 65536]` |
| `step_rate_range` | `step_rate` is outside `[1, 1000]` |
| `stride_range` | `stride` is outside `(0, 10]` |
| `step_height_range` | `step_height` is outside `[0, 1]` |
| `duty_range` | `duty` is outside `(0, 1)` |
| `bob_range` | `bob` is outside `[0, 1]` |
| `heading_y` | `heading.y` is not exactly 0 |
| `heading_not_unit` | `|heading| − 1` exceeds `GEO_EPS_UNIT` in magnitude, or is not finite |
| `threshold_range` | `step_threshold` is outside `[1e-6, 10]` |
| `trot_pairs` | `preset = Trot` and the number of legs is odd |
| `preset_mismatch` | `preset` is `Walk` or `Trot` and a leg phase or the duty differs from section 3.2 |
| `step_too_large` | the requested step is at or above `RIG_GAIT_MAX_STEP` (qry:pose.locomotion only) |

### REQ-RIG-063 — Gait parameters and the requested step are validated before any simulation

- **Statement:** A gait spec and a step are accepted exactly when they satisfy §3.3 and §5, and a refused request performs no simulation step. Every rule of the table of §5 is reported with its own name.
- **Priority:** must

#### AC-RIG-063.1 — Structural rules

- **Criterion:** For 10,000 generated gait specs per rule of `leg_count`, `leg_chain` (a chain of the skeleton whose last link is not a foot), `phase_range`, `rest_offset_finite` and `trot_pairs` (each with exactly one violated field, the others valid), the spec is refused with `err:pose.gait_invalid` and that rule; for 10,000 generated gait specs that name a chain absent from the skeleton, the query returns `err:ik.chain_not_found`; and a spec with all rules satisfied is accepted, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, gait.rule_violation_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)) and violated_rule(C) == "leg_count")
        => holds(R == Err("pose.gait_invalid") and err.detail(R, "rule") == "leg_count")))
    & all(C, gait.rule_violation_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)) and violated_rule(C) == "leg_chain")
        => holds(R == Err("pose.gait_invalid") and err.detail(R, "rule") == "leg_chain")))
    & all(C, gait.rule_violation_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)) and violated_rule(C) == "phase_range")
        => holds(R == Err("pose.gait_invalid") and err.detail(R, "rule") == "phase_range")))
    & all(C, gait.rule_violation_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)) and violated_rule(C) == "rest_offset_finite")
        => holds(R == Err("pose.gait_invalid") and err.detail(R, "rule") == "rest_offset_finite")))
    & all(C, gait.rule_violation_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)) and violated_rule(C) == "trot_pairs")
        => holds(R == Err("pose.gait_invalid") and err.detail(R, "rule") == "trot_pairs")))
    & all(C, gait.missing_chain_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)))
        => holds(R == Err("ik.chain_not_found"))))
    & all(C, gait.valid_case, all(R, qry_result,
        holds(R == qry:pose.locomotion(asset(C), node(C), gait(C), step(C), state(C)))
        => holds(R \== Err("pose.gait_invalid")))).
evidence := [sampled(gen.GaitViolatedLegCount, 10000), sampled(gen.GaitViolatedLegChain, 10000), sampled(gen.GaitViolatedPhaseRange, 10000), sampled(gen.GaitViolatedRestOffset, 10000), sampled(gen.GaitViolatedTrotPairs, 10000), sampled(gen.GaitMissingLegChain, 10000), sampled(gen.GaitValid, 10000)].
```

#### AC-RIG-063.2 — Step bound and cost

- **Criterion:** For every step `n` in `{RIG_GAIT_MAX_STEP − 1, RIG_GAIT_MAX_STEP}` and for 1,000 random valid gait specs, `qry:pose.locomotion` accepts `RIG_GAIT_MAX_STEP − 1` and refuses `RIG_GAIT_MAX_STEP` with `err:pose.gait_invalid` (`rule = "step_too_large"`), and the refusal is returned before any step is simulated (the step counter of the instrumented procedure is zero), in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, gait.valid_case, all(R1, qry_result, all(R2, qry_result,
        holds(R1 == qry:pose.locomotion(asset(C), node(C), gait(C), limit.rig_gait_max_step - 1, state(C))
              and R2 == qry:pose.locomotion(asset(C), node(C), gait(C), limit.rig_gait_max_step, state(C)))
        => holds(result.is_ok(R1)
                 and R2 == Err("pose.gait_invalid")
                 and err.detail(R2, "rule") == "step_too_large"
                 and gait.simulated_steps(gait(C), limit.rig_gait_max_step) == 0)))).
evidence := sampled(gen.ValidGaitCase, 1000).
```

#### AC-RIG-063.3 — Scalar ranges

- **Criterion:** For 100,000 generated gait specs with each scalar field drawn uniformly from the range of two times its valid interval (`cycle_steps` drawn from the integers of that range, so that half of the draws are not multiples of 4), the spec is accepted exactly when `cycle_steps`, `step_rate`, `stride`, `step_height`, `duty`, `bob` and `step_threshold` each lie in the interval of §3.3 and `cycle_steps` is a multiple of 4, and the reported rule is the first failing one in table order, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(G, gait_spec,
        holds(gait.validate(G)
              == ( (cycle_steps(G) < 8 or cycle_steps(G) > 65536) -> Err("cycle_range")
                 ; cycle_steps(G) rem 4 \== 0 -> Err("cycle_multiple")
                 ; (step_rate(G) < 1 or step_rate(G) > 1000) -> Err("step_rate_range")
                 ; (\+ (stride(G) > 0.0 and stride(G) =< 10.0)) -> Err("stride_range")
                 ; (\+ (step_height(G) >= 0.0 and step_height(G) =< 1.0)) -> Err("step_height_range")
                 ; (\+ (duty(G) > 0.0 and duty(G) < 1.0)) -> Err("duty_range")
                 ; (\+ (bob(G) >= 0.0 and bob(G) =< 1.0)) -> Err("bob_range")
                 ; (\+ (step_threshold(G) >= 1.0e-6 and step_threshold(G) =< 10.0)) -> Err("threshold_range")
                 ; Ok(G) ))).
evidence := sampled(gen.GaitSpecTwiceInterval, 100000).
```

#### AC-RIG-063.4 — Heading

- **Criterion:** For 100,000 generated headings, the spec is refused with `heading_y` when `y ≠ 0` exactly, and with `heading_not_unit` when `y = 0` and `| |heading| − 1 | > 1e-12`; the `heading` of a spec with `y = 0` and a unit norm within `1e-12` is accepted, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, vec3,
        (holds(y(H) \== 0.0)
         => holds(gait.validate(gait.spec_with_heading(H)) == Err("heading_y")))
        & (holds(y(H) == 0.0 and f64.abs(vec3.length(H) - 1.0) > 1.0e-12)
           => holds(gait.validate(gait.spec_with_heading(H)) == Err("heading_not_unit")))
        & (holds(y(H) == 0.0 and f64.abs(vec3.length(H) - 1.0) =< 1.0e-12)
           => holds(result.is_ok(gait.validate(gait.spec_with_heading(H)))))).
evidence := sampled(gen.Heading, 100000).
```

#### AC-RIG-063.5 — Preset phases and duty are stored exactly

- **Criterion:** For 10,000 generated `Walk` specs with 2 to 8 legs and 10,000 generated `Trot` specs with 2, 4, 6 or 8 legs, the spec whose leg phases and duty are the section 3.2 values is accepted. The same spec with exactly one leg phase replaced by another value in `[0, 1)`, or with `duty` replaced by another value in `(0, 1)`, is refused with `err:pose.gait_invalid` and `rule = "preset_mismatch"`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, gait.walk_spec,
        holds(preset(S) == Walk() and array.len(legs(S)) >= 2 and array.len(legs(S)) =< 8 and (\+ gait.preset_mismatch(S)))
        => holds(gait.validate(S) == Ok(S)))
    & all(S, gait.trot_spec,
        holds(preset(S) == Trot() and (array.len(legs(S)) == 2 or array.len(legs(S)) == 4 or array.len(legs(S)) == 6 or array.len(legs(S)) == 8)
              and (\+ gait.preset_mismatch(S)))
        => holds(gait.validate(S) == Ok(S)))
    & all(C, gait.preset_phase_replacement_case,
        holds(0.0 =< value(C) and value(C) < 1.0
              and value(C) \== phase(array.at(legs(spec(C)), index(C))))
        => holds(gait.validate(gait.with_leg_phase(spec(C), index(C), value(C))) == Err("preset_mismatch")))
    & all(C, gait.preset_duty_replacement_case,
        holds(0.0 < value(C) and value(C) < 1.0 and value(C) \== duty(spec(C)))
        => holds(gait.validate(gait.with_duty(spec(C), value(C))) == Err("preset_mismatch"))).
evidence := [sampled(gen.WalkSpec, 10000), sampled(gen.TrotSpec, 10000), sampled(gen.PresetPhaseReplacementCase, 10000), sampled(gen.PresetDutyReplacementCase, 10000)].
```

## 6. Edge cases

| Case | Behaviour |
|---|---|
| `duty` close to 1 | The phase window is shorter than one step for most legs, and an early swing lasts `D ≥ 1` steps. Accepted; AC-RIG-061.2. |
| Two legs with equal phase | Both legs swing together; accepted. |
| Target farther than `step_threshold` at step 0 | Cannot occur: the planted point at step 0 is the rest target `T_i(0)` (§4.3). |
| Early swing that runs into the phase window of its leg | The early swing continues, and the phase start of that window does not happen (§4.3, overlap rules). |
| `heading` with `y ≠ 0` | Rejected with `err:pose.gait_invalid` (`details.rule = "heading_y"`). |

## Testing requirements

TEST-RIG-017 and TEST-RIG-018 in [tests.md](tests.md).
