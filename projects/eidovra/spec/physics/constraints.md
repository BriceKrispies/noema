# Constraints and the XPBD projection

Owner: PHY. Decisions: ADR-0601 (XPBD), ADR-0620 (joint limits follow RIG). Requirements: REQ-PHY-012 to REQ-PHY-014, REQ-PHY-016,
REQ-PHY-054. Storage: `Component::Constraints` (DATA, `OrdMap<Id<Constraint>, Constraint>`, rule R11: each constraint names up to two
nodes of the same asset), prefix `cns`.

## 1. Types

### type:Constraint — One authored constraint between nodes

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Constraint {
    pub id: Id<Constraint>,            // prefix `cns`; authored id
    pub kind: ConstraintKind,
    pub break_force: Option<f64>,      // N, in (0, MAX_BREAK_FORCE]; None: unbreakable (`models.md` §9 for use)
}
```

### type:ConstraintKind — The constraint kinds

- **Owner:** PHY

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum ConstraintKind {
    /// Keeps `|x_a − x_b|` at `rest` with compliance `alpha` (stretch). `damping` (1/s, in [0, 100]) is the relative-velocity decay rate of §5
    /// (0: none). Distance and Spring are the only kinds that damp (ADR-1167 decision 7); a Spring damps by `damping_force`.
    Distance { a: Endpoint, b: Endpoint, rest: f64, alpha: f64, damping: f64 },
    /// Spring with explicit stiffness and viscous damping (§3.2). Its compliance is `1 / stiffness`.
    Spring { a: Endpoint, b: Endpoint, rest: f64, stiffness: f64, damping_force: f64 },
    /// Ball joint: anchors coincide (§3.9). Both endpoints are rigid bodies.
    Ball { a: Endpoint, b: Endpoint },
    /// Hinge: anchors coincide, axes stay aligned, and the twist about `axis_a` is limited (§3.3). Both endpoints are rigid bodies
    /// (`EndpointTarget::Rigid`); a particle endpoint is `err:physics.invalid_parameter`. `limit` is an offset from the build
    /// pose about `axis_a` (§3.3).
    Hinge { a: Endpoint, b: Endpoint, axis_a: Vec3, axis_b: Vec3, limit: Option<(f64, f64)>, alpha: f64, rest: Quat },
    /// Cone-twist limit of a swing-twist joint (§3.8). Used with `Ball` for RIG `Ball` joints (`bodies.md` §5).
    ConeTwist { a: Endpoint, b: Endpoint, axis: Vec3, y_axis: Vec3, z_axis: Vec3, swing_y: f64, swing_z: f64,
                twist_min: f64, twist_max: f64, alpha: f64, rest: Quat },
    /// Pins a point of a body to a world target: `x_body + R · local = target` with compliance `alpha` (§3.4).
    /// The target is state (`SimState::anchor_targets`), moved by `sim.drag_attachment`; `target_index` indexes that list (`sim-state.md` §4.2 step 7).
    Anchor { body: Endpoint, target_index: u32, alpha: f64 },
    /// Keeps the rotation of `body` about `axis` (world, relative to `reference` if given) within `[min, max]` radians (§3.5).
    AngularLimit { body: Endpoint, reference: Option<Endpoint>, axis: Vec3, min: f64, max: f64, alpha: f64 },
    /// Three-particle curvature: the second difference `p0 − 2 p1 + p2` keeps its rest value `d0` (§3.6). `alpha` is in m/N (`bodies.md` §6.1).
    Bending { p0: u32, p1: u32, p2: u32, alpha: f64 },
    /// Four-particle dihedral (isometric bending of a triangle pair, §3.7) with signed rest angle `rest_angle` in radians.
    /// `alpha` is in rad/(N·m); this is the only constraint kind with an angular compliance.
    Dihedral { p: [u32; 4], rest_angle: f64, alpha: f64 },
}

/// One end of a constraint: a particle or a rigid body, plus the local point it is attached at.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Endpoint {
    pub target: EndpointTarget,
    pub local: Vec3,                   // attachment point in the target's frame (particle: ignored and must be zero)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EndpointTarget {
    Particle(u32),   // index into `SimState::particles`
    Rigid(u32),      // index into `SimState::rigids`
}
```

- `Vec3` is a GEO type. Endpoint targets are indices into the built simulation (`sim-state.md` §4). The authored
  `Constraint` refers to nodes and bones; the build step (`sim-state.md` §4) resolves them to these indices. The
  authored form that names nodes is `ConstraintRef` below.
- **`rest` (ADR-1167, follow-up of 2026-12-12, question Q12, owner-approved)** is the relative rotation `Q0 = conj(R_a) ⊗ R_b` of the two bodies at build (section 3.3, "Frames"), taken from the build orientations of the two rigid bodies once, when the build resolves the constraint (`sim-state.md` section 4.2 step 6), and normalised with the scalar part non-negative. It is a field of the resolved `Hinge` and `ConeTwist`, not of the authored form (`ConstraintAuthored` has no `rest`), it never changes after the build, and it is encoded and hashed with the kind (`encoding.md`, row `ConstraintKind`). `constraint.rest_rotation` reads it; every other kind has the identity. For two bodies built with the same orientation `Q0` is the identity, `D` of section 3.3 is the identity at the build state and the rotational constraint value is `0` there (REQ-PHY-083).
- Every `Vec3` axis in `Hinge`, `ConeTwist` and `AngularLimit` is a unit vector; `ConeTwist` also requires `axis`, `y_axis` and `z_axis`
  to be mutually orthogonal to `1e-9`. A violation is `err:physics.invalid_parameter` with `path` naming the field.

### type:ConstraintRef — Authored form of an endpoint

- **Owner:** PHY

```rust
/// What an authored constraint names. Resolved to `Endpoint` at build time. Rule R11: every node names the same asset.
#[derive(Clone, Debug, PartialEq)]
pub enum ConstraintRef {
    /// `particle: None` names the node's rigid body (Rigid, Anchored bodies). `particle: Some(i)` names particle `i` of the
    /// node's chain or deformable mesh, in chain order or vertex order. Other combinations are `err:physics.constraint_endpoint_not_found`.
    Node { node: Id<Node>, particle: Option<u32>, local: Vec3 },
    /// The rigid body of the bone (Articulated bodies) or the chain particle whose head is the bone (ChainSource::Bones).
    Bone { bone: Id<Bone>, local: Vec3 },
    /// A PinSpec of an Anchored or DeformableMesh body of the same asset (`bodies.md` §2). Used as the target of an `Anchor`
    /// constraint; the built `target_index` of that constraint is its position in the authored order of `Anchor` constraints.
    Anchor { pin_index: u32 },
}
```

- `Node` (DATA), `Bone` (RIG) and `Id` are owned elsewhere. The `ConstraintKind` of §1 is the **resolved** form; the
  authored form stores `ConstraintRef` in place of `Endpoint` and `u32` indices. Resolution errors are listed in
  `errors.md` (`err:physics.constraint_endpoint_not_found`, `err:physics.constraint_same_endpoint`).

### type:ConstraintAuthored — The kind of an authored constraint

- **Owner:** PHY

The authored form of `ConstraintKind` (`commands.md` §1.4): the same variants and parameters, with `ConstraintRef` in place of `Endpoint`
and of the `u32` indices (the paragraph above). The authored `Anchor` names its body by `ConstraintRef::Node` or `ConstraintRef::Bone`
and its target by `ConstraintRef::Anchor { pin_index }` (`ConstraintRef` above). `break_force` is a field of `ConstraintAddArgs`
and of `ConstraintAuthoredValue`; `damping` is a field of `Distance` only.

```rust
pub enum ConstraintAuthored {
    Distance    { a: ConstraintRef, b: ConstraintRef, rest: f64, alpha: f64, damping: f64 },
    Spring      { a: ConstraintRef, b: ConstraintRef, rest: f64, stiffness: f64, damping_force: f64 },
    Ball        { a: ConstraintRef, b: ConstraintRef },
    Hinge       { a: ConstraintRef, b: ConstraintRef, axis_a: Vec3, axis_b: Vec3, limit: Option<(f64, f64)>, alpha: f64 },
    ConeTwist   { a: ConstraintRef, b: ConstraintRef, axis: Vec3, y_axis: Vec3, z_axis: Vec3, swing_y: f64, swing_z: f64,
                  twist_min: f64, twist_max: f64, alpha: f64 },
    Anchor      { body: ConstraintRef, target: ConstraintRef, alpha: f64 },
    AngularLimit{ body: ConstraintRef, reference: Option<ConstraintRef>, axis: Vec3, min: f64, max: f64, alpha: f64 },
    Bending     { p0: ConstraintRef, p1: ConstraintRef, p2: ConstraintRef, alpha: f64 },
    Dihedral    { p: [ConstraintRef; 4], rest_angle: f64, alpha: f64 },
}
```

### type:ConstraintAuthoredValue — An authored constraint without its id

