# Eidos errors

Owner: SYN. Defines the `GenError` taxonomy, the source span and graph path that every error carries, the mapping of
each error to its `err:` code and details keys, and the rule that a failed run leaves no effect. Error values follow
ARCH's `CommandError` shape (`architecture/commands.md` §4, rules E1 to E5).

## 1. Taxonomy

Errors are values. A check or an operation returns `Err(GenError)`; nothing in the Eidos pipeline panics on reachable
input (contracts §16). Every error belongs to exactly one phase:

| Phase | Errors raised | When |
|---|---|---|
| Lexing and parsing | syntax, literal, identifier and nesting errors | when source text is turned into a graph |
| Validity | name, operation, argument, type, unit, range, output, migration and limit errors | before any evaluation (`graph-model.md` §8) |
| Evaluation | arithmetic, geometry, part, constraint, scatter, index, fuel and cancellation errors | during `evaluate` (`evaluation.md`) |
| Instance and variation | unknown generator, version or instance; parameter type errors | when an instance is evaluated (`instances-and-versioning.md`, `variation.md`) |

## 2. Envelope

```rust
/// The error value of the Eidos pipeline.
#[derive(Clone, Debug, PartialEq)]
pub struct GenError {
    pub kind: GenErrorKind,
    pub span: Option<Span>,         // source span of the offending text; None when no source applies
    pub path: GenPath,              // graph path of the failing node; empty when the error is not node-specific
}

/// Path of a failing node: the keys of its enclosing call nodes and its own key, outermost first.
/// It is the GenNodePath of graph-model.md §2, or a shorter prefix of it for errors raised above node level.
pub type GenPath = Vec<GenNodeKey>;

pub enum GenErrorKind {
    Syntax { message: SmolStr },
    UnsupportedLanguageVersion { found: u32 },
    DuplicateName { key: SmolStr },
    UnknownName { key: SmolStr },
    ForwardReference { key: SmolStr },
    UnknownOp { op: SmolStr },
    MissingArgument { op: SmolStr, arg: SmolStr },
    UnknownArgument { op: SmolStr, arg: SmolStr },
    DuplicateArgument { op: SmolStr, arg: SmolStr },
    TypeMismatch { expected: GenType, found: GenType },
    UnitMismatch { expected: Dim, found: Dim },
    InvalidLiteral { reason: SmolStr },
    InvalidArgument { op: SmolStr, arg: SmolStr, reason: SmolStr },
    NonFinite,
    LimitExceeded { limit: Limit, value: u64, max: u64 },
    FuelExhausted { used: u64, max: u64 },
    NoOutput,
    ParamOutOfRange { param: SmolStr, value: GenValue, lo: GenValue, hi: GenValue },   // details: param, value, lo, hi (§3); values render as canonical text (§4 rule 4)
    MigrationInvalid { rule: MigrationRule, block: u32 },
    Arithmetic { op: SmolStr, reason: SmolStr },
    IndexOutOfRange { index: i64, len: u32 },
    DegenerateGeometry { op: SmolStr, reason: SmolStr },
    ConstraintViolated { measured: Aabb3, min: Vec3, max: Vec3 },
    PartNotFound { key: SmolStr },
    AmbiguousPart { key: SmolStr, count: u32 },
    ScatterExhausted { placed: u32, requested: u32, attempts: u64 },
    UnknownOutput { key: SmolStr },
    Cancelled,
    Internal { detail: SmolStr },
}

pub enum MigrationRule { M1, M2, M3, M4 }   // graph-model.md §8, G9
```

`Limit` is defined in `limits-and-fuel.md` §6. `Aabb3`, `Vec3`, `Dim` and `GenType` are defined by their owners
(GEO, SYN). `LimitExceeded` and `FuelExhausted` carry the measured value and the maximum.

## 3. Error codes

Each code is one row. The code, the meaning, the details keys and the operations that raise it are fixed by this table.
Details keys are the only keys permitted in `CommandError.details` for that code (ARCH rule E3).

