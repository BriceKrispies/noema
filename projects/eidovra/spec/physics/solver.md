# The solver: step pipeline, integration, contacts and ordering

Owner: PHY. Decisions: ADR-0601 (XPBD for everything), ADR-0602 (fixed step), ADR-0603 (collision pipeline). Requirements:
REQ-PHY-011, REQ-PHY-015, REQ-PHY-016, REQ-PHY-017, REQ-PHY-018, REQ-PHY-020. Constraint equations are in `constraints.md`.

## 1. One step

`sim_step(state, inputs)` advances `SimState` by exactly one step (time `n → n+1`, `h = 1/(step_rate · substeps)`).
`inputs` is the ordered list of sandbox inputs scheduled for step `n` (`sim-state.md` §5). The steps are:

| # | Action | Notes |
|---|---|---|
| 1 | Apply `inputs` in list order | Forces, impulses, collider and anchor target moves, field changes (`sim-state.md` §5). A `SetColliderTarget` sets the pose of its `Kinematic` body (`sim-state.md` §4.2 step 4). |
| 2 | Refresh drivers: `Driven` roots take the position of their `SetDriverTarget` input; velocities of `Driven` roots and `Kinematic` bodies are set from their pose change over `step_time` (zero when unchanged) | `bodies.md` §3.2 and §3.4. |
| 3 | Store `x_start` (positions and orientations at step start) | Used for friction and for the drift measure. |
| 4 | Broad phase and narrow phase on the step-start positions, with admission distance `CONTACT_MARGIN + MOTION_MARGIN` | `colliders.md` §3.1, §5.1. Produces `ContactManifold`s, sorted by pair index. |
| 5 | Substep loop, `j = 1 … substeps` (§2) | |
| 5b | Restitution, once per step, on the velocities after the last substep (§5.3) | |
| 5c | Trigger pass on the end-of-step poses: proxies at the end-of-step particle positions, colliders at the end-of-step body transforms. Computes the set `trigger_overlaps` for boundary `n+1` and the `TriggerEntered` and `TriggerLeft` events against the previous set | `colliders.md` §2 rule 5. Events carry `step = n+1`. Runs after 5b and before 6, so breaking events follow trigger events. |
| 6 | Breaking (`constraints.md` §4), events, step counter `n+1`, state hash (`determinism.md` §4) | |

The function returns `Ok((state', events))` or `Err(PhysError)`. It is pure: `state` is not modified; an error leaves the
caller's state unchanged, because the caller keeps its own value (contracts §4).

```rust
pub fn sim_step(state: &SimState, inputs: &[SimInput]) -> Result<(SimState, Vec<SimEvent>), PhysError>;
```

## 2. Substep

For substep `j` with length `h`:

1. **External acceleration.** For each dynamic particle `p`: `a_p = F_p / m_p` where `F_p` is the sum of
   `ForceField` contributions (`forces-fields.md` §2–§4) and applied forces (§1 step 1). For each dynamic rigid body
   `b`: linear `a_b = F_b / m_b`, angular `α_b = I_b⁻¹ · τ_b` (`τ_b` is zero for forces: `ApplyForce` and field forces act at the centre of mass; only `ApplyImpulse` with `at` gives angular velocity, `forces-fields.md` §8).
   Gravity enters as `F = m · g · gravity_scale`.
2. **Velocity update.** `v ← v + h · a`, `ω ← ω + h · α`.
2b. **Fields.** Water source terms (`models.md` §8), then one update per displacement field in list order (`forces-fields.md`
   §6, §7), once per substep, before the prediction of step 4.
3. **Implicit linear damping.** `v ← v / (1 + h · linear_damping)`; `ω ← ω / (1 + h · angular_damping)`. The division is by a
   value `≥ 1`, so no sign change is possible (stable for any damping ≥ 0). For every `LinearDrag { coefficient: c }` field, the
   velocity of each dynamic body and particle with mass `m` is also divided by `1 + h · c / m`, the implicit form of `−c · v`
   (`forces-fields.md` §2, §4).
4. **Predict.** `x* = x + h · v`; orientation `q* = normalize(q + (h/2) · (ω ⊗ q))` with `ω` as a pure quaternion. `x_prev ← x`,
   `q_prev ← q` store the values before the prediction, used in step 6.
5. **Reset multipliers.** `λ = 0` for every constraint and every contact point.
6. **Projection.** Repeat `solver_iterations` times: project every constraint in the order of §3 (`constraints.md` §2), then
   every contact point in manifold order (§5.1). Rigid orientations are renormalised after each full iteration.
7. **Velocity from positions.** `v = (x − x_prev) / h`. Angular velocity from the orientation change: with
   `dq = q · conj(q_prev)`, `ω = 2 · vec(dq) / h`, and if `scalar(dq) < 0` the value is negated first.
8. **Contact velocity stage.** No work per substep. Dynamic friction is applied inside step 6 (§5.2); restitution is applied once per step (§5.3, §1 step 5b).
9. **Constraint damping.** `constraints.md` §5 for every constraint with `damping > 0`.
10. **Speed clamp.** For every body whose linear speed `|v| = f64.sqrt(v3.dot(v, v))` exceeds `max_speed` (`sim-state.md` §2, default 20 m/s), the linear velocity is replaced as the block `solver.clamped_velocity` below states; the angular velocity is not clamped. Each clamp increments `SimState::diagnostics.speed_clamps`.

Notation of the blocks of this file: `f64` arithmetic follows the float rule of `traceability/mechanical-forms.md` section 2; `v3.*` and `quat.*` are the componentwise or Hamilton operations of GEO, evaluated in the component order x, y, z (w last for a quaternion).

```noema solver.substep
def solver.acceleration :: v3 -> f64 -> v3.
solver.acceleration(F, M) := v3.div(F, M).

def solver.gravity_force :: v3 -> f64 -> f64 -> v3.
solver.gravity_force(G, M, Scale) := v3.scale(v3.scale(G, M), Scale).

def solver.velocity_update :: v3 -> v3 -> f64 -> v3.
solver.velocity_update(V, A, H) := v3.add(V, v3.scale(A, H)).

def solver.damped :: v3 -> f64 -> f64 -> v3.
solver.damped(V, H, Rate) := v3.div(V, 1.0 + (H * Rate)).

def solver.drag_damped :: v3 -> f64 -> f64 -> f64 -> v3.
solver.drag_damped(V, H, C, M) := v3.div(V, 1.0 + ((H * C) / M)).

def solver.predict_position :: v3 -> v3 -> f64 -> v3.
solver.predict_position(X, V, H) := v3.add(X, v3.scale(V, H)).

def solver.predict_orientation :: quat -> v3 -> f64 -> quat.
solver.predict_orientation(Q, W, H) :=
    quat.normalize(quat.add(Q, quat.scale(quat.mul(quat.pure(W), Q), H / 2.0))).

def solver.recover_velocity :: v3 -> v3 -> f64 -> v3.
solver.recover_velocity(X, XPrev, H) := v3.div(v3.sub(X, XPrev), H).

def solver.recover_angular_velocity :: quat -> quat -> f64 -> v3.
solver.recover_angular_velocity(Q, QPrev, H) :=
    Dq is quat.mul(Q, quat.conj(QPrev)),
    Dq2 is ( quat.w(Dq) < 0.0 -> quat.neg(Dq) ; Dq ),
    v3.div(v3.scale(quat.vec(Dq2), 2.0), H).
```

The block restates steps 1, 2, 3, 4 and 7. `solver.drag_damped` is applied once per `LinearDrag` field, in the field list order (`forces-fields.md` §8), after
`solver.damped` of the linear damping; each application divides the result of the one before. The orientation prediction uses `ω` as the pure quaternion `(ω, 0)`.
Step 10 is the block `solver.speed_clamp` below.
The length `|x|` of a vector is `f64.sqrt(v3.dot(x, x))`, and the dot product of two 3-vectors is `(a_x · b_x + a_y · b_y) + a_z · b_z`, the components taken in the order x, y, z.

```noema solver.speed_clamp
def solver.speed_exceeds :: f64 -> f64 -> bool.
solver.speed_exceeds(Speed, MaxSpeed) := Speed > MaxSpeed.

def solver.clamped_velocity :: v3 -> f64 -> f64 -> v3.
solver.clamped_velocity(V, Speed, MaxSpeed) := v3.scale(V, MaxSpeed / Speed).
```

`Speed` is `f64.sqrt(v3.dot(V, V))` of the linear velocity `V` of a body. `solver.clamped_velocity` is applied only where `solver.speed_exceeds` holds, so `Speed > MaxSpeed >= 0` and the division is by a positive value. Each clamp increments `SimState::diagnostics.speed_clamps`.

Pinned, kinematic and `Driven` entities (`inv_mass = 0`) keep their pose within the step: they are skipped in step 4 (prediction),
step 6 (projection of their own position) and step 7 (velocity from positions). Their velocity is the one set in §1 step 2: zero for
pinned particles and static bodies, the pose change over `step_time` for kinematic and driven bodies (`bodies.md` §3.2, §3.4).
Their pose changes only at step 1, never inside the substeps.

## 3. Constraint order

Within one solver iteration, constraints are projected in the total order

```
key(c) = (rank(kind(c)), origin(c), id_key(c))
rank:    Anchor 0, Distance 1, Spring 2, Bending 3, Dihedral 4, Hinge 5, Ball 6, ConeTwist 7, AngularLimit 8
origin:  authored 0, generated 1
id_key:  authored -> the Id raw value (u128, ascending)
         generated -> (build-order index of the owning body or chain, index within it) as a pair of u32, ascending
```

```noema solver.constraint_order
def solver.rank_of :: constraint_kind -> int.
solver.rank_of(K) :=
    case(K, [ Anchor(_, _, _) => 0, Distance(_, _, _, _, _) => 1, Spring(_, _, _, _, _) => 2, Bending(_, _, _, _) => 3, Dihedral(_, _, _) => 4,
              Hinge(_, _, _, _, _, _, _) => 5, Ball(_, _) => 6, ConeTwist(_, _, _, _, _, _, _, _, _, _, _) => 7, AngularLimit(_, _, _, _, _, _) => 8 ]).

def solver.origin_of :: constraint_id_key -> int.
solver.origin_of(K) := case(K, [ Authored(_) => 0, Generated(_, _) => 1 ]).

def solver.id_less :: id(constraint) -> id(constraint) -> bool.
solver.id_less(Id(H1, L1), Id(H2, L2)) := ( H1 < H2 -> true ; H1 > H2 -> false ; L1 < L2 ).

def solver.pair_less :: u32 -> u32 -> u32 -> u32 -> bool.
solver.pair_less(A1, B1, A2, B2) := ( A1 < A2 -> true ; A1 > A2 -> false ; B1 < B2 ).

def solver.id_key_less :: constraint_id_key -> constraint_id_key -> bool.
solver.id_key_less(K1, K2) :=
    case(K1, [ Authored(I1) => case(K2, [ Authored(I2) => solver.id_less(I1, I2), Generated(_, _) => false ]),
               Generated(A1, B1) => case(K2, [ Authored(_) => false, Generated(A2, B2) => solver.pair_less(A1, B1, A2, B2) ]) ]).

def solver.key_less :: constraint_kind -> constraint_id_key -> constraint_kind -> constraint_id_key -> bool.
solver.key_less(Ka, Ia, Kb, Ib) :=
    ( solver.rank_of(Ka) < solver.rank_of(Kb) -> true
    ; solver.rank_of(Ka) > solver.rank_of(Kb) -> false
    ; solver.origin_of(Ia) < solver.origin_of(Ib) -> true
    ; solver.origin_of(Ia) > solver.origin_of(Ib) -> false
    ; solver.id_key_less(Ia, Ib) ).

def solver.constraint_before :: array(constraint_id_key) -> array(constraint_state) -> int -> int -> bool.
solver.constraint_before(Keys, Cs, I, J) :=
    solver.key_less(kind(array.at(Cs, I)), array.at(Keys, I), kind(array.at(Cs, J)), array.at(Keys, J)).

def solver.constraint_sequence :: constraint_key_table -> sim_state -> array(int).
solver.constraint_sequence(K, S) :=
    array.sort(array.range(0, array.len(constraints(S))), solver.constraint_before(keys(K), constraints(S))).
```

The block is the order of the key above, over the table of keys of the session (ADR-1167 decision 9, `commands.md` type `ConstraintKeyTable`, REQ-PHY-081): `solver.constraint_sequence` is the indices of `SimState::constraints` sorted by the key. The key of a constraint is its entry of the table, and the table has one entry per constraint. `origin` is 0 for authored and 1 for generated, so two keys with the same `origin` have the same `id_key` variant; `Id(Hi, Lo)` is the kernel image of `Id<T>` (`mechanical-forms.md` section 8), whose order is the order of the raw `u128`.

Generated `Anchor` constraints (the pinned root of a `RootSpec::Pinned` chain and each `DeformableMesh` pin, `sim-state.md` §4.2 step 7)
have rank `Anchor` (0), origin `generated` (1) and id key (build-order index of the owning body, index of the pin within the body).

`origin` ensures authored constraints of one kind are projected before generated constraints of that kind. The order is a
total order on the constraints of one simulation. It does not depend on insertion order or hash order (INV-PHY-006).

## 4. Body and particle order

Bodies and particles are numbered by build order (`sim-state.md` §4): owner node `Id` raw value ascending, then kind rank
(`Rigid`, `Articulated` bone preorder, `ParticleChain`, `BeamChain`, `DeformableMesh` vertex index, `Anchored`), then the
index within the kind. All per-body and per-particle loops iterate in this index order.

## 5. Contacts

### 5.1 Contact point projection

For contact point `k` of pair `(a, b)` with normal `n` (from b to a) and separation `s_k(j)` from `colliders.md` §5.2:

```
alpha = 0 (hard), C = s_k(j)                          (contact acts when s_k(j) < 0)
if s_k(j) >= 0: Δλ = 0 and λ_k = 0
else:           Δλ = −s_k(j) / (w_a + w_b)            (w_a + w_b > 0 holds for every manifold pair: `colliders.md` §2 rule 3 admits no pair with a zero sum of inverse masses)
                λ_k_new = max(0, λ_k + Δλ)            (normal impulse is non-negative)
                apply Δx_a = w_a · (λ_k_new − λ_k) · n,  Δx_b = −w_b · (λ_k_new − λ_k) · n   (plus rotational parts)
```

The rotational part of a rigid body uses its contact arm `r`, the world offset of the contact point from the body's centre of mass. The body's orientation takes the update `q ← normalize(q + 0.5 · (Δθ ⊗ q))` of `constraints.md` section 2, with `Δθ = inv_inertia_world · (r × n) · Δλ` as the pure quaternion `(Δθ, 0)`; this is the form of the prediction of step 4. The velocity of a rigid contact point is `v + ω × r`. A pair where both `w` are zero (both static or kinematic) is never in the manifold (`colliders.md` §2).

