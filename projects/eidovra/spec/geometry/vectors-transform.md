# Vectors, transforms and bounds

This file owns the scalar-vector types, `Transform`, the affine form used for composition, and the
axis-aligned bounds. Every other file in `geometry/` builds on these definitions.

## Numeric storage

All vector and matrix types are GEO record types with `f64` fields (contracts §10; ADR-0109, rulings-r1 R1.3).
No third-party crate supplies them: `glam` is not used in the core. They are Noema record definitions
(ADR-0015) emitted as `#[repr(C)]` Rust structs with the field names below, so the shape of the emitted code
is the shape stated here.

Only the operations in the allow-list below may be used in `geometry`. Each is built from the correctly rounded
operations `+ − × ÷` and `sqrt`, or is a published formula written out in this file. Transcendental functions
come only from `eidovra_math::trig` (`sin`, `cos`, `acos`, `atan2`, `pow`, `sin_cos`), which are Noema
elementary-function definitions (Noema WG-6582) and not a foreign library.

| Allowed | Notes |
|---|---|
| `+ - * /`, unary `-`, scalar and componentwise vector `+ - *` | IEEE correctly rounded |
| `dot`, `cross`, `length_squared`, `min`, `max`, `abs`, `floor`, `ceil`, `trunc`, `round` | Arithmetic or exact rounding only |
| `length` and `normalize` | IEEE `sqrt`, correctly rounded |
| `Mat3::determinant`, `Mat3::mul_vec3`, `Mat3::mul_mat3`, `Mat3::transpose` | Arithmetic only, written in the index order of their definitions. Inversion is the adjugate form in `Affine3::inverse` |
| `Quat::mul_quat`, `Quat::mul_vec3`, `Quat::conjugate`, `Quat::dot`, `Quat::length` | Arithmetic and `sqrt` only |

Reductions (rulings-r1 R2.9). A sum over a sequence whose length is not fixed by the formula (triangles, ring
vertices, neighbours, parts, samples) is a `fixed_tree_reduce` over the index-ordered terms (ADR-1065,
contracts §10.5). A sum of the fixed components of one vector (`x + y + z`) is written in that order.

Quaternion construction from an axis and angle is written as `eidovra_math::trig::sin_cos(half_angle)`
followed by component assignment, in `geometry::vectors::quat_from_axis_angle`.

### REQ-GEO-001 — Vector types are GEO f64 record types with a restricted operation set

- **Statement:** `Vec2`, `Vec3`, `Quat` and `Mat3` are GEO record types with `f64` fields (type definitions below).
  Geometry code calls only the allow-listed operations in this file. Transcendental functions are called only
  through `eidovra_math::trig`.
- **Priority:** must

#### AC-GEO-001.1 — Only allow-listed operations and transcendental names occur

- **Criterion:** The Noema kernel rejects a geometry definition that calls an operation outside the allow-list
  or a transcendental function other than `eidovra_math::trig` (kernel rule, ADR-0015). The emitted Rust of every
  `geometry` crate, scanned for the names of ARCH-LINT-014, reports zero hits (regression check). No third-party
  crate appears in the dependency list of a `geometry` crate.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(D, geo.geometry_definition,
        holds(geo.calls_operation_outside_allow_list(D) or geo.calls_transcendental_other_than_trig(D))
        => holds(geo.kernel_verdict(D) == Rejected()))
    & all(N, geo.arch_lint_014_name, holds(geo.hits_in_emitted_geometry_rust(N) == 0))
    & all(P, geo.geometry_crate_dependency, holds((\+ geo.is_third_party_crate(P)))).
evidence := [static("Noema kernel rule for geometry definitions (ADR-0015): an operation outside the allow-list, or a transcendental function other than eidovra_math::trig, is rejected"), static("scan of the emitted Rust of every geometry crate for the names of ARCH-LINT-014 reports zero hits"), static("the dependency list of every geometry crate holds no third-party crate")].
```

#### AC-GEO-001.2 — Dot, cross and quaternion products are bit-identical across targets

- **Criterion:** For 10 000 seeded random inputs (seed `0x47454F30`, generated with `draw_unit_f64`,
  contracts §12), `dot`, `cross`, `Quat::mul_quat` and `Quat::mul_vec3` produce identical 64-bit
  patterns on native x86-64, native aarch64 and wasm32. Comparison is by `f64::to_bits`.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [seeded_inputs(10000, seed("0x47454F30")), dot_cross_quat_mul_quat_mul_vec3].
reference := to_bits_patterns_of_native_x86_64.
tolerance := exact.
expect := [native_aarch64_bits_equal == true, wasm32_bits_equal == true].
```

### REQ-GEO-002 — Transform is TRS with validated components

- **Statement:** A local transform is a translation, a unit quaternion rotation and a per-axis
  scale. Negative scale components are allowed (they mirror the object). `Transform::validate`
  rejects any value outside the limits below. The composition of transforms is specified in
  REQ-GEO-003.
- **Priority:** must

#### AC-GEO-002.1 — Validation limits are exact

- **Criterion:** `Transform::validate` returns `Ok` if and only if all of the following hold:
  every component is finite; `| |rotation| − 1 | ≤ GEO_EPS_UNIT`; `|translation_i| ≤ GEO_COORD_LIMIT` for
  i in x, y, z; `GEO_EPS_SCALE ≤ |scale_i| ≤ GEO_SCALE_MAX` for i in x, y, z. Otherwise it returns
  `err:geometry.invalid_transform` (non-finite, non-unit quaternion, translation out of range, or scale above
  `GEO_SCALE_MAX`) or `err:geometry.singular_transform` (a scale with `|s_i| < GEO_EPS_SCALE`). Tested on 4 096
  boundary-value cases, including `GEO_EPS_SCALE`, `GEO_SCALE_MAX`, `GEO_COORD_LIMIT` and their next
  representable neighbours.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, geo.boundary_value_transform,
        holds(geo.within_transform_limits(T) == (geo.transform_validate(T) == Ok()))
        & (holds(geo.transform_validate(T) == Err("geometry.invalid_transform"))
           => holds((\+ geo.all_components_finite(T)) or f64.abs(geo.rotation_norm(T) - 1.0) > limit.geo_eps_unit
                    or geo.max_abs_translation(T) > limit.geo_coord_limit or geo.max_abs_scale(T) > limit.geo_scale_max))
        & (holds(geo.transform_validate(T) == Err("geometry.singular_transform")) => holds(geo.min_abs_scale(T) < limit.geo_eps_scale))
        & (holds((\+ geo.within_transform_limits(T)))
           => holds(geo.transform_validate(T) == Err("geometry.invalid_transform") or geo.transform_validate(T) == Err("geometry.singular_transform")))).
