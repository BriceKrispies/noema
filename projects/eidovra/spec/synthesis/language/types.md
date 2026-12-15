# Eidos type system

Owner: SYN. Defines `type:GenType`, `type:Dim`, `type:GenPart`, `type:PartBody` and the typing judgments.
Geometry, raster, rig, art and palette types are owned by GEO, RAS, RIG and ART. They appear here as
members of `GenType` and `GenValue` and are referenced by their owner's names (`Mesh3`, `Shape`,
`Curve3`, `Transform`, `PixelBuffer`, `ColorMode`, `Skeleton`, `Palette`, `Pattern`, `SemanticKey`,
`SemanticTag`, `ContentHash`). They are never redefined here. The one SYN type that this file uses by name, `SemanticKey`, is
defined in `semantics/seeds-and-keys.md` §2.1 (`type:SemanticKey`, with its constructor and its grammar of 1 to 64 bytes, ADR-0274).

## 1. Principles

1. **Static.** Every node has exactly one type, computed before evaluation. A source whose nodes do not
   type-check is never evaluated.
2. **Dimensioned.** Every continuous scalar carries a physical dimension. `2.0m + 1.0s` is a type error.
3. **Monomorphic user code.** User bindings have one type each. Polymorphism exists only inside the
   catalog's signatures (variables of §6.1), instantiated per call site.
4. **Bidirectional where needed.** Types synthesize bottom-up. Three forms cannot synthesize and require an
   annotation: the empty list `[]`, `option_none()`, and parameter and output declarations.
5. **No implicit conversions except one.** The only implicit conversion is the literal widening of §5.4.
6. **Geometry is metric.** Geometry values (`Polyline`, `Polygon`, `Curve2`, `Curve3`, `Shape`, `Mesh3`)
   are stored in metres (contracts §7.1). Their points are Length-dimensioned by definition; the type
   carries no dimension tag for them.

## 2. Dimensions

### type:Dim

- **Owner:** SYN

```rust
/// Physical dimension as integer exponents over the five base dimensions.
/// Index order is fixed: 0 Length, 1 Angle, 2 Time, 3 Pixel, 4 Mass.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct Dim {
    pub exp: [i8; 5],
}

impl Dim {
    pub const DIMENSIONLESS: Dim = Dim { exp: [0, 0, 0, 0, 0] };
    pub const LENGTH: Dim = Dim { exp: [1, 0, 0, 0, 0] };
    pub const ANGLE: Dim = Dim { exp: [0, 1, 0, 0, 0] };
    pub const TIME: Dim = Dim { exp: [0, 0, 1, 0, 0] };
    pub const PIXEL: Dim = Dim { exp: [0, 0, 0, 1, 0] };
    pub const MASS: Dim = Dim { exp: [0, 0, 0, 0, 1] };
}
```

Invariant: every exponent lies in `-4..=4`. A product or quotient that would leave this range is
`err:generator.unit_mismatch`, reported at the binding.

| Surface alias | Meaning |
|---|---|
| `Dimensionless` (only as `Scalar<Dimensionless>`, `Vec2<Dimensionless>`, `Vec3<Dimensionless>`) | `Dim::DIMENSIONLESS` |
| `Real` | `Scalar<Dimensionless>` |
| `Length` | `Scalar<Length>` |
| `Angle` | `Scalar<Angle>` |
| `Time` | `Scalar<Time>` |
| `Pixel` | `Scalar<Pixel>` |
| `Mass` | `Scalar<Mass>` |

Compound dimensions (for example length squared, from `Length * Length`) have no surface alias. Arithmetic
produces them. A binding may leave them unannotated. An annotation can name only the aliases above and the
`Scalar<dim>`, `Vec2<dim>`, `Vec3<dim>` forms with a single base dimension; a compound dimension cannot be
annotated in version 1 and an annotation that would need one is `err:generator.type_mismatch`.

Rule: an annotation must equal the computed type exactly, apart from the literal widening of §5.4.

## 3. The type

### type:GenType

- **Owner:** SYN

