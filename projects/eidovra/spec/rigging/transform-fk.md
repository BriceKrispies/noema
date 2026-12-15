# Forward kinematics, rest and bind frames, joint limits and evaluation order

Owner: RIG. Index: [index.md](index.md). Types: [data-structures.md](data-structures.md).

This file defines how a skeleton and a pose become world transforms, how joint limits clamp a
rotation, and the order in which all constraints are evaluated. Its results feed IK
([ik.md](ik.md)), skinning ([skinning.md](skinning.md)), sockets, contacts and the pixel rules
([pixels-validation.md](pixels-validation.md)).

## 1. Rest frames

### 1.1 Quaternion conventions

For unit quaternions `a = (ax, ay, az, aw)` and `b`:

- Product `a ⊗ b` is the Hamilton product of GEO's quaternion type (`a ⊗ b` applies `b` first).
- Conjugate `conj(a) = (-ax, -ay, -az, aw)`; for a unit quaternion `conj(a) = a⁻¹`.
- `rot(u, θ) = (sin(θ/2)·u, cos(θ/2))` for a unit axis `u`.
- `rot_x(θ) = rot(X, θ)` with `X = (1, 0, 0)`.
- Every sine, cosine, arctangent and other transcendental function is one of the elementary functions of
  contracts §10 rule 3, which are Noema definitions under ADR-0015 with agreement evidence. The square root
  is IEEE and needs no wrapper.

### 1.2 Alignment and rest rotation

`align_x(d)` is the minimal rotation taking `X` to the unit vector `d`:

```text
c = 1 + d.x
if c > RIG_EPS_ANGLE:
    q = normalize( (0, -d.z, d.y, c) )        // xyz = X × d, w = 1 + X·d
else:                                         // d ≈ −X: any rotation by π about an axis ⟂ X
    q = (0, 0, 1, 0)                          // rot(Z, π)
```

The rest rotation of a bone with `direction` `d` and `roll` `ρ` is

```text
R_rest(b) = align_x(b.direction) ⊗ rot_x(b.roll)
```

`rot_x(ρ)` turns the bone about its own +X axis, so the bone's +X axis is `d` and its roll is `ρ`.
The bone's tail in its parent frame is `tail = head + length · (R_rest(b) · X)`, which equals
`head + length · d` (REQ-RIG-002). The bone-local +Y at rest is `R_rest(b) · Y`; this is the definition
of "up at rest" that contracts §7.2 leaves open (`_interfaces.md`, CI-RIG-01).

**Notation of the formula blocks of this file.** Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2. A numeral without a point (`0`, `1`, `2`) denotes the `f64` of that value, and `A²` is `A * A`. A chain `a ⊗ b ⊗ c` is read left to right, `(a ⊗ b) ⊗ c`, because the product is associative only in exact arithmetic. `vec3.*` and `quat.*` are the operations of GEO (`geometry/vectors-transform.md`: `vec3.dot` sums `(x·x' + y·y') + z·z'`, `vec3.length` is `sqrt(dot)`, `vec3.normalize` is `self / length`, `quat.mul` is the Hamilton product, `quat.rotate` is `mul_vec3`); `quat.normalize(p)` is `p / sqrt(p · p)` with the dot summed in component order `x, y, z, w` (data-structures.md §0). `math.sin`, `math.cos`, `math.tan`, `math.atan2`, `math.acos` and `math.exp` are the elementary functions of contracts §10 rule 3, `math.sqrt` is the IEEE square root, and `math.pi` is the `f64` nearest to π. `rig.eps_angle`, `rig.eps_frame` and `geo.eps_unit` are `RIG_EPS_ANGLE`, `RIG_EPS_FRAME` and `GEO_EPS_UNIT` (`data-structures.md` section 1). The block and the text beside it must agree; a disagreement is a deficiency.

```noema fk.rest
def fk.align_x :: vec3 -> quat.
fk.align_x(Vec3(Dx, Dy, Dz)) :=
    C is 1 + Dx,
    (   C > rig.eps_angle -> quat.normalize(Quat(0, -Dz, Dy, C))
    ;   Quat(0, 0, 1, 0) ).

def fk.rot :: vec3 -> f64 -> quat.
fk.rot(Vec3(Ux, Uy, Uz), Theta) :=
    H is Theta / 2,
    S is math.sin(H),
    Quat(S * Ux, S * Uy, S * Uz, math.cos(H)).

def fk.rot_x :: f64 -> quat.
fk.rot_x(Theta) := fk.rot(Vec3(1, 0, 0), Theta).

def fk.rest_rotation :: bone -> quat.
fk.rest_rotation(Bone) := quat.mul(fk.align_x(direction(Bone)), fk.rot_x(roll(Bone))).
```

The block restates `align_x`, `rot` and `R_rest(b) = align_x(b.direction) ⊗ rot_x(b.roll)` of this section: the branch `c > RIG_EPS_ANGLE` is the strict comparison of the text, and the fallback is `rot(Z, π)`, which is the written quaternion `(0, 0, 1, 0)`. `θ / 2` is exact in binary64, so `sin(θ/2)` and `cos(θ/2)` use the same argument.

### 1.3 Rest local transform

The rest local transform of bone `b` maps bone-local coordinates to the frame of its parent bone
(skeleton space for the root):

```text
L_rest(b) = (q = R_rest(b), p = b.head)          // x_parent = b.head + R_rest(b) · x_local
```

## 2. Posed local transform and world transform

### 2.1 Posed local transform

For a pose entry `P(b) = (r, t)` (`BonePose`, `r` a unit quaternion, `t` metres in the bone-local
frame), the posed local transform of bone `b` is the rest transform followed by the pose in the bone's
own frame:

```text
q_local(b) = R_rest(b) ⊗ r
p_local(b) = b.head + R_rest(b) · t
```