- **Owner:** PHY

`ConstraintAuthoredValue` is `Constraint` without `id` over `ConstraintAuthored` (`ConstraintSetArgs::value`).

```rust
pub struct ConstraintAuthoredValue {
    pub kind: ConstraintAuthored,
    pub break_force: Option<f64>,   // as in `Constraint`
}
```

## 2. The XPBD projection

For a constraint with scalar value `C(x)` (equality) and gradients `∇_i C` with respect to the **generalised
coordinates** of each involved entity:

```
alpha_tilde = alpha / h²
w_i         = inv_mass_i                                 (particle)
            = inv_mass + (r × n)ᵀ · inv_inertia_world · (r × n)   (rigid, with r the arm and n the gradient direction)
Δλ          = ( −C − alpha_tilde · λ ) / ( Σ_i w_i · |∇_i C|² + alpha_tilde )
Δx_i        = w_i · ∇_i C · Δλ          (particles and the linear part of rigid bodies)
Δθ_i        = inv_inertia_world_i · (r_i × ∇_i C) · Δλ        (rotational part of rigid bodies)
λ          ← λ + Δλ
```

- `h` is the substep length (`dimensionality-units.md` §3.1). `λ` is the accumulated multiplier of this constraint in
  this substep; it starts at 0 at the start of each substep (`solver.md` §2 step 5) and is stored per constraint in
  `SimState::constraints[k].lambda`.
- Rigid orientations are renormalised after each full solver iteration (`solver.md` §2 step 6).
- Inequality constraints (`AngularLimit`, `ConeTwist`, contacts) use the same formula with `C` clamped: when the inequality is
  satisfied, `Δλ = 0` and `λ` is reset to 0 for that substep.
- A zero denominator (all `w_i = 0` and `alpha_tilde = 0`) yields `Δλ = 0`, never NaN. The check is exact:
  `denominator == 0.0`.

Notation of the blocks of this file: `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2; `v3.*` and `quat.*` are the componentwise or Hamilton operations of GEO, evaluated in the component order x, y, z (w last for a quaternion).

```noema constraint.xpbd
def xpbd.alpha_tilde :: f64 -> f64 -> f64.
xpbd.alpha_tilde(Alpha, H) := Alpha / (H * H).

def xpbd.delta_lambda :: f64 -> f64 -> f64 -> f64 -> f64.
xpbd.delta_lambda(C, AlphaTilde, Lambda, WeightedGrad) :=
    Den is WeightedGrad + AlphaTilde,
    ( Den == 0.0 -> 0.0 ; ((0.0 - C) - (AlphaTilde * Lambda)) / Den ).

def xpbd.linear_delta :: v3 -> f64 -> f64 -> v3.
xpbd.linear_delta(Grad, W, DeltaLambda) := v3.scale(v3.scale(Grad, W), DeltaLambda).

def xpbd.lambda_next :: f64 -> f64 -> f64.
xpbd.lambda_next(Lambda, DeltaLambda) := Lambda + DeltaLambda.
```

`WeightedGrad` is `Σ_i w_i · |∇_i C|²` over the involved entities in endpoint order (`a` then `b`), summed by the core's `fixed_tree_reduce` (`determinism.md` §3 rule 2). `|∇_i C|²` is the dot product of the gradient with itself, `(x·x + y·y) + z·z` in the order x, y, z, and never the constant 1. The test `Den == 0.0` is the exact check the text requires. The rotational parts `Δθ_i` of §2 are applied to the orientation of a rigid body as `q ← normalize(q + 0.5 · (Δθ_i ⊗ q))`, with `Δθ_i` as the pure quaternion `(Δθ_i, 0)`: the form of the prediction of `solver.md` section 2 step 4.

## 3. The kinds: C, gradients and parameters

### 3.1 Distance (stretch)

- `C = |x_a − x_b| − rest`. Let `n = (x_a − x_b) / |x_a − x_b|`. If `d · d < 0.000000000000000000000001` with `d = x_a − x_b` (that is `|d| < 1e-12`, tested without a square root), the constraint is skipped for
  that substep (the direction is undefined; the particles separate by the other constraints) and `degenerate_projections` increases.
- `∇_a C = n` and `∇_b C = −n`; for rigid endpoints the rotational gradient is `r_a × n` with `r_a` the endpoint's
  arm from the centre of mass (world).
- `alpha` from `bodies.md` §6.1 unless given.
- **Rest zero (ADR-0289).** `rest = 0` is valid (finite and `>= 0` are the only conditions on `rest`): `C = |x_a − x_b|`, so the constraint pulls two
  endpoints together, as a junction that joins a branch to its parent does. When the endpoints coincide (`d · d < 0.000000000000000000000001`), `C = 0` and the skip rule above
  applies, counted in `degenerate_projections` only when `rest > 0`; a coincident pair at `rest = 0` is satisfied and counts nothing. `alpha = 0` makes the junction hard.

```noema constraint.distance
def constraint.distance :: v3 -> v3 -> f64 -> option(pair(f64, v3)).
constraint.distance(Xa, Xb, Rest) :=
    D is v3.sub(Xa, Xb),
    DD is v3.dot(D, D),
    ( DD < 0.000000000000000000000001 -> None()
    ; L is f64.sqrt(DD),
      Some(( L - Rest, v3.div(D, L) )) ).

def constraint.distance_skip_counted :: f64 -> bool.
constraint.distance_skip_counted(Rest) := Rest > 0.0.
```

`Some((C, GradA))` carries `C` and `∇_a C = n`, and `∇_b C = −n` is the negation of the second member. `None()` skips the projection for the substep; the skip is counted in `Diagnostics::degenerate_projections` exactly when `constraint.distance_skip_counted(Rest)` holds (always, except for the coincident pair of `rest = 0`, as the rest-zero rule states). The skip test is `d · d < 0.000000000000000000000001` (§3.1), the same test as `determinism.md` §2 rule 8 for `normalize`. The block carries the two outcomes as an `option` because the block language has no sum type without a Rust declaration (ledger WG-6755, row C1).

### 3.2 Spring

- Same `C` as `Distance` with `alpha = 1 / stiffness` (units m/N). `stiffness` in `(0, MAX_STIFFNESS]` N/m.
- **Damping of a Spring is `damping_force` only.** A `Spring` has no `damping` field (§5, ADR-1167 decision 7), so no second damping
  applies. The spring force `damping_force · v_rel_n` acts as the velocity damping of §5 with the rate
  `ζ = damping_force / m_eff`, where `m_eff = 1 / (w_a + w_b)` (kg), that is `ζ = damping_force · (w_a + w_b)` (1/s). The rate used
  in §5 step 1 for a Spring is this `ζ`.

```noema constraint.spring
def constraint.spring_alpha :: f64 -> f64.
constraint.spring_alpha(Stiffness) := 1.0 / Stiffness.

def constraint.spring_rate :: f64 -> f64 -> f64 -> f64.
constraint.spring_rate(DampingForce, Wa, Wb) := DampingForce * (Wa + Wb).
```

`constraint.spring_rate` is the `ζ` of this section, used as the rate `r` of §5.

### 3.3 Hinge

Components of a hinge, solved in this order in one substep:

1. **Anchor coincidence:** `C_k = (x_a + R_a·anchor_a − x_b − R_b·anchor_b)_k` for `k = x, y, z`, `alpha = 0`, each a
   separate one-dimensional projection with its own gradient (linear part `±e_k`, rotational parts from the arms).
2. **Axis alignment:** let `u_a = R_a · axis_a` and `u_b = R_b · axis_b` (both unit). Let `(p1, p2)` be the orthonormal
   basis perpendicular to `u_a` built by the rule of `colliders.md` §5.1 (smallest-component axis). Two constraints
   `C_j = (u_a × u_b) · p_j` for `j = 1, 2`, with `alpha = 0` and rotational gradients only.
3. **Limit:** when `limit = Some((lo, hi))`, the hinge angle is measured from the build pose by a swing-twist decomposition
   about `axis_a`, in the frame of `a`.
   - Frames: `Q = conj(R_a) ⊗ R_b` is the orientation of `b` relative to `a`, expressed in the frame of `a` (`⊗` is the quaternion
     product; `R_a`, `R_b` are the world-from-body orientations of the two bodies). `Q0` is `Q` at build. The relative rotation
     since build is `D = Q ⊗ conj(Q0)`, with `D` normalised and negated when its scalar part is negative, so `D.w ≥ 0`. `D` is the
     identity at build, whatever the build pose is. Where `b` turns by `θ` about its own joint axis, `D` is a rotation by `θ` about
     `Q0 · axis_b`, which equals `axis_a` once the alignment of step 2 holds at build; so `θ` and the angle of `D` agree in sign.
   - Swing-twist: with `(w, v)` the scalar and vector parts of `D`, `τ_raw = (w, (v · axis_a) · axis_a)`. The twist is
     `τ = identity` when `|τ_raw| < 1e-12`, otherwise `τ = τ_raw / |τ_raw|`. The swing is `s = D ⊗ conj(τ)`, so `D = s ⊗ τ`;
     the swing is not limited by this rule, because the coincidence and alignment constraints of steps 1 and 2 remove it.
   - Angle: `τ.w ≥ 0` holds because `D.w ≥ 0` and `τ` is a normalised `τ_raw` with a non-negative first component, so
     `φ = 2 · atan2(τ.v · axis_a, τ.w)` lies in `[−π, π]`, and `φ = 0` at build.
   - Sign and zero: `φ` is positive for a turn of `b` about `axis_a` by the right-hand rule. For an `Articulated` joint the zero is
     the RIG rest pose and `limit` is the RIG `JointLimit` of the bone (`rigging/data-structures.md` §3.2) with the same sign
     (bodies.md §5). The build pose is the zero whether or not the axes coincide at build.
   - The `AngularLimit`-form inequality of §3.5 applies to `φ` with `lo`, `hi` and the `alpha` of the hinge.

```noema constraint.hinge_angle
def constraint.hinge_angle :: quat -> quat -> v3 -> f64.
constraint.hinge_angle(Q, Q0, Axis) :=
    D0 is quat.normalize(quat.mul(Q, quat.conj(Q0))),
    D is ( quat.w(D0) < 0.0 -> quat.neg(D0) ; D0 ),
    TauRaw is quat.make(quat.w(D), v3.scale(Axis, v3.dot(quat.vec(D), Axis))),
    Len is f64.sqrt(quat.dot(TauRaw, TauRaw)),
    Tau is ( Len < 1e-12 -> quat.identity() ; quat.div(TauRaw, Len) ),
    2.0 * math.atan2(v3.dot(quat.vec(Tau), Axis), quat.w(Tau)).