```noema solver.contact
def solver.contact_step :: f64 -> f64 -> f64 -> f64 -> pair(f64, f64).
solver.contact_step(S, Wa, Wb, Lambda) :=
    ( S >= 0.0 -> ( 0.0, 0.0 )
    ; D is (0.0 - S) / (Wa + Wb),
      New is solver.fmax(0.0, Lambda + D),
      ( New, New - Lambda ) ).

def solver.contact_displacement_a :: v3 -> f64 -> f64 -> v3.
solver.contact_displacement_a(N, Wa, Applied) := v3.scale(v3.scale(N, Wa), Applied).

def solver.contact_displacement_b :: v3 -> f64 -> f64 -> v3.
solver.contact_displacement_b(N, Wb, Applied) := v3.neg(v3.scale(v3.scale(N, Wb), Applied)).
```

`solver.contact_step(S, Wa, Wb, Lambda)` returns the pair `(LambdaNew, Applied)`: the new multiplier of the contact point and the change `λ_k_new − λ_k` that the two displacements apply. For `s_k(j) >= 0` both are `0.0`, as the text says (`Δλ = 0` and `λ_k = 0`). `max` is the exact comparison on finite `f64`.
The rotational part of each rigid body of the pair is the update of the paragraph above with the same `Applied` change, at that body's own arm; `solver.contact_step` and the two displacements state the linear part.

### 5.2 Friction

Friction is a projection of the tangential displacement of the contact point since the step start (`x_start`):

```
d_t   = tangential part of (displacement of contact point since x_start), in the plane of n
μ_s   = sqrt(μ_s,a · μ_s,b)          (geometric mean of the two bodies' static friction)
μ_d   = sqrt(μ_d,a · μ_d,b)          (dynamic friction, same rule)
if |d_t| <= μ_s · λ_k:  Δ = −d_t        (sticking: remove all tangential slip)
else:                   Δ = −μ_d · λ_k · d_t / |d_t|    (sliding: limit the slip)
apply Δ through the same w weights and arms as §5.1, with the tangential directions.
```

Here `λ_k` is the normal multiplier of step 5.1 of this substep. The friction projection is performed in the same
iteration loop, after the normal projection of that contact point.

```noema solver.friction
def solver.friction_coefficient :: f64 -> f64 -> f64.
solver.friction_coefficient(Ma, Mb) := f64.sqrt(Ma * Mb).

def solver.friction_delta :: v3 -> f64 -> f64 -> f64 -> f64 -> v3.
solver.friction_delta(Dt, DtLen, MuS, MuD, Lambda) :=
    ( DtLen =< (MuS * Lambda) -> v3.neg(Dt)
    ; v3.neg(v3.div(v3.scale(Dt, MuD * Lambda), DtLen)) ).

def solver.tangential :: v3 -> v3 -> v3.
solver.tangential(D, N) := v3.sub(D, v3.scale(N, v3.dot(D, N))).
```

`solver.friction_coefficient` is applied to the two static and to the two dynamic coefficients. `Dt` is `solver.tangential` of the displacement of the contact point since `x_start`, and `DtLen` is `f64.sqrt(v3.dot(Dt, Dt))`, the dot product taken as in §5.1. The displacement of a contact point is `(x + r) − (x_start + r_start)`, where `x` is the centre of mass of its body (the position of a particle), `r` the world arm of the contact point at the current orientation and `r_start` the arm at `x_start` (zero for a particle). The sliding branch is reached only for `DtLen > μ_s · λ_k >= 0`, so the division is by a positive value.

### 5.3 Restitution

`e = max(e_a, e_b)`, the larger restitution of the pair. For each contact pair whose manifold is non-empty at the start of the
step, let `v_n0 = n · (v_a − v_b)` be the normal relative velocity of the pair at the start of the step, after the inputs of step 1
are applied and before substep 1 (normal `n` from `b` toward `a`, `colliders.md` §4.1). After the last substep of the step
(§1 step 5b), if `v_n0 < −RESTITUTION_THRESHOLD` (`0.2` m/s), the normal relative velocity of the pair is set to `−e · v_n0`,
applied through the same weights and contact arms as §5.1. Otherwise nothing is applied. Restitution therefore runs at most once
per step and uses one reference velocity; it is not recomputed in each substep. A resting contact has `v_n0` above the threshold
and does not bounce.

```noema solver.restitution
def solver.restitution_applies :: f64 -> bool.
solver.restitution_applies(Vn0) := Vn0 < (0.0 - 0.2).

def solver.restitution_target :: f64 -> f64 -> f64 -> option(f64).
solver.restitution_target(Ea, Eb, Vn0) :=
    ( solver.restitution_applies(Vn0) -> Some((0.0 - solver.fmax(Ea, Eb)) * Vn0) ; None() ).
```

The literal `0.2` is `RESTITUTION_THRESHOLD` (`sim-state.md` §8). `Some(T)` is the new normal relative velocity of the pair, `−e · v_n0`; `None()` applies nothing. `T` becomes an impulse: with `v_n = n · (v_a − v_b)` at the contact point (the velocity of a rigid contact point is `v + ω × r`, §5.1), the normal impulse is `(T − v_n) / (w_a + w_b)`, applied through the same weights and contact arms as §5.1.

### 5.4 Contact events

A contact point with `s_k(j) < 0` at the end of a step is a *penetration* diagnostic. A pair whose manifold is non-empty at the
step start is a `SimEvent::Contact` (`sim-state.md` §3). Trigger pairs produce no contact; they produce `TriggerEntered` and
`TriggerLeft` (`colliders.md` §2 rule 5).

## 6. Stability

- **Stiffness and substeps.** XPBD projections are stable for any compliance `alpha >= 0` because `alpha_tilde` enters the
  denominator. Accuracy, not stability, is what the substep count controls; the default is 4 substeps at 120 Hz.
- **Explicit parts.** The only explicit (non-projected) integrators are the velocity update (§2 step 2), the grass spring
  (`models.md` §7), the water wave (`models.md` §8) and the wind drag (`forces-fields.md` §4). Their stability conditions are
  checked at build time (`sim-state.md` §6): grass `k · h² <= 1`, water Courant number `c · h / dx <= 0.7`, and wind drag
  `h · k · (|W|max + max_speed) / m <= 1`. Linear drag and linear damping are implicit and have no bound.
- **Speed.** `max_speed` (default 20 m/s) caps velocities (§2 step 10). `SimState::diagnostics.tunnel_risk` counts
  bodies whose displacement per substep exceeds the thickness of their collider (§9.1; `max_speed · h > thickness` is the static test); the count
  is reported by `qry:sim.diagnostics`. It is a diagnostic, not an error: the solver does not refuse a motion that
  may tunnel. Thin colliders and fast motion are the cause; the fix is `substeps`, which the sandbox exposes.
- **Degenerate normals.** Every normalisation whose squared norm is below `0.000000000000000000000001` (a norm below `1e-12`, tested without a square root) skips that projection for the substep (no NaN). Each skip
  increments `Diagnostics::degenerate_projections` (`sim-state.md` §2), so a skipped projection is visible in the state hash and in
  `qry:sim.diagnostics`. Every support call with a zero direction uses the rules of `colliders.md` §4.2 step 1 (`(0, 1, 0)` for Sphere, Capsule and Ellipsoid;
the lower index for the other kinds) and counts one skip.

## 7. Integration method summary

| Quantity | Method | Order |
|---|---|---|
| Velocity from force | explicit Euler, `v += h a` | 1 per substep |
| Position | projected: positions are corrected by XPBD, the prediction `x + h v` is the starting point | 1 per substep |
| Velocity | recovered from position change, then corrected by contacts and damping | 1 per substep |
| Orientation | `q + (h/2) ω q` then renormalisation | 1 per substep |

The method is symplectic with respect to the prediction and dissipative only through the explicit damping terms.

## 8. Threading

The solver of one simulation runs on one thread. Parallel speed comes from running independent simulations, or the render
and export of several outputs, as separate jobs (`performance.md` §4). There is no parallel inner loop, so no reduction order
has to be chosen (contracts §10.5).

## 9. Running many steps

```rust
pub fn run_steps(
    state: &SimState,
    steps: u64,
    inputs_by_step: &BTreeMap<u64, Vec<SimInput>>,     // keys are step indices in [state.step, state.step + steps)
) -> Result<(SimState, Vec<SimEvent>), PhysError>;
```

`run_steps` calls `sim_step` for each step in ascending order, with `inputs_by_step.get(&n)` (empty when absent). It stops at
the first error and returns it with the step index in the error (`errors.md`, `err:sim.step_failed`). `steps` is bounded by
`MAX_STEPS_PER_COMMAND` (`sim-state.md` §8). `inputs_by_step` keys outside the range are `err:sim.input_out_of_range`.

**`run_steps` as a definition (WG-6746).** The block restates the paragraph above. The error side of a `Result` is the text of the code (`err:sim.<name>` is the text `sim.<name>`), as in every other block; the step index that the specification adds to the error is `SimState.step` of the state that failed and is not kept in the text. `solver.run_steps(State, Steps, InputsByStep)` first refuses a key outside `[State.step, State.step + Steps)` with `sim.input_out_of_range`, and otherwise runs `Steps` steps from the state, each with `inputs_by_step.get(n)` for the step index `n` of the state the previous step returned (the empty list when the key is absent), concatenating the events in step order and stopping at the first error. The state and the events of a run that failed are not returned, so the caller keeps its own value.

```noema solver.run_steps
def solver.no_inputs :: array(sim_input).
solver.no_inputs := array.empty().

def solver.no_events :: array(sim_event).
solver.no_events := array.empty().

def solver.inputs_at :: map(u64, array(sim_input)) -> u64 -> array(sim_input).
solver.inputs_at(M, N) := case(map.find(M, N), [ None() => solver.no_inputs, Some(V) => V ]).

def solver.key_outside :: u64 -> u64 -> u64 -> bool.
solver.key_outside(First, Steps, K) := K < First or K >= (First + Steps).

def solver.keys_outside :: sim_state -> u64 -> map(u64, array(sim_input)) -> bool.
solver.keys_outside(S, Steps, M) := array.any(map.keys(M), solver.key_outside(step(S), Steps)).

def solver.run_after :: array(sim_event) -> result(pair(sim_state, array(sim_event)), str) -> result(pair(sim_state, array(sim_event)), str).
solver.run_after(Before, R) :=
    case(R, [ Err(E) => Err(E), Ok(P) => Ok(( fst(P), array.concat(Before, snd(P)) )) ]).

def solver.run_one :: body_table -> constraint_key_table -> map(u64, array(sim_input)) -> result(pair(sim_state, array(sim_event)), str) -> int -> result(pair(sim_state, array(sim_event)), str).
solver.run_one(T, K, M, Acc, _) :=
    case(Acc, [ Err(E) => Err(E),
                Ok(P) => solver.run_after(snd(P), solver.sim_step(T, K, fst(P), solver.inputs_at(M, step(fst(P))))) ]).

def solver.run_steps :: body_table -> constraint_key_table -> sim_state -> u64 -> map(u64, array(sim_input)) -> result(pair(sim_state, array(sim_event)), str).
solver.run_steps(T, K, S, Steps, M) :=
    ( solver.keys_outside(S, Steps, M)
      -> Err("sim.input_out_of_range")
      ; array.fold(solver.run_one(T, K, M), Ok(( S, solver.no_events )), array.range(0, Steps)) ).
```

## 11. `sim_step` as a definition (WG-6755)

`solver.sim_step(Table, Keys, State, Inputs)` is defined in section 12 from sections 1 to 5 and the blocks of `colliders.md` section 10, `forces-fields.md` section 10 and `constraints.md` section 8. It takes the body table of ADR-1165 as its first argument, because the per-body parameters it reads (section 2 steps 1 and 3, the kinematic test of step 2, `body.mass` for the acceleration and the impulse) are not part of `SimState` (ledger WG-6746, questions 1, 2 and 5). `solver.run_steps` takes the table first and passes it on.

The pieces that the specification did not state (ledger WG-6755, Q1 to Q10) are written out in ADR-1167 and its follow-up: the gust interpolation (`forces-fields.md` section 10.1), the rotation-only projections (`constraints.md` section 9), the closest points of segments, GJK and EPA (`colliders.md` section 10.5), the heightfield candidates (section 10.6), the optional `BodyRef` of a `Fixed` collider, the sharing of the friction displacement (section 12.9), the damping kinds, the tunnel risk (section 9.1), the constraint key table (section 3) and the particle formulas in `inv_mass` (section 12.6b). The thickness of a `ConvexHull` (Q11, section 9.1) and the build rotation of a hinge or cone-twist (Q12, `constraints.md` section 1) were decided by the owner on 2026-12-12 and are written out too: no piece of `sim_step` remains a named hole. The state hash of step 6 and the encoding are not part of `sim_step`.

The step failures that a block of this file does produce are the two codes of section 10 (`sim.nonfinite_state`, `sim.limit_exceeded`); `sim.step_failed` and `sim.recording_corrupt`, which `cmd:sim.step` also lists, have no source in the text of the step (ledger WG-6746, row R17).

### 9.1 Tunnel risk

A body counts one `tunnel_risk` in a substep when its speed times `h` exceeds the thickness of its collider (ADR-1167 decision 8, REQ-PHY-080). The count is made at the end of the substep, after the speed clamp of step 10, on the velocity the body then holds, and adds the number of such bodies to `Diagnostics::tunnel_risk`. It is a diagnostic only: it never changes a pose or a velocity.

- **Thickness of a shape** is the smallest width of the shape, the smallest distance between two parallel supporting planes (`colliders.md` section 1 for the shapes): a `Sphere` or `Capsule` of radius `r` is `2r`; a `Box` with half extents `h` is `2 · min(h_x, h_y, h_z)`; an `Ellipsoid` with semi-axes `r` is `2 · min(r_x, r_y, r_z)`; a `Cylinder` is `min(2r, 2 · half_height)` (a flat disc, `half_height = 0`, has thickness `0`); a `Prism` is the smaller of its height `y_max − y_min` and its smallest polygon width, the least over the edges of the largest distance of a vertex from the line of the edge; a `Plane` and a `Heightfield` are unbounded (only a `Static` owner has them, `colliders.md` section 1, and a static body has speed 0), written `None()`. The thickness of a `ConvexHull` is its smallest width over the face normals and the cross products of edge pairs, for which `colliders.md` states no face structure: `collider.hull_thickness` is a named hole (ledger WG-6755, question Q11).
- **Thickness of a body.** A particle has the thickness `2 · radius` of its proxy sphere. A rigid body has the least thickness over its solid colliders (those whose `follows` is that body) that have one; a rigid body with none is not counted.
- **Speed** is `solver.length` of the linear velocity; the comparison is `speed · h > thickness`, strict, one multiplication and one comparison.

