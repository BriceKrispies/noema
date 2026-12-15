# Pixel appearance in motion, validation, anatomical constraints and collision proxies

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md). Evaluation:
[transform-fk.md](transform-fk.md). Rasterization and projection belong to REN
([../rendering/projection.md](../rendering/projection.md), [../rendering/rasterization.md](../rendering/rasterization.md)).

This file has these parts: how articulated assets keep their pixel-art look while they move (§1), the
structural validation rules (§2), the anatomical constraints and their presets (§3), the warnings that do not
block a write (§4), the collision proxies (§5), and the security and platform notes (§6).

## 1. Pixel appearance during movement

### 1.1 What RIG does and does not do

RIG never snaps, quantizes or rasterizes a vertex. Rasterization, the 1/256-pixel grid and the
depth quantum are REN's (ADR-0412). Under ADR-0016 every RIG evaluation is `f64` on the CPU, before the
quantization boundary of the canonical pixel pipeline; `Evaluation` and `DeformedMesh` leave RIG unquantized,
and REN applies the boundary. RIG's contribution to the pixel look is threefold:

1. It fixes **which point is snapped**: the asset's object origin, once per render, from the rest
   pose (projection.md §6, REQ-REN-004). RIG makes that point independent of the pose by a validation
   rule (V13, an error) that requires the root bone's rest head to coincide with the node origin.
2. It keeps **every other pivot continuous**: joints and bone heads take their exact world positions
   from transform-fk.md. No pivot is snapped, so pose motion stays sub-pixel and smooth.
3. It keeps **evaluation continuous in time** for forward kinematics: the pose function is Lipschitz in its angle
   inputs when no IK chain is enabled (REQ-RIG-071), so a frame-to-frame change is proportional to the motion,
   which the REN surface anchors (ADR-0415, rasterization.md §4.4) and band hysteresis then keep from flickering.

### 1.2 Pivot snapping rule

Let `o` be the node origin in world space and `r` the rest head of the root bone in skeleton space. The
validation rule V13 requires `|r| ≤ RIG_EPS_FRAME`, and a violation is an error, so that a skeleton with an offset
root is never stored (ADR-0557, ADR-0563). The object origin snapped by REN is then the root bone's rest head,
which is the node origin, and root translation animation moves it by a continuous amount that REN snaps once per
render. Child bones are never snapped.

### 1.3 Rigid parts

A part (a `PartId` of the Mesh3) is **rigid** when every vertex of the part has exactly one influence
of weight 1 on the same bone. A rigid part moves as a unit about its bone's joint; its rasterization is
REN's and is not altered by RIG. REN derives the rigid parts from the skin weights and the mesh parts so that
REN can apply the surface-anchor rule to them without re-deriving the grouping.

### 1.4 Anti-jitter rule

Anti-jitter is the combination of:

- the continuity of the forward kinematics of REQ-RIG-071 (Lipschitz in the pose angles, for poses without an enabled
  IK chain and inside their limits);
- for IK-driven bones, only the finiteness of the solution (ik.md section 8 gives the singular cases, where the solution
  is finite and may be discontinuous; no Lipschitz bound is claimed for them);
- the surface-anchored dither and band hysteresis of REN (ADR-0403, ADR-0415), which RIG does not implement and which use the
  rest-pose anchors RIG supplies through `Pose::rest()`;
- the rule that every vertex position is computed in `f64` on the CPU, and that the only rounding after it is
  the integer quantization boundary of ADR-0016, which REN performs, so that the canonical renderer and the GPU
  renderer see the same positions on every frame (contracts §10 rule 1).

### 1.5 Evaluation output for rendering

The `Evaluation` (transform-fk.md §5 E5) provides to REN and to skinning: the posed world transforms,
and the palette (skinning.md §2). Rigid parts are not part of the evaluation: REN derives them from the skin and the
mesh parts (section 1.3).

### REQ-RIG-070 — Pivots are continuous and only the root's rest head is required to sit on the origin

- **Statement:** RIG applies no snapping to any vertex, bone head, socket or contact point. The root bone's rest head coincides with the node origin (rule V13, an error), so that REN's once-per-render origin snap is pose-independent.
- **Priority:** must

#### AC-RIG-070.1 — No RIG quantization

- **Criterion:** For 10,000 random skinned meshes and poses, the skinned positions produced by RIG equal the unquantized LBS of skinning.md §3 within 1e-12 on every coordinate, in 100% of vertices (no value is rounded by RIG).
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.skinned_mesh_pose_case, all(Ev, evaluation, all(M, deformed_mesh, all(V, u64,
        holds(Ev == result.ok(fk.evaluate(skeleton(C), pose(C)))
              and M == result.ok(qry:skin.deform(asset(C), node(C), pose(C), state(C)))
              and V < skin.vertex_count(skin(C)))
        => holds(vec3.max_component_diff(array.at(positions(M), V),
                                         skin.position(skin.influences_at(skin(C), V),
                                                       skin.palette_map(skeleton(C), pose(Ev), bind_pose(skeleton(C))),
                                                       skin.position_at(skin(C), V))) =< 1.0e-12))))).