Derivation: a bone-local point `u` is first moved by the pose, `u' = r·u + t`, then placed in the
parent frame by the rest transform, `p = head + R_rest·u'`. This gives the two formulas above.

### 2.2 World transform

Bones are visited in export order (data-structures §4.3). With `W_root = identity` for the root:

```text
W(b) = W(parent(b)) ∘ [q_local(b), p_local(b)]      // parent(b) = skeleton space when absent
```

Each `W(b)` is a rigid transform (rotation and translation, no scale). Its rotation is
`q_world(b) = q_world(parent) ⊗ q_local(b)` and its translation is
`p_world(b) = p_world(parent) + q_world(parent) · p_local(b)`.

The world head of bone `b` is `p_world(b)`. Its world tail is
`p_world(b) + length · (q_world(b) · X)`.

```noema fk.world
def fk.identity :: rigid.
fk.identity() := Rigid(Quat(0, 0, 0, 1), Vec3(0, 0, 0)).

def fk.local :: bone -> bone_pose -> rigid.
fk.local(Bone, BonePose(R, T)) :=
    Rigid(quat.mul(fk.rest_rotation(Bone), R),
          vec3.add(head(Bone), quat.rotate(fk.rest_rotation(Bone), T))).

def fk.compose :: rigid -> rigid -> rigid.
fk.compose(Rigid(Qp, Pp), Rigid(Q, P)) :=
    Rigid(quat.mul(Qp, Q), vec3.add(Pp, quat.rotate(Qp, P))).

def fk.parent_world :: map -> bone -> rigid.
fk.parent_world(Acc, Bone) :=
    case(parent(Bone), [None() => fk.identity(), Some(P) => map.get(Acc, P)]).

def fk.world_from :: skeleton -> pose -> u64 -> map -> map.
fk.world_from(Skel, Pose, I, Acc) :=
    (   I >= array.len(export_order(Skel)) -> Acc
    ;   B is array.at(export_order(Skel), I),
        W is fk.compose(fk.parent_world(Acc, B), fk.local(B, pose.entry(Pose, id(B)))),
        fk.world_from(Skel, Pose, I + 1, map.insert(Acc, id(B), W)) ).

def fk.world :: skeleton -> pose -> map.
fk.world(Skel, Pose) := fk.world_from(Skel, Pose, 0, map.empty()).
```

The block restates §2.1 and §2.2: `q_local = R_rest ⊗ r`, `p_local = head + R_rest · t`, `q_world = q_parent ⊗ q_local` and `p_world = p_parent + q_parent · p_local`, with the bones visited by increasing index of the export order, so a parent is always in `Acc` before its child. `pose.entry(Pose, B)` is the entry of the bone, the identity entry when the pose has none (`BonePose::IDENTITY`). The root's parent world is the identity. The world tail of §2.2 is `p_world + length · (q_world · X)`, with `length * v` taken componentwise.

### REQ-RIG-010 — Forward kinematics composes rest and pose in the fixed order of §2

- **Statement:** The world transform of every bone is computed by the recurrence of §2.2 with the local transforms of §2.1, visiting bones in export order. The composition order is part of the definition: `R_rest ⊗ r` and `head + R_rest·t`, applied parent first.
- **Priority:** must

#### AC-RIG-010.1 — Analytic two-bone check

- **Criterion:** Skeleton space: a root bone with head `(0, 0, 0)`, direction `(0, 1, 0)`, roll 0, length 1; a child bone with head `(1, 0, 0)` in the root's bone-local frame, rest direction `(1, 0, 0)`, roll 0, length 1; the child's pose is `r = rot(Z, π/2)` with zero translation. The child's world tail is `(-1, 1, 0)` within `RIG_EPS_FRAME` (1e-9 m), in 100% of 1,000 evaluations (the case is fixed; the criterion is a regression of the composition order, and the value follows by hand from §1.2 and §2.2: root rotation `rot(Z, π/2)`, child world rotation `rot(Z, π)`).
- **Verification:** unit
- **Class:** approximate (tolerance 1e-9 m)

```formal
statement := holds(vec3.length(vec3.sub(
        fk.world_tail(
            fk.compose(
                fk.compose(fk.identity(), fk.local(rig.bone(Vec3(0.0, 0.0, 0.0), Vec3(0.0, 1.0, 0.0), 0.0, 1.0),
                                                   BonePose(Quat(0.0, 0.0, 0.0, 1.0), Vec3(0.0, 0.0, 0.0)))),
                fk.local(rig.bone(Vec3(1.0, 0.0, 0.0), Vec3(1.0, 0.0, 0.0), 0.0, 1.0),
                         BonePose(fk.rot(Vec3(0.0, 0.0, 1.0), math.pi / 2.0), Vec3(0.0, 0.0, 0.0)))),
            rig.bone(Vec3(1.0, 0.0, 0.0), Vec3(1.0, 0.0, 0.0), 0.0, 1.0)),
        Vec3(-1.0, 1.0, 0.0))) =< 1.0e-9).
evidence := concrete.
```

#### AC-RIG-010.2 — Rigidity of world transforms

- **Criterion:** For 10,000 random skeletons of up to 256 bones with random poses, every world rotation has norm 1 within `GEO_EPS_UNIT` (1e-12) and every world transform has determinant 1 within 1e-12, in 100% of bones.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.skeleton_pose_case, all(B, bone,
        holds(array.any(export_order(skeleton(C)), Same(B)))
        => holds(f64.abs(quat.length(rotation(map.get(fk.world(skeleton(C), pose(C)), id(B)))) - 1.0) =< 1.0e-12
                 and f64.abs(quat.matrix_det(rotation(map.get(fk.world(skeleton(C), pose(C)), id(B)))) - 1.0) =< 1.0e-12))).