```

`Q` is `conj(R_a) ⊗ R_b` and `Q0` its build value, as the text defines them; `quat.make(W, V)` is the quaternion with scalar part `W` and vector part `V`. `math.atan2` is the function of the elementary library of Noema (`determinism.md` §2 rule 3).

### 3.4 Anchor

- Target world point `T = SimState::anchor_targets[target_index]` (`sim-state.md` §2).
- `C_k = (x_body + R·local − T)_k` for `k = x, y, z`, `alpha` as given; `alpha = 0` is a hard pin.
- `Anchor` on a `Driven` root (`bodies.md` §3.4) is always `alpha = 0`.
- Authored form: an authored `Anchor` names its body by `ConstraintRef::Node` or `ConstraintRef::Bone`, and its target by
  `ConstraintRef::Anchor { pin_index }`. Its `target_index` is the position of its target in `SimState::anchor_targets`
  (`sim-state.md` §4.2 step 7); the target starts at the pin's world position. Its `break_force` applies by §4. A breakable
  vine attachment is built this way (`models.md` §9.1).

### 3.5 AngularLimit

- Signed angle `φ` of the body's rotation (relative to `reference`, if given) about the unit `axis`. Let
  `q_rel = conj(q_ref) · q_body`, normalised. If its scalar part `w` is negative, negate `q_rel`, so `w ≥ 0`. Then
  `φ = 2 · atan2(v · axis, w)` with `(w, v)` the scalar and vector parts of `q_rel`. After the sign normalisation the half angle
  lies in `[−π/2, π/2]`, so `φ ∈ [−π, π]` and no wrap is needed. The `atan2` is the one of §3.8 (`determinism.md` §2).
- Limits must satisfy `−π ≤ min ≤ max ≤ π`; otherwise the constraint is `err:physics.invalid_parameter` with `path` `min` or `max`.
  A joint whose relative rotation passes `±π` is measured on its principal angle, which is the stated limit of this model: an
  angle of `−3.2 rad` is the principal angle `+3.08 rad`, so a limit that is only reachable on the other branch is not enforced there.
- Inequality: `C = φ − clamp(φ, min, max)`. When `C = 0`, no projection. Otherwise `∇ C` is the axis (rotational),
  `alpha` as given.

```noema constraint.angular_limit
def f64.clamp :: f64 -> f64 -> f64 -> f64.
f64.clamp(X, Lo, Hi) := solver.fmin(solver.fmax(X, Lo), Hi).

def constraint.angular_phi :: quat -> quat -> v3 -> f64.
constraint.angular_phi(QRef, QBody, Axis) :=
    Q0 is quat.normalize(quat.mul(quat.conj(QRef), QBody)),
    Q1 is ( quat.w(Q0) < 0.0 -> quat.neg(Q0) ; Q0 ),
    2.0 * math.atan2(v3.dot(quat.vec(Q1), Axis), quat.w(Q1)).

def constraint.angular_c :: f64 -> f64 -> f64 -> f64.
constraint.angular_c(Phi, Min, Max) := Phi - f64.clamp(Phi, Min, Max).
```

`f64.clamp` is stated for `Lo =< Hi`, which validation guarantees (`−π ≤ min ≤ max ≤ π`). When `constraint.angular_c` is `0.0` no projection is made.

### 3.6 Bending (three-particle curvature)

- `d = p0 − 2 p1 + p2` (vector). Rest value `d0` is computed at build time from the build pose, and stored in
  `SimState` as `bending_rest[k]`.
- Three one-dimensional projections, one per component `k`: `C_k = d_k − d0_k`, `alpha` as given; gradients `∇p0 = e_k`,
  `∇p1 = −2 e_k`, `∇p2 = e_k`.
- A straight rest chain has `d0 = 0`: the projection then pulls the chain toward straight. The rest value is the
  build pose, so a chain built bent keeps its shape at rest (elastic recovery, `models.md` §1).

```noema constraint.bending
def constraint.bending_d :: v3 -> v3 -> v3 -> v3.
constraint.bending_d(P0, P1, P2) := v3.add(v3.sub(P0, v3.scale(P1, 2.0)), P2).

def constraint.bending_c :: f64 -> f64 -> f64.
constraint.bending_c(Dk, D0k) := Dk - D0k.
```

`d = p0 − 2 p1 + p2` is evaluated as `(p0 − 2·p1) + p2`, the order of the text read left to right, and each component is taken in the order x, y, z. `bending_c` is applied to each component `k = x, y, z`.

### 3.7 Dihedral (isometric bending)

With `p0, p1, p2, p3`, where `p0, p1` are the shared edge and `p2, p3` the opposite vertices. Let `e = p1 − p0`,
`ê = e / |e|` (the constraint is skipped if `e · e < 0.000000000000000000000001`, that is `|e| < 1e-12`, tested without a square root), `e1 = p2 − p0` and `e2 = p3 − p0`.

- Unnormalised normals `n1 = e × e1` and `n2 = e × e2`. The constraint is skipped if `n1 · n1 < 0.000000000000000000000001` or `n2 · n2 < 0.000000000000000000000001`.
- Signed dihedral angle `φ = atan2((n1 × n2) · ê, n1 · n2)` (`atan2` of §3.8), with `φ ∈ [−π, π]`. The sign changes when the
  triangle pair folds through its mirror image, so an inverted pair is distinguishable from a rest pair.
- `C = wrap(φ − rest_angle)`, where `wrap` adds or subtracts `2π` once so that the result lies in `(−π, π]`. `rest_angle` is
  the signed build-pose `φ` when the authored value is absent (`sim-state.md` §4.2 step 6); otherwise it is authored in `(−π, π]`.
- Gradients, with `s2 = (e1 · e) / |e|²` and `s3 = (e2 · e) / |e|²`:
  - `∇_{p2} C = −|e| · n1 / |n1|²`
  - `∇_{p3} C = +|e| · n2 / |n2|²`
  - `∇_{p1} C = −s2 · ∇_{p2} C − s3 · ∇_{p3} C`
  - `∇_{p0} C = (s2 − 1) · ∇_{p2} C + (s3 − 1) · ∇_{p3} C`

  The four gradients sum to zero (translation invariance). The sign of `∇_{p2} C` follows from `φ`: moving `p2` along `+n1`
  tilts `n1` so that `φ` decreases.
- An inverted pair has `φ` of the opposite sign to its rest sign, so `C` is large and the projection restores the rest sign.
  The implementation must agree with central finite differences of `C` to a relative error of `1e-6` (TEST-PHY-027). The
  projection is then §2 with `alpha` as given (rad/(N·m)).

```noema constraint.dihedral
def constraint.wrap :: f64 -> f64.
constraint.wrap(X) :=
    ( X > math.pi -> X - (2.0 * math.pi)
    ; X =< (0.0 - math.pi) -> X + (2.0 * math.pi)
    ; X ).