evidence := sampled(gen.SkinnedMeshPose, 10000).
```

#### AC-RIG-070.2 — Root origin rule

- **Criterion:** A skeleton whose root rest head has length above `RIG_EPS_FRAME` is rejected by V13 with `err:rig.invalid_skeleton` and `details.rule = "root_offset"` in 100% of 10,000 generated cases; a skeleton with the root at the origin is not rejected by V13.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.skeleton_state_case, all(Is, array(rig_issue),
        holds(array.len(map.keys(bones(skeleton.of(state(C), asset(C), node(C))))) >= 1
              and vec3.length(head(array.at(export_order(skeleton.of(state(C), asset(C), node(C))), 0))) > rig.eps_frame
              and Is == result.ok(qry:rig.validate(asset(C), node(C), state(C))))
        => holds(rig.has_issue(skeleton.of(state(C), asset(C), node(C)), "V13", "root_offset")
                 and array.any(Is, rig.issue_has_rule("V13")))))
    & all(C, rig.skeleton_state_case, all(Is, array(rig_issue),
        holds(array.len(map.keys(bones(skeleton.of(state(C), asset(C), node(C))))) >= 1
              and head(array.at(export_order(skeleton.of(state(C), asset(C), node(C))), 0)) == Vec3(0.0, 0.0, 0.0)
              and Is == result.ok(qry:rig.validate(asset(C), node(C), state(C))))
        => holds(\+ array.any(Is, rig.issue_has_rule("V13"))))).
evidence := [sampled(gen.RootOffsetSkeleton, 10000), sampled(gen.RootAtOriginSkeleton, 10000)].
```

#### AC-RIG-070.3 — Articulated assets keep their intentional pixel look (subjective)

- **Criterion:** Subjective: a reviewer looking at the canonical renders of the reference articulated scenes at each of 8 frames of a walk cycle judges that no part shows pixel crawling (a pixel that changes colour without a corresponding change of the depicted surface), using the rubric "stable edges and stable dither across consecutive frames", with the reference renders produced by REN from the scenes of TEST-RIG-019. The measurable siblings are AC-RIG-070.1 and AC-RIG-071.1.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := ["view the canonical renders of the reference articulated scenes of TEST-RIG-019 at each of 8 frames of a walk cycle, produced by REN", "judge with the rubric 'stable edges and stable dither across consecutive frames' whether any part shows pixel crawling"].
expect := [parts_showing_pixel_crawling == 0, frames_reviewed == 8].
```

```noema rig.lipschitz
def rig.reach :: skeleton -> id -> f64.
rig.reach(Skel, B) :=
    Own is length(map.get(bones(Skel), B)),
    case(parent(map.get(bones(Skel), B)), [None() => Own, Some(P) => Own + rig.reach(Skel, P)]).
```

The block is `R_b` of AC-RIG-071.1: the length of the bone plus the lengths of all its ancestors.

### REQ-RIG-071 — Forward kinematics is Lipschitz in the pose's angles

- **Statement:** For evaluations without an enabled IK chain, in which the pose and the perturbed pose both lie inside every joint limit, the world transforms change by at most a bounded amount when one pose rotation changes by a bounded angle, with the bound given by the reach of the bone's ancestry.
- **Priority:** must

#### AC-RIG-071.1 — Lipschitz bound

- **Criterion:** For 10,000 random skeletons without IK chains and random poses inside their limits, and for a random perturbation of one bone's rotation by an angle `δ ≤ 1e-6` rad such that the perturbed pose is also inside every limit, the change of every bone's world head is at most `R_b · δ · 1.01`, where `R_b` is the sum of the lengths of the bone's ancestors and of the bone itself, in 100% of cases (the factor 1.01 absorbs `f64` rounding of the perturbation). The restriction to poses inside their limits makes the clamp of E4 the identity for both poses.
- **Verification:** property
- **Class:** approximate (factor 1.01)

```formal
statement := all(C, rig.lipschitz_case, all(Ev0, evaluation, all(Ev1, evaluation, all(B, id(bone), all(D, f64,
        holds(map.size(ik_chains(skeleton(C))) == 0
              and D == fk.moved_angle(delta(C)) and 0.0 < D and D =< 1.0e-6
              and perturbed_pose(C) == rig.pose_with_rotation(pose(C), perturbed_bone(C),
                                                               quat.mul(rotation(map.get(bones(pose(C)), perturbed_bone(C))), delta(C)))
              and Ev0 == result.ok(fk.evaluate(skeleton(C), pose(C)))
              and Ev1 == result.ok(fk.evaluate(skeleton(C), perturbed_pose(C)))
              and array.len(limited(Ev0)) == 0 and array.len(limited(Ev1)) == 0
              and map.has(bones(skeleton(C)), B))
        => holds(vec3.length(vec3.sub(position(array.at(world(Ev1), export_index(skeleton(C), B))),
                                      position(array.at(world(Ev0), export_index(skeleton(C), B)))))
                 =< rig.reach(skeleton(C), B) * D * 1.01)))))).
