# Curves: segment interpolation, tangents, key reduction

Owner: ANI. Subsystem index: [index.md](index.md). Binding background: contracts §10 (numerics: `+ − × ÷` and `sqrt`
are used directly; transcendentals are those of contracts §10 rule 3; no FMA; NaN and infinity rejected). Keys and handles are
defined in [model.md](model.md) §1; sampling that selects the segment is in [time.md](time.md) §3.3.

This file defines the value of one segment at local parameter `τ` (microseconds from the segment's starting key). The
segment runs from key `a` at time `t_a` to key `b` at time `t_b`, with `Δ = t_b − t_a > 0` (µs, as `f64`).

## 1. Segment kinds per value kind

| ValueKind | Constant | Linear | Bezier |
|---|---|---|---|
| Scalar | yes | lerp | yes |
| Vec3 | yes | componentwise lerp | yes, componentwise value, shared time solve |
| Color | yes | componentwise lerp (encoded values), quantized by §2.3 | yes, componentwise, quantized by §2.3 |
| Quat | yes | slerp, shortest arc (§5) | no (`err:key.curve_not_allowed`) |
| Bool | yes | no | no |
| Int | yes | no | no |
| Frame | yes | no | no |

Discrete kinds (Bool, Int, Frame) accept only `Constant`. Keys of those kinds on other curves are refused with
`err:key.curve_not_allowed`. Quaternions do not accept Bezier, because a componentwise Bezier of unit quaternions is not
unit and has no defined normalization in ANI.

## 2. Bezier segments

### 2.1 Control points

For a Bezier segment from key `a` (value `v_a`, tangent handle `out_a`) to key `b` (value `v_b`, handle `in_b`):

```text
x1 = clamp(f64(out_a.dt), 0, Δ)          // time of the first control point, relative to t_a (dt is an integer TimeUs, model.md §1)
x2 = clamp(Δ + f64(in_b.dt), x1, Δ)     // time of the second control point; x2 >= x1 keeps x(s) monotone
y1 = v_a + out_a.dv                      // componentwise
y2 = v_b + in_b.dv                       // componentwise
```

`in_b.dt <= 0` and `out_a.dt >= 0` by the handle contract (model.md §1). The clamps make the time function monotone
for any stored handle; handles that need clamping are refused at command time (`err:curve.handle_out_of_range`, §2.3).

```noema curve.control_points
def curve.clamp :: f64 -> f64 -> f64 -> f64.
curve.clamp(X, Lo, Hi) := ( X < Lo -> Lo ; X > Hi -> Hi ; X ).

def curve.x1 :: f64 -> i64 -> f64.
curve.x1(Delta, OutDt) := curve.clamp(f64.of_int(OutDt), 0.0, Delta).

def curve.x2 :: f64 -> f64 -> i64 -> f64.
curve.x2(Delta, X1, InDt) := curve.clamp(Delta + f64.of_int(InDt), X1, Delta).

def curve.y1 :: f64 -> f64 -> f64.
curve.y1(Va, OutDv) := Va + OutDv.

def curve.y2 :: f64 -> f64 -> f64.
curve.y2(Vb, InDv) := Vb + InDv.
```

The block restates the four lines above (REQ-ANI-019). Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3. Values are finite (REQ-ANI-025). `y1` and `y2` are applied to each component of a Vec3 or Color value; `Delta` is `f64.of_int(t_b - t_a)`, exact because a clip duration is at most `MAX_CLIP_DURATION_US`, below 2^53. `clamp(X, Lo, Hi)` returns `Lo` when `X < Lo`, else `Hi` when `X > Hi`, else `X`.

### 2.2 Time solve (normative algorithm)

Given `τ` in `[0, Δ]`, find `s` in `[0, 1]` with `x(s) = τ` where

```text
u = 1 − s
x(s) = 3·u²·s·x1 + 3·u·s²·x2 + s³·Δ
x'(s) = 3·u²·x1 + 6·u·s·(x2 − x1) + 3·s²·(Δ − x2)
```

Constants: `EPS_X = 1e-7` (µs), `TOL_REL = 2^-46`, `NEWTON_MAX = 8`, `SLOPE_MIN = 1e-12`, `BISECT_MAX = 64`. The residual
tolerance of a segment of length `Δ` is

```text
tol(Δ) = max(EPS_X, TOL_REL × Δ)          (µs; TOL_REL × Δ is the stated function of Δ, ADR-0662)
```

```text
s := τ / Δ
repeat NEWTON_MAX times:
    f := x(s) − τ
    if |f| <= tol(Δ): return s
    d := x'(s)
    if |d| < SLOPE_MIN: break                     // go to bisection
    s := clamp(s − f / d, 0, 1)
lo := 0; hi := 1
repeat BISECT_MAX times:
    mid := (lo + hi) / 2
    f := x(mid) − τ
    if |f| <= tol(Δ): return mid
    if f < 0: lo := mid else hi := mid
return err:curve.solve_unconverged              // no value is returned; the caller reports the error
```

- Only `+ − × ÷` are used, so the result is bit-identical on every platform (contracts §10 rule 2).
- Termination is guaranteed: at most `NEWTON_MAX + BISECT_MAX + 1` evaluations of `x`.
- Accuracy: the tolerance grows with `Δ` because `x(s)` is evaluated from terms of magnitude `Δ`; its rounding error is below
  `2^-50 × Δ` (about 4 units in the last place of `Δ`, over the handful of operations of `x(s)`), so `TOL_REL = 2^-46` leaves a
  margin of 16 over that bound. A solve that reaches the end of the bisection without meeting `tol(Δ)` is `err:curve.solve_unconverged`,
  never a silently returned residual.

```noema curve.time_solve
def curve.tol_rel :: f64.
curve.tol_rel := 1.4210854715202004e-14.

def curve.tol :: f64 -> f64.
curve.tol(Delta) := ( Delta * curve.tol_rel > 1e-7 -> Delta * curve.tol_rel ; 1e-7 ).

def curve.x_of_s :: f64 -> f64 -> f64 -> f64 -> f64.
curve.x_of_s(X1, X2, Delta, S) :=
    U is 1.0 - S,
    ((((3.0 * (U * U)) * S) * X1) + (((3.0 * U) * (S * S)) * X2)) + ((S * S) * S) * Delta.

def curve.dx_of_s :: f64 -> f64 -> f64 -> f64 -> f64.
curve.dx_of_s(X1, X2, Delta, S) :=
    U is 1.0 - S,
    (((3.0 * (U * U)) * X1) + (((6.0 * U) * S) * (X2 - X1))) + ((3.0 * (S * S)) * (Delta - X2)).

def curve.solve :: f64 -> f64 -> f64 -> f64 -> result(f64).
curve.solve(X1, X2, Delta, Tau) := curve.newton(X1, X2, Delta, Tau, Tau / Delta, 0).

def curve.newton :: f64 -> f64 -> f64 -> f64 -> f64 -> u64 -> result(f64).
curve.newton(X1, X2, Delta, Tau, S, K) :=
    (   K == 8 -> curve.bisect(X1, X2, Delta, Tau, 0.0, 1.0, 0)
    ;   F is curve.x_of_s(X1, X2, Delta, S) - Tau,
        (   f64.abs(F) =< curve.tol(Delta) -> Ok(S)
        ;   D is curve.dx_of_s(X1, X2, Delta, S),
            (   f64.abs(D) < 1e-12 -> curve.bisect(X1, X2, Delta, Tau, 0.0, 1.0, 0)
            ;   curve.newton(X1, X2, Delta, Tau, curve.clamp(S - (F / D), 0.0, 1.0), K + 1) ) ) ).

def curve.bisect :: f64 -> f64 -> f64 -> f64 -> f64 -> f64 -> u64 -> result(f64).
curve.bisect(X1, X2, Delta, Tau, Lo, Hi, K) :=
    (   K == 64 -> err:curve.solve_unconverged
    ;   Mid is (Lo + Hi) / 2.0,
        F is curve.x_of_s(X1, X2, Delta, Mid) - Tau,
        (   f64.abs(F) =< curve.tol(Delta) -> Ok(Mid)
        ;   F < 0.0 -> curve.bisect(X1, X2, Delta, Tau, Mid, Hi, K + 1)
        ;   curve.bisect(X1, X2, Delta, Tau, Lo, Mid, K + 1) ) ).
```

The block restates the algorithm above with `NEWTON_MAX = 8` (`K == 8`), `BISECT_MAX = 64` (`K == 64`), `SLOPE_MIN = 1e-12` and `EPS_X = 1e-7`; `curve.tol_rel` is the `f64` `2^-46`, which has the exact decimal expansion `1.42108547152020037174224853515625e-14` and so is the same `f64` as the literal. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3. Values are finite (REQ-ANI-025). Powers and products are read from the left: `u²` is `u · u`, `s³` is `(s · s) · s`, and each sum is taken from the left. `Ok(S)` is the success variant and `err:curve.solve_unconverged` the failure of the prose; the failure is returned after the 64th bisection step, as in the prose. After the 8th Newton update the prose goes to bisection without testing the new `s`, and the block does the same.

### 2.3 Evaluation and handle bounds

Value at `s`:

```text
y(s) = u³·v_a + 3·u²·s·y1 + 3·u·s²·y2 + s³·v_b          (componentwise, u = 1 − s)
```

```noema curve.bezier_value
def curve.y_of_s :: f64 -> f64 -> f64 -> f64 -> f64 -> f64.
curve.y_of_s(Va, Y1, Y2, Vb, S) :=
    U is 1.0 - S,
    (((((U * U) * U) * Va) + (((3.0 * (U * U)) * S) * Y1)) + (((3.0 * U) * (S * S)) * Y2)) + (((S * S) * S) * Vb).
```

The block restates `y(s)` (REQ-ANI-019) for one component; a Vec3 or Color value applies it to each component with the one `s` of the time solve. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). Powers and products are read from the left: `u³` is `(u · u) · u`, `s³` is `(s · s) · s`, and the four-term sum is taken from the left, so the block fixes the bit pattern that AC-ANI-019.3 asks for.