def constraint.dihedral_phi :: v3 -> v3 -> v3 -> v3 -> option(f64).
constraint.dihedral_phi(P0, P1, P2, P3) :=
    E is v3.sub(P1, P0),
    E1 is v3.sub(P2, P0),
    E2 is v3.sub(P3, P0),
    EE is v3.dot(E, E),
    N1 is v3.cross(E, E1),
    N2 is v3.cross(E, E2),
    N1N1 is v3.dot(N1, N1),
    N2N2 is v3.dot(N2, N2),
    ( EE < 0.000000000000000000000001 or N1N1 < 0.000000000000000000000001 or N2N2 < 0.000000000000000000000001 -> None()
    ; LenE is f64.sqrt(EE),
      EHat is v3.div(E, LenE),
      Some(math.atan2(v3.dot(v3.cross(N1, N2), EHat), v3.dot(N1, N2))) ).

def constraint.dihedral_c :: f64 -> f64 -> f64.
constraint.dihedral_c(Phi, RestAngle) := constraint.wrap(Phi - RestAngle).

def constraint.dihedral_grad_p2 :: v3 -> v3 -> v3.
constraint.dihedral_grad_p2(E, N1) :=
    v3.div(v3.scale(N1, 0.0 - f64.sqrt(v3.dot(E, E))), v3.dot(N1, N1)).

def constraint.dihedral_grad_p3 :: v3 -> v3 -> v3.
constraint.dihedral_grad_p3(E, N2) :=
    v3.div(v3.scale(N2, f64.sqrt(v3.dot(E, E))), v3.dot(N2, N2)).

def constraint.dihedral_s :: v3 -> v3 -> f64.
constraint.dihedral_s(E1, E) := v3.dot(E1, E) / v3.dot(E, E).

def constraint.dihedral_grad_p1 :: f64 -> f64 -> v3 -> v3 -> v3.
constraint.dihedral_grad_p1(S2, S3, G2, G3) := v3.sub(v3.neg(v3.scale(G2, S2)), v3.scale(G3, S3)).

def constraint.dihedral_grad_p0 :: f64 -> f64 -> v3 -> v3 -> v3.
constraint.dihedral_grad_p0(S2, S3, G2, G3) :=
    v3.add(v3.scale(G2, S2 - 1.0), v3.scale(G3, S3 - 1.0)).
```

`math.pi` is the binary64 value nearest to π (`0x400921FB54442D18`). `constraint.dihedral_phi` skips, with one count of `degenerate_projections`, when `e · e`, `n1 · n1` or `n2 · n2` is below 0.000000000000000000000001 (that is, when `|e|`, `|n1|` or `|n2|` is below `1e-12`); the three squared norms are computed before the test, and the lengths only in the branch that is not skipped.

### 3.8 ConeTwist (cone-twist limit, RIG `Ball`)

Parameters: `a` (parent), `b` (child), unit `axis`, `y_axis`, `z_axis` (the bone-local X, Y, Z axes of §5 of `bodies.md`), `swing_y` and
`swing_z` in `(0, RIG_SWING_MAX]` (`rigging/data-structures.md` §3.2, `RIG_SWING_MAX <= 1.5`), `twist_min <= twist_max` in `[−π, π]`,
and `alpha` in rad/(N·m). The clamp is `rigging/transform-fk.md` §3.3, applied with the twist axis `axis` in place of X and the swing
axes `y_axis`, `z_axis` in place of Y and Z. It is adopted unchanged (ruling R6.8, ADR-0620).

1. **Relative rotation.** `Q = conj(q_a) · q_b` (the child's rotation relative to the parent), `Q0` its build value,
   `D = conj(Q0) · Q` normalised with `D.w ≥ 0`. At build `D` is the identity.
2. **Twist.** `τ_raw = (D.w, (D.v · axis) · axis)`; `τ = identity` when `|τ_raw| < 1e-12`, else `τ = normalize(τ_raw)` with `τ.w ≥ 0`.
   Swing `s = D · conj(τ)`.
3. **Swing direction.** `d = s · axis` (the axis rotated by `s`). Two cases:
   - `d · axis ≤ 0` (swing of 90 degrees or more): the target swing is `s' = identity`, and the swing is limited.
   - `d · axis > 0`: `θ_y = atan2(d · y_axis, d · axis)`, `θ_z = atan2(d · z_axis, d · axis)`,
     `E = (θ_y / swing_y)² + (θ_z / swing_z)²`. If `E ≤ 1` the swing is kept (`s' = s`). Otherwise `k = 1 / sqrt(E)`,
     `d' = normalize(axis + tan(k θ_y) · y_axis + tan(k θ_z) · z_axis)`, and `s'` is the shortest-arc rotation taking `axis` to `d'`:
     `s' = normalize(1 + axis · d', axis × d')` (scalar first), with `s' = (0, y_axis)` when `1 + axis · d' < 1e-12`.
   The `tan` and `atan2` are those of `determinism.md` §2.
4. **Twist limit.** `φ = 2 · atan2(τ.v · axis, τ.w)` (in `[−π, π]` since `τ.w ≥ 0`), `φ' = clamp(φ, twist_min, twist_max)`.
5. **Projection** (one substep, after the anchor coincidence of `Ball`, which is a separate constraint):
   - Swing, when `s' ≠ s`: `e = 2 · vec(s' · conj(s))`, sign-normalised so that its scalar part is non-negative. Three rotational
     projections `C_k = e_k` for `k = x, y, z`, each with its rotational gradient and `alpha`.
   - Twist, when `φ ≠ φ'`: one rotational projection `C = φ − φ'` with gradient `axis` and `alpha`.
   Swing projections come first, then the twist projection. The multiplier rule of §2 applies to each projection.

Validation (`err:physics.invalid_parameter`, `path` naming the field): axes not unit or not orthogonal, `swing_y` or `swing_z` outside
`(0, RIG_SWING_MAX]`, `twist_min > twist_max`, or a twist bound outside `[−π, π]`.

### 3.9 Ball (anchor coincidence)

- `C_k = (x_a + R_a · a.local − x_b − R_b · b.local)_k` for `k = x, y, z`, `alpha = 0`, each a separate one-dimensional projection, as in
  §3.3 step 1. A `Ball` removes three translational degrees of freedom between two rigid bodies and no rotational degree.
- Both endpoints are rigid bodies; a particle endpoint is `err:physics.invalid_parameter` with `path` naming the endpoint.

## 4. Breaking

- `break_force` (N) is compared, at the end of each step, with `F_max = max_j |λ_j| / h²` over the step's substeps
  `j`, where `λ_j` is the multiplier of the constraint in substep `j` (for inequality constraints, `λ_j` is the
  multiplier of the active projection).
- For constraints made of several scalar components (`Hinge` anchor coincidence and axis alignment, `Ball`, `ConeTwist`, `Anchor`,
  `Bending`), `|λ_j|` is the Euclidean norm of the component multipliers of substep `j`.
- If `F_max > break_force`, the constraint is removed from the live set (`alive = false` in `SimState`), and a
  `SimEvent::ConstraintBroken { constraint, step, force }` is emitted (`sim-state.md` §3). Removal happens at a step
  boundary only, so it is deterministic and recorded in replays.
- A broken constraint is never re-created by the solver, and no command re-creates it. It stays broken until
  `sim.reset` rebuilds the simulation from the authored data (`commands.md` §3).

```noema constraint.breaking
def constraint.max_of :: array(f64) -> f64.
constraint.max_of(A) := array.fold(solver.fmax, array.at(A, 0), A).

def constraint.f_max :: array(f64) -> f64 -> f64.
constraint.f_max(AbsLambdas, H) := constraint.max_of(AbsLambdas) / (H * H).

def constraint.breaks :: f64 -> f64 -> bool.
constraint.breaks(FMax, BreakForce) := FMax > BreakForce.

def constraint.square :: f64 -> f64.
constraint.square(X) := X * X.

def constraint.lambda_norm :: array(f64) -> f64.
constraint.lambda_norm(Components) := f64.sqrt(solver.sum_chain(array.map(constraint.square, Components))).
```

`AbsLambdas` holds `|λ_j|` for the substeps `j = 1 … substeps` of the step; the text writes `max_j |λ_j| / h²`, and dividing the maximum by the positive `h²` equals the maximum of the quotients because correctly rounded division is monotone. `lambda_norm` is the Euclidean norm of a constraint with several scalar components; the sum of squares is a fixed-tree reduction over the components in index order (`determinism.md` section 3 rule 2; `solver.sum_chain` of `solver.md` section 12.5). `constraint.max_of` is the maximum of an array, left to right.

## 5. Constraint damping

Only `Distance` and `Spring` damp (ADR-1167 decision 7): the other kinds (Anchor, Bending, Dihedral, Ball, Hinge, ConeTwist, AngularLimit) have no single constraint direction `n`, so they have no `damping` field. A `Distance` has the field `damping`, and a `Spring` damps by `damping_force` alone (§3.2), so it has no `damping` field. The rule below applies to a `Distance` with `damping > 0`, and to a
`Spring` with the rate `ζ` of §3.2 in step 1.

