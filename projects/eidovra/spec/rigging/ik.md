# Inverse kinematics: chains, targets, poles, analytic two-bone and FABRIK solvers

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md). Forward
kinematics and limits: [transform-fk.md](transform-fk.md). Commands: [commands.md](commands.md).

IK chains are authored on the skeleton (`Skeleton::ik_chains`). A pose may override their target
(`Pose::ik`). Chains are solved inside the evaluation of transform-fk.md §5 (step E3), after forward
kinematics and before joint limits. The solvers produce rotations and positions; the flags `reached` and
`error` are computed once, in step E5 from the evaluated world transforms (§4.7).

## 1. Types

Chains and contact points have no `Id` and no id prefix (data-model/prefixes.md §1.1 lists them as values inside
the Skeleton payload). A chain is identified in its skeleton by its `name`, a `RigName` unique within the skeleton
(data-structures.md §2.1). `Skeleton::ik_chains` is an `OrdMap<RigName, IkChain>`, `Pose::ik` is keyed by the same
names, and the commands address a chain by name (commands.md §4.3). A rename is a change of key made by
`cmd:ik.chain_update`. Contact points are keyed the same way (data-structures.md §6).

### type:IkChain — An ordered chain of bones solved toward a target

- **Owner:** RIG

```rust
/// Stored in `Skeleton::ik_chains` under its `name`. `bones` lists the links from root to end effector:
/// `bones[0]` is the root link, `bones.last()` the end-effector link. Consecutive bones are parent and
/// child (the child's parent is the previous bone), and the child's rest head coincides with the parent's
/// rest tail (within RIG_EPS_FRAME; rule C3 of section 2 of this file).
#[derive(Clone, Debug, PartialEq)]
pub struct IkChain {
    pub name: RigName,                  // unique within the skeleton
    pub bones: Vec<Id<Bone>>,           // len 2..=RIG_MAX_CHAIN_BONES
    pub solver: IkSolver,
    pub target: IkTarget,               // authored default
    pub pole: Option<PoleTarget>,       // bend-plane point; used by both solvers (REQ-RIG-022)
    pub weight: f64,                    // in [0, 1]; blend between input and solved rotations (section 5)
    pub iterations: u32,                // FABRIK only; in [1, RIG_IK_MAX_ITERATIONS]
    pub tolerance: f64,                 // metres; in RIG_IK_TOLERANCE_RANGE
}
```

### type:IkSolver — Solver of an IK chain

- **Owner:** RIG

```rust
/// `TwoBone` requires exactly two links (`bones.len() == 2`) and a `Free` elbow joint (rule C8).
/// `Fabrik` accepts 2 to 32 links. CCD is not provided (ADR-0551).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IkSolver { TwoBone, Fabrik }
```

### type:IkTarget — Authored target of an IK chain

- **Owner:** RIG

```rust
/// Skeleton-space position (metres, finite, |x| <= GEO_COORD_LIMIT) and an optional end-effector
/// orientation. The orientation constrains only the roll of the end-effector link (section 3.1).
#[derive(Clone, Debug, PartialEq)]
pub struct IkTarget {
    pub position: Vec3,
    pub orientation: Option<Quat>,
}
```

### type:PoleTarget — Pole point that fixes the bend plane of a chain

- **Owner:** RIG

```rust
/// Skeleton-space point. The bend plane of a chain contains the root joint, the end effector and this
/// point. GRM supplies it (generation.md section 1.1); RIG never computes a pole from a sign rule.
#[derive(Clone, Debug, PartialEq)]
pub struct PoleTarget {
    pub position: Vec3,
}
```

### type:IkReport — Result of solving one chain

- **Owner:** RIG

```rust
/// One per enabled chain in an `Evaluation`, in ascending `RigName` order.
/// `reached` and `error` are computed in step E5 of transform-fk.md section 5 from the final world
/// transforms W², after the weight blend (section 5) and after the joint limits (step E4).
#[derive(Clone, Debug, PartialEq)]
pub struct IkReport {
    pub chain: RigName,
    pub reached: bool,        // error <= tolerance of the chain
    pub iterations: u32,      // 1 for TwoBone; FABRIK passes executed
    pub error: f64,           // metres: |tail_world(end link) − T_eff| from W²
    pub limited: bool,        // a joint limit changed a rotation of this chain (step E4)
}
```

## 2. Chain validity

A chain is valid when all of the following hold. Failure of any one returns `err:ik.chain_invalid`
with `details.rule` set to the rule name in brackets.

| Rule | Statement |
|---|---|
| C1 | `bones` has 2 to 32 entries, all distinct, all in the skeleton (`[len]`, `[member]`, `[distinct]`). |
| C2 | For `i ≥ 1`, `bones[i].parent == Some(bones[i-1])` (`[contiguous]`). |
| C3 | For `i ≥ 1`, the rest head of `bones[i]` equals the rest tail of `bones[i-1]` within `RIG_EPS_FRAME` (`[gap]`). |
| C4 | `solver == TwoBone` implies `bones.len() == 2` (`[two_bone_links]`). |
| C5 | `weight` is in `[0, 1]`, `iterations` in `[1, 256]` and `tolerance` in `[1e-9, 1e-3]`, all finite (`[range]`). |
| C6 | No bone of the chain is the root of the skeleton's bone forest unless it is `bones[0]` (`[root_link]`). |
| C7 | `target.position` and `pole.position` (when present) are finite and within `GEO_COORD_LIMIT` (`[finite]`). |
| C8 | `solver == TwoBone` implies that the joint of `bones[1]` is `JointLimit::Free` (`[elbow_limit]`). The limit of `bones[0]` is applied by E4 and reported (ADR-0561). |
| O1 | When `target.orientation` is `Some(o)`, every component of `o` is finite and `| |o| − 1 | ≤ GEO_EPS_UNIT` (`[orientation_unit]`). `o` is checked, never normalised. The same check applies to `IkTargetState.orientation` in `cmd:pose.set_ik_target` (commands.md §4.6). |

Rules are checked in the order C1 to C8, then O1. The orientation constrains only the roll of the end-effector link
(section 3.1), and the solver uses `o · Y` only for a unit `o`, which is why O1 is required.

```noema ik.validity
def ik.rule_names :: array(string).
ik.rule_names := ["len", "member", "distinct", "contiguous", "gap", "two_bone_links", "range", "root_link", "finite", "elbow_limit", "orientation_unit"].

def ik.in_skeleton :: skeleton -> id -> bool.
ik.in_skeleton(Skel, B) := map.has(bones(Skel), B).

def ik.rest_head :: skeleton -> id -> vec3.
ik.rest_head(Skel, B) :=
    Rigid(_, P) is map.get(fk.world(Skel, pose.rest()), B),
    P.

def ik.rest_tail :: skeleton -> id -> vec3.
ik.rest_tail(Skel, B) :=
    fk.world_tail(map.get(fk.world(Skel, pose.rest()), B), map.get(bones(Skel), B)).

def ik.linked :: array(id) -> skeleton -> u64 -> bool.
ik.linked(Bones, Skel, I) :=
    ik.in_skeleton(Skel, array.at(Bones, I)) and ik.in_skeleton(Skel, array.at(Bones, I - 1))
    and parent(map.get(bones(Skel), array.at(Bones, I))) == Some(array.at(Bones, I - 1)).

def ik.gap_closed :: array(id) -> skeleton -> u64 -> bool.
ik.gap_closed(Bones, Skel, I) :=
    ik.in_skeleton(Skel, array.at(Bones, I)) and ik.in_skeleton(Skel, array.at(Bones, I - 1))
    and vec3.length(vec3.sub(ik.rest_head(Skel, array.at(Bones, I)), ik.rest_tail(Skel, array.at(Bones, I - 1)))) =< rig.eps_frame.

def ik.not_a_root :: array(id) -> skeleton -> u64 -> bool.
ik.not_a_root(Bones, Skel, I) :=
    ik.in_skeleton(Skel, array.at(Bones, I)) and parent(map.get(bones(Skel), array.at(Bones, I))) \== None().

def ik.in_coord_range :: vec3 -> bool.
ik.in_coord_range(V) := vec3.finite(V) and vec3.max_abs(V) =< limit.geo_coord_limit.

def ik.pole_finite :: option(pole_target) -> bool.
ik.pole_finite(None()) := true.
ik.pole_finite(Some(Pole)) := ik.in_coord_range(position(Pole)).

def ik.orientation_unit :: option(quat) -> bool.
ik.orientation_unit(None()) := true.
ik.orientation_unit(Some(O)) := quat.finite(O) and f64.abs(quat.length(O) - 1) =< geo.eps_unit.

def ik.rule_holds :: ik_chain -> skeleton -> string -> bool.
ik.rule_holds(Chain, Skel, Name) :=
    Bones is bones(Chain),
    Count is array.len(Bones),
    (   Name == "len" -> Count >= 2 and Count =< 32
    ;   Name == "member" -> array.all(Bones, ik.in_skeleton(Skel))
    ;   Name == "distinct" -> (\+ array.has_repeat(Bones))
    ;   Name == "contiguous" -> array.all(array.range(1, Count), ik.linked(Bones, Skel))
    ;   Name == "gap" -> array.all(array.range(1, Count), ik.gap_closed(Bones, Skel))
    ;   Name == "two_bone_links" -> solver(Chain) \== TwoBone() or Count == 2
    ;   Name == "range" ->
            f64.finite(weight(Chain)) and weight(Chain) >= 0 and weight(Chain) =< 1
            and iterations(Chain) >= 1 and iterations(Chain) =< 256
            and f64.finite(tolerance(Chain)) and tolerance(Chain) >= 1e-9 and tolerance(Chain) =< 1e-3
    ;   Name == "root_link" -> array.all(array.range(1, Count), ik.not_a_root(Bones, Skel))
    ;   Name == "finite" -> ik.in_coord_range(position(target(Chain))) and ik.pole_finite(pole(Chain))
    ;   Name == "elbow_limit" ->
            solver(Chain) \== TwoBone() or Count < 2 or (\+ ik.in_skeleton(Skel, array.at(Bones, 1)))
            or joint(map.get(bones(Skel), array.at(Bones, 1))) == Free()
    ;   ik.orientation_unit(orientation(target(Chain))) ).

def ik.rule_fails :: ik_chain -> skeleton -> string -> bool.
ik.rule_fails(Chain, Skel, Name) := \+ ik.rule_holds(Chain, Skel, Name).

def ik.failing_rules :: ik_chain -> skeleton -> array(string).
ik.failing_rules(Chain, Skel) := array.filter(ik.rule_fails(Chain, Skel), ik.rule_names).

def ik.has_failing_rules :: skeleton -> rig_name -> bool.
ik.has_failing_rules(Skel, Name) := array.len(ik.failing_rules(map.get(ik_chains(Skel), Name), Skel)) > 0.
```