evidence := sampled(gen.SkeletonPoseUpTo256Bones, 10000).
```

#### AC-RIG-010.3 — Order sensitivity is detected

- **Criterion:** For 10,000 random two-bone configurations with non-zero rotations, the world tail computed with the order of §2.2 equals the tail computed by an independent reference that applies the same rules in the same order, within 1e-12; the reference with the two products swapped differs from the specified result by more than 1e-6 m in at least 99% of configurations (so the order is observable).
- **Verification:** property
- **Class:** approximate (tolerance 1e-12 for agreement; 1e-6 m separation for the swapped order)

```formal
statement := all(C, fk.two_bone_case,
        holds(vec3.length(vec3.sub(fk.two_bone_tail(C), fk.matrix_two_bone_tail(C))) =< 1.0e-12))
    & all(C, fk.two_bone_case,
        holds(fk.swap_gap_above(1.0e-6, C))).
evidence := [sampled(gen.TwoBoneCaseNonZeroRotations, 10000), sampled_share(gen.TwoBoneCaseNonZeroRotations, 10000, 99)].
```

## 3. Joint limits

Limits apply to the pose rotation `r` of a bone, in its rest frame (data-structures §3.2). Clamping
returns a rotation `r'` that satisfies the limit. `Free` returns `r` and `Fixed` returns the identity.

### 3.1 Canonical sign

Before decomposition, `r` is replaced by `−r` when `r.w < 0`. Both represent the same rotation; the
canonical form has `w ≥ 0`, so every decomposed angle lies in `[−π, π]`. Every value returned by a clamp is
its canonical representative (`w ≥ 0`).

### 3.2 Hinge clamp

For a hinge about the bone-local axis `A` (`Y` or `Z`):

```text
φ = 2 · atan2( dot(r.xyz, A), r.w )            // in [−π, π] after §3.1
φ' = clamp(φ, min, max)
r' = rot(A, φ')
```

This is the exact projection onto the hinge: every component of `r` other than rotation about `A`
is discarded.

### 3.3 Ball clamp (swing-twist)

The ball clamp decomposes `r = s ⊗ τ` into a swing `s` and a twist `τ` about `X`:

```text
τ_raw = (r.x, 0, 0, r.w)                       // the twist component about X
if sqrt(r.x² + r.w²) < RIG_EPS_ANGLE:  τ = identity (twist undefined; all of r is swing)
else:                                  τ = normalize(τ_raw)
s = r ⊗ conj(τ)
```

The swing direction is `d = s · X` (a unit vector). The clamp has two cases.

**Domain case `d.x ≤ 0`** (swing of 90 degrees or more). The ball clamp returns the identity rotation,
`limited = true`. The identity lies inside every ball limit, because rule V14 requires the rest pose to
lie inside each limit. Commands reject such a rotation as input (`err:pose.invalid_value`, data-structures
and commands.md); this case arises only for rotations that IK produces (ADR-0561).

**Domain case `d.x > 0`.** The swing angles and the ellipse test are:

```text
θ_y = atan2(d.y, d.x)                           // continuous on d.x > 0
θ_z = atan2(d.z, d.x)
E   = (θ_y / swing_y)² + (θ_z / swing_z)²
```

If `E ≤ 1`, the swing is kept. Otherwise the angles are scaled radially onto the ellipse:

```text
k = 1 / sqrt(E)
θ_y' = k·θ_y ;  θ_z' = k·θ_z                     // |θ'| ≤ RIG_SWING_MAX < π/2
d'   = normalize( (1, tan θ_y', tan θ_z') )     // d'.x > 0
s'   = align_x(d')
```

The twist is clamped in its own range:

```text
φ  = 2 · atan2(τ.x, τ.w)                       // in [−π, π]
φ' = clamp(φ, twist_min, twist_max)
τ' = rot_x(φ')
r' = canonical( s' ⊗ τ' )
```

Because `d.x > 0` on the whole domain, `atan2(d.y, d.x)` and `atan2(d.z, d.x)` are continuous there, and the
map of the domain case is continuous on the open set `d.x > 0`. The discontinuity of the earlier
formulation (DEF-RIG-R1-104) came from swings with `d.x < 0`, which the domain case no longer contains.
The jump between the domain case and the fallback at `d.x = 0` is documented and is never reached by a
command input (ADR-0561).