**Thickness of a convex hull** (ADR-1167 follow-up, Q11, owner-approved 2026-12-12) is the **exact minimum width** of the vertex set, the smallest distance between two parallel planes that enclose every vertex. The width of a convex polytope is attained either with one supporting plane through a face (a face width) or with the two supporting planes each through an edge (an edge-pair width); the plane case is that of Houle and Toussaint, "Computing the width of a set", IEEE Transactions on Pattern Analysis and Machine Intelligence 10(5), 1988, whose three-dimensional counterpart is a face and an antipodal vertex, or two antipodal edges (the statement of the 3D case is taken from memory of that paper and not checked against its text: ledger WG-6755, row Q11 answer). It is derived here so the specification does not depend on it. The width in the unit direction `u` is `w(u) = h(u) + h(-u)`, with `h` the support value. In a region of directions where the two supporting vertices `p`, `q` do not change, `w(u) = u . (p - q)`; on a convex spherical region where `d = p - q` has `r_i . d > 0` for every corner `r_i`, the least value of `u . d` is at a corner, since for `u = sum(l_i r_i) / |sum(l_i r_i)|` with `l_i >= 0` the norm is at most `sum(l_i)`, so `u . d >= min_i(r_i . d)`. The corners are the face normals of the hull and the cross products of an edge direction at `p` with one at `q`, so the least width over all directions is the least over these candidates (REQ-PHY-084).

The candidates are enumerated from the vertex indices, so the faces and edges of the hull need not be built. Every triple `i < j < k` gives the direction `(v_j - v_i) x (v_k - v_i)`, in lexicographic order of `(i, j, k)` (the face widths); then every two vertex pairs `(i, j)`, `(k, l)` with `i < j`, `k < l` and `(i, j)` before `(k, l)` in lexicographic order give `(v_j - v_i) x (v_l - v_k)`, in lexicographic order of `(i, j, k, l)` (the edge-pair widths). A direction `c` with `|c| < 1e-12` (a collinear triple, parallel edges) is skipped. The width along a candidate is `max_v(u . v) - min_v(u . v)` over the vertices in index order, `u = c / |c|`, each dot product by `v3.dot` (section 2). The thickness is the least candidate; a tie keeps the earlier (a strict `<`); the start is `1.0e300`. A direction that is not a face or edge-pair of the hull is still a direction: its width is at least the minimum, so the extra candidates do not change the minimum. The value depends on the vertices only, so a build may compute it once per collider. Validation (`colliders.md` section 1: at least 4 vertices, non-zero volume, at most `MAX_CONVEX_HULL_VERTICES = 32`) leaves at least one non-degenerate face direction. An implementation that visits only the faces and edge pairs of the hull agrees to within `1e-12` relative; the bits are those of this definition.

This replaces the static test `max_speed · h > radius` of section 6 as the definition of the count; the radius of that sentence is half the thickness of a sphere (ledger WG-6755, row S18).

```noema solver.tunnel
def collider.hw_width :: array(v3) -> v3 -> f64.
collider.hw_width(Vs, U) :=
    array.fold(solver.fmax, v3.dot(U, array.at(Vs, 0)), array.map(v3.dot(U), Vs))
    - array.fold(solver.fmin, v3.dot(U, array.at(Vs, 0)), array.map(v3.dot(U), Vs)).

def collider.hw_better :: f64 -> f64 -> f64.
collider.hw_better(Acc, W) := ( W < Acc -> W ; Acc ).

def collider.hw_candidate :: array(v3) -> f64 -> v3 -> f64.
collider.hw_candidate(Vs, Acc, C) :=
    L is solver.length(C),
    ( L < 0.000000000001 -> Acc ; collider.hw_better(Acc, collider.hw_width(Vs, v3.div(C, L))) ).

def collider.hw_face_dir :: array(v3) -> int -> v3.
collider.hw_face_dir(Vs, T) :=
    N is array.len(Vs),
    I is T / (N * N),
    J is (T / N) rem N,
    K is T rem N,
    ( I < J and J < K -> v3.cross(v3.sub(array.at(Vs, J), array.at(Vs, I)), v3.sub(array.at(Vs, K), array.at(Vs, I))) ; v3.zero ).

def collider.hw_edge_dir :: array(v3) -> int -> v3.
collider.hw_edge_dir(Vs, T) :=
    N is array.len(Vs),
    I is T / (N * N * N),
    J is (T / (N * N)) rem N,
    K is (T / N) rem N,
    L is T rem N,
    ( I < J and K < L and (I < K or (I == K and J < L))
      -> v3.cross(v3.sub(array.at(Vs, J), array.at(Vs, I)), v3.sub(array.at(Vs, L), array.at(Vs, K)))
      ; v3.zero ).

def collider.hw_faces :: array(v3) -> f64 -> f64.
collider.hw_faces(Vs, Start) :=
    array.fold(collider.hw_candidate(Vs), Start, array.tabulate(array.len(Vs) * array.len(Vs) * array.len(Vs), T, collider.hw_face_dir(Vs, T))).

def collider.hw_edges :: array(v3) -> f64 -> f64.
collider.hw_edges(Vs, Start) :=
    array.fold(collider.hw_candidate(Vs), Start, array.tabulate(array.len(Vs) * array.len(Vs) * array.len(Vs) * array.len(Vs), T, collider.hw_edge_dir(Vs, T))).

def collider.hull_thickness :: array(v3) -> f64.
collider.hull_thickness(Vs) := collider.hw_edges(Vs, collider.hw_faces(Vs, 1.0e300)).

def collider.min_of3 :: v3 -> f64.
collider.min_of3(V) := solver.fmin(solver.fmin(x(V), y(V)), z(V)).

def collider.edge_width :: array(vec2) -> int -> f64 -> int -> f64.
collider.edge_width(Vs, I, Acc, J) :=
    A is array.at(Vs, I),
    B is array.at(Vs, (I + 1) rem array.len(Vs)),
    Ex is x(B) - x(A),
    Ey is y(B) - y(A),
    L is f64.sqrt((Ex * Ex) + (Ey * Ey)),
    solver.fmax(Acc, ((Ex * (y(array.at(Vs, J)) - y(A))) - (Ey * (x(array.at(Vs, J)) - x(A)))) / L).

def collider.width_over :: array(vec2) -> int -> f64.
collider.width_over(Vs, I) := array.fold(collider.edge_width(Vs, I), 0.0, array.range(0, array.len(Vs))).

def collider.min_width_step :: array(vec2) -> f64 -> int -> f64.
collider.min_width_step(Vs, Acc, I) := solver.fmin(Acc, collider.width_over(Vs, I)).

def collider.polygon_width :: array(vec2) -> f64.
collider.polygon_width(Vs) := array.fold(collider.min_width_step(Vs), collider.width_over(Vs, 0), array.range(1, array.len(Vs))).

def collider.thickness :: collider_shape -> option(f64).
collider.thickness(Sh) :=
    case(Sh, [ Sphere(R) => Some(2.0 * R),
               Capsule(_, _, R) => Some(2.0 * R),
               Box(H) => Some(2.0 * collider.min_of3(H)),
               Cylinder(R, Hh) => Some(solver.fmin(2.0 * R, 2.0 * Hh)),
               Prism(Vs, Y0, Y1) => Some(solver.fmin(Y1 - Y0, collider.polygon_width(Vs))),
               Ellipsoid(Rd) => Some(2.0 * collider.min_of3(Rd)),
               ConvexHull(Vs) => Some(collider.hull_thickness(Vs)),
               Plane(_, _) => None(),
               Heightfield(_, _, _, _) => None() ]).

def solver.min_thickness :: option(f64) -> option(f64) -> option(f64).
solver.min_thickness(Acc, X) :=
    case(X, [ None() => Acc,
              Some(V) => case(Acc, [ None() => Some(V), Some(A) => Some(solver.fmin(A, V)) ]) ]).

def solver.follows_rigid :: collider_state -> int -> bool.
solver.follows_rigid(Cs, I) := case(follows(Cs), [ Fixed() => false, Particle(_) => false, Rigid(B) => B == I ]).

def solver.collider_thickness :: sim_state -> int -> int -> option(f64).
solver.collider_thickness(S, I, C) :=
    Cs is array.at(colliders(S), C),
    ( collider.is_solid(Cs) and solver.follows_rigid(Cs, I) -> collider.thickness(shape(Cs)) ; None() ).

def solver.rigid_thickness :: sim_state -> int -> option(f64).
solver.rigid_thickness(S, I) :=
    array.fold(solver.min_thickness, None(), array.map(solver.collider_thickness(S, I), array.range(0, array.len(colliders(S))))).

def solver.exceeds :: f64 -> f64 -> option(f64) -> int.
solver.exceeds(H, Speed, Th) := case(Th, [ None() => 0, Some(T) => ( (Speed * H) > T -> 1 ; 0 ) ]).

def solver.rigid_risk :: sim_state -> f64 -> int -> int.
solver.rigid_risk(S, H, I) := solver.exceeds(H, solver.length(velocity(array.at(rigids(S), I))), solver.rigid_thickness(S, I)).

def solver.particle_risk :: sim_state -> f64 -> int -> int.
solver.particle_risk(S, H, I) :=
    P is array.at(particles(S), I),
    solver.exceeds(H, solver.length(velocity(P)), Some(2.0 * radius(P))).

def solver.int_add :: int -> int -> int.
solver.int_add(A, B) := A + B.

def solver.tunnel_risk_added :: sim_state -> f64 -> u64.
solver.tunnel_risk_added(S, H) :=
    array.fold(solver.int_add, 0, array.tabulate(array.len(rigids(S)), I, solver.rigid_risk(S, H, I)))
    + array.fold(solver.int_add, 0, array.tabulate(array.len(particles(S)), I, solver.particle_risk(S, H, I))).

def solver.tunnel_counted :: sim_state -> f64 -> sim_state.
solver.tunnel_counted(S, H) := sim_state.with_diagnostics(S, diagnostics.add(diagnostics(S), 0, solver.tunnel_risk_added(S, H), 0, 0, 0)).
```

## 10. Errors raised by the step

- `err:sim.nonfinite_state` when any position, velocity, multiplier, orientation component or quaternion norm is NaN or
  infinite after a substep. The step returns the error; the caller's state is untouched.
- `err:sim.limit_exceeded` if a limit of `sim-state.md` §8 is exceeded during the step (for example the event count).
- Input validation errors are returned before any state change of the step (`errors.md`).

## 12. `sim_step` as definitions (WG-6755)

This section restates, as blocks, the pieces of the step that sections 1 to 5, `colliders.md`, `forces-fields.md`, `models.md` and `constraints.md` state, and composes them into `solver.sim_step`. The per-body parameters come from the body table of ADR-1165, read only through `body.motion`, `body.gravity_scale`, `body.linear_damping`, `body.angular_damping`, `body.drag_area` and `body.mass` (the table is the first argument of every block that reads one). Readings the text leaves open are rows of ledger WG-6755; every piece the text did not state is a row or an answered question in that ledger. The notation is that of section 2.

### 12.1 Updating a state

A state is a record of 17 fields; each updater below replaces the fields it names and keeps the others.

```noema solver.updates
def sim_config.with_force_fields :: sim_config -> array(force_field) -> sim_config.
sim_config.with_force_fields(C, V) :=
    SimConfig(step_rate(C), substeps(C), solver_iterations(C), max_speed(C), V, displacement_fields(C), self_collide_joints(C)).

def sim_state.with_config :: sim_state -> sim_config -> sim_state.
sim_state.with_config(S, V) :=
    SimState(V, step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_step :: sim_state -> u64 -> sim_state.
sim_state.with_step(S, V) :=
    SimState(config(S), V, particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_particles :: sim_state -> array(particle_state) -> sim_state.
sim_state.with_particles(S, V) :=
    SimState(config(S), step(S), V, rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_rigids :: sim_state -> array(rigid_state) -> sim_state.
sim_state.with_rigids(S, V) :=
    SimState(config(S), step(S), particles(S), V, constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_constraints :: sim_state -> array(constraint_state) -> sim_state.
sim_state.with_constraints(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), V, colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_anchor_targets :: sim_state -> array(v3) -> sim_state.
sim_state.with_anchor_targets(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), V, anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_driver_targets :: sim_state -> map(body_ref, v3) -> sim_state.
sim_state.with_driver_targets(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), V, trigger_overlaps(S), fields(S), applied(S), diagnostics(S)).

def sim_state.with_trigger_overlaps :: sim_state -> array(pair(u32, body_ref)) -> sim_state.
sim_state.with_trigger_overlaps(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), V, fields(S), applied(S), diagnostics(S)).

def sim_state.with_fields :: sim_state -> array(field_state) -> sim_state.
sim_state.with_fields(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), V, applied(S), diagnostics(S)).

def sim_state.with_applied :: sim_state -> array(applied_force) -> sim_state.
sim_state.with_applied(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), V, diagnostics(S)).

def sim_state.with_diagnostics :: sim_state -> diagnostics -> sim_state.
sim_state.with_diagnostics(S, V) :=
    SimState(config(S), step(S), particles(S), rigids(S), constraints(S), colliders(S), tick_accounted(S), bodies(S), collider_ids(S), anchor_ids(S), anchor_targets(S), anchor_rest(S), driver_targets(S), trigger_overlaps(S), fields(S), applied(S), V).

def particle_state.with_motion :: particle_state -> v3 -> v3 -> particle_state.
particle_state.with_motion(P, X, V) := ParticleState(X, V, inv_mass(P), radius(P)).

def rigid_state.with_pose :: rigid_state -> v3 -> quat -> rigid_state.
rigid_state.with_pose(R, X, Q) := RigidState(X, Q, velocity(R), angular_velocity(R), inv_mass(R), inv_inertia_body(R)).

def rigid_state.with_velocities :: rigid_state -> v3 -> v3 -> rigid_state.
rigid_state.with_velocities(R, V, W) := RigidState(position(R), orientation(R), V, W, inv_mass(R), inv_inertia_body(R)).

def constraint_state.with_lambda :: constraint_state -> f64 -> constraint_state.
constraint_state.with_lambda(C, L) := ConstraintState(kind(C), break_force(C), alive(C), L, max_force(C), rest_difference(C)).

def constraint_state.with_max_force :: constraint_state -> f64 -> constraint_state.
constraint_state.with_max_force(C, F) := ConstraintState(kind(C), break_force(C), alive(C), lambda(C), F, rest_difference(C)).

def constraint_state.with_alive :: constraint_state -> bool -> constraint_state.
constraint_state.with_alive(C, A) := ConstraintState(kind(C), break_force(C), A, lambda(C), max_force(C), rest_difference(C)).

def field_state.with_vegetation :: field_state -> array(vec2) -> array(vec2) -> field_state.
field_state.with_vegetation(F, D, V) := FieldState(D, V, eta(F), eta_v(F)).

def field_state.with_water :: field_state -> array(f64) -> array(f64) -> field_state.
field_state.with_water(F, E, EV) := FieldState(d(F), v(F), E, EV).

def diagnostics.add :: diagnostics -> u64 -> u64 -> u64 -> u64 -> u64 -> diagnostics.
diagnostics.add(D, Clamps, Tunnel, Breaks, Clipped, Degenerate) :=
    Diagnostics(speed_clamps(D) + Clamps, tunnel_risk(D) + Tunnel, constraint_breaks(D) + Breaks, penetration_clipped(D) + Clipped, degenerate_projections(D) + Degenerate).
```