The block lists the rule names in the order of the table (C1 gives `len`, `member`, `distinct`; the last name is O1) and restates each rule as a predicate of the chain and the skeleton; `ik.failing_rules` is the array of the failing names in that order, so its first element is the rule an `err:ik.chain_invalid` reports and the chain is valid exactly when the array is empty. Rule C6 holds for the links after `bones[0]`, C3 compares the rest head of `bones[i]` with the rest tail of `bones[i-1]` taken from the forward kinematics of the rest pose, and a rule that refers to a bone absent from the skeleton is already failed by `member`.

### REQ-RIG-023 — Chain validity is exactly rules C1 to C8 and O1

- **Statement:** A chain is accepted if and only if it satisfies rules C1 to C8 and O1 of this section, and the rule that fails first in the order C1, ..., C8, O1 is the one reported.
- **Priority:** must

#### AC-RIG-023.1 — Exact acceptance and first failing rule

- **Criterion:** For 100,000 generated chains (including chains that break one rule, and chains that break several), the validator accepts a chain exactly when C1 to C8 and O1 all hold, and reports the first failing rule in the order C1, C2, ..., C8, O1, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

The rest-pose gap rule C3 is also the reason the chain's joint positions can be taken from bone heads
and the tip from the last tail: the joints of the chain are its links' endpoints.

```formal
statement := all(C, ik.chain_validity_case,
        holds((array.len(ik.failing_rules(chain(C), skeleton(C))) == 0) == result.is_ok(ik.validate_chain(skeleton(C), chain(C))))
        & (holds(array.len(ik.failing_rules(chain(C), skeleton(C))) > 0)
           => holds(err.detail(ik.validate_chain(skeleton(C), chain(C)), "rule") == array.at(ik.failing_rules(chain(C), skeleton(C)), 0)))).
evidence := sampled(gen.ChainValidityCase, 100000).
```

### 2.1 Chain-member bone rule

A socket or collider attached to a chain link moves with that link's solved transform; the solver does
not constrain it. Validation reports each such attachment with the warning `chain_attachment`
(pixels-validation.md §4).

## 3. Effective values per evaluation

For an enabled chain `c`, the effective values in an evaluation are:

| Value | Rule |
|---|---|
| Enabled | `Pose::ik[c].enabled` if the entry exists, else `true`. |
| Target position `T_eff` | `Pose::ik[c].position` if the entry exists, else `c.target.position`. |
| Target orientation | `Pose::ik[c].orientation` if the entry exists, else `c.target.orientation`. |
| Pole `Q_eff` | `Pose::ik[c].pole` if it is `Some`, else `c.pole` if `Some`, else none. For TwoBone with no pole, the default pole of §4.4 is used. |
| Weight | `Pose::ik[c].weight` if the entry exists, else `c.weight`. |

Chain links have zero translation during a solve. For every link of an enabled chain, E2 of
transform-fk.md §5 takes the translation of its pose entry as zero, so the translation has no effect on any
world transform, on the solve, or on the output pose. Validation reports a non-zero translation on a link
with the warning `chain_translation` (pixels-validation.md §4). This is the rule of ADR-0557 and of
transform-fk.md §5 E2 and AC-RIG-011.3.

```noema ik.effective
def ik.effective_target :: ik_chain -> pose -> vec3.
ik.effective_target(Chain, Pose) :=
    (   map.has(ik(Pose), name(Chain)) -> position(map.get(ik(Pose), name(Chain)))
    ;   position(target(Chain)) ).

def ik.effective_weight :: ik_chain -> pose -> f64.
ik.effective_weight(Chain, Pose) :=
    (   map.has(ik(Pose), name(Chain)) -> weight(map.get(ik(Pose), name(Chain)))
    ;   weight(Chain) ).
```

The block restates the rows `T_eff` and `Weight` of the table: the pose entry of the chain wins when it exists.

### 3.1 End-effector orientation

When the effective target has an orientation `o`, after the solver's link rotations are computed (end
of §4.6 or §6.5) the end-effector link's `+Y` axis is turned about its own direction `a` by the angle
that brings `Rw · Y` closest to `o · Y`:

```text
y  = (Rw_end · Y) projected orthogonal to a ;  g = (o · Y) projected orthogonal to a
if |y| ≥ RIG_EPS_ANGLE and |g| ≥ RIG_EPS_ANGLE:
    ψ = atan2( dot(a, cross(y, g)), dot(y, g) ) ;  Rw_end = rot(a, ψ) ⊗ Rw_end
```

This is a roll-only change: the end link's direction and every joint position are unchanged. It is
applied before the weight blend and before joint limits. Its residual error is reported nowhere; a
caller that needs the orientation error reads it from the evaluated world transforms.

**Notation of the formula blocks of this file.** The notation of transform-fk.md §1.1 and of the notation paragraph before its first block applies: arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; a numeral without a point denotes the `f64` of that value and `A²` is `A * A`; `a ⊗ b ⊗ c` is read `(a ⊗ b) ⊗ c`. `vec3.scale(s, v)` multiplies each component of `v` by `s`, `vec3.div(v, s)` divides each component by `s`, `vec3.add` and `vec3.sub` act per component, and `quat.add`, `quat.scale` and `quat.neg` act per component of `(x, y, z, w)`. `math.*` are the elementary functions of contracts §10 rule 3 (`math.sqrt` the IEEE square root, `math.min`, `math.max` and `math.abs` exact), and `math.pi` is the `f64` nearest to π. `rig.eps_angle` and `rig.eps_frame` are `RIG_EPS_ANGLE` and `RIG_EPS_FRAME`. The block and the text beside it must agree.


```noema ik.orient
def ik.project :: vec3 -> vec3 -> vec3.
ik.project(V, A) := vec3.sub(V, vec3.scale(vec3.dot(V, A), A)).

def ik.quat_of :: vec3 -> f64 -> quat.
ik.quat_of(Vec3(X, Y, Z), W) := Quat(X, Y, Z, W).

def ik.flip_axis :: vec3 -> vec3.
ik.flip_axis(F) :=
    P is vec3.cross(F, Vec3(0, 0, 1)),
    (   vec3.length(P) >= rig.eps_angle -> vec3.normalize(P)
    ;   vec3.normalize(vec3.cross(F, Vec3(0, 1, 0))) ).

def ik.shortest_arc :: vec3 -> vec3 -> quat.
ik.shortest_arc(F, T) :=
    C is 1 + vec3.dot(F, T),
    (   C > rig.eps_angle -> quat.normalize(ik.quat_of(vec3.cross(F, T), C))
    ;   fk.rot(ik.flip_axis(F), math.pi) ).

def ik.roll_toward :: quat -> vec3 -> vec3 -> quat.
ik.roll_toward(Rw, A, Goal) :=
    Y is ik.project(quat.rotate(Rw, Vec3(0, 1, 0)), A),
    G is ik.project(Goal, A),
    (   vec3.length(Y) >= rig.eps_angle and vec3.length(G) >= rig.eps_angle ->
        Psi is math.atan2(vec3.dot(A, vec3.cross(Y, G)), vec3.dot(Y, G)),
        quat.mul(fk.rot(A, Psi), Rw)
    ;   Rw ).
```

The block restates `shortest_arc(f, t)` (§4.6: `c = 1 + dot(f, t)`, `q = normalize((cross(f, t), c))` when `c > RIG_EPS_ANGLE`, else `rot(p, π)` with `p` the normalised `cross(f, Z)` when its norm is at least `RIG_EPS_ANGLE` and the normalised `cross(f, Y)` otherwise) and the roll step of §3.1 and §4.6, where the axis `a` is `A` and the goal vector is `o · Y` (§3.1) or `n` (§4.6): both vectors are projected orthogonal to `a`, and the roll `ψ = atan2(dot(a, cross(y, g)), dot(y, g))` is applied as `rot(a, ψ) ⊗ Rw` only when both projections have length at least `RIG_EPS_ANGLE`. "Projected orthogonal to `a`" is the projection of §4.4, `v − dot(v, u) · u` for the unit axis `u = a`, and the block uses that form.

## 4. Analytic two-bone solver

Input: the chain's links `b1 = bones[0]`, `b2 = bones[1]` with rest lengths `l1 = b1.length`,
`l2 = b2.length`; the world transforms `W(b1)`, `W(b2)` from the current evaluation; the effective
target `T`; the effective pole `Q` (section 3). Let `P0 = p_world(b1)` (the root joint). The elbow
joint `bones[1]` is `Free` by rule C8, so the solver ignores joint limits by construction.

### 4.1 Reach

```text
D   = T − P0 ;  d = |D|
lo  = |l1 − l2| ;  hi = l1 + l2
```

### 4.2 Clamped distance

```text
d' = min( max(d, lo), hi )
```

If `d > hi` the chain is out of reach (fully extended toward `T`). If `d < lo` it is too close (folded).

### 4.3 Direction and elbow angle

