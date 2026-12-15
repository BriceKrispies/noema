# Curves and polylines

A `Curve` is a parametric path in 2-D or 3-D space. Curves drive tubes (`tube.md`), spines for
segmentation, rig chains shown as geometry, and sampled motion paths. A curve is a value; its
evaluation is a pure function of the value and a parameter. The polyline is the single
piecewise-linear representation in `geometry` (ADR-0309): planar outlines use `Polyline2`, tube spines
use `Curve3`, and a `Curve::Polyline` wraps the same `Polyline` value.

Curve values are parameters of `Shape::Tube` (shapes.md) and of `Polyline2` planar payloads
(component.md). A standalone curve is not a node payload (component.md, DEF-GEO-R1-039 resolution).

## Definitions

### type:Polyline

- **Owner:** GEO

Ordered sequence of points joined by straight segments. A polyline is open unless `closed` is true, in
which case the segment from the last point back to the first belongs to the polyline.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct Polyline<V: CurvePoint> {
    pub points: Vec<V>,      // open: len >= 2; closed: len >= CLOSED_LOOP_POINTS_MIN; len <= MAX_POLYLINE_POINTS
    pub closed: bool,
}

pub type Polyline2 = Polyline<Vec2>;
pub type Polyline3 = Polyline<Vec3>;

pub const MAX_POLYLINE_POINTS: usize = 65_536;
```

### type:Curve

- **Owner:** GEO

A curve over a point type `V`, which is `Vec2` or `Vec3`. Four kinds exist: a polyline, quadratic and
cubic Bézier segments, and a Catmull–Rom spline through given points.

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum Curve<V: CurvePoint> {
    /// Piecewise-linear path (see `type:Polyline`).
    Polyline(Polyline<V>),
    /// Single quadratic Bézier with control points p0, p1, p2.
    Quadratic { p: [V; 3] },
    /// Single cubic Bézier with control points p0..p3.
    Cubic { p: [V; 4] },
    /// Catmull–Rom spline through `points`. `alpha` selects the knot spacing:
    /// 0.0 uniform, 0.5 centripetal (the default), 1.0 chordal. Requires len >= 2 (open)
    /// or len >= CLOSED_LOOP_POINTS_MIN (closed).
    CatmullRom { points: Vec<V>, alpha: f64, closed: bool },
}

pub type Curve2 = Curve<Vec2>;
pub type Curve3 = Curve<Vec3>;
pub const CURVE_ARC_SAMPLES_PER_SEGMENT: usize = 256;
pub const MAX_CURVE_POINTS: usize = 4_096;   // Catmull–Rom control points
pub const CURVE_RESAMPLE_MAX: usize = 4_096; // points returned by one resample call
pub const CATMULL_ROM_DEFAULT_ALPHA: f64 = 0.5;
```

`CurvePoint` is a sealed trait implemented for `Vec2` and `Vec3` with `add`, `sub`, `scale(f64)`,
`dot`, `length` (`sqrt` of `dot`), and `zero`. It is an internal trait of the `geometry::curves` module
and introduces no domain data.

Segment count `S` of a curve: 1 for Bézier kinds; `points.len() − 1` for open polylines and open
Catmull–Rom curves; `points.len()` for closed polylines and closed Catmull–Rom curves.

### type:ArcLengthTable

- **Owner:** GEO