### 12.2 The body table

Every read of a per-body parameter goes through one of these definitions, so the argument of the accessor is stated once. The accessors are those of ADR-1165 (`physics/commands.md`, block `sim.body_table`): `body.<name>(Table, I)` with `I` the integer index of the entry in the table, found from the `BodyRef` by `body.index(Table, B)` (ledger WG-6755, row S1). A particle has no authored mass (ADR-1166): `body.mass` is `None` for it, so `solver.rigid_mass` reads the mass of a rigid body only (a rigid body always has one, `BodyParams::mass` is `Some` for it; `solver.rigid_mass` of a body without a mass reads `0.0`, a value that no rigid caller reads), and the formulas of a particle that the specification states in `m` are restated in `inv_mass` in section 12.6b.

```noema solver.body_params
def solver.rigid_mass :: body_table -> body_ref -> f64.
solver.rigid_mass(T, B) := case(body.mass(T, body.index(T, B)), [ Some(M) => M, None() => 0.0 ]).

def solver.gravity_scale_of :: body_table -> body_ref -> f64.
solver.gravity_scale_of(T, B) := body.gravity_scale(T, body.index(T, B)).

def solver.linear_damping_of :: body_table -> body_ref -> f64.
solver.linear_damping_of(T, B) := body.linear_damping(T, body.index(T, B)).

def solver.angular_damping_of :: body_table -> body_ref -> f64.
solver.angular_damping_of(T, B) := body.angular_damping(T, body.index(T, B)).

def solver.drag_area_of :: body_table -> body_ref -> f64.
solver.drag_area_of(T, B) := body.drag_area(T, body.index(T, B)).

def solver.is_kinematic :: body_table -> body_ref -> bool.
solver.is_kinematic(T, B) := case(body.motion(T, body.index(T, B)), [ Kinematic() => true, Dynamic() => false, Static() => false ]).
```

### 12.3 Step 1: applying the inputs

`SimInput`s are applied in list order (section 1 step 1), each to the state the one before left. `ApplyForce` appends an `AppliedForce` with the given step count at the end of `applied` (ledger WG-6755, row S2). `ApplyImpulse` adds `impulse / m` to the linear velocity and, for a rigid body with `at` given, adds `inv_inertia_world · (r × impulse)` to the angular velocity, with `r = at − position` (row S3). The inverse inertia in world space is `R · diag(inv_inertia_body) · Rᵀ` (`bodies.md` section 3.2), applied as the rotation of the quaternion of `orientation` of `geometry/vectors-transform.md` (`quat.rotate`), the diagonal, and the rotation by the conjugate, in that order (row S4). `SetColliderTarget` places the body of the collider at `transform ∘ local⁻¹` (`sim-state.md` section 4.2 step 4), a rotation `q_t ⊗ conj(q_l)` and a translation `x_t + R_t · (−(conj(q_l) · t_l))` for unit-scale placements (`colliders.md` section 1, placement scale; row S5). `FieldPoke` adds `amount` to `eta[iz · nx + ix]` (`forces-fields.md` sections 5.2 and 7).

```noema solver.inputs
def solver.no_applied :: array(applied_force).
solver.no_applied := array.empty().

def solver.inv_inertia_apply :: quat -> v3 -> v3 -> v3.
solver.inv_inertia_apply(Q, Inv, V) :=
    L is quat.rotate(quat.conj(Q), V),
    quat.rotate(Q, v3.make(x(Inv) * x(L), y(Inv) * y(L), z(Inv) * z(L))).

def solver.rigid_impulse :: rigid_state -> v3 -> option(v3) -> f64 -> rigid_state.
solver.rigid_impulse(R, J, At, M) :=
    V is v3.add(velocity(R), v3.div(J, M)),
    W is case(At, [ None() => angular_velocity(R),
                    Some(P) => v3.add(angular_velocity(R), solver.inv_inertia_apply(orientation(R), inv_inertia_body(R), v3.cross(v3.sub(P, position(R)), J))) ]),
    rigid_state.with_velocities(R, V, W).

def solver.apply_impulse :: body_table -> sim_state -> body_ref -> v3 -> option(v3) -> sim_state.
solver.apply_impulse(T, S, B, J, At) :=
    case(B, [ Rigid(I) => sim_state.with_rigids(S, array.set(rigids(S), I, solver.rigid_impulse(array.at(rigids(S), I), J, At, solver.rigid_mass(T, B)))),
              Particle(I) => sim_state.with_particles(S, array.set(particles(S), I,
                  particle_state.with_motion(array.at(particles(S), I), position(array.at(particles(S), I)),
                                             solver.particle_impulse_velocity(array.at(particles(S), I), J)))) ]).

def solver.body_pose_from_collider :: transform -> transform -> pair(v3, quat).
solver.body_pose_from_collider(Target, Local) :=
    ( v3.add(translation(Target), quat.rotate(rotation(Target), v3.neg(quat.rotate(quat.conj(rotation(Local)), translation(Local))))),
      quat.mul(rotation(Target), quat.conj(rotation(Local))) ).

def solver.set_collider_target :: sim_state -> u32 -> transform -> sim_state.
solver.set_collider_target(S, C, Tr) :=
    Cs is array.at(colliders(S), C),
    case(follows(Cs), [ Rigid(B) => sim_state.with_rigids(S, array.set(rigids(S), B,
                            rigid_state.with_pose(array.at(rigids(S), B), fst(solver.body_pose_from_collider(Tr, local(Cs))), snd(solver.body_pose_from_collider(Tr, local(Cs)))))),
                        Fixed() => S,
                        Particle(_) => S ]).

def solver.poke_cell :: sim_state -> u32 -> array(u32) -> int.
solver.poke_cell(S, Fi, Cell) :=
    array.at(Cell, 1) * array.at(dims(array.at(displacement_fields(config(S)), Fi)), 0) + array.at(Cell, 0).

def solver.poke_field :: sim_state -> u32 -> array(u32) -> f64 -> sim_state.
solver.poke_field(S, Fi, Cell, Amount) :=
    F is array.at(fields(S), Fi),
    I is solver.poke_cell(S, Fi, Cell),
    sim_state.with_fields(S, array.set(fields(S), Fi,
        field_state.with_water(F, array.set(eta(F), I, array.at(eta(F), I) + Amount), eta_v(F)))).

def solver.apply_input :: body_table -> sim_state -> sim_input -> sim_state.
solver.apply_input(T, S, I) :=
    case(I, [ ApplyForce(B, F, N) => sim_state.with_applied(S, array.push(applied(S), AppliedForce(B, F, N))),
              ApplyImpulse(B, J, At) => solver.apply_impulse(T, S, B, J, At),
              SetColliderTarget(C, Tr) => solver.set_collider_target(S, C, Tr),
              SetAnchorTarget(K, P) => sim_state.with_anchor_targets(S, array.set(anchor_targets(S), K, P)),
              SetDriverTarget(B, P) => sim_state.with_driver_targets(S, map.insert(driver_targets(S), B, P)),
              SetForceFields(Fs) => sim_state.with_config(S, sim_config.with_force_fields(config(S), Fs)),
              FieldPoke(Fi, Cell, Amount) => solver.poke_field(S, Fi, Cell, Amount),
              ReleaseForces() => sim_state.with_applied(S, solver.no_applied),
              ReleaseAnchor(K) => sim_state.with_anchor_targets(S, array.set(anchor_targets(S), K, array.at(anchor_rest(S), K))) ]).

def solver.apply_inputs :: body_table -> sim_state -> array(sim_input) -> sim_state.
solver.apply_inputs(T, S, Inputs) := array.fold(solver.apply_input(T), S, Inputs).
```

### 12.4 Step 2: refreshing the drivers

After the inputs, a `Kinematic` rigid body and a `Driven` root take the velocity of their pose change over `step_time` (section 1 step 2, `bodies.md` sections 3.2 and 3.4). `Old` is the state before the inputs of the step, `New` the state after them. A rigid body is `Kinematic` when the body table says so. A particle is a `Driven` root when `driver_targets` has an entry for it (the entry is absent before the first `SetDriverTarget`, `sim-state.md` section 2); it takes the position of the target. A pose that did not change (every component of position and orientation equal) has velocity zero, which is the text's "zero when unchanged" and "in a step without an input both are zero" (ledger WG-6755, row S6).

```noema solver.drivers
def solver.rref :: u32 -> body_ref.
solver.rref(I) := Rigid(I).

def solver.pref :: u32 -> body_ref.
solver.pref(I) := Particle(I).

def solver.v3_same :: v3 -> v3 -> bool.
solver.v3_same(A, B) := x(A) == x(B) and y(A) == y(B) and z(A) == z(B).

def solver.quat_same :: quat -> quat -> bool.
solver.quat_same(A, B) := quat.x(A) == quat.x(B) and quat.y(A) == quat.y(B) and quat.z(A) == quat.z(B) and quat.w(A) == quat.w(B).

def solver.step_time_of :: sim_state -> f64.
solver.step_time_of(S) := units.step_time(step_rate(config(S))).

def solver.h_of :: sim_state -> f64.
solver.h_of(S) := units.substep_length(step_rate(config(S)), substeps(config(S))).

def solver.refresh_rigid :: body_table -> f64 -> int -> rigid_state -> rigid_state -> rigid_state.
solver.refresh_rigid(T, St, I, Old, New) :=
    ( solver.is_kinematic(T, solver.rref(I))
      -> ( solver.v3_same(position(Old), position(New)) and solver.quat_same(orientation(Old), orientation(New))
           -> rigid_state.with_velocities(New, v3.zero, v3.zero)
           ; rigid_state.with_velocities(New,
                 bodies.kinematic_velocity(position(New), position(Old), St),
                 bodies.kinematic_angular_velocity(orientation(New), orientation(Old), St)) )
      ; New ).

def solver.refresh_particle :: body_table -> sim_state -> f64 -> int -> particle_state -> particle_state -> particle_state.
solver.refresh_particle(T, New, St, I, Old, Cur) :=
    case(map.find(driver_targets(New), solver.pref(I)),
         [ None() => Cur
         , Some(Target) => ( body.driven(T, body.index(T, solver.pref(I)))
             -> particle_state.with_motion(Cur, Target,
                    ( solver.v3_same(position(Old), Target) -> v3.zero
                    ; bodies.kinematic_velocity(Target, position(Old), St) ))
             ; Cur ) ]).

def solver.refresh_drivers :: body_table -> sim_state -> sim_state -> sim_state.
solver.refresh_drivers(T, Old, New) :=
    St is solver.step_time_of(New),
    sim_state.with_particles(
        sim_state.with_rigids(New, array.tabulate(array.len(rigids(New)), I,
            solver.refresh_rigid(T, St, I, array.at(rigids(Old), I), array.at(rigids(New), I)))),
        array.tabulate(array.len(particles(New)), I,
            solver.refresh_particle(T, New, St, I, array.at(particles(Old), I), array.at(particles(New), I)))).
```

### 12.5 Numeric helpers

`solver.fmax` and `solver.fmin` are the exact comparisons on finite `f64` (section 5.1: "`max` is the exact comparison on finite `f64`"): a tie returns the first operand (ledger WG-6755, row S7). `solver.sum_chain` is `fixed_tree_reduce` of ADR-1056 for at most `CHUNK_LEN = 1024` items: the items summed left to right, the first item the start of the sum, so an empty array is outside its domain. `solver.length` is `f64.sqrt(v3.dot(V, V))` of section 2 step 10.

```noema solver.numeric
def solver.fmax :: f64 -> f64 -> f64.
solver.fmax(A, B) := ( A < B -> B ; A ).

def solver.fmin :: f64 -> f64 -> f64.
solver.fmin(A, B) := ( B < A -> B ; A ).

def solver.fadd :: f64 -> f64 -> f64.
solver.fadd(A, B) := A + B.

def solver.sum_chain :: array(f64) -> f64.
solver.sum_chain(A) :=
    array.fold(solver.fadd, array.at(A, 0), array.tabulate(array.len(A) - 1, I, array.at(A, I + 1))).

def solver.length :: v3 -> f64.
solver.length(V) := f64.sqrt(v3.dot(V, V)).

def solver.fabs :: f64 -> f64.
solver.fabs(A) := ( A < 0.0 -> 0.0 - A ; A ).
```

### 12.6 Step 5 substep: forces and the velocity update

Section 2 steps 1 and 2. The force on a dynamic entity (`inv_mass > 0.0`) is the sum of the applied forces of the step on its body, in the order of `applied`, then the fields in list order (`forces-fields.md` section 8); the acceleration is `F / m` with `m` the mass of the body table (ADR-1165), the velocity update `v + h · a`. Torque is zero for forces (section 2 step 1), so the angular velocity is unchanged by this step. A kinematic, static, driven or pinned entity (`inv_mass = 0.0`) receives no field force (`forces-fields.md` section 4).

```noema solver.forces
def solver.applied_for :: body_ref -> applied_force -> bool.
solver.applied_for(B, A) := body(A) == B.

def solver.applied_vector :: applied_force -> v3.
solver.applied_vector(A) := force(A).

def solver.applied_sum :: sim_state -> body_ref -> v3.
solver.applied_sum(S, B) :=
    array.fold(v3.add, v3.zero, array.map(solver.applied_vector, array.filter(solver.applied_for(B), applied(S)))).

def solver.total_force :: body_table -> sim_state -> body_ref -> f64 -> v3 -> v3 -> f64 -> f64 -> v3.
solver.total_force(T, S, B, M, X, V, Area, Tm) :=
    forces.accumulate(solver.applied_sum(S, B),
        array.map(forces.field_force(M, solver.gravity_scale_of(T, B), Area, X, V, Tm), force_fields(config(S)))).

def solver.particle_forced :: body_table -> sim_state -> f64 -> f64 -> int -> particle_state -> particle_state.
solver.particle_forced(T, S, H, Tm, I, P) :=
    ( inv_mass(P) > 0.0
      -> particle_state.with_motion(P, position(P),
             solver.velocity_update(velocity(P), solver.particle_acceleration(T, S, I, P, Tm), H))
      ; P ).

def solver.rigid_forced :: body_table -> sim_state -> f64 -> f64 -> int -> rigid_state -> rigid_state.
solver.rigid_forced(T, S, H, Tm, I, R) :=
    ( inv_mass(R) > 0.0
      -> rigid_state.with_velocities(R,
             solver.velocity_update(velocity(R),
                 solver.acceleration(solver.total_force(T, S, solver.rref(I), solver.rigid_mass(T, solver.rref(I)), position(R), velocity(R), solver.drag_area_of(T, solver.rref(I)), Tm),
                                     solver.rigid_mass(T, solver.rref(I))), H),
             angular_velocity(R))
      ; R ).

def solver.forced_state :: body_table -> sim_state -> f64 -> f64 -> sim_state.
solver.forced_state(T, S, H, Tm) :=
    sim_state.with_particles(
        sim_state.with_rigids(S, array.tabulate(array.len(rigids(S)), I, solver.rigid_forced(T, S, H, Tm, I, array.at(rigids(S), I)))),
        array.tabulate(array.len(particles(S)), I, solver.particle_forced(T, S, H, Tm, I, array.at(particles(S), I)))).
```