```text
u = D / d                         if d ≥ RIG_EPS_FRAME, else u = normalize(q_world(b1) · X)
cosβ = (l1² + d'² − l2²) / (2 · l1 · d')   if d' ≥ RIG_EPS_FRAME, else 0
cosβ = clamp(cosβ, −1, 1);  sinβ = sqrt(1 − cosβ²)
```

`d' < RIG_EPS_FRAME` happens only when `l1 = l2` and the target coincides with the root joint; the
elbow then lies on the fallback normal of §4.4 at distance `l1`.

### 4.4 Bend plane

```text
v   = Q − P0 − dot(Q − P0, u) · u           // pole direction orthogonal to u
n   = normalize(v)   if |v| ≥ RIG_EPS_ANGLE
```

If `Q` is absent, `Q = P0 + q_world(b1) · Z` (the default pole) is used, so a chain without a pole
uses candidate 1 exactly when the default pole is not on the reach line.

Fallback when `|v| < RIG_EPS_ANGLE` (the pole is on the reach line), in this order, the first candidate
whose test value reaches its threshold:

| Candidate | Vector | Test value | Threshold |
|---|---|---|---|
| 1 | `q_world(b1) · Z − dot(q_world(b1) · Z, u) · u` | its norm | `RIG_EPS_ANGLE` |
| 2 | `cross(u, Y)` | its norm | `RIG_EPS_ANGLE` |
| 3 | `cross(u, X)` | its norm | `RIG_EPS_ANGLE` |

The selected vector is normalised. The threshold test is a strict selection rule: the first candidate whose
norm is at least `RIG_EPS_ANGLE` is used. Elbow normals therefore change discontinuously where the selected
candidate changes; these configurations are the singular set of §8, and REQ-RIG-071 excludes them.

### 4.5 Elbow and end effector

```text
J = P0 + l1 · ( cosβ · u + sinβ · n )            // elbow joint (= tail of b1 in the solved pose)
a2 = normalize(T − J)     if |T − J| ≥ RIG_EPS_FRAME, else a2 = u
E  = J + l2 · a2                                  // end effector; equals T when reached
```

Correctness of the elbow: `|J − P0| = l1` by construction, and by the law of cosines with `d'`,
`|J − T| = l2` whenever `d` lies in `[lo, hi]`. This is the property REQ-RIG-020 tests.

### 4.6 Orientations

Let `a1 = normalize(J − P0)`. For each link `k ∈ {b1, b2}` with direction `a_k` (`a1` for `b1`, `a2` for `b2`):

```text
Rw_k   = shortest_arc(X_cur(k), a_k) ⊗ Rw_cur(k)       // minimal rotation; keeps the current roll
y      = (Rw_k · Y) projected orthogonal to a_k
w      = n projected orthogonal to a_k
if |y| ≥ RIG_EPS_ANGLE and |w| ≥ RIG_EPS_ANGLE:
    ψ  = atan2( dot(a_k, cross(y, w)), dot(y, w) )
    Rw_k = rot(a_k, ψ) ⊗ Rw_k                            // the link's +Y turns toward the bend-plane normal
```

`X_cur(k)` and `Rw_cur(k)` are the world X axis and rotation of the link in the evaluation's current
world transforms. `shortest_arc(f, t)` for unit vectors `f, t` is `align_x`'s formula generalised: with
`c = 1 + dot(f, t)`, `q = normalize( (cross(f, t), c) )` when `c > RIG_EPS_ANGLE`, else
`q = rot(p, π)` where `p` is `normalize(cross(f, Z))` when `|cross(f, Z)| ≥ RIG_EPS_ANGLE`, else `normalize(cross(f, Y))`.

The bone-local rotation of each link follows from `q_world = q_world(parent) ⊗ R_rest ⊗ r`:

```text
r_k = conj(R_rest(b_k)) ⊗ conj(Rw_parent(k)) ⊗ Rw_k
```

where `Rw_parent(k)` is the world rotation of the parent of `b_k` in the solved pose (for `b1` this is
the parent of the chain root, which the solve does not change; for `b2` it is the solved `Rw_{b1}`).

The bone-local translations of both links are zero (section 3).

### 4.7 Result

The solver returns the solved rotations and `iterations = 1`. It does not compute `reached` or `error`.
Those are computed in step E5 of transform-fk.md §5 from the evaluated world transforms `W²` after
the weight blend and the joint limits:

```text
E_eval = p_world²(bones.last) + length(bones.last) · (q_world²(bones.last) · X)
error  = |E_eval − T_eff|
reached = error ≤ tolerance
```

With full weight and no limit change, `E_eval = E` of §4.5. The flags therefore always agree with the
transforms that the evaluation returns.

```noema ik.two_bone
def ik.default_pole :: vec3 -> quat -> vec3.
ik.default_pole(P0, RwB1) := vec3.add(P0, quat.rotate(RwB1, Vec3(0, 0, 1))).

def ik.bend_normal :: vec3 -> vec3 -> vec3 -> quat -> vec3.
ik.bend_normal(P0, U, Q, RwB1) :=
    V is ik.project(vec3.sub(Q, P0), U),
    (   vec3.length(V) >= rig.eps_angle -> vec3.normalize(V)
    ;   ik.bend_fallback(U, quat.rotate(RwB1, Vec3(0, 0, 1))) ).

def ik.bend_fallback :: vec3 -> vec3 -> vec3.
ik.bend_fallback(U, Zw) :=
    C1 is ik.project(Zw, U),
    C2 is vec3.cross(U, Vec3(0, 1, 0)),
    C3 is vec3.cross(U, Vec3(1, 0, 0)),
    (   vec3.length(C1) >= rig.eps_angle -> vec3.normalize(C1)
    ;   vec3.length(C2) >= rig.eps_angle -> vec3.normalize(C2)
    ;   vec3.normalize(C3) ).

def ik.two_bone :: f64 -> f64 -> vec3 -> vec3 -> option(vec3) -> quat -> two_bone_result.
ik.two_bone(L1, L2, P0, T, Pole, RwB1) :=
    D is vec3.sub(T, P0),
    Dist is vec3.length(D),
    Lo is math.abs(L1 - L2),
    Hi is L1 + L2,
    Dc is math.min(math.max(Dist, Lo), Hi),
    U is ( Dist >= rig.eps_frame -> vec3.div(D, Dist) ; vec3.normalize(quat.rotate(RwB1, Vec3(1, 0, 0))) ),
    CosRaw is ( Dc >= rig.eps_frame -> (L1 * L1 + Dc * Dc - L2 * L2) / (2 * L1 * Dc) ; 0 ),
    CosB is fk.clamp_to(CosRaw, -1, 1),
    SinB is math.sqrt(1 - CosB * CosB),
    Q is case(Pole, [Some(Qp) => Qp, None() => ik.default_pole(P0, RwB1)]),
    N is ik.bend_normal(P0, U, Q, RwB1),
    J is vec3.add(P0, vec3.scale(L1, vec3.add(vec3.scale(CosB, U), vec3.scale(SinB, N)))),
    TJ is vec3.sub(T, J),
    A2 is ( vec3.length(TJ) >= rig.eps_frame -> vec3.normalize(TJ) ; U ),
    E is vec3.add(J, vec3.scale(L2, A2)),
    A1 is vec3.normalize(vec3.sub(J, P0)),
    TwoBone(J, E, N, A1, A2).

def ik.link_rotation :: quat -> vec3 -> vec3 -> vec3 -> quat.
ik.link_rotation(RwCur, XCur, A, N) := ik.roll_toward(quat.mul(ik.shortest_arc(XCur, A), RwCur), A, N).
```

The block restates §4.1 to §4.6 in the order the text gives them. `lo = |l1 − l2|`, `hi = l1 + l2`, `d' = min(max(d, lo), hi)`; `u = D / d` when `d ≥ RIG_EPS_FRAME` (each component divided by `d`) and otherwise the normalised world X axis of `b1`; `cosβ = (l1² + d'² − l2²) / (2 · l1 · d')` when `d' ≥ RIG_EPS_FRAME` and 0 otherwise, clamped to `[−1, 1]`, and `sinβ = sqrt(1 − cosβ²)`. With the product read left to right, the denominator is `(2 · l1) · d'`. The bend normal is `normalize(v)` with `v = Q − P0 − dot(Q − P0, u) · u` when `|v| ≥ RIG_EPS_ANGLE`; otherwise it is the first of the three candidates whose norm is at least `RIG_EPS_ANGLE`, normalised, and the third candidate is the case left when the first two fail; its test cannot fail then, because a unit `u` cannot be within `RIG_EPS_ANGLE` of the parallel to both `Y` and `X`. When `Pole` is `None()` the default pole `P0 + q_world(b1) · Z` is used. `J = P0 + l1 · (cosβ · u + sinβ · n)`, `a2 = normalize(T − J)` when `|T − J| ≥ RIG_EPS_FRAME` and `u` otherwise, and `E = J + l2 · a2`. The rotation of a link (§4.6) is `shortest_arc(X_cur, a_k) ⊗ Rw_cur(k)` followed by the roll toward the bend normal `n`, which is `ik.link_rotation(Rw_cur, X_cur, a_k, n)`. The bone-local rotation of the link then follows from `fk.e4_input` (§5 of transform-fk.md) with the parent world rotation of the solved pose. The singular cases of §8 are the cases of `ik.bend_fallback` and are not restated.

```noema ik.two_bone_fields
def ik.elbow :: two_bone_result -> vec3.
ik.elbow(TwoBone(J, _, _, _, _)) := J.

def ik.end_effector :: two_bone_result -> vec3.
ik.end_effector(TwoBone(_, E, _, _, _)) := E.

def ik.result_normal :: two_bone_result -> vec3.
ik.result_normal(TwoBone(_, _, N, _, _)) := N.

def ik.link_directions :: two_bone_result -> array(vec3).
ik.link_directions(TwoBone(_, _, _, A1, A2)) := [A1, A2].
```