| Code | Meaning | Details keys | Raised by |
|---|---|---|---|
| `err:generator.syntax` | The text does not match the grammar, uses a reserved or keyword name, a block comment, a positional argument, a nested expression, or a scope misplacement | `message`, `line`, `column` | `syntax.md` §3 to §7 |
| `err:generator.unsupported_language_version` | `eidos N` with `N != 1`, or an unknown version | `found` | G10 |
| `err:generator.duplicate_name` | A name is bound twice in one scope, or shadows an outer name | `key` | G1, `types.md` §5.1 |
| `err:generator.unknown_name` | A name is used but declared nowhere, or a field name is not a component | `key` | G2, `types.md` §5.3, `evaluation.md` §1 |
| `err:generator.forward_reference` | A name is used before the declaration that binds it | `key` | G2 |
| `err:generator.unknown_op` | A call names an operation that is not in the catalog | `op` | G3 |
| `err:generator.missing_argument` | A required argument of a call is absent | `op`, `arg` | G3 |
| `err:generator.unknown_argument` | A call supplies an argument the operation does not have | `op`, `arg` | G3 |
| `err:generator.duplicate_argument` | A call supplies one argument twice | `op`, `arg` | G3 |
| `err:generator.type_mismatch` | A value's type does not match the expected type, including a malformed type annotation | `expected`, `found` | G4, `types.md` §4, §6.1 |
| `err:generator.unit_mismatch` | A dimension rule fails, a dimension exceeds the exponent range, or an unsuffixed number is used where a dimensioned scalar is required | `expected`, `found` | G4, `types.md` §5.4, §7 |
| `err:generator.invalid_literal` | A literal is not valid: out of range for its type, a real that rounds to infinity, or an integer above 2^53 used as a real | `reason` | G5, `syntax.md` §3 |
| `err:generator.invalid_argument` | A literal or computed argument violates the operation's documented range or shape | `op`, `arg`, `reason` | G5 and every operation that documents a range |
| `err:generator.non_finite` | A computed or literal `f64` is NaN or infinite | none | `graph-model.md` §3 |
| `err:generator.limit_exceeded` | A resource limit other than fuel is exceeded | `limit`, `value`, `max` | `limits-and-fuel.md` §4 to §6 |
| `err:generator.no_output` | The root scope declares no output | none | G6 |
| `err:generator.param_out_of_range` | A parameter default or supplied value lies outside its declared range | `param`, `value`, `lo`, `hi` | G7, `instances-and-versioning.md` §3 |
| `err:generator.migration_invalid` | A migration block breaks rule M1, M2, M3 or M4. It is raised for no other failure: an override that fails validation after a migration returns its own §3.2 code (`instances-and-versioning.md` §4.4) | `rule`, `block` | G9, `instances-and-versioning.md` §4 |
| `err:generator.arithmetic` | Integer overflow, division by zero, `normalize` of a zero vector, `ln` of a non-positive value, a scalar result that is not finite, or a noise coordinate outside `2^53` (reason `coordinate_range`) | `op`, `reason` | `types.md` §7, `nodes/catalog-core.md`, `nodes/noise-pattern-material.md` §1.4 |
| `err:generator.index_out_of_range` | An index is outside `0..len` of a list | `index`, `len` | `at`, `choose` (`nodes/catalog-core.md`, `nodes/surface-and-composition.md`) |
| `err:generator.degenerate_geometry` | An operation would produce or consume geometry with no area or volume where that is required, or an empty piece | `op`, `reason` | `nodes/shape-and-topology.md`, `nodes/noise-pattern-material.md` |
| `err:generator.constraint_violated` | A `constrain` operation in `reject` mode finds a body outside its bounds | `measured`, `min`, `max` | `nodes/constraint-attach-deform.md` |
| `err:generator.part_not_found` | `select_part` finds no part with the requested key | `key` | `nodes/surface-and-composition.md` |
| `err:generator.ambiguous_part` | `select_part` finds more than one part with the key | `key`, `count` | `nodes/surface-and-composition.md`, `types.md` §3.1 |
| `err:generator.scatter_exhausted` | `scatter` cannot place the requested count within its attempt budget | `placed`, `requested`, `attempts` | `nodes/surface-and-composition.md` |
| `err:generator.unknown_output` | A requested output key does not exist in the generator | `key` | `commands.md` (query `qry:generator.output`) |
| `err:generator.fuel_exhausted` | The run's fuel would exceed `max_fuel` | `used`, `max` | `limits-and-fuel.md` §4.2 |
| `err:generator.cancelled` | The job was cancelled before it finished | none | `evaluation.md` §11 |
| `err:generator.internal` | An invariant of the evaluator failed (for example a cycle, which validity prevents). Never reachable from a valid graph; a report of this code is a defect | `detail` | `evaluation.md`, `invariants.md` INV-SYN-003 |
| `err:generator.not_found` | No generator definition has the given id | `id` | `commands.md` |
| `err:generator.name_taken` | A generator name is already used in the library | `name` | `commands.md` |
| `err:generator.output_not_available` | The requested output cannot be read because the instance has no output under its current run key and no earlier one, or its last run failed, or its run is pending with no earlier output (status `NotRun`, `Failed` or `Pending`). Distinct from `not_found`, which means the generator does not exist | `key`, `status` | `commands.md` (`qry:generator.output`), `generated-parts.md` §2, `libraries-and-mounts.md` §4 |
| `err:generator.unknown_version` | The requested version number does not exist for the generator | `generator`, `version` | `commands.md`, `instances-and-versioning.md` §5 |
| `err:generator.version_downgrade` | An instance migration names an older version than the instance's current one | `from`, `to` | `commands.md` |
| `err:generator.instance_not_found` | No generator instance in the document has the given id | `id` | `commands.md` |
| `err:generator.in_use` | A generator cannot be deleted while any of its instances exists | `count` | `commands.md` (`cmd:generator.delete`), `instances-and-versioning.md` §6.1 |
| `err:generator.not_latest_version` | A graph edit names a version that is not the latest version of the generator | `generator`, `version` | `commands.md` (`cmd:generator.graph_edit`) |
| `err:generator.native_readonly` | A command that changes an Eidos generator (rename, delete, replace_source, graph_edit) names a native library id | `generator` | `commands.md` (`cmd:generator.rename`, `cmd:generator.delete`, `cmd:generator.replace_source`, `cmd:generator.graph_edit`), `libraries-and-mounts.md` §3 |
| `err:generator.already_mounted` | The instance is already mounted at a node of some asset of its document (INV-DATA-032) | `instance`, `asset` | `commands.md` (`cmd:generator.instance_mount`), `libraries-and-mounts.md` §5 |
| `err:generator.mount_point_invalid` | The node named by a mount is generated or an override node; a mount point must be stored with provenance `Authored` or `Baked` | `node`, `provenance` | `commands.md` (`cmd:generator.instance_mount`), `libraries-and-mounts.md` §5 |