```rust
/// The type of a value in Eidos. Closed set.
#[derive(Clone, PartialEq, Eq, Debug)]
pub enum GenType {
    Bool,
    Int,                              // i64
    Str,                              // UTF-8 string, at most max_string_bytes bytes
    Scalar(Dim),                      // f64 with dimension
    Vec2(Dim),                        // GEO Vec2 representation with an Eidos dimension tag
    Vec3(Dim),                        // GEO Vec3 representation with an Eidos dimension tag
    Quat,                             // GEO Quat
    Transform,                        // GEO Transform (TRS)
    Curve2,                           // GEO Curve<Vec2>, metres
    Curve3,                           // GEO Curve<Vec3>, metres
    Shape,                            // GEO Shape, volumetric primitive
    Polyline,                         // GEO Polyline, planar, metres
    Polygon,                          // GEO Polygon, planar, metres
    Mesh3,                            // GEO Mesh3, triangle mesh, metres
    Skeleton,                         // RIG Skeleton
    Palette,                          // RAS Palette
    Pattern,                          // ART Pattern
    Raster(ColorMode),                // RAS PixelBuffer in one colour mode; version 1 allows Rgba and Grayscale
    Part,                             // GenPart, one semantic part (§3.1)
    Parts,                            // ordered sequence of GenPart (§3.1)
    List(Box<GenType>),               // ordered, finite, length <= max_list_len
    Option(Box<GenType>),             // absent or one value
}
```

`ColorMode` is owned by RAS (`Rgba`, `Grayscale`, `Indexed { transparent }`). A `Raster(ColorMode)` type is
well-formed only when its mode is `Rgba` or `Grayscale`.

There is no `Result` type and no function type. An operation either yields a value or aborts evaluation
with a `GenError` (`semantics/errors.md`). Failure is never a value inside a graph; a partial result is
expressed as `Option`. A scope block is a syntactic argument of `map` and `repeat`; it is not a value
(`graph-model.md` §5). **Decision:** ADR-0257.

### 3.1 Part and Parts

### type:GenPart

- **Owner:** SYN

```rust
/// One semantic part: a geometric or raster body with a semantic key and a placement.
pub struct GenPart {
    pub key: SemanticKey,             // SYN type (seeds-and-keys.md §2.1, rulings-r1 R3.4); [a-z0-9][a-z0-9._-]*, 1..=64 bytes
    pub emitter: GenNodePath,         // path of the node that created this part (graph-model.md §2)
    pub ordinal: u32,                 // index among parts with the same key from the same emitter, from 0
    pub fingerprint: ContentHash,     // element fingerprint for EDIT (seeds-and-keys.md §5.1), not part of identity
    pub body: PartBody,
    pub transform: Transform,         // GEO Transform, child-to-parent placement
    pub tags: Vec<SemanticTag>,       // DATA type; sorted bytewise and unique (`part` rejects duplicates, ADR-0268)
    pub material: Option<SmolStr>,    // material reference name from the project library, or None
}

```

### type:PartBody

- **Owner:** SYN

```rust
pub enum PartBody {
    Mesh(Mesh3),
    Shape(Shape),
    Curve(Curve3),
    Raster(PixelBuffer),              // RAS raster in the mode the part declares
    Empty,                            // placement-only part (group anchors); no geometry
}
```

```rust
pub type Parts = Vec<GenPart>;   // sorted by (key, emitter, ordinal), unique by the identity triple
```

`Parts` is an ordered sequence sorted by the identity triple `(key, emitter, ordinal)`: `key` in byte-wise
lexicographic order, then `emitter` lexicographic over its key segments, then `ordinal` numerically. The
identity of a part is the triple `(emitter, key, ordinal)`. The identity is unique within every `Parts` value by
construction: every operation that builds a collection of parts renumbers ordinals (`semantics/evaluation.md`
§8.3). Parts with equal `key` and different identities are allowed; `select_part` on such a key is
`err:generator.ambiguous_part`.

## 4. Well-formedness

A type is well-formed when:

- every `Scalar`, `Vec2`, `Vec3` dimension has exponents in `-4..=4`;
- `List(T)` and `Option(T)` have a well-formed `T`;
- `List` nesting depth is at most 4 (`List<List<List<List<T>>>>` is the limit); deeper nesting is
  `err:generator.type_mismatch` at the annotation;
- `List` and `Option` nest at most 8 levels together (WG-6877: a deeper `Option(Option(..))` chain is `err:generator.type_mismatch` at the annotation too); the canonical encoders of `GenType` and `GenValue` rely on the bound, which the application build checks as a declared recursion depth;
- `Raster(mode)` has `mode` equal to `Rgba` or `Grayscale`.

## 5. Typing judgments

Notation: `Γ` is the typing environment (names of the current scope chain and their types); `Δ` is the
catalog signature table (`nodes/*.md`). `Γ ⊢ e : T` reads "`e` has type `T` in `Γ`".

