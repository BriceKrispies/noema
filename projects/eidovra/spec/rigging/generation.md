# Automatic generation: skeletons from anatomy plans, skeletons from meshes, automatic weights

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md). Solvers:
[ik.md](ik.md). Skin merge: [skinning.md](skinning.md). Commands: [commands.md](commands.md).

Three generators produce RIG data without manual authoring:

1. **Plan skeleton** (§1): a skeleton built from an articulation plan that a generative grammar (GRM)
   produces for a creature. It is exact: the plan is the articulation. It is generator output (ADR-0560): it is
   evaluated in the effective tree of a generated node, with derived ids, and it is never stored.
2. **Mesh skeleton** (§2): a skeleton extracted from a mesh by farthest-point geodesic sampling. It is
   approximate, and its quality is judged by REQ-RIG-041. A command stores it as authored rig data.
3. **Automatic weights** (§3): skin weights from a mesh and a skeleton by geodesic falloff. A command
   stores them as authored rig data; a generated node evaluates them as generator output.

All three are pure functions. The commands that install authored results are in commands.md
(`cmd:rig.generate_skeleton`, `cmd:skin.auto_weights`). Ids of authored results are allocated by the command
from the project counters (ADR-0201). Ids of generator output are derived by the caller from a `DerivationKey`
(ADR-0560, section 1.2).

## 1. Plan skeleton

### 1.1 Input: SkeletonPlan

#### type:SkeletonPlan — Articulation plan produced by a grammar

- **Owner:** RIG

```rust
/// The articulation of one generated creature, in skeleton space (the object space of the node that will
/// carry the Skeleton). GRM produces this value; RIG consumes it (_interfaces.md). Plan joints are
/// listed in parent-first order; `parent` is an index into `joints`.
#[derive(Clone, Debug, PartialEq)]
pub struct SkeletonPlan {
    pub joints: Vec<PlanJoint>,     // len 1..=RIG_MAX_BONES; exactly one joint has parent None
}

#[derive(Clone, Debug, PartialEq)]
pub struct PlanJoint {
    pub name: RigName,              // unique within the plan; the semantic key of the derived id (section 1.2)
    pub parent: Option<usize>,      // index of an earlier joint; None for the single root
    pub head: Vec3,                 // skeleton space metres (absolute; the bone's parent-relative head is derived in §1.2)
    pub direction: Vec3,            // unit, skeleton space
    pub length: f64,                // metres
    pub roll: f64,                  // radians, about `direction`, measured from align_x(direction) in skeleton space (§1.2 step 2)
    pub role: BoneRole,
    pub side: BoneSide,
    pub ordinal: u16,
    pub limit: Option<JointLimit>,  // None: the role preset (pixels-validation.md §3.1) applies
    pub limb: Option<PlanLimb>,     // Some on the first link of an IK chain
    pub contact_radius: f64,        // metres, finite, in [0, RIG_BONE_LENGTH_MAX]: the contact radius r_c of the Foot
                                    // leaf (GRM 04 section 5.4, ADR-0298); 0 for every other role. Read only for Foot joints (section 1.2 step 4).
}

#[derive(Clone, Debug, PartialEq)]
pub struct PlanLimb {
    pub chain_name: RigName,
    pub links: u8,                  // 2..=RIG_MAX_CHAIN_BONES, counting this joint and its descendants along the parent chain
    pub solver: IkSolver,
    pub pole: Option<PoleTarget>,   // skeleton-space bend-plane point supplied by GRM (fauna grammar section 7.4); None: no pole
}
```

GRM owns the placement of the pole: the formula of the fauna grammar and its sign rule by role are GRM's and
are not repeated here. RIG uses the supplied point verbatim (section 1.2 step 3). The plan carries no `forward`
or `up` vector: RIG did not use them, and GRM keeps the creature's facing for its own pole formula.

### 1.2 Construction

`build_skeleton(plan, ids)` where `ids` holds the caller-derived ids:

```rust
pub struct PlanIds {
    pub bones: Vec<Id<Bone>>,         // one per plan joint, in plan order
}
```

Chains and contact points have no `Id` (ik.md section 1): a chain is named by its plan limb's `chain_name`, and a
contact point by `<joint name>_contact`. Every bone id is derived by the caller (ADR-0560, ADR-0565) from `DerivationKey { root: DerivationRoot::GeneratorInstance(id),
node_path, semantic_key, ordinal: 0 }` (contracts §6.3; rulings-r1 R3.2), where `semantic_key` is the joint name. Re-running a plan with changed lengths, directions or poles keeps the
ids of every joint that still exists under the same name.

1. **Validate the plan.** The rules are checked in the order below, and the first failure is reported as
   `err:rig.invalid_skeleton` with the rule name in `details.rule`:
   - `root_count`: exactly one joint has `parent = None`;
   - `parent_index`: every `parent` index is smaller than the joint's own index;
   - `joint_count`: `1 ≤ joints.len() ≤ RIG_MAX_BONES`;
   - `names`: joint names are unique;
   - `role_ordinal`: `(role, side, ordinal)` is unique;
   - `length`: `length` lies in `[RIG_BONE_LENGTH_MIN, RIG_BONE_LENGTH_MAX]`;
   - `direction`: `direction` is unit within `GEO_EPS_UNIT`;
   - `contact_radius`: `contact_radius` is finite and in `[0, RIG_BONE_LENGTH_MAX]`;
   - `links_range`: for each limb, `links` lies in `2..=RIG_MAX_CHAIN_BONES`;
   - `limb_path`: for each joint with a `limb`, the next `links − 1` joints down the parent chain exist, and each of them
     is the only child of the joint before it;
   - `limb_end`: no two limbs end at the same joint, so each chain has one last link and each foot joint drives at most one chain;
   - `contiguous` and `gap`: for every limb the links are contiguous: the head of each link equals the tail of the previous
     link within `RIG_EPS_FRAME` in skeleton space (rules C2 and C3 of ik.md section 2, reported as
     `err:ik.chain_invalid` with `rule = "contiguous"` or `rule = "gap"`).
2. **Bones, in plan order.** Let `W(p)` be the skeleton-space rest rotation of the parent `p` (the product of the rest
   rotations along its ancestry; `W = identity` for the root), and `R_sk(j) = align_x(direction(j)) ⊗ rot_x(roll(j))`
   the skeleton-space rest rotation of joint `j`. For a non-root joint `j` with parent `p`:
   `head_rel(j) = Wᵀ(p) · (head(j) − head(p))`, `direction_rel(j) = Wᵀ(p) · direction(j)`, and the roll
   `roll_rel(j) = 2 · atan2(q.x, q.w)` where `q = canon(conj(align_x(direction_rel(j))) ⊗ conj(W(p)) ⊗ R_sk(j))` (data-structures §0), so that `q.w ≥ 0`, `q.x > 0` when `q.w = 0`, and `roll_rel(j)` lies in (−π, π]. The value `q`
   is a rotation about +X because `conj(W(p)) ⊗ R_sk(j)` maps X to `direction_rel(j)`, so `roll_rel` is the angle
   of the parent-relative rest rotation about its own axis. For the root, `head_rel = head`,
   `direction_rel = direction` and `roll_rel = roll`. The joint limit is `limit` if present, else the role preset
   of pixels-validation.md §3.1. After each bone is built, `W(j) = W(p) ⊗ R_rest(j)` is computed from its
   `direction_rel` and `roll_rel`, so that `W(j)·X = direction(j)` and the skeleton-space roll of the bone equals `roll(j)`.