```noema fk.clamp
def fk.sign_w :: quat -> quat.
fk.sign_w(Quat(X, Y, Z, W)) := ( W < 0 -> Quat(-X, -Y, -Z, -W) ; Quat(X, Y, Z, W) ).

def fk.clamp_to :: f64 -> f64 -> f64 -> f64.
fk.clamp_to(V, Lo, Hi) := ( V < Lo -> Lo ; V > Hi -> Hi ; V ).

def fk.hinge_angle :: hinge_axis -> quat -> f64.
fk.hinge_angle(Axis, Quat(X, Y, Z, W)) :=
    case(Axis, [Y() => 2 * math.atan2(Y, W), Z() => 2 * math.atan2(Z, W)]).

def fk.axis_vector :: hinge_axis -> vec3.
fk.axis_vector(Y()) := Vec3(0, 1, 0).
fk.axis_vector(Z()) := Vec3(0, 0, 1).

def fk.clamp_hinge :: quat -> hinge_axis -> f64 -> f64 -> quat.
fk.clamp_hinge(R, Axis, Min, Max) :=
    Phi is fk.hinge_angle(Axis, fk.sign_w(R)),
    fk.sign_w(fk.rot(fk.axis_vector(Axis), fk.clamp_to(Phi, Min, Max))).

def fk.twist_of :: quat -> quat.
fk.twist_of(Quat(X, _, _, W)) :=
    (   math.sqrt(X * X + W * W) < rig.eps_angle -> Quat(0, 0, 0, 1)
    ;   quat.normalize(Quat(X, 0, 0, W)) ).

def fk.clamp_ball :: quat -> f64 -> f64 -> f64 -> f64 -> clamp_result.
fk.clamp_ball(R0, SwingY, SwingZ, TwistMin, TwistMax) :=
    R is fk.sign_w(R0),
    Tau is fk.twist_of(R),
    S is quat.mul(R, quat.conj(Tau)),
    D is quat.rotate(S, Vec3(1, 0, 0)),
    case(D, [Vec3(Dx, Dy, Dz) =>
        (   Dx =< 0 -> Clamp(Quat(0, 0, 0, 1), true)
        ;   Ty is math.atan2(Dy, Dx),
            Tz is math.atan2(Dz, Dx),
            E is (Ty / SwingY) * (Ty / SwingY) + (Tz / SwingZ) * (Tz / SwingZ),
            fk.clamp_ball_swing(R, Tau, Ty, Tz, E, TwistMin, TwistMax) )]).

def fk.clamp_ball_swing :: quat -> quat -> f64 -> f64 -> f64 -> f64 -> f64 -> clamp_result.
fk.clamp_ball_swing(_, Tau, Ty, Tz, E, TwistMin, TwistMax) :=
    K is ( E =< 1 -> 1 ; 1 / math.sqrt(E) ),
    S2 is fk.swing_quat(K * Ty, K * Tz),
    Quat(Tx, _, _, Tw) is Tau,
    Phi is 2 * math.atan2(Tx, Tw),
    Tau2 is fk.rot_x(fk.clamp_to(Phi, TwistMin, TwistMax)),
    Clamp(fk.sign_w(quat.mul(S2, Tau2)), false).

def fk.swing_quat :: f64 -> f64 -> quat.
fk.swing_quat(Ty, Tz) := fk.align_x(vec3.normalize(Vec3(1, math.tan(Ty), math.tan(Tz)))).

def fk.clamp_joint :: quat -> joint_limit -> clamp_result.
fk.clamp_joint(R, Free()) := Clamp(fk.sign_w(R), false).
fk.clamp_joint(_, Fixed()) := Clamp(Quat(0, 0, 0, 1), false).
fk.clamp_joint(R, Hinge(Axis, Min, Max)) := Clamp(fk.clamp_hinge(R, Axis, Min, Max), false).
fk.clamp_joint(R, Ball(SwingY, SwingZ, TwistMin, TwistMax)) := fk.clamp_ball(R, SwingY, SwingZ, TwistMin, TwistMax).
```

The block restates §3.1 to §3.3. The sign step replaces `r` by `-r` exactly when `r.w < 0`. The hinge angle is `2 · atan2(r.y, r.w)` for the axis `Y` and `2 · atan2(r.z, r.w)` for `Z` (the dot of `r.xyz` with a unit axis selects one component exactly, so no product or sum is rounded). The twist is `τ = normalize((r.x, 0, 0, r.w))` unless `sqrt(r.x² + r.w²) < RIG_EPS_ANGLE`; the swing is `s = r ⊗ conj(τ)`; for `d.x ≤ 0` the result is the identity with the fallback flag `true`, and otherwise `θ_y = atan2(d.y, d.x)`, `θ_z = atan2(d.z, d.x)`, `E = (θ_y / swing_y)² + (θ_z / swing_z)²`. The swing angles are multiplied by `k`, with `k = 1` when `E ≤ 1` (so they are kept, because `x * 1 = x` exactly) and `k = 1 / sqrt(E)` otherwise. The result is `canonical(s' ⊗ τ')` with `s' = align_x(normalize((1, tan θ_y', tan θ_z')))` and `τ' = rot_x(clamp(2 · atan2(τ.x, τ.w), twist_min, twist_max))`. `Fixed` returns the identity and `Free` returns `r` with the sign step of §3.1 applied, which AC-RIG-012.3 requires of an input inside the limit. Both results end with the sign step of §3.1 (`canonical`), so every returned value has `w ≥ 0` in the sense of "its canonical representative"; a result with `w = 0` is not flipped, because the sign step flips only when `w < 0`.

### 3.4 Limit idempotence

`clamp(clamp(r)) = clamp(r)` within `RIG_EPS_ANGLE` on every quaternion component. The second clamp
of a clamped value changes nothing because the clamped value lies on or inside every limit, and the
fallback value is the identity, which is a fixed point.

### REQ-RIG-012 — Joint limits clamp poses exactly into the limit set

- **Statement:** The clamp of §3 maps every unit quaternion to a canonical unit quaternion that satisfies the bone's limit, is idempotent, leaves values already inside the limit unchanged, and is continuous on the swing domain `d.x > 0`.
- **Priority:** must

#### AC-RIG-012.1 — Ball results lie in the ellipse

- **Criterion:** For 100,000 random unit quaternions with `d.x > 0` and random ball limits with `swing_y, swing_z` in `(0.05, 1.5]` and twists in `[-pi, pi]`, the clamped rotation `r'` satisfies `(θ_y/swing_y)² + (θ_z/swing_z)² ≤ 1 + 1e-12` and `twist_min − 1e-12 ≤ φ' ≤ twist_max + 1e-12`, in 100% of cases. For the inputs with `d.x ≤ 0` the output is the identity, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, fk.ball_clamp_case,
        holds(0.05 < swing_y(C) and swing_y(C) =< 1.5 and 0.05 < swing_z(C) and swing_z(C) =< 1.5
              and (0.0 - math.pi) =< twist_min(C) and twist_min(C) =< math.pi
              and (0.0 - math.pi) =< twist_max(C) and twist_max(C) =< math.pi
              and x(fk.swing_dir(rotation(C))) > 0.0)
        => holds((fk.theta_y(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C)))) / swing_y(C))
                   * (fk.theta_y(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C)))) / swing_y(C))
                 + (fk.theta_z(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C)))) / swing_z(C))
                   * (fk.theta_z(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C)))) / swing_z(C))
                 =< 1.0 + 1.0e-12
                 and twist_min(C) - 1.0e-12 =< fk.twist_angle(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))))
                 and fk.twist_angle(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C)))) =< twist_max(C) + 1.0e-12))
    & all(C, fk.ball_clamp_case,
        holds(x(fk.swing_dir(rotation(C))) =< 0.0)
        => holds(rotation(fk.clamp_ball(rotation(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))) == Quat(0.0, 0.0, 0.0, 1.0))).