### 12.6b The particle formulas in `inv_mass`

Section 2 states step 1 as `a_p = F_p / m_p`, gravity as `F = m · g · gravity_scale`, the drag of step 3 as a division by `1 + h · c / m`, and `ApplyImpulse` as `impulse / m` (`sim-state.md` section 3). A particle has no authored mass (ADR-1166: `body.mass` is `None`; the authored quantity is `inv_mass`), so for a particle the four are stated in `inv_mass` (ADR-1167 follow-up, REQ-PHY-082):

- the acceleration is `a = F · inv_mass` for the applied forces and the field forces of every field but gravity, and gravity enters directly as the acceleration `g · gravity_scale` (no mass multiplies it, so it does not depend on `inv_mass`); the contributions are added to `a`, starting from the applied forces times `inv_mass`, in the order of the field list (the order of `forces-fields.md` section 8);
- the drag divisor of a `LinearDrag { c }` field is `1 + (h · c) · inv_mass`;
- an impulse changes the velocity by `impulse · inv_mass`.

`F · inv_mass` is `v3.scale(F, inv_mass)`, each component one multiplication. The rigid-body path reads the authored mass (`solver.rigid_mass`). The step skips a particle with `inv_mass = 0.0` before any of these (section 2), so a pinned particle is unchanged by force, drag and impulse alike; an impulse on it is refused earlier (`body_not_dynamic`).

```noema solver.particle_mass
def forces.field_accel :: f64 -> f64 -> f64 -> v3 -> v3 -> f64 -> force_field -> v3.
forces.field_accel(InvM, Sc, A, P, V, Tm, F) :=
    case(F, [ Gravity(G) => v3.scale(G, Sc),
              Wind(W) => v3.scale(forces.wind_force(W, A, P, V, Tm), InvM),
              LinearDrag(_) => v3.zero ]).

def solver.particle_acceleration :: body_table -> sim_state -> int -> particle_state -> f64 -> v3.
solver.particle_acceleration(T, S, I, P, Tm) :=
    array.fold(v3.add, v3.scale(solver.applied_sum(S, solver.pref(I)), inv_mass(P)),
        array.map(forces.field_accel(inv_mass(P), solver.gravity_scale_of(T, solver.pref(I)), forces.particle_area(radius(P)), position(P), velocity(P), Tm), force_fields(config(S)))).

def solver.particle_drag_damped :: v3 -> f64 -> f64 -> particle_state -> v3.
solver.particle_drag_damped(V, H, C, P) := v3.div(V, 1.0 + ((H * C) * inv_mass(P))).

def solver.particle_impulse_velocity :: particle_state -> v3 -> v3.
solver.particle_impulse_velocity(P, J) := v3.add(velocity(P), v3.scale(J, inv_mass(P))).
```

### 12.7 Step 5 substep: damping and prediction

Section 2 steps 3 and 4 for dynamic entities. The implicit damping divides the velocity by `1 + h · rate` (`solver.damped`), then once per `LinearDrag` field, in list order, by `1 + h · c / m` (`solver.drag_damped`). The prediction stores `x_prev` and `q_prev`, the values before it; `solver.predicted_state` returns the state with the predicted poses, and the two previous-value arrays are `solver.positions_of` and `solver.orientations_of` of the state before the prediction.

```noema solver.predict
def solver.drag_coefficients :: sim_state -> array(f64).
solver.drag_coefficients(S) :=
    array.map(solver.drag_of, array.filter(solver.is_linear_drag, force_fields(config(S)))).

def solver.is_linear_drag :: force_field -> bool.
solver.is_linear_drag(F) := case(F, [ Gravity(_) => false, Wind(_) => false, LinearDrag(_) => true ]).

def solver.drag_of :: force_field -> f64.
solver.drag_of(F) := case(F, [ Gravity(_) => 0.0, Wind(_) => 0.0, LinearDrag(C) => C ]).

def solver.drag_step :: f64 -> f64 -> v3 -> f64 -> v3.
solver.drag_step(H, M, V, C) := solver.drag_damped(V, H, C, M).

def solver.particle_drag_step :: f64 -> particle_state -> v3 -> f64 -> v3.
solver.particle_drag_step(H, P, V, C) := solver.particle_drag_damped(V, H, C, P).

def solver.damped_linear :: body_table -> sim_state -> f64 -> body_ref -> v3 -> v3.
solver.damped_linear(T, S, H, B, V) :=
    array.fold(solver.drag_step(H, solver.rigid_mass(T, B)),
               solver.damped(V, H, solver.linear_damping_of(T, B)),
               solver.drag_coefficients(S)).

def solver.particle_damped_velocity :: body_table -> sim_state -> f64 -> int -> particle_state -> v3.
solver.particle_damped_velocity(T, S, H, I, P) :=
    array.fold(solver.particle_drag_step(H, P),
               solver.damped(velocity(P), H, solver.linear_damping_of(T, solver.pref(I))),
               solver.drag_coefficients(S)).

def solver.particle_damped :: body_table -> sim_state -> f64 -> int -> particle_state -> particle_state.
solver.particle_damped(T, S, H, I, P) :=
    ( inv_mass(P) > 0.0
      -> particle_state.with_motion(P, position(P), solver.particle_damped_velocity(T, S, H, I, P))
      ; P ).

def solver.rigid_damped :: body_table -> sim_state -> f64 -> int -> rigid_state -> rigid_state.
solver.rigid_damped(T, S, H, I, R) :=
    ( inv_mass(R) > 0.0
      -> rigid_state.with_velocities(R, solver.damped_linear(T, S, H, solver.rref(I), velocity(R)),
                                     solver.damped(angular_velocity(R), H, solver.angular_damping_of(T, solver.rref(I))))
      ; R ).

def solver.damped_state :: body_table -> sim_state -> f64 -> sim_state.
solver.damped_state(T, S, H) :=
    sim_state.with_particles(
        sim_state.with_rigids(S, array.tabulate(array.len(rigids(S)), I, solver.rigid_damped(T, S, H, I, array.at(rigids(S), I)))),
        array.tabulate(array.len(particles(S)), I, solver.particle_damped(T, S, H, I, array.at(particles(S), I)))).

def solver.particle_predicted :: f64 -> particle_state -> particle_state.
solver.particle_predicted(H, P) :=
    ( inv_mass(P) > 0.0 -> particle_state.with_motion(P, solver.predict_position(position(P), velocity(P), H), velocity(P)) ; P ).

def solver.rigid_predicted :: f64 -> rigid_state -> rigid_state.
solver.rigid_predicted(H, R) :=
    ( inv_mass(R) > 0.0
      -> rigid_state.with_pose(R, solver.predict_position(position(R), velocity(R), H),
                               solver.predict_orientation(orientation(R), angular_velocity(R), H))
      ; R ).

def solver.predicted_state :: sim_state -> f64 -> sim_state.
solver.predicted_state(S, H) :=
    sim_state.with_particles(sim_state.with_rigids(S, array.map(solver.rigid_predicted(H), rigids(S))),
                             array.map(solver.particle_predicted(H), particles(S))).

def solver.particle_position :: particle_state -> v3.
solver.particle_position(P) := position(P).

def solver.rigid_position :: rigid_state -> v3.
solver.rigid_position(R) := position(R).

def solver.rigid_orientation :: rigid_state -> quat.
solver.rigid_orientation(R) := orientation(R).
```

### 12.8 Step 5 substep: the fields (section 2 step 2b)

Water source terms first (`models.md` section 8), then one update per displacement field in list order, once per substep (`forces-fields.md` sections 6 and 7). The source term of a `Solid` collider whose owner is a `Kinematic` or `Dynamic` body (any body but a static one: a collider that follows no body has a static owner): for every water field, when the world box of the collider reaches below the surface `eta` of the cell that contains the body's centre (position of the rigid body or particle; the index `floor((x − origin) / cell_size)` per axis, clamped to the grid), `eta += h · κ · max(0, v_y)` with `κ = 1.0` for every cell whose centre lies inside the XZ extent of that box, boundaries included. A body with several colliders applies the term once per collider, in collider index order, each box that of its collider (ledger WG-6755, row S8).

```noema solver.fields
def solver.is_static :: body_table -> body_ref -> bool.
solver.is_static(T, B) := case(body.motion(T, body.index(T, B)), [ Static() => true, Dynamic() => false, Kinematic() => false ]).

def solver.clamp_index :: int -> int -> int.
solver.clamp_index(I, N) := ( I < 0 -> 0 ; I >= N -> N - 1 ; I ).

def solver.cell_x :: displacement_field_spec -> int -> f64.
solver.cell_x(Spec, Ix) := x(origin(Spec)) + ((f64.from_int(Ix) + 0.5) * cell_size(Spec)).

def solver.cell_z :: displacement_field_spec -> int -> f64.
solver.cell_z(Spec, Iz) := y(origin(Spec)) + ((f64.from_int(Iz) + 0.5) * cell_size(Spec)).

def solver.cell_under :: displacement_field_spec -> v3 -> int.
solver.cell_under(Spec, P) :=
    Nx is array.at(dims(Spec), 0),
    Nz is array.at(dims(Spec), 1),
    (solver.clamp_index(math.floor_to_i64((z(P) - y(origin(Spec))) / cell_size(Spec)), Nz) * Nx)
      + solver.clamp_index(math.floor_to_i64((x(P) - x(origin(Spec))) / cell_size(Spec)), Nx).

def solver.cell_in_box :: displacement_field_spec -> pair(v3, v3) -> int -> bool.
solver.cell_in_box(Spec, B, K) :=
    Cx is solver.cell_x(Spec, K rem array.at(dims(Spec), 0)),
    Cz is solver.cell_z(Spec, K / array.at(dims(Spec), 0)),
    x(fst(B)) =< Cx and Cx =< x(snd(B)) and z(fst(B)) =< Cz and Cz =< z(snd(B)).

def solver.water_source_field :: f64 -> pair(v3, v3) -> v3 -> f64 -> displacement_field_spec -> field_state -> field_state.
solver.water_source_field(H, B, Centre, Vy, Spec, F) :=
    case(kind(Spec), [
        Vegetation(_) => F,
        Water(_) =>
            ( y(fst(B)) < array.at(eta(F), solver.cell_under(Spec, Centre))
              -> field_state.with_water(F, array.tabulate(array.len(eta(F)), K,
                     ( solver.cell_in_box(Spec, B, K) -> array.at(eta(F), K) + ((H * 1.0) * solver.fmax(0.0, Vy)) ; array.at(eta(F), K) )), eta_v(F))
              ; F ) ]).

def solver.collider_motion :: sim_state -> u32 -> option(pair(v3, v3)).
solver.collider_motion(S, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => None(),
        Rigid(B) => Some(pair(position(array.at(rigids(S), B)), velocity(array.at(rigids(S), B)))),
        Particle(I) => Some(pair(position(array.at(particles(S), I)), velocity(array.at(particles(S), I)))) ]).

def solver.collider_static :: body_table -> sim_state -> u32 -> bool.
solver.collider_static(T, S, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => true, Rigid(B) => solver.is_static(T, solver.rref(B)), Particle(I) => solver.is_static(T, solver.pref(I)) ]).

def solver.water_source_one :: body_table -> f64 -> sim_state -> int -> sim_state.
solver.water_source_one(T, H, S, C) :=
    ( collider.is_solid(array.at(colliders(S), C)) and (\+ solver.collider_static(T, S, C))
      -> case(collider.box_of(S, 0.0, C), [ None() => S,
             Some(B) => case(solver.collider_motion(S, C), [ None() => S,
                 Some(M) => sim_state.with_fields(S, array.tabulate(array.len(fields(S)), I,
                     solver.water_source_field(H, B, fst(M), y(snd(M)), array.at(displacement_fields(config(S)), I), array.at(fields(S), I)))) ]) ])
      ; S ).

def solver.fst_vec2 :: pair(vec2, vec2) -> vec2.
solver.fst_vec2(P) := fst(P).

def solver.snd_vec2 :: pair(vec2, vec2) -> vec2.
solver.snd_vec2(P) := snd(P).

def solver.fst_f64 :: pair(f64, f64) -> f64.
solver.fst_f64(P) := fst(P).

def solver.snd_f64 :: pair(f64, f64) -> f64.
solver.snd_f64(P) := snd(P).

def solver.vegetation_cell_of :: sim_state -> f64 -> f64 -> displacement_field_spec -> vegetation_params -> array(pair(v3, v3)) -> field_state -> int -> pair(vec2, vec2).
solver.vegetation_cell_of(S, H, Tm, Spec, Pr, Boxes, F, K) :=
    Cx is solver.cell_x(Spec, K rem array.at(dims(Spec), 0)),
    Cz is solver.cell_z(Spec, K / array.at(dims(Spec), 0)),
    forces.vegetation_cell(Pr, H, array.at(d(F), K), array.at(v(F), K),
        forces.wind_xz(force_fields(config(S)), v3.make(Cx, 0.0, Cz), Tm), forces.push_sum(Pr, Cx, Cz, Boxes)).

def solver.water_cell_of :: water_params -> f64 -> displacement_field_spec -> field_state -> int -> pair(f64, f64).
solver.water_cell_of(Pr, H, Spec, F, K) :=
    Nx is array.at(dims(Spec), 0),
    Nz is array.at(dims(Spec), 1),
    Ix is K rem Nx,
    Iz is K / Nx,
    forces.water_cell(Pr, H, cell_size(Spec),
        forces.eta_at(eta(F), Nx, Nz, Ix - 1, Iz, Ix, Iz), forces.eta_at(eta(F), Nx, Nz, Ix + 1, Iz, Ix, Iz),
        forces.eta_at(eta(F), Nx, Nz, Ix, Iz - 1, Ix, Iz), forces.eta_at(eta(F), Nx, Nz, Ix, Iz + 1, Ix, Iz),
        array.at(eta(F), K), array.at(eta_v(F), K)).

def solver.field_one :: sim_state -> f64 -> f64 -> int -> field_state -> field_state.
solver.field_one(S, H, Tm, I, F) :=
    Spec is array.at(displacement_fields(config(S)), I),
    N is array.at(dims(Spec), 0) * array.at(dims(Spec), 1),
    case(kind(Spec), [
        Vegetation(Pr) =>
            ( Cells is array.tabulate(N, K, solver.vegetation_cell_of(S, H, Tm, Spec, Pr, collider.solid_boxes(S, blade_height(Pr)), F, K)),
              field_state.with_vegetation(F, array.map(solver.fst_vec2, Cells), array.map(solver.snd_vec2, Cells)) ),
        Water(Pr) =>
            ( Cells is array.tabulate(N, K, solver.water_cell_of(Pr, H, Spec, F, K)),
              field_state.with_water(F, array.map(solver.fst_f64, Cells), array.map(solver.snd_f64, Cells)) ) ]).

def solver.fields_step :: body_table -> sim_state -> f64 -> f64 -> sim_state.
solver.fields_step(T, S, H, Tm) :=
    Sourced is array.fold(solver.water_source_one(T, H), S, array.range(0, array.len(colliders(S)))),
    sim_state.with_fields(Sourced, array.tabulate(array.len(fields(Sourced)), I, solver.field_one(Sourced, H, Tm, I, array.at(fields(Sourced), I)))).

def solver.field_cell_updates :: sim_state -> int.
solver.field_cell_updates(S) := array.fold(solver.field_cell_add(S), 0, array.range(0, array.len(displacement_fields(config(S))))).

def solver.field_cell_add :: sim_state -> int -> int -> int.
solver.field_cell_add(S, Acc, I) := Acc + array.at(dims(array.at(displacement_fields(config(S)), I)), 0) * array.at(dims(array.at(displacement_fields(config(S)), I)), 1).
```