3. **Chains.** For each joint with `limb = Some(l)`, the chain is that joint and the next `l.links − 1` joints down the
   parent chain. The chain name is `l.chain_name`, the solver `l.solver`, the default target the **rest tip** of the last
   link (the tail of the end link), the pole `l.pole` (the chain has no pole when it is `None`), and
   `weight = 1`, `iterations = RIG_IK_DEFAULT_ITERATIONS`, `tolerance = RIG_IK_DEFAULT_TOLERANCE`.
4. **Contacts.** Each joint with role `Foot` gets one contact point named `<joint name>_contact` at its bone-local
   `offset = (length, 0, 0)` (the tail), `chain` = the chain whose last link is that joint if any, `radius` = the
   joint's `contact_radius` (the value `r_c` of GRM `04` section 5.4, ADR-0566), and `threshold = 0.002` m. The
   threshold is the tolerance of RIG's contact test and is independent of the radius. The **ground** of a built
   skeleton is `ground_y = min over the Foot contacts c of (world_y(c) − c.radius)`, where `world_y(c)` is the
   y component of the rest world position of the contact, `p_world(bone) + q_world(bone) · offset` (transform-fk.md
   section 4). A built skeleton with no Foot joint has no ground value. Joints of any other role produce no contact.
5. **Bind pose.** `Pose::rest()`.

**Notation of the formula blocks of this file.** The notation of the formula blocks of transform-fk.md and ik.md applies: arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `A²` is `A * A`; `vec3.*`, `quat.*` and `math.*` are the operations of GEO and the elementary functions of contracts §10 rule 3, `fk.compose`, `fk.inverse` and `fk.local` are the blocks `fk.world` and `fk.rest_edit` of transform-fk.md, and `math.round_half_even` converts `f64` to an integer by round half to even (contracts §10 rule 7). `retarget.canon` is the block `retarget.map` of retarget-locomotion.md, `array.sort(A, Before)` is a sort by the strict order `Before`, and `array.fold1(A, Op)` is the left-to-right fold that starts from the first element, `((t_1 + t_2) + t_3) + t_4`, which is `fixed_tree_reduce` for at most 1024 terms (data-structures.md §0). The block and the text beside it must agree.


```noema gen.plan
def gen.plan_roll :: quat -> vec3 -> quat -> f64.
gen.plan_roll(WParent, DirectionRel, RSk) :=
    Quat(X, _, _, W) is retarget.canon(quat.mul(quat.mul(quat.conj(fk.align_x(DirectionRel)), quat.conj(WParent)), RSk)),
    2 * math.atan2(X, W).

def gen.plan_head_rel :: quat -> vec3 -> vec3 -> vec3.
gen.plan_head_rel(WParent, HeadParent, Head) := quat.rotate(quat.conj(WParent), vec3.sub(Head, HeadParent)).

def gen.plan_direction_rel :: quat -> vec3 -> vec3.
gen.plan_direction_rel(WParent, Direction) := quat.rotate(quat.conj(WParent), Direction).

def gen.plan_world :: quat -> quat -> quat.
gen.plan_world(WParent, RRest) := quat.mul(WParent, RRest).

def gen.plan_skeleton_rotation :: vec3 -> f64 -> quat.
gen.plan_skeleton_rotation(Direction, Roll) := quat.mul(fk.align_x(Direction), fk.rot_x(Roll)).

def gen.ground_y :: array(f64) -> array(f64) -> option(f64).
gen.ground_y(WorldYs, Radii) :=
    case(array.len(WorldYs), [0 => None(),
         _ => Some(array.fold1(array.map2(gen.clearance, WorldYs, Radii), math.min))]).

def gen.clearance :: f64 -> f64 -> f64.
gen.clearance(WorldY, Radius) := WorldY - Radius.
```