Handle bounds (validated at command time): `out.dt ∈ [0, Δ]` and `in.dt ∈ [−Δ, 0]` for the segment they govern, and
`|out.dv|, |in.dv|` finite. A violation is `err:curve.handle_out_of_range` with details `{ segment, handle, limit }`.
Auto, Flat and Linear handles satisfy the bounds by construction (§3).

**Neighbour rule (normative).** A `Free` handle stores offsets relative to its key, so it is bound to its segment. Any command
that changes the times of keys (`key.insert`, `key.move`, `curve.scale_time`) re-checks every `Free` handle of the keys whose
segments it changes, using the new `Δ`. A handle that would leave its new bound is refused with `err:curve.handle_out_of_range`
(details: the neighbouring key); it is never clamped silently (ADR-0662 keeps this rule).

**Free handle policy by command (normative, DEF-ANI-R1-026).** Every command that changes a segment's `Δ` or its endpoints applies
one of two outcomes to the `Free` handles it touches: *refused* (the whole command fails with `err:curve.handle_out_of_range`, state
unchanged) or *preserved* (the handle keeps its offsets and governs the new segment unchanged). No command clamps a handle.

| Command | Segment change | Outcome for `Free` handles of the affected keys |
|---|---|---|
| `key.insert` | splits `a → b` into `a → new` and `new → b` | refused if `a.outgoing`, `b.incoming`, or the new key's own handles leave their new bounds |
| `anim.key_pose` (inserting entries) | the same split for each inserted key | refused for the whole command if any inserted key or neighbour handle leaves its bound |
| `anim.key_pose` (replacing values) | none (no time change) | preserved |
| `key.move` | both segments at the moved key change `Δ` | refused if a handle of either neighbour or of the moved key leaves its bound |
| `curve.scale_time` | every segment changes `Δ` | refused if any handle leaves its new bound |
| `key.delete` | merges `a → k` and `k → b` into `a → b` (longer) | preserved; the surviving handles govern the longer segment and stay within bound |
| `curve.simplify_commit` | removes keys, merging their segments | preserved, as for `key.delete` |
| `anim.bake_commit` | replaces every channel by fresh `Auto` keys | no `Free` handle remains |

`key.delete` and `curve.simplify_commit` never invalidate a handle, because a merged segment is longer than each segment it
replaces.

**Output clamping and colour quantization (normative, ADR-0662, ADR-0672).** A `Color` value is `[u8; 4]` (model.md §1), so a
segment or blend that produces a colour computes each component in `f64`, clamps it to `[0, 255]` and rounds it half to even to
the integer (contracts §10 rule 7): `q(y) = round_half_even(clamp(y, 0, 255))`. This applies to every Bezier and Linear colour
segment value (§2.2, §4) and to every colour blend step (blending.md §2, §3). An `IkTarget::Weight` value is clamped to `[0, 1]`
and not rounded. Scalar and Vec3 values are neither clamped nor rounded. Clamping and rounding apply to evaluated values, never to
stored keys; a stored colour key is already an integer in `0 ..= 255`, and a command payload colour with a component that is not
an integer or lies outside `0 ..= 255` is refused with `err:key.value_invalid` (errors.md).