### 12.9 Step 5 substep: contacts

Section 5.1 and 5.2 per manifold point, in manifold order, after the constraints of the same iteration. `Xs` is `x_start`: the start positions of the particles, of the rigid bodies, and the start orientations of the rigid bodies (step 3). The side of a manifold is read through its collider (`ColliderFollow`): a `Fixed` side has no motion and `w = 0`. `w` is the inverse mass of the side (`colliders.md` section 2 rule 3). The separation `s_k(j)` is the linearisation of `colliders.md` section 5.2 with the step-start arms of the manifold and `Δθ` the rotation vector (`bodies.rotation_vector`) of `q ⊗ conj(q_start)` (ledger WG-6755, row S9); the rotational parts and the friction displacement use the arm at the current orientation, `rotate(q ⊗ conj(q_start), arm)` (row S10). The rotational update of a body of `inv_mass > 0` is `Δθ = inv_inertia_world · (r × n) · applied` as in section 5.1 and `constraints.md` section 2; a side with `inv_mass == 0.0` is never moved. The friction displacement `Δ` is applied through the same weights and arms as the normal projection (ADR-1167 decision 6, REQ-PHY-079). `Δ` is the correction of the relative tangential displacement of the contact point, as `−s` is the correction of the separation in section 5.1, so it is shared as the normal correction is: with `u = Δ / (w_a + w_b)`, side `a` moves linearly by `w_a · u` and rotates by `inv_inertia_world_a · (r_a × u)`, and side `b` moves by `−w_b · u` and rotates by `inv_inertia_world_b · (r_b × (−u))`, with the arms of the contact (section 12.9) and `w` the inverse mass of the side (`collider.inv_mass_of`; ledger WG-6755, row S17). A pair with `w_a + w_b = 0` is left unchanged. The relative linear correction of two particles is then exactly `Δ`, so a sticking contact removes the whole slip.

```noema solver.contacts
def solver.friction_apply :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> int -> v3 -> sim_state.
solver.friction_apply(S, Xs, M, K, Delta) :=
    P is array.at(points(M), K),
    A is collider_a(M),
    B is collider_b(M),
    Wa is collider.inv_mass_of(S, A),
    Wb is collider.inv_mass_of(S, B),
    ( (Wa + Wb) == 0.0 -> S
    ; U is v3.div(Delta, Wa + Wb),
      S1 is solver.side_apply(S, A, v3.scale(U, Wa), solver.side_rot(S, A, solver.side_arm(S, Xs, A, arm_a(P)), U, 1.0)),
      solver.side_apply(S1, B, v3.neg(v3.scale(U, Wb)), solver.side_rot(S1, B, solver.side_arm(S1, Xs, B, arm_b(P)), v3.neg(U), 1.0)) ).

def solver.start_p :: pair(array(v3), pair(array(v3), array(quat))) -> array(v3).
solver.start_p(Xs) := fst(Xs).

def solver.start_r :: pair(array(v3), pair(array(v3), array(quat))) -> array(v3).
solver.start_r(Xs) := fst(snd(Xs)).

def solver.start_q :: pair(array(v3), pair(array(v3), array(quat))) -> array(quat).
solver.start_q(Xs) := snd(snd(Xs)).

def solver.start_of :: sim_state -> pair(array(v3), pair(array(v3), array(quat))).
solver.start_of(S) :=
    pair(array.map(solver.particle_position, particles(S)), pair(array.map(solver.rigid_position, rigids(S)), array.map(solver.rigid_orientation, rigids(S)))).

def solver.side_dx :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> u32 -> v3.
solver.side_dx(S, Xs, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => v3.zero,
        Rigid(B) => v3.sub(position(array.at(rigids(S), B)), array.at(solver.start_r(Xs), B)),
        Particle(I) => v3.sub(position(array.at(particles(S), I)), array.at(solver.start_p(Xs), I)) ]).

def solver.side_dq :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> u32 -> quat.
solver.side_dq(S, Xs, C) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => quat.identity(),
        Rigid(B) => quat.mul(orientation(array.at(rigids(S), B)), quat.conj(array.at(solver.start_q(Xs), B))),
        Particle(_) => quat.identity() ]).

def solver.side_arm :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> u32 -> v3 -> v3.
solver.side_arm(S, Xs, C, Arm0) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => v3.zero, Particle(_) => v3.zero,
        Rigid(_) => quat.rotate(solver.side_dq(S, Xs, C), Arm0) ]).

def solver.side_move :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> u32 -> v3 -> v3.
solver.side_move(S, Xs, C, Arm0) := v3.add(solver.side_dx(S, Xs, C), v3.cross(bodies.rotation_vector(solver.side_dq(S, Xs, C)), Arm0)).

def solver.contact_s :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> manifold_point -> f64.
solver.contact_s(S, Xs, M, P) :=
    separation(P) + v3.dot(normal(M), v3.sub(solver.side_move(S, Xs, collider_a(M), arm_a(P)), solver.side_move(S, Xs, collider_b(M), arm_b(P)))).

def solver.side_apply :: sim_state -> u32 -> v3 -> v3 -> sim_state.
solver.side_apply(S, C, Dx, Dtheta) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => S,
        Rigid(B) => ( inv_mass(array.at(rigids(S), B)) > 0.0
                      -> sim_state.with_rigids(S, array.set(rigids(S), B, rigid_state.with_pose(array.at(rigids(S), B),
                             v3.add(position(array.at(rigids(S), B)), Dx),
                             constraint.rotate_by(orientation(array.at(rigids(S), B)), Dtheta))))
                      ; S ),
        Particle(I) => ( inv_mass(array.at(particles(S), I)) > 0.0
                         -> sim_state.with_particles(S, array.set(particles(S), I,
                                particle_state.with_motion(array.at(particles(S), I), v3.add(position(array.at(particles(S), I)), Dx), velocity(array.at(particles(S), I)))))
                         ; S ) ]).

def solver.side_rot :: sim_state -> u32 -> v3 -> v3 -> f64 -> v3.
solver.side_rot(S, C, R, N, Applied) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => v3.zero, Particle(_) => v3.zero,
        Rigid(B) => v3.scale(solver.inv_inertia_apply(orientation(array.at(rigids(S), B)), inv_inertia_body(array.at(rigids(S), B)), v3.cross(R, N)), Applied) ]).

def solver.contact_point :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> int -> f64 -> pair(sim_state, f64).
solver.contact_point(S, Xs, M, K, Lam) :=
    P is array.at(points(M), K),
    A is collider_a(M),
    B is collider_b(M),
    N is normal(M),
    Wa is collider.inv_mass_of(S, A),
    Wb is collider.inv_mass_of(S, B),
    R is solver.contact_step(solver.contact_s(S, Xs, M, P), Wa, Wb, Lam),
    Ap is snd(R),
    Ra is solver.side_arm(S, Xs, A, arm_a(P)),
    Rb is solver.side_arm(S, Xs, B, arm_b(P)),
    S1 is solver.side_apply(S, A, solver.contact_displacement_a(N, Wa, Ap), solver.side_rot(S, A, Ra, N, Ap)),
    S2 is solver.side_apply(S1, B, solver.contact_displacement_b(N, Wb, Ap), solver.side_rot(S1, B, Rb, v3.neg(N), Ap)),
    pair(S2, fst(R)).

def solver.contact_friction :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> int -> f64 -> sim_state.
solver.contact_friction(S, Xs, M, K, Lam) :=
    P is array.at(points(M), K),
    A is collider_a(M),
    B is collider_b(M),
    Da is v3.add(solver.side_dx(S, Xs, A), v3.sub(solver.side_arm(S, Xs, A, arm_a(P)), arm_a(P))),
    Db is v3.add(solver.side_dx(S, Xs, B), v3.sub(solver.side_arm(S, Xs, B, arm_b(P)), arm_b(P))),
    Dt is solver.tangential(v3.sub(Da, Db), normal(M)),
    solver.friction_apply(S, Xs, M, K, solver.friction_delta(Dt, solver.length(Dt), static_friction(M), dynamic_friction(M), Lam)).

def solver.point_step :: pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> pair(sim_state, array(f64)) -> int -> pair(sim_state, array(f64)).
solver.point_step(Xs, M, Acc, K) :=
    R is solver.contact_point(fst(Acc), Xs, M, K, array.at(snd(Acc), K)),
    pair(solver.contact_friction(fst(R), Xs, M, K, snd(R)), array.set(snd(Acc), K, snd(R))).

def solver.manifold_step :: pair(array(v3), pair(array(v3), array(quat))) -> array(contact_manifold) -> pair(sim_state, array(array(f64))) -> int -> pair(sim_state, array(array(f64))).
solver.manifold_step(Xs, Ms, Acc, I) :=
    M is array.at(Ms, I),
    R is array.fold(solver.point_step(Xs, M), pair(fst(Acc), array.at(snd(Acc), I)), array.range(0, array.len(points(M)))),
    pair(fst(R), array.set(snd(Acc), I, snd(R))).

def solver.project_contacts :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> array(contact_manifold) -> array(array(f64)) -> pair(sim_state, array(array(f64))).
solver.project_contacts(S, Xs, Ms, Lams) :=
    array.fold(solver.manifold_step(Xs, Ms), pair(S, Lams), array.range(0, array.len(Ms))).
```

### 12.10 Steps 5b, 7, 9, 10: restitution, velocities from positions, constraint damping, the speed clamp

**Restitution** (section 5.3) is applied once per step to each manifold, at its first point (the deepest point `p0`; the text speaks of "the normal relative velocity of the pair" without choosing a point, ledger WG-6755, row S11). `v_n0` is `n · (v_a − v_b)` with the velocity of the contact point of each side, `v + ω × r` for a rigid body (section 5.1) with the step-start arm of the manifold, taken after the inputs and before the first substep. After the last substep, when `solver.restitution_target(e, e, v_n0)` is `Some(T)`, the impulse is `(T − v_n) / (w_a + w_b)` with `v_n` the same quantity at the end of the step, applied as `v_a += w_a · J · n`, `v_b −= w_b · J · n` and `ω += inv_inertia_world · (r × n) · J` (with `−n` for `b`).

**Velocities from positions** (section 2 step 7): `v = (x − x_prev) / h`, and `ω` from `dq = q ⊗ conj(q_prev)`, for every entity with `inv_mass > 0` (pinned, kinematic and driven entities are skipped).

**Constraint damping** (`constraints.md` section 5): for a `Distance` with `damping > 0` the rate is `damping`; for a `Spring` it is `ζ = damping_force · (w_a + w_b)`, applied when `ζ > 0`. The direction `n` is `(p_a − p_b) / |p_a − p_b|` of section 3.1 at the current positions (the constraint is not damped when `|p_a − p_b| = 0`); `w_a` and `w_b` are the effective inverse masses along `n` of section 2 (`inv_mass`, plus the rotational term for a rigid endpoint), the linear update uses the inverse mass, and the point velocity of a rigid endpoint is `v + ω × r` (ledger WG-6755, row S12). The other kinds (`Bending`, `Anchor`, `Ball`, `Hinge`, `ConeTwist`, `AngularLimit`, `Dihedral`) have several components or an axis, not "the constraint direction (linear, from section 3.1)", so they carry no `damping` and are not damped (ADR-1167 decision 7, ledger WG-6755 Q7).

**The speed clamp** (section 2 step 10): `solver.clamped_velocity` for every body (particle or rigid) whose speed exceeds `max_speed`, counted in `speed_clamps`.