The block restates §1.2 step 2 and the ground of step 4. With `W(p)` the skeleton-space rest rotation of the parent (identity for the root), `R_sk(j) = align_x(direction(j)) ⊗ rot_x(roll(j))`, the parent-relative values are `head_rel = Wᵀ(p) · (head(j) − head(p))`, `direction_rel = Wᵀ(p) · direction(j)` (`Wᵀ` is `conj` of a unit quaternion, applied with GEO's `mul_vec3`), and `roll_rel = 2 · atan2(q.x, q.w)` with `q = canon(conj(align_x(direction_rel)) ⊗ conj(W(p)) ⊗ R_sk(j))`, read left to right, so that `q.w ≥ 0`. `W(j) = W(p) ⊗ R_rest(j)`. The ground is the minimum over the Foot contacts of `world_y(c) − c.radius`, folded left to right in joint order, and `None()` when there is no Foot contact. For the root `head_rel`, `direction_rel` and `roll_rel` are the plan's own values, as the text says.

```noema gen.plan_queries
def gen.has_limb :: plan_joint -> bool.
gen.has_limb(Joint) := limb(Joint) \== None().

def gen.is_foot :: plan_joint -> bool.
gen.is_foot(Joint) := role(Joint) == Foot().

def gen.tail_y :: plan_joint -> f64.
gen.tail_y(Joint) := vec3.y(vec3.add(head(Joint), vec3.scale(length(Joint), direction(Joint)))).

def gen.near :: vec3 -> f64 -> vec3 -> bool.
gen.near(P, Eps, V) := vec3.length(vec3.sub(P, V)) =< Eps.
```

The block restates the queries of step 4 on a plan joint: a Foot joint, the `y` component of its tail (its contact sits at `offset = (length, 0, 0)`, so its skeleton-space rest position is `head + length · direction`), and the closeness of two points.

### 1.3 Skeleton from a point chain

#### type:SkeletonChain — Constructor of a skeleton from an ordered point list

- **Owner:** RIG

```rust
/// `Skeleton::chain(points, names, ids)`: a chain of `points.len() - 1` bones, bone `i` running from
/// `points[i]` to `points[i + 1]`, bone `i` the parent of bone `i + 1`. Pure; ids are caller-derived (ADR-0560, ADR-0565).
impl Skeleton {
    pub fn chain(points: &[Vec3], names: &[RigName], ids: &[Id<Bone>]) -> Result<Skeleton, RigError>;
}
```

Rules, checked in this order, the first failure is returned and nothing is built:

| Rule | Statement | Error |
|---|---|---|
| S1 | `points.len() ≥ 2` and every point is finite with `|x| ≤ GEO_COORD_LIMIT` | `err:rig.invalid_skeleton` (`rule = "too_few_points"` for the count; `err:bone.invalid_geometry` (`field = "head"`) for a point) |
| S2 | `names.len() = points.len() − 1` and `ids.len() = names.len()` | `err:rig.invalid_skeleton` (`rule = "names_count"`) |
| S3 | `points[0]` lies within `RIG_EPS_FRAME` of the origin (the root rule V13) | `err:rig.invalid_skeleton` (`rule = "root_offset"`) |
| S4 | every segment has length in `[RIG_BONE_LENGTH_MIN, RIG_BONE_LENGTH_MAX]` | `err:bone.invalid_geometry` (`field = "length"`) |
| S5 | names are valid `RigName`s and pairwise distinct; `ids` are distinct | `err:bone.name_invalid`, `err:bone.name_taken` |

```noema gen.chain_rules
def gen.chain_rule_names :: array(string).
gen.chain_rule_names := ["too_few_points", "head", "names_count", "root_offset", "length", "name_invalid", "name_taken"].

def gen.point_ok :: vec3 -> bool.
gen.point_ok(P) := vec3.finite(P) and vec3.max_abs(P) =< limit.geo_coord_limit.

def gen.segment_length :: array(vec3) -> u64 -> f64.
gen.segment_length(Points, I) := vec3.length(vec3.sub(array.at(Points, I + 1), array.at(Points, I))).

def gen.segment_ok :: array(vec3) -> u64 -> bool.
gen.segment_ok(Points, I) :=
    gen.segment_length(Points, I) >= rig.bone_length_min and gen.segment_length(Points, I) =< rig.bone_length_max.

def gen.name_ok :: string -> bool.
gen.name_ok(Name) := result.is_ok(rig_name.new(Name)).

def gen.chain_rule_holds :: array(vec3) -> array(string) -> array(id) -> string -> bool.
gen.chain_rule_holds(Points, Names, Ids, Name) :=
    (   Name == "too_few_points" -> array.len(Points) >= 2
    ;   Name == "head" -> array.all(Points, gen.point_ok)
    ;   Name == "names_count" -> array.len(Names) + 1 == array.len(Points) and array.len(Ids) == array.len(Names)
    ;   Name == "root_offset" -> vec3.length(array.at(Points, 0)) =< rig.eps_frame
    ;   Name == "length" -> array.all(array.range(0, array.len(Points) - 1), gen.segment_ok(Points))
    ;   Name == "name_invalid" -> array.all(Names, gen.name_ok)
    ;   (\+ array.has_repeat(Names)) and \+ array.has_repeat(Ids) ).

def gen.chain_rule_fails :: array(vec3) -> array(string) -> array(id) -> string -> bool.
gen.chain_rule_fails(Points, Names, Ids, Name) := \+ gen.chain_rule_holds(Points, Names, Ids, Name).

def gen.chain_failures :: array(vec3) -> array(string) -> array(id) -> array(string).
gen.chain_failures(Points, Names, Ids) := array.filter(gen.chain_rule_fails(Points, Names, Ids), gen.chain_rule_names).

def gen.chain_error_code :: string -> string.
gen.chain_error_code(Name) :=
    (   Name == "too_few_points" or Name == "names_count" or Name == "root_offset" -> "rig.invalid_skeleton"
    ;   Name == "head" or Name == "length" -> "bone.invalid_geometry"
    ;   Name == "name_invalid" -> "bone.name_invalid"
    ;   "bone.name_taken" ).
```

The block restates S1 to S5 in the order of the table, one name per failing check (`too_few_points` and `head` for S1, `names_count` for S2, `root_offset` for S3, `length` for S4, `name_invalid` and `name_taken` for S5); `gen.chain_failures` lists the failing names in that order, so its first element is the reported rule, and `gen.chain_error_code` gives the error code of the table row. A rule that reads `Points[0]` or the segments is evaluated only after `too_few_points`, `head` and `names_count` hold, since the failure of an earlier rule decides the result.

The bones are built by the rules of §1.2 step 2 with role `Other`, side `Centre`, ordinal `i` (the bone's index in
the chain, as `u16`), roll 0 and joint limit `Free` on every bone. The bind pose is `Pose::rest()`, with no IK chains
and no contacts. The rest head of bone `i + 1` equals the rest tail of bone `i` by construction.

### REQ-RIG-040 — A plan builds a skeleton that reproduces the plan exactly

- **Statement:** `build_skeleton` returns a valid skeleton whose bones, chains and contact points carry the values of §1.2 exactly, with the rest world transforms equal to the plan's heads and directions, and whose ids are the caller-derived ids of `PlanIds`.
- **Priority:** must

#### AC-RIG-040.1 — Rest world equals plan

- **Criterion:** For 10,000 random valid plans of up to 256 joints, with plan rolls drawn from (−π, π], the rest world head of every bone equals the plan joint's `head` within 1e-9 m and the rest world +X axis equals the plan direction within 1e-9, and the rest world roll about +X equals the plan roll within 1e-9 rad, modulo 2π (the difference of the two angles is reduced to (−π, π] before the comparison), in 100% of plans.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m, 1e-9 dimensionless and 1e-9 rad)

```formal
statement := all(C, rig.valid_plan_case, all(Sk, skeleton, all(J, u64,
        holds(array.len(joints(plan(C))) =< 256
              and Sk == result.ok(rig.build_skeleton(plan(C), ids(C)))
              and J < array.len(joints(plan(C))))
        => holds(vec3.length(vec3.sub(ik.rest_head(Sk, array.at(ids(C), J)), head(array.at(joints(plan(C)), J)))) =< 1.0e-9
                 and vec3.length(vec3.sub(quat.rotate(rotation(map.get(fk.world(Sk, pose.rest()), array.at(ids(C), J))), Vec3(1.0, 0.0, 0.0)),
                                          direction(array.at(joints(plan(C)), J)))) =< 1.0e-9
                 and f64.abs(math.atan2(math.sin(gen.plan_roll(Quat(0.0, 0.0, 0.0, 1.0), direction(array.at(joints(plan(C)), J)),
                                                                rotation(map.get(fk.world(Sk, pose.rest()), array.at(ids(C), J))))
                                                 - roll(array.at(joints(plan(C)), J))),
                                        math.cos(gen.plan_roll(Quat(0.0, 0.0, 0.0, 1.0), direction(array.at(joints(plan(C)), J)),
                                                                rotation(map.get(fk.world(Sk, pose.rest()), array.at(ids(C), J))))
                                                 - roll(array.at(joints(plan(C)), J))))) =< 1.0e-9)))).
evidence := sampled(gen.ValidPlanRollsInPiRange, 10000).
```

#### AC-RIG-040.2 — Chains and contacts

- **Criterion:** For 10,000 random plans that pass step 1 of §1.2, every limb produces exactly one chain with `links` bones whose contiguity rule C3 holds (ik.md §2), every `Foot` joint produces one contact point with `threshold = 0.002` and `radius` equal to its joint's `contact_radius` exactly, no other joint produces a contact, the chain's pole equals the plan's `pole` verbatim, the chain's default target equals the rest tail of its last link within 1e-9 m, and `ground_y` equals the minimum over the Foot contacts of `world_y(c) − c.radius` within 1e-9 m, in 100% of plans.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.valid_plan_case, all(Sk, skeleton, all(J, u64, all(L, plan_limb, all(Ch, ik_chain,
        holds(result.is_ok(rig.validate_plan(plan(C)))
              and Sk == result.ok(rig.build_skeleton(plan(C), ids(C)))
              and J < array.len(joints(plan(C)))
              and limb(array.at(joints(plan(C)), J)) == Some(L)
              and map.has(ik_chains(Sk), chain_name(L))
              and Ch == map.get(ik_chains(Sk), chain_name(L)))
        => holds(array.len(bones(Ch)) == links(L)
                 and ik.rule_holds(Ch, Sk, "gap")
                 and pole(Ch) == pole(L)
                 and vec3.length(vec3.sub(position(target(Ch)), ik.rest_tail(Sk, array.at(bones(Ch), links(L) - 1)))) =< 1.0e-9))))))
    & all(C, rig.valid_plan_case, all(Sk, skeleton, all(J, u64,
        holds(result.is_ok(rig.validate_plan(plan(C)))
              and Sk == result.ok(rig.build_skeleton(plan(C), ids(C)))
              and J < array.len(joints(plan(C)))
              and role(array.at(joints(plan(C)), J)) == Foot())
        => holds(map.has(contacts(Sk), str.concat(name(array.at(joints(plan(C)), J)), "_contact"))
                 and threshold(map.get(contacts(Sk), str.concat(name(array.at(joints(plan(C)), J)), "_contact"))) == 0.002
                 and radius(map.get(contacts(Sk), str.concat(name(array.at(joints(plan(C)), J)), "_contact")))
                     == contact_radius(array.at(joints(plan(C)), J))))))
    & all(C, rig.valid_plan_case, all(Sk, skeleton,
        holds(result.is_ok(rig.validate_plan(plan(C)))
              and Sk == result.ok(rig.build_skeleton(plan(C), ids(C))))
        => (holds(map.size(ik_chains(Sk)) == array.len(array.filter(gen.has_limb, joints(plan(C)))))
            & holds(map.size(contacts(Sk)) == array.len(array.filter(gen.is_foot, joints(plan(C)))))
            & holds(rig.ground_y(Sk) == gen.ground_y(array.map(gen.tail_y, array.filter(gen.is_foot, joints(plan(C)))),
                                                        array.map(contact_radius, array.filter(gen.is_foot, joints(plan(C))))))))).