The accessors of the result of `ik.two_bone`: the elbow `J`, the end effector `E`, the bend normal `n` and the link directions `a1`, `a2`.

```noema ik.report
def ik.eval_tip :: rigid -> f64 -> vec3.
ik.eval_tip(Rigid(Q, P), Length) := vec3.add(P, vec3.scale(Length, quat.rotate(Q, Vec3(1, 0, 0)))).

def ik.error :: rigid -> f64 -> vec3 -> f64.
ik.error(WorldEnd, Length, TEff) := vec3.length(vec3.sub(ik.eval_tip(WorldEnd, Length), TEff)).

def ik.reached :: rigid -> f64 -> vec3 -> f64 -> bool.
ik.reached(WorldEnd, Length, TEff, Tolerance) := ik.error(WorldEnd, Length, TEff) =< Tolerance.
```

The block restates §4.7: `E_eval = p_world²(end) + length(end) · (q_world²(end) · X)`, `error = |E_eval − T_eff|` and `reached = error ≤ tolerance`, from the world transform of the end link after E4. No solver calls it; step E5 does.

```noema ik.report_lookup
def ik.is_report_of :: rig_name -> ik_report -> bool.
ik.is_report_of(Name, Report) := chain(Report) == Name.

def ik.report_of :: evaluation -> rig_name -> ik_report.
ik.report_of(Ev, Name) := array.at(array.filter(ik.is_report_of(Name), ik(Ev)), 0).

def ik.e_eval :: skeleton -> evaluation -> ik_chain -> vec3.
ik.e_eval(Skel, Ev, Chain) :=
    End is array.at(bones(Chain), array.len(bones(Chain)) - 1),
    ik.eval_tip(array.at(world(Ev), export_index(Skel, End)), length(map.get(bones(Skel), End))).
```

The report of a chain in an `Evaluation` and the end-effector point `E_eval` of §4.7, taken from the `world` transforms of the evaluation.

### REQ-RIG-020 — The two-bone solver places the end effector exactly when reachable and clamps otherwise

- **Statement:** For a `TwoBone` chain, the solver of section 4 places the elbow and the end effector by the formulas of §4.2 to §4.5. When the target is within reach, the end effector equals the target; when it is out of reach or too close, the solver returns the clamped geometry, and the flags of §4.7 report `reached = false` unless the error is within tolerance.
- **Priority:** must

#### AC-RIG-020.1 — Reachable targets are hit

- **Criterion:** For 100,000 random chains with `l1, l2` in `[0.01, 1]` m and targets with `lo < d < hi`, (a) the solver end effector `E` of §4.5, before the weight blend and the joint limits of E4, equals the target within `RIG_EPS_FRAME` (1e-9 m), in 100% of cases; (b) for every such chain whose `bones[0]` has the joint `JointLimit::Free` and whose weight is 1, the end effector of the evaluation equals the target within `RIG_EPS_FRAME` and `reached` (§4.7, applied to the evaluation) is true, in 100% of cases. Chains whose `bones[0]` joint is limited are not covered by (b): the limit of E4 may move the end effector, and `reached` then follows §4.7 on the clamped transforms, as transform-fk.md §5 E5 states.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := all(C, ik.two_bone_case,
        holds(0.01 =< l1(C) and l1(C) =< 1.0 and 0.01 =< l2(C) and l2(C) =< 1.0
              and f64.abs(l1(C) - l2(C)) < vec3.length(vec3.sub(target(C), p0(C)))
              and vec3.length(vec3.sub(target(C), p0(C))) < l1(C) + l2(C))
        => holds(vec3.length(vec3.sub(ik.end_effector(ik.two_bone(l1(C), l2(C), p0(C), target(C), pole(C), rw_b1(C))), target(C))) =< 1.0e-9))
    & all(C, ik.evaluated_two_bone_case, all(Ev, evaluation,
        holds(0.01 =< l1(C) and l1(C) =< 1.0 and 0.01 =< l2(C) and l2(C) =< 1.0
              and f64.abs(l1(C) - l2(C)) < vec3.length(vec3.sub(ik.effective_target(chain(C), pose(C)), p0(C)))
              and vec3.length(vec3.sub(ik.effective_target(chain(C), pose(C)), p0(C))) < l1(C) + l2(C)
              and solver(chain(C)) == TwoBone()
              and joint(map.get(bones(skeleton(C)), array.at(bones(chain(C)), 0))) == Free()
              and ik.effective_weight(chain(C), pose(C)) == 1.0
              and Ev == result.ok(fk.evaluate(skeleton(C), pose(C))))
        => (holds(vec3.length(vec3.sub(ik.e_eval(skeleton(C), Ev, chain(C)), ik.effective_target(chain(C), pose(C)))) =< rig.eps_frame)
            & holds(reached(ik.report_of(Ev, name(chain(C)))) == true)))).
evidence := [sampled(gen.TwoBoneCase, 100000), sampled(gen.EvaluatedTwoBoneFreeRootCase, 100000)].
```

#### AC-RIG-020.2 — Out-of-reach and too-close clamping

- **Criterion:** For 100,000 random chains with targets beyond `hi` (`d > hi`), the end effector lies on the segment from `P0` toward `T` at distance `hi` from `P0` within 1e-9 m, and `reached` is false. For targets with `d < lo`, `|J − P0| = l1` within 1e-9 m and `reached` is false. Zero violations in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := all(C, ik.two_bone_case, all(R, two_bone_result, all(U, vec3,
        holds(vec3.length(vec3.sub(target(C), p0(C))) > l1(C) + l2(C)
              and U == vec3.normalize(vec3.sub(target(C), p0(C)))
              and R == ik.two_bone(l1(C), l2(C), p0(C), target(C), pole(C), rw_b1(C)))
        => (holds(vec3.length(vec3.sub(ik.end_effector(R), vec3.add(p0(C), vec3.scale(l1(C) + l2(C), U)))) =< 1.0e-9)
            & holds(vec3.length(vec3.sub(ik.end_effector(R), target(C))) > tolerance(C))))))
    & all(C, ik.two_bone_case, all(R, two_bone_result,
        holds(vec3.length(vec3.sub(target(C), p0(C))) < f64.abs(l1(C) - l2(C))
              and R == ik.two_bone(l1(C), l2(C), p0(C), target(C), pole(C), rw_b1(C)))
        => (holds(f64.abs(vec3.length(vec3.sub(ik.elbow(R), p0(C))) - l1(C)) =< 1.0e-9)
            & holds(vec3.length(vec3.sub(ik.end_effector(R), target(C))) > tolerance(C))))).
evidence := [sampled(gen.TwoBoneBeyondHiCase, 100000), sampled(gen.TwoBoneBelowLoCase, 100000)].
```

#### AC-RIG-020.3 — Elbow side follows the pole

- **Criterion:** For 100,000 reachable configurations with non-degenerate pole, the elbow `J` is coplanar with `P0`, `T` and the pole within 1e-9 m, and lies on the side of the pole: `dot(J − P0 − dot(J − P0, u)·u, Q − P0) ≥ 0`, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := all(C, ik.two_bone_case, all(R, two_bone_result, all(U, vec3, all(Q, vec3,
        holds(f64.abs(l1(C) - l2(C)) =< vec3.length(vec3.sub(target(C), p0(C)))
              and vec3.length(vec3.sub(target(C), p0(C))) =< l1(C) + l2(C)
              and U == (vec3.length(vec3.sub(target(C), p0(C))) >= rig.eps_frame
                        -> vec3.normalize(vec3.sub(target(C), p0(C)))
                        ; vec3.normalize(quat.rotate(rw_b1(C), Vec3(1.0, 0.0, 0.0))))
              and Q == case(pole(C), [Some(Qp) => Qp, None() => ik.default_pole(p0(C), rw_b1(C))])
              and vec3.length(ik.project(vec3.sub(Q, p0(C)), U)) >= rig.eps_angle
              and R == ik.two_bone(l1(C), l2(C), p0(C), target(C), pole(C), rw_b1(C)))
        => (holds(f64.abs(vec3.dot(vec3.sub(ik.elbow(R), p0(C)), vec3.normalize(vec3.cross(U, vec3.sub(Q, p0(C)))))) =< 1.0e-9)
            & holds(vec3.dot(ik.project(vec3.sub(ik.elbow(R), p0(C)), U), vec3.sub(Q, p0(C))) >= 0.0)))))).