evidence := [sampled(gen.BallClampCase, 100000), sampled(gen.BallClampCase, 100000)].
```

#### AC-RIG-012.2 — Hinge results lie in the range

- **Criterion:** For 100,000 random unit quaternions and random hinge ranges, the angle of the clamped rotation about the hinge axis lies in `[min − 1e-12, max + 1e-12]` and the clamped rotation is a pure rotation about the hinge axis (its components along the other two axes are below 1e-12), in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, fk.hinge_clamp_case,
        holds(min(C) - 1.0e-12 =< fk.hinge_angle(axis(C), rotation(fk.clamp_hinge(rotation(C), axis(C), min(C), max(C))))
              and fk.hinge_angle(axis(C), rotation(fk.clamp_hinge(rotation(C), axis(C), min(C), max(C)))) =< max(C) + 1.0e-12
              and fk.off_axis_max(axis(C), rotation(fk.clamp_hinge(rotation(C), axis(C), min(C), max(C)))) < 1.0e-12)).
evidence := sampled(gen.HingeClampCase, 100000).
```

#### AC-RIG-012.3 — Idempotence and identity on feasible input

- **Criterion:** For 100,000 random inputs, `clamp(clamp(r))` equals `clamp(r)` as rotations within 1e-12, meaning that after the canonical sign of §3.1 each component differs by at most 1e-12; for 10,000 random inputs already inside the limit (generated inside the feasible set), `clamp(r)` equals the canonical representative of `r` within 1e-12 on each component. Zero violations.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, fk.joint_clamp_case,
        holds(quat.max_component_diff(rotation(fk.clamp_joint(rotation(fk.clamp_joint(rotation(C), limit(C))), limit(C))),
                                      rotation(fk.clamp_joint(rotation(C), limit(C)))) =< 1.0e-12))
    & all(C, fk.joint_clamp_case,
        holds(quat.max_component_diff(rotation(fk.clamp_joint(rotation(C), limit(C))), fk.sign_w(rotation(C))) =< 1.0e-12)).
evidence := [sampled(gen.JointClampCase, 100000), sampled(gen.FeasibleJointClampCase, 10000)].
```

#### AC-RIG-012.4 — Continuity on the swing domain

- **Criterion:** For 100,000 random pairs `(r1, r2)` with `r2 = r1 + e`, where `‖e‖ ≤ 1e-12`, both with `d.x ≥ 0.1` and a ball limit with `swing_y, swing_z` in `(0.05, 1.5]`, the canonical outputs satisfy `‖clamp(r1) − sign · clamp(r2)‖ ≤ 1e-9` for the sign that makes their dot product non-negative, in 100% of pairs. The pairs are generated so that `d.z` changes sign between `r1` and `r2` in at least 10% of them.
- **Verification:** property
- **Class:** approximate (tolerance 1e-9)

```formal
statement := all(C, fk.ball_clamp_pair_case,
        holds(0.05 < swing_y(C) and swing_y(C) =< 1.5 and 0.05 < swing_z(C) and swing_z(C) =< 1.5
              and quat.length(quat.add(second(C), quat.neg(first(C)))) =< 1.0e-12
              and x(fk.swing_dir(first(C))) >= 0.1 and x(fk.swing_dir(second(C))) >= 0.1)
        => holds(( quat.dot(rotation(fk.clamp_ball(first(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))),
                            rotation(fk.clamp_ball(second(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C)))) >= 0.0
                   -> quat.length(quat.add(rotation(fk.clamp_ball(first(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))),
                                           quat.neg(rotation(fk.clamp_ball(second(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))))))
                   ;  quat.length(quat.add(rotation(fk.clamp_ball(first(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))),
                                           rotation(fk.clamp_ball(second(C), swing_y(C), swing_z(C), twist_min(C), twist_max(C))))) )
                 =< 1.0e-9)).