evidence := [sampled(gen.PlanPassingStep1, 10000), sampled(gen.PlanPassingStep1, 10000), sampled(gen.PlanPassingStep1, 10000)].
```

#### AC-RIG-040.3 — Invalid plans rejected

- **Criterion:** Plans with two roots (`root_count`), a forward parent index (`parent_index`), a duplicate `(role, side, ordinal)` (`role_ordinal`), a non-unit `direction` (`direction`), a zero `length` (`length`), a `links` value outside `2..=RIG_MAX_CHAIN_BONES` (`links_range`), a limb without a path of single children of `links` joints (`limb_path`), two limbs ending at one joint (`limb_end`), or a limb whose links are not contiguous (`contiguous` for a link that is not a single child of the previous one, `gap` for a gap of at least `RIG_EPS_FRAME` between a link's head and the previous tail) are rejected with `err:rig.invalid_skeleton` (or `err:ik.chain_invalid` for `contiguous` and `gap`) and the matching `details.rule`, in 100% of 1,000 generated cases per rule. The exhaustive test checks every name of this list.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, rig.plan_rule_name, all(P, rig.plan_violating(K),
        (holds(K \== "contiguous" and K \== "gap")
         => holds(rig.validate_plan(P) == Err("rig.invalid_skeleton") and err.detail(rig.validate_plan(P), "rule") == K))
        & (holds(K == "contiguous" or K == "gap")
           => holds(rig.validate_plan(P) == Err("ik.chain_invalid") and err.detail(rig.validate_plan(P), "rule") == K)))).
evidence := exhaustive.
```

#### AC-RIG-040.4 — Plan ids are stable under parameter changes

- **Criterion:** For 10,000 random plans and a random change of `length`, `direction`, `limit` or `pole` of each joint (names and tree unchanged), the ids in `PlanIds` derived by the caller are identical before and after the change, and the bone of each joint keeps its id, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.plan_change_case, all(Sk0, skeleton, all(Sk1, skeleton, all(J, u64,
        holds(Sk0 == result.ok(rig.build_skeleton(plan(C), rig.plan_ids(plan(C))))
              and Sk1 == result.ok(rig.build_skeleton(changed_plan(C), rig.plan_ids(changed_plan(C))))
              and J < array.len(joints(plan(C))))
        => (holds(rig.plan_ids(changed_plan(C)) == rig.plan_ids(plan(C)))
            & holds(map.has(bones(Sk1), array.at(rig.plan_ids(plan(C)), J))
                    and name(map.get(bones(Sk1), array.at(rig.plan_ids(plan(C)), J))) == name(map.get(bones(Sk0), array.at(rig.plan_ids(plan(C)), J))))))))).
evidence := sampled(gen.PlanChange, 10000).
```

#### AC-RIG-040.5 — Point chains

- **Criterion:** For 10,000 random point lists and name and id lists, `Skeleton::chain` returns a skeleton exactly when rules S1 to S5 of §1.3 hold, reports the first failing rule with the error code of §1.3, and for an accepted input every bone's rest head equals its point and every rest tail equals the next point within 1e-9 m, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := all(C, rig.point_chain_case, all(R, result_skeleton, all(F, array(string),
        holds(R == skeleton.chain(points(C), names(C), ids(C))
              and F == gen.chain_failures(points(C), names(C), ids(C)))
        => (holds(result.is_ok(R) == (array.len(F) == 0))
            & (holds(array.len(F) > 0)
               => holds(err.code(R) == gen.chain_error_code(array.at(F, 0))
                        and (err.code(R) \== "rig.invalid_skeleton" or err.detail(R, "rule") == array.at(F, 0))
                        and (err.code(R) \== "bone.invalid_geometry" or err.detail(R, "field") == (array.at(F, 0) == "head" -> "head" ; "length"))))
            & all(I, u64,
                holds(array.len(F) == 0 and I + 1 < array.len(points(C)))
                => holds(vec3.length(vec3.sub(ik.rest_head(result.ok(R), array.at(ids(C), I)), array.at(points(C), I))) =< 1.0e-9
                         and vec3.length(vec3.sub(ik.rest_tail(result.ok(R), array.at(ids(C), I)), array.at(points(C), I + 1))) =< 1.0e-9)))))).
evidence := sampled(gen.PointChainCase, 10000).
```

## 2. Mesh skeleton

### 2.1 Method

The method is **farthest-point geodesic skeleton sampling** (FPGS). It was chosen over Laplacian
contraction and over voxel medial axes because it uses only the mesh's edge graph and Dijkstra
distances, which are deterministic with index tie-breaks, and it bounds the number of joints by an
input parameter (ADR-0559). It is approximate: joints are mesh vertices, and bones follow the
mesh's geodesic structure, not its medial surface.

### 2.2 Input

`skeleton_from_mesh(mesh: &Mesh3, options: MeshSkeletonOptions)` (type in commands.md §2), with
`2 ≤ max_joints ≤ RIG_FPGS_MAX_POINTS` (64) and `min_branch` in `[0.01, 0.5]` as a fraction of the mesh's
bounding diagonal. The mesh must have at least two vertices and a connected edge graph in which every vertex
belongs to an edge (rule `disconnected_mesh`, `too_few_vertices`); otherwise the call fails with
`err:rig.invalid_skeleton` and that rule. The node origin is the root position of the skeleton (step 2).

### 2.3 Steps

1. **Edge graph.** Undirected edges from the triangles, each edge once (vertex pair sorted). Edge weight is the
   Euclidean length of the edge. The graph is connected by rule of §2.2.
2. **Root.** The root joint `J0` is the node origin `o = (0, 0, 0)`. The seed vertex `r` is the vertex nearest to
   `o` (ties: lower index). `r` is not a joint of its own: it is the first vertex of the sampled set, and it belongs to
   the root joint (step 4).
3. **Principal axis.** Let `C` be the population covariance of the vertex positions (mean subtracted, divided by the vertex count).
   The mean and every entry of `C` are sums over the vertex list and are computed by `fixed_tree_reduce(items, +)` over the `V` vertex values, whose tree is `ReductionTree::new(V)` (contracts §10.5, data-structures §0; a fixed tree for every `V`, with the left fold for `V ≤ 1024`).
   The eigenvector `a` of the largest eigenvalue of `C` is computed by the cyclic Jacobi method of §2.4, with
   the sign rule: `a` is negated when `dot(a, Y) < 0`; when `|dot(a, Y)| < RIG_EPS_ANGLE`, it is negated when `dot(a, X) < 0`.
4. **Sampling loop.** Each vertex of the selected set `S` has an owner joint: `owner(r) = J0`. Joints list `J = [J0]`,
   each with a vertex position (the origin for `J0`). Repeat while `|J| < max_joints`:
   - Run multi-source Dijkstra from all vertices of `S` (heap key `(distance, index)`), recording for each vertex
     its distance `d(v)` and its predecessor `pred(v)` on the shortest path to `S`.
   - Pick `v* = argmax_v d(v)` (ties: lower index). If `d(v*) < min_branch · diagonal`, stop.
   - Walk from `v*` along `pred` until a vertex `j` of `S` is reached (the join). Let `k = |J|` be the index of the new
     joint. Every vertex of `S` has an owner, and `owner(j)` is always a joint index: a path vertex is owned by the
     joint whose walk added it, and a joint vertex by itself. The join vertex `j` may be a path vertex; it is not
     a parent, and the parent of the new joint is `owner(j)`, the joint whose region the walk reached. Every vertex
     of the walk other than `j` is added to `S` with `owner = k`, and `v*` is added with `owner = k` as well.
     `J` gains `v*`.
   - Join rule (ADR-0565): every bone parent is a joint, and every bone head is the position of that joint. A path
     vertex that is not a joint never becomes a parent or a bone head. This is the only parent rule of the method.