evidence := exhaustive.
```

#### AC-GEO-002.2 — Identity is bit-exact

- **Criterion:** `Transform::IDENTITY` has translation `(0,0,0)`, rotation `(0,0,0,1)` in `(x,y,z,w)`
  order and scale `(1,1,1)`. Applying it to any point returns the same bits as the input.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.identity_translation() == (0.0, 0.0, 0.0) and geo.identity_rotation() == (0.0, 0.0, 0.0, 1.0) and geo.identity_scale() == (1.0, 1.0, 1.0))
    & all(P, v3, holds(geo.bits(geo.apply_identity(P)) == geo.bits(P))).
evidence := [concrete, universal].
```

### REQ-GEO-003 — Composition and inversion use a general affine form

- **Statement:** The world transform of a node is the composition of local transforms along its
  path. Because non-uniform scale under rotation produces shear, composed transforms are stored as
  `Affine3`, not as TRS. Inversion of an `Affine3` is exact in the sense of the criteria below.
- **Priority:** must

#### AC-GEO-003.1 — Composition matches matrix product

- **Criterion:** For `A` and `B` in `Affine3`, `(A ∘ B)(p)` equals `A(B(p))` within absolute error
  `1e-12 · max(1, |p|, |A.t|, |B.t|)` for 10 000 seeded inputs (approximate).
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.affine_composition_case,
        holds(geo.v3_norm(v3.sub(geo.apply(geo.compose(geo.case_a(C), geo.case_b(C)), geo.case_point(C)), geo.apply(geo.case_a(C), geo.apply(geo.case_b(C), geo.case_point(C)))))
              =< 1.0e-12 * geo.max4(1.0, geo.v3_norm(geo.case_point(C)), geo.v3_norm(geo.translation_of(geo.case_a(C))), geo.v3_norm(geo.translation_of(geo.case_b(C)))))).
evidence := sampled(gen.AffineCompositionCase, 10000).
```

#### AC-GEO-003.2 — Inverse round trip

- **Criterion:** For `A` with `|det(A.m)| > GEO_EPS_DET` and `κ_F(A.m) ≤ GEO_COND_MAX` (the accepted class) and
  10 000 seeded points `p`, `|A⁻¹(A(p)) − p| ≤ 1e-11 · max(1, |p|)` (approximate; the tolerance is 10 times the
  error bound `≈ 10 · u · κ_F` at `κ_F = GEO_COND_MAX`). `Affine3::inverse` returns
  `err:geometry.singular_transform` if and only if `|det(A.m)| ≤ GEO_EPS_DET` or `κ_F(A.m) > GEO_COND_MAX`; both
  threshold checks are exact.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.accepted_affine_with_point,
        holds(geo.v3_norm(v3.sub(geo.apply(geo.inverse_value(geo.case_a(C)), geo.apply(geo.case_a(C), geo.case_point(C))), geo.case_point(C)))
              =< 1.0e-11 * geo.max2(1.0, geo.v3_norm(geo.case_point(C)))))
    & all(A, geo.affine3_value,
        holds((geo.inverse(A) == Err("geometry.singular_transform"))
              == (f64.abs(geo.det(A)) =< limit.geo_eps_det or geo.frobenius_condition(A) > limit.geo_cond_max))).
evidence := [sampled(gen.AcceptedAffineWithPoint, 10000), universal].
```

#### AC-GEO-003.3 — Ill-conditioned transforms are refused

- **Criterion:** For the transform `R · diag(1e8, 1e-8, 1)` with `R` the rotation by 0.7 rad about the axis
  `(1, 1, 1)/√3` (`det = 1`, `κ_F ≈ 1e16`), `Affine3::inverse` returns `err:geometry.singular_transform`
  (exact). The Frobenius condition is invariant under an orthogonal factor, so `κ_F(R · diag(s)) = κ_F(diag(s)) =
  sqrt(Σ s_i²) · sqrt(Σ s_i⁻²)`. For every `s` with each `s_i` in `[1e-2, 1]` this is at most `142` (its maximum over
  the box is at `(1e-2, 1, 1)`, about `141.4`), so `κ_F ≤ GEO_COND_MAX`. For 10 000 seeded transforms `R · diag(s)`
  with `s` in that box, the inverse is returned and the round trip of AC-GEO-003.2 holds (exact on the result,
  approximate on the round trip). The ranges `s_i ∈ [1e-3, 1]` are not used, because `κ_F` reaches about `1.4·10³` at
  `(1e-3, 1, 1)`, above `GEO_COND_MAX`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.inverse(geo.rotated_diagonal_affine(0.7, geo.unit_axis_111(), v3.make(1.0e8, 1.0e-8, 1.0))) == Err("geometry.singular_transform"))
    & all(C, geo.rotated_scale_case,
        holds(geo.inverse(geo.case_a(C)) == Ok(geo.inverse_value(geo.case_a(C))))
        & holds(geo.v3_norm(v3.sub(geo.apply(geo.inverse_value(geo.case_a(C)), geo.apply(geo.case_a(C), geo.case_point(C))), geo.case_point(C)))
                =< 1.0e-11 * geo.max2(1.0, geo.v3_norm(geo.case_point(C))))).
