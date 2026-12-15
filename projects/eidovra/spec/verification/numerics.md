# Numerical stability, tolerance classes and comparison

Owner: VER. Subsystem index: [index.md](index.md). The domain numerics rules (f64, libm, no FMA,
no NaN in state, fixed reduction trees) are fixed by contracts §10 and ADR-0008. This file defines
how tests compare results and how numerical stability is tested.

## 1. Tolerance classes

Every acceptance criterion in the specification has one class. The class decides the comparison.

| Class | Comparison | Where a result is compared | Required in the criterion |
|---|---|---|---|
| `exact` | Bit equality of the canonical encoding, or `f64::to_bits` equality for scalar values | Integers, raster pixels, canonical bytes, hashes, identifiers, error codes, counts, ordering | Nothing further |
| `approximate` | `within(actual, expected, ToleranceSpec)` or `ulp_distance(actual, expected) <= N` | Continuous domain results: transforms, curves, solver residuals, physics steps, preview geometry | The tolerance, as `abs`, `rel` or ulp bound, written in the `Criterion` |
| `subjective` | Rubric scoring by a human reviewer, recorded in a `ReviewRecord` | Visual quality of renders | Rubric name, reference material, and a paired `exact` or `approximate` AC under the same requirement |

## 2. Comparison functions

These functions are test-only code in `eidovra-conformance` (dependency of every test crate). They
are written with `+ − × ÷ abs max` only, which are correctly rounded IEEE operations (contracts §10
rule 2), so the comparator itself is deterministic on every platform.

`type:ToleranceSpec` (absolute and relative tolerance) and `type:PixelDelta` (the result of a pixel
comparison) are defined in [types.md](types.md). The functions are:

```rust
impl ToleranceSpec {
    /// Returns `None` when `abs` or `rel` is negative, NaN or infinite.
    pub fn new(abs: f64, rel: f64) -> Option<ToleranceSpec>;
    pub fn abs(&self) -> f64;
    pub fn rel(&self) -> f64;
}

/// True when `|actual - expected| <= abs + rel * max(|actual|, |expected|)`.
/// Returns false when either argument is NaN or infinite.
pub fn within(actual: f64, expected: f64, spec: ToleranceSpec) -> bool {
    if !actual.is_finite() || !expected.is_finite() {
        return false;
    }
    let diff = (actual - expected).abs();
    let scale = actual.abs().max(expected.abs());
    diff <= spec.abs() + spec.rel() * scale
}

/// Distance in units in the last place between two finite `f64` values, by the ordered key of §3.
/// Defined for every pair of finite values, including pairs of different signs.
/// Returns `None` only when either argument is NaN or infinite.
pub fn ulp_distance(a: f64, b: f64) -> Option<u64>;

/// Per-channel comparison of two canonical pixel buffers of equal size.
pub fn pixel_delta(a: &[u8], b: &[u8]) -> PixelDelta;
```

`pixel_delta` panics only in test code, and only when the lengths differ; the comparison of golden
records checks lengths first (golden-snapshot-subjective.md §2) so that the panic is unreachable in
a passing run.

### 2.1 Default tolerances

| Name | `abs` | `rel` | Used for |
|---|---|---|---|
| `TOL_IDENTITY` | 1e-12 | 1e-12 | Pure algebraic identities: quaternion norm after normalisation, transform inverse composition, bezier evaluation at a key, and the scale sweep of §4.1 (never scaled by `s`) |
| `TOL_SOLVER` | 1e-9 | 1e-9 | Iterative solvers (IK residual, simulation position residual) where the owner states no tighter bound |

There is no pixel tolerance. The GPU renderer and the canonical renderer agree bit for bit on every
pixel after the quantization boundary (ADR-0016), so a GPU result is compared with `pixel_delta` and
must have zero mismatched pixels (golden-snapshot-subjective.md §2, AC-VER-009.3, AC-VER-017.7). The
former `TOL_PREVIEW_PIXEL` is withdrawn for that reason.

An owner may state a tighter tolerance in its own AC. An owner may not state a looser one without a
new ADR. The defaults are the values a test uses when the owner's AC names a class but no number,
and the spec validator rejects an `approximate` criterion with no number (AC-VER-005.2).

## 3. ULP semantics

`ulp_distance(a, b)` maps each finite `f64` to an ordered integer `key(x) = bits(x)` when the sign
bit is clear and `key(x) = -(bits(x) & 0x7FFF_FFFF_FFFF_FFFF)` when it is set, computes
`|key(a) − key(b)|` in `i128`, and returns it as `u64`. `+0.0` and `-0.0` both map to key `0`, so
their distance is `0`. The key is monotone in the value, so the distance is the count of
representable finite values between the two arguments, counting one of them. Examples: the distance
of `0.0` and `5e-324` is `1`; the distance of `-5e-324` and `5e-324` is `2`; the distance of `1.0`
and `-1.0` is `2 · bits(1.0)`, which fits in `u64`. The function is exact and symmetric and defined for
every pair of finite values of any sign.