5. **Bones.** For each joint `k ≥ 1` with parent joint `p = parent(k)` (always a joint, step 4): head = position of `p` (the origin for `J0`),
   tail = position of `k`, `length = |tail − head|`, `direction = (tail − head)/length`. A bone shorter than
   `RIG_BONE_LENGTH_MIN` fails with `err:rig.invalid_skeleton` (`rule = "degenerate_joint"`). The root bone has head
   `o` (the node origin), direction `a` (step 3), and length `max(RIG_BONE_LENGTH_MIN, 0.5 · max_k dot(p_k − o, a))`
   where the maximum is taken over the non-root joints `p_k` and `0.1 · diagonal` replaces a non-positive maximum.
   The root bone is therefore rooted at the node origin (rule V13).
6. **Roles.** The root bone has role `Root`. A child of the root whose direction has `dot(direction, a) ≥ cos(30°)`
   has role `Spine`. A leaf whose head is at the root's height or lower (`dot(head − o, (0, 1, 0)) ≤ 0`) has role
   `Other`. All other bones have role `Other`. Sides are `Centre` for all bones. Ordinals are assigned in joint order per role.
7. **Limits.** Every bone's joint is `Free` for the root and `Ball { swing_y: 0.8, swing_z: 0.8, twist_min: −pi, twist_max: pi }`
   otherwise. These are the generic limits of this generator.

The result is a skeleton (bind pose `Pose::rest()`, no IK chains, no contacts). The caller may add chains and
contacts with the commands of commands.md.

Two numeric values of step 5 and step 6 are not written as clauses. The role test of step 6 compares `dot(direction, a)` with the constant `0.8660254037844387`, a decimal literal and so the `f64` nearest to `cos(30°)`, with no libm call. A constant formed by a cosine could differ in the last bit and move a direction that sits on the boundary from `Spine` to `Other`. The root bone length of step 5 is stated completely in the text and is not repeated as a clause here.

### 2.4 Cyclic Jacobi eigen decomposition

Input: symmetric `3 × 3` matrix `A` (the covariance `C`), `V = I`.

```text
for sweep = 1 .. 50:
    off = sqrt(2 · (a01² + a02² + a12²))
    if off ≤ 1e-12 · (a00 + a11 + a22): stop
    for (p, q) in [(0,1), (0,2), (1,2)]:               // fixed pivot order within a sweep
        if a_pq = 0: continue
        θ = (a_qq − a_pp) / (2 · a_pq)
        t = sign(θ) / (|θ| + sqrt(θ² + 1))             // sign(0) = +1
        c = 1 / sqrt(t² + 1);  s = t · c
        a_pp ← a_pp − t · a_pq ;  a_qq ← a_qq + t · a_pq ;  a_pq ← 0
        for r in {0, 1, 2} \ {p, q}:
            a_rp ← c · a_rp − s · a_rq ;  a_rq ← c · a_rq + s · a_rp ;  (both symmetric entries updated)
        for r in {0, 1, 2}:
            v_rp ← c · v_rp − s · v_rq ;  v_rq ← c · v_rq + s · v_rp
```

The eigenvalues are the diagonal `λ_i = a_ii` and the eigenvector of `λ_i` is column `i` of `V`. Columns are ordered by
descending `λ`; two eigenvalues with `|λ_i − λ_j| ≤ 1e-12 · trace(A)` are ordered by lower column index. The
axis is column 0 of that order. Only `+`, `−`, `×`, `÷` and `sqrt` are used, which contracts §10 rule 2 permits.

```noema gen.jacobi
def gen.jacobi_off :: f64 -> f64 -> f64 -> f64.
gen.jacobi_off(A01, A02, A12) := math.sqrt(2 * (A01 * A01 + A02 * A02 + A12 * A12)).

def gen.jacobi_converged :: f64 -> f64 -> f64 -> f64 -> bool.
gen.jacobi_converged(Off, A00, A11, A22) := Off =< 1e-12 * (A00 + A11 + A22).

def gen.sign :: f64 -> f64.
gen.sign(Theta) := ( Theta < 0 -> -1 ; 1 ).

def gen.jacobi_angle :: f64 -> f64 -> f64 -> rotation.
gen.jacobi_angle(App, Aqq, Apq) :=
    Theta is (Aqq - App) / (2 * Apq),
    T is gen.sign(Theta) / (math.abs(Theta) + math.sqrt(Theta * Theta + 1)),
    C is 1 / math.sqrt(T * T + 1),
    S is T * C,
    Jacobi(T, C, S, App - T * Apq, Aqq + T * Apq).
```

The block restates the part of the pivot step of §2.4 that the text fixes: `off = sqrt(2 · (a01² + a02² + a12²))`, the stop test `off ≤ 1e-12 · (a00 + a11 + a22)` before a sweep, and for a pivot `(p, q)` with `a_pq ≠ 0` the values `θ = (a_qq − a_pp) / (2 · a_pq)`, `t = sign(θ) / (|θ| + sqrt(θ² + 1))` (with `sign(0) = +1`, and `sign(θ)` taken as the `f64` ±1), `c = 1 / sqrt(t² + 1)`, `s = t · c`, and the new diagonal entries `a_pp − t · a_pq` and `a_qq + t · a_pq`. The pivot order `(0,1), (0,2), (1,2)` and the cap of 50 sweeps are the text's. The updates of the two remaining rows or columns of `A` and of the eigenvector matrix `V` are **not** written as clauses. Each pair is computed from the values of the sweep before the pair, as the standard Jacobi rotation does: `a_rp ← c · a_rp − s · a_rq` and `a_rq ← c · a_rq + s · a_rp` both read the old `a_rp` and `a_rq`, and the same holds for `v_rp` and `v_rq`. The ordering of the eigenvalues and the sign rule of the axis are the text's and are not restated.

### REQ-RIG-041 — Mesh skeletons are valid, bounded, deterministic and centred in the mesh

- **Statement:** `skeleton_from_mesh` returns a valid skeleton with at most `max_joints` joints, whose root is at the node origin, whose other joints are mesh vertices, and whose construction is a pure function of its inputs.
- **Priority:** must

#### AC-RIG-041.1 — Validity and bounds

- **Criterion:** For 10,000 random connected meshes with 100 to 5,000 vertices (closed and with holes) and 2 to 64 requested joints, the result passes the validation of pixels-validation.md §2 with zero errors, has at most `max_joints` joints, and has its root bone head at the node origin within `RIG_EPS_FRAME`, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.mesh_skeleton_case, all(Sk, skeleton,
        holds(mesh.is_connected(mesh(C)) and 100 =< mesh.vertex_count(mesh(C)) and mesh.vertex_count(mesh(C)) =< 5000
              and 2 =< max_joints(options(C)) and max_joints(options(C)) =< 64
              and Sk == result.ok(rig.skeleton_from_mesh(mesh(C), options(C))))
        => (holds(array.len(rig.rule_issues(Sk, ["V01", "V02", "V03", "V04", "V05", "V06", "V07", "V08", "V09", "V10", "V11", "V12", "V13", "V14", "V15", "V16"])) == 0)
            & holds(map.size(bones(Sk)) =< max_joints(options(C)))
            & holds(vec3.length(head(array.at(export_order(Sk), 0))) =< rig.eps_frame)))).