evidence := [concrete, sampled(gen.RotatedScaleCase, 10000)].
```

### REQ-GEO-004 — Transform interpolation

- **Statement:** `Transform::lerp(a, b, t)` interpolates translation and scale linearly and
  rotation spherically along the shorter arc. `t` must be in `[0, 1]`.
- **Priority:** must

#### AC-GEO-004.1 — Endpoints are exact

- **Criterion:** `lerp(a, b, 0)` returns `a` and `lerp(a, b, 1)` returns `b`, compared by bit
  pattern. `t` outside `[0, 1]` or non-finite returns `err:geometry.parameter_out_of_range`.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, geo.valid_transform, all(B, geo.valid_transform,
        holds(geo.bits(geo.lerp_value(A, B, 0.0)) == geo.bits(A))
        & holds(geo.bits(geo.lerp_value(A, B, 1.0)) == geo.bits(B))))
    & all(A, geo.valid_transform, all(B, geo.valid_transform, all(T, f64,
        holds(T < 0.0 or T > 1.0 or (\+ f64.finite(T)))
        => holds(geo.lerp_result(A, B, T) == Err("geometry.parameter_out_of_range"))))).
evidence := [universal, universal].
```

#### AC-GEO-004.2 — Rotation interpolation follows the shorter arc with bounded error

- **Criterion:** For 10 000 seeded pairs of unit quaternions and `t` drawn from `draw_unit_f64`, the result's
  angular distance to the mathematical slerp value is at most `1e-12` rad (approximate). The reference is
  generated offline with `mpmath` at 50 significant decimal digits (fixtures stored with the test, rounded to
  binary64), so it is computable without extended-precision floats. Pairs with `|dot| > 1 − GEO_SLERP_PARALLEL_EPS`
  use normalized linear interpolation with the sign of `dot` applied, and the result is normalized to unit length
  within `GEO_EPS_UNIT`.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.quat_pair_with_t,
        holds(geo.angular_distance(geo.slerp_value(C), geo.reference_slerp(C)) =< 1.0e-12)
        & (holds(f64.abs(geo.quat_dot(geo.case_q0(C), geo.case_q1(C))) > 1.0 - limit.geo_slerp_parallel_eps)
           => (holds(geo.slerp_value(C) == geo.nlerp_with_dot_sign(C))
               & holds(f64.abs(geo.quat_norm(geo.slerp_value(C)) - 1.0) =< limit.geo_eps_unit)))).
evidence := sampled(gen.QuatPairWithT, 10000).
```

#### AC-GEO-004.3 — Interpolated scale is validated

- **Criterion:** `Transform::lerp` validates its result with `Transform::validate`. `lerp(a, b, 0.5)` with
  `a.scale.x = −1` and `b.scale.x = 1` has scale component `0`, which is below `GEO_EPS_SCALE`, so it returns
  `err:geometry.singular_transform` (exact). `lerp(a, b, 0.25)` with the same endpoints returns scale component
  `−0.5` and succeeds (exact). A result whose scale exceeds `GEO_SCALE_MAX` returns `err:geometry.invalid_transform`
  (exact).
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.lerp_result(geo.scale_x_minus_one_transform(), geo.scale_x_one_transform(), 0.5) == Err("geometry.singular_transform"))
    & holds(geo.result_is_ok(geo.lerp_result(geo.scale_x_minus_one_transform(), geo.scale_x_one_transform(), 0.25))
            and geo.scale_x(geo.lerp_value(geo.scale_x_minus_one_transform(), geo.scale_x_one_transform(), 0.25)) == -0.5)
    & holds(geo.lerp_result(geo.scale_above_max_transform_a(), geo.scale_above_max_transform_b(), 0.5) == Err("geometry.invalid_transform")).
evidence := [concrete, concrete, concrete].
```

### REQ-GEO-005 — Axis-aligned bounds with an explicit empty state

- **Statement:** `Aabb2` and `Aabb3` store `min` and `max` corners with `min ≤ max` componentwise.
  The empty bounds is represented by `None` (`Option<Aabb3>`), never by infinities, because
  non-finite values are not stored in domain state (contracts §10.4).
- **Priority:** must

#### AC-GEO-005.1 — Bounds operations are exact

- **Criterion:** `Aabb3::from_points` over a non-empty slice returns the componentwise minimum and
  maximum, bit-exact. An empty slice returns `None`. `union(None, x) = x`. `contains` is inclusive
  on all faces. `intersects` is inclusive: two boxes sharing only a face intersect. Verified on
  exhaustive small integer grids.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, geo.small_grid_point_slice_nonempty,
        holds(geo.bits(geo.aabb_from_points(P)) == geo.bits(Some(geo.componentwise_min_max(P)))))
    & holds(geo.aabb_from_points([]) == None())
    & all(X, geo.small_grid_aabb, holds(geo.aabb_union(None(), Some(X)) == Some(X)))
    & all(B, geo.small_grid_aabb, all(P, geo.small_grid_point,
        holds(geo.aabb_contains(B, P)
              == (geo.min_x(B) =< geo.point_x(P) and geo.point_x(P) =< geo.max_x(B)
                  and geo.min_y(B) =< geo.point_y(P) and geo.point_y(P) =< geo.max_y(B)
                  and geo.min_z(B) =< geo.point_z(P) and geo.point_z(P) =< geo.max_z(B)))))
    & all(A, geo.small_grid_aabb, all(B, geo.small_grid_aabb,
        holds(geo.aabb_intersects(A, B)
              == (geo.min_x(A) =< geo.max_x(B) and geo.min_x(B) =< geo.max_x(A)
                  and geo.min_y(A) =< geo.max_y(B) and geo.min_y(B) =< geo.max_y(A)
                  and geo.min_z(A) =< geo.max_z(B) and geo.min_z(B) =< geo.max_z(A))))).