Errors of GEO raised by a primitive or extrusion are mapped to these codes in one place, `nodes/shape-and-topology.md` §1.1; no other mapping exists.

Messages are English, one sentence, and name the offending text when it is short. A message never contains a file
system path outside the project (ARCH rule E2).

## 4. Mapping to CommandError

For a command, the `GenError` becomes a `CommandError` (ARCH §4) by these rules:

1. `code` is the table row's code.
2. `message` is the sentence of §3's meaning column, instantiated with the details.
3. `path` is built from `GenError.path`: each key becomes `PathSegment::Key(key)`, prefixed by the path of the command
   payload field that holds the generator or instance (for example `Field("source")` for a source text). The source
   span is reported as the details `line` and `column` when it exists.
4. `details` holds exactly the keys of the table row. Values are `DetailValue`s: integers as `Int`, names as `Text`,
   types as their canonical text (`types.md`), aabbs as `Map` of `min`, `max`.

## 5. Atomicity

A run or a command that returns a `GenError` leaves the state unchanged (ARCH rule E5). No `CacheEntry` from a failed
run is stored. A command that fails after it has created nothing is a no-op in the document, and its failure does not
appear in undo history.

## 6. Error precedence

When several errors apply to one input, the first one in this order is returned (the order is the check order of
`graph-model.md` §8 for validity, and the demand order of `evaluation.md` §6.4 for evaluation):

1. validity errors in the order G10, G1, G2, G3, G4, G5, G6, G7, G8, G9;
2. evaluation errors in demand order;
3. `fuel_exhausted` raised at the charge that exceeds the budget.

`check_scope` returns only the first error of a scope; `qry:generator.check` returns one error per node, ordered by the same
rule order and, within a rule, by declaration order (`commands.md`), so its first entry is the error that validation returns.

## 7. Requirements and tests

REQ-SYN-016 in `requirements-runtime.md` and REQ-SYN-004 in `requirements-language.md` bind this file.
