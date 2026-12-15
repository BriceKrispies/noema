# Eidos catalog: core operations

Owner: SYN. The core family: conversions, scalar, vector and logic arithmetic, comparisons, transforms, lists, options and
stream keys. Every operation in this file has `catalog_version` 1.

## 1. Conventions

- **Signature** uses the variables of `language/types.md` §6.1. `Num` is `Int` or any `Scalar<d>`. `Vec` is `Vec2<d>` or
  `Vec3<d>`. `T` is the single type the call binds.
- **Default** is the value used when an optional argument is omitted. Omitted optional arguments are not stored in a graph
  (`language/graph-model.md` G3).
- **Class** is the fuel class of `semantics/limits-and-fuel.md` §3. This column is the only place a class is assigned (ADR-0269).
- **Errors** are the codes of `semantics/errors.md` §3. Every operation may also raise the arguments' own validity errors.
- Every operation is total on its domain. Outside its domain it raises the error stated; it never produces NaN or infinity
  (ADR-0008, contracts §10).
- Scalar results are computed in f64. Transcendental functions are the libm functions of contracts §10.3, never the `std`
  methods; under ADR-0015 they are Noema definitions with agreement evidence (Noema WG-6582), and the emitted Rust calls them through `eidovra-math`.

## 2. Conversions and rounding

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `real` | `(value: Int) -> Real` | none | S | The integer converted to f64 exactly. | `invalid_argument` when `|value| > 2^53` (arg `value`, reason `not_exact`) |
| `round` | `(value: Real, mode: Str = "half_even") -> Int` | `"half_even"` | S | `mode` is `half_even`, `floor`, `ceil` or `trunc`. `half_even` rounds ties to the even integer (contracts §10.7). | `invalid_argument` for an unknown mode (arg `mode`); `arithmetic` when the result is outside `i64` |

## 3. Arithmetic

Dimension rules are those of `language/types.md` §7. Operands are checked before the operation.

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `add` | `(lhs: T, rhs: T) -> T`, `T` in `Int`, `Scalar<d>`, `Vec2<d>`, `Vec3<d>` | none | S | Componentwise sum. Int sum is checked i64. | `arithmetic` on Int overflow or a non-finite result |
| `sub` | `(lhs: T, rhs: T) -> T`, same `T` as `add` | none | S | Componentwise difference. | as `add` |
| `mul` | `(lhs: Int, rhs: Int) -> Int`; `(lhs: Scalar<a>, rhs: Scalar<b>) -> Scalar<a+b>`; `(lhs: Scalar<a>, rhs: Vec<b>) -> Vec<a+b>`; `(lhs: Vec<a>, rhs: Scalar<b>) -> Vec<a+b>` | none | S | Product of the forms of `language/types.md` §7, the vector forms componentwise. Int times Int is checked i64. | as `add`; `unit_mismatch` on a dimension exponent outside `-4..=4` |
| `div` | `(lhs: Int, rhs: Int) -> Int`; `(lhs: Scalar<a>, rhs: Scalar<b>) -> Scalar<a-b>`; `(lhs: Vec<a>, rhs: Scalar<b>) -> Vec<a-b>` | none | S | Quotient of the forms of `language/types.md` §7, the vector form componentwise. The Int quotient truncates toward zero (`-7 / 2` is `-3`, `7 / -2` is `-3`). `Int / Scalar` and `Scalar / Int` do not type-check (`type_mismatch`). | `arithmetic` on zero divisor or overflow |
| `neg` | `(value: T) -> T`, `T` in `Int`, `Scalar<d>`, `Vec2<d>`, `Vec3<d>` | none | S | Negation. | `arithmetic` on the i64 minimum |
| `abs` | `(value: Num) -> same` | none | S | Absolute value. | `arithmetic` on the i64 minimum |
| `min`, `max` | `(lhs: Num, rhs: Num) -> Num` | none | S | Smaller or larger value; ties return `lhs`. | `type_mismatch` when the dimensions differ |
| `clamp` | `(value: Num, lo: Num, hi: Num) -> Num` | none | S | `min(max(value, lo), hi)`. | `invalid_argument` when `lo > hi` (arg `lo`, reason `lo_above_hi`) |
| `lerp` | `(lhs: T, rhs: T, t: Real) -> T`, `T` in `Scalar<d>`, `Vec2<d>`, `Vec3<d>` | none | S | `lhs + (rhs - lhs) * t` with each operation correctly rounded, in the order shown. | `type_mismatch` when `lhs` and `rhs` differ, or when they are `Int` (convert with `real`) |
| `smoothstep` | `(edge0: Real, edge1: Real, value: Real) -> Real` | none | S | With `s = clamp((value - edge0) / (edge1 - edge0), 0, 1)`, the result is `s * s * (3 - 2 * s)`. | `arithmetic` when `edge0 == edge1` |
| `sqrt` | `(value: Scalar<a>) -> Scalar<a/2>` | none | S | Correctly rounded square root. | `unit_mismatch` when an exponent is odd; `arithmetic` when `value < 0` |
| `pow` | `(base: Real, exponent: Real) -> Real` | none | S | `base` raised to `exponent` through libm `pow`. | `arithmetic` when the result is not finite, or `base < 0` with a non-integer exponent |
| `exp` | `(value: Real) -> Real` | none | S | e raised to `value` through libm. | `arithmetic` when the result is not finite |
| `ln` | `(value: Real) -> Real` | none | S | Natural logarithm through libm. | `arithmetic` when `value <= 0` |
| `sin`, `cos`, `tan` | `(value: Angle) -> Real` | none | S | Trigonometric function of a radian value through libm. | `arithmetic` when the result is not finite (`tan` at a pole) |
| `atan2` | `(y: Num, x: Num) -> Angle` | none | S | Angle of `(x, y)` in `(-pi, pi]` through libm. `atan2(0, 0)` is `0.0`. | `type_mismatch` when `y` and `x` differ in dimension |

