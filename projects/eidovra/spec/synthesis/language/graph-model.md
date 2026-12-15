# Eidos graph model

Owner: SYN. The canonical form of a generator is a typed DAG of nodes, `type:GenGraph`. This document
defines the graph's data structures, name resolution, scopes, the static checks that make a graph
valid, and the hashes that identify it. Surface text is specified in `syntax.md`; types in `types.md`;
evaluation in `semantics/evaluation.md`.

## 1. Canonical form

A generator's semantics is the graph. The source text is a serialization of the graph. The parser and
the printer are mutually inverse on graphs (`syntax.md` §8). Evaluation reads only the graph, never the
text.

Every node of the graph has:

- a **stable key** (`GenNodeKey`, §2), which is the binding name;
- a **kind** (§4) fixing its operation and its static arguments;
- a **declared or inferred type** (`types.md`).

No node refers to another node by position. References are by key. Every reference points to a node
declared earlier, so the dependency relation is acyclic (§8, rule G2).

## 2. Keys and node paths

### type:GenNodeKey

- **Owner:** SYN

Key of a node within its scope (rulings-r1 R6.11 and ANI's `ChannelTarget::GeneratorParameter` use it as the binding name).
Its canonical encoding, required by DATA (`data-model/components.md`, `data-model/identity.md` §3), is the postcard string
encoding of its text: a varint byte length followed by the UTF-8 bytes. The text is the binding name as printed, so two keys
are equal exactly when their encodings are equal.

```rust
/// Key of a node within its scope. Pattern [a-z][a-z0-9_]{0,63} (syntax.md §3.4).
/// Stored as SmolStr; construction validates the pattern and returns GenError::InvalidLiteral otherwise.
#[derive(Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct GenNodeKey(pub SmolStr);

/// Path from the generator root to a node: the keys of the scope-bearing call nodes that enclose it,
/// outermost first, then the node's own key. Length 1 for a top-level node.
/// Length is bounded by ResourceLimits::max_gen_path_depth (32, limits-and-fuel.md §2).
pub type GenNodePath = Vec<GenNodeKey>;
```

Keys are unique within a scope and are never shadowed (`types.md` §5.1). Keys in different scopes may
coincide; a node is identified globally by its node path. A scope block belongs to the call node that
takes it (§5). The path of a node inside a scope block is the path of that call node followed by the
node's key. Two scope blocks never belong to one call node (§5.3), so node paths are unique per
generator.

The key `yield` is reserved (§5.4). The names `item`, `index` and `state` are reserved inside scope
blocks (`syntax.md` §7.3).

Path depth: `len(node path) <= max_gen_path_depth`. A longer path is `err:generator.limit_exceeded`.
The scope depth limit (8) is stricter in practice, so this limit is never reached by a valid version-1
graph; it is still checked so that the `DerivationKey` encoding of DATA (`node_path` length 0..=32) is
always valid.

## 3. Values

```rust
/// A runtime or constant value of Eidos. Every value has exactly one GenType (types.md §3).
#[derive(Clone, PartialEq, Debug)]
pub enum GenValue {
    Bool(bool),
    Int(i64),
    Str(SmolStr),                              // at most max_string_bytes UTF-8 bytes
    Scalar { value: f64, dim: Dim, unit: Option<UnitLiteral> },
    Vec2 { value: [f64; 2], dim: Dim },        // GEO Vec2 representation; dim is an Eidos-side tag
    Vec3 { value: [f64; 3], dim: Dim },        // GEO Vec3 representation; dim is an Eidos-side tag
    Quat(Quat),                                // GEO
    Transform(Transform),                      // GEO
    Curve2(Curve2),                            // GEO; points in metres
    Curve3(Curve3),                            // GEO; points in metres
    Shape(Shape),                              // GEO volumetric primitive
    Polyline(Polyline2),                       // GEO; planar, points in metres (types.md GenType::Polyline)
    Polygon(Polygon),                          // GEO; points in metres
    Mesh3(Mesh3),                              // GEO; positions in metres
    Skeleton(Skeleton),                        // RIG
    Palette(Palette),                          // RAS
    Pattern(Pattern),                          // ART
    Raster { mode: ColorMode, pixels: PixelBuffer }, // RAS; mode Rgba or Grayscale in version 1
    Part(GenPart),                             // types.md §3.1
    Parts(Vec<GenPart>),                       // sorted by (key, emitter, ordinal), types.md §3.1
    List { elem: GenType, items: Vec<GenValue> },
    Option { elem: GenType, value: Option<Box<GenValue>> },
}

/// The unit spelling of a literal (syntax.md §4.1). It records the magnitude as written, so the
/// canonical printer reproduces the literal exactly.
#[derive(Clone, Copy, PartialEq, Debug)]
pub struct UnitLiteral {
    pub unit: UnitSuffix,
    pub magnitude: f64,                        // the value as written, before the unit factor
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum UnitSuffix { M, Cm, Mm, Rad, Deg, S, Ms, Kg, G, Px }
```

Geometry values are stored in SI base units. A `Scalar` with `unit: Some(u)` has
`value == magnitude * factor(u)` (syntax.md §4.1), computed once at parse time.

- `Scalar` equality for the `eq` operation compares `value` with IEEE `==`, so `-0.0 == 0.0`, and ignores
  `unit`.
- Structural equality of graphs (§6) compares `unit`, because it affects printing.
- A computed value always has `unit == None`. `Some` is produced only by literals.
- `List` requires `items.len() <= max_list_len` and every item of type `elem`.
- `Option` with `value: Some(v)` requires `v` of type `elem`.
- `Raster` requires `pixels.mode() == mode` and a pixel count not above `max_raster_pixels`.
- Every `f64` in every variant is finite (ADR-0008, contracts §10). Construction goes through
  `GenValue::checked_scalar(value, dim)` and the equivalents for vector and transform values; they return
  `GenError::NonFinite` otherwise.

## 4. Nodes

### type:GenGraph

- **Owner:** SYN

The canonical graph of one generator source.

```rust
pub struct GenGraph {
    pub language_version: u32,                // 1
    pub name: SmolStr,                        // header string, 1..=max_string_bytes bytes
    pub comments: Vec<String>,                // // lines before the generator header
    pub doc: Vec<String>,                     // /// lines before the generator header
    pub scope: GenScope,                      // the root scope: params, bindings and outputs
    pub migrations: Vec<GenMigration>,        // migrate blocks in source order (§7)
    pub span: Span,
}

/// A declaration sequence. The root scope and each scope block are GenScopes.
pub struct GenScope {
    pub nodes: Vec<GenNode>,                  // declaration order
    pub trailing_comments: Vec<String>,       // // lines after the last node
}

pub struct GenNode {
    pub key: GenNodeKey,
    pub declared_type: Option<GenType>,       // Some when the source annotated the binding
    pub kind: GenNodeKind,
    pub is_output: bool,                      // true for `output` declarations (root scope only)
    pub doc: Vec<String>,                     // /// lines directly above
    pub comments: Vec<String>,                // // lines directly above
    pub span: Span,
}

pub enum GenNodeKind {
    /// `let k = <literal>;` A constant node. The value is the literal's value, with its unit.
    Const(GenValue),
    /// `param k: T = <literal> [in [lo, hi]];` An authored parameter. Default and range are literals.
    Param(ParamDecl),
    /// `let k = <operand>;` The value of another node or of a literal. Operation `alias`.
    Alias(GenOperand),
    /// `let k = <name>.<component>;` Operation `field`.
    Field { value: GenNodeKey, component: SmolStr },
    /// Any other operation. `op` names a catalog entry (`nodes/*.md`).
    Call { op: SmolStr, args: Vec<GenArg> },
}

pub struct ParamDecl {
    pub ty: GenType,                          // Int, Real, Scalar<d>, Bool or Str (types.md §5.6)
    pub default: GenValue,
    pub range: Option<(GenValue, GenValue)>, // closed range, numeric types only
}

pub struct GenArg {
    pub name: SmolStr,                        // argument name from the catalog
    pub value: GenArgValue,
    pub span: Span,
}

pub enum GenArgValue {
    Operand(GenOperand),
    List(Vec<GenOperand>),                    // non-empty list literal
    EmptyList(GenType),                       // `[]`; its element type comes from the binding annotation
    Scope(GenScope),                          // one scope block, only for operations that take one
}

pub enum GenOperand {
    Name(GenNodeKey),                         // reference to a node or parameter declared earlier
    Literal(GenValue),                        // a literal argument; it is not a node
}

/// Source span: byte offsets in the source text, half-open [start, end).
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Span { pub start: u32, pub end: u32 }
```

A **node** is a binding, a parameter or an output declaration. An argument literal is not a node. Only
bindings are nodes, so the node count (`limits-and-fuel.md` §2, `max_nodes`) counts `let`, `param` and
`output` declarations in every scope, and nothing else.

Output declarations are nodes with `is_output == true`. Outputs are top-level only; an `output` inside a
scope block is `err:generator.syntax`.

## 5. Scope blocks

5.1 A scope block is the value of an argument of type scope on a call node. The catalog marks which
operations take one: `map` and `repeat` (`nodes/surface-and-composition.md`). No other operation takes
a scope.

5.2 Name resolution inside a scope block sees, in order: the implicit names of the operation (`item`,
`index`, `state`; `types.md` §6.2), the names of the enclosing scopes declared before the call node, and
the names declared earlier in the block itself.

5.3 A call takes at most one scope argument. Two scope arguments are `err:generator.syntax`.

5.4 A scope block's `yield` operand is stored as the scope's last `Alias` node with key `yield`. The key
`yield` is reserved, so no user node can collide with it.

5.5 Scope blocks may not declare `param` or `output`. Such declarations are `err:generator.syntax`.

## 6. Graph equality and identity

Two graphs are **equal** when all fields are equal except the `Span` values, which are excluded
everywhere. Comments, doc lines, declared types and unit literals are compared.

Two hashes identify a graph:

| Hash | Input | Used for |
|---|---|---|
| `semantic_hash` | canonical encoding of `language_version`, `name`, the root scope and `migrations`, with `doc`, `comments`, `span` and `trailing_comments` removed | identity of a generator version; an input of the RunKey and of the identity of a stored output. It is not part of any node key and does not partition the node cache (`semantics/evaluation.md` §4.2, ADR-0263; `instances-and-versioning.md` §5) |
| `graph_hash` | canonical encoding of the whole graph except `span` | round-trip tests and the source-text cache |

Both are `ContentHash` (DATA) of the canonical encoding (`data-model/serialization.md`, postcard with
ordered vectors, ADR-0006), as `ContentHash(blake3::derive_key(context, encoding))` with the context strings
`eidovra.eidos.semantic.v1` and `eidovra.eidos.graph.v1` (BLAKE3 derive-key mode, rulings-r1 R3.1). A comment-only edit changes `graph_hash` and not `semantic_hash`.

```noema syn.graph_identity
def syn.semantic_hash :: gen_graph -> content_hash.
def syn.graph_hash :: gen_graph -> content_hash.
def syn.graph_equal :: gen_graph -> gen_graph -> bool.
```

`syn.semantic_hash(G)` and `syn.graph_hash(G)` are the two hashes of the table above, and `syn.graph_equal(A, B)` is the equality of
the first paragraph of this section (all fields equal except the `Span` values).

Removing a node, or changing its key, changes `semantic_hash`, because the key is part of identity (§2).
Changing an argument literal changes `semantic_hash`. Changing a parameter's default or range changes
`semantic_hash`, because it changes the meaning of every instance that does not override the parameter.

## 7. Migrations

```rust
pub struct GenMigration {
    pub from_version: u32,                    // the generator version this block upgrades from
    pub ops: Vec<GenMigrationOp>,             // in source order
    pub span: Span,
}

pub enum GenMigrationOp {
    Rename { from: SmolStr, to: SmolStr },    // parameter rename
    Drop(SmolStr),                             // parameter removed
    Default { param: SmolStr, value: GenValue }, // value for a parameter newly added
}
```

Migration blocks live in the source of the version that introduces them. Their semantics are in
`instances-and-versioning.md` §4. Static checks for a migration (rule G9) are part of graph validity.

## 8. Static validity

A `GenGraph` is **valid** when every rule below holds. A `Generator` version (`instances-and-versioning.md`)
is created only from a valid graph.

| Rule | Statement | Error on violation |
|---|---|---|
| G1 | Every node key matches the name pattern and is unique within its scope. | `err:generator.duplicate_name`, `err:generator.syntax` |
| G2 | Every `GenOperand::Name` refers to a node or parameter declared earlier in the same or an enclosing scope, and declared before the enclosing call node. | `err:generator.unknown_name` (never declared), `err:generator.forward_reference` (declared later) |
| G3 | Every call names an operation in the catalog. Every required argument of the operation is present exactly once. Every argument name is an argument of the operation. Optional arguments may be omitted; an omitted optional argument takes the catalog default and is not stored in the graph. | `err:generator.unknown_op`, `err:generator.missing_argument`, `err:generator.unknown_argument`, `err:generator.duplicate_argument` |
| G4 | Every node type-checks (`types.md` §8). | `err:generator.type_mismatch`, `err:generator.unit_mismatch` |
| G5 | Every literal argument is valid for its argument type (ranges, finiteness, string length, part-key grammar). | `err:generator.invalid_literal`, `err:generator.non_finite`, `err:generator.limit_exceeded` |
| G6 | At least one `output` exists in the root scope; output keys are unique; there are at most `max_outputs` outputs. | `err:generator.no_output`, `err:generator.limit_exceeded` |
| G7 | Every parameter default lies in its range; `lo <= hi`. | `err:generator.param_out_of_range` |
| G8 | Node count, scope depth and path depth are within `ResourceLimits` (`limits-and-fuel.md` §2). | `err:generator.limit_exceeded` |
| G9 | Migration blocks: M1 `from_version` values strictly increase in source order and each is less than the version the source defines; M2 every `Rename` and `Drop` names a parameter of the previous version; M3 every `Default` names a parameter of this version that the previous version lacks; M4 a `Rename` target does not collide with an existing name of this version. | `err:generator.migration_invalid` |
| G10 | `language_version` is 1. | `err:generator.unsupported_language_version` |

The checks run in the order G10, G1, G2, G3, G4, G5, G6, G7, G8, G9. The first violation is returned with
its span and graph path (`semantics/errors.md` §2). The first violation is the violation of the earliest rule that fails, and within that rule the one on the node declared first.
Checking is deterministic: the same source yields the same first error. `qry:generator.check` lists every violation in this same
order (`commands.md` §4), so its first entry equals the first error.

Rule G2 defines the **dependency relation** used by evaluation: node `b` depends on node `a` when some
`GenOperand::Name(a)` appears in `b`'s kind, including inside its scope blocks, and `Field` nodes depend on
their `value` node. Because references point only backwards, the dependency relation is acyclic. This is
the static proof of termination of the graph structure; `semantics/evaluation.md` §8 covers the dynamic side.

## 9. The printer's view

The printer reads the same structures as evaluation. For every valid graph `G`, the canonical text
`print(G)` (`syntax.md` §8.1) is defined by the fields above and nothing else. In particular, optional
arguments that were omitted are not printed, and the catalog default is never printed.

## 10. Requirements and tests

Requirements REQ-SYN-004 to REQ-SYN-008 (`requirements-language.md`) bind this file. Tests are listed in
`tests.md`.