```noema solver.finish
def solver.point_velocity :: sim_state -> endpoint -> v3.
solver.point_velocity(S, E) :=
    case(target(E), [ Particle(I) => velocity(array.at(particles(S), I)),
                      Rigid(I) => v3.add(velocity(array.at(rigids(S), I)), v3.cross(angular_velocity(array.at(rigids(S), I)), constraint.endpoint_arm(S, E))) ]).

def constraint.w_along :: sim_state -> endpoint -> v3 -> f64.
constraint.w_along(S, E, N) :=
    case(target(E), [ Particle(I) => inv_mass(array.at(particles(S), I)),
                      Rigid(I) => inv_mass(array.at(rigids(S), I))
                          + v3.dot(v3.cross(constraint.endpoint_arm(S, E), N), solver.inv_inertia_apply(orientation(array.at(rigids(S), I)), inv_inertia_body(array.at(rigids(S), I)), v3.cross(constraint.endpoint_arm(S, E), N))) ]).

def constraint.inv_mass_of :: sim_state -> endpoint -> f64.
constraint.inv_mass_of(S, E) :=
    case(target(E), [ Particle(I) => inv_mass(array.at(particles(S), I)), Rigid(I) => inv_mass(array.at(rigids(S), I)) ]).

def constraint.velocity_add :: sim_state -> endpoint -> v3 -> v3 -> f64 -> f64 -> sim_state.
constraint.velocity_add(S, E, N, Dir, Dl, Sign) :=
    case(target(E), [
        Particle(I) => sim_state.with_particles(S, array.set(particles(S), I,
            particle_state.with_motion(array.at(particles(S), I), position(array.at(particles(S), I)),
                v3.add(velocity(array.at(particles(S), I)), v3.scale(N, (Sign * inv_mass(array.at(particles(S), I))) * Dl))))),
        Rigid(I) => sim_state.with_rigids(S, array.set(rigids(S), I,
            rigid_state.with_velocities(array.at(rigids(S), I),
                v3.add(velocity(array.at(rigids(S), I)), v3.scale(N, (Sign * inv_mass(array.at(rigids(S), I))) * Dl)),
                v3.add(angular_velocity(array.at(rigids(S), I)),
                       v3.scale(solver.inv_inertia_apply(orientation(array.at(rigids(S), I)), inv_inertia_body(array.at(rigids(S), I)), v3.cross(constraint.endpoint_arm(S, E), N)), Sign * Dl))))) ]).

def constraint.damp_pair :: sim_state -> f64 -> endpoint -> endpoint -> f64 -> bool -> sim_state.
constraint.damp_pair(S, H, A, B, Rate, IsSpring) :=
    D is v3.sub(constraint.endpoint_point(S, A), constraint.endpoint_point(S, B)),
    L is solver.length(D),
    ( L == 0.0 -> S
    ; N is v3.div(D, L),
      Wa is constraint.w_along(S, A, N),
      Wb is constraint.w_along(S, B, v3.neg(N)),
      R is ( IsSpring -> constraint.spring_rate(Rate, Wa, Wb) ; Rate ),
      ( R > 0.0
        -> F is constraint.damping_factor(R, H),
           Vn is v3.dot(N, v3.sub(solver.point_velocity(S, A), solver.point_velocity(S, B))),
           Dl is constraint.damping_lambda(F, Vn, Wa, Wb),
           constraint.velocity_add(constraint.velocity_add(S, A, N, N, Dl, 1.0), B, N, N, Dl, 0.0 - 1.0)
        ; S ) ).

def constraint.damped :: f64 -> sim_state -> int -> sim_state.
constraint.damped(H, S, C) :=
    Cs is array.at(constraints(S), C),
    ( alive(Cs)
      -> case(kind(Cs), [
            Distance(A, B, _, _, D) => ( D > 0.0 -> constraint.damp_pair(S, H, A, B, D, false) ; S ),
            Spring(A, B, _, _, Df) => ( Df > 0.0 -> constraint.damp_pair(S, H, A, B, Df, true) ; S ),
            Ball(_, _) => S, Hinge(_, _, _, _, _, _, _) => S, ConeTwist(_, _, _, _, _, _, _, _, _, _, _) => S, Anchor(_, _, _) => S,
            AngularLimit(_, _, _, _, _, _) => S, Bending(_, _, _, _) => S, Dihedral(_, _, _) => S ])
      ; S ).

def solver.constraints_damped :: sim_state -> f64 -> sim_state.
solver.constraints_damped(S, H) := array.fold(constraint.damped(H), S, array.range(0, array.len(constraints(S)))).

def solver.recovered_particle :: f64 -> v3 -> particle_state -> particle_state.
solver.recovered_particle(H, Prev, P) :=
    ( inv_mass(P) > 0.0 -> particle_state.with_motion(P, position(P), solver.recover_velocity(position(P), Prev, H)) ; P ).

def solver.recovered_rigid :: f64 -> v3 -> quat -> rigid_state -> rigid_state.
solver.recovered_rigid(H, Prev, QPrev, R) :=
    ( inv_mass(R) > 0.0
      -> rigid_state.with_velocities(R, solver.recover_velocity(position(R), Prev, H), solver.recover_angular_velocity(orientation(R), QPrev, H))
      ; R ).

def solver.recovered_state :: sim_state -> f64 -> array(v3) -> array(v3) -> array(quat) -> sim_state.
solver.recovered_state(S, H, PrevP, PrevR, PrevQ) :=
    sim_state.with_particles(
        sim_state.with_rigids(S, array.tabulate(array.len(rigids(S)), I,
            solver.recovered_rigid(H, array.at(PrevR, I), array.at(PrevQ, I), array.at(rigids(S), I)))),
        array.tabulate(array.len(particles(S)), I, solver.recovered_particle(H, array.at(PrevP, I), array.at(particles(S), I)))).

def solver.clamp_velocity :: f64 -> v3 -> v3.
solver.clamp_velocity(Max, V) :=
    Speed is solver.length(V),
    ( solver.speed_exceeds(Speed, Max) -> solver.clamped_velocity(V, Speed, Max) ; V ).

def solver.clamped_count :: f64 -> v3 -> u64.
solver.clamped_count(Max, V) := ( solver.speed_exceeds(solver.length(V), Max) -> 1 ; 0 ).

def solver.rigid_velocity :: rigid_state -> v3.
solver.rigid_velocity(R) := velocity(R).

def solver.particle_velocity :: particle_state -> v3.
solver.particle_velocity(P) := velocity(P).

def solver.count_add :: u64 -> u64 -> u64.
solver.count_add(A, B) := A + B.

def solver.clamped_state :: sim_state -> sim_state.
solver.clamped_state(S) :=
    Max is max_speed(config(S)),
    Count is array.fold(solver.count_add, 0, array.map(solver.clamped_count(Max), array.map(solver.rigid_velocity, rigids(S))))
             + array.fold(solver.count_add, 0, array.map(solver.clamped_count(Max), array.map(solver.particle_velocity, particles(S)))),
    sim_state.with_diagnostics(
        sim_state.with_particles(
            sim_state.with_rigids(S, array.map(solver.clamp_rigid(Max), rigids(S))),
            array.map(solver.clamp_particle(Max), particles(S))),
        diagnostics.add(diagnostics(S), Count, 0, 0, 0, 0)).

def solver.clamp_rigid :: f64 -> rigid_state -> rigid_state.
solver.clamp_rigid(Max, R) := rigid_state.with_velocities(R, solver.clamp_velocity(Max, velocity(R)), angular_velocity(R)).

def solver.clamp_particle :: f64 -> particle_state -> particle_state.
solver.clamp_particle(Max, P) := particle_state.with_motion(P, position(P), solver.clamp_velocity(Max, velocity(P))).

def solver.contact_velocity :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> u32 -> v3 -> v3.
solver.contact_velocity(S, Xs, C, Arm0) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => v3.zero,
        Particle(I) => velocity(array.at(particles(S), I)),
        Rigid(B) => v3.add(velocity(array.at(rigids(S), B)), v3.cross(angular_velocity(array.at(rigids(S), B)), Arm0)) ]).

def solver.relative_normal_velocity :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> f64.
solver.relative_normal_velocity(S, Xs, M) :=
    P is array.at(points(M), 0),
    v3.dot(normal(M), v3.sub(solver.contact_velocity(S, Xs, collider_a(M), arm_a(P)), solver.contact_velocity(S, Xs, collider_b(M), arm_b(P)))).

def solver.velocity_apply :: sim_state -> u32 -> v3 -> v3 -> v3 -> f64 -> f64 -> sim_state.
solver.velocity_apply(S, C, Arm0, N, Dir, W, J) :=
    case(follows(array.at(colliders(S), C)), [ Fixed() => S,
        Particle(I) => sim_state.with_particles(S, array.set(particles(S), I,
            particle_state.with_motion(array.at(particles(S), I), position(array.at(particles(S), I)),
                v3.add(velocity(array.at(particles(S), I)), v3.scale(N, W * J))))),
        Rigid(B) => sim_state.with_rigids(S, array.set(rigids(S), B,
            rigid_state.with_velocities(array.at(rigids(S), B),
                v3.add(velocity(array.at(rigids(S), B)), v3.scale(N, W * J)),
                v3.add(angular_velocity(array.at(rigids(S), B)),
                       v3.scale(solver.inv_inertia_apply(orientation(array.at(rigids(S), B)), inv_inertia_body(array.at(rigids(S), B)), v3.cross(Arm0, N)), J))))) ]).

def solver.restituted :: sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> contact_manifold -> f64 -> sim_state.
solver.restituted(S, Xs, M, Vn0) :=
    case(solver.restitution_target(restitution(M), restitution(M), Vn0), [
        None() => S,
        Some(T) =>
            ( A is collider_a(M),
              B is collider_b(M),
              P is array.at(points(M), 0),
              Wa is collider.inv_mass_of(S, A),
              Wb is collider.inv_mass_of(S, B),
              J is (T - solver.relative_normal_velocity(S, Xs, M)) / (Wa + Wb),
              solver.velocity_apply(solver.velocity_apply(S, A, arm_a(P), normal(M), normal(M), Wa, J), B, arm_b(P), v3.neg(normal(M)), normal(M), Wb, J) ) ]).
```

### 12.11 Step 5c and step 6: triggers, breaking, events

**Trigger pass** (section 1 step 5c, `colliders.md` section 2 rule 5): on the end-of-step poses, every `Trigger` collider (ascending index) against every solid collider of a `Dynamic` or `Kinematic` body (rules 1 and 2) and every particle proxy (a sphere of the particle's radius at its position, rule 2 against the trigger's own particle), overlaps when the narrow-phase separation is `< 0` (`colliders.md` section 10.4). The pair is `(trigger collider, BodyRef of the other side)`; a body with several overlapping colliders gives one pair. The proxies carry no layer or mask, so rule 1 holds for them, and the candidate test is a direct test of every pair rather than the sweep (the sweep only prunes pairs that cannot overlap; ledger WG-6755, row S14). The set is sorted ascending by `(collider, body)` with `Rigid` before `Particle`. `TriggerEntered` and `TriggerLeft` are emitted, in the order of the sorted union of the previous and the new set, with `step = n + 1`.

**Breaking** (`constraints.md` section 4): a live constraint with `break_force = Some(b)` and `max_force > b` (where `max_force` is `F_max = max_j |λ_j| / h²`, `constraint.f_max`, kept per substep) becomes `alive = false`, emits `ConstraintBroken { constraint, step: n + 1, force: max_force }` and adds one to `constraint_breaks`.

**Events** of a step: the `Contact` events (one per manifold, in manifold order, `step = n + 1`, `points` the number of manifold points, `normal_impulse` the sum over the substeps of the sum of the normal multipliers of its points, divided by `h`; `sim-state.md` section 3), then the trigger events, then the `ConstraintBroken` events (section 1 step 5c says breaking events follow trigger events; the position of the `Contact` events is ledger WG-6755, row S15). More than `MAX_EVENTS_PER_STEP` events is `sim.limit_exceeded`.

```noema solver.events
def solver.is_trigger :: collider_state -> bool.
solver.is_trigger(Cs) := \+ collider.is_solid(Cs).

def solver.overlap_with :: body_table -> sim_state -> u32 -> int -> array(pair(u32, body_ref)).
solver.overlap_with(T, S, Tc, C) :=
    Ct is array.at(colliders(S), Tc),
    Cc is array.at(colliders(S), C),
    ( collider.is_solid(Cc) and C \== Tc and collider.layers_ok(Ct, Cc) and (\+ collider.same_body(S, Tc, C))
      and (\+ solver.collider_static(T, S, C))
      and fst(collider.convex_sep(collider.world(S, Tc), shape(Ct), collider.world(S, C), shape(Cc))) < 0.0
      -> [ pair(Tc, collider.body_of(S, C)) ]
      ; [] ).

def solver.proxy_overlap :: sim_state -> u32 -> int -> array(pair(u32, body_ref)).
solver.proxy_overlap(S, Tc, I) :=
    Ct is array.at(colliders(S), Tc),
    P is array.at(particles(S), I),
    ( follows(Ct) \== solver.particle_follow(I)
      and fst(collider.convex_sep(collider.world(S, Tc), shape(Ct), collider.place(position(P), quat.identity(), solver.unit_transform), Sphere(radius(P)))) < 0.0
      -> [ pair(Tc, solver.pref(I)) ]
      ; [] ).

def solver.particle_follow :: u32 -> collider_follow.
solver.particle_follow(I) := Particle(I).

def solver.unit_transform :: transform.
solver.unit_transform := Transform(v3.zero, quat.identity(), v3.make(1.0, 1.0, 1.0)).

def solver.cat_overlaps :: array(pair(u32, body_ref)) -> array(pair(u32, body_ref)) -> array(pair(u32, body_ref)).
solver.cat_overlaps(A, B) := array.concat(A, B).

def solver.overlaps_of :: body_table -> sim_state -> int -> array(pair(u32, body_ref)).
solver.overlaps_of(T, S, Tc) :=
    ( solver.is_trigger(array.at(colliders(S), Tc))
      -> array.concat(array.fold(solver.cat_overlaps, [], array.map(solver.overlap_with(T, S, Tc), array.range(0, array.len(colliders(S))))),
                      array.fold(solver.cat_overlaps, [], array.map(solver.proxy_overlap(S, Tc), array.range(0, array.len(particles(S))))))
      ; [] ).

def solver.ref_key :: body_ref -> pair(int, int).
solver.ref_key(B) := case(B, [ Rigid(I) => pair(0, I), Particle(I) => pair(1, I) ]).

def solver.overlap_before :: pair(u32, body_ref) -> pair(u32, body_ref) -> bool.
solver.overlap_before(P, Q) :=
    ( fst(P) < fst(Q) -> true
    ; fst(P) > fst(Q) -> false
    ; fst(solver.ref_key(snd(P))) < fst(solver.ref_key(snd(Q))) -> true
    ; fst(solver.ref_key(snd(P))) > fst(solver.ref_key(snd(Q))) -> false
    ; snd(solver.ref_key(snd(P))) < snd(solver.ref_key(snd(Q))) ).

def solver.overlap_same :: pair(u32, body_ref) -> pair(u32, body_ref) -> bool.
solver.overlap_same(P, Q) := (\+ solver.overlap_before(P, Q)) and \+ solver.overlap_before(Q, P).

def solver.trigger_set :: body_table -> sim_state -> array(pair(u32, body_ref)).
solver.trigger_set(T, S) :=
    array.sort(solver.dedupe_overlaps(array.sort(array.fold(solver.cat_overlaps, [], array.map(solver.overlaps_of(T, S), array.range(0, array.len(colliders(S))))), solver.overlap_before)), solver.overlap_before).

def solver.dedupe_overlaps :: array(pair(u32, body_ref)) -> array(pair(u32, body_ref)).
solver.dedupe_overlaps(Ps) := array.fold(solver.keep_overlap(Ps), [], array.range(0, array.len(Ps))).

def solver.keep_overlap :: array(pair(u32, body_ref)) -> array(pair(u32, body_ref)) -> int -> array(pair(u32, body_ref)).
solver.keep_overlap(Ps, Acc, K) :=
    ( K == 0 -> array.push(Acc, array.at(Ps, K))
    ; solver.overlap_same(array.at(Ps, K), array.at(Ps, K - 1)) -> Acc
    ; array.push(Acc, array.at(Ps, K)) ).

def solver.has_overlap :: array(pair(u32, body_ref)) -> pair(u32, body_ref) -> bool.
solver.has_overlap(Set, P) := array.any(Set, solver.overlap_same(P)).

def solver.trigger_event :: array(pair(u32, body_ref)) -> array(pair(u32, body_ref)) -> u64 -> pair(u32, body_ref) -> array(sim_event).
solver.trigger_event(Old, New, Step, P) :=
    ( solver.has_overlap(New, P) and (\+ solver.has_overlap(Old, P)) -> [ TriggerEntered(fst(P), snd(P), Step) ]
    ; solver.has_overlap(Old, P) and (\+ solver.has_overlap(New, P)) -> [ TriggerLeft(fst(P), snd(P), Step) ]
    ; [] ).

def solver.cat_events :: array(sim_event) -> array(sim_event) -> array(sim_event).
solver.cat_events(A, B) := array.concat(A, B).

def solver.trigger_events :: array(pair(u32, body_ref)) -> array(pair(u32, body_ref)) -> u64 -> array(sim_event).
solver.trigger_events(Old, New, Step) :=
    array.fold(solver.cat_events, [],
        array.map(solver.trigger_event(Old, New, Step), solver.dedupe_overlaps(array.sort(array.concat(Old, New), solver.overlap_before)))).

def solver.contact_event :: f64 -> u64 -> contact_manifold -> f64 -> sim_event.
solver.contact_event(H, Step, M, Imp) := Contact(body_a(M), body_b(M), Step, array.len(points(M)), Imp / H).

def solver.contact_events :: f64 -> u64 -> array(contact_manifold) -> array(f64) -> array(sim_event).
solver.contact_events(H, Step, Ms, Imps) :=
    array.tabulate(array.len(Ms), I, solver.contact_event(H, Step, array.at(Ms, I), array.at(Imps, I))).

def solver.breaks :: constraint_state -> bool.
solver.breaks(Cs) := alive(Cs) and case(break_force(Cs), [ None() => false, Some(B) => constraint.breaks(max_force(Cs), B) ]).

def solver.break_event :: u64 -> array(constraint_state) -> int -> array(sim_event).
solver.break_event(Step, Cs, I) :=
    ( solver.breaks(array.at(Cs, I)) -> [ ConstraintBroken(I, Step, max_force(array.at(Cs, I))) ] ; [] ).

def solver.after_break :: constraint_state -> constraint_state.
solver.after_break(Cs) := ( solver.breaks(Cs) -> constraint_state.with_alive(Cs, false) ; Cs ).

def solver.break_count :: constraint_state -> u64.
solver.break_count(Cs) := ( solver.breaks(Cs) -> 1 ; 0 ).

def solver.broken_state :: sim_state -> sim_state.
solver.broken_state(S) :=
    sim_state.with_diagnostics(sim_state.with_constraints(S, array.map(solver.after_break, constraints(S))),
        diagnostics.add(diagnostics(S), 0, 0, array.fold(solver.count_add, 0, array.map(solver.break_count, constraints(S))), 0, 0)).

def solver.applied_after :: applied_force -> applied_force.
solver.applied_after(A) := AppliedForce(body(A), force(A), remaining_steps(A) - 1).

def solver.applied_live :: applied_force -> bool.
solver.applied_live(A) := remaining_steps(A) > 1.

def solver.applied_decremented :: sim_state -> array(applied_force).
solver.applied_decremented(S) := array.map(solver.applied_after, array.filter(solver.applied_live, applied(S))).
```