evidence := sampled(gen.ConnectedMeshWithHoles, 10000).
```

#### AC-RIG-041.2 — Joints are mesh vertices

- **Criterion:** For 10,000 random connected meshes, every joint other than the root equals the position of some mesh vertex within 1e-9 m, the root joint is the origin, and the seed vertex of step 2 is the first vertex of the sampled set, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := all(C, rig.mesh_skeleton_case, all(Sk, skeleton, all(K, u64,
        holds(mesh.is_connected(mesh(C)) and Sk == result.ok(rig.skeleton_from_mesh(mesh(C), options(C)))
              and 1 =< K and K < map.size(bones(Sk)))
        => holds(array.any(mesh.vertices(mesh(C)),
                           gen.near(fk.world_tail(map.get(fk.world(Sk, pose.rest()), id(array.at(export_order(Sk), K))), array.at(export_order(Sk), K)), 1.0e-9))))))
    & all(C, rig.mesh_skeleton_case, all(Sk, skeleton, all(I, u64,
        holds(mesh.is_connected(mesh(C)) and Sk == result.ok(rig.skeleton_from_mesh(mesh(C), options(C)))
              and I == array.at(gen.sampled_set(mesh(C), options(C)), 0))
        => (holds(head(array.at(export_order(Sk), 0)) == Vec3(0.0, 0.0, 0.0))
            & all(V, u64,
                holds(V < mesh.vertex_count(mesh(C)))
                => holds(vec3.length(mesh.vertex(mesh(C), I)) < vec3.length(mesh.vertex(mesh(C), V))
                         or (vec3.length(mesh.vertex(mesh(C), I)) == vec3.length(mesh.vertex(mesh(C), V)) and I =< V))))))).
evidence := [sampled(gen.ConnectedMesh, 10000), sampled(gen.ConnectedMesh, 10000)].
```

#### AC-RIG-041.3 — Centring (subjective with measurable sibling)

- **Criterion:** Subjective: a reviewer viewing the rest-pose skeleton drawn over the mesh for the 20 reference meshes of the verification set judges that every limb-like protrusion has a bone running through its centre line, using the rubric "a bone lies inside the protrusion's cross-section at mid-length". Reference material: the verification set of TEST-RIG-016, rendered by the canonical renderer. This AC is bounded by AC-RIG-041.1 and AC-RIG-041.2, which are measurable.
- **Verification:** human-visual
- **Class:** subjective

```test
kind := human_visual.
procedure := ["view the rest-pose skeleton drawn over the mesh for each of the 20 reference meshes of the verification set of TEST-RIG-016, rendered by the canonical renderer", "for each limb-like protrusion, judge with the rubric 'a bone lies inside the protrusion's cross-section at mid-length'"].
expect := [limb_like_protrusions_with_centre_line_bone == limb_like_protrusions_total, reference_meshes_checked == 20].
```

#### AC-RIG-041.4 — Disconnected meshes are rejected

- **Criterion:** For 10,000 random meshes made of two or more connected components, or containing an isolated vertex, `skeleton_from_mesh` fails with `err:rig.invalid_skeleton` and `details.rule = "disconnected_mesh"` in 100% of cases, and no skeleton is produced.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.mesh_skeleton_case,
        holds(mesh.vertex_count(mesh(C)) >= 2
              and ((\+ mesh.is_connected(mesh(C))) or mesh.has_isolated_vertex(mesh(C))))
        => holds(rig.skeleton_from_mesh(mesh(C), options(C)) == Err("rig.invalid_skeleton")
                 and err.detail(rig.skeleton_from_mesh(mesh(C), options(C)), "rule") == "disconnected_mesh")).
evidence := sampled(gen.DisconnectedMesh, 10000).
```

#### AC-RIG-041.5 — Jacobi axis is reproducible

- **Criterion:** For 10,000 random symmetric 3 by 3 matrices and for 1,000 spherical point sets (equal eigenvalues), the Jacobi procedure of §2.4 returns the same axis bit for bit on native x86-64, native aarch64 and wasm32 across two runs, and the axis of the sphere set is the column selected by the tie rule, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(10000, symmetric_3_by_3_matrix), generated(1000, spherical_point_set_equal_eigenvalues)].
do := [jacobi_axis_run_1(), jacobi_axis_run_2()].
expect := [axis_bit_identical_across_two_runs == true, axis_bit_identical_native_x86_64_aarch64_wasm32 == true, sphere_axis_is_tie_rule_column == true].
```

#### AC-RIG-041.6 — Every bone parent is a joint and joins through path vertices (tolerance 1e-9 m)

- **Criterion:** For 10,000 random connected meshes with 2 to 64 requested joints, every bone of the result has a parent bone whose head is a joint position, the head of every bone equals the position of its parent joint within 1e-9 m, and every joint joined through a walk of at least one path vertex (the join vertex `j` is a path vertex of `S`) produces a bone whose parent is `owner(j)`, in 100% of cases. A fixed test mesh in which the second joint joins through a path vertex is included, and its bone parent is checked to be the joint that owns that vertex.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := all(C, rig.mesh_skeleton_case, all(Sk, skeleton, all(K, u64,
        holds(mesh.is_connected(mesh(C)) and 2 =< max_joints(options(C)) and max_joints(options(C)) =< 64
              and Sk == result.ok(rig.skeleton_from_mesh(mesh(C), options(C)))
              and 1 =< K and K < array.len(gen.joint_parents(mesh(C), options(C))))
        => (holds(parent(array.at(export_order(Sk), K)) == Some(id(array.at(export_order(Sk), array.at(gen.joint_parents(mesh(C), options(C)), K))))
                  and vec3.length(vec3.sub(head(array.at(export_order(Sk), K)),
                                           array.at(gen.joint_positions(mesh(C), options(C)), array.at(gen.joint_parents(mesh(C), options(C)), K)))) =< 1.0e-9)
            & (holds(gen.join_is_path_vertex(mesh(C), options(C), K))
               => holds(array.at(gen.joint_parents(mesh(C), options(C)), K) == gen.join_owner(mesh(C), options(C), K)))))))
    & holds(gen.join_is_path_vertex(gen.path_join_fixture_mesh(), gen.path_join_fixture_options(), 1)
            and parent(array.at(export_order(result.ok(rig.skeleton_from_mesh(gen.path_join_fixture_mesh(), gen.path_join_fixture_options()))), 1))
                == Some(id(array.at(export_order(result.ok(rig.skeleton_from_mesh(gen.path_join_fixture_mesh(), gen.path_join_fixture_options()))),
                                    gen.join_owner(gen.path_join_fixture_mesh(), gen.path_join_fixture_options(), 1))))).
evidence := [sampled(gen.ConnectedMeshJoints, 10000), concrete].
```

## 3. Automatic weights

### 3.1 Method

The method is **geodesic falloff weights** (ADR-0553). For bone `b` with rest segment `S_b` (bind pose,
skeleton space) and length `ℓ_b`, each vertex `v` has the geodesic distance

```text
g_b(v) = min( d_E(v, S_b),  min_{u adjacent to v} ( g_b(u) + |u − v| ) )
```

computed by Dijkstra with heap key `(g, index)`, initial values `g_b(v) = d_E(v, S_b)` (Euclidean distance
to the segment) for every vertex. `g_b` is finite for every vertex, so no vertex is left without a
distance, even on disconnected meshes.

The raw weight is evaluated in a shifted logarithmic scale, so that no weight underflows:

```text
σ_b   = 0.5 · max(ℓ_b, RIG_BONE_LENGTH_MIN)
x_b(v) = −( g_b(v) / σ_b )²                       // log of the raw weight, finite for every g
m(v)   = max_b x_b(v)                              // extremum: fixed_tree_reduce(items, max) over the bones in ascending export index, tree ReductionTree::new(|bones|) (data-structures §0)
ω'_b(v) = exp( x_b(v) − m(v) )                     // in (0, 1]; equals ω_b(v) / ω_max(v) in exact arithmetic
```

Entries with `ω'_b(v) < 1e-4` are dropped; the largest entry `ω' = 1` is never dropped. The remaining entries are
normalised by the rule of skinning.md §4.1, which is invariant under the common scale that `exp(−m(v))`
represents. The result is exact for every finite `g`, including values for which `ω_b(v)` itself underflows
to zero in double precision.

```noema gen.weights
def gen.sigma :: f64 -> f64.
gen.sigma(Length) := 0.5 * math.max(Length, rig.bone_length_min).