### 5.1 Bindings and annotations

```
Γ ⊢ rhs : T         T well-formed         name ∉ dom(Γ_local)
-----------------------------------------------------------------  (T-Let-Annotated)
Γ ⊢ let name: T = rhs;  ⇒  Γ, name : T

Γ ⊢ rhs : T         name ∉ dom(Γ_local)
-----------------------------------------------------------------  (T-Let)
Γ ⊢ let name = rhs;     ⇒  Γ, name : T
```

For the annotated form the annotation must equal the synthesized type exactly, except for the literal
widening of §5.4. `Γ_local` is the scope being declared. A name that shadows a name of an outer scope is
`err:generator.duplicate_name`; Eidos has no shadowing.

A name is used only after its declaration: `err:generator.forward_reference` when a name is used before its
`let`; `err:generator.unknown_name` when it is declared nowhere.

### 5.2 Names, literals and collections

```
(T-Name)     Γ(x) = T                              ⊢ x : T
(T-Lit-Int)  ⊢ n : Int                            (unsuffixed integer)
(T-Lit-Real) ⊢ r : Scalar<Dimensionless>          (unsuffixed real)
(T-Lit-Unit) ⊢ v u : Scalar<dim(u)>               (suffixed number; u in syntax.md §4.1)
(T-Lit-Bool) ⊢ true | false : Bool
(T-Lit-Str)  ⊢ "s" : Str
(T-List)     Γ ⊢ e_i : T for all i  ⇒  Γ ⊢ [e_1, ..., e_k] : List<T>        (k >= 1)
(T-Nil)      annotation List<T>     ⇒  Γ ⊢ [] : List<T>
(T-None)     annotation Option<T>   ⇒  option_none() : Option<T>
```

`dim(u)` is the dimension of unit `u` per `syntax.md` §4.1: `m cm mm` Length; `rad deg` Angle; `s ms` Time;
`px` Pixel; `g kg` Mass.

### 5.3 Operations, field access and operator sugar

```
(T-Op)
  Δ(op) = ( a1: S1, ..., an: Sn ) -> R              each argument ai is named in the call
  Γ ⊢ ai : Ti        Ti matches Si under the instantiation σ of §6
  -------------------------------------------------------------------------------
  Γ ⊢ op(a1: x1, ..., an: xn) : σ(R)

(T-Field)   Γ ⊢ v : Vec3<d>   name ∈ {x, y, z}   ⇒   Γ ⊢ v.name : Scalar<d>
(T-Field2)  Γ ⊢ v : Vec2<d>   name ∈ {x, y}      ⇒   Γ ⊢ v.name : Scalar<d>
```

Field access takes a name operand (`syntax.md` §6). A name that is not `x`, `y`, `z` on `Vec3`, or not `x`, `y`
on `Vec2`, is `err:generator.unknown_name`.

Operator sugar. The parser maps every operator form to a call of the catalog operation below, with the
arguments named `lhs` and `rhs` (binary) or `value` (unary). The sugar has no other meaning; the graph
stores the call.

| Surface | Call |
|---|---|
| `a + b` | `add(lhs: a, rhs: b)` |
| `a - b` | `sub(lhs: a, rhs: b)` |
| `a * b` | `mul(lhs: a, rhs: b)` |
| `a / b` | `div(lhs: a, rhs: b)` |
| `a == b`, `a != b` | `eq(lhs: a, rhs: b)`, `ne(lhs: a, rhs: b)` |
| `a < b`, `a <= b`, `a > b`, `a >= b` | `lt`, `le`, `gt`, `ge` with `lhs` and `rhs` |
| `a && b`, `a || b` | `and(lhs: a, rhs: b)`, `or(lhs: a, rhs: b)` |
| `-x` | `neg(value: x)` |
| `!x` | `not(value: x)` |

### 5.4 Literal widening

**Rule (T-Widen).** An unsuffixed integer literal `n` in a position whose expected type is
`Scalar<Dimensionless>` is accepted with value `(f64) n`. It is `err:generator.invalid_literal` when
`|n| > 2^53`. No other implicit conversion exists. A variable of type `Int` is never widened; `real(value: x)`
is the explicit conversion (`nodes/catalog-core.md`).

An unsuffixed integer literal in a position expecting `Scalar<d>` with `d != Dimensionless` is
`err:generator.unit_mismatch`. In a position of the variable `Num` (`vec2` and `vec3` components included) an unsuffixed integer literal has type `Int`, so `vec3(x: 1, y: 0, z: 0)` is a `Vec3<Dimensionless>` and `vec3(x: 1, y: 0.0m, z: 0.0m)` is `err:generator.type_mismatch`.