evidence := [exhaustive, concrete, exhaustive, exhaustive, exhaustive].
```

### REQ-GEO-006 — Points, directions and normals transform by the correct rule

- **Statement:** Points transform with the full affine map. Directions transform with the linear
  part only. Normals transform with the inverse transpose of the linear part and are renormalized.
- **Priority:** must

#### AC-GEO-006.1 — Normal transform preserves perpendicularity

- **Criterion:** For a tangent `t` and normal `n` with `n · t = 0` and an `Affine3` `A` with
  `|det| > 1e-30`, `(M⁻ᵀ n) · (M t)` has absolute value at most `1e-12 · |n| · |M t| · |M⁻ᵀ n|`
  (approximate), over 10 000 seeded cases including shears produced by non-uniform scale under
  rotation.
- **Verification:** property
- **Class:** approximate

```formal
statement := all(C, geo.tangent_normal_affine_case,
        (holds(v3.dot(geo.case_normal(C), geo.case_tangent(C)) == 0.0) & holds(f64.abs(geo.det(geo.case_affine(C))) > limit.geo_eps_det))
        => holds(f64.abs(v3.dot(geo.inverse_transpose_apply(geo.case_affine(C), geo.case_normal(C)), geo.linear_apply(geo.case_affine(C), geo.case_tangent(C))))
                 =< 1.0e-12 * geo.v3_norm(geo.case_normal(C)) * geo.v3_norm(geo.linear_apply(geo.case_affine(C), geo.case_tangent(C)))
                    * geo.v3_norm(geo.inverse_transpose_apply(geo.case_affine(C), geo.case_normal(C))))).
evidence := sampled(gen.TangentNormalAffineCase, 10000).
```

### REQ-GEO-007 — Exact TRS decomposition of an affine map

- **Statement:** `Affine3::decompose_exact(m)` returns `Some(t)` only when `Affine3::from_transform(&t)` equals `m` in every
  field, and `None` otherwise. "Equal in every field" means equal canonical `f64` bit patterns, where `−0.0` and `+0.0`
  are the same value (data-model/serialization.md §2.2). The procedure is the algorithm stated under `type:Affine3` below.
  A bake stores `NodeTransform::Trs` only on `Some` (editor/non-destructive/bake.md §4.1, ADR-0515). `None` is not a
  proof that no reproducing `Transform` exists: it means that the procedure below found none, and the stored value is then
  `NodeTransform::Affine`, which keeps the result exact.
- **Priority:** must

#### AC-GEO-007.1 — Every returned transform reproduces its input

- **Criterion:** For 10 000 seeded inputs, half of them `m = Affine3::from_transform(&t)` for seeded valid `t` and half
  seeded general affine maps with `|det| > GEO_EPS_DET`, every `Some(t)` returned satisfies `from_transform(&t)` equal to
  `m` in canonical bits (exact).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, geo.affine_input,
        holds(geo.decompose_exact(M) \== None())
        => holds(geo.canonical_bits(geo.from_transform(geo.some_value(geo.decompose_exact(M)))) == geo.canonical_bits(M))).
evidence := sampled(gen.AffineInputHalfFromTransform, 10000).
```

#### AC-GEO-007.2 — Exact TRS inputs decompose

- **Criterion:** For each of the 8 unit quaternions with one component equal to `±1` and the other components `0`, each
  scale triple with every component in `{−2, −1, −1/2, 1/2, 1, 2}` (216 triples), and each translation in
  `{(0, 0, 0), (1, −2, 1/2)}` (3 456 cases in total), `decompose_exact(&from_transform(&t))` returns `Some(t')` and
  `from_transform(&t')` equals `from_transform(&t)` in canonical bits (exact). These inputs are exact in binary64 at every
  step of the procedure, so the criterion is decidable by enumeration.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(Q, geo.axis_unit_quaternion, all(S, geo.half_power_scale_triple, all(X, geo.exact_translation,
        holds(geo.decompose_exact(geo.from_transform(geo.trs(Q, S, X))) \== None())
        & holds(geo.canonical_bits(geo.from_transform(geo.some_value(geo.decompose_exact(geo.from_transform(geo.trs(Q, S, X))))))
                == geo.canonical_bits(geo.from_transform(geo.trs(Q, S, X))))))).
evidence := exhaustive.
```

#### AC-GEO-007.3 — Shear and non-uniform scale under rotation are refused

- **Criterion:** `decompose_exact` returns `None` (exact) for (a) the shear `m` with columns `(1, 0, 0)`, `(1/4, 1, 0)`,
  `(0, 0, 1)` and (b) `m = R · diag(2, 1, 1) · Rᵀ` with `R` the rotation by `0.6` rad about `(1, 1, 0)/√2`, which has
  non-orthogonal columns. In both, the columns of every candidate's `from_transform` are orthogonal to within rounding, so
  no candidate reproduces `m`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(geo.decompose_exact(geo.shear_matrix()) == None())
    & holds(geo.decompose_exact(geo.rotated_non_uniform_scale_matrix()) == None()).
evidence := [concrete, concrete].
```

### REQ-GEO-009 — JSON form of GEO value types

- **Statement:** The JSON form of the GEO value types is the form of data-model/serialization.md §6, with these GEO
  shapes: `Vec2` is `[x, y]`, `Vec3` is `[x, y, z]`, `Quat` is `[x, y, z, w]`; `Mat3` is the object `{ "cols": [c0, c1, c2] }`
  with each `c_i` a `Vec3` array in column order; `Affine3` is the object `{ "m": Mat3, "t": Vec3 }`; `Transform` is the
  object `{ "translation": Vec3, "rotation": Quat, "scale": Vec3 }`. Every number is an `f64` in the form of
  serialization.md §6. The decoder rejects arrays of the wrong length and objects with any other field set.
- **Priority:** must

#### AC-GEO-009.1 — Lossless round trip of the GEO JSON forms