evidence := sampled(gen.PerturbationCase, 10000).
```

## 2. Structural validation rules

The validation of RIG data is the query `qry:rig.validate` (commands.md §5). It reports issues. The rules below are
the complete RIG rule set **for stored RIG data**. Each rule is identified by its code `Vnn`, which is the `rule`
DATA reports under `qry:validate.asset` (DATA owns that query and its report; RIG owns the rules, `_interfaces.md`).

| Rule | Check | Severity | Error code on failure |
|---|---|---|---|
| V01 | Bone, chain, socket and contact names match `RIG_NAME_GRAMMAR`, length ≤ 64 bytes | error | `err:bone.name_invalid`, `err:ik.name_invalid`, `err:socket.name_invalid` |
| V02 | Bone names unique within the skeleton; chain names unique within the skeleton | error | `err:bone.name_taken`, `err:ik.name_taken` |
| V03 | Parent pointers form a forest (no cycle, parent in skeleton) | error | `err:rig.invalid_skeleton` (`rule = "parent_cycle"`) |
| V04 | Count limits: bones ≤ 256, chains ≤ 64, contacts ≤ 32, chain bones ≤ 32 | error | `err:rig.limit_exceeded` |
| V05 | Length in `[1e-3, 1e4]` m; direction unit within 1e-12; head finite | error | `err:bone.invalid_geometry` |
| V06 | `(role, side, ordinal)` unique in the skeleton | error | `err:bone.ordinal_taken` |
| V07 | Joint limit valid for its variant and for root status (data-structures §3.2) | error | `err:bone.joint_invalid` |
| V08 | Chain rules C1 to C8 and O1 (ik.md §2) | error | `err:ik.chain_invalid` with `details.rule` |
| V09 | Contact: bone and chain in skeleton; no other contact of the skeleton names the same chain (`rule = "chain_taken"`, `field = "chain"`); offset finite; threshold in `[1e-6, 1e-1]`; radius finite in `[0, RIG_BONE_LENGTH_MAX]` | error | `err:ik.contact_invalid` (`field`, `rule`) |
| V10 | Socket: bone in asset skeleton; frame unit rotation and unit scale | error | `err:socket.bone_not_found`, `err:socket.frame_invalid` |
| V11 | Skin: vertex count equals the Geometry mesh's vertex count; INV-RIG-003 for every vertex | error | `err:skin.vertex_count_mismatch`, `err:skin.influence_invalid` |
| V12 | Bind pose bone ids in skeleton; `bind_pose.ik` empty | error | `err:pose.bone_not_found`, `err:rig.invalid_skeleton` (`rule = "bind_ik"`) |
| V13 | Root rest head at the node origin within `RIG_EPS_FRAME` | error | `err:rig.invalid_skeleton` (`rule = "root_offset"`) |
| V14 | Rest pose (identity rotation) lies inside every bone's limit: for `Hinge`, `min ≤ 0 ≤ max`; for `Ball`, `twist_min ≤ 0 ≤ twist_max`; `Fixed` and `Free` always satisfy it | error | `err:bone.joint_invalid` (`rule = "rest_outside_limit"`) |
| V15 | A skeleton has exactly one root bone when it has bones (ADR-0563): two or more parentless bones are reported here as `root_count`, and a skeleton with zero bones is reported here as `empty`. A skeleton with bones but no parentless bone has a parent cycle, reported by V03 | error | `err:rig.invalid_skeleton` (`rule = "root_count"` or `"empty"`) |
| V16 | Bind pose values (stored form of commands.md §4.1 step 1): every translation and rotation component is finite; every rotation satisfies `| |r| − 1 | ≤ GEO_EPS_UNIT`; no ball-limited rotation has `d.x ≤ 0` | error | `err:pose.invalid_value` (`field`, `rule` = `non_finite`, `unit_band` or `swing_beyond_90`) |
| V17 | Bone constraints (constraints.md): every constraint's bone and source bone are in the skeleton, fields are finite and in range, and the dependency graph of E2c is acyclic (INV-RIG-004) | error | `err:bone.constraint_invalid`, `err:bone.constraint_cycle` |
| V18 | No enabled constraint constrains a bone that is a link of an enabled IK chain | error | `err:bone.constraint_on_ik_link` |

`qry:rig.validate` returns every issue with its rule code, the bone or chain id in `details`, and its
severity. Validation never changes state (ADR-0208). DATA's `qry:validate.asset` calls it and reports its rule codes
unchanged.

The structural cases that a rig editor shows are covered by these rules: a bone whose parent is not in the skeleton
is V03; a second root is V15, and a skeleton without a root is a parent cycle (V03); a zero-length or mis-directed bone is V05; a chain with fewer than two
links is C1 (V08); a pole coincident with its chain's root is the warning `pole_at_root` (§4).

The bind pose is stored data, and its value checks are rule V16 as well as the command checks of commands.md §4.1.
Pose values and evaluation inputs (finiteness of rotations and translations, unit quaternions, weights in
`[0, 1]`, enabled flags, bone and chain ids of a pose) are not stored data, except the bind pose. They are checked at the command
boundary and by E1 of transform-fk.md §5, and a violation is returned as an error value by that command or query.
They are never reported as issues by `qry:rig.validate`, and the rule list above is complete for stored data.

**Notation of the formula blocks of this file.** The notation of the formula blocks of transform-fk.md and ik.md applies: arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `A²` is `A * A`; `vec3.*`, `quat.*` and `math.*` are the operations of GEO and the elementary functions of contracts §10 rule 3, `fk.sign_w` is the block `fk.clamp` of transform-fk.md, and `rig.eps_frame`, `rig.bone_length_min`, `rig.bone_length_max` and `geo.eps_unit` are `RIG_EPS_FRAME`, `RIG_BONE_LENGTH_MIN`, `RIG_BONE_LENGTH_MAX` and `GEO_EPS_UNIT`. The block and the text beside it must agree.


```noema rig.validate
def rig.v05 :: bone -> bool.
rig.v05(Bone) :=
    vec3.finite(head(Bone))
    and length(Bone) >= rig.bone_length_min and length(Bone) =< rig.bone_length_max
    and math.abs(vec3.length(direction(Bone)) - 1) =< geo.eps_unit.