### 5.5 Scope blocks

```
Γ_body = Γ_outer ∪ { item : T_item, index : Int }        (map, implicit names of §6.2)
Γ_body ⊢ bindings ; yield y ;   with   y : T_out         (T-Scope)
-----------------------------------------------------------------------------
the scope block has result type T_out
```

Outer names are visible inside a scope block; names declared inside it are local to it. The scope's `yield`
operand is required exactly once and must be last (`err:generator.syntax` otherwise). `T_out` is the type of
the `yield` operand.

### 5.6 Output and parameter declarations

```
param name: T = lit [in [lo, hi]];   requires  lit : T  (T-Widen applies),
                                     T ∈ { Int, Real, Scalar<d>, Bool, Str },
                                     and when present lo, hi : T with lo <= hi
output name: T = rhs;                requires  rhs : T;  T ∈ { Parts, Raster<Rgba>, Raster<Grayscale>,
                                     Palette, Pattern, Skeleton, Mesh3, Shape, Curve3, Polyline, Polygon }
```

A `param` is a graph node of kind `Param` (`graph-model.md` §4). A parameter is an `Int`, `Real`, a
dimensioned scalar, `Bool` or `Str`, with an optional closed range `in [lo, hi]` for the numeric types.
Categorical choices are an `Int` parameter that selects a case through the `choose` operation
(`nodes/surface-and-composition.md`). A parameter of type `Str` with a range is `err:generator.syntax`.

## 6. Catalog signatures

### 6.1 Signature notation

A catalog signature is `( arg: S, ... ) -> R`. Argument types and the result use the variables below.

| Variable | Matches |
|---|---|
| `Num` | `Int`, or `Scalar<d>` for any `d` |
| `Real` | `Scalar<Dimensionless>` |
| `Vec` | `Vec2<d>` or `Vec3<d>` for the same `d` |
| `Geom` | `Mesh3`, `Shape`, `Curve3` |
| `Planar` | `Polyline`, `Polygon` |
| `Body` | `Mesh3`, `Shape`, `Curve3`, `Raster<Rgba>` |
| `Any` | any `GenType` |
| `T` | any `GenType` bound by the signature (a single type per call) |

Instantiation σ maps each variable to one concrete type within a single call. A variable that occurs twice
must instantiate to the same type; a call whose arguments disagree is `err:generator.type_mismatch`.
`Vec2<d>` and `Vec3<d>` instantiate `Vec` only with equal `d`; `Num` with a `Scalar<d>` argument and an `Int`
argument is `err:generator.type_mismatch`, with one exception: the components of `vec2` and `vec3` treat an `Int` as `Scalar<Dimensionless>` (`nodes/catalog-core.md` §4).

The dimension variables `a` and `b` in `Vec<a>` and `Vec<b>` are independent. `Vec<a>` matches `Vec2<a>` or `Vec3<a>`
for any `a`. Two `Vec<…>` arguments of one call must have the same arity (both `Vec2` or both `Vec3`), otherwise the call is
`err:generator.type_mismatch`. The mixed-dimension `dot` is therefore accepted, for example `dot(Vec3<Length>, Vec3<Dimensionless>)`.

### 6.2 Implicit scope names

Within `map` bodies: `item : T_item` (the element of `over`) and `index : Int` (its position, from 0). Within
`repeat` bodies: `state : T_state` (the current state) and `index : Int` (the iteration number, from 0). No
other implicit names exist. These names are reserved (`syntax.md` §7.3).

## 7. Dimension rules for core arithmetic