```noema curve.color_quantize
def curve.q :: f64 -> u64.
curve.q(Y) := f64.round_half_even(curve.clamp(Y, 0.0, 255.0)).
```

The block restates `q(y) = round_half_even(clamp(y, 0, 255))` (ADR-0662, ADR-0672). `f64.round_half_even` converts a finite `f64` in `[0, 255]` to the nearest integer, a tie going to the even integer (contracts §10 rule 7); the result is in `0 ..= 255`. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). It is applied to each of the four components of a `Color`, in the order `r, g, b, a`.


### REQ-ANI-018 — Segment kinds follow the kind table

- **Statement:** A segment's `AnimCurve` is valid only for the value kinds of §1. Other combinations are refused at the command that creates them and reported by `validate.asset`.
- **Priority:** must

#### AC-ANI-018.1 — Refusals are exhaustive

- **Criterion:** For every `(ValueKind, AnimCurve)` pair (7 × 3 = 21 pairs), `key.insert` and `key.set_curve` accept exactly the pairs marked yes in §1 and refuse the rest with `err:key.curve_not_allowed`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, value_kind, all(C, anim_curve,
        holds((curve.kind_allows(K, C) -> is_ok(key.insert_result(K, C)) ; key.insert_result(K, C) == Err("key.curve_not_allowed")))
      & holds((curve.kind_allows(K, C) -> is_ok(key.set_curve_result(K, C)) ; key.set_curve_result(K, C) == Err("key.curve_not_allowed"))))).
evidence := exhaustive.
```

#### AC-ANI-018.2 — Neighbour handles are re-checked

- **Criterion:** For 1,000 random channels with `Free` handles, a `key.insert` that splits a segment whose previous key's outgoing handle exceeds the new `Δ` returns `err:curve.handle_out_of_range` and changes nothing; `key.delete` is accepted in 100 % of cases with the handles preserved; `key.move` and `curve.scale_time` that would leave a neighbour handle outside its segment are refused in 100 % of cases; an `anim.key_pose` that inserts such a key is refused with the same code and changes nothing; an `anim.key_pose` that only replaces values is accepted and leaves every handle equal (`PartialEq`).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, free_handle_channel_case,
        (holds(curve.insert_splits_out_of_bound(C)) => (holds(key.insert_result(C) == Err("curve.handle_out_of_range")) & (anim.channel_after_insert(C) ~~ anim.channel_before(C))))
      & (holds(is_ok(key.delete_result(C))) & (anim.free_handles_after_delete(C) ~~ anim.free_handles(C)))
      & (holds(curve.move_leaves_bound(C)) => holds(key.move_result(C) == Err("curve.handle_out_of_range")))
      & (holds(curve.scale_leaves_bound(C)) => holds(curve.scale_time_result(C) == Err("curve.handle_out_of_range")))
      & (holds(anim.key_pose_inserts_out_of_bound(C)) => (holds(anim.key_pose_result(C) == Err("curve.handle_out_of_range")) & (anim.channel_after_key_pose(C) ~~ anim.channel_before(C))))
      & (holds(anim.key_pose_only_replaces(C)) => (holds(is_ok(anim.key_pose_result(C))) & holds(anim.handles_after_key_pose(C) == anim.free_handles(C))))).
evidence := sampled(gen.FreeHandleChannelCase, 1000).
```

### REQ-ANI-019 — Bezier time solve is exact to a stated tolerance

- **Statement:** The time solve of §2.2 returns `s` with `|x(s) − τ| <= tol(Δ) = max(1e-7, 2^-46 × Δ)` µs for every `τ` in `[0, Δ]` and every valid handle, and returns `err:curve.solve_unconverged` instead of any other value when it cannot meet `tol(Δ)`, using only the listed constants.
- **Priority:** must

#### AC-ANI-019.1 — Residual bound on random segments

- **Criterion:** For 100,000 random segments (`Δ` in 1 to 3.6e9 µs, handles satisfying §2.3, `τ` uniform in `[0, Δ]`), every returned `s` satisfies `|x(s) − τ| <= tol(Δ)` and lies in `[0, 1]`, and every case that does not meet `tol(Δ)` returns `err:curve.solve_unconverged` (zero violations). Cases with `Δ` above 9 minutes are included.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, bezier_time_solve_case,
        (holds(is_ok(curve.solve(x1(C), x2(C), delta(C), tau(C))))
            => holds(curve.solve_residual(x1(C), x2(C), delta(C), tau(C)) =< curve.tol(delta(C))
                     and 0.0 =< curve.solve_s(x1(C), x2(C), delta(C), tau(C))
                     and curve.solve_s(x1(C), x2(C), delta(C), tau(C)) =< 1.0))
        & (holds((\+ is_ok(curve.solve(x1(C), x2(C), delta(C), tau(C)))))
            => holds(curve.solve(x1(C), x2(C), delta(C), tau(C)) == Err("curve.solve_unconverged")))).
evidence := sampled(gen.BezierTimeSolveCase, 100000).
```

#### AC-ANI-019.2 — Degenerate handles

- **Criterion:** For `x1 = 0`, `x2 = Δ` (linear time, zero slope at both ends) and for `x1 = x2 = Δ/2`, with `Δ` in `{1000 µs, 3.6e9 µs}`, the solve returns `s` with `|x(s) − τ| <= tol(Δ)` for 10,000 values of `τ` (for `Δ = 1000` µs the tolerance is `1e-7` µs).
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, degenerate_linear_case,
        (holds(degenerate_delta(P) == 1000.0 or degenerate_delta(P) == 3.6e9)
          => holds(is_ok(curve.solve(0.0, degenerate_delta(P), degenerate_delta(P), degenerate_tau(P)))
              and curve.solve_residual(0.0, degenerate_delta(P), degenerate_delta(P), degenerate_tau(P)) =< curve.tol(degenerate_delta(P)))))
    & all(P, degenerate_mid_case,
        (holds(degenerate_delta(P) == 1000.0 or degenerate_delta(P) == 3.6e9)
          => holds(is_ok(curve.solve(degenerate_delta(P) / 2.0, degenerate_delta(P) / 2.0, degenerate_delta(P), degenerate_tau(P)))
              and curve.solve_residual(degenerate_delta(P) / 2.0, degenerate_delta(P) / 2.0, degenerate_delta(P), degenerate_tau(P)) =< curve.tol(degenerate_delta(P))))).
evidence := [sampled(gen.DegenerateLinearCase, 10000), sampled(gen.DegenerateMidCase, 10000)].
```