evidence := sampled(gen.BallClampPairCase(10), 100000).
```

## 4. Sockets and contact frames

The world frame of a socket is `W(bone) ∘ [socket.local.rotation, socket.local.translation]`, where
`socket.local` is in the bone-local frame (data-structures §6.1). A contact point's world position is
`p_world(bone) + q_world(bone) · offset` (data-structures §6.2). Neither frame has scale (REQ-RIG-005).

## 5. Evaluation order of constraints

Evaluating a skeleton with a pose is a pure function `evaluate(skeleton, pose) -> Evaluation`. Its
steps run in this fixed order.

| Step | Action | Output |
|---|---|---|
| E1 | Validate the input pose. Every bone id must be present in the skeleton, else `err:pose.bone_not_found`, checked over the bone entries in ascending `Id<Bone>` order. Every key of `Pose::ik` (a chain name) must be in `skeleton.ik_chains`, else `err:ik.chain_not_found` (`chain` = the first absent key in ascending `Id<IkChain>` order); the chain check runs after the bone check and reads no other field. Then every `r` must be finite and satisfy `| |r| − 1 | ≤ GEO_EPS_UNIT`; a value outside that band is `err:pose.invalid_value` (`field = "rotation"`). A ball-limited bone whose rotation has `d.x ≤ 0` is `err:pose.invalid_value` (`field = "rotation"`, `rule = "swing_beyond_90"`). Every value within the band is normalised by division by its norm. The lookups come first, so a pose with both an absent bone and a bad value is refused with `err:pose.bone_not_found`. | Validated pose |
| E2 | Forward kinematics of §2 with the validated local transforms. For every link of an **enabled** chain (ik.md §3) the translation of its entry is taken as zero before the transform is formed, so the link's translation has no effect on any world transform, on the solve, or on the output pose. | World transforms `W⁰` |
| E3 | Solve each **enabled** IK chain (`ik.md`) in ascending `RigName` order (byte order of the chain name). Each chain reads the world transforms current at its turn. Its solved rotations are blended with the input rotations by `weight` (ik.md §5) and written into the pose. After each chain, forward kinematics is recomputed for the whole skeleton. | Pose `P¹`, world `W¹` |
| E4 | Clamp every bone's rotation to its limit (§3) in export order, recomputing each bone's world transform from its parent's final transform as the pass goes. The limit of a bone is evaluated on `r = conj(R_rest(b)) ⊗ conj(q_world(parent)) ⊗ q_world(b)` with the final posed parent frame, roll included. `limited` is true when the clamp moves the computed rotation `r` to `r'` by more than `RIG_EPS_ANGLE`, that is when the rotation angle of `conj(r) ⊗ r'` (2 · atan2 of the norm of its vector part over the absolute value of its scalar part) exceeds `RIG_EPS_ANGLE`, and also when a ball clamp returns the identity fallback. A clamp that moves `r` by at most `RIG_EPS_ANGLE` is applied and not flagged. | Pose `P²`, world `W²` |
| E5 | Emit the evaluation. For each enabled chain, `error` and `reached` are computed from `W²` by the single definition of ik.md §4.7 (the tail of the end link against `T_eff`, and `reached = error ≤ tolerance`); no solver computes them. A joint is flagged when its `limited` flag of E4 is true. | `Evaluation` |

Limits are applied after IK, so a solved chain that violates a limit is clamped and its chain reports
"target not reached" when the clamp moved the end effector by more than its tolerance. Evaluation never
returns a pose that violates a limit (INV-RIG-002).

`solve_ik(skeleton, pose) -> Result<SolvedPose, RigError>` is the projection of `evaluate` onto its pose and its
IK reports: `SolvedPose { pose: P², ik: reports }`. It is the function that ANI calls as its IK post-process
(`_interfaces.md`, Provides).

No step reads a wall clock, a random source or a hash-ordered container. Iteration over bones is in
export order; iteration over chains is in ascending `RigName` order (`OrdMap` order of `Skeleton::ik_chains`).

```noema fk.evaluate
def fk.e1_rotation :: quat -> result(quat, err).
fk.e1_rotation(R) :=
    (   (\+ quat.finite(R)) -> Err(err:pose.invalid_value)
    ;   math.abs(quat.length(R) - 1) > geo.eps_unit -> Err(err:pose.invalid_value)
    ;   Ok(quat.normalize(R)) ).

def fk.e4_input :: quat -> quat -> quat -> quat.
fk.e4_input(RestRotation, ParentWorld, World) :=
    quat.mul(quat.mul(quat.conj(RestRotation), quat.conj(ParentWorld)), World).

def fk.moved_angle :: quat -> f64.
fk.moved_angle(Quat(X, Y, Z, W)) := 2 * math.atan2(vec3.length(Vec3(X, Y, Z)), math.abs(W)).

def fk.e4_limited :: quat -> quat -> bool -> bool.
fk.e4_limited(R, R2, Fallback) :=
    (   Fallback -> true
    ;   fk.moved_angle(quat.mul(quat.conj(R), R2)) > rig.eps_angle ).
```

The block restates the finite-and-band check of E1 (the band is `| |r| − 1 | ≤ GEO_EPS_UNIT`, so a value outside it is refused, and a value inside it is divided by its norm), the rotation that E4 hands to the clamp, `r = conj(R_rest(b)) ⊗ conj(q_world(parent)) ⊗ q_world(b)`, and the flag of E4: `limited` is true when the ball clamp took its identity fallback, and otherwise when the rotation angle of `conj(r) ⊗ r'`, which is `2 · atan2(‖vector part‖, |scalar part|)`, exceeds `RIG_EPS_ANGLE`. The order of the checks of E1 over bone entries, chain keys and the ball swing is the one of the table row and is not restated.

### REQ-RIG-011 — Constraints are evaluated in the fixed order E1 to E5

- **Statement:** `evaluate` performs steps E1 to E5 in the order of §5 and nowhere else. Its result is a pure function of the skeleton and the pose.
- **Priority:** must

#### AC-RIG-011.1 — Order is observable and fixed

- **Criterion:** For 10,000 random skeletons with two or more IK chains that share a bone, the `Evaluation` is identical (bit-identical) for every insertion order of the chains into the `OrdMap`, because E3 orders chains by `RigName`; zero differences in 100% of cases. A second check: for 1,000 such skeletons, renaming two chains that share a bone so that their order swaps changes the result in at least 1 case of every 100, showing that the name order is observable and therefore specified.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.shared_chain_order_case,
        holds(evaluation.bits(fk.evaluate(rig.with_chain_insertion_order(skeleton(C), insertion_order(C)), pose(C)))
              == evaluation.bits(fk.evaluate(skeleton(C), pose(C)))))
    & all(Cs, array(rig.chain_rename_case),
        holds(100 * array.len(array.filter(rig.rename_changes_evaluation, Cs)) >= array.len(Cs))).
evidence := [sampled(gen.SharedChainOrderCase, 10000), sampled(gen.ChainRenameCaseBatch(1000), 1)].
```

#### AC-RIG-011.2 — Bit-identical repetition

- **Criterion:** Evaluating the same skeleton and pose 100 times on each of native x86-64, native aarch64 and wasm32 gives identical `Evaluation` values (bit-identical `f64` fields), zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [skeleton_pose_fixture("rig.fixed_skeleton_and_pose"), platform("native_x86_64"), platform("native_aarch64"), platform("wasm32"), runs_per_platform(100)].
do := [evaluate(skeleton, pose, platform)].
expect := [evaluation_bits_all_runs_all_platforms_equal == true, differing_bit_fields == 0].
```