Cached table that converts between the curve parameter `u ∈ [0, 1]` and arc length.

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ArcLengthTable {
    pub u: Vec<f64>,    // len N+1, strictly increasing, u[0] = 0, u[N] = 1
    pub s: Vec<f64>,    // len N+1, cumulative chord length, s[0] = 0, non-decreasing
    pub total: f64,     // s[N] in metres
}
```

Table size `N` by kind (REQ-GEO-023):

- Polyline (open or closed): `N = S`, one entry per segment. `u[k] = k / S`, `s[k]` is the exact cumulative
  segment length. No sampling is needed, so the table is exact for polylines.
- Bézier: `N = 256`.
- Catmull–Rom: `N = S · CURVE_ARC_SAMPLES_PER_SEGMENT`.

## Requirements

### REQ-GEO-020 — Curve validity

- **Statement:** A curve is valid when its point count is within the kind's minimum and at most its
  limit (`MAX_POLYLINE_POINTS` for polylines, `MAX_CURVE_POINTS` for Catmull–Rom), every point is finite
  and within `GEO_COORD_LIMIT`, consecutive points (including the closing pair for closed kinds) are
  farther apart than `GEO_EPS_POS`, and `alpha` is finite and in `[0, 1]`. Self-intersection is permitted.
- **Priority:** must

#### AC-GEO-020.1 — Validity is exact

- **Criterion:** `Curve::validate` returns `Ok` exactly for the cases stated, on an exhaustive grid of
  point counts 0 to 4 for each kind, and for consecutive distances `0`, `1e-10`, `1e-9`, `2e-9`. Failure
  returns `err:geometry.curve_invalid`. `alpha` outside `[0, 1]` or non-finite returns
  `err:geometry.parameter_out_of_range`. A point count above the limit returns `err:geometry.limit_exceeded`.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, geo.curve_kind, all(N, u64, all(D, f64,
        (holds(N =< 4) & holds(D == 0.0 or D == 1.0e-10 or D == 1.0e-9 or D == 2.0e-9))
        => holds(geo.curve_validate_shape(K, N, D)
                 == ( N >= geo.curve_min_points(K) and D > limit.geo_eps_pos -> Ok() ; Err("geometry.curve_invalid") )))))
    & all(A, f64,
        holds(A < 0.0 or A > 1.0 or (\+ f64.finite(A)))
        => holds(geo.curve_validate_alpha(A) == Err("geometry.parameter_out_of_range")))
    & all(K, geo.curve_kind, all(N, u64,
        holds(N > geo.curve_point_limit(K))
        => holds(geo.curve_validate_count(K, N) == Err("geometry.limit_exceeded")))).
evidence := [exhaustive, universal, universal].
```

### REQ-GEO-021 — Evaluation formulas

- **Statement:** `Curve::eval(u)` for `u ∈ [0, 1]` returns the point on the curve. Bézier kinds use the
  Bernstein forms below, evaluated with de Casteljau's algorithm. Catmull–Rom uses the Barry–Goldman pyramid
  on each segment. A polyline maps `u` to uniform segment steps: segment `k = min(floor(u·S), S−1)` with
  `λ = u·S − k`, and the point is `P_k + λ (P_{k+1} − P_k)` (with `P_S = P_0` for closed polylines). `u`
  outside `[0, 1]` returns `err:geometry.parameter_out_of_range`.
- **Priority:** must

Quadratic: `B(u) = (1−u)² p0 + 2(1−u)u p1 + u² p2`.
Cubic: `B(u) = (1−u)³ p0 + 3(1−u)²u p1 + 3(1−u)u² p2 + u³ p3`.

#### AC-GEO-021.1 — Bernstein evaluation error bound

- **Criterion:** For 10 000 seeded Bézier curves with control points in `[−1, 1]³` and `u` from
  `draw_unit_f64`, the de Casteljau result differs from the expanded Bernstein sum evaluated in exact
  rational arithmetic by at most `1e-12` (approximate). `eval(0)` and `eval(1)` return `p0` and the last
  control point bit-exactly.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(Case, geo.bezier_case,
        holds(geo.max_abs_component(v3.sub(geo.de_casteljau(geo.case_curve(Case), geo.case_u(Case)), geo.bernstein_exact_rational(geo.case_curve(Case), geo.case_u(Case)))) =< 1.0e-12)
        & holds(geo.bits(geo.eval(geo.case_curve(Case), 0.0)) == geo.bits(geo.first_control_point(geo.case_curve(Case))))
        & holds(geo.bits(geo.eval(geo.case_curve(Case), 1.0)) == geo.bits(geo.last_control_point(geo.case_curve(Case))))).
evidence := sampled(gen.BezierCase, 10000).
```

#### AC-GEO-021.2 — Catmull–Rom interpolates its points

- **Criterion:** For open and closed Catmull–Rom curves with `S` segments, `eval(k / S)` equals `points[k]`
  within `1e-12` for `k = 0..S` (for open curves `points[S]` is the last point; for closed curves `eval(1)`
  equals `points[0]`). The check uses the segment mapping of REQ-GEO-022, which places `u = k/S` at `λ = 0` of
  segment `k` (or `λ = 1` of segment `S − 1` at `u = 1`). Verified on 1 000 seeded point sets of 3–32 points.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.catmull_rom_curve,
        all(K, u64,
            holds(K =< geo.segment_count(C))
            => holds(geo.max_abs_component(v3.sub(geo.eval(C, geo.knot_param(C, K)), geo.knot_point(C, K))) =< 1.0e-12))).
evidence := sampled(gen.CatmullRomCurve, 1000).
```