#### AC-ANI-019.3 — Bit-identical solve

- **Criterion:** For 10,000 cases, the `f64` bit pattern of `s` and of `y(s)` is identical on native x86-64, native aarch64 and wasm32 builds (`to_bits`).
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(10000, bezier_time_solve_case)].
reference := [native_build("x86-64"), native_build("aarch64"), wasm32_build()].
tolerance := exact.
expect := [solve_bits_identical(reference), value_bits_identical(reference)].
```

## 3. Derived tangents

For key `k` with neighbours `k−1` and `k+1` (where they exist), per component, the **slope** `m_k` in value per µs:

```text
n = number of keys
m_k = 0                                          if n = 1
m_0 = (v_1 − v_0) / (t_1 − t_0)                  first key
m_{n−1} = (v_{n−1} − v_{n−2}) / (t_{n−1} − t_{n−2})   last key
m_k = (v_{k+1} − v_{k−1}) / (t_{k+1} − t_{k−1})  interior key
```

Handles for the mode of key `k` (only when the adjacent segment is Bezier; the handle not used by an adjacent Constant or
Linear segment is ignored):

| Mode | outgoing handle (governs `k → k+1`) | incoming handle (governs `k−1 → k`) |
|---|---|---|
| Auto | `dt = Δnext/3`, `dv = m_k · dt` | `dt = −Δprev/3`, `dv = m_k · dt` |
| Flat | `dt = Δnext/3`, `dv = 0` | `dt = −Δprev/3`, `dv = 0` |
| Linear | `dt = Δnext/3`, `dv = (v_{k+1} − v_k)/3` | `dt = −Δprev/3`, `dv = −(v_k − v_{k−1})/3` |
| Free(h) | `h.outgoing` | `h.incoming` |

`Δnext = t_{k+1} − t_k` and `Δprev = t_k − t_{k−1}`, as `f64`. Derived handles are computed when needed and never
stored (model.md `TangentMode`; ADR-0655). Auto never overshoots by design: it is the cubic Hermite with slope `m_k`
and no clamping, so a Bezier segment may overshoot the key values; this is documented, not a defect.

```noema curve.derived_tangents
def curve.slope :: u64 -> f64 -> f64 -> f64 -> f64 -> f64.
curve.slope(N, Vlo, Vhi, Tlo, Thi) := ( N == 1 -> 0.0 ; (Vhi - Vlo) / (Thi - Tlo) ).

def curve.out_handle_auto :: f64 -> f64 -> (f64, f64).
curve.out_handle_auto(DeltaNext, M) := Dt is DeltaNext / 3.0, (Dt, M * Dt).

def curve.in_handle_auto :: f64 -> f64 -> (f64, f64).
curve.in_handle_auto(DeltaPrev, M) := Dt is f64.neg(DeltaPrev / 3.0), (Dt, M * Dt).

def curve.out_handle_flat :: f64 -> (f64, f64).
curve.out_handle_flat(DeltaNext) := (DeltaNext / 3.0, 0.0).

def curve.in_handle_flat :: f64 -> (f64, f64).
curve.in_handle_flat(DeltaPrev) := (f64.neg(DeltaPrev / 3.0), 0.0).

def curve.out_handle_linear :: f64 -> f64 -> f64 -> (f64, f64).
curve.out_handle_linear(DeltaNext, Vk, Vnext) := (DeltaNext / 3.0, (Vnext - Vk) / 3.0).

def curve.in_handle_linear :: f64 -> f64 -> f64 -> (f64, f64).
curve.in_handle_linear(DeltaPrev, Vk, Vprev) := (f64.neg(DeltaPrev / 3.0), f64.neg((Vk - Vprev) / 3.0)).
```

The block restates the slope formulas and the Auto, Flat and Linear rows of the table above (REQ-ANI-020), per component. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). `curve.slope(N, Vlo, Vhi, Tlo, Thi)` is `m_k` for `N` keys: `0` when `N = 1`; otherwise the quotient of the value difference and the time difference of the two keys that the formulas name, which are `(0, 1)` for the first key, `(n−2, n−1)` for the last and `(k−1, k+1)` for an interior key. Times are `f64.of_int` of the integer `TimeUs` values, and `Δnext`, `Δprev` of the integer differences. The incoming handles negate the quotient `Δprev / 3` and `(v_k − v_{k−1}) / 3` exactly (`f64.neg`), so an equal pair of values gives `−0.0` for `dv`, which is the sign the text's `−(…)` produces; the negation is exact (`f64.neg`, not `0.0 − x`), so the stored value keeps that sign.


### REQ-ANI-020 — Tangent modes are normative

- **Statement:** Auto, Flat and Linear handles are exactly the formulas of §3, computed from key times and values only, and Free handles are used as stored.
- **Priority:** must

#### AC-ANI-020.1 — Auto handles on a three-key curve

- **Criterion:** Keys at 0, 1000, 2000 µs with values 0, 10, 0 give, for key 1, `m = 0` and handles `out = (333.333…, 0)`, `in = (−333.333…, 0)`; for keys at 0, 1000, 3000 µs with values 0, 10, 30, key 1 has `m = (30 − 0)/(3000 − 0) = 0.01`, `out = (666.666…, 6.666…)` and `in = (−333.333…, −3.333…)`. Zero differences in `f64` bits against the formulas.
- **Verification:** unit
- **Class:** exact

```formal
statement := (curve.slope(3, 0.0, 0.0, 0.0, 2000.0) ~~ 0.0)
    & (curve.out_handle_auto(1000.0, curve.slope(3, 0.0, 0.0, 0.0, 2000.0)) ~~ (1000.0 / 3.0, 0.0))
    & (curve.in_handle_auto(1000.0, curve.slope(3, 0.0, 0.0, 0.0, 2000.0)) ~~ (f64.neg(1000.0 / 3.0), 0.0 * f64.neg(1000.0 / 3.0)))
    & (curve.slope(3, 0.0, 30.0, 0.0, 3000.0) ~~ 0.01)
    & (curve.out_handle_auto(2000.0, curve.slope(3, 0.0, 30.0, 0.0, 3000.0)) ~~ (2000.0 / 3.0, 0.01 * (2000.0 / 3.0)))
    & (curve.in_handle_auto(1000.0, curve.slope(3, 0.0, 30.0, 0.0, 3000.0)) ~~ (f64.neg(1000.0 / 3.0), 0.01 * f64.neg(1000.0 / 3.0))).