#### AC-RIG-011.3 — Translation of chain links is ignored

- **Criterion:** For 10,000 random skeletons with an enabled chain and random pose entries, an `Evaluation` computed with a non-zero translation on a link of that chain is bit-identical to the `Evaluation` computed with that translation set to zero, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.chain_translation_case,
        holds(evaluation.bits(fk.evaluate(skeleton(C), pose_with_link_translation(C)))
              == evaluation.bits(fk.evaluate(skeleton(C), pose_with_link_translation_zero(C))))).
evidence := sampled(gen.ChainTranslationCase, 10000).
```

#### AC-RIG-011.4 — Unknown chain key in a pose

- **Criterion:** For 10,000 random skeletons and poses whose bone entries are all valid and whose `Pose::ik` contains one or more keys that are not in `skeleton.ik_chains`, `evaluate` returns `err:ik.chain_not_found` with `details.chain` equal to the smallest absent key in ascending `RigName` order, and returns no `Evaluation`, in 100% of cases. For 10,000 poses that contain both an absent bone id and an absent chain key, `evaluate` returns `err:pose.bone_not_found`, because the bone check runs first (E1 of §5), in 100% of cases. The same results hold for `qry:rig.evaluate`, `qry:pose.limit_status`, and for `qry:skin.deform` on a node with a `Skin` whose vertex count matches (its earlier checks pass; commands.md §5).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, rig.absent_chain_case,
        holds(fk.evaluate(skeleton(C), pose(C)) == Err("ik.chain_not_found")
              and err.detail(fk.evaluate(skeleton(C), pose(C)), "chain") == fk.smallest_absent_chain(skeleton(C), pose(C))))
    & all(C, rig.absent_bone_and_chain_case,
        holds(fk.evaluate(skeleton(C), pose(C)) == Err("pose.bone_not_found")))
    & all(C, rig.absent_chain_case,
        holds(qry:rig.evaluate(asset(C), node(C), pose(C), state(C)) == Err("ik.chain_not_found")
              and qry:pose.limit_status(asset(C), node(C), pose(C), state(C)) == Err("ik.chain_not_found")))
    & all(C, rig.absent_bone_and_chain_case,
        holds(qry:rig.evaluate(asset(C), node(C), pose(C), state(C)) == Err("pose.bone_not_found")
              and qry:pose.limit_status(asset(C), node(C), pose(C), state(C)) == Err("pose.bone_not_found")))
    & all(C, rig.absent_chain_skin_case,
        holds(qry:skin.deform(asset(C), node(C), pose(C), state(C)) == Err("ik.chain_not_found"))).
evidence := [sampled(gen.AbsentChainCase, 10000), sampled(gen.AbsentBoneAndChainCase, 10000), sampled(gen.AbsentChainCase, 10000), sampled(gen.AbsentBoneAndChainCase, 10000), sampled(gen.AbsentChainSkinCase, 10000)].
```

## 6. Rest-geometry change with a bound skin

Changing the rest geometry of a bone changes its bind world transform unless the bind pose is changed
with it. A skin is authored against the bind world transforms. RIG therefore keeps the bind world
transforms fixed when rest geometry changes on a skinned skeleton. This is the rule behind
`bone.update` with `keep_skin_fixed = true` (commands.md, `cmd:bone.update`).

Let the old bind world transforms be `B_old(b)` for every bone and let the new rest transforms be
`L'_rest(b)`. The new bind pose is computed in export order:

```text
W'_bind(parent) = identity for the root, else the already computed new bind world of the parent
N(b)   = inverse(W'_bind(parent(b))) ∘ B_old(b)          // rigid, computed from the rotation and translation
r(b)   = conj(R'_rest(b)) ⊗ N(b).rotation
t(b)   = conj(R'_rest(b)) · (N(b).translation − b'.head)
bind'(b) = BonePose(r(b), t(b))
W'_bind(b) = W'_bind(parent(b)) ∘ [R'_rest(b) ⊗ r(b), b'.head + R'_rest(b)·t(b)]
```

By construction `W'_bind(b) = B_old(b)` for every bone, because `N(b)` is exactly the local transform
that places bone `b` at its old world transform given the new parent. The rule is exact because every
transform involved is rigid. The bind pose is not required to satisfy joint limits, but a validation
warning (pixels-validation.md §4) reports a bind pose outside a bone's limit.

```noema fk.rest_edit
def fk.inverse :: rigid -> rigid.
fk.inverse(Rigid(Q, P)) := Rigid(quat.conj(Q), vec3.neg(quat.rotate(quat.conj(Q), P))).

def fk.rebind_local :: rigid -> rigid -> bone -> bone_pose.
fk.rebind_local(NewParentBind, OldBind, NewBone) :=
    Rigid(Qn, Pn) is fk.compose(fk.inverse(NewParentBind), OldBind),
    R is quat.mul(quat.conj(fk.rest_rotation(NewBone)), Qn),
    T is quat.rotate(quat.conj(fk.rest_rotation(NewBone)), vec3.sub(Pn, head(NewBone))),
    BonePose(R, T).

def fk.rebind_world :: rigid -> bone -> bone_pose -> rigid.
fk.rebind_world(NewParentBind, NewBone, BonePose(R, T)) :=
    fk.compose(NewParentBind, fk.local(NewBone, BonePose(R, T))).
```