def gen.log_weight :: f64 -> f64 -> f64.
gen.log_weight(G, Sigma) := -((G / Sigma) * (G / Sigma)).

def gen.shifted_weight :: f64 -> f64 -> f64.
gen.shifted_weight(X, M) := math.exp(X - M).

def gen.vertex_weights :: array(id) -> array(f64) -> array(f64) -> array(infl).
gen.vertex_weights(Bones, Gs, Sigmas) :=
    Xs is array.map2(gen.log_weight, Gs, Sigmas),
    M is array.fold1(Xs, math.max),
    Raw is array.map2(gen.raw_entry(M), Bones, Xs),
    skin.normalise(array.filter(gen.kept, Raw)).

def gen.raw_entry :: f64 -> id -> f64 -> raw_entry.
gen.raw_entry(M, B, X) := Raw(B, gen.shifted_weight(X, M)).

def gen.kept :: raw_entry -> bool.
gen.kept(Raw(_, W)) := W >= 1e-4.
```

The block restates §3.1 for one vertex, given its geodesic distance `g_b(v)` to every bone, the bones in ascending export index, and `σ_b = 0.5 · max(ℓ_b, RIG_BONE_LENGTH_MIN)`: `x_b(v) = −(g_b(v) / σ_b)²` with the square as one product, `m(v)` the maximum of the `x_b(v)` folded left to right over the bones in ascending export index, `ω'_b(v) = exp(x_b(v) − m(v))` (`exp` of contracts §10 rule 3), the entries with `ω' < 1e-4` dropped (the largest has `ω' = exp(0) = 1` and is never dropped), and the rest normalised by `skin.normalise`. The geodesic distance `g_b(v)` itself, a Dijkstra with the heap key `(g, index)` that starts from the Euclidean distance `d_E(v, S_b)` to the segment, is not written as a clause here: its relaxation `g_b(u) + |u − v|` is the text's, but the Euclidean distance to a segment is `skin.closest_on_segment` of skinning.md, defined there.

```noema gen.weight_queries
def gen.far_from_segment :: mesh -> skeleton -> u64 -> id -> id -> bool.
gen.far_from_segment(Mesh, Skel, V, B, C) :=
    P is mesh.vertex(Mesh, V),
    (   C == B -> true
    ;   vec3.length(vec3.sub(P, skin.closest_on_segment(P, ik.rest_head(Skel, C), ik.rest_tail(Skel, C))))
            >= 2.5 * gen.sigma(length(map.get(bones(Skel), C))) ).

def gen.on_segment_of :: mesh -> skeleton -> u64 -> id -> bool.
gen.on_segment_of(Mesh, Skel, V, B) :=
    P is mesh.vertex(Mesh, V),
    vec3.length(vec3.sub(P, skin.closest_on_segment(P, ik.rest_head(Skel, B), ik.rest_tail(Skel, B)))) =< limit.geo_eps_pos.
```

The block restates the two vertex conditions of AC-RIG-042.2 on the bind segments: the vertex lies on the segment of `b` (Euclidean distance at most `GEO_EPS_POS`), and for every other bone `c` its Euclidean distance `d_E(v, S_c)` to the segment of `c` is at least `2.5 · σ_c`.



`auto_weights(mesh, skeleton_bind_pose, skeleton)` requires `|bones| ≤ RIG_AUTO_MAX_BONES` (64) and
`|vertices| ≤ RIG_AUTO_WEIGHT_MAX_VERTICES` (262 144); larger inputs return `err:skin.auto_failed` with
`details.rule` = `"limit"`. Cost is `O(B · (V log V + E))`. Disconnected meshes are accepted (§3.1).

The limit applies to the inline and the job path alike, and it is below `MAX_MESH_VERTICES` (1 048 576). A mesh of
`MAX_MESH_VERTICES` vertices is therefore **not** admitted by `cmd:skin.auto_weights`: it is refused with
`err:skin.auto_failed` (`rule = "limit"`) before any job is created. The largest admitted vertex count is
`RIG_AUTO_WEIGHT_MAX_VERTICES` = 262 144, and a mesh of exactly that many vertices with at most `RIG_AUTO_MAX_BONES`
bones is admitted (AC-RIG-042.5). Skinning evaluation (`qry:skin.deform`) is not limited by this value (skinning.md §9).

A skeleton with zero bones is refused before any computation, with `err:rig.invalid_skeleton` (`rule` = `empty`,
commands.md §1.6). `m(v)` of §3.1 is a maximum over the bones, a reduction that is defined only for `|bones| ≥ 1`; the refusal
is the only result for an empty skeleton, and no influence list is produced for it.

### 3.3 Job steps of RigAutoWeights

`RigAutoWeights` (architecture/effects-jobs.md §3.2; ADR-0567) is run as resumable steps `step(JobState) -> Step`
(contracts §14). The owner's work unit (ADR-1070) is **one vertex-bone pair `(v, b)` evaluated**. The job counts units as
follows, and every step reports at most `JOB_STEP_BUDGET_UNITS` = 2^20 units:

- **Phase G (per bone, in ascending bone order).** Dijkstra of §3.1 for bone `b` over all `V` vertices. One unit is
  counted for each vertex finalised by a heap pop (`V` units per bone) and for each examined edge end of a finalised
  vertex (`2E` units per bone, `E` the number of distinct undirected edges of §2.3). Finalising the distance `g_b(v)`
  evaluates the log weight `x_b(v) = −(g_b(v) / σ_b)²` of that pair.
- **Phase W (over all vertices, in ascending vertex order).** One unit per pair `(v, b)` whose normalised weight is
  emitted through §3.1 (`V` units per bone, one per bone-vertex pair with `m(v)` known).

Total units for a mesh and skeleton: `|bones| · (2 · |vertices| + 2 · E)`, exactly. A step may stop between any two units;
the job state holds the heap and distance array of the current bone, the position in the edge list, and the matrix
`x` of `|bones| × |vertices|` log weights needed to compute `m(v)` before phase W. The matrix is at most
`RIG_AUTO_MAX_BONES · RIG_AUTO_WEIGHT_MAX_VERTICES · 8` bytes = 128 MiB, which with the mesh input (at most
`MAX_MESH_TRIANGLES` triangles and `RIG_AUTO_WEIGHT_MAX_VERTICES` vertices) stays below `JOB_BYTE_BUDGET_BROWSER`
(256 MiB, PERF). The job result is the `SkinWeights` of §3.1, installed under cmd:skin.auto_weights.

### REQ-RIG-042 — Automatic weights are bounded, normalised and geometrically sensible

- **Statement:** `auto_weights` returns a valid `SkinWeights` (INV-RIG-003) whose weight on bone `b` decreases with the geodesic distance to `S_b` as defined in §3.1, and which is a pure function of its inputs.
- **Priority:** must

#### AC-RIG-042.1 — Validity