### REQ-GEO-022 — Catmull–Rom construction

- **Statement:** For a Catmull–Rom curve with `n` points `P_0..P_{n−1}`, the phantom points and knots are
  defined as follows, with `|·|^alpha` computed by `eidovra_math::trig::pow`.
  (a) Open curves: phantoms `P_{−1} = 2P_0 − P_1` and `P_n = 2P_{n−1} − P_{n−2}`. Knot increments equal the
  chord of the adjacent real segment: `t_0 = 0`, `t_{k+1} = t_k + |P_{k+1} − P_k|^alpha` for `k = 0..n−2`,
  `t_{−1} = t_0 − |P_1 − P_0|^alpha` and `t_n = t_{n−1} + |P_{n−1} − P_{n−2}|^alpha`. Since
  `|P_0 − P_{−1}| = |P_1 − P_0|` and `|P_n − P_{n−1}| = |P_{n−1} − P_{n−2}|`, these knots are the knots of the
  phantom points under the same rule.
  (b) Closed curves: indices are taken modulo `n` (`P_{k+n} = P_k`), `S = n`. Knots for every integer `k`
  are `t_k = t_{k mod n} + floor(k / n) · L`, where `t_0 = 0`, `t_{j+1} = t_j + |P_{(j+1) mod n} − P_{j mod n}|^alpha`
  for `j = 0..n−1` and `L = t_n` is the period. There are no phantoms and no extra knots.
  (c) Segment `j` (between `P_j` and `P_{j+1}`, `j = 0..S−1`) is evaluated over knots `t_{j−1}..t_{j+2}`
  with the Barry–Goldman pyramid, using `λ ∈ [0, 1]` mapped to `t = t_j + λ (t_{j+1} − t_j)`.
  (d) Global `u` maps to segment `k = min(floor(u·S), S−1)` with `λ = u·S − k`.
- **Priority:** must

#### AC-GEO-022.1 — Knot spacing and segment mapping

- **Criterion:** For `alpha = 0.5` and `alpha = 1.0`, consecutive knot differences over the test set equal
  `|P_{k+1} − P_k|^alpha` within `1e-12` absolute, for every real segment and for both phantom knots of open
  curves (approximate). For closed curves, `t_n − t_0` equals the sum of the `n` chord powers within `1e-12`.
  `u = 1` maps to the last segment with `λ = 1`, and `eval(1)` equals the last input point (open) or the first
  input point (closed) within `1e-12`.
- **Verification:** unit
- **Class:** approximate

```formal
statement := all(Case, geo.catmull_rom_knot_case,
        holds(geo.alpha_of(Case) == 0.5 or geo.alpha_of(Case) == 1.0)
        => (all(K, u64,
            holds(geo.is_knot_interval(Case, K))
            => holds(f64.abs(geo.knot_difference(Case, K) - geo.chord_power(Case, K)) =< 1.0e-12))
        & (holds(geo.is_closed(Case)) => holds(f64.abs(geo.closed_knot_span(Case) - geo.sum_of_chord_powers(Case)) =< 1.0e-12))
        & holds(geo.segment_of(Case, 1.0) == geo.last_segment(Case) and geo.lambda_of(Case, 1.0) == 1.0)
        & holds(geo.max_abs_component(v3.sub(geo.eval(geo.case_curve(Case), 1.0), geo.endpoint_target(Case))) =< 1.0e-12))).
evidence := universal.
```

### REQ-GEO-023 — Arc-length table and reparameterization