| Form | Operand dimensions | Result |
|---|---|---|
| `add`, `sub` | equal: `Scalar<d>`, `Vec2<d>`, `Vec3<d>`, or `Int` | same type |
| `mul` | `Scalar<a>` × `Scalar<b>` | `Scalar<a+b>` |
| `mul` | `Scalar<a>` × `Vec{2,3}<b>` (either order) | `Vec{2,3}<a+b>` |
| `div` | `Int` / `Int` | `Int` |
| `div` | `Scalar<a>` / `Scalar<b>` | `Scalar<a-b>` |
| `vec2 vec3` | components all `Int`, or all `Scalar<d>` (an `Int` component counts as `Scalar<Dimensionless>`) | `Vec{2,3}<d>`, `Vec{2,3}<Dimensionless>` for `Int` components |
| `div` | `Vec{2,3}<a>` / `Scalar<b>` | `Vec{2,3}<a-b>` |
| `dot` | `Vec{2,3}<a>`, `Vec{2,3}<b>` (same arity) | `Scalar<a+b>` |
| `cross` | `Vec3<a>`, `Vec3<b>` | `Vec3<a+b>` |
| `length` | `Vec{2,3}<a>` | `Scalar<a>` |
| `normalize` | `Vec{2,3}<a>` | `Vec{2,3}<Dimensionless>`; `err:generator.arithmetic` when the length is 0 |
| `sqrt` | `Scalar<a>`, every `a_i` even | `Scalar<a/2>` |
| `pow` | `Real`, `Real` | `Real` |
| `sin cos tan` | `Angle` | `Real` |
| `atan2` | `Num`, `Num` of equal dimension | `Angle` |
| `exp ln` | `Real` | `Real` |
| `min max clamp abs neg` | same `Num` | same type |
| `eq ne` | same type in `Bool Int Str Scalar Vec2 Vec3` | `Bool` |
| `lt le gt ge` | same type, `Int` or `Scalar<d>` | `Bool` |
| `and or not` | `Bool` | `Bool` |

Int arithmetic (`add sub mul div` on `Int`): checked `i64` operations. Overflow is
`err:generator.arithmetic`. `div` truncates toward zero. Division by zero is `err:generator.arithmetic`.
`Int` and `Scalar` never mix except through `real` and `round` (`nodes/catalog-core.md`), and except that the components of `vec2` and `vec3` accept `Int` as `Scalar<Dimensionless>`.

`sin`, `cos` and `tan` take an `Angle`, whose SI value is the radian. A `Real` argument is `unit_mismatch`;
an explicit `rad` literal is the way to write one. (Version 1 therefore has no `Real` trigonometry.)

## 8. Algorithm: type checking

Type checking runs once per source, in declaration order, over the nodes of each scope, before any
evaluation. It is total: it returns a typed graph with every node typed, or the first error.

```rust
/// Check one scope. Returns Ok when every node in the scope type-checks.
fn check_scope(scope: &GenScope, env: &mut Env, depth: u8, limits: &ResourceLimits)
    -> Result<(), GenError> {
    if depth > limits.max_scope_depth { return Err(GenError::limit(Limit::ScopeDepth, scope_span)); }
    for node in &scope.nodes {
        let t = match &node.kind {
            GenNodeKind::Const(v)                    => literal_type(v)?,
            GenNodeKind::Param(decl)                 => check_param(decl, env)?,
            GenNodeKind::Alias(operand)              => env.lookup_operand(operand)?,
            GenNodeKind::Field { value, component }  => check_field(value, component, env)?,
            GenNodeKind::Call { op, args }           => check_call(op, args, env, depth, limits)?,
        };
        if let Some(ann) = &node.declared_type {
            if !accepts(ann, &t, &node.kind) {
                return Err(GenError::type_mismatch(&node.key, ann, &t, node.span));
            }
        }
        env.bind(&node.key, node.declared_type.clone().unwrap_or(t), node.span)?;  // duplicate_name inside
    }
    Ok(())
}
```

`accepts(ann, t, kind)` is `ann == t`, or the literal widening of §5.4 when `kind` is `Const`. `check_call`
resolves `op` in the catalog (an unknown operation is `err:generator.unknown_op`), matches every named argument
(`err:generator.unknown_argument`, `err:generator.missing_argument`, `err:generator.duplicate_argument`),
instantiates the signature (§6.1), checks the dimension rule (§7), and returns `σ(R)`. A dimension failure is
`err:generator.unit_mismatch`.

Complexity: O(N · A), where N is the number of nodes and A is the largest arity (A ≤ 10 for every catalog
operation). The check does not depend on parameter values; a `param` node's type is its declared type.

## 9. Diagnostics

A type error reports the node key, the expected type, the found type, the binding's source span and the graph
path (`semantics/errors.md` §2). `check_scope` stops at the first error of a scope. The query
`qry:generator.check` runs the check per scope and returns every error found, in declaration order, one per
node at most (`commands.md` §4).

## 10. Invariants

The invariants of this file are `INV-SYN-001` (the type of a node is a function of the graph alone) and
`INV-SYN-002` (checking never evaluates a node), defined in `invariants.md`. A node's type never depends on
parameter values or the seed.