- **Criterion:** For 100 000 seeded values of each of `Vec2`, `Vec3`, `Quat`, `Mat3`, `Affine3` and `Transform`,
  `from_json(to_json(v))` has the same canonical bytes as `v` (exact). For 50 000 mutated documents (an array of length
  one more or one fewer than stated, an extra or missing object field, a non-finite number), the decoder rejects 100 %
  with `err:validate.decode_failed` (exact).
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [seeded_values(100000, types(Vec2, Vec3, Quat, Mat3, Affine3, Transform)), mutated_documents(50000, kinds(array_length_plus_one, array_length_minus_one, extra_field, missing_field, non_finite_number))].
forward := [to_json].
backward := [from_json].
samples := 100000.
expect := [canonical_bytes(from_json(to_json(v))) == canonical_bytes(v), mutated_document_decode_result == Err("validate.decode_failed")].
```

## Type definitions

### type:Vec2

- **Owner:** GEO

Planar vector: two `f64` fields `x`, `y`. Operations are those of the allow-list above; `dot` sums `x` then `y`.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Default)]
#[repr(C)]
pub struct Vec2 { pub x: f64, pub y: f64 }

impl Vec2 { pub const ZERO: Vec2 = Vec2 { x: 0.0, y: 0.0 }; }
```

### type:Vec3

- **Owner:** GEO

Three-dimensional vector: `x`, `y`, `z` as `f64`, `repr(C)`. Right-handed; axes as in contracts §7.2.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Default)]
#[repr(C)]
pub struct Vec3 { pub x: f64, pub y: f64, pub z: f64 }

impl Vec3 {
    pub const ZERO: Vec3 = Vec3 { x: 0.0, y: 0.0, z: 0.0 };
    pub const ONE: Vec3 = Vec3 { x: 1.0, y: 1.0, z: 1.0 };
    pub fn dot(self, o: Vec3) -> f64;           // (x·x' + y·y') + z·z'
    pub fn cross(self, o: Vec3) -> Vec3;        // (y·z' − z·y', z·x' − x·z', x·y' − y·x')
    pub fn length(self) -> f64;                 // sqrt(dot)
    pub fn normalize(self) -> Vec3;             // componentwise self / length (a division, length = sqrt(dot))
}
```

### type:Quat

- **Owner:** GEO

Rotation quaternion, stored `(x, y, z, w)` as four `f64` fields. Valid rotations satisfy `| |q| − 1 | ≤ GEO_EPS_UNIT`.
The quaternion `q` rotates a vector `v` as `q v q*`. `IDENTITY` is `(0, 0, 0, 1)`.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(C)]
pub struct Quat { pub x: f64, pub y: f64, pub z: f64, pub w: f64 }

impl Quat {
    pub const IDENTITY: Quat = Quat { x: 0.0, y: 0.0, z: 0.0, w: 1.0 };
    pub fn mul_quat(self, o: Quat) -> Quat;    // Hamilton product
    pub fn mul_vec3(self, v: Vec3) -> Vec3;    // q v q*, written out in arithmetic
    pub fn conjugate(self) -> Quat;
    pub fn dot(self, o: Quat) -> f64;
    pub fn length(self) -> f64;
}
```

The quaternion operations are fixed in the order of their floating-point operations, so that every target computes the same bits (AC-GEO-001.2). Every `+ - *` is one operation under the float rule of `traceability/mechanical-forms.md` section 2: the sixteen products of `mul_quat` are formed separately, and each component is the left-to-right sum of its four products as written; `mul_vec3` is `mul_quat` of `mul_quat` with the vector as a pure quaternion, then `conjugate`.

```noema quat.ops
def quat.x :: quat -> f64.
quat.x(Q) := x(Q).
def quat.y :: quat -> f64.
quat.y(Q) := y(Q).
def quat.z :: quat -> f64.
quat.z(Q) := z(Q).
def quat.w :: quat -> f64.
quat.w(Q) := w(Q).
def quat.mul :: quat -> quat -> quat.
quat.mul(A, B) := Quat(
  quat.w(A) * quat.x(B) + quat.x(A) * quat.w(B) + quat.y(A) * quat.z(B) - quat.z(A) * quat.y(B),
  quat.w(A) * quat.y(B) - quat.x(A) * quat.z(B) + quat.y(A) * quat.w(B) + quat.z(A) * quat.x(B),
  quat.w(A) * quat.z(B) + quat.x(A) * quat.y(B) - quat.y(A) * quat.x(B) + quat.z(A) * quat.w(B),
  quat.w(A) * quat.w(B) - quat.x(A) * quat.x(B) - quat.y(A) * quat.y(B) - quat.z(A) * quat.z(B)).
def quat.conj :: quat -> quat.
quat.conj(Q) := Quat(-quat.x(Q), -quat.y(Q), -quat.z(Q), quat.w(Q)).
def quat.rotate :: quat -> v3 -> v3.
quat.rotate(Q, V) := R is quat.mul(quat.mul(Q, Quat(x(V), y(V), z(V), 0.0)), quat.conj(Q)),
  Vec3(quat.x(R), quat.y(R), quat.z(R)).
def quat.dot :: quat -> quat -> f64.
quat.dot(A, B) := quat.x(A) * quat.x(B) + quat.y(A) * quat.y(B) + quat.z(A) * quat.z(B) + quat.w(A) * quat.w(B).
def quat.identity :: quat.
quat.identity := Quat(0.0, 0.0, 0.0, 1.0).
def quat.make :: f64 -> v3 -> quat.
quat.make(W, V) := Quat(x(V), y(V), z(V), W).
def quat.pure :: v3 -> quat.
quat.pure(V) := Quat(x(V), y(V), z(V), 0.0).
def quat.vec :: quat -> v3.
quat.vec(Q) := Vec3(quat.x(Q), quat.y(Q), quat.z(Q)).
def quat.neg :: quat -> quat.
quat.neg(Q) := Quat(-quat.x(Q), -quat.y(Q), -quat.z(Q), -quat.w(Q)).
def quat.add :: quat -> quat -> quat.
quat.add(A, B) := Quat(quat.x(A) + quat.x(B), quat.y(A) + quat.y(B), quat.z(A) + quat.z(B), quat.w(A) + quat.w(B)).
def quat.scale :: quat -> f64 -> quat.
quat.scale(Q, S) := Quat(quat.x(Q) * S, quat.y(Q) * S, quat.z(Q) * S, quat.w(Q) * S).
def quat.div :: quat -> f64 -> quat.
quat.div(Q, S) := Quat(quat.x(Q) / S, quat.y(Q) / S, quat.z(Q) / S, quat.w(Q) / S).
def quat.normalize :: quat -> quat.
quat.normalize(Q) := quat.div(Q, f64.sqrt(quat.dot(Q, Q))).
```