ULP distance is used only where a relative tolerance is ill-suited: values near zero where the
result is a difference of nearly equal numbers. Every ULP bound in a criterion states its `N`.

## 4. Numerical stability tests

A stability test checks an operation over inputs chosen to expose ill-conditioning, scale and
platform-dependent evaluation. Each test has:

1. **Scale sweep.** For an operation `f` that is equivariant under scaling of its continuous inputs
   (for example `f(s·x) = s·f(x)` for a length), inputs are multiplied by `s ∈ {1e-6, 1, 1e6}`
   and the equality is checked by the single formula
   `within(f(s·x), s·f(x), TOL_IDENTITY)`. `TOL_IDENTITY` is not scaled by `s`. The same formula
   is used by AC-VER-005.3 and nowhere else.
2. **Extreme set.** Inputs drawn from `{0.0, -0.0, 5e-324, 2.2250738585072014e-308, 1e-150, 1.0,
   1e150, 1e300}` combined pairwise; the output is finite or a typed error, never NaN or infinity
   (contracts §10 rule 4).
3. **Cancellation set.** Pairs `(a, b)` that subtract nearly equal values, with `k ∈ {1, 2, 4, 8}`:
   - for each nonzero anchor `a` in `{1.0, -3.5, 1e-150, 1e150, 1e300}` (magnitudes from `1e-150` to
     `1e300`), `ε = 2^-52·|a|` and `b = a + k·ε`;
   - for the zero anchor, `a = 0.0` and `b = k·5e-324`, whose difference is exact.
   The reference is computed in the test crate without calling production code. For a nonzero
   anchor it is the error-free pair `(hi, lo)` of `b − a` produced by the TwoSum algorithm, so that
   `hi + lo` is the exact difference and `hi` its correctly rounded value. For the zero anchor the
   reference is `b`.
4. **Thread invariance.** The parallel operations are the job kinds of ARCH (contracts §14), run through
   the job adapter `eidovra-jobs` with a pool of 1, 2, 4 and 8 workers on the same `JobRequest`. The
   core computations take no worker count: a computation that is parallel has the same result as its
   sequential execution by the fixed reduction tree of contracts §10 rule 5. Every output is equal bit
   for bit. On wasm32 without threads the single-thread output equals the stored canonical result
   (replay-conformance.md §5).
5. **Reference independence.** The reference of each approximate test, and the expected-value oracle of
   each exact test whose expected values are computed rather than read from a committed file (for
   example `blend_reference` of AC-VER-004.2, and the reference functions of property-exhaustive.md §2.4),
   is written in the test crate. It does not call the production implementation, and it does not share a
   helper with it except the comparison functions of §2. Exhaustive tests of a computed function whose
   oracle is a reference function (AC-VER-004.2, AC-VER-004.3) are checked under this rule, and a
   committed table is not used for them. For the emitted core, the agreement with Noema's
   reference machine (ADR-1108) is a second, independent execution of the same cases and does not replace
   this rule; it is run by the `conformance` method.

**Random inputs.** Every random input of this file is drawn by the stream rule of
property-exhaustive.md §1 rule 7 (the key text `"test:" + test path`, with the sample index as the
draw index).

## 5. Requirements

### REQ-VER-005 — Numerical results are compared by declared class and tolerance

- **Statement:** Every test compares results by the class of its acceptance criterion; approximate comparisons use the comparison functions of §2 with a tolerance stated in the criterion; numerical stability is checked by scale, extreme, cancellation and thread-invariance tests.
- **Priority:** must

#### AC-VER-005.1 — The comparator is symmetric and rejects non-finite values

- **Criterion:** For 100 000 random pairs `(a, b)` of finite `f64`, drawn by the stream rule of property-exhaustive.md §1 rule 7, and one fixed spec, `within(a, b, s) == within(b, a, s)` in 100 % of cases; `within` returns false in 100 % of cases where either argument is NaN, `+inf` or `-inf` (checked for all 3 × 3 combinations with each of the non-finite values).
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ver.finite_f64_pair, holds(within(first(P), second(P), ver.fixed_tolerance_spec()) == within(second(P), first(P), ver.fixed_tolerance_spec())))
    & all(P, ver.non_finite_pair, holds(within(first(P), second(P), ver.fixed_tolerance_spec()) == false)).