evidence := [concrete, concrete, concrete, concrete, concrete, concrete].
```

#### AC-ANI-020.2 — Linear mode lies on the chord

- **Criterion:** For 1,000 random key triples, the Linear-mode handle points lie on the chords to the neighbouring keys within `1e-12` relative error.
- **Verification:** property
- **Class:** approximate
- **Formal:** ? "within 1e-12 relative error" does not say what the error is relative to: the handle's own value, the chord value at that time, or the value span of the two keys. Which magnitude is the base of the relative error?

#### AC-ANI-020.3 — Free handle canonical round trip

- **Criterion:** A key with a `Free` handle whose `dt` values are integers of `TimeUs` and whose `dv` values are finite round-trips through canonical encoding with byte-identical output on native and wasm32 builds, and two equal documents have equal `ContentHash` values (zero differences).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [key_with_free_handle(integer_dt, finite_dv)].
forward := [canonical_encode(channel_keys)].
backward := [canonical_decode(encoded_bytes)].
expect := [encoded_bytes_identical(native, wasm32), equal_documents_have_equal_content_hash].
```

## 4. Constant and Linear segments

- `Constant`: `value(τ) = v_a`, for every `τ` in `[0, Δ)`.
- `Linear` for Scalar, Vec3 and Color: `value(τ) = v_a + (v_b − v_a) · (τ / Δ)`, componentwise, with `τ / Δ` computed as one `f64` division.
  For Color the result is then quantized by §2.3 (`q(·)`).

```noema curve.linear_segment
def curve.lerp :: f64 -> f64 -> f64 -> f64 -> f64.
curve.lerp(Va, Vb, Tau, Delta) := Va + ((Vb - Va) * (Tau / Delta)).

def curve.lerp_color :: f64 -> f64 -> f64 -> f64 -> u64.
curve.lerp_color(Va, Vb, Tau, Delta) := curve.q(curve.lerp(Va, Vb, Tau, Delta)).
```

The block restates the `Linear` row of §4 for one component (REQ-ANI-021): one division `τ / Δ`, then the product, then the sum. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). A Color component is converted to `f64` exactly before the call and quantized by `curve.q`. `Constant` is the value `v_a` unchanged.

- `Linear` for Quat: the rule of §5.

### REQ-ANI-021 — Constant and Linear formulas are exact

- **Statement:** Constant and Linear segment values are the formulas of §4 with a single correctly rounded division for the parameter.
- **Priority:** must

#### AC-ANI-021.1 — Endpoints and midpoint

- **Criterion:** For 10,000 random scalar segments, the value at `τ = 0` equals `v_a` and the value at `τ = Δ` equals `v_b` (both reached by the hold rule, so exact), and the value at `τ = Δ/2` equals `v_a + (v_b − v_a) · 0.5` in `f64` bits, zero differences.
- **Verification:** unit
- **Class:** exact
- **Formal:** ? "random scalar segments" does not say which segment kinds are drawn. The midpoint value v_a + (v_b − v_a) · 0.5 holds for Linear segments (section 4), but a Constant segment's midpoint is v_a. Should the criterion draw Linear segments only, or is a Constant case meant to be excluded from this claim?

## 5. Quaternion interpolation

For unit quaternions `a` and `b` (components `(x, y, z, w)`) and parameter `s = τ/Δ` in `[0, 1]`:

```text
d = a · b                                          (4-component dot)
if d < 0: b := −b; d := −d                         // shortest arc; sign is restored by the rule
if s = 0: return a                                 // endpoint rule: returned as stored, no arithmetic, bit-exact
if s = 1: return b                                 // the sign-adjusted b of the shortest-arc step, bit-exact
if d > 1 − limit.geo_slerp_parallel_eps:      // the one parallel epsilon, geometry/tolerances.md
    q = normalize(a + (b − a) · s)                 // nlerp fallback near identity
else:
    θ = acos(d)                                    // transcendental of contracts §10 rule 3
    q = ( sin((1 − s)·θ) · a + sin(s·θ) · b ) / sin(θ)
q is passed through the band rule `curve.quat_band`: when | |q| − 1 | > 1e-12 it is `normalize(q)`, otherwise it keeps the bits of the formulas
```

```noema curve.quat_interp
def curve.dot4 :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64.
curve.dot4((Ax, Ay, Az, Aw), (Bx, By, Bz, Bw)) := (((Ax * Bx) + (Ay * By)) + (Az * Bz)) + (Aw * Bw).

def curve.quat_neg :: (f64, f64, f64, f64) -> (f64, f64, f64, f64).
curve.quat_neg((X, Y, Z, W)) := (f64.neg(X), f64.neg(Y), f64.neg(Z), f64.neg(W)).

def curve.quat_normalize :: (f64, f64, f64, f64) -> (f64, f64, f64, f64).
curve.quat_normalize((X, Y, Z, W)) :=
    N is f64.sqrt(curve.dot4((X, Y, Z, W), (X, Y, Z, W))),
    (X / N, Y / N, Z / N, W / N).

def curve.quat_interp :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64 -> (f64, f64, f64, f64).
curve.quat_interp(A, B, S) :=
    D is curve.dot4(A, B),
    curve.quat_band(
    (   D < 0.0 -> curve.quat_interp_arc(A, curve.quat_neg(B), f64.neg(D), S)
    ;   curve.quat_interp_arc(A, B, D, S) )).

def curve.quat_band :: (f64, f64, f64, f64) -> (f64, f64, f64, f64).
curve.quat_band(Q) :=
    L is f64.sqrt(curve.dot4(Q, Q)),
    (   f64.abs(L - 1.0) > 1e-12 -> curve.quat_normalize(Q)
    ;   Q ).

def curve.quat_interp_arc :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64 -> f64 -> (f64, f64, f64, f64).
curve.quat_interp_arc(A, B, D, S) :=
    (   S == 0.0 -> A
    ;   S == 1.0 -> B
    ;   D > 1.0 - limit.geo_slerp_parallel_eps -> curve.quat_normalize(curve.quat_nlerp_sum(A, B, S))
    ;   Theta is f64.acos(D),
        curve.quat_slerp_sum(A, B, S, Theta) ).

def curve.quat_nlerp_sum :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64 -> (f64, f64, f64, f64).
curve.quat_nlerp_sum((Ax, Ay, Az, Aw), (Bx, By, Bz, Bw), S) :=
    (Ax + ((Bx - Ax) * S), Ay + ((By - Ay) * S), Az + ((Bz - Az) * S), Aw + ((Bw - Aw) * S)).

def curve.quat_slerp_sum :: (f64, f64, f64, f64) -> (f64, f64, f64, f64) -> f64 -> f64 -> (f64, f64, f64, f64).
curve.quat_slerp_sum((Ax, Ay, Az, Aw), (Bx, By, Bz, Bw), S, Theta) :=
    Wa is f64.sin((1.0 - S) * Theta),
    Wb is f64.sin(S * Theta),
    Sn is f64.sin(Theta),
    (((Wa * Ax) + (Wb * Bx)) / Sn, ((Wa * Ay) + (Wb * By)) / Sn, ((Wa * Az) + (Wb * Bz)) / Sn, ((Wa * Aw) + (Wb * Bw)) / Sn).
```