**Further quaternion operations as definitions (WG-6756).** The physics blocks name the quaternion operations below, and each is stated in prose elsewhere; the block restates that prose and nothing more. The components are `x`, `y`, `z`, `w` of the record (`quat.x` to `quat.w` read them, and `quat.x(Q)` is the component `x` of `Q`). `quat.identity` is `(0, 0, 0, 1)`, the `IDENTITY` of `type:Quat` above. `quat.make(W, V)` is the quaternion with scalar part `W` and vector part `V` (`physics/constraints.md` section 3.3, the hinge block's prose), and `quat.vec(Q)` its vector part `(x, y, z)`, as the scalar and vector parts of `physics/constraints.md` section 3.5 use them. `quat.pure(V)` is the pure quaternion `(V, 0)`, as `physics/solver.md` section 2 (the orientation prediction) and `physics/constraints.md` section 2 use it. `quat.neg`, `quat.add` and `quat.scale` act per component, as `rigging/ik.md` (the notation paragraph before its first block) states, and `quat.div(Q, S)` divides each component by `S`, as `vec3.div` does in the same paragraph. `quat.normalize(Q)` is `Q / sqrt(Q · Q)` with each component divided once, the normalisation of `physics/determinism.md` section 2 rule 8, the caller having checked `Q · Q >= 1e-24` where that rule requires it. Every `+ - * /` and `sqrt` is one IEEE operation under the float rule above.

### type:Mat3

- **Owner:** GEO

The 3×3 linear map, stored column-major as three `Vec3` columns: `cols[i]` is the image of the unit axis `i`.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
#[repr(C)]
pub struct Mat3 { pub cols: [Vec3; 3] }

impl Mat3 {
    pub const IDENTITY: Mat3 = Mat3 {
        cols: [Vec3 { x: 1.0, y: 0.0, z: 0.0 }, Vec3 { x: 0.0, y: 1.0, z: 0.0 }, Vec3 { x: 0.0, y: 0.0, z: 1.0 }],
    };
    pub fn determinant(&self) -> f64;           // scalar triple product of the columns
    pub fn mul_vec3(&self, v: Vec3) -> Vec3;    // v.x·cols[0] + v.y·cols[1] + v.z·cols[2]
    pub fn mul_mat3(&self, o: &Mat3) -> Mat3;
    pub fn transpose(&self) -> Mat3;
}
```

### type:Affine3

- **Owner:** GEO

General affine map `p ↦ m·p + t`. Used for world transforms and for any composition that may
contain shear. A stored node carries `NodeTransform` (DATA), either `Trs(Transform)` or `Affine(Affine3)`; a bake
writes `Trs` when the composed result decomposes exactly and `Affine` otherwise (rulings-r1 R4.7).

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Affine3 {
    pub m: Mat3,   // columns are images of the unit axes
    pub t: Vec3,
}

impl Affine3 {
    pub const IDENTITY: Affine3 = Affine3 { m: Mat3::IDENTITY, t: Vec3::ZERO };
    /// Build from a validated TRS transform: m = R · diag(s).
    pub fn from_transform(tr: &Transform) -> Affine3;
    /// (self ∘ rhs)(p) = self.m (rhs.m p + rhs.t) + self.t
    pub fn compose(&self, rhs: &Affine3) -> Affine3;
    /// Adjugate inverse. Errors with singular_transform if |det| <= GEO_EPS_DET or κ_F > GEO_COND_MAX (ADR-0311).
    pub fn inverse(&self) -> Result<Affine3, GeometryError>;
    /// Exact inverse of from_transform (REQ-GEO-007): Some(t) only when from_transform(&t) reproduces self bit for bit.
    pub fn decompose_exact(m: &Affine3) -> Option<Transform>;
    pub fn determinant(&self) -> f64;
    pub fn transform_point(&self, p: Vec3) -> Vec3;
    pub fn transform_dir(&self, d: Vec3) -> Vec3;
    pub fn transform_normal(&self, n: Vec3) -> Vec3; // inverse transpose, renormalized
}
```

Algorithm for `from_transform`: column `i` is `s_i · R e_i`, where `R e_i` is computed as
`rotation * unit_axis_i` (arithmetic only). The translation is `tr.translation`.

Algorithm for `inverse`: (1) compute `det(m)` and, if `|det(m)| ≤ GEO_EPS_DET`, return `singular_transform`.
(2) Compute `adj(m)` by the three-term cofactor expansion (only `+ − × ÷`). (3) Compute
`κ_F = sqrt(Σ m_ij²) · sqrt(Σ adj_ij²) / |det(m)|` (the Frobenius bound on `‖m‖·‖m⁻¹‖`, arithmetic and `sqrt`
only); if `κ_F > GEO_COND_MAX`, return `singular_transform`. (4) The inverse linear part is `adj(m) / det(m)` and
the inverse translation is `−m⁻¹ t`. Conditioning is checked on every inversion, so no accepted inverse exceeds
the bound that AC-GEO-003.2 relies on.

Algorithm for `decompose_exact(m)` (REQ-GEO-007). Let `c_j` be the columns of `m.m` and `GEO_EPS_DET`, `GEO_EPS_SCALE`
the tolerances of `tolerances.md`.

1. If any entry of `m.m` or `m.t` is not finite, or `|det(m.m)| ≤ GEO_EPS_DET`, return `None`. Let `L_j = sqrt(dot(c_j, c_j))`.
   If some `L_j < GEO_EPS_SCALE`, return `None`.
2. Try the sign patterns `σ` in this fixed order. When `det(m.m) > 0`: `(+,+,+)`, `(−,−,+)`, `(−,+,−)`, `(+,−,−)`. When
   `det(m.m) < 0`: `(−,+,+)`, `(+,−,+)`, `(+,+,−)`, `(−,−,−)`. For each `σ`:
   a. Scale `s_j = σ_j · L_j`, and rotation columns `r_j = c_j / s_j` (componentwise division).
   b. Rotation quaternion `q` by Shepperd's method on the matrix whose column `j` is `r_j`; `a_ij` is the entry of row `i`,
      column `j`, and `τ = a_00 + a_11 + a_22`. Let `k` be the first of `(τ, a_00, a_11, a_22)` that holds the largest value.
      If `k` is `τ`: `h = 2·sqrt(1 + τ)`, `w = h/4`, `x = (a_21 − a_12)/h`, `y = (a_02 − a_20)/h`, `z = (a_10 − a_01)/h`.
      If `k` is `a_00`: `h = 2·sqrt(1 + a_00 − a_11 − a_22)`, `w = (a_21 − a_12)/h`, `x = h/4`, `y = (a_01 + a_10)/h`,
      `z = (a_02 + a_20)/h`. If `k` is `a_11`: `h = 2·sqrt(1 + a_11 − a_00 − a_22)`, `w = (a_02 − a_20)/h`,
      `x = (a_01 + a_10)/h`, `y = h/4`, `z = (a_12 + a_21)/h`. If `k` is `a_22`: `h = 2·sqrt(1 + a_22 − a_00 − a_11)`,
      `w = (a_10 − a_01)/h`, `x = (a_02 + a_20)/h`, `y = (a_12 + a_21)/h`, `z = h/4`. If the argument of `sqrt` is not
      positive, skip `σ`. Divide `(x, y, z, w)` by its length.
   c. `t = Transform { translation: m.t, rotation: q, scale: s }`. If `t.validate()` fails, skip `σ`.
   d. If `from_transform(&t)` equals `m` in canonical bits (REQ-GEO-007), return `Some(t)`.
3. Return `None`.

Only `+ − × ÷` and `sqrt` occur, so the procedure is deterministic on every target (contracts §10). Its candidates are
computed from `m` by rounding, so a `Transform` that reproduces `m` is not always found; REQ-GEO-007 makes this safe
because `None` keeps the value exact as `Affine`.

### type:Transform

- **Owner:** GEO

Local transform of a node, in parent space. TRS order: apply scale, then rotation, then
translation: `p_parent = R (S p) + t`.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Transform {
    pub translation: Vec3,   // metres
    pub rotation: Quat,      // unit quaternion
    pub scale: Vec3,         // dimensionless, may be negative
}

impl Transform {
    pub const IDENTITY: Transform = Transform {
        translation: Vec3::ZERO,
        rotation: Quat::IDENTITY,
        scale: Vec3::ONE,
    };
    pub fn validate(&self) -> Result<(), GeometryError>;
    /// Linear interpolation (see REQ-GEO-004).
    pub fn lerp(a: &Transform, b: &Transform, t: f64) -> Result<Transform, GeometryError>;
    /// Composition as Affine3 (see REQ-GEO-003).
    pub fn to_affine(&self) -> Affine3;
}
```

`lerp` algorithm: `translation = a.t + (b.t − a.t)·t`; `scale = a.s + (b.s − a.s)·t`;
`rotation` by the slerp rule of REQ-GEO-004 with angle `θ = acos(clamp(dot, −1, 1))` computed by
`eidovra_math::trig::acos`, and `sin` by `eidovra_math::trig::sin`. The result quaternion is
renormalized within `GEO_EPS_UNIT`. The result is then passed to `Transform::validate`, so a zero or
out-of-range scale component of the result is returned as that validation's code (AC-GEO-004.3); the input
scales of opposite sign are therefore only accepted when the interpolated scale stays outside `GEO_EPS_SCALE`.

**Vector operations as definitions (WG-6746).** The operations that the physics blocks name with the short type `v3` (`traceability/mechanical-forms.md` section 2: `v3` is `Vec3`) are the scalar and componentwise ones that the table of allowed operations of this file lists, each `+ - * /` one IEEE operation under the float rule: `v3.add` and `v3.sub` add and subtract componentwise, `v3.scale(V, S)` multiplies every component by `S`, `v3.div(V, S)` divides every component by `S`, `v3.neg` negates every component (IEEE negation, so `-0.0` stays distinguishable from `+0.0`), and `v3.make` and `v3.zero` build the vector. `v3.dot(A, B)` is `(a_x · b_x + a_y · b_y) + a_z · b_z` as the `Vec3::dot` comment states, each product and each sum one operation. `v3.cross(A, B)` is `(a_y · b_z − a_z · b_y, a_z · b_x − a_x · b_z, a_x · b_y − a_y · b_x)` as the `Vec3::cross` comment states (ledger WG-6755). A quotient by zero is outside the domain of the caller, which guards it as the text of the caller says (`physics/determinism.md` section 2 rule 7).

```noema v3.ops
def v3.make :: f64 -> f64 -> f64 -> v3.
v3.make(X, Y, Z) := Vec3(X, Y, Z).

def v3.zero :: v3.
v3.zero := Vec3(0.0, 0.0, 0.0).

def v3.add :: v3 -> v3 -> v3.
v3.add(A, B) := Vec3(x(A) + x(B), y(A) + y(B), z(A) + z(B)).

def v3.sub :: v3 -> v3 -> v3.
v3.sub(A, B) := Vec3(x(A) - x(B), y(A) - y(B), z(A) - z(B)).

def v3.scale :: v3 -> f64 -> v3.
v3.scale(V, S) := Vec3(x(V) * S, y(V) * S, z(V) * S).

def v3.div :: v3 -> f64 -> v3.
v3.div(V, S) := Vec3(x(V) / S, y(V) / S, z(V) / S).

def v3.neg :: v3 -> v3.
v3.neg(V) := Vec3(-x(V), -y(V), -z(V)).

def v3.dot :: v3 -> v3 -> f64.
v3.dot(A, B) := ((x(A) * x(B)) + (y(A) * y(B))) + (z(A) * z(B)).

def v3.cross :: v3 -> v3 -> v3.
v3.cross(A, B) := Vec3((y(A) * z(B)) - (z(A) * y(B)), (z(A) * x(B)) - (x(A) * z(B)), (x(A) * y(B)) - (y(A) * x(B))).
```

**Finite values as definitions (WG-6746).** A vector, a quaternion and a transform are finite when every `f64` component is finite (neither a NaN nor an infinity): `f64.finite` is `float.is_finite` (`std.f64.is_finite`), `v3.finite` and `quat.finite` hold when all their components do, and `transform.finite` when its translation, rotation and scale do. This is the "non-finite" test that the sandbox inputs of `physics/sim-state.md` section 5 and the decision tables of `physics/commands.md` use, and the finiteness that INV-GEO-001 requires of every stored `Transform` (the bounds of AC-GEO-002.1 are `Transform::validate`, not part of this test).

```noema geo.finite
def f64.finite :: f64 -> bool.
f64.finite(X) := float.is_finite(X).

def v3.finite :: v3 -> bool.
v3.finite(V) := f64.finite(x(V)) and f64.finite(y(V)) and f64.finite(z(V)).

def quat.finite :: quat -> bool.
quat.finite(Q) := f64.finite(x(Q)) and f64.finite(y(Q)) and f64.finite(z(Q)) and f64.finite(w(Q)).

def transform.finite :: transform -> bool.
transform.finite(T) := v3.finite(translation(T)) and quat.finite(rotation(T)) and v3.finite(scale(T)).
```

### type:Aabb2

- **Owner:** GEO

Axis-aligned 2-D bounds in the owning space's metres.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Aabb2 {
    pub min: Vec2,
    pub max: Vec2,   // min <= max componentwise
}

impl Aabb2 {
    pub fn from_points(points: &[Vec2]) -> Option<Aabb2>;
    pub fn union(a: Option<Aabb2>, b: Option<Aabb2>) -> Option<Aabb2>;
    pub fn contains(&self, p: Vec2) -> bool;      // inclusive
    pub fn intersects(&self, o: &Aabb2) -> bool;  // inclusive
    pub fn extent(&self) -> Vec2;                 // max − min
}
```

### type:Aabb3

- **Owner:** GEO

Axis-aligned 3-D bounds. `Option<Aabb3>` is the empty set.

```rust
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Aabb3 {
    pub min: Vec3,
    pub max: Vec3,
}

impl Aabb3 {
    pub fn from_points(points: &[Vec3]) -> Option<Aabb3>;
    pub fn union(a: Option<Aabb3>, b: Option<Aabb3>) -> Option<Aabb3>;
    pub fn contains(&self, p: Vec3) -> bool;
    pub fn intersects(&self, o: &Aabb3) -> bool;
    pub fn centre(&self) -> Vec3;   // (min + max) / 2
    pub fn extent(&self) -> Vec3;   // max − min
    pub fn transformed(&self, a: &Affine3) -> Aabb3; // bounds of the 8 transformed corners
}
```

`transformed` takes the componentwise min and max over the eight transformed corners. It is a
conservative bound for non-axis-aligned maps and exact for axis-aligned ones.

## Errors used in this file

This file returns `err:geometry.invalid_transform`, `err:geometry.singular_transform`,
`err:geometry.parameter_out_of_range` and `err:geometry.non_finite_value`, each defined with its trigger
in `errors.md` §1. The thresholds are the names `GEO_EPS_UNIT`, `GEO_EPS_SCALE`, `GEO_EPS_DET`,
`GEO_COORD_LIMIT` of `tolerances.md`. `GEO_EPS_DET` is defined there as `1e-30`, an absolute bound on `|det(m)|` of an
`Affine3`. It is the bound of the `Affine` validity rule of data-model/asset-node.md (ADR-0215), and it is used by
`Affine3::inverse` and `Affine3::decompose_exact` in this file.

## Invariants

### INV-GEO-001 — Transform components are finite and bounded

- **Statement:** Every stored `Transform` satisfies the limits of AC-GEO-002.1. Operations producing
  a `Transform` either satisfy the limits or return an error.
- **Verification:** property

```formal
statement := all(T, geo.stored_transform, holds(geo.transform_validate(T) == Ok()))
    & all(O, geo.transform_producing_operation,
        holds(geo.operation_is_error(O) or geo.transform_validate(geo.operation_value(O)) == Ok())).
evidence := [universal, universal].
```

### INV-GEO-002 — Aabb ordering

- **Statement:** For every stored `Aabb2` or `Aabb3`, `min ≤ max` componentwise, and no component
  is non-finite.
- **Verification:** property

```formal
statement := all(B, geo.stored_aabb, all(I, u8,
        holds(I < geo.aabb_dimension(B))
        => (holds(geo.aabb_min(B, I) =< geo.aabb_max(B, I)) & holds(f64.finite(geo.aabb_min(B, I)) and f64.finite(geo.aabb_max(B, I)))))).
evidence := universal.
```

## Rust dependencies

Helper functions `quat_from_axis_angle`, `sin_cos` and `acos` are in the `geometry::vectors`
module, which calls `eidovra_math::trig` only. The module depends on no third-party crate (ADR-0015, ADR-0109).
The types of this file are the emitted shape of Noema record definitions; the Noema definitions are the source.