## 4. Vectors and geometry values

A vector written `(a, b, c)` in a Default or Semantics column of the catalog is the value `vec3(x: a, y: b, z: c)` in the dimension of the argument that it fills. It is notation of the catalog, not Eidos syntax: the grammar has no tuple literal (`language/syntax.md` §4).

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `vec2` | `(x: Num, y: Num) -> Vec2<d>` | none | S | Vector of two components of one dimension `d`. A component of type `Int` is the `Scalar<Dimensionless>` of its exact value, so `d` is bound by the components: all `Scalar<e>` give `d = e`, and all `Int` give `d = Dimensionless`. | `type_mismatch` when the dimensions of the components differ, where an `Int` component has the dimension `Dimensionless` (so `vec2(x: 1, y: 0.5m)` is refused); `invalid_argument` for an `Int` component with `|value| > 2^53` (arg `x` or `y`, reason `not_exact`) |
| `vec3` | `(x: Num, y: Num, z: Num) -> Vec3<d>` | none | S | As `vec2`, with three components. `vec3(x: 1, y: 0, z: 0)` is the `Vec3<Dimensionless>` `(1.0, 0.0, 0.0)`. | as `vec2`, with arg `x`, `y` or `z` |
| `dot` | `(lhs: Vec<a>, rhs: Vec<b>) -> Scalar<a+b>` | none | S | Sum of componentwise products, summed in component order. The two dimension variables are independent (`language/types.md` §6.1). | `type_mismatch` when arities differ |
| `cross` | `(lhs: Vec3<a>, rhs: Vec3<b>) -> Vec3<a+b>` | none | S | The right-handed cross product in component formulas, evaluated in the order shown. | none beyond operand checks |
| `length` | `(value: Vec<a>) -> Scalar<a>` | none | S | Euclidean length, `sqrt` of the dot product with itself. | `arithmetic` when the result is not finite |
| `normalize` | `(value: Vec<a>) -> Vec<Dimensionless>` | none | S | `value / length(value)`. | `arithmetic` when the length is zero |
| `quat_axis_angle` | `(axis: Vec3<Dimensionless>, angle: Angle) -> Quat` | none | S | Unit quaternion of a rotation of `angle` about `axis`. The axis is normalized first. | `arithmetic` when the axis is zero |
| `transform` | `(translation: Vec3<Length>, rotation: Quat, scale: Vec3<Dimensionless>) -> Transform` | `translation` = `(0, 0, 0)`; `rotation` = the identity quaternion; `scale` = `(1, 1, 1)` | S | The GEO transform with these components. `transform()` with every default is the identity transform (ADR-0267). | `invalid_argument` when `scale` has a zero component (arg `scale`, reason `zero_scale`) |
| `transform_compose` | `(outer: Transform, inner: Transform) -> Transform` | none | S | The transform equal to applying `inner`, then `outer`. Defined when `outer.scale` is uniform (all components equal) or `inner.rotation` is the identity. Let `R_o, S_o, t_o` and `R_i, S_i, t_i` be the components. If `outer` is uniform with factor `s`: `R = R_o R_i`, `S = s · S_i`, `t = s R_o t_i + t_o`. Else if `inner.rotation` is the identity: `R = R_o`, `S = S_o ⊙ S_i` (componentwise), `t = R_o (S_o ⊙ t_i) + t_o`. The result is `R (S p) + t`. | `invalid_argument` when neither condition holds (arg `inner`, reason `non_trs`) |
| `euler_xyz` | `(angles: Vec3<Angle>) -> Quat` | none | S | Intrinsic rotation `q_z * q_y * q_x` where `q_x`, `q_y`, `q_z` are the quaternions about the X, Y and Z axes by `angles.x`, `angles.y`, `angles.z`. | none |