- **Criterion:** For 10,000 random meshes (connected or not) and skeletons within the limits, the output satisfies INV-RIG-003 (1 to 4 influences, sum 1 within 1e-12, sorted by `Id<Bone>`, distinct bones) for every vertex, in 100% of vertices.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.auto_weights_case, all(Sw, skin_weights,
        holds(Sw == result.ok(skin.auto_weights(mesh(C), bind_pose(skeleton(C)), skeleton(C))))
        => all(V, u64,
            holds(V < mesh.vertex_count(mesh(C)))
            => (holds(array.len(skin.influences_at(Sw, V)) >= 1 and array.len(skin.influences_at(Sw, V)) =< 4
                      and f64.abs(array.fold1(array.map(weight, skin.influences_at(Sw, V)), f64.add) - 1.0) =< 1.0e-12)
                & all(J, u64,
                    holds(J < array.len(skin.influences_at(Sw, V)))
                    => holds(map.has(bones(skeleton(C)), bone_of(array.at(skin.influences_at(Sw, V), J)))
                             and 0.0 =< weight(array.at(skin.influences_at(Sw, V), J)) and weight(array.at(skin.influences_at(Sw, V), J)) =< 1.0))
                & all(J, u64,
                    holds(J + 1 < array.len(skin.influences_at(Sw, V)))
                    => holds(id.lt(bone_of(array.at(skin.influences_at(Sw, V), J)), bone_of(array.at(skin.influences_at(Sw, V), J + 1))))))))).
evidence := sampled(gen.AutoWeightsCase, 10000).
```

#### AC-RIG-042.2 — Nearest segment dominates

- **Criterion:** For 10,000 random configurations, a vertex `v` on the segment of bone `b` whose Euclidean distance to the segment of every other bone `c` is at least `2.5 · σ_c` has `b` as its strictly largest influence with normalised weight at least 0.89, in 100% of cases. Derivation: `g_c(v) ≥ d_E(v, S_c) ≥ 2.5 σ_c`, so each other raw weight is at most `exp(−6.25) ≈ 0.0019`; with at most 63 other bones their sum is at most 0.122, and `ω_b(v) = 1`, so `w_b ≥ 1 / 1.122 ≥ 0.891`.
- **Verification:** property
- **Class:** approximate (tolerance: weight at least 0.89, which exceeds the required 0.5)

```formal
statement := all(C, rig.auto_weights_case, all(Sw, skin_weights, all(B, id(bone), all(V, u64,
        holds(Sw == result.ok(skin.auto_weights(mesh(C), bind_pose(skeleton(C)), skeleton(C)))
              and V < mesh.vertex_count(mesh(C))
              and gen.on_segment_of(mesh(C), skeleton(C), V, B)
              and array.all(map.keys(bones(skeleton(C))), gen.far_from_segment(mesh(C), skeleton(C), V, B)))
        => (holds(skin.weight_of(skin.influences_at(Sw, V), B) >= 0.89)
            & all(J, u64,
                holds(J < array.len(skin.influences_at(Sw, V)) and bone_of(array.at(skin.influences_at(Sw, V), J)) \== B)
                => holds(weight(array.at(skin.influences_at(Sw, V), J)) < skin.weight_of(skin.influences_at(Sw, V), B)))))))).
evidence := sampled(gen.OnSegmentConfiguration, 10000).
```

#### AC-RIG-042.3 — Determinism and log-scale exactness

- **Criterion:** For 1,000 random inputs, two runs in one process and runs on native x86-64, native aarch64 and wasm32 return identical `SkinWeights` values (bit-identical weights), in 100% of inputs. For 1,000 random vertices with `g_b(v) / σ_b = 100` for every bone, every `ω'_b(v)` equals 1, so the kept entries are the four lowest-`Id<Bone>` bones (ties of §4.1), each with weight 1/4 within 1e-12, and the sum is 1, in 100% of cases; no vertex is left without influences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(1000, random_input), generated(1000, vertex_with_g_over_sigma_100)].
do := [run_twice_in_one_process(), run_on_native_x86_64_aarch64_wasm32()].
expect := [skin_weights_bit_identical == true, lowest_four_bones_kept == true, weights_one_quarter_within_1e-12 == true, sum_one == true, no_vertex_without_influences == true].
```

#### AC-RIG-042.4 — Job steps are bounded and counted exactly

- **Criterion:** For 1,000 random meshes and skeletons above `RIG_JOB_VERTEX_THRESHOLD` and within the limits of §3.2, run as `RigAutoWeights` steps, every step reports at most `JOB_STEP_BUDGET_UNITS` = 1 048 576 units, and the sum of the units reported over the job equals `|bones| · (2 · |vertices| + 2 · E)` exactly (§3.3), in 100% of cases. The job result equals the inline result bit for bit (AC-RIG-083.5).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.auto_weights_job_case, all(Steps, array(job_step),
        holds(mesh.vertex_count(mesh(C)) > limit.rig_job_vertex_threshold
              and mesh.vertex_count(mesh(C)) =< limit.rig_auto_weight_max_vertices
              and map.size(bones(skeleton(C))) =< limit.rig_auto_max_bones
              and Steps == rig.auto_weights_job_steps(mesh(C), skeleton(C)))
        => (all(S, u64,
                holds(S < array.len(Steps))
                => holds(job.step_units(array.at(Steps, S)) =< 1048576))
            & holds(array.fold1(array.map(job.step_units, Steps), i64.add)
                    == map.size(bones(skeleton(C))) * (2 * mesh.vertex_count(mesh(C)) + 2 * mesh.edge_count(mesh(C)))))))
    & all(C, rig.auto_weights_job_case,
        holds(mesh.vertex_count(mesh(C)) > limit.rig_job_vertex_threshold
              and mesh.vertex_count(mesh(C)) =< limit.rig_auto_weight_max_vertices
              and map.size(bones(skeleton(C))) =< limit.rig_auto_max_bones)
        => holds(skin.bits(rig.auto_weights_job_result(mesh(C), skeleton(C))) == skin.bits(skin.auto_weights(mesh(C), bind_pose(skeleton(C)), skeleton(C))))).
evidence := [sampled(gen.AutoWeightsJobCase, 1000), sampled(gen.AutoWeightsJobCase, 1000)].
```

#### AC-RIG-042.5 — Admitted vertex count

- **Criterion:** For a skeleton of 64 bones and meshes of `RIG_AUTO_WEIGHT_MAX_VERTICES` (262 144) and of `RIG_AUTO_WEIGHT_MAX_VERTICES + 1` vertices, and for a mesh of `MAX_MESH_VERTICES` (1 048 576) vertices, `cmd:skin.auto_weights` admits the first and refuses the second and third with `err:skin.auto_failed` (`rule = "limit"`), refusing before any job is created, in 100% of 100 trials per size.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.auto_weights_size_case, all(R, cmd_result,
        holds(map.size(bones(skeleton(C))) == 64
              and R == cmd:skin.auto_weights(document(C), asset(C), node(C), options(C), state(C)))
        => ((holds(mesh.vertex_count(mesh(C)) == limit.rig_auto_weight_max_vertices) => holds(result.is_ok(R)))
            & (holds(mesh.vertex_count(mesh(C)) == limit.rig_auto_weight_max_vertices + 1
                     or mesh.vertex_count(mesh(C)) == limit.geo_max_mesh_vertices)
               => holds(R == Err("skin.auto_failed")
                        and err.detail(R, "rule") == "limit"
                        and state_hash(cmd.state_after(R, state(C))) == state_hash(state(C))))))).
evidence := sampled(gen.AutoWeightsSizeCase, 300).
```

## Testing requirements

TEST-RIG-015 and TEST-RIG-016 in [tests.md](tests.md).