def rig.v09_ranges :: contact -> bool.
rig.v09_ranges(Contact) :=
    vec3.finite(offset(Contact))
    and threshold(Contact) >= 1e-6 and threshold(Contact) =< 1e-1
    and radius(Contact) >= 0 and radius(Contact) =< rig.bone_length_max.

def rig.v13 :: vec3 -> bool.
rig.v13(RootHead) := vec3.length(RootHead) =< rig.eps_frame.

def rig.v14 :: joint_limit -> bool.
rig.v14(Free()) := true.
rig.v14(Fixed()) := true.
rig.v14(Hinge(_, Min, Max)) := Min =< 0 and 0 =< Max.
rig.v14(Ball(_, _, TwistMin, TwistMax)) := TwistMin =< 0 and 0 =< TwistMax.
```

The block restates the numeric checks of rules V05, V09, V13 and V14 of the table above, each as the accepted case. V05: head finite, length in `[1e-3, 1e4]`, and `| |direction| − 1 | ≤ 1e-12` (the text writes "direction unit within 1e-12", the value of `GEO_EPS_UNIT`). V09: offset finite, threshold in `[1e-6, 1e-1]`, radius finite in `[0, RIG_BONE_LENGTH_MAX]` (a non-finite radius fails both comparisons). V13: `|r| ≤ RIG_EPS_FRAME` for the root's rest head `r`. V14: the rest pose (identity rotation) lies inside the limit, `min ≤ 0 ≤ max` for a hinge and `twist_min ≤ 0 ≤ twist_max` for a ball. The remaining rules are structural (names, counts, uniqueness, references) and are not numeric.

### REQ-RIG-072 — Every validation rule detects its violation and nothing else

- **Statement:** Each rule of §2 reports exactly the configurations that violate it, and reports no configuration that satisfies it.
- **Priority:** must

#### AC-RIG-072.1 — Detection

- **Criterion:** For each rule V01 to V15, a generated configuration that violates it is reported by that rule in 100% of 1,000 generated cases per rule, and a configuration that satisfies every rule is reported with zero errors in 100% of 10,000 generated valid skeletons, skins and sockets (its warnings are those of AC-RIG-072.3 and AC-RIG-073.2). The cases for V13 are the root rest heads of AC-RIG-070.2; the cases for V14 are the rest pose outside a limit of either variant; the cases for V15 are those of AC-RIG-001.5.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, rig.violating_case_v01, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V01")))))
    & all(C, rig.violating_case_v02, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V02")))))
    & all(C, rig.violating_case_v03, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V03")))))
    & all(C, rig.violating_case_v04, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V04")))))
    & all(C, rig.violating_case_v05, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V05")))))
    & all(C, rig.violating_case_v06, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V06")))))
    & all(C, rig.violating_case_v07, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V07")))))
    & all(C, rig.violating_case_v08, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V08")))))
    & all(C, rig.violating_case_v09, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V09")))))
    & all(C, rig.violating_case_v10, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V10")))))
    & all(C, rig.violating_case_v11, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V11")))))
    & all(C, rig.violating_case_v12, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V12")))))
    & all(C, rig.violating_case_v13, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V13")))))
    & all(C, rig.violating_case_v14, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V14")))))
    & all(C, rig.violating_case_v15, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.any(Is, rig.issue_has_rule("V15")))))
    & all(C, rig.valid_configuration_case, all(Is, array(rig_issue), holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))) => holds(array.len(array.filter(rig.is_error_issue, Is)) == 0))).
evidence := [sampled(gen.ViolatingV01, 1000), sampled(gen.ViolatingV02, 1000), sampled(gen.ViolatingV03, 1000), sampled(gen.ViolatingV04, 1000), sampled(gen.ViolatingV05, 1000), sampled(gen.ViolatingV06, 1000), sampled(gen.ViolatingV07, 1000), sampled(gen.ViolatingV08, 1000), sampled(gen.ViolatingV09, 1000), sampled(gen.ViolatingV10, 1000), sampled(gen.ViolatingV11, 1000), sampled(gen.ViolatingV12, 1000), sampled(gen.ViolatingV13, 1000), sampled(gen.ViolatingV14, 1000), sampled(gen.ViolatingV15, 1000), sampled(gen.ValidConfiguration, 10000)].
```