evidence := sampled(gen.TwoBoneReachablePoleCase, 100000).
```

#### AC-RIG-020.4 — Singular configurations select the documented candidate

- **Criterion:** For 10,000 configurations with `d` exactly equal to `lo`, `hi` or `0` (with `l1 = l2` for `d = 0`) and with the pole on the reach line, every output coordinate is finite, and the selected bend normal is the first candidate of §4.4 whose test value is at least `RIG_EPS_ANGLE`, in 100% of cases; zero NaN outputs. For 10,000 further configurations whose candidate-1 norm lies in `[0.5e-12, 2e-12]`, the selection changes exactly when the norm crosses `RIG_EPS_ANGLE`, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, ik.two_bone_case, all(R, two_bone_result, all(U, vec3, all(Zw, vec3,
        holds(R == ik.two_bone(l1(C), l2(C), p0(C), target(C), pole(C), rw_b1(C))
              and U == (vec3.length(vec3.sub(target(C), p0(C))) >= rig.eps_frame
                        -> vec3.normalize(vec3.sub(target(C), p0(C)))
                        ; vec3.normalize(quat.rotate(rw_b1(C), Vec3(1.0, 0.0, 0.0))))
              and Zw == quat.rotate(rw_b1(C), Vec3(0.0, 0.0, 1.0))
              and (vec3.length(vec3.sub(target(C), p0(C))) == f64.abs(l1(C) - l2(C))
                   or vec3.length(vec3.sub(target(C), p0(C))) == l1(C) + l2(C)
                   or (vec3.length(vec3.sub(target(C), p0(C))) == 0.0 and l1(C) == l2(C)))
              and vec3.length(ik.project(vec3.sub(case(pole(C), [Some(Qp) => Qp, None() => ik.default_pole(p0(C), rw_b1(C))]), p0(C)), U)) < rig.eps_angle)
        => (holds(vec3.finite(ik.elbow(R)) and vec3.finite(ik.end_effector(R)) and vec3.finite(ik.result_normal(R))
                  and array.all(ik.link_directions(R), vec3.finite))
            & (holds(vec3.length(ik.project(Zw, U)) >= rig.eps_angle)
               => holds(ik.result_normal(R) == vec3.normalize(ik.project(Zw, U))))
            & (holds(vec3.length(ik.project(Zw, U)) < rig.eps_angle and vec3.length(vec3.cross(U, Vec3(0.0, 1.0, 0.0))) >= rig.eps_angle)
               => holds(ik.result_normal(R) == vec3.normalize(vec3.cross(U, Vec3(0.0, 1.0, 0.0)))))
            & (holds(vec3.length(ik.project(Zw, U)) < rig.eps_angle and vec3.length(vec3.cross(U, Vec3(0.0, 1.0, 0.0))) < rig.eps_angle)
               => holds(ik.result_normal(R) == vec3.normalize(vec3.cross(U, Vec3(1.0, 0.0, 0.0))))))))))
    & all(C, ik.two_bone_case, all(R, two_bone_result, all(U, vec3, all(Zw, vec3,
        holds(R == ik.two_bone(l1(C), l2(C), p0(C), target(C), pole(C), rw_b1(C))
              and U == (vec3.length(vec3.sub(target(C), p0(C))) >= rig.eps_frame
                        -> vec3.normalize(vec3.sub(target(C), p0(C)))
                        ; vec3.normalize(quat.rotate(rw_b1(C), Vec3(1.0, 0.0, 0.0))))
              and Zw == quat.rotate(rw_b1(C), Vec3(0.0, 0.0, 1.0))
              and vec3.length(ik.project(vec3.sub(case(pole(C), [Some(Qp) => Qp, None() => ik.default_pole(p0(C), rw_b1(C))]), p0(C)), U)) < rig.eps_angle
              and 0.5e-12 =< vec3.length(ik.project(Zw, U)) and vec3.length(ik.project(Zw, U)) =< 2.0e-12)
        => holds((vec3.length(ik.project(Zw, U)) >= rig.eps_angle)
                 == (ik.result_normal(R) == vec3.normalize(ik.project(Zw, U)))))))).
evidence := [sampled(gen.TwoBoneSingularCase, 10000), sampled(gen.TwoBoneCandidateNormCase, 10000)].
```

#### AC-RIG-020.5 — Flags under partial weight

- **Criterion:** For 100,000 random `TwoBone` chains with `l1, l2` in `[0.01, 1]` m, random targets, random authored or pose weights `w` in `(0, 1)`, and random tolerances in `RIG_IK_TOLERANCE_RANGE`, the `IkReport` of the evaluation has `reached = (error ≤ tolerance)` and `error` equal to `|E_eval − T_eff|` within 1e-12, where `E_eval = p_world(end) + length(end) · (q_world(end) · X)` is taken from the `world` transforms of the returned `Evaluation` (§4.7, E5). The check holds in 100% of cases, including those where the blend moves the end effector away from the solved point.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, ik.evaluated_chain_case, all(Ev, evaluation,
        holds(solver(chain(C)) == TwoBone()
              and 0.01 =< l1(C) and l1(C) =< 1.0 and 0.01 =< l2(C) and l2(C) =< 1.0
              and 0.0 < ik.effective_weight(chain(C), pose(C)) and ik.effective_weight(chain(C), pose(C)) < 1.0
              and 1.0e-9 =< tolerance(chain(C)) and tolerance(chain(C)) =< 1.0e-3
              and Ev == result.ok(fk.evaluate(skeleton(C), pose(C))))
        => (holds(reached(ik.report_of(Ev, name(chain(C)))) == (error(ik.report_of(Ev, name(chain(C)))) =< tolerance(chain(C))))
            & holds(f64.abs(error(ik.report_of(Ev, name(chain(C))))
                            - vec3.length(vec3.sub(ik.e_eval(skeleton(C), Ev, chain(C)), ik.effective_target(chain(C), pose(C))))) =< 1.0e-12)))).
evidence := sampled(gen.TwoBonePartialWeightCase, 100000).
```

## 5. Weight blend

Each solved link rotation is blended with its input rotation before limits are applied:

```text
slerp(a, b, w):
    c = dot(a, b);  if c < 0: b = −b, c = −c          // shortest path
    if c > 1 − limit.geo_slerp_parallel_eps: return normalize( (1 − w)·a + w·b )
    θ = acos(c)
    return ( sin((1 − w)·θ) / sin θ ) · a + ( sin(w·θ) / sin θ ) · b
```

`w = 1` returns `b` (the solved rotation), `w = 0` returns `a` (the input rotation). The `acos` and `sin`
calls are elementary functions of contracts §10 rule 3. Translations are not blended (they are zero for chain links).

```noema ik.blend
def ik.slerp_short :: quat -> quat -> f64 -> f64 -> quat.
ik.slerp_short(A, B, W, C) :=
    (   C > 1 - 1e-12 -> quat.normalize(quat.add(quat.scale(1 - W, A), quat.scale(W, B)))
    ;   Th is math.acos(C),
        quat.add(quat.scale(math.sin((1 - W) * Th) / math.sin(Th), A),
                 quat.scale(math.sin(W * Th) / math.sin(Th), B)) ).

def ik.slerp :: quat -> quat -> f64 -> quat.
ik.slerp(A, B, W) :=
    (   quat.dot(A, B) < 0 -> ik.slerp_short(A, quat.neg(B), W, -quat.dot(A, B))
    ;   ik.slerp_short(A, B, W, quat.dot(A, B)) ).
```

The block restates `slerp(a, b, w)`: `c = dot(a, b)` with `b` and `c` negated when `c < 0`; for `c > 1 − 1e-12` the result is `normalize((1 − w)·a + w·b)`, and otherwise `θ = acos(c)` and `(sin((1 − w)·θ) / sin θ)·a + (sin(w·θ) / sin θ)·b`. `1e-12` is the `f64` nearest to the decimal value, `quat.add` and `quat.scale` act per component, and the quaternion `dot` is summed in component order `x, y, z, w` (data-structures.md §0). The weighted sum of the non-parallel branch is not normalised, as the text says; the nearly parallel branch is. `w = 1` returns `b` only up to the rounding of these operations, not bit for bit.

## 6. FABRIK

### 6.1 Points, links and frames

For a chain of `n` links (`n = bones.len()`, `2 ≤ n ≤ 32`), link `k` (`1 ≤ k ≤ n`) is the bone
`bones[k−1]`. The joints are `p_0, ..., p_n` in world space at the start of the solve:

```text
p_0 = p_world(bones[0]) ;  p_k = p_world(bones[k]) for 1 ≤ k < n ;  p_n = tail(bones[n−1])
l_k = bones[k−1].length  for k = 1..n
```

Under C3 the joints are coincident with the links' endpoints, so `|p_k − p_{k−1}| = l_k` at rest and the
lengths are preserved by every step below.

The solve carries one world rotation per link, `Q_k`, initialised to `q_world(bones[k−1])` from `W⁰`, and
the world rotation `Q_par` of the parent of `bones[0]`, which the solve does not change. `Q_k` carries the
roll of link `k` through every pass, so the roll of a link is the roll it had before the solve unless a joint
limit or the end-effector orientation of §3.1 changes it.

### 6.2 Stretch

If `d₀ = |T − p_0| ≥ L = Σ l_k`, the chain is stretched: `dir = (T − p_0) / d₀`, and
`p_k = p_0 + (Σ_{i≤k} l_i)·dir`. Each `Q_k` is replaced by `shortest_arc(Q_k·X, dir_k) ⊗ Q_k`, where `dir_k` is
the direction of link `k`. Stretch is one step, not iterated, and it ignores joint limits; E4 applies them to
the stretched pose, and the chain then reports `reached` per §4.7 (for example when the tip moves away from
the target by more than the tolerance).

### 6.3 Iteration

Otherwise, with `T` the effective target and `P0` the world root joint `p_0`:

```text
for it = 1 .. iterations:
    // backward pass: pull the tip onto the target
    p_n ← T
    for k = n downto 1:
        if |p_{k−1} − p_k| < RIG_EPS_FRAME: p_{k−1} ← p_k + l_k · rest_dir(k)   // degenerate fallback
        else: p_{k−1} ← p_k + (p_{k−1} − p_k) · (l_k / |p_{k−1} − p_k|)
    // forward pass: re-anchor the root, apply joint limits and carry the roll
    p_0 ← P0 ;  Qp ← Q_par
    for k = 1 .. n:
        c  = normalize(p_k − p_{k−1})                       // requested direction of link k
        Qr = shortest_arc(Q_k · X, c) ⊗ Q_k                  // requested rotation, keeps the roll of Q_k
        if k ≥ 2:                                            // the joint at p_{k−1} lies between links k−1 and k
            r  = conj(R_rest(bones[k−1])) ⊗ conj(Qp) ⊗ Qr   // the E4 frame: posed parent, roll included
            r' = clamp(r, joint(bones[k−1]))                 // transform-fk.md §3
            Qn = Qp ⊗ R_rest(bones[k−1]) ⊗ r'
        else:                                                // the root link: its limit is applied by E4
            Qn = Qr
        Q_k ← Qn ;  p_k ← p_{k−1} + l_k · (Q_k · X) ;  Qp ← Q_k
    // pole rotation (section 6.5), applied once per pass when an effective pole exists
    if Q_eff is present: rotate the chain about the axis of section 6.5
    err = |p_n − T|
    if err ≤ tolerance: break