- **Statement:** `ArcLengthTable::build` builds the table of the sizes in *Definitions*: exact for polylines,
  `CURVE_ARC_SAMPLES_PER_SEGMENT + 1` uniform samples per segment for Bézier and Catmull–Rom curves, with chord
  lengths accumulated in index order. The table size is computed from the validated point count before any
  allocation. `u_of_s(s)` returns the curve parameter at arc length `s ∈ [0, total]` by binary search on `s`
  and linear interpolation of `u` inside the bracketing interval. `resample(n)` returns `n` points at uniform
  arc length, the first at `u = 0` and the last at `u = 1`; `n` must satisfy `2 ≤ n ≤ CURVE_RESAMPLE_MAX`:
  `n < 2` returns `err:geometry.parameter_out_of_range`, and `n > CURVE_RESAMPLE_MAX` returns
  `err:geometry.limit_exceeded` (limit `CURVE_RESAMPLE_MAX`, actual `n`). `s` outside `[0, total]` returns
  `err:geometry.parameter_out_of_range`.
- **Priority:** must

#### AC-GEO-023.1 — Table total approximates true length

- **Criterion:** For polylines, `total` equals the sum of segment lengths exactly (bit-exact in index order).
  For 500 seeded cubic and Catmull–Rom curves whose curvature radius is at least `1e-3` times their length,
  `total` differs from a reference length computed by adaptive Gauss–Legendre quadrature (evaluated offline in
  binary64 to `1e-12` relative) by at most `1e-5` relative (approximate). This is the only claim made about the
  chord sum.
- **Verification:** numerical
- **Class:** approximate

```formal
statement := all(P, geo.polyline, holds(geo.total(P) == geo.sum_of_segment_lengths_in_index_order(P)))
    & all(C, geo.cubic_or_catmull_curve,
        holds(geo.min_curvature_radius(C) >= 1.0e-3 * geo.curve_length(C))
        => holds(f64.abs(geo.total(C) - geo.reference_length(C)) =< 1.0e-5 * geo.reference_length(C))).
evidence := [universal, sampled(gen.CubicOrCatmullCurve, 500)].
```

#### AC-GEO-023.2 — Resampling spacing is uniform

- **Criterion:** For `resample(n)` the consecutive arc-length gaps, measured on the table, differ from
  `total/(n−1)` by at most `2e-5 · total/(n−1)` (approximate), over 500 seeded curves with `n` from 2 to 256.
  The first and last returned points equal `eval(0)` and `eval(1)` bit-exactly. `resample(1)` returns
  `parameter_out_of_range` and `resample(4097)` returns `limit_exceeded` (exact).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(Case, geo.resample_case,
        all(G, u64,
            holds(G + 1 < geo.n(Case))
            => holds(f64.abs(geo.table_arc_gap(Case, G) - geo.total(geo.case_curve(Case)) / (geo.n(Case) - 1)) =< 2.0e-5 * geo.total(geo.case_curve(Case)) / (geo.n(Case) - 1)))
        & holds(geo.bits(geo.first_resampled_point(Case)) == geo.bits(geo.eval(geo.case_curve(Case), 0.0))
                and geo.bits(geo.last_resampled_point(Case)) == geo.bits(geo.eval(geo.case_curve(Case), 1.0))))
    & all(C, geo.curve_value, holds(geo.resample_result(C, 1) == Err("geometry.parameter_out_of_range")))
    & all(C, geo.curve_value, holds(geo.resample_result(C, 4097) == Err("geometry.limit_exceeded"))).