#### AC-RIG-072.2 — Warnings are not errors

- **Criterion:** A configuration with only warnings of §4 is accepted by every write command (`err` count zero) in 100% of 1,000 generated cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.warning_only_case, all(Is, array(rig_issue), all(W, command, all(R, cmd_result,
        holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))
              and array.len(array.filter(rig.is_error_issue, Is)) == 0
              and rig.is_rig_write(W)
              and R == cmd.run(W, state(C)))
        => holds(result.is_ok(R)))))).
evidence := sampled(gen.WarningOnlyConfiguration, 1000).
```

#### AC-RIG-072.3 — The reach warning is the rest-pose solve

- **Criterion:** For 10,000 random skeletons with enabled IK chains, the `ik_unreached_at_rest` issues of `qry:rig.validate` name exactly the enabled chains whose `IkReport.reached` is false in the evaluation of `Pose::rest()`, in ascending `RigName` order, and no other chain, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.skeleton_state_case, all(Is, array(rig_issue),
        holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C)))
              and map.size(ik_chains(skeleton.of(state(C), asset(C), node(C)))) >= 1)
        => holds(array.map(rig.issue_chain, array.filter(rig.issue_has_rule("ik_unreached_at_rest"), Is))
                 == rig.unreached_chain_names(skeleton.of(state(C), asset(C), node(C)))))).
evidence := sampled(gen.SkeletonWithIkChains, 10000).
```

## 3. Anatomical constraints

Anatomical constraints describe what a creature's articulation should look like. They are soft: they
produce warnings, never errors (§4), because RIG supports arbitrary generated anatomies (brief §10:
no humanoid assumption). Hard structure is in §2.

### 3.1 Presets

Each `BoneRole` has a preset of default joint limit and expected length ratio. The length ratio is the bone
length divided by the skeleton height `H` of retarget-locomotion.md §1.3 (bind pose). Limits are radians.

| Role | Default joint | Length ratio range |
|---|---|---|
| Root | `Free` | not checked |
| Spine | `Ball { swing_y: 0.6, swing_z: 0.6, twist_min: -0.5, twist_max: 0.5 }` | `[0.02, 0.5]` |
| Neck | `Ball { swing_y: 0.8, swing_z: 0.8, twist_min: -1.0, twist_max: 1.0 }` | `[0.01, 0.3]` |
| Head | `Ball { swing_y: 0.7, swing_z: 0.7, twist_min: -0.8, twist_max: 0.8 }` | `[0.02, 0.3]` |
| Tail | `Ball { swing_y: 1.2, swing_z: 1.2, twist_min: -pi, twist_max: pi }` | `[0.005, 0.5]` |
| Jaw | `Hinge { axis: Z, min: 0.0, max: 0.6 }` | `[0.01, 0.15]` |
| Ear | `Ball { swing_y: 0.6, swing_z: 0.6, twist_min: -0.4, twist_max: 0.4 }` | `[0.005, 0.1]` |
| LegUpper | `Hinge { axis: Z, min: -2.6, max: 0.1 }` | `[0.05, 0.4]` |
| LegLower | `Hinge { axis: Z, min: -2.6, max: 0.1 }` | `[0.05, 0.4]` |
| Foot | `Ball { swing_y: 0.6, swing_z: 0.6, twist_min: -0.5, twist_max: 0.5 }` | `[0.01, 0.2]` |
| ArmUpper | `Ball { swing_y: 1.4, swing_z: 1.2, twist_min: -pi, twist_max: pi }` | `[0.05, 0.4]` |
| ArmLower | `Hinge { axis: Z, min: -2.6, max: 0.1 }` | `[0.05, 0.4]` |
| Hand | `Ball { swing_y: 1.0, swing_z: 1.0, twist_min: -1.0, twist_max: 1.0 }` | `[0.01, 0.25]` |
| Wing | `Ball { swing_y: 1.4, swing_z: 1.2, twist_min: -pi, twist_max: pi }` | `[0.05, 0.6]` |
| Fin | `Ball { swing_y: 0.8, swing_z: 0.8, twist_min: -0.8, twist_max: 0.8 }` | `[0.01, 0.3]` |
| Trunk | `Ball { swing_y: 1.2, swing_z: 1.2, twist_min: -pi, twist_max: pi }` | `[0.02, 0.5]` |
| Other | `Ball { swing_y: 1.0, swing_z: 1.0, twist_min: -pi, twist_max: pi }` | not checked |

All preset swing half-angles are at most 1.4, below `RIG_SWING_MAX`. Presets are applied when a plan
joint or a bone author gives no limit (generation.md §1.2). They are data, and the table is the only
definition of them. The elbow of a `TwoBone` chain (`bones[1]`) must be `Free` by rule C8 (ik.md §2) whatever its preset says,
so an author who builds a two-bone chain sets that limit to `Free` explicitly.