### 12.12 The substep, the step and `sim_step`

The substep is section 2 in its order: steps 1 and 2 (`solver.forced_state`), 2b (`solver.fields_step`), 3 (`solver.damped_state`), 4 (`solver.predicted_state`, the previous values kept), 5 (the multipliers start at zero), 6 (`solver_iterations` iterations, each projecting the constraints in the order of section 3 and then every contact point in manifold order, then renormalising the orientation of every dynamic rigid body; ledger WG-6755, row S13), 7 (`solver.recovered_state`), 9 (`solver.constraints_damped`) and 10 (`solver.clamped_state`). The order of section 3 is read from the key table of the session (`solver.constraint_sequence`, ADR-1167 decision 9), once per step, since the kinds and keys do not change within it. After the iterations the multiplier of a constraint with several components is the Euclidean norm of its component multipliers (`constraint.lambda_norm`), stored in `lambda`, and `max_force` becomes the larger of itself and `|λ| / h²` (`constraint.f_max`). The step resets `max_force` to zero before step 1 (it is "the largest force measure this step", `sim-state.md` section 2; row S16). A non-finite value after a substep (`determinism.md` section 5) is `sim.nonfinite_state`.

The step is the table of section 1: the inputs (`solver.apply_inputs`), the drivers (`solver.refresh_drivers`, with the state before the inputs as the old pose), `x_start` (`solver.start_of`), the manifolds on the step-start poses (`collider.manifolds`, `MOTION_MARGIN` in `collider.margin_of`), the substeps `j = 1 … substeps`, restitution once per step, the trigger pass, breaking, the events, the applied forces with one fewer step remaining (those that reach zero removed), the step counter `n + 1` and the diagnostics (`tunnel_risk` is counted at the end of each substep by `solver.tunnel_counted`, section 9.1). The state hash of step 6 is not part of the state (`determinism.md` section 4): `sim_step` does not compute it.

```noema solver.step
def solver.zero_lams :: constraint_state -> array(f64).
solver.zero_lams(Cs) := array.tabulate(constraint.lambda_count(kind(Cs)), I, 0.0).

def solver.zero_contact_lams :: contact_manifold -> array(f64).
solver.zero_contact_lams(M) := array.tabulate(array.len(points(M)), I, 0.0).

def solver.project_one :: f64 -> pair(sim_state, array(array(f64))) -> int -> pair(sim_state, array(array(f64))).
solver.project_one(H, Acc, C) :=
    S is fst(Acc),
    Cs is array.at(constraints(S), C),
    ( alive(Cs)
      -> R is constraint.project_kind(S, H, Cs, array.at(snd(Acc), C)),
         pair(sim_state.with_diagnostics(fst(fst(R)), diagnostics.add(diagnostics(fst(fst(R))), 0, 0, 0, 0, ( snd(R) -> 1 ; 0 ))),
              array.set(snd(Acc), C, snd(fst(R))))
      ; Acc ).

def solver.renormalised :: rigid_state -> rigid_state.
solver.renormalised(R) :=
    ( inv_mass(R) > 0.0 -> rigid_state.with_pose(R, position(R), quat.normalize(orientation(R))) ; R ).

def solver.iteration :: body_table -> array(int) -> f64 -> pair(array(v3), pair(array(v3), array(quat))) -> array(contact_manifold) ->
        pair(sim_state, pair(array(array(f64)), array(array(f64)))) -> int -> pair(sim_state, pair(array(array(f64)), array(array(f64)))).
solver.iteration(T, Seq, H, Xs, Ms, Acc, I) :=
    S0 is fst(Acc),
    R1 is array.fold(solver.project_one(H), pair(S0, fst(snd(Acc))), Seq),
    R2 is solver.project_contacts(fst(R1), Xs, Ms, snd(snd(Acc))),
    pair(sim_state.with_rigids(fst(R2), array.map(solver.renormalised, rigids(fst(R2)))), pair(snd(R1), snd(R2))).

def solver.settle_one :: f64 -> constraint_state -> array(f64) -> constraint_state.
solver.settle_one(H, Cs, Lams) :=
    N is constraint.lambda_norm(Lams),
    ( alive(Cs)
      -> constraint_state.with_max_force(constraint_state.with_lambda(Cs, N), solver.fmax(max_force(Cs), constraint.f_max([ N ], H)))
      ; Cs ).

def solver.settled :: sim_state -> f64 -> array(array(f64)) -> sim_state.
solver.settled(S, H, Lams) :=
    sim_state.with_constraints(S, array.tabulate(array.len(constraints(S)), C, solver.settle_one(H, array.at(constraints(S), C), array.at(Lams, C)))).

def solver.particle_finite :: particle_state -> bool.
solver.particle_finite(P) := v3.finite(position(P)) and v3.finite(velocity(P)).

def solver.rigid_finite :: rigid_state -> bool.
solver.rigid_finite(R) :=
    v3.finite(position(R)) and v3.finite(velocity(R)) and v3.finite(angular_velocity(R)) and quat.finite(orientation(R))
    and f64.finite(quat.dot(orientation(R), orientation(R))).

def solver.constraint_finite :: constraint_state -> bool.
solver.constraint_finite(Cs) := f64.finite(lambda(Cs)) and f64.finite(max_force(Cs)).

def solver.vec2_finite :: vec2 -> bool.
solver.vec2_finite(V) := f64.finite(x(V)) and f64.finite(y(V)).

def solver.field_finite :: field_state -> bool.
solver.field_finite(F) :=
    array.all(d(F), solver.vec2_finite) and array.all(v(F), solver.vec2_finite) and array.all(eta(F), f64.finite) and array.all(eta_v(F), f64.finite).

def solver.lams_finite :: array(f64) -> bool.
solver.lams_finite(L) := array.all(L, f64.finite).

def solver.state_finite :: sim_state -> bool.
solver.state_finite(S) :=
    array.all(particles(S), solver.particle_finite) and array.all(rigids(S), solver.rigid_finite)
    and array.all(constraints(S), solver.constraint_finite) and array.all(fields(S), solver.field_finite).

def solver.impulse_total :: array(f64) -> array(array(f64)) -> int -> f64.
solver.impulse_total(Imp, Lams, M) := array.at(Imp, M) + solver.sum_chain(array.at(Lams, M)).

def solver.substep :: body_table -> array(int) -> array(contact_manifold) -> pair(array(v3), pair(array(v3), array(quat))) -> pair(sim_state, array(f64)) -> int -> result(pair(sim_state, array(f64)), str).
solver.substep(T, Seq, Ms, Xs, Acc, J) :=
    S0 is fst(Acc),
    H is solver.h_of(S0),
    S3 is solver.damped_state(T, solver.fields_step(T, solver.forced_state(T, S0, H, forces.substep_time(step(S0), J, substeps(config(S0)), step_rate(config(S0)))), H,
              forces.substep_time(step(S0), J, substeps(config(S0)), step_rate(config(S0)))), H),
    S4 is solver.predicted_state(S3, H),
    It is array.fold(solver.iteration(T, Seq, H, Xs, Ms), pair(S4, pair(array.map(solver.zero_lams, constraints(S4)), array.map(solver.zero_contact_lams, Ms))), array.range(0, solver_iterations(config(S4)))),
    S5 is solver.settled(fst(It), H, fst(snd(It))),
    S7 is solver.tunnel_counted(solver.clamped_state(solver.constraints_damped(solver.recovered_state(S5, H, array.map(solver.particle_position, particles(S3)), array.map(solver.rigid_position, rigids(S3)), array.map(solver.rigid_orientation, rigids(S3))), H)), H),
    ( solver.state_finite(S7) and array.all(snd(snd(It)), solver.lams_finite)
      -> Ok(pair(S7, array.tabulate(array.len(Ms), M, solver.impulse_total(snd(Acc), snd(snd(It)), M))))
      ; Err("sim.nonfinite_state") ).

def solver.substep_fold :: body_table -> array(int) -> array(contact_manifold) -> pair(array(v3), pair(array(v3), array(quat))) -> result(pair(sim_state, array(f64)), str) -> int -> result(pair(sim_state, array(f64)), str).
solver.substep_fold(T, Seq, Ms, Xs, Acc, J) :=
    case(Acc, [ Err(E) => Err(E), Ok(P) => solver.substep(T, Seq, Ms, Xs, P, J) ]).

def solver.restitute_one :: pair(array(v3), pair(array(v3), array(quat))) -> array(contact_manifold) -> array(f64) -> sim_state -> int -> sim_state.
solver.restitute_one(Xs, Ms, Vn0s, S, I) := solver.restituted(S, Xs, array.at(Ms, I), array.at(Vn0s, I)).

def solver.reset_max_force :: constraint_state -> constraint_state.
solver.reset_max_force(Cs) := constraint_state.with_max_force(Cs, 0.0).

def solver.step_end :: body_table -> sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> array(contact_manifold) -> array(f64) -> array(f64) -> sim_state -> result(pair(sim_state, array(sim_event)), str).
solver.step_end(T, Start, Xs, Ms, Vn0s, Imps, After) :=
    N1 is step(Start) + 1,
    S5 is array.fold(solver.restitute_one(Xs, Ms, Vn0s), After, array.range(0, array.len(Ms))),
    Overlaps is solver.trigger_set(T, S5),
    S6 is solver.broken_state(S5),
    Events is array.concat(array.concat(solver.contact_events(solver.h_of(Start), N1, Ms, Imps), solver.trigger_events(trigger_overlaps(Start), Overlaps, N1)),
                           array.fold(solver.cat_events, [], array.tabulate(array.len(constraints(S5)), I, solver.break_event(N1, constraints(S5), I)))),
    Out is sim_state.with_applied(
               sim_state.with_trigger_overlaps(
                   sim_state.with_step(
                       sim_state.with_diagnostics(S6, diagnostics.add(diagnostics(S6), 0, 0, 0, 0, 0)),
                       N1),
                   Overlaps),
               solver.applied_decremented(S5)),
    ( array.len(Events) > 4096 -> Err("sim.limit_exceeded") ; Ok(pair(Out, Events)) ).

def solver.sim_run :: body_table -> array(int) -> sim_state -> pair(array(v3), pair(array(v3), array(quat))) -> array(contact_manifold) -> result(pair(sim_state, array(sim_event)), str).
solver.sim_run(T, Seq, S2, Xs, Ms) :=
    Run is array.fold(solver.substep_fold(T, Seq, Ms, Xs), Ok(pair(S2, array.tabulate(array.len(Ms), M, 0.0))), array.range(1, substeps(config(S2)) + 1)),
    case(Run, [ Err(E) => Err(E),
                Ok(P) => solver.step_end(T, S2, Xs, Ms, array.map(solver.relative_normal_velocity(S2, Xs), Ms), snd(P), fst(P)) ]).

def solver.sim_step :: body_table -> constraint_key_table -> sim_state -> array(sim_input) -> result(pair(sim_state, array(sim_event)), str).
solver.sim_step(T, K, S, Inputs) :=
    S1 is solver.apply_inputs(T, sim_state.with_constraints(S, array.map(solver.reset_max_force, constraints(S))), Inputs),
    S2 is solver.refresh_drivers(T, S, S1),
    case(collider.manifolds(S2), [ Err(E) => Err(E), Ok(Ms) => solver.sim_run(T, solver.constraint_sequence(K, S2), solver.narrow_counted(S2), solver.start_of(S2), Ms) ]).

def solver.narrow_counted :: sim_state -> sim_state.
solver.narrow_counted(S) :=
    C is collider.narrow_counts(S),
    sim_state.with_diagnostics(S, diagnostics.add(diagnostics(S), 0, 0, 0, fst(C), snd(C))).
```