```

`rest_dir(k) = Q_k^start · X` is the start-of-solve world X axis of link `k`. The break test happens
after each pass, so `iterations` is the number of passes executed.

The joint limit of the joint at `p_{k−1}` is evaluated in the frame that E4 uses (`Qp` is the final posed
parent frame of the pass, roll included). A solved joint therefore satisfies its limit in E4, and E4 does not
move it again. The root link has no limit in the solve; E4 applies its limit and reports it.

### 6.4 Joint limits inside the forward pass

The clamp of the joint at `p_{k−1}` (for `k ≥ 2`) is the one of §6.3: `r = conj(R_rest(child)) ⊗ conj(Qp) ⊗ Qr`
with `child = bones[k−1]`, `r' = clamp(r, joint(child))`, and `Qn = Qp ⊗ R_rest(child) ⊗ r'`. A `Free` joint
returns `r` unchanged. A `Fixed` joint returns the identity, so `Qn = Qp ⊗ R_rest(child)` and the link keeps its
rest direction in the posed parent frame. A ball joint whose requested swing is 90 degrees or more falls back to
the identity under transform-fk.md §3.3, which the limit reports as `limited`.

### 6.5 Pole rotation

When an effective pole `Q_eff` exists (section 3) and `n ≥ 2`, each pass ends with one rotation of the whole
chain about the axis through the root joint and the end effector:

```text
u   = normalize(p_n − p_0)                                     // skipped when |p_n − p_0| < RIG_EPS_FRAME
j   = floor(n / 2)                                             // the middle joint, 1 ≤ j ≤ n − 1
w_m = (p_j − p_0) − dot(p_j − p_0, u) · u
w_Q = (Q_eff − p_0) − dot(Q_eff − p_0, u) · u
if |w_m| ≥ RIG_EPS_FRAME and |w_Q| ≥ RIG_EPS_FRAME:
    ψ = atan2( dot(u, cross(w_m, w_Q)), dot(w_m, w_Q) )
    for k = 1 .. n−1:  p_k ← p_0 + rot(u, ψ) · (p_k − p_0)
    for k = 1 .. n:    Q_k ← rot(u, ψ) ⊗ Q_k
```

The rotation fixes `p_0` and `p_n`, preserves every link length, and keeps the end-effector error of the pass.
After it, `w_m` is a non-negative multiple of `w_Q`, so the middle joint lies on the pole side of the axis.
The joint limits are not re-applied here; E4 applies them after the solve. A pole that lies on the axis, or a
middle joint on the axis, leaves the pass unchanged.

### 6.6 Output

After the last pass the rotation of each link is its `Q_k` (roll carried, pole rotation included). The
end-effector orientation of §3.1 is applied to `Q_n` if present. The bone-local rotations are then
`r_k = conj(R_rest(bones[k−1])) ⊗ conj(Q_{k−1}^parent) ⊗ Q_k`, with `Q_0^parent = Q_par` and zero translation.
The solve blends by weight (§5), and evaluation step E4 then clamps again. The FABRIK solver does not compute
`reached` or `error`; its last-pass `|p_n − T|` is a diagnostic, and the reported flags come from §4.7 only.

### 6.7 Parameters

| Parameter | Value | Source |
|---|---|---|
| `tolerance` | authored, default `RIG_IK_DEFAULT_TOLERANCE` = 1e-7 m | `IkChain::tolerance` |
| `iterations` | authored, default `RIG_IK_DEFAULT_ITERATIONS` = 64, max 256 | `IkChain::iterations` |
| degenerate link threshold | `RIG_EPS_FRAME` = 1e-9 m | §6.3 |
| pole | effective pole rotates the chain by §6.5 | REQ-RIG-022 |

```noema ik.fabrik
def ik.sum_to :: array(f64) -> u64 -> f64 -> f64.
ik.sum_to(Ls, I, Acc) :=
    (   I >= array.len(Ls) -> Acc
    ;   ik.sum_to(Ls, I + 1, Acc + array.at(Ls, I)) ).

def ik.stretch_points :: array(f64) -> vec3 -> vec3 -> u64 -> f64 -> array(vec3) -> array(vec3).
ik.stretch_points(Ls, P0, Dir, K, Run, Acc) :=
    (   K > array.len(Ls) -> Acc
    ;   Run2 is Run + array.at(Ls, K - 1),
        ik.stretch_points(Ls, P0, Dir, K + 1, Run2,
                          array.push(Acc, vec3.add(P0, vec3.scale(Run2, Dir)))) ).

def ik.backward :: array(f64) -> array(vec3) -> u64 -> array(vec3) -> array(vec3).
ik.backward(Ls, Rd, K, P) :=
    (   K < 1 -> P
    ;   Pk is array.at(P, K),
        Dv is vec3.sub(array.at(P, K - 1), Pk),
        Len is vec3.length(Dv),
        Lk is array.at(Ls, K - 1),
        New is ( Len < rig.eps_frame -> vec3.add(Pk, vec3.scale(Lk, array.at(Rd, K - 1)))
               ; vec3.add(Pk, vec3.scale(Lk / Len, Dv)) ),
        ik.backward(Ls, Rd, K - 1, array.set(P, K - 1, New)) ).

def ik.forward :: chain_arrays -> u64 -> quat -> array(vec3) -> array(quat) -> fabrik_state.
ik.forward(Cfg, K, Qp, Ps, Qs) :=
    Chain(Ls, Js, Rests, Rd) is Cfg,
    (   K > array.len(Ls) -> Fab(Ps, Qs)
    ;   C is vec3.normalize(vec3.sub(array.at(Ps, K), array.at(Ps, K - 1))),
        Qk is array.at(Qs, K - 1),
        Qr is quat.mul(ik.shortest_arc(quat.rotate(Qk, Vec3(1, 0, 0)), C), Qk),
        Rest is array.at(Rests, K - 1),
        Qn is ( K >= 2 ->
                  R is quat.mul(quat.mul(quat.conj(Rest), quat.conj(Qp)), Qr),
                  Clamp(R2, _) is fk.clamp_joint(R, array.at(Js, K - 1)),
                  quat.mul(quat.mul(Qp, Rest), R2)
              ; Qr ),
        Pk is vec3.add(array.at(Ps, K - 1), vec3.scale(array.at(Ls, K - 1), quat.rotate(Qn, Vec3(1, 0, 0)))),
        ik.forward(Cfg, K + 1, Qn, array.set(Ps, K, Pk), array.set(Qs, K - 1, Qn)) ).

def ik.pole_rotate_points :: array(vec3) -> vec3 -> quat -> u64 -> u64 -> array(vec3).
ik.pole_rotate_points(Ps, P0, Rot, K, N) :=
    (   K >= N -> Ps
    ;   Pk is vec3.add(P0, quat.rotate(Rot, vec3.sub(array.at(Ps, K), P0))),
        ik.pole_rotate_points(array.set(Ps, K, Pk), P0, Rot, K + 1, N) ).

def ik.pole_rotate_quats :: array(quat) -> quat -> u64 -> array(quat).
ik.pole_rotate_quats(Qs, Rot, K) :=
    (   K >= array.len(Qs) -> Qs
    ;   ik.pole_rotate_quats(array.set(Qs, K, quat.mul(Rot, array.at(Qs, K))), Rot, K + 1) ).

def ik.pole :: option(vec3) -> fabrik_state -> fabrik_state.
ik.pole(None(), State) := State.
ik.pole(Some(QEff), Fab(Ps, Qs)) :=
    N is array.len(Qs),
    P0 is array.at(Ps, 0),
    Span is vec3.sub(array.at(Ps, N), P0),
    (   vec3.length(Span) < rig.eps_frame -> Fab(Ps, Qs)
    ;   U is vec3.normalize(Span),
        J is N / 2,
        Wm is ik.project(vec3.sub(array.at(Ps, J), P0), U),
        Wq is ik.project(vec3.sub(QEff, P0), U),
        (   vec3.length(Wm) >= rig.eps_frame and vec3.length(Wq) >= rig.eps_frame ->
            Psi is math.atan2(vec3.dot(U, vec3.cross(Wm, Wq)), vec3.dot(Wm, Wq)),
            Rot is fk.rot(U, Psi),
            Fab(ik.pole_rotate_points(Ps, P0, Rot, 1, N), ik.pole_rotate_quats(Qs, Rot, 0))
        ;   Fab(Ps, Qs) ) ).

def ik.fabrik_pass :: chain_arrays -> vec3 -> vec3 -> quat -> option(vec3) -> fabrik_state -> fabrik_state.
ik.fabrik_pass(Cfg, T, P0, Qpar, QEff, Fab(Ps, Qs)) :=
    Chain(Ls, _, _, Rd) is Cfg,
    N is array.len(Ls),
    Back is ik.backward(Ls, Rd, N, array.set(Ps, N, T)),
    ik.pole(QEff, ik.forward(Cfg, 1, Qpar, array.set(Back, 0, P0), Qs)).

def ik.fabrik_loop :: chain_arrays -> vec3 -> vec3 -> quat -> option(vec3) -> f64 -> u64 -> u64 -> fabrik_state -> fabrik_result.
ik.fabrik_loop(Cfg, T, P0, Qpar, QEff, Tolerance, Iterations, It, State) :=
    Next is ik.fabrik_pass(Cfg, T, P0, Qpar, QEff, State),
    Fab(Ps, _) is Next,
    Err is vec3.length(vec3.sub(array.at(Ps, array.len(Ps) - 1), T)),
    (   Err =< Tolerance -> Solved(Next, It)
    ;   It >= Iterations -> Solved(Next, It)
    ;   ik.fabrik_loop(Cfg, T, P0, Qpar, QEff, Tolerance, Iterations, It + 1, Next) ).

def ik.stretch_quats :: array(quat) -> vec3 -> u64 -> array(quat).
ik.stretch_quats(Qs, Dir, K) :=
    (   K >= array.len(Qs) -> Qs
    ;   Qk is array.at(Qs, K),
        Q2 is quat.mul(ik.shortest_arc(quat.rotate(Qk, Vec3(1, 0, 0)), Dir), Qk),
        ik.stretch_quats(array.set(Qs, K, Q2), Dir, K + 1) ).