```noema rig.presets
def rig.preset_limit :: bone_role -> joint_limit.
rig.preset_limit(Root()) := Free().
rig.preset_limit(Spine()) := Ball(0.6, 0.6, -0.5, 0.5).
rig.preset_limit(Neck()) := Ball(0.8, 0.8, -1.0, 1.0).
rig.preset_limit(Head()) := Ball(0.7, 0.7, -0.8, 0.8).
rig.preset_limit(Tail()) := Ball(1.2, 1.2, -math.pi, math.pi).
rig.preset_limit(Jaw()) := Hinge(Z(), 0.0, 0.6).
rig.preset_limit(Ear()) := Ball(0.6, 0.6, -0.4, 0.4).
rig.preset_limit(LegUpper()) := Hinge(Z(), -2.6, 0.1).
rig.preset_limit(LegLower()) := Hinge(Z(), -2.6, 0.1).
rig.preset_limit(Foot()) := Ball(0.6, 0.6, -0.5, 0.5).
rig.preset_limit(ArmUpper()) := Ball(1.4, 1.2, -math.pi, math.pi).
rig.preset_limit(ArmLower()) := Hinge(Z(), -2.6, 0.1).
rig.preset_limit(Hand()) := Ball(1.0, 1.0, -1.0, 1.0).
rig.preset_limit(Wing()) := Ball(1.4, 1.2, -math.pi, math.pi).
rig.preset_limit(Fin()) := Ball(0.8, 0.8, -0.8, 0.8).
rig.preset_limit(Trunk()) := Ball(1.2, 1.2, -math.pi, math.pi).
rig.preset_limit(Other()) := Ball(1.0, 1.0, -math.pi, math.pi).

def rig.ratio_checked :: bone_role -> bool.
rig.ratio_checked(Role) := Role \== Root() and Role \== Other().

def rig.ratio_lo :: bone_role -> f64.
rig.ratio_lo(Spine()) := 0.02.
rig.ratio_lo(Neck()) := 0.01.
rig.ratio_lo(Head()) := 0.02.
rig.ratio_lo(Tail()) := 0.005.
rig.ratio_lo(Jaw()) := 0.01.
rig.ratio_lo(Ear()) := 0.005.
rig.ratio_lo(LegUpper()) := 0.05.
rig.ratio_lo(LegLower()) := 0.05.
rig.ratio_lo(Foot()) := 0.01.
rig.ratio_lo(ArmUpper()) := 0.05.
rig.ratio_lo(ArmLower()) := 0.05.
rig.ratio_lo(Hand()) := 0.01.
rig.ratio_lo(Wing()) := 0.05.
rig.ratio_lo(Fin()) := 0.01.
rig.ratio_lo(Trunk()) := 0.02.
rig.ratio_lo(_) := 0.0.

def rig.ratio_hi :: bone_role -> f64.
rig.ratio_hi(Spine()) := 0.5.
rig.ratio_hi(Neck()) := 0.3.
rig.ratio_hi(Head()) := 0.3.
rig.ratio_hi(Tail()) := 0.5.
rig.ratio_hi(Jaw()) := 0.15.
rig.ratio_hi(Ear()) := 0.1.
rig.ratio_hi(LegUpper()) := 0.4.
rig.ratio_hi(LegLower()) := 0.4.
rig.ratio_hi(Foot()) := 0.2.
rig.ratio_hi(ArmUpper()) := 0.4.
rig.ratio_hi(ArmLower()) := 0.4.
rig.ratio_hi(Hand()) := 0.25.
rig.ratio_hi(Wing()) := 0.6.
rig.ratio_hi(Fin()) := 0.3.
rig.ratio_hi(Trunk()) := 0.5.
rig.ratio_hi(_) := 0.0.
```

The block is the table of this section: one clause per role for the default joint, and the ends of the length ratio range (`rig.ratio_checked` is false for `Root` and `Other`, which are not checked).

### 3.2 Constraint rules

| Rule | Check | Warning |
|---|---|---|
| A1 | Length ratio outside the preset range of the bone's role | `length_ratio` |
| A2 | A `Ball` swing half-angle (`swing_y` or `swing_z`) exceeds that of the preset by more than 0.3 rad, or a `Hinge` range (`max − min`) is wider than the preset's by more than 0.3 rad. A limit of another variant than the preset's (a `Ball` against a `Hinge` preset, or the reverse, `Free`, `Fixed`) is not compared: the rule is silent | `joint_wider_than_preset` |
| A3 | A `Left` bone and the `Right` bone with the same role and ordinal have lengths that differ by more than `1e-9` relative to the longer of the two: `|l_L − l_R| > 1e-9 · max(l_L, l_R)` | `asymmetric_length` |