evidence := [sampled(gen.ResampleCase, 500), universal, universal].
```

## Algorithm: Barry–Goldman evaluation for one Catmull–Rom segment

Inputs: four points `P_0..P_3` (the segment's neighbours and endpoints) with knots `t_0 < t_1 < t_2 < t_3`, and
`t ∈ [t_1, t_2]`. Steps: `A_1 = ((t_1−t)P_0 + (t−t_0)P_1)/(t_1−t_0)`, `A_2 = ((t_2−t)P_1 + (t−t_1)P_2)/(t_2−t_1)`,
`A_3 = ((t_3−t)P_2 + (t−t_2)P_3)/(t_3−t_2)`; `B_1 = ((t_2−t)A_1 + (t−t_0)A_2)/(t_2−t_0)`,
`B_2 = ((t_3−t)A_2 + (t−t_1)A_3)/(t_3−t_1)`; result `C = ((t_2−t)B_1 + (t−t_1)B_2)/(t_2−t_1)`. Division by a zero
knot difference is impossible because REQ-GEO-020 forbids coincident consecutive points, so knots are strictly
increasing. Reference: Barry and Goldman, *A recursive evaluation algorithm for a class of Catmull–Rom splines*,
SIGGRAPH 1988 (see `index.md` References).

## Mathematical semantics

- Bézier and Catmull–Rom evaluation is affine-invariant: transforming the control points by an affine map
  transforms the curve identically. This is checked by TEST-GEO-021 on 1 000 seeded affine maps.
- For an open Catmull–Rom curve with two points the phantoms are collinear and equally spaced, so every
  consecutive knot difference equals `|P_1 − P_0|^alpha`; the knots are uniform and the parameter is linear
  along the segment.
- Arc length is the integral of `|dB/du|`; the Bézier and Catmull–Rom tables approximate it by inscribed chord
  sums.

## Invariants

### INV-GEO-020 — Curve evaluation is pure and total on valid input

- **Statement:** For a valid curve and `u ∈ [0, 1]`, `eval` returns a finite point and never fails.
- **Verification:** property

```formal
statement := all(C, geo.valid_curve, all(U, f64,
        holds(0.0 =< U and U =< 1.0)
        => (holds(geo.eval_result(C, U) == Ok(geo.eval(C, U))) & holds(geo.point_finite(geo.eval(C, U)))))).
evidence := universal.
```

### INV-GEO-021 — Arc-length table monotonicity

- **Statement:** A built `ArcLengthTable` has `u` strictly increasing and `s` non-decreasing, with `s[N] = total`.
- **Verification:** property

```formal
statement := all(T, geo.built_arc_length_table,
        all(I, u64,
            holds(I < geo.table_len(T))
            => (holds(geo.table_u(T, I) < geo.table_u(T, I + 1)) & holds(geo.table_s(T, I) =< geo.table_s(T, I + 1))))
        & holds(geo.table_s(T, geo.table_len(T)) == geo.table_total(T))).
evidence := universal.
```

## Error behaviour

| Case | Code |
|---|---|
| Too few points, coincident neighbours, closed with fewer than required | `err:geometry.curve_invalid` |
| Non-finite point | `err:geometry.non_finite_value` |
| `u` outside `[0,1]`, `s` outside `[0,total]`, `alpha` outside `[0,1]`, `resample` count below 2 | `err:geometry.parameter_out_of_range` |
| Point count above the kind's limit, `resample` count above `CURVE_RESAMPLE_MAX` | `err:geometry.limit_exceeded` |

## Edge cases

- Catmull–Rom with exactly two points (open): a straight segment with uniform parameter (see Mathematical
  semantics); `alpha` has no visible effect on it but is still validated.
- Closed polyline with two points: invalid (needs `CLOSED_LOOP_POINTS_MIN` points for a loop).
- A Bézier whose control points are collinear and in order: valid; arc length equals the chord sum within `1e-12`.
- A polyline whose points are collinear and monotone: valid; `u_of_s` is the identity within `1e-12`.

## Resource constraints

- `MAX_POLYLINE_POINTS = 65 536` (polyline table: at most `65 536` entries, `16` bytes each, about 1 MiB).
- `MAX_CURVE_POINTS = 4 096`. Catmull–Rom table: open `(n−1)·256 + 1` entries, closed `n·256 + 1` entries, at most
  `1 048 577` entries (about 16 MiB at `16` bytes per entry, estimated).
- Bézier table: `257` entries.
- `resample` returns at most `CURVE_RESAMPLE_MAX = 4 096` points.
- Every count is validated against these limits before the table is allocated (REQ-GEO-020, REQ-GEO-023).

## Platform considerations

Uses `eidovra_math::trig::pow` for centripetal knots; all other arithmetic is IEEE. Output is
bit-identical across targets (contracts §10).

## Security considerations

Curve payloads are validated (REQ-GEO-020) before any table allocation. Every table size listed under Resource
constraints is computed from the validated point count, so the bound is enforced before memory is reserved for
every curve kind.

## Explicit non-responsibilities

- Non-uniform rational B-splines (NURBS) are not supported in this version. The four kinds above are the
  complete set of curve representations.
- Curve–curve intersection and offsetting are not provided.