def ik.fabrik :: chain_arrays -> vec3 -> vec3 -> quat -> option(vec3) -> f64 -> u64 -> fabrik_state -> fabrik_result.
ik.fabrik(Cfg, T, P0, Qpar, QEff, Tolerance, Iterations, Fab(Ps, Qs)) :=
    Chain(Ls, _, _, _) is Cfg,
    D0 is vec3.length(vec3.sub(T, P0)),
    (   D0 >= ik.sum_to(Ls, 0, 0) ->
        Dir is vec3.div(vec3.sub(T, P0), D0),
        Stretched(Fab(ik.stretch_points(Ls, P0, Dir, 1, 0, [P0]), ik.stretch_quats(Qs, Dir, 0)))
    ;   ik.fabrik_loop(Cfg, T, P0, Qpar, QEff, Tolerance, Iterations, 1, Fab(Ps, Qs)) ).
```

The block restates §6.2 and §6.3 over arrays: `Ps` holds the joints `p_0 .. p_n` (index `k`) and `Qs` the link rotations `Q_1 .. Q_n` (index `k − 1`); `Chain(Ls, Js, Rests, Rd)` holds the lengths `l_k`, the joint limits of `bones[k−1]`, the rest rotations `R_rest(bones[k−1])` and the start-of-solve directions `rest_dir(k)`. `ik.sum_to` and `ik.stretch_points` are the left-to-right sums `L = Σ l_k` and `Σ_{i≤k} l_i` of the stretch (§6.2; each is the `fixed_tree_reduce` of at most 32 terms, which is the left fold), the stretch applies when `d₀ ≥ L`, and the stretched rotations are `shortest_arc(Q_k · X, dir) ⊗ Q_k`. `ik.backward` is the backward pass from `p_n = T` down to `k = 1`, with the degenerate fallback when `|p_{k−1} − p_k| < RIG_EPS_FRAME` and the scale `l_k / |p_{k−1} − p_k|` computed before the vector product, as the text writes it. `ik.forward` is the forward pass from the re-anchored root: the requested direction is `normalize(p_k − p_{k−1})` with the updated `p_{k−1}`, `Qr = shortest_arc(Q_k · X, c) ⊗ Q_k`, and for `k ≥ 2` the clamp in the E4 frame, `r = conj(R_rest) ⊗ conj(Qp) ⊗ Qr`, `Qn = Qp ⊗ R_rest ⊗ r'` (read `(Qp ⊗ R_rest) ⊗ r'`); the root link takes `Qr`. `ik.pole` is §6.5 with `j = ⌊n / 2⌋` (integer division of a positive `n`), skipped when `|p_n − p_0| < RIG_EPS_FRAME` or when either projection has length below `RIG_EPS_FRAME`, and `ik.fabrik_loop` ends a pass with the break test `err ≤ tolerance` and stops after `iterations` passes, returning the pass count. `iterations ≥ 1` by rule C5. The block does not restate the end-effector orientation of §3.1, the weight blend of §5 or the output rotations of §6.6, which are `ik.roll_toward`, `ik.slerp` and `fk.e4_input`. `ik.fabrik` selects the stretch when `d₀ ≥ L` and the iteration otherwise, and its result `Stretched(..)` carries no pass count: the text says the stretch "is one step, not iterated" and `IkReport::iterations` is 1 for it, the one step executed, since `iterations` is the number of passes executed. The initial arrays are the world transforms `W⁰` (§6.1), and `Q_par` is the identity for a root link without a parent (§8).

```noema ik.fabrik_fields
def ik.fabrik_state_of :: fabrik_result -> fabrik_state.
ik.fabrik_state_of(Solved(State, _)) := State.
ik.fabrik_state_of(Stretched(State)) := State.

def ik.fabrik_passes :: fabrik_result -> u64.
ik.fabrik_passes(Solved(_, It)) := It.
ik.fabrik_passes(Stretched(_)) := 0.

def ik.fabrik_points :: fabrik_result -> array(vec3).
ik.fabrik_points(Result) := Fab(Ps, _) is ik.fabrik_state_of(Result), Ps.

def ik.state_points :: fabrik_state -> array(vec3).
ik.state_points(Fab(Ps, _)) := Ps.

def ik.fabrik_rotations :: fabrik_result -> array(quat).
ik.fabrik_rotations(Result) := Fab(_, Qs) is ik.fabrik_state_of(Result), Qs.

def ik.chain_lengths :: chain_arrays -> array(f64).
ik.chain_lengths(Chain(Ls, _, _, _)) := Ls.
```

The accessors of the result of `ik.fabrik`: its joints `p_0 .. p_n`, its link rotations, the number of passes executed (0 after a stretch) and the link lengths of a chain.

### REQ-RIG-021 — FABRIK converges, stretches and respects joint limits

- **Statement:** The FABRIK solver of §6 iterates the backward and forward passes of §6.3 in that exact order, applies the pole rotation of §6.5 after each forward pass, stops at the first pass whose end-effector error is within the chain's tolerance, returns after at most `iterations` passes, stretches when the target is beyond reach, and applies the joint limits inside the forward pass in the frame that E4 uses.
- **Priority:** must

#### AC-RIG-021.1 — Convergence is reported honestly

- **Criterion:** For 10,000 random chains of 2 to 32 links with targets inside reach, the solver's error `|p_n − T|` after its last pass is at most the tolerance if and only if the pass count is below `iterations` or the error is at most the tolerance at the last pass, and the flags of §4.7 computed by E5 satisfy `reached = (error ≤ tolerance)` and `error` equals the recomputed `|E_eval − T_eff|` within 1e-12, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12 on the error field)

```formal
statement := all(C, ik.fabrik_case, all(R, fabrik_result, all(Ev, evaluation,
        holds(array.len(ik.chain_lengths(cfg(C))) >= 2 and array.len(ik.chain_lengths(cfg(C))) =< 32
              and vec3.length(vec3.sub(target(C), p0(C))) < array.fold1(ik.chain_lengths(cfg(C)), f64.add)
              and R == ik.fabrik(cfg(C), target(C), p0(C), qpar(C), qeff(C), tolerance(C), iterations(C), state0(C)))
        => (holds((vec3.length(vec3.sub(array.at(ik.fabrik_points(R), array.len(ik.chain_lengths(cfg(C)))), target(C))) =< tolerance(C))
                  == (ik.fabrik_passes(R) < iterations(C)
                      or vec3.length(vec3.sub(array.at(ik.fabrik_points(R), array.len(ik.chain_lengths(cfg(C)))), target(C))) =< tolerance(C)))
            & (holds(Ev == result.ok(fk.evaluate(skeleton(C), pose(C))))
               => (holds(reached(ik.report_of(Ev, name(chain(C)))) == (error(ik.report_of(Ev, name(chain(C)))) =< tolerance(chain(C))))
                   & holds(f64.abs(error(ik.report_of(Ev, name(chain(C))))
                                   - vec3.length(vec3.sub(ik.e_eval(skeleton(C), Ev, chain(C)), ik.effective_target(chain(C), pose(C))))) =< 1.0e-12))))))).
evidence := sampled(gen.FabrikInsideReachCase, 10000).
```

#### AC-RIG-021.2 — Stretch

- **Criterion:** For 10,000 random chains with targets beyond reach, all link directions after the stretch are equal to `(T − p_0)/|T − p_0|` within 1e-12, and the tip lies at distance `L` from `p_0` within 1e-9 m, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12 and 1e-9 m)

```formal
statement := all(C, ik.fabrik_case, all(R, fabrik_result, all(Dir, vec3,
        holds(array.len(ik.chain_lengths(cfg(C))) >= 2 and array.len(ik.chain_lengths(cfg(C))) =< 32
              and vec3.length(vec3.sub(target(C), p0(C))) > array.fold1(ik.chain_lengths(cfg(C)), f64.add)
              and Dir == vec3.normalize(vec3.sub(target(C), p0(C)))
              and R == ik.fabrik(cfg(C), target(C), p0(C), qpar(C), qeff(C), tolerance(C), iterations(C), state0(C)))
        => (all(K, u64,
                holds(1 =< K and K =< array.len(ik.chain_lengths(cfg(C))))
                => holds(vec3.length(vec3.sub(vec3.normalize(vec3.sub(array.at(ik.fabrik_points(R), K), array.at(ik.fabrik_points(R), K - 1))), Dir)) =< 1.0e-12
                         and vec3.length(vec3.sub(quat.rotate(array.at(ik.fabrik_rotations(R), K - 1), Vec3(1.0, 0.0, 0.0)), Dir)) =< 1.0e-12))
            & holds(f64.abs(vec3.length(vec3.sub(array.at(ik.fabrik_points(R), array.len(ik.chain_lengths(cfg(C)))), p0(C)))
                            - array.fold1(ik.chain_lengths(cfg(C)), f64.add)) =< 1.0e-9))))).