```noema rig.anatomical
def rig.length_ratio :: bone -> f64 -> f64.
rig.length_ratio(Bone, Height) := length(Bone) / Height.

def rig.a1 :: bone -> f64 -> bool.
rig.a1(Bone, Height) :=
    rig.ratio_checked(role(Bone))
    and (rig.length_ratio(Bone, Height) < rig.ratio_lo(role(Bone)) or rig.length_ratio(Bone, Height) > rig.ratio_hi(role(Bone))).

def rig.a2 :: joint_limit -> joint_limit -> bool.
rig.a2(Ball(Y, Z, _, _), Ball(PY, PZ, _, _)) := Y > PY + 0.3 or Z > PZ + 0.3.
rig.a2(Hinge(_, Min, Max), Hinge(_, PMin, PMax)) := (Max - Min) > (PMax - PMin) + 0.3.
rig.a2(_, _) := false.

def rig.a3 :: bone -> bone -> bool.
rig.a3(L, R) :=
    math.abs(length(L) - length(R)) > 1.0e-9 * ( length(L) >= length(R) -> length(L) ; length(R) ).

def rig.is_anatomical_issue :: rig_issue -> bool.
rig.is_anatomical_issue(Issue) :=
    rule(Issue) == "length_ratio" or rule(Issue) == "joint_wider_than_preset" or rule(Issue) == "asymmetric_length".

def rig.is_warning_issue :: rig_issue -> bool.
rig.is_warning_issue(Issue) := severity(Issue) == Warning().

def rig.issue_on_bone :: string -> id -> rig_issue -> bool.
rig.issue_on_bone(Rule, BoneId, Issue) := rule(Issue) == Rule and bone(Issue) == Some(BoneId).
```

The block restates the three rules of the table. `Height` is the skeleton height of retarget-locomotion.md section 1.3 (the bind pose), `rig.length_ratio` is the length of the bone divided by it (§3.1), and `rig.a1` is false for the roles that are not checked (`rig.ratio_checked`). `rig.a2` compares the `Ball` swing half-angles `swing_y` and `swing_z` of the limit with those of the preset, and the `Hinge` range `max − min` with the preset's, each with the margin 0.3 rad; every other pair of variants gives false. `rig.a3` is the relative difference of the table, taken against the longer of the two bones. An issue names its bone in `RigIssue.bone` (commands.md section 2).

### REQ-RIG-073 — Anatomical constraints are presets and soft warnings

- **Statement:** The presets of §3.1 are the only default limits and length ranges; rules A1 to A3 report deviations as warnings; no anatomical rule rejects a write.
- **Priority:** must

#### AC-RIG-073.1 — Presets applied

- **Criterion:** For 10,000 generated plans with no explicit limits, every bone's limit equals the preset of §3.1 for its role, bit-identically, in 100% of bones.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.valid_plan_case, all(Sk, skeleton, all(J, u64,
        holds(Sk == result.ok(rig.build_skeleton(plan(C), ids(C)))
              and J < array.len(joints(plan(C)))
              and limit(array.at(joints(plan(C)), J)) == None())
        => holds(joint(map.get(bones(Sk), array.at(ids(C), J))) == rig.preset_limit(role(array.at(joints(plan(C)), J))))))).
evidence := sampled(gen.PlanWithoutLimits, 10000).
```

#### AC-RIG-073.2 — Warnings exactly when the condition holds

- **Criterion:** For 10,000 generated skeletons, rules A1, A2 and A3 report a warning exactly when their condition of §3.2 holds (with the thresholds stated there: A3 relative to the longer of the two bones, and A2 silent when the limit and the preset are of different variants), in 100% of cases; no anatomical warning produces an error.
- **Verification:** property
- **Class:** exact


```formal
statement := all(C, rig.anatomical_case, all(Is, array(rig_issue),
        holds(Is == result.ok(qry:rig.validate(asset(C), node(C), state(C))))
        => (all(B, bone,
              holds(array.any(export_order(skeleton(C)), Same(B)))
              => (holds(array.any(Is, rig.issue_on_bone("length_ratio", id(B)))
                        == rig.a1(B, retarget.height(rig.rest_heads(skeleton(C)), rig.rest_tails(skeleton(C)))))
                  & holds(array.any(Is, rig.issue_on_bone("joint_wider_than_preset", id(B)))
                          == rig.a2(joint(B), rig.preset_limit(role(B))))))
            & all(L, bone, all(R, bone,
                holds(array.any(export_order(skeleton(C)), Same(L)) and array.any(export_order(skeleton(C)), Same(R))
                      and side(L) == Left() and side(R) == Right() and role(L) == role(R) and ordinal(L) == ordinal(R))
                => holds((array.any(Is, rig.issue_on_bone("asymmetric_length", id(L)))
                          or array.any(Is, rig.issue_on_bone("asymmetric_length", id(R))))
                         == rig.a3(L, R))))
            & holds(array.all(array.filter(rig.is_anatomical_issue, Is), rig.is_warning_issue))))).