evidence := [sampled(gen.FiniteF64Pair, 100000), exhaustive].
```

#### AC-VER-005.2 — Approximate criteria state a number

- **Criterion:** Every acceptance criterion whose `Class` is `approximate` contains a numeric tolerance in the form `abs`, `rel`, `ulp` or a named default of §2.1; the specification validator reports zero approximate criteria without one.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(A, spec.criterion,
        holds(class_of(A) == Approximate()) => holds(array.len(spec.tolerance_terms(A)) >= 1)).
evidence := static("the specification validator over criteria of class approximate").
```

#### AC-VER-005.3 — Scale equivariance within the default tolerance

- **Criterion:** For each operation listed as scale-equivariant in its owner's criterion, and for 10 000 random inputs drawn by the stream rule of property-exhaustive.md §1 rule 7 (heavy tier; 500 inputs in the routine tier), `within(f(s·x), s·f(x), TOL_IDENTITY)` holds for `s` in `{1e-6, 1, 1e6}` with zero failures.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(C, ver.scale_equivariance_case, all(S, f64,
            holds(S == 1.0e-6 or S == 1.0 or S == 1.0e6)
            => holds(within(ver.apply_op(op(C), ver.scale_value(S, input(C))), ver.scale_value(S, ver.apply_op(op(C), input(C))), ver.tol_identity()))))
    & all(C, ver.scale_equivariance_case, all(S, f64,
            holds(S == 1.0e-6 or S == 1.0 or S == 1.0e6)
            => holds(within(ver.apply_op(op(C), ver.scale_value(S, input(C))), ver.scale_value(S, ver.apply_op(op(C), input(C))), ver.tol_identity())))).
evidence := [sampled(gen.ScaleEquivariantCase, 10000), sampled(gen.ScaleEquivariantCase, 500)].
```

#### AC-VER-005.4 — Results are bit-identical across job worker counts

- **Criterion:** For 500 random `JobRequest` values (drawn by the stream rule of property-exhaustive.md §1 rule 7) of each job kind that runs in parallel (ARCH contracts §14), executed through the job adapter with 1, 2, 4 and 8 workers, the outputs are equal in every canonical byte and in every `ContentHash`, with zero mismatches. The job kinds covered are those the ARCH job registry lists as parallel; no core computation takes a worker count.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(K, parallel_job_kind, all(R, job_request,
        holds(array.all([2, 4, 8], W =>
            ver.canonical_bytes(ver.job_output(R, W)) == ver.canonical_bytes(ver.job_output(R, 1))
            and content_hash(ver.job_output(R, W)) == content_hash(ver.job_output(R, 1)))))).
evidence := sampled_each(gen.JobRequestOfKind, 500).
```

#### AC-VER-005.5 — Extreme inputs never produce NaN or infinity

- **Criterion:** For every operation taking `f64` inputs and every pair from the extreme set (item 2 of §4), the output is a finite value or a typed error; the count of NaN or infinite outputs in state is zero in 100 % of cases.
- **Verification:** numerical
- **Class:** exact

```formal
statement := all(O, ver.f64_operation, all(X, f64, all(Y, f64,
        holds(array.contains(ver.extreme_set(), X) and array.contains(ver.extreme_set(), Y))
        => holds((ver.is_typed_error(ver.apply_op(O, X, Y)) or ver.output_non_finite_count(ver.apply_op(O, X, Y)) == 0)
                 and ver.state_non_finite_count(O, X, Y) == 0)))).
evidence := exhaustive.
```

#### AC-VER-005.6 — Cancellation cases are faithfully rounded

- **Criterion:** For every subtracting operation and each pair of the cancellation set (item 3 of §4) with a nonzero anchor, `ulp_distance(result, hi) <= 1` where `(hi, lo)` is the TwoSum reference, for 100 % of pairs with anchors of magnitude from `1e-150` to `1e300`; and for the zero anchor, `ulp_distance(result, b) == 0`, for 100 % of pairs.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(O, ver.subtracting_operation, all(A, f64, all(K, u64,
            holds(array.contains(ver.nonzero_anchors(), A) and (K == 1 or K == 2 or K == 4 or K == 8))
            => holds(ulp_distance(ver.apply_op(O, ver.cancellation_b(A, K), A), hi(ver.two_sum(ver.cancellation_b(A, K), 0.0 - A))) \== None()
                     and option.get(ulp_distance(ver.apply_op(O, ver.cancellation_b(A, K), A), hi(ver.two_sum(ver.cancellation_b(A, K), 0.0 - A)))) =< 1))))
    & all(O, ver.subtracting_operation, all(K, u64,
            holds(K == 1 or K == 2 or K == 4 or K == 8)
            => holds(ulp_distance(ver.apply_op(O, f64.of_int(K) * 5.0e-324, 0.0), f64.of_int(K) * 5.0e-324) == Some(0)))).