evidence := sampled(gen.FabrikBeyondReachCase, 10000).
```

#### AC-RIG-021.3 — Limits inside the solve, in the E4 frame

- **Criterion:** For 10,000 random chains that are the only enabled chain of their skeleton, with weight 1, no orientation target, interior joints (at `p_1` to `p_{n−1}`) carrying `Ball` or `Hinge` limits and random roll on every link, and in which neither `bones[0]` nor any ancestor of it is flagged `limited` by E4 and no interior joint takes the identity fallback of transform-fk.md §3.3 in the solve, the rotation of every interior joint that E4 receives from the solve satisfies its limit within 1e-9 radians, and E4 reports `limited = false` for every interior joint, in 100% of cases. The pole rotation of §6.5 rotates a parent and its child by the same left factor, so it leaves every interior joint rotation unchanged; the end-effector roll of §3.1 and the weight blend of §5 do not, which is why they are excluded here and covered by AC-RIG-021.5.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9 rad)

```formal
statement := all(C, ik.limited_interior_chain_case, all(Ev, evaluation, all(J, u64,
        holds(Ev == result.ok(fk.evaluate(skeleton(C), pose(C)))
              and array.len(map.keys(ik_chains(skeleton(C)))) == 1
              and ik.effective_weight(chain(C), pose(C)) == 1.0
              and 1 =< J and J < array.len(bones(chain(C))))
        => (holds(fk.moved_angle(quat.mul(quat.conj(map.get(fk.e4_received(skeleton(C), pose(C)), array.at(bones(chain(C)), J))),
                                          rotation(fk.clamp_joint(map.get(fk.e4_received(skeleton(C), pose(C)), array.at(bones(chain(C)), J)),
                                                                   joint(map.get(bones(skeleton(C)), array.at(bones(chain(C)), J))))))) =< 1.0e-9)
            & holds(\+ array.any(limited(Ev), Same(array.at(bones(chain(C)), J)))))))).
evidence := sampled(gen.LimitedInteriorChainCase, 10000).
```

#### AC-RIG-021.5 — Flags and limits when the solve is changed after clamping

- **Criterion:** For 10,000 random chains in which the weight lies in `(0, 1)`, or the target has an orientation, or an interior joint takes the identity fallback of transform-fk.md §3.3, or a bone of the root's ancestry is flagged `limited` by E4: for every interior joint, E4 flags `limited` exactly when the clamp of transform-fk.md §5 E4, applied to the rotation E4 computes from the final posed parent frame, moves that rotation by more than `RIG_EPS_ANGLE` or takes the identity fallback; and the rotation of every interior joint in the returned `Evaluation` satisfies its limit within `RIG_EPS_ANGLE`, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance `RIG_EPS_ANGLE` = 1e-12 rad)

```formal
statement := all(C, ik.solve_changed_after_clamping_case, all(Ev, evaluation, all(J, u64,
        holds(Ev == result.ok(fk.evaluate(skeleton(C), pose(C)))
              and 1 =< J and J < array.len(bones(chain(C))))
        => (holds(array.any(limited(Ev), Same(array.at(bones(chain(C)), J)))
                  == fk.e4_limited(map.get(fk.e4_received(skeleton(C), pose(C)), array.at(bones(chain(C)), J)),
                                   rotation(fk.clamp_joint(map.get(fk.e4_received(skeleton(C), pose(C)), array.at(bones(chain(C)), J)),
                                                            joint(map.get(bones(skeleton(C)), array.at(bones(chain(C)), J))))),
                                   limited(fk.clamp_joint(map.get(fk.e4_received(skeleton(C), pose(C)), array.at(bones(chain(C)), J)),
                                                           joint(map.get(bones(skeleton(C)), array.at(bones(chain(C)), J)))))))
            & holds(fk.moved_angle(quat.mul(quat.conj(rotation(map.get(bones(pose(Ev)), array.at(bones(chain(C)), J)))),
                                            rotation(fk.clamp_joint(rotation(map.get(bones(pose(Ev)), array.at(bones(chain(C)), J))),
                                                                     joint(map.get(bones(skeleton(C)), array.at(bones(chain(C)), J))))))) =< rig.eps_angle))))).
evidence := sampled(gen.SolveChangedCase, 10000).
```

#### AC-RIG-021.4 — Flags under partial weight for FABRIK

- **Criterion:** For 10,000 random `Fabrik` chains of 2 to 32 links, targets inside and beyond reach, random weights `w` in `(0, 1)` and random tolerances in `RIG_IK_TOLERANCE_RANGE`, the `IkReport` of the evaluation has `reached = (error ≤ tolerance)` and `error` equal to the recomputed `|E_eval − T_eff|` of §4.7 within 1e-12 on the `world` transforms of the returned `Evaluation`, in 100% of cases. The solver's own last-pass value is not used for either flag.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, ik.fabrik_evaluated_case, all(Ev, evaluation,
        holds(solver(chain(C)) == Fabrik()
              and array.len(bones(chain(C))) >= 2 and array.len(bones(chain(C))) =< 32
              and 0.0 < ik.effective_weight(chain(C), pose(C)) and ik.effective_weight(chain(C), pose(C)) < 1.0
              and 1.0e-9 =< tolerance(chain(C)) and tolerance(chain(C)) =< 1.0e-3
              and Ev == result.ok(fk.evaluate(skeleton(C), pose(C))))
        => (holds(reached(ik.report_of(Ev, name(chain(C)))) == (error(ik.report_of(Ev, name(chain(C)))) =< tolerance(chain(C))))
            & holds(f64.abs(error(ik.report_of(Ev, name(chain(C))))
                            - vec3.length(vec3.sub(ik.e_eval(skeleton(C), Ev, chain(C)), ik.effective_target(chain(C), pose(C))))) =< 1.0e-12)))).
evidence := sampled(gen.FabrikPartialWeightCase, 10000).
```

## 7. Pole policy and determinism

### REQ-RIG-022 — Pole targets fix the bend plane of every chain that has one, and the solvers are deterministic

- **Statement:** The effective pole of §3 fixes the bend plane of a `TwoBone` chain by §4.4, and of an `Fabrik` chain of two or more links by the axis rotation of §6.5. A chain without an effective pole and a `Fabrik` chain take no pole rotation. Every solver step is a pure function of its inputs with the operation order given in this file.
- **Priority:** must

#### AC-RIG-022.1 — Solver determinism

- **Criterion:** For 100,000 random chains and targets, two solves in the same process and the same solve on native x86-64, native aarch64 and wasm32 return bit-identical `IkReport` values and bit-identical rotations, in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(100000, chain_and_target)].
do := [solve_twice_in_same_process(), solve_on_native_x86_64(), solve_on_native_aarch64(), solve_on_wasm32()].
expect := [ik_report_bit_identical == true, rotations_bit_identical == true].
```

#### AC-RIG-022.2 — FABRIK puts the middle joint on the pole side

- **Criterion:** For 10,000 random `Fabrik` chains of 2 to 32 links with an effective pole, after the solve (before E4) the middle joint `p_{floor(n/2)}` satisfies `dot(w_m, w_Q) ≥ 0` within 1e-9, with `w_m` and `w_Q` as defined in §6.5, in every case where both are non-degenerate; the end points `p_0` and `p_n` are unchanged by the pole rotation within 1e-9 m, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9)

```formal
statement := all(C, ik.fabrik_pole_case, all(R, fabrik_result, all(Q, vec3, all(U, vec3, all(M, vec3,
        holds(array.len(ik.chain_lengths(cfg(C))) >= 2 and array.len(ik.chain_lengths(cfg(C))) =< 32
              and qeff(C) == Some(Q)
              and R == ik.fabrik(cfg(C), target(C), p0(C), qpar(C), qeff(C), tolerance(C), iterations(C), state0(C))
              and U == vec3.normalize(vec3.sub(array.at(ik.fabrik_points(R), array.len(ik.chain_lengths(cfg(C)))), array.at(ik.fabrik_points(R), 0)))
              and M == vec3.sub(array.at(ik.fabrik_points(R), array.len(ik.chain_lengths(cfg(C))) / 2), array.at(ik.fabrik_points(R), 0)))
        => ((holds(vec3.length(ik.project(M, U)) >= rig.eps_frame
                   and vec3.length(ik.project(vec3.sub(Q, array.at(ik.fabrik_points(R), 0)), U)) >= rig.eps_frame)
             => holds(vec3.dot(ik.project(M, U), ik.project(vec3.sub(Q, array.at(ik.fabrik_points(R), 0)), U)) >= -1.0e-9))
            & holds(vec3.length(vec3.sub(array.at(ik.state_points(ik.pole(Some(Q), ik.fabrik_state_of(R))), 0),
                                         array.at(ik.fabrik_points(R), 0))) =< 1.0e-9)
            & holds(vec3.length(vec3.sub(array.at(ik.state_points(ik.pole(Some(Q), ik.fabrik_state_of(R))), array.len(ik.chain_lengths(cfg(C)))),
                                         array.at(ik.fabrik_points(R), array.len(ik.chain_lengths(cfg(C)))))) =< 1.0e-9))))))).
evidence := sampled(gen.FabrikPoleCase, 10000).
```

## 8. Edge cases

| Case | Behaviour |
|---|---|
| Target equals root joint, `l1 ≠ l2` | `d < lo`: too close, elbow at `l1` along the fallback normal, `reached` follows §4.7 (false unless the end effector is within tolerance of `T`). |
| Target equals root joint, `l1 = l2` | `d' = 0`; `cosβ = 0`; elbow on the fallback normal at `l1`; `reached` follows §4.7. |
| Target exactly at `hi` | Fully extended; `d' = hi`; `sinβ = 0`; elbow on the reach line; pole fallback applies. |
| Target exactly at `lo` (`lo > 0`) | Fully folded; `cosβ = ±1`; pole fallback applies. |
| Chain links with a non-zero pose translation | Ignored (section 3, transform-fk.md §5 E2); validation warning `chain_translation`. |
| Chain whose root link has no parent | Allowed; `Q_par` is identity. |
| Pose entry for a chain with `enabled = false` | The chain is not solved and produces no `IkReport`. |
| Pole coincident with the root joint | The bend plane is undefined. The solver falls back as in §4.4 (TwoBone) or applies no rotation (FABRIK); validation reports the warning `pole_at_root` (pixels-validation.md §4). |

## 9. Complexity

- TwoBone: `O(1)` per chain.
- FABRIK: `O(n · it)` per chain for `n ≤ 32` links and `it ≤ 256` passes, which is at most
  `32 · 256 = 8192` link updates per chain; the pole rotation adds `O(n)` per pass.

## Testing requirements

TEST-RIG-008 to TEST-RIG-011 in [tests.md](tests.md).