For a constraint with rate `r` (`r = damping` of a `Distance`, `r = ζ` for a `Spring`) and an endpoint pair with effective inverse
masses `w_a`, `w_b` along the constraint direction `n` (linear, from §3.1) with relative normal velocity `v_n = n · (v_a − v_b)`
(using each endpoint's velocity at the contact arm for rigid endpoints):

1. `f = min(1, r · h)`.
2. `Δλ_d = −f · v_n / (w_a + w_b)` (if `w_a + w_b = 0`, skip).
3. `v_a ← v_a + w_a · Δλ_d · n`; `v_b ← v_b − w_b · Δλ_d · n` (the rotational contributions of rigid endpoints are those of the paragraph after the block).

After step 3 the relative normal velocity is `(1 − f)` times its value before the damping. `f` uses `min(1, r · h)`
so the update never overshoots (stable for any `r`).

```noema constraint.damping
def constraint.damping_factor :: f64 -> f64 -> f64.
constraint.damping_factor(R, H) := solver.fmin(1.0, R * H).

def constraint.damping_lambda :: f64 -> f64 -> f64 -> f64 -> f64.
constraint.damping_lambda(F, Vn, Wa, Wb) :=
    ( (Wa + Wb) == 0.0 -> 0.0 ; ((0.0 - F) * Vn) / (Wa + Wb) ).

def constraint.damped_va :: v3 -> f64 -> f64 -> v3 -> v3.
constraint.damped_va(Va, Wa, DeltaLambda, N) := v3.add(Va, v3.scale(N, Wa * DeltaLambda)).

def constraint.damped_vb :: v3 -> f64 -> f64 -> v3 -> v3.
constraint.damped_vb(Vb, Wb, DeltaLambda, N) := v3.sub(Vb, v3.scale(N, Wb * DeltaLambda)).
```

`Vn` is `n · (v_a − v_b)`, with the point velocities of `solver.md` §5.1 for rigid endpoints (`v + ω × r`). A zero `w_a + w_b` gives `0.0`, which leaves both velocities unchanged (the text's "skip"). For a rigid endpoint the rotational contributions of step 3 are the angular form of the linear ones with the arms of §3.1: `ω_a ← ω_a + inv_inertia_world_a · (r_a × n) · Δλ_d` and `ω_b ← ω_b − inv_inertia_world_b · (r_b × n) · Δλ_d`.

## 6. Solver ordering of constraints

Constraints are projected in the order of §3 of `solver.md` (kind rank, origin, then `Id`). Every kind keeps its own rank so that
the order does not depend on the order the author created constraints.

## 7. Invariants used by this file

- Compliance is non-negative and finite; zero means a hard constraint (INV-PHY-004). Units: m/N for `Distance`, `Spring`, `Anchor`, `Bending` and `Hinge` (linear part); rad/(N·m) for `Dihedral`, `ConeTwist` and `AngularLimit`-form angular parts.
- `λ` is zero at the start of each substep (INV-PHY-005).
- A constraint removed by breaking never reappears in the same simulation (INV-PHY-009).

## 8. The projection of one constraint as definitions (WG-6755)

The blocks restate sections 2 and 3 for the step (`solver.md` section 12). Notation as in section 2. A **term** is one involved entity of a one-dimensional projection: `(Endpoint, (Grad, Arm))`, the endpoint, its linear gradient `∇_i C` and its world arm `r_i` (zero for a particle; `R · local` for a rigid body, `constraint.endpoint_arm`). The weight of a term is `w_i · |∇_i C|²` with `w_i = inv_mass` for a particle and `inv_mass + (r × n)ᵀ · inv_inertia_world · (r × n)` for a rigid body with `n` the gradient (section 2); the linear displacement of a rigid body uses its `inv_mass` and the rotational one `inv_inertia_world · (r × ∇_i C) · Δλ` applied as `q ← normalize(q + 0.5 · (Δθ ⊗ q))` (ledger WG-6755, row C2: the text writes `w_i` for the linear part of both and defines it with the rotational term; the linear part is read with the inverse mass, as `solver.md` section 5.1 does for contacts). `constraint.project1` is the projection of section 2 for one scalar `C` with one multiplier, and returns the new state and the new multiplier. A constraint with several scalar components (`Bending`, `Anchor`, `Ball`, `Hinge`) projects them one after the other, component `k` on the state component `k - 1` left, each with its own multiplier (section 3.3 step 1, 3.4, 3.6, 3.9).

```noema constraint.project
def constraint.v3_make_e :: int -> v3.
constraint.v3_make_e(K) := ( K == 0 -> v3.make(1.0, 0.0, 0.0) ; K == 1 -> v3.make(0.0, 1.0, 0.0) ; v3.make(0.0, 0.0, 1.0) ).

def constraint.component :: v3 -> int -> f64.
constraint.component(V, K) := ( K == 0 -> x(V) ; K == 1 -> y(V) ; z(V) ).

def constraint.endpoint_arm :: sim_state -> endpoint -> v3.
constraint.endpoint_arm(S, E) :=
    case(target(E), [ Particle(_) => v3.zero,
                      Rigid(I) => quat.rotate(orientation(array.at(rigids(S), I)), local(E)) ]).

def constraint.endpoint_point :: sim_state -> endpoint -> v3.
constraint.endpoint_point(S, E) :=
    case(target(E), [ Particle(I) => position(array.at(particles(S), I)),
                      Rigid(I) => v3.add(position(array.at(rigids(S), I)), constraint.endpoint_arm(S, E)) ]).

def constraint.particle_endpoint :: u32 -> endpoint.
constraint.particle_endpoint(I) := Endpoint(Particle(I), v3.zero).

def constraint.term :: sim_state -> endpoint -> v3 -> pair(endpoint, pair(v3, v3)).
constraint.term(S, E, G) := pair(E, pair(G, constraint.endpoint_arm(S, E))).

def constraint.term_weight :: sim_state -> pair(endpoint, pair(v3, v3)) -> f64.
constraint.term_weight(S, T) :=
    E is fst(T),
    G is fst(snd(T)),
    R is snd(snd(T)),
    case(target(E), [ Particle(I) => inv_mass(array.at(particles(S), I)) * v3.dot(G, G),
                      Rigid(I) => (inv_mass(array.at(rigids(S), I))
                                   + v3.dot(v3.cross(R, G), solver.inv_inertia_apply(orientation(array.at(rigids(S), I)), inv_inertia_body(array.at(rigids(S), I)), v3.cross(R, G)))) * v3.dot(G, G) ]).

def constraint.rotate_by :: quat -> v3 -> quat.
constraint.rotate_by(Q, Dtheta) := quat.normalize(quat.add(Q, quat.scale(quat.mul(quat.pure(Dtheta), Q), 0.5))).

def constraint.apply_term :: f64 -> sim_state -> pair(endpoint, pair(v3, v3)) -> sim_state.
constraint.apply_term(Dl, S, T) :=
    E is fst(T),
    G is fst(snd(T)),
    R is snd(snd(T)),
    case(target(E), [ Particle(I) => sim_state.with_particles(S, array.set(particles(S), I,
                          particle_state.with_motion(array.at(particles(S), I),
                              v3.add(position(array.at(particles(S), I)), xpbd.linear_delta(G, inv_mass(array.at(particles(S), I)), Dl)),
                              velocity(array.at(particles(S), I))))),
                      Rigid(I) => sim_state.with_rigids(S, array.set(rigids(S), I,
                          rigid_state.with_pose(array.at(rigids(S), I),
                              v3.add(position(array.at(rigids(S), I)), xpbd.linear_delta(G, inv_mass(array.at(rigids(S), I)), Dl)),
                              constraint.rotate_by(orientation(array.at(rigids(S), I)),
                                  v3.scale(solver.inv_inertia_apply(orientation(array.at(rigids(S), I)), inv_inertia_body(array.at(rigids(S), I)), v3.cross(R, G)), Dl))))) ]).

def constraint.project1 :: sim_state -> f64 -> f64 -> f64 -> f64 -> array(pair(endpoint, pair(v3, v3))) -> pair(sim_state, f64).
constraint.project1(S, H, C, Alpha, Lam, Terms) :=
    At is xpbd.alpha_tilde(Alpha, H),
    Dl is xpbd.delta_lambda(C, At, Lam, solver.sum_chain(array.map(constraint.term_weight(S), Terms))),
    ( array.fold(constraint.apply_term(Dl), S, Terms), xpbd.lambda_next(Lam, Dl) ).
```

The projection of each kind returns the new state, the new multipliers of its components, and whether the projection was skipped as degenerate (counted in `degenerate_projections`). `Lams` is the array of the multipliers of the components in the order stated for the kind. The rotation-only projections (the axis alignment and the limit of `Hinge`, `AngularLimit`, the swing and twist of `ConeTwist`) are stated in section 9, with the gradients of `C` with respect to the orientation and the weight of a pure rotation (ADR-1167 decision 2).

```noema constraint.kinds
def constraint.lambda_count :: constraint_kind -> int.
constraint.lambda_count(K) :=
    case(K, [ Distance(_, _, _, _, _) => 1, Spring(_, _, _, _, _) => 1, Ball(_, _) => 3,
              Hinge(_, _, _, _, _, _, _) => 6, ConeTwist(_, _, _, _, _, _, _, _, _, _, _) => 4,
              Anchor(_, _, _) => 3, AngularLimit(_, _, _, _, _, _) => 1, Bending(_, _, _, _) => 3, Dihedral(_, _, _) => 1 ]).

def constraint.point_distance :: sim_state -> f64 -> endpoint -> endpoint -> f64 -> f64 -> array(f64) -> pair(pair(sim_state, array(f64)), bool).
constraint.point_distance(S, H, A, B, Rest, Alpha, Lams) :=
    Pa is constraint.endpoint_point(S, A),
    Pb is constraint.endpoint_point(S, B),
    case(constraint.distance(Pa, Pb, Rest),
         [ None() => pair(pair(S, Lams), constraint.distance_skip_counted(Rest)),
           Some(G) =>
               ( R is constraint.project1(S, H, fst(G), Alpha, array.at(Lams, 0),
                        [ constraint.term(S, A, snd(G)), constraint.term(S, B, v3.neg(snd(G))) ]),
                 pair(pair(fst(R), array.set(Lams, 0, snd(R))), false) ) ]).

def constraint.coincide_step :: f64 -> endpoint -> endpoint -> pair(sim_state, array(f64)) -> int -> pair(sim_state, array(f64)).
constraint.coincide_step(H, A, B, Acc, K) :=
    S is fst(Acc),
    Cvec is v3.sub(constraint.endpoint_point(S, A), constraint.endpoint_point(S, B)),
    E is constraint.v3_make_e(K),
    R is constraint.project1(S, H, constraint.component(Cvec, K), 0.0, array.at(snd(Acc), K),
             [ constraint.term(S, A, E), constraint.term(S, B, v3.neg(E)) ]),
    pair(fst(R), array.set(snd(Acc), K, snd(R))).

def constraint.anchor_step :: f64 -> endpoint -> v3 -> f64 -> pair(sim_state, array(f64)) -> int -> pair(sim_state, array(f64)).
constraint.anchor_step(H, B, Target, Alpha, Acc, K) :=
    S is fst(Acc),
    Cvec is v3.sub(constraint.endpoint_point(S, B), Target),
    R is constraint.project1(S, H, constraint.component(Cvec, K), Alpha, array.at(snd(Acc), K),
             [ constraint.term(S, B, constraint.v3_make_e(K)) ]),
    pair(fst(R), array.set(snd(Acc), K, snd(R))).

def constraint.bending_step :: f64 -> u32 -> u32 -> u32 -> v3 -> f64 -> pair(sim_state, array(f64)) -> int -> pair(sim_state, array(f64)).
constraint.bending_step(H, P0, P1, P2, Rest, Alpha, Acc, K) :=
    S is fst(Acc),
    D is constraint.bending_d(position(array.at(particles(S), P0)), position(array.at(particles(S), P1)), position(array.at(particles(S), P2))),
    E is constraint.v3_make_e(K),
    R is constraint.project1(S, H, constraint.bending_c(constraint.component(D, K), constraint.component(Rest, K)), Alpha, array.at(snd(Acc), K),
             [ constraint.term(S, constraint.particle_endpoint(P0), E),
               constraint.term(S, constraint.particle_endpoint(P1), v3.scale(E, 0.0 - 2.0)),
               constraint.term(S, constraint.particle_endpoint(P2), E) ]),
    pair(fst(R), array.set(snd(Acc), K, snd(R))).

def constraint.dihedral_project :: sim_state -> f64 -> array(u32) -> f64 -> f64 -> array(f64) -> pair(pair(sim_state, array(f64)), bool).
constraint.dihedral_project(S, H, P, RestAngle, Alpha, Lams) :=
    P0 is position(array.at(particles(S), array.at(P, 0))),
    P1 is position(array.at(particles(S), array.at(P, 1))),
    P2 is position(array.at(particles(S), array.at(P, 2))),
    P3 is position(array.at(particles(S), array.at(P, 3))),
    E is v3.sub(P1, P0),
    N1 is v3.cross(E, v3.sub(P2, P0)),
    N2 is v3.cross(E, v3.sub(P3, P0)),
    G2 is constraint.dihedral_grad_p2(E, N1),
    G3 is constraint.dihedral_grad_p3(E, N2),
    S2 is constraint.dihedral_s(v3.sub(P2, P0), E),
    S3 is constraint.dihedral_s(v3.sub(P3, P0), E),
    G1 is constraint.dihedral_grad_p1(S2, S3, G2, G3),
    G0 is constraint.dihedral_grad_p0(S2, S3, G2, G3),
    case(constraint.dihedral_phi(P0, P1, P2, P3),
         [ None() => pair(pair(S, Lams), true),
           Some(Phi) =>
               ( R is constraint.project1(S, H, constraint.dihedral_c(Phi, RestAngle), Alpha, array.at(Lams, 0),
                        [ constraint.term(S, constraint.particle_endpoint(array.at(P, 0)), G0),
                          constraint.term(S, constraint.particle_endpoint(array.at(P, 1)), G1),
                          constraint.term(S, constraint.particle_endpoint(array.at(P, 2)), G2),
                          constraint.term(S, constraint.particle_endpoint(array.at(P, 3)), G3) ]),
                 pair(pair(fst(R), array.set(Lams, 0, snd(R))), false) ) ]).

def constraint.coincide3 :: sim_state -> f64 -> endpoint -> endpoint -> array(f64) -> pair(sim_state, array(f64)).
constraint.coincide3(S, H, A, B, Lams) := array.fold(constraint.coincide_step(H, A, B), pair(S, Lams), array.range(0, 3)).

def constraint.hinge_project :: sim_state -> f64 -> constraint_kind -> quat -> endpoint -> endpoint -> array(f64) -> pair(sim_state, array(f64)).
constraint.hinge_project(S, H, K, Q0, A, B, Lams) :=
    R is constraint.coincide3(S, H, A, B, Lams),
    constraint.project_rotational(fst(R), H, K, Q0, snd(R)).

def constraint.project_kind :: sim_state -> f64 -> constraint_state -> array(f64) -> pair(pair(sim_state, array(f64)), bool).
constraint.project_kind(S, H, Cs, Lams) :=
    case(kind(Cs), [
        Distance(A, B, Rest, Alpha, _) => constraint.point_distance(S, H, A, B, Rest, Alpha, Lams),
        Spring(A, B, Rest, Stiffness, _) => constraint.point_distance(S, H, A, B, Rest, constraint.spring_alpha(Stiffness), Lams),
        Ball(A, B) => pair(constraint.coincide3(S, H, A, B, Lams), false),
        Hinge(A, B, _, _, _, _, _) => pair(constraint.hinge_project(S, H, kind(Cs), constraint.rest_rotation(Cs), A, B, Lams), false),
        ConeTwist(_, _, _, _, _, _, _, _, _, _, _) => pair(constraint.project_rotational(S, H, kind(Cs), constraint.rest_rotation(Cs), Lams), false),
        Anchor(Body, Ti, Alpha) => pair(array.fold(constraint.anchor_step(H, Body, array.at(anchor_targets(S), Ti), Alpha), pair(S, Lams), array.range(0, 3)), false),
        AngularLimit(_, _, _, _, _, _) => pair(constraint.project_rotational(S, H, kind(Cs), constraint.rest_rotation(Cs), Lams), false),
        Bending(P0, P1, P2, Alpha) => pair(array.fold(constraint.bending_step(H, P0, P1, P2, rest_difference(Cs), Alpha), pair(S, Lams), array.range(0, 3)), false),
        Dihedral(P, Rest, Alpha) => constraint.dihedral_project(S, H, P, Rest, Alpha, Lams) ]).
```

## 9. Rotation-only projections as definitions (ADR-1167 decision 2)

The projections of the axis alignment and the limit of `Hinge` (section 3.3 steps 2 and 3), of `AngularLimit` (section 3.5) and of the swing and twist of `ConeTwist` (section 3.8) change only orientations. They use the XPBD update of section 2 with the generalised coordinates of a rigid body taken as its rotation vector `θ` (a world-frame small rotation, the one `constraint.rotate_by` applies as `q ← normalize(q + 0.5 · (Δθ ⊗ q))`), as Müller, Macklin, Chentanez, Jeschke and Kim, "Detailed Rigid Body Simulation with Extended Position Based Dynamics" (2020), treat angular constraints, on the XPBD method of Macklin, Müller and Chentanez (2016):

- the **gradient** `g_i = ∂C / ∂θ_i` of the constraint value with respect to the rotation vector of body `i` (a world vector); a body that is not involved has none;
- the **weight** of the term is `w_i · |∇_i C|²` of section 2 with `w_i = g_iᵀ · inv_inertia_world_i · g_i` (the rotational form of the generalised inverse mass, section 2 with no arm and no linear part, `|∇_i C|² = 1` absorbed in `g_i`);
- `Δλ = (−C − α̃ · λ) / (Σ_i g_iᵀ I_i⁻¹ g_i + α̃)` (the block `xpbd.delta_lambda`), and each body turns by `Δθ_i = I_i⁻¹ · g_i · Δλ` (the block `constraint.apply_rterm`), `λ ← λ + Δλ`. A static body has `I⁻¹ = 0` and does not turn. A zero denominator gives `Δλ = 0`.

The gradients, each the first-order change of `C` under a world rotation `δ` of the body (derived here; REQ-PHY-072 checks them against central finite differences):

| `C` | body | gradient |
|---|---|---|
| hinge alignment `C_j = (u_a × u_b) · p_j`, `u_a = R_a axis_a`, `u_b = R_b axis_b`, `p_j` a unit vector | `a` | `g_a = u_b (u_a · p_j) − p_j (u_a · u_b)` (the change of `u_a` is `δ × u_a`) |
| | `b` | `g_b = p_j (u_a · u_b) − u_a (u_b · p_j)` (the change of `u_b` is `δ × u_b`) |
| an angle `φ` of `b` about a world axis `u` relative to `a` (hinge limit about `u = R_a axis_a`, twist of a cone-twist about `u = R_a axis`, angular limit about `u = R_ref axis`, or `u = axis` without a reference) | `b` | `g_b = u` |
| | `a` | `g_a = −u` |
| cone-twist swing component `C_k = e_k`, `e` expressed in the frame of `a`, `ê_k` the unit vector of axis `k` | `b` | `g_b = −R_a ê_k` |
| | `a` | `g_a = R_a ê_k` |

For the hinge alignment `p_1`, `p_2` are the two vectors of `collider.tangent_basis(u_a)` taken once, at the start of the alignment step (`colliders.md` section 5.1, the smallest-component rule), and `C_j`, `g_a`, `g_b` are evaluated on the current state of each of the two projections, `j = 1` then `j = 2`; `alpha = 0`. Because `p_j · u_a = 0` at the start, `g_a = −(u_a · u_b) p_j` there. The limits are inequalities: when `C = 0` (`constraint.angular_c`) the multiplier of the component is set to `0` for the substep and nothing is projected (section 2). The multiplier slots of `Lams` are: `Hinge` index 3 and 4 the alignment, 5 the limit (0 to 2 are the coincidence); `ConeTwist` 0 to 2 the swing, 3 the twist; `AngularLimit` 0. The swing of a cone-twist is recomputed from the current state before each of its three components. The relative rotation `Q0` at build is the value of `constraint.rest_rotation` (a named hole: no definition says where the build value of `Q0` is stored, ledger WG-6755, question Q12); a `Hinge` without a limit and an `AngularLimit` do not read it.

```noema constraint.rotational
def constraint.rest_rotation :: constraint_state -> quat.
constraint.rest_rotation(Cs) :=
    case(kind(Cs), [ Hinge(_, _, _, _, _, _, R) => R,
                     ConeTwist(_, _, _, _, _, _, _, _, _, _, R) => R,
                     _ => quat.identity() ]).

def constraint.endpoint_q :: sim_state -> endpoint -> quat.
constraint.endpoint_q(S, E) :=
    case(target(E), [ Particle(_) => quat.identity(), Rigid(I) => orientation(array.at(rigids(S), I)) ]).

def constraint.rigid_index :: endpoint_target -> u32.
constraint.rigid_index(T) := case(T, [ Rigid(I) => I, Particle(_) => unreachable("constraints.hinge-endpoint-is-rigid") ]).

def constraint.rterm_weight :: sim_state -> pair(endpoint, v3) -> f64.
constraint.rterm_weight(S, T) :=
    G is snd(T),
    case(target(fst(T)), [ Particle(_) => 0.0,
        Rigid(I) => v3.dot(G, solver.inv_inertia_apply(orientation(array.at(rigids(S), I)), inv_inertia_body(array.at(rigids(S), I)), G)) ]).

def constraint.apply_rterm :: f64 -> sim_state -> pair(endpoint, v3) -> sim_state.
constraint.apply_rterm(Dl, S, T) :=
    G is snd(T),
    case(target(fst(T)), [ Particle(_) => S,
        Rigid(I) => sim_state.with_rigids(S, array.set(rigids(S), I,
            rigid_state.with_pose(array.at(rigids(S), I), position(array.at(rigids(S), I)),
                constraint.rotate_by(orientation(array.at(rigids(S), I)),
                    v3.scale(solver.inv_inertia_apply(orientation(array.at(rigids(S), I)), inv_inertia_body(array.at(rigids(S), I)), G), Dl))))) ]).

def constraint.project_rot1 :: sim_state -> f64 -> f64 -> f64 -> f64 -> array(pair(endpoint, v3)) -> pair(sim_state, f64).
constraint.project_rot1(S, H, C, Alpha, Lam, Terms) :=
    At is xpbd.alpha_tilde(Alpha, H),
    Dl is xpbd.delta_lambda(C, At, Lam, solver.sum_chain(array.map(constraint.rterm_weight(S), Terms))),
    ( array.fold(constraint.apply_rterm(Dl), S, Terms), xpbd.lambda_next(Lam, Dl) ).

def constraint.set_lam :: array(f64) -> int -> f64 -> array(f64).
constraint.set_lam(Lams, K, V) := array.set(Lams, K, V).

def constraint.rot_inequality :: sim_state -> f64 -> f64 -> f64 -> endpoint -> endpoint -> v3 -> array(f64) -> int -> pair(sim_state, array(f64)).
constraint.rot_inequality(S, H, C, Alpha, A, B, U, Lams, K) :=
    ( C == 0.0
      -> pair(S, constraint.set_lam(Lams, K, 0.0))
      ; R is constraint.project_rot1(S, H, C, Alpha, array.at(Lams, K), [ pair(A, v3.neg(U)), pair(B, U) ]),
        pair(fst(R), constraint.set_lam(Lams, K, snd(R))) ).

def constraint.rot_inequality1 :: sim_state -> f64 -> f64 -> f64 -> endpoint -> v3 -> array(f64) -> int -> pair(sim_state, array(f64)).
constraint.rot_inequality1(S, H, C, Alpha, B, U, Lams, K) :=
    ( C == 0.0
      -> pair(S, constraint.set_lam(Lams, K, 0.0))
      ; R is constraint.project_rot1(S, H, C, Alpha, array.at(Lams, K), [ pair(B, U) ]),
        pair(fst(R), constraint.set_lam(Lams, K, snd(R))) ).

def constraint.align_grad_a :: v3 -> v3 -> v3 -> v3.
constraint.align_grad_a(Ua, Ub, P) := v3.sub(v3.scale(Ub, v3.dot(Ua, P)), v3.scale(P, v3.dot(Ua, Ub))).

def constraint.align_grad_b :: v3 -> v3 -> v3 -> v3.
constraint.align_grad_b(Ua, Ub, P) := v3.sub(v3.scale(P, v3.dot(Ua, Ub)), v3.scale(Ua, v3.dot(Ub, P))).

def constraint.hinge_align_step :: f64 -> endpoint -> endpoint -> v3 -> v3 -> pair(v3, v3) -> pair(sim_state, array(f64)) -> int -> pair(sim_state, array(f64)).
constraint.hinge_align_step(H, A, B, AxisA, AxisB, Basis, Acc, J) :=
    S is fst(Acc),
    Ua is quat.rotate(constraint.endpoint_q(S, A), AxisA),
    Ub is quat.rotate(constraint.endpoint_q(S, B), AxisB),
    P is ( J == 0 -> fst(Basis) ; snd(Basis) ),
    R is constraint.project_rot1(S, H, v3.dot(v3.cross(Ua, Ub), P), 0.0, array.at(snd(Acc), 3 + J),
             [ pair(A, constraint.align_grad_a(Ua, Ub, P)), pair(B, constraint.align_grad_b(Ua, Ub, P)) ]),
    pair(fst(R), array.set(snd(Acc), 3 + J, snd(R))).

def constraint.hinge_rot :: sim_state -> f64 -> endpoint -> endpoint -> v3 -> v3 -> option(pair(f64, f64)) -> f64 -> quat -> array(f64) -> pair(sim_state, array(f64)).
constraint.hinge_rot(S, H, A, B, AxisA, AxisB, Limit, Alpha, Q0, Lams) :=
    Basis is collider.tangent_basis(quat.rotate(constraint.endpoint_q(S, A), AxisA)),
    R is array.fold(constraint.hinge_align_step(H, A, B, AxisA, AxisB, Basis), pair(S, Lams), array.range(0, 2)),
    S2 is fst(R),
    case(Limit, [ None() => R,
        Some(L) =>
            ( Qa is constraint.endpoint_q(S2, A),
              Qb is constraint.endpoint_q(S2, B),
              Phi is constraint.hinge_angle(quat.mul(quat.conj(Qa), Qb), Q0, AxisA),
              constraint.rot_inequality(S2, H, constraint.angular_c(Phi, fst(L), snd(L)), Alpha, A, B, quat.rotate(Qa, AxisA), snd(R), 5) ) ]).

def constraint.angular_rot :: sim_state -> f64 -> endpoint -> option(endpoint) -> v3 -> f64 -> f64 -> f64 -> array(f64) -> pair(sim_state, array(f64)).
constraint.angular_rot(S, H, Body, Ref, Axis, Min, Max, Alpha, Lams) :=
    Qr is case(Ref, [ None() => quat.identity(), Some(R) => constraint.endpoint_q(S, R) ]),
    Phi is constraint.angular_phi(Qr, constraint.endpoint_q(S, Body), Axis),
    U is quat.rotate(Qr, Axis),
    case(Ref, [ None() => constraint.rot_inequality1(S, H, constraint.angular_c(Phi, Min, Max), Alpha, Body, U, Lams, 0),
                Some(R) => constraint.rot_inequality(S, H, constraint.angular_c(Phi, Min, Max), Alpha, R, Body, U, Lams, 0) ]).
```

**Cone-twist.** Section 3.8 steps 1 to 4 as definitions, with `Q = conj(q_a) ⊗ q_b`, `D = conj(Q0) ⊗ Q` normalised with `D.w ≥ 0` (the order of that section; the hinge of section 3.3 writes `D = Q ⊗ conj(Q0)`, and the two agree when `Q0` is the identity: ledger WG-6755, row C4). `constraint.cone_swing` returns `None()` when the swing is kept (`E ≤ 1`, so `s' = s`) and otherwise `Some(e)`, the rotation vector `2 · vec(s' ⊗ conj(s))` of section 3.8 step 5, taken from the quaternion negated when its scalar part is negative. `1 + axis · d' < 1e-12` is tested as written, and the normalisation of `d'` and of the quaternion `(1 + axis · d', axis × d')` is the division by the length, as `fk.swing_quat` of `rigging/transform-fk.md` does. The three swing projections `C_k = e_k` use `ê_k` the `k`-th axis of the frame of `a` (`constraint.v3_make_e`); the twist uses `C = φ − clamp(φ, twist_min, twist_max)` of `constraint.angular_c`.

```noema constraint.conetwist
def constraint.cone_d :: quat -> quat -> quat.
constraint.cone_d(Q, Q0) :=
    D0 is quat.normalize(quat.mul(quat.conj(Q0), Q)),
    ( quat.w(D0) < 0.0 -> quat.neg(D0) ; D0 ).

def constraint.cone_tau :: quat -> v3 -> quat.
constraint.cone_tau(D, Axis) :=
    TauRaw is quat.make(quat.w(D), v3.scale(Axis, v3.dot(quat.vec(D), Axis))),
    Len is f64.sqrt(quat.dot(TauRaw, TauRaw)),
    ( Len < 1e-12 -> quat.identity() ; quat.div(TauRaw, Len) ).

def constraint.cone_twist_angle :: quat -> v3 -> f64.
constraint.cone_twist_angle(Tau, Axis) := 2.0 * math.atan2(v3.dot(quat.vec(Tau), Axis), quat.w(Tau)).

def constraint.cone_target :: quat -> v3 -> v3 -> v3 -> f64 -> f64 -> option(quat).
constraint.cone_target(Sw, Axis, Y, Z, SwingY, SwingZ) :=
    Dv is quat.rotate(Sw, Axis),
    Dd is v3.dot(Dv, Axis),
    ( Dd =< 0.0
      -> Some(quat.identity())
      ; Ty is math.atan2(v3.dot(Dv, Y), Dd),
        Tz is math.atan2(v3.dot(Dv, Z), Dd),
        E is ((Ty / SwingY) * (Ty / SwingY)) + ((Tz / SwingZ) * (Tz / SwingZ)),
        ( E =< 1.0
          -> None()
          ; K is 1.0 / f64.sqrt(E),
            Raw is v3.add(v3.add(Axis, v3.scale(Y, math.tan(K * Ty))), v3.scale(Z, math.tan(K * Tz))),
            Dp is v3.div(Raw, solver.length(Raw)),
            W is 1.0 + v3.dot(Axis, Dp),
            ( W < 1e-12
              -> Some(quat.make(0.0, Y))
              ; Qraw is quat.make(W, v3.cross(Axis, Dp)),
                Some(quat.div(Qraw, f64.sqrt(quat.dot(Qraw, Qraw)))) ) ) ).

def constraint.cone_swing :: quat -> quat -> v3 -> v3 -> v3 -> f64 -> f64 -> option(v3).
constraint.cone_swing(Q, Q0, Axis, Y, Z, SwingY, SwingZ) :=
    D is constraint.cone_d(Q, Q0),
    Sw is quat.mul(D, quat.conj(constraint.cone_tau(D, Axis))),
    case(constraint.cone_target(Sw, Axis, Y, Z, SwingY, SwingZ), [
        None() => None(),
        Some(Sp) =>
            ( Dq0 is quat.mul(Sp, quat.conj(Sw)),
              Dq is ( quat.w(Dq0) < 0.0 -> quat.neg(Dq0) ; Dq0 ),
              Some(v3.scale(quat.vec(Dq), 2.0)) ) ]).

def constraint.cone_swing_step :: f64 -> endpoint -> endpoint -> quat -> v3 -> v3 -> v3 -> f64 -> f64 -> f64 -> pair(sim_state, array(f64)) -> int -> pair(sim_state, array(f64)).
constraint.cone_swing_step(H, A, B, Q0, Axis, Y, Z, SwingY, SwingZ, Alpha, Acc, K) :=
    S is fst(Acc),
    Qa is constraint.endpoint_q(S, A),
    case(constraint.cone_swing(quat.mul(quat.conj(Qa), constraint.endpoint_q(S, B)), Q0, Axis, Y, Z, SwingY, SwingZ), [
        None() => pair(S, array.set(snd(Acc), K, 0.0)),
        Some(Ev) =>
            ( Ek is quat.rotate(Qa, constraint.v3_make_e(K)),
              R is constraint.project_rot1(S, H, constraint.component(Ev, K), Alpha, array.at(snd(Acc), K), [ pair(A, Ek), pair(B, v3.neg(Ek)) ]),
              pair(fst(R), array.set(snd(Acc), K, snd(R))) ) ]).

def constraint.cone_rot :: sim_state -> f64 -> endpoint -> endpoint -> quat -> v3 -> v3 -> v3 -> f64 -> f64 -> f64 -> f64 -> f64 -> array(f64) -> pair(sim_state, array(f64)).
constraint.cone_rot(S, H, A, B, Q0, Axis, Y, Z, SwingY, SwingZ, TwistMin, TwistMax, Alpha, Lams) :=
    R is array.fold(constraint.cone_swing_step(H, A, B, Q0, Axis, Y, Z, SwingY, SwingZ, Alpha), pair(S, Lams), array.range(0, 3)),
    S2 is fst(R),
    Qa is constraint.endpoint_q(S2, A),
    D is constraint.cone_d(quat.mul(quat.conj(Qa), constraint.endpoint_q(S2, B)), Q0),
    Phi is constraint.cone_twist_angle(constraint.cone_tau(D, Axis), Axis),
    constraint.rot_inequality(S2, H, constraint.angular_c(Phi, TwistMin, TwistMax), Alpha, A, B, quat.rotate(Qa, Axis), snd(R), 3).

def constraint.project_rotational :: sim_state -> f64 -> constraint_kind -> quat -> array(f64) -> pair(sim_state, array(f64)).
constraint.project_rotational(S, H, K, Q0, Lams) :=
    case(K, [
        Hinge(A, B, AxisA, AxisB, Limit, Alpha, _) => constraint.hinge_rot(S, H, A, B, AxisA, AxisB, Limit, Alpha, Q0, Lams),
        ConeTwist(A, B, Axis, Y, Z, SwingY, SwingZ, TwistMin, TwistMax, Alpha, _) => constraint.cone_rot(S, H, A, B, Q0, Axis, Y, Z, SwingY, SwingZ, TwistMin, TwistMax, Alpha, Lams),
        AngularLimit(Body, Ref, Axis, Min, Max, Alpha) => constraint.angular_rot(S, H, Body, Ref, Axis, Min, Max, Alpha, Lams),
        Distance(_, _, _, _, _) => pair(S, Lams), Spring(_, _, _, _, _) => pair(S, Lams), Ball(_, _) => pair(S, Lams),
        Anchor(_, _, _) => pair(S, Lams), Bending(_, _, _, _) => pair(S, Lams), Dihedral(_, _, _) => pair(S, Lams) ]).
```