The block restates the recurrence of this section for one bone, in export order, with the already computed new bind world of the parent (`fk.identity()` for the root): `N(b) = inverse(W'_bind(parent)) ∘ B_old(b)`, `r(b) = conj(R'_rest(b)) ⊗ N(b).rotation`, `t(b) = conj(R'_rest(b)) · (N(b).translation − b'.head)` and `W'_bind(b) = W'_bind(parent) ∘ [R'_rest ⊗ r, head + R'_rest · t]`. The inverse of a rigid transform `(R, t)` is `(Rᵀ, −Rᵀ·t)` (skinning.md §2), written with `conj` for `Rᵀ` of a unit quaternion. The exact identity `W'_bind(b) = B_old(b)` of the text holds in exact arithmetic; in `f64` it holds within the tolerance of AC-RIG-013.1, not bit for bit.

### REQ-RIG-013 — Rest changes keep the bind world transforms of a skinned skeleton

- **Statement:** When `bone.update` changes the rest geometry of bones of a skeleton that carries a `Skin` and `keep_skin_fixed = true`, every bone's bind world transform after the change equals its bind world transform before the change, and the skin vertices are unchanged. Without `keep_skin_fixed`, the command is refused.
- **Priority:** must

#### AC-RIG-013.1 — Bind world preserved

- **Criterion:** For 10,000 random skeletons with skins and random rest edits of one bone (head, direction, roll, length), the bind world transform of every bone after the edit equals the one before it, within 1e-12 on every matrix entry, in 100% of cases.
- **Verification:** property
- **Class:** approximate (tolerance 1e-12)

```formal
statement := all(C, rig.rest_edit_case, all(B, bone,
        holds(array.any(export_order(skeleton(C)), Same(B)))
        => holds(rigid.matrix_max_abs_diff(
                     map.get(fk.world(rig.skeleton_after_edit(C), bind_pose(rig.skeleton_after_edit(C))), id(B)),
                     map.get(fk.world(skeleton(C), bind_pose(skeleton(C))), id(B))) =< 1.0e-12))).
evidence := sampled(gen.RestEditCase, 10000).
```

#### AC-RIG-013.2 — Refusal without the flag

- **Criterion:** A rest edit on a skeleton with a `Skin` component and without `keep_skin_fixed` returns `err:bone.skin_rebind_required` in 100% of 1,000 generated cases; the same edit on a skeleton without a skin is applied.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, rig.rest_edit_case,
        holds(has_skin(C))
        => holds(cmd:bone.update(state(C), document(C), asset(C), node(C), bone(C), patch(C), false) == Err("bone.skin_rebind_required")))
    & all(C, rig.rest_edit_case,
        holds(\+ has_skin(C))
        => holds(cmd:bone.update(state(C), document(C), asset(C), node(C), bone(C), patch(C), false) \== Err("bone.skin_rebind_required"))).
evidence := [sampled(gen.RestEditCaseWithSkin, 1000), sampled(gen.RestEditCaseWithoutSkin, 1000)].
```

## 7. Invariants

### INV-RIG-001 — Evaluated world transforms are rigid

- **Statement:** Every world transform in an `Evaluation` has a unit rotation and no scale, and the world transform of every bone equals the composition of its parent's world transform with its posed local transform.
- **Verification:** property

```formal
statement := all(C, rig.skeleton_pose_case, all(I, u64,
        holds(I < array.len(world(result.ok(fk.evaluate(skeleton(C), pose(C))))))
        => holds(f64.abs(quat.length(rotation(array.at(world(result.ok(fk.evaluate(skeleton(C), pose(C)))), I))) - 1.0) =< limit.geo_eps_unit
                 and array.at(world(result.ok(fk.evaluate(skeleton(C), pose(C)))), I)
                     == map.get(fk.world(skeleton(C), pose(result.ok(fk.evaluate(skeleton(C), pose(C))))),
                                id(array.at(bones(result.ok(fk.evaluate(skeleton(C), pose(C)))), I)))))).
evidence := universal.
```

### INV-RIG-002 — Evaluated poses satisfy every joint limit

- **Statement:** The pose in an `Evaluation` satisfies every bone's `JointLimit` within `RIG_EPS_ANGLE` (1e-12) radians, regardless of the input pose and of the IK targets.
- **Verification:** property

```formal
statement := all(C, rig.skeleton_pose_case, all(I, u64,
        holds(I < array.len(bones(result.ok(fk.evaluate(skeleton(C), pose(C))))))
        => holds(fk.moved_angle(quat.mul(
                     quat.conj(rotation(pose.entry(pose(result.ok(fk.evaluate(skeleton(C), pose(C)))), id(array.at(bones(result.ok(fk.evaluate(skeleton(C), pose(C)))), I))))),
                     rotation(fk.clamp_joint(rotation(pose.entry(pose(result.ok(fk.evaluate(skeleton(C), pose(C)))), id(array.at(bones(result.ok(fk.evaluate(skeleton(C), pose(C)))), I)))),
                                             joint_limit(array.at(bones(result.ok(fk.evaluate(skeleton(C), pose(C)))), I)))))) =< rig.eps_angle))).
evidence := universal.
```

## 8. Complexity and failure

- Forward kinematics is `O(B)` for `B` bones. Each IK chain adds one forward pass per chain (E3), so
  evaluation is `O(B · (1 + C))` for `C` enabled chains, with `C ≤ RIG_MAX_IK_CHAINS`.
- Failures are values. E1 returns `err:pose.invalid_value`, `err:pose.bone_not_found` or `err:ik.chain_not_found`. No step
  panics on input.
- Inputs that produce a non-finite intermediate (a zero-length direction cannot occur, because
  `direction` is unit and `length` is positive) are rejected at E1 by the validated skeleton; a
  non-finite intermediate after E2 is a defect and returns `err:pose.invalid_value`.

## Testing requirements

TEST-RIG-004 to TEST-RIG-007 in [tests.md](tests.md).