evidence := sampled(gen.AnatomicalSkeletonCase, 10000).
```

## 4. Warnings

| Code | Condition | Source |
|---|---|---|
| `bind_out_of_limit` | bind pose rotation of a bone is outside its limit | transform-fk.md §6 |
| `chain_attachment` | a socket or collider is attached to a chain link | ik.md §2.1 |
| `chain_translation` | a chain link has a non-zero pose translation (ignored by the solve, transform-fk.md §5 E2) | ik.md §3 |
| `pole_at_root` | a chain's pole lies within `RIG_EPS_FRAME` of its root joint | ik.md §8 |
| `ik_unreached_at_rest` | an enabled chain whose `IkReport.reached` is false in the evaluation of `Pose::rest()` (section 4.1) | ik.md §4.7 |
| `length_ratio`, `joint_wider_than_preset`, `asymmetric_length` | A1 to A3 | §3.2 |

Warnings are returned by `qry:rig.validate`; writes succeed (REQ-RIG-072, AC-RIG-072.2). The root origin is not a
warning: V13 is an error (§2).

### 4.1 Reach at rest

Reach is decided by the solver, because joint limits and the clamping of ik.md §4.7 decide what a chain can reach. For
each enabled chain, `qry:rig.validate` evaluates `Pose::rest()`, in which the authored `IkChain` targets apply (the rest
pose holds no `ik` entries). It reports `ik_unreached_at_rest` for each chain whose `IkReport.reached` is false there, in
ascending `RigName` order, with the chain in `chain` and the `IkReport.error` in `message`. A chain with `enabled = false` has no
report and no issue. The code is a warning: the authored target may be out of reach on purpose, and a write still
succeeds. Reach at any other pose is reported only by `qry:rig.evaluate` (commands.md §5).

```noema rig.reach_warning
def rig.is_error_issue :: rig_issue -> bool.
rig.is_error_issue(Issue) := severity(Issue) == Error().

def rig.issue_has_rule :: string -> rig_issue -> bool.
rig.issue_has_rule(Rule, Issue) := rule(Issue) == Rule.

def rig.issue_chain :: rig_issue -> rig_name.
rig.issue_chain(Issue) := case(chain(Issue), [Some(Name) => Name]).

def rig.unreached_at_rest :: skeleton -> evaluation -> rig_name -> bool.
rig.unreached_at_rest(Skel, Ev, Name) := \+ reached(ik.report_of(Ev, Name)).

def rig.unreached_chain_names :: skeleton -> array(rig_name).
rig.unreached_chain_names(Skel) :=
    array.filter(rig.unreached_at_rest(Skel, result.ok(fk.evaluate(Skel, pose.rest()))), map.keys(ik_chains(Skel))).
```

The block restates §4.1: the chains of the skeleton in ascending `RigName` order whose `IkReport.reached` is false in the evaluation of `Pose::rest()` (the rest pose holds no `ik` entry, so every chain is enabled there).

## 5. Collision proxies

Collision geometry is PHY's (`Collider`, the `Colliders` component, DATA reference R10). RIG defines only
how a collider follows a bone.

### 5.1 Rule

A collider attached to bone `b` with local frame `C` (bone-local, rigid, no scale) has the world frame

```text
W_collider = W(b) ∘ C
```

`W(b)` is the evaluated world transform of the bone (transform-fk.md §2.2). A collider attached to the
node itself uses the node's transform (DATA). A collider on a bone is rigid with respect to that bone:
deformation by a skin does not change it, and it follows the bone's pose exactly.

### REQ-RIG-074 — Collision proxies follow their bones rigidly

- **Statement:** A collider attached to a bone has the world frame of §5.1 in every evaluation, and its frame never contains scale.
- **Priority:** must

#### AC-RIG-074.1 — Rigid following

- **Criterion:** For 10,000 random skeletons, poses and collider local frames, the world frame of a bone-attached collider equals `W(b) ∘ C` within 1e-12 on every matrix entry, and its determinant is 1 within 1e-12, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.collider_case,
        holds(rigid.matrix_max_abs_diff(rig.collider_world_frame(skeleton(C), pose(C), bone(C), local_frame(C)),
                                        fk.compose(map.get(fk.world(skeleton(C), pose(C)), bone(C)), local_frame(C))) =< 1.0e-12))
    & all(C, rig.collider_case,
        holds(f64.abs(quat.matrix_det(rotation(rig.collider_world_frame(skeleton(C), pose(C), bone(C), local_frame(C)))) - 1.0) =< 1.0e-12)).
evidence := [sampled(gen.ColliderCase, 10000), sampled(gen.ColliderCase, 10000)].
```

## 6. Security, resource and platform notes

- Every RIG input is validated before use: finiteness, grammars, id membership and limit ranges
  (data-structures §1, §2, commands.md §4). No input reaches the solver unvalidated.
- Validation cost is `O(B + C + V · 4)` for `B` bones, `C` chains and `V` skin vertices.
- No RIG rule reads a file, a clock, a random source or the network.
- Platform behaviour is identical on native and wasm32, since all arithmetic is `f64` and transcendentals
  are elementary functions of contracts §10 rule 3 (Noema definitions, ADR-0015).

## Testing requirements

TEST-RIG-016, TEST-RIG-019 and TEST-RIG-020 in [tests.md](tests.md).