evidence := [exhaustive, exhaustive].
```

#### AC-VER-005.7 — References are independent of production code

- **Criterion:** Each approximate test names its reference in a comment whose first line is `reference:`, and the reference function is defined in the test crate without calling any production function; a reviewer confirms this for every approximate test on each round.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := [approximate_tests, first_comment_line_of(reference_comment), reference_function_definition, production_functions_called_by(reference_function), reviewer_confirms_each_test_on_each_round].
expect := [approximate_tests_without_reference_comment == 0, reference_functions_outside_test_crate == 0, production_calls_in_reference_functions == 0, approximate_tests_unconfirmed_in_round == 0].
```

#### AC-VER-005.8 — ULP distance is defined for mixed signs

- **Criterion:** For 100 000 random pairs of finite `f64` of opposite signs (drawn by the stream rule of property-exhaustive.md §1 rule 7) and for the pairs `(1.0, -1.0)` and `(5e-324, -5e-324)`, `ulp_distance` returns `Some` and equals `|key(a) − key(b)|` of §3 computed in `i128`, with `ulp_distance(a, b) == ulp_distance(b, a)`, in 100 % of pairs; and `ulp_distance` returns `None` in 100 % of cases where an argument is NaN or infinite.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ver.opposite_sign_f64_pair,
            holds(ulp_distance(first(P), second(P)) == Some(ver.key_distance(first(P), second(P)))
                  and ulp_distance(first(P), second(P)) == ulp_distance(second(P), first(P))))
    & holds(ulp_distance(1.0, -1.0) == Some(ver.key_distance(1.0, -1.0))
            and ulp_distance(1.0, -1.0) == ulp_distance(-1.0, 1.0)
            and ulp_distance(5.0e-324, -5.0e-324) == Some(ver.key_distance(5.0e-324, -5.0e-324))
            and ulp_distance(5.0e-324, -5.0e-324) == ulp_distance(-5.0e-324, 5.0e-324))
    & all(X, f64, all(Y, f64,
            holds((\+ f64.finite(X)) or (\+ f64.finite(Y))) => holds(ulp_distance(X, Y) == None()))).
evidence := [sampled(gen.OppositeSignF64Pair, 100000), concrete, universal].
```

## 6. Invariants

INV-VER-003 (the comparator rejects NaN and is symmetric) is defined in [invariants.md](invariants.md).

## 7. Types

`type:ToleranceClass` (the three classes of identifiers §4 `Class`) is defined in [types.md](types.md).
`ToleranceSpec`, `PixelDelta` and the comparison functions are test-crate items; they are not domain
types and have no owner outside VER.

## 8. Error behaviour

- `ToleranceSpec::new` returns `None` for invalid input; a test that constructs a spec from
  computed values must handle `None` as a test failure, never as a default. The fields of
  `ToleranceSpec` are private, so no other construction path exists (types.md).
- `ulp_distance` returns `None` only for non-finite input; a test treats `None` as a failure.

## 9. Edge cases

- Values exactly at the tolerance boundary pass (`<=`).
- `abs = 0` and `rel = 0` is exact equality on finite values; `ToleranceClass::Exact` tests use bit
  equality instead, so that `0.0` and `-0.0` are distinguished in canonical bytes and equal in
  `within` and in `ulp_distance`.
- Subnormal inputs: `within` uses the same formula; no flush-to-zero is assumed.
- Mixed-sign pairs have a defined ULP distance (AC-VER-005.8); a criterion that expects a `None` for
  them must say so and is not written.

## 10. Platform considerations

Every approximate and numerical test runs on native x86-64 and native aarch64 and on wasm32 through
the conformance corpus. Thread-invariance tests run only where threads exist; on wasm32 without
threads they assert the single-thread result equals the stored canonical result (replay-conformance.md).

## 11. Security considerations

Numerical tests do not accept external input. The extreme and cancellation sets are fixed.

## 12. Requirement tests

Test ids are in [tests.md](tests.md): `TEST-VER-001` (comparator), `TEST-VER-011` (numerical stability sweeps),
`TEST-VER-057` (mixed-sign ULP distance).

## 13. Limits and references

- Default tolerances: `TOL_IDENTITY = 1e-12`, `TOL_SOLVER = 1e-9` as §2.1. Pixel results have no tolerance (exact, ADR-0016).
- Random inputs per numerical test: 500 routine, 10 000 heavy.
- Worker counts tested: 1, 2, 4, 8.
- Cancellation magnitudes: nonzero anchors from `1e-150` to `1e300`; ULP bound `N = 1`.
- References: IEEE 754-2019 correctly rounded operations (`+ − × ÷ sqrt`), contracts §10; libm-based transcendental functions (ADR-0008); TwoSum (Knuth, *The Art of Computer Programming* vol. 2, §4.2.2; Møller 1965), an error-free transformation of two floating-point numbers.