The block restates the pseudocode above (REQ-ANI-022, AC-ANI-022.3), with the quaternion as the tuple `(x, y, z, w)`. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). The dot product sums the components in the order `x, y, z, w` from the left (REQ-ANI-024). `curve.quat_interp` negates `b` and `d` when `d < 0`, returns `a` for `s = 0` and the sign-adjusted `b` for `s = 1` without arithmetic, uses the nlerp branch when `d > 1 − 1e-9` (`QUAT_NLERP_DOT`) and otherwise the slerp branch. In the nlerp branch `(b − a) · s` is formed per component, added to `a`, and `normalize` divides each component by `sqrt(p · p)`. In the slerp branch the two weights and `sin(θ)` are computed once each and the quotient is taken per component of the weighted sum. The band rule of the last line of the pseudocode is in the block as `curve.quat_band`: it applies `normalize` only when `| |q| − 1 | > 1e-12`, and otherwise keeps the result of the formulas, so a result already in the band keeps its bits.


- `normalize(p) = p / sqrt(p · p)`, using `sqrt` (correctly rounded). `sqrt(p·p) = 0` is impossible for a valid input.
- This is the slerp of GEO's `Transform::lerp` (GEO REQ-GEO-004) with the same shortest-arc rule, so animated and
  geometric interpolation agree.
- Blending (blending.md §2) reuses the same function.

### REQ-ANI-022 — Quaternion slerp is shortest-arc and unit

- **Statement:** Quaternion segment and blend interpolation follow §5: shortest arc, unit output within `1e-12`, `s = 0` returns `a` exactly, and `s = 1` returns `b` or `−b` (the sign of the shortest-arc rule; both are the same rotation).
- **Priority:** must

#### AC-ANI-022.1 — Shortest arc

- **Criterion:** For 10,000 random pairs of unit quaternions, the result for `s = 0.5` has `d(result, a) <= d(result, −a)`, where `d` is the 4-component Euclidean distance; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unit_quat_pair,
        holds(curve.dist4(curve.quat_interp(pair.first(P), pair.second(P), 0.5), pair.first(P))
              =< curve.dist4(curve.quat_interp(pair.first(P), pair.second(P), 0.5), curve.quat_neg(pair.first(P))))).
evidence := sampled(gen.UnitQuatPair, 10000).
```

#### AC-ANI-022.2 — Unit output and endpoints

- **Criterion:** For 10,000 random pairs and `s` in `{0.25, 0.5, 0.75}`, the result `q` satisfies `| |q| − 1 | <= 1e-12` (tolerance 1e-12 in the Euclidean norm of `f64` components). Endpoints are exact and are checked by AC-ANI-022.3.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(P, unit_quat_pair,
        holds(f64.abs(curve.norm4(curve.quat_interp(pair.first(P), pair.second(P), 0.25)) - 1.0) =< 1.0e-12)
      & holds(f64.abs(curve.norm4(curve.quat_interp(pair.first(P), pair.second(P), 0.5)) - 1.0) =< 1.0e-12)
      & holds(f64.abs(curve.norm4(curve.quat_interp(pair.first(P), pair.second(P), 0.75)) - 1.0) =< 1.0e-12)).
evidence := sampled(gen.UnitQuatPair, 10000).
```

#### AC-ANI-022.3 — Endpoints are bit-exact

- **Criterion:** For 10,000 random pairs (including pairs with `a · b < 0`), `s = 0` returns `a` and `s = 1` returns `b`, or `−b` when `a · b < 0`, componentwise in `f64` bits; zero differences in every case (the endpoint rule of §5 returns stored values without arithmetic).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, unit_quat_pair,
        (curve.quat_interp(pair.first(P), pair.second(P), 0.0) ~~ pair.first(P))
      & (curve.quat_interp(pair.first(P), pair.second(P), 1.0) ~~ (curve.dot4(pair.first(P), pair.second(P)) < 0.0 -> curve.quat_neg(pair.second(P)) ; pair.second(P)))).
evidence := sampled(gen.UnitQuatPair, 10000).
```

## 6. Key reduction (`curve.simplify`)

Key reduction removes keys whose removal changes the linear reconstruction by at most a tolerance. It applies only when
every segment of the channel is `Linear`; a channel with any `Constant` or `Bezier` segment is refused
(`err:curve.simplify_requires_linear`), because reconstruction of those depends on the step rule or on handles.
Bake (drivers.md §3) is the way to reduce such channels.

Input: points `P_i = (t_i, v_i)` for the `n` keys in time order, `2 <= n <= MAX_SIMPLIFY_POINTS` (8,192). Tolerance `tol`
(finite, `0 <= tol <= 1e6`, value units).

The algorithm runs in the `CurveSimplify` job (ADR-0664); the command validates the point count and tolerance before the job
starts, and the commit applies the removed keys.

Algorithm: Ramer–Douglas–Peucker with an explicit stack, keeping the first and last points:

```text
keep[0] = keep[n−1] = true; stack = [(0, n−1)]
while stack non-empty:
    (a, b) = pop
    for i in a+1 .. b−1 (ascending):
        e_i = max over components c of | v_i[c] − interp_i[c] |,
              interp_i = v_a + (v_b − v_a) · ((t_i − t_a) / (t_b − t_a))     // linear in time
    (m, e_m) = the first index of maximal e_i (ties: lowest index)
    if e_m > tol: keep[m] = true; push (a, m) and (m, b)