## 5. Comparisons and logic

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `eq`, `ne` | `(lhs: T, rhs: T) -> Bool`, `T` in `Bool`, `Int`, `Str`, `Scalar<d>`, `Vec2<d>`, `Vec3<d>` | none | S | Equality under the rules of `semantics/evaluation.md` §4.3 for `Scalar` (IEEE `==`, so `-0.0 == 0.0`). Strings compare bytewise. | `type_mismatch` when types differ |
| `lt`, `le`, `gt`, `ge` | `(lhs: T, rhs: T) -> Bool`, `T` in `Int`, `Scalar<d>` | none | S | Order comparison. | `type_mismatch` when types differ |
| `and`, `or` | `(lhs: Bool, rhs: Bool) -> Bool` | none | S | Logical conjunction and disjunction. Both operands are demanded (strict, `evaluation.md` §3). | none |
| `not` | `(value: Bool) -> Bool` | none | S | Logical negation. | none |

## 6. Lists

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `range` | `(count: Int) -> List<Int>` | none | L | `[0, 1, ..., count - 1]`. | `invalid_argument` when `count < 0` (arg `count`); `limit_exceeded` when `count > max_list_len` |
| `len` | `(value: List<T>) -> Int` | none | L | Number of elements. | none |
| `at` | `(list: List<T>, index: Int) -> T` | none | L | The element at `index`, counted from 0. Lazy in no operand. | `index_out_of_range` when `index` is not in `0..len` |
| `concat` | `(items: List<Parts>) -> Parts` | none | P | Concatenates the `Parts` values in order, normalizes ordinals (`semantics/evaluation.md` §8.3) and then sorts the result by identity `(key, emitter, ordinal)` (`semantics/evaluation.md` §8.4), as `compose` does, so the result satisfies the ordering invariant of `language/types.md` §3.1 whatever the order of the inputs. | `limit_exceeded` above `max_parts` |
| `key_of` | `(base: Str, key: Str) -> Str` | none | S | `base` followed by `.` and `key`. `key` is an author-supplied stable name; identities of other elements survive insertion (`semantics/seeds-and-keys.md` §2.4, ADR-0261). | `invalid_argument` when the result is not a valid stream key (arg `key`, reason `bad_stream_key`) |
| `key_of_index` | `(base: Str, index: Int) -> Str` | none | S | `base` followed by `.` and the decimal form of `index`. Positional: inserting before an element renames every later element (ADR-0261). | `invalid_argument` when `index < 0` (arg `index`) or the result is not a valid stream key (arg `base`, reason `bad_stream_key`) |

## 7. Options

| Op | Signature | Default | Class | Semantics | Errors |
|---|---|---|---|---|---|
| `option_some` | `(value: T) -> Option<T>` | none | S | The present option holding `value`. | none |
| `option_none` | `() -> Option<T>` | none | S | The absent option. Its `T` comes only from the binding's annotation (`language/types.md` §5.2, T-None). | `type_mismatch` when no annotation determines `T` |
| `is_some` | `(value: Option<T>) -> Bool` | none | S | True when a value is present. | none |
| `unwrap_or` | `(value: Option<T>, default: T) -> T` | none | S | The held value when present, else `default`. Both operands are demanded (strict, `semantics/evaluation.md` §3). | none |

## 8. Requirements and tests

The core family is covered by REQ-SYN-029 and REQ-SYN-030 (`requirements-runtime.md`). Each operation has the golden tests of
`tests.md` §4.