// removed keys are deleted; kept keys keep their values; all kept segments become Linear
```

```noema curve.simplify
def curve.rdp_interp :: array(f64) -> array(f64) -> f64 -> f64 -> f64 -> array(f64).
curve.rdp_interp(Va, Vb, Ti, Ta, Tb) :=
    array.zip_with(Va, Vb, [Xa, Xb] => Xa + ((Xb - Xa) * ((Ti - Ta) / (Tb - Ta)))).

def curve.max_abs_diff :: array(f64) -> array(f64) -> f64.
curve.max_abs_diff(V, W) :=
    array.fold(array.zip_with(V, W, [X, Y] => f64.abs(X - Y)), 0.0, [Acc, E] => ( E > Acc -> E ; Acc )).

def curve.rdp_split :: array(array(f64)) -> array(f64) -> u64 -> u64 -> f64 -> option(u64).
curve.rdp_split(Values, Times, A, B, Tol) :=
    (   B =< A + 1 -> None()
    ;   M is curve.rdp_first_max(Values, Times, A, B, A + 1, A + 1, f64.neg(1.0)),
        (   curve.rdp_error_at(Values, Times, A, B, M) > Tol -> Some(M) ; None() ) ).

def curve.rdp_first_max :: array(array(f64)) -> array(f64) -> u64 -> u64 -> u64 -> u64 -> f64 -> u64.
curve.rdp_first_max(Values, Times, A, B, I, Best, BestE) :=
    (   I >= B -> Best
    ;   E is curve.rdp_error_at(Values, Times, A, B, I),
        (   E > BestE -> curve.rdp_first_max(Values, Times, A, B, I + 1, I, E)
        ;   curve.rdp_first_max(Values, Times, A, B, I + 1, Best, BestE) ) ).

def curve.rdp_error_at :: array(array(f64)) -> array(f64) -> u64 -> u64 -> u64 -> f64.
curve.rdp_error_at(Values, Times, A, B, I) :=
    curve.max_abs_diff(array.get(Values, I),
        curve.rdp_interp(array.get(Values, A), array.get(Values, B), array.get(Times, I), array.get(Times, A), array.get(Times, B))).

def curve.rdp_keep :: array(array(f64)) -> array(f64) -> u64 -> u64 -> f64 -> array(u64).
curve.rdp_keep(Values, Times, A, B, Tol) :=
    case(curve.rdp_split(Values, Times, A, B, Tol),
         [ None() => []
         , Some(M) => array.concat(array.concat(curve.rdp_keep(Values, Times, A, M, Tol), [M]), curve.rdp_keep(Values, Times, M, B, Tol)) ]).

def curve.simplify_keep :: array(array(f64)) -> array(f64) -> f64 -> array(u64).
curve.simplify_keep(Values, Times, Tol) :=
    N is array.len(Times),
    array.concat(array.concat([0], curve.rdp_keep(Values, Times, 0, N - 1, Tol)), [N - 1]).
```

The block restates the reduction above (REQ-ANI-023); `curve.simplify_keep` returns the indices of the kept keys in ascending order, and the removed keys are the others. Arithmetic on `f64` follows the float rule of `traceability/mechanical-forms.md` section 2; `f64.of_int` converts an integer exactly, and `f64.abs`, `f64.neg`, `f64.sqrt`, `f64.acos` and `f64.sin` are the functions of contracts §10 rules 2 and 3 (`f64.neg` flips the sign bit). Values are finite (REQ-ANI-025). For each interior index `i` of the range `(a, b)`, in ascending order, `e_i` is the largest over the components, taken in component order, of `|v_i[c] − interp_i[c]|`; the maximum keeps the first index among equal errors (`E > BestE` is strict, so the lowest index wins), and a key is kept only when `e_m > tol` (strict). The ranges `(a, m)` and `(m, b)` are independent of each other, so the order in which the stack of the pseudocode pops them does not change the set of kept keys, and the block recurses instead of keeping a stack. The pseudocode reads `interp_i` as `v_a + (v_b − v_a) · ((t_i − t_a) / (t_b − t_a))`: one division of the two time differences, then the product and the sum, as in the `τ / Δ` form of §4.

- The reconstruction error of the result, measured at the **removed key times** against the original polyline, is at
  most `tol` by construction: every removed point is within `tol` of the chord that replaced it.
- Complexity: one evaluation is one index `i` of the inner loop, that is one computation of `e_i` (one interpolation and one
  maximum over the components). The worst case is `(n − 2)(n − 1) / 2` evaluations, the count of §6.2, which is 33,542,145 for
  `n = 8,192`; it is O(n²). The typical case is O(n log n). The loose bound `n²` (67,108,864 for `n = 8,192`) is not the count
  and is not used for any budget.
- Kept keys keep their ids (commands never reassign ids); removed keys' ids are released (not reused, contracts §6.1).

### REQ-ANI-023 — Key reduction respects its tolerance

- **Statement:** `curve.simplify` removes only keys that lie within `tol` of the reconstruction from the kept keys, keeps the first and last keys, and keeps every key whose removal would exceed `tol`.
- **Priority:** must

#### AC-ANI-023.1 — Error bound

- **Criterion:** For 2,000 random polylines (`n` in 2 to 512, `tol` in 0 to 0.5), every removed key lies within `tol` (per component, absolute) of its chord in the reduced key set, zero violations; the first and last keys are always kept.
- **Verification:** property
- **Class:** approximate
- **Tolerance:** `tol` plus `1e-12` absolute for rounding.

```formal
statement := all(C, polyline_case,
        holds(2 =< array.len(times(C)) and array.len(times(C)) =< 512 and 0.0 =< tolerance(C) and tolerance(C) =< 0.5)
        => (holds(array.contains(curve.simplify_keep(values(C), times(C), tolerance(C)), 0))
            & holds(array.contains(curve.simplify_keep(values(C), times(C), tolerance(C)), array.len(times(C)) - 1))
            & all(I, u64, (holds(array.any(curve.removed_keys(C), Same(I))) => holds(curve.chord_error_in_reduced(C, I) =< tolerance(C) + 1.0e-12))))).
evidence := sampled(gen.PolylineCase, 2000).
```

#### AC-ANI-023.2 — Input bound

- **Criterion:** `curve.simplify` on 8,193 keys returns `err:curve.simplify_limit`; on 8,192 keys it returns `Ok`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(curve.simplify_on(8193) == Err("curve.simplify_limit"))
    & holds(is_ok(curve.simplify_on(8192))).
evidence := [concrete, concrete].
```

#### AC-ANI-023.3 — Step and unit bounds

- **Criterion:** For 500 random polylines with `n` in 2 to 8,192 keys, the reduction of §6.2 examines at most `(n − 2)(n − 1) / 2` units in total, every step examines at most 8,190 units, and every step is within `JOB_STEP_BUDGET_UNITS` = 2^20; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, polyline_keys_case,
        holds(2 =< array.len(times(C)) and array.len(times(C)) =< 8192)
        => (holds(curve.total_units(C) * 2 =< (array.len(times(C)) - 2) * (array.len(times(C)) - 1))
      & all(U, u64, (holds(array.any(curve.step_units(C), Same(U))) => holds(U =< 8190 and U =< 1048576))))).
evidence := sampled(gen.PolylineKeysCase, 500).
```

### 6.1 Job output (normative, ADR-0664)

### type:SimplifyOutput

- **Owner:** ANI

The output of the `CurveSimplify` job: the ids of the keys that the reduction removes, in key order. Kept keys are not listed.
The job payload holds the channel's keys by value, in canonical bytes (rulings-r1 R2.7); `curve.simplify_commit` checks the
`ContentHash` of those keys against the channel's current keys (`err:anim.bake_stale`).

```rust
pub struct SimplifyOutput {
    pub removed: Vec<Id<Keyframe>>,        // key order; empty when nothing is removed
}
```

### 6.2 Units and step bound (normative, ADR-1070)

- **Unit:** one key point examined by the reduction, that is one index `i` of the inner loop of one popped range `(a, b)`.
- **Step:** one popped range. A step examines `b − a − 1` units, which is at most `n − 2 <= 8,190` for `n <= 8,192` keys (the first pop), below
  `JOB_STEP_BUDGET_UNITS` = 2^20 (ADR-1054). The reduction therefore never runs a step over the budget.
- **Total:** the units of one job are the sum of `b − a − 1` over all pops. Let `T(s)` be the largest such sum for a range with
  `s` interior points. A pop removes one point and splits the other `s − 1` between two sub-ranges, so `T(s) <= s + max over
  x + y = s − 1 of (T(x) + T(y))`. With `T(s) <= s(s + 1) / 2` (true for `s = 0`), convexity puts the maximum at `x = s − 1, y = 0`,
  which gives `T(s) <= s(s + 1) / 2`. With `s = n − 2` interior points the total is at most `(n − 2)(n − 1) / 2`, which is
  33,542,145 for `n = 8,192`. This is the largest reduction request's unit count (limits.md §5).

```noema curve.simplify_units
def curve.simplify_max_units :: u64 -> u64.
curve.simplify_max_units(N) := ((N - 2) * (N - 1)) / 2.

def curve.simplify_step_units :: u64 -> u64 -> u64.
curve.simplify_step_units(A, B) := (B - A) - 1.
```

The block restates the unit count of one pop and the bound `(n − 2)(n − 1) / 2` of §6.2 (REQ-ANI-023, AC-ANI-023.3) in exact integer arithmetic on `u64`. The division is exact because `(n − 2)(n − 1)` is a product of consecutive integers, hence even, and `n >= 2`, so both operands are non-negative.


## 7. Determinism and order

- All evaluation uses the formulas and constants of this file. A decision that depends on a comparison of two `f64`
  values (the nlerp threshold, the slope threshold, the tie of §6) uses the stated comparison and the lowest index.
- Evaluation of one value never depends on any other channel, which makes channel order irrelevant (model.md REQ-ANI-005).

### REQ-ANI-024 — Evaluation order is fixed

- **Statement:** Every reduction, solve and sum over components runs in the order stated here (components `x, y, z, w` or
  `r, g, b, a`, keys in time order, ties to the lowest index), so no thread count or platform changes the result.
- **Priority:** must

#### AC-ANI-024.1 — Parallel equals sequential

- **Criterion:** Bake and evaluate 500 random clips with 1 and 8 worker threads; outputs are equal in every `f64` bit pattern, zero differences.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(500, random_clip)].
reference := [bake_and_evaluate(threads(1))].
tolerance := exact.
expect := [bits_identical(bake_and_evaluate(threads(8)), bake_and_evaluate(threads(1)))].
```

### REQ-ANI-025 — Non-finite values are refused

- **Statement:** A key value, handle, tolerance, slope or time that is NaN or infinite is refused at its boundary, and no evaluation produces a non-finite value from finite inputs.
- **Priority:** must

#### AC-ANI-025.1 — Boundary refusal

- **Criterion:** Keys or handles with NaN, `+inf` or `−inf` in any component are refused with `err:key.value_invalid` or `err:curve.handle_out_of_range`, in 100 % of 1,000 cases; `tol` = NaN is refused with `err:curve.tolerance_invalid`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(C, nonfinite_key_case, holds(cmd:key.insert(C) == Err("key.value_invalid")))
        & all(C, nonfinite_handle_case, holds(cmd:curve.set_tangents(C) == Err("key.value_invalid")))
        & holds(cmd:curve.simplify(anim.fixture_channel(), f64.nan()) == Err("curve.tolerance_invalid")).
evidence := [sampled(gen.NonFiniteKeyCase, 1000), sampled(gen.NonFiniteHandleCase, 1000), concrete].
```

#### AC-ANI-025.2 — Finite outputs from finite inputs

- **Criterion:** For 100,000 random valid segments, the evaluated value is finite in every case (zero non-finite results).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, valid_segment_case,
        holds(curve.valid_segment(C)) => holds(curve.value_finite(curve.segment_value(C)))).
evidence := sampled(gen.ValidSegmentCase, 100000).
```

## 8. Constants

| Name | Value | Use |
|---|---|---|
| `EPS_X` | 1e-7 µs | Bezier time solve tolerance floor (§2.2) |
| `TOL_REL` | 2^-46 | Bezier time solve tolerance per unit of `Δ` (§2.2, ADR-0662) |
| `NEWTON_MAX` | 8 | Newton iterations (§2.2) |
| `SLOPE_MIN` | 1e-12 | derivative threshold (§2.2) |
| `BISECT_MAX` | 64 | bisection iterations (§2.2) |
| `QUAT_NLERP_DOT` | 1 − `limit.geo_slerp_parallel_eps` (`1e-12`) | nlerp threshold (§5); the value is defined once in `geometry/tolerances.md` |
| `MAX_SIMPLIFY_POINTS` | 8,192 | key reduction input bound (§6) |

These constants are also listed in [limits.md](limits.md).
