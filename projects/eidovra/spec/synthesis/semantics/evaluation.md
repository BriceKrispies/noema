# Eidos evaluation model

Owner: SYN. Specifies how a valid `GenGraph` is evaluated: its inputs, the denotation of each node kind,
demand-driven evaluation, structural content-hash keys and memoization, fuel charging order, incremental
regeneration, part identity, and the job form. Termination and fuel costs are in `limits-and-fuel.md`; errors in
`errors.md`; seeds in `seeds-and-keys.md`.

## 1. Evaluation is a pure function

```rust
pub fn evaluate(req: &EvalRequest, rasterizer: &dyn RasterizeProvider) -> Result<EvalResult, GenError>;
```

`evaluate` reads only its arguments. It has no clock, no randomness beyond `req.seed`, no file access, no global
state and no interior mutability (contracts §2). Its outputs are bit-identical on every supported platform
(contracts §10). A failed run returns `Err`, and none of its cache entries are kept. The provider is an argument of the
pure function, never a field of `EvalRequest`, because a job input is exchanged as canonical bytes (contracts §14; ADR-0270).
`NoRasterizer` is the provider that refuses every `rasterize` node with `err:generator.invalid_argument` (reason `no_rasterizer`).

`RasterizeProvider` is the trait of ADR-0262, defined in `eidovra-synth`. Its `revision()` is the revision of the REN canonical
renderer it wraps; the revision enters the node key of `rasterize` (§4.2).

```rust
pub trait RasterizeProvider {
    fn render(&self, req: &RasterizeRequest) -> Result<PixelBuffer, GenError>;   // RAS PixelBuffer, straight alpha
    fn revision(&self) -> u32;
}

/// One `rasterize` call, after SYN has computed the camera of nodes/noise-pattern-material.md §5.1.
pub struct RasterizeRequest<'a> {
    pub part: &'a GenPart,                                // types.md §3.1; body is a Mesh3, Shape, Curve3 or Raster body
    pub art: &'a ArtDirection,                            // the request's art direction (ART)
    pub projection: ProjectionPresetKey,                  // ART; the preset named by the node's `projection` argument
    pub width: u32,
    pub height: u32,
    pub camera_centre: Vec3,                              // GEO Vec3, world metres: centre of the transformed body bounds
    pub pixels_per_metre: f64,                            // ART pixels_per_metre, the fixed density of ADR-0262
}

pub struct EvalRequest<'a> {
    pub graph: &'a GenGraph,                              // valid (graph-model.md §8)
    pub semantic_hash: ContentHash,                       // graph-model.md §6, of this graph
    pub params: &'a OrdMap<SmolStr, GenValue>,            // complete: every declared param has a value
    pub seed: Seed,                                       // ARCH type; the instance seed
    pub art: Option<&'a ArtDirection>,                    // ART; required when a demanded node reads it
    pub limits: &'a ResourceLimits,                       // limits-and-fuel.md §2
    pub library_budgets: &'a OrdMap<SmolStr, u64>,        // per-run lowered budgets of a native library (limits-and-fuel.md §2.1); empty for Eidos
    pub cache: &'a OrdMap<NodeKey, CacheEntry>,           // read-only memo snapshot
}

pub struct EvalResult {
    pub outputs: OrdMap<SmolStr, GenValue>,               // by output key
    pub cache_entries: Vec<CacheEntry>,                   // entries for computed nodes, in demand order
    pub fuel_used: u64,                                   // §6.3; identical with any cache content
    pub nodes_computed: u32,
    pub nodes_reused: u32,
}

pub struct CacheEntry {
    pub key: NodeKey,                                     // §4.1
    pub value: GenValue,
    pub value_hash: ContentHash,                          // §4.2
    pub fuel: u64,                                        // the node's own fuel (§6.2)
}
```

`params` must be complete. The instance layer fills every missing parameter from its declared default before
the call (`instances-and-versioning.md` §3). A `params` key that is not declared is a caller error, rejected
before evaluation as `err:generator.unknown_name`.

## 2. Values flow along the graph only

A node's value depends only on its kind and arguments, the values of the operands it names, the context of the
scope invocation it belongs to (`item`/`index` or `state`/`index`), the parameter value (for `Param` nodes), the
seed stream it draws from (for random operations) and the art direction (for art-reading operations). Nothing
else is an input. In particular no instance id and no derivation root is an input: the bone ids of `joint_chain` are evaluation
ids (`nodes/constraint-attach-deform.md` §4.2) and the instance-bound ids are created after the run (`seeds-and-keys.md` §5.2). Two requests with equal fields of
`EvalRequest` therefore produce equal outputs, and two instances with equal run keys receive equal `Skeleton` values.

## 3. Demand-driven evaluation

Evaluation starts from the outputs, in declaration order, and evaluates only the nodes they transitively depend on
(`graph-model.md` §8, G2). A node that no output reaches is type-checked (`types.md` §8) and never evaluated.

Within a demanded node, operands are demanded first, in the order the call lists them, and then the operation is
applied (strict evaluation). The two exceptions are the lazy operations `select` and `choose` (`nodes/surface-and-composition.md` §1). `select`
demands its condition, then only the operand it selects. `choose` demands its `index`, then only `cases[index]`. The
other operations are strict. The demand discovery order is a depth-first postorder. It depends only on values, never on the
cache (§6.4).

```noema eval.demanded
def eval.demanded_nodes :: eval_request -> array(gen_node).
```

`eval.demanded_nodes(Req)` is the array of the nodes that the evaluation of `Req` demands, each once, in the demand discovery
order above (the outputs in declaration order, the operands of a node before the node, and for `select` and `choose` only the
operands they select). A node that no output reaches is not in it.

## 4. Denotation and keys

### 4.1 Per-kind meaning

| Node kind | Value |
|---|---|
| `Const(v)` | `v` |
| `Param(decl)` | `req.params[key]` (validated against `decl.ty` and `decl.range` by the instance layer) |
| `Alias(operand)` | the value of `operand`: a name gives the named node's value, a literal gives the literal |
| `Field { value, component }` | the `component` of the value of `value` (`types.md` §5.3) |
| `Call { op, args }` | the operation's meaning (`nodes/*.md`) applied to the argument values; for `joint_chain` the bone ids are the evaluation ids of `nodes/constraint-attach-deform.md` §4.2, a function of the node path and the bone names |

A `List` argument is the list of its operand values in source order. An omitted optional argument takes its
catalog default. The scope arguments of `map` and `repeat` are evaluated per invocation (§5).

### 4.2 Node key (structural)

Every demanded node has a **node key**, computed from the node's structure and its inputs' keys, not from their
values:

```rust
pub type NodeKey = ContentHash;

pub struct NodeKeyInput {
    pub node_path: GenNodePath,              // graph-model.md §2; includes the enclosing call keys
    pub op: SmolStr,                         // "param" | "const" | "alias" | "field" | a catalog op name
    pub catalog_version: u32,                // the revision of this operation (§4.4)
    pub operands: Vec<OperandKey>,           // one per argument, in catalog order
    pub context: Option<ContentHash>,        // item or state value hash and index, inside a scope invocation
    pub stream: Option<u64>,                 // derived stream seed for random operations (seeds-and-keys.md §3)
    pub art: Option<ContentHash>,            // ArtDirection hash, for art-reading operations
    pub external_revision: Option<u32>,      // provider.revision() of the REN provider, for rasterize only (ADR-0262, ADR-0270)
}

pub enum OperandKey {
    Node(NodeKey),                           // a named node: its node key
    Literal(ContentHash),                    // a literal: the hash of its canonical value encoding
    Absent,                                  // an omitted optional argument; its default is part of the op
    List(Vec<OperandKey>),
}
```

`NodeKey = ContentHash(BLAKE3_derive_key("eidovra.eidos.node.v1", canonical_encoding(NodeKeyInput)))`
(`data-model/serialization.md`, postcard with ordered vectors). `semantic_hash` is not an input: the key is structural, so
adding an unrelated node changes no existing key (ADR-0263). A `Param` node's operands are empty and its key contains the
literal hash of its bound value, so changing the parameter changes its key.

Because keys are structural, a node's key is known without evaluating it. A cache lookup never requires evaluating
operands (§6.1).

The `context` of a scope body node is the hash of the implicit name values and the index, `ContentHash(BLAKE3(
encode(item or state value, index)))`. The item value is available because the `over` or `init` operand of the call
is demanded before its body (§5).

### 4.3 Value hash

`value_hash(v) = ContentHash(BLAKE3(canonical_encoding(GenValue v)))`. Canonical encoding is the postcard encoding
of the variant and its fields with ordered vectors. `f64` values are encoded as their IEEE bit patterns, so `-0.0`
and `0.0` hash differently even though `eq` treats them as equal. Parts are encoded with their normalized ordinals
(§8.3). `value_hash` identifies generation outputs in the derived store and is the `context` input of scope bodies.

### 4.4 Catalog revisions

Each catalog operation has a `catalog_version: u32`, starting at 1. Changing an operation's meaning, defaults or
fuel costs requires a new catalog version for that operation. The version is part of the key, so a change of
meaning cannot hit a stale entry. Such a change is an ADR-level change (ADR-0258).

## 5. Scope invocations

`map` and `repeat` evaluate their scope block once per iteration, in ascending index order:

```
map(over: L, body)                 // L: List<T>, length n <= max_map_items
  out := []
  for i in 0..n:
      v_i := yield(body, item = L[i], index = i)
      out := out ++ [v_i]
  if U is Part:  return List<Part>(normalize_ordinals(out))   // §8.3
  else:          return List<U>(out)

repeat(count: c, init: s0, body)   // c in 0..=max_repeat_count
  s := s0
  for i in 0..c:
      s := yield(body, state = s, index = i)
  return s
```

`yield` is the scope's last `Alias` node (`graph-model.md` §5.4). Body nodes that read outer names read them through
operands, so those keys enter the body node key. Every body node is keyed with its invocation `context`, so each
iteration has its own keys and its own cache entries. `map` demands every element's `yield`. `repeat` demands the
`yield` of every iteration, so every iteration's body is evaluated (or reused).

## 6. Memoization and fuel

### 6.1 Lookup

Before a demanded node is evaluated, its key is computed (§4.2). If `req.cache` holds that key, the entry's `value`
is taken as the node's value and the node is **reused**. Otherwise the node is **computed** and a `CacheEntry` is
appended to `cache_entries`. Only computed nodes create entries, and only in a successful run.

```noema eval.computed
def eval.evaluated_nodes :: eval_request -> array(gen_node).
def eval.computed_keys :: eval_result -> array(node_key).
eval.computed_keys(R) := array.map(key, cache_entries(R)).
```

`eval.evaluated_nodes(Req)` is the array of the nodes whose operation is applied in the run of `Req`: the demanded nodes
(`eval.demanded_nodes(Req)`) whose node key is not in `req.cache`, in demand order (§10.1). A reused node is not evaluated
(§6.5). `eval.computed_keys(R)` is the array of the keys of `R.cache_entries`, in the order of the entries.

### 6.2 Own fuel

Each demanded node has an **own fuel** value: the fuel of its operation, a pure function of its kind and the sizes of
its inputs (`limits-and-fuel.md` §3). Own fuel does not include the fuel of operands. A cache entry stores the node's
own fuel, so reuse charges the same amount as computation.

### 6.3 Fuel total

`fuel_used` is the sum of own fuel over every demanded node of the run, each node counted once. Each node is demanded
once per run (its value is held in the run memo), so the sum is well defined.

### 6.4 Charging order is cache-independent

Nodes are charged in the order they are first demanded (§3). Demand discovery depends only on values, and values
depend only on keys, which are cache-independent. Therefore the sequence of charges, and every limit check, is the
same with an empty cache, a full cache, or a partially full cache. INV-SYN-004 states this.

### 6.5 Traversal on reuse

Reuse skips evaluation, not traversal. To know whether a node is reusable, its key needs its operands' keys, and to
charge the run's fuel the demanded operands are still discovered and charged. Traversal does not evaluate reused
nodes and does not allocate their values twice.

## 7. Errors

An operation error aborts the run immediately and `evaluate` returns `Err(GenError)`. The error carries the span of
the failing node and its graph path (`errors.md` §2). No cache entries from the failed run are returned. Because
charging follows §6.4, the fuel value at the point of failure is also cache-independent.

## 8. Part identity

### 8.1 Emitter and ordinal

A `part` call node is the **emitter** of the `GenPart` it produces; the emitter field is the node path of that call
node (`graph-model.md` §2). The `ordinal` of a freshly created part is 0.

Operations that create parts other than `part` and `part_empty` also become emitters: the mirror copy of `mirror`, each copy
of `radial` and of `array`, and the anchor of `group`. Each uses the path of its own call node. Operations that pass parts
through (`compose`, `parts_of`, `material`) keep the emitter of the part. Inside a `map` body the emitter is the same for
every iteration, so identity is distinguished by the stable key and the collection that receives the parts.

### 8.2 Identity

The identity of a part is `(emitter, key, ordinal)`. A `Parts` value is sorted by identity (`types.md` §3.1). Each part also
has a fingerprint (`seeds-and-keys.md` §5.1), which is not part of its identity.

### 8.3 Ordinal normalization

Every operation that builds a `Parts` value or a `List<Part>` from several inputs calls `normalize_ordinals` on its
input sequence, in input order:

```rust
/// Renumber ordinals so that the identity triple is unique in `parts`.
/// For each part, in sequence order: ordinal := number of earlier parts with equal (emitter, key).
/// Pure: the input is taken by value and the result is returned; the &mut is local to this function.
pub fn normalize_ordinals(mut parts: Vec<GenPart>) -> Vec<GenPart> {
    let mut seen: BTreeMap<(GenNodePath, SemanticKey), u32> = BTreeMap::new();
    for p in parts.iter_mut() {
        let slot = seen.entry((p.emitter.clone(), p.key.clone())).or_insert(0);
        p.ordinal = *slot;
        *slot += 1;
    }
    parts
}
```

Normalization depends only on the input values and their order. It is applied to every built collection, so the
identity triple is unique within every `Parts` value. Duplicate identities are therefore unreachable, and no error
code exists for them.

Operations that normalize: `map` when its result is `List<Part>`, `repeat` when its state is a list of parts, `concat`,
`compose`, `group`, `radial` and `array` (`nodes/surface-and-composition.md`). `scatter_dart` returns transforms, not parts,
and does not normalize.

### 8.4 Sorting

A `Parts` value is sorted by `(key, emitter, ordinal)`: the key bytes compare bytewise lexicographically; the emitter
compares its `GenNodeKey` segments lexicographically (segment text bytewise; a shorter prefix sorts first); the
ordinal compares numerically.

## 9. Termination and determinism

### 9.1 Static

The graph is acyclic (`graph-model.md` §8, G2). Each scope is finite. Loops are `map` over a finite list and `repeat`
with a count bounded by `max_repeat_count`. There is no recursion, no user-defined function and no unbounded
iteration. The evaluator is an explicit-stack traversal over the finite graph, and its stack depth is bounded by the
node count.

### 9.2 Work bound

Each demanded node is visited once per run. The run therefore either completes or stops with
`err:generator.fuel_exhausted` after at most `max_fuel` units of fuel (`limits-and-fuel.md` §4).

### 9.3 Determinism

For a fixed request, `outputs`, `fuel_used` and the error (if any) are identical on every platform and for any cache
content, and so is the content of every cache entry: the entry of a key (its value, value hash and fuel) is the same in
every run that has an entry for that key. The set of `cache_entries` depends on the cache, as §6.1 states: it is the set
of entries of the run with an empty cache, minus the entries whose key is in `req.cache`, in demand order. So
`nodes_computed`, `nodes_reused` and the set and the length of `cache_entries` differ with the cache, and nothing else does
(INV-SYN-004).

## 10. Incremental regeneration

### 10.1 What is recomputed

A demanded node is computed in a run if and only if its node key is not in `req.cache`. Because keys are complete
functions of a node's structure and inputs, a key in the cache means the stored value is the value the node would
compute.

### 10.2 Exact effect of a change

A change to a request input changes the keys of exactly the demanded nodes that transitively depend on it:

| Change | Nodes whose key changes (and so are recomputed) |
|---|---|
| One parameter `p` (value changed) | the `Param` node of `p` and every demanded node that transitively names it |
| One parameter `p` (range or declared type changed) | none for keys; validation of instances changes (`instances-and-versioning.md` §3.2) |
| The instance seed | every random operation and every node that transitively names one, using its stream seed; non-random nodes do not change |
| The art direction | every art-reading operation and every node that transitively names one |
| A comment or doc line | none: comments are not in any key, and the version's `semantic_hash` is unchanged |
| Adding a node that nothing demanded names | none for existing nodes; the new node has new keys; the version's `semantic_hash` and run key change, and the node cache is not partitioned by them (§4.2) |
| Removing a node that nothing demanded names | none for existing nodes |
| Adding or removing a part (`part` call) of another key | none for the other parts (§10.4) |
| Editing an argument literal of a node | that node's key and every downstream key |
| Changing a parameter's default | the `Param` node of every instance that does not override it, and its downstream keys |
| Re-keying a node (its binding name) | that node's node path and every downstream key |
| A node that is not demanded | none |

### 10.3 No value cutoff

Version 1 has no value-based early cutoff. If a recomputed node yields a value equal to the old value, its dependents
are still recomputed. This is a deliberate trade (ADR-0251): keys stay computable without evaluation, so cache lookup
and fuel charging do not depend on values. Recomputation is bounded by the downstream closure of the change, which is
what the brief asks for.

### 10.4 Unrelated parts

A `part` whose inputs are unchanged keeps its key, because its operands' keys and its stream seed (derived from its
semantic key, `seeds-and-keys.md` §2) are unchanged. Adding or removing another part changes neither. Unrelated
components are not regenerated. This holds across versions: a source edit gives the version a new `semantic_hash` and a new run key, but the node cache is keyed by
`NodeKey` alone (`instances-and-versioning.md` §5), so every node whose key is unchanged is reused from the cache. The set of nodes
computed after the addition of an unrelated part is exactly the nodes of the added part and the nodes that name them (AC-SYN-041.2).

## 11. Jobs

A run executes as a job (contracts §14). `JobKind::GeneratorEval` is the ARCH job kind that wraps `evaluate` (ADR-0264). Its input is the owned form of the fields of `EvalRequest` (graph, semantic hash, params, seed, art, limits and cache entries) by value, with no provider object: the job adapter in `eidovra-synth-render` supplies the REN canonical provider when it calls `evaluate` (ADR-0270). Its state is
the run's explicit stack, its run memo, its cache-entry list and its fuel total, all owned by the job. The job
state also holds the position inside the node that is being run (§11.1). `JobRequest` has no step-size field (`architecture/effects-jobs.md` §3, ADR-0025): the step size is the unit budget of the step function of SYN,
`eval_step(state, step_units) -> Step<EvalState, EvalResult>`, where `step_units` is in `1..=JOB_STEP_BUDGET_UNITS` (2^20, ADR-1054) and the job adapter always passes `JOB_STEP_BUDGET_UNITS`. Tests pass smaller values. A `step_units` outside that range is `err:generator.invalid_argument` (arg `step_units`, reason `step_budget`). A step returns `Step::Continue(state, Progress { done, total })`,
where `done` is the number of work units executed so far and `total` is the number of units of the demanded nodes if known, otherwise 0.
The final step returns `Step::Done(EvalResult)`.

### 11.1 Work items and the step bound

The unit of work of GeneratorEval is one fuel unit (`performance/techniques-incremental.md` §4, ADR-0254). A **work item** is one demanded node whose own fuel `F` is at most `JOB_STEP_BUDGET_UNITS`, or one **chunk** of a node whose own fuel is larger. A step takes work items in demand order while the units taken so far plus the next item's units stay at most `step_units`, and always takes at least one item, so a step reports at most `max(step_units, largest item)` units, and at most `JOB_STEP_BUDGET_UNITS` when `step_units = JOB_STEP_BUDGET_UNITS`, because no item exceeds that bound. The fuel check of `limits-and-fuel.md` §4.2 is made once when the node is first demanded, with the whole `F`, as before; chunking changes the units a step reports and nothing in fuel, limits or values.

A node is chunked when `F > JOB_STEP_BUDGET_UNITS`. At the limits of `limits-and-fuel.md` §2 the only operation class that can reach that size is `D` (`displace`: 6,356,993 at the default limits); the own fuel of every other class at its limit maximum is below 2^20 (`limits-and-fuel.md` §3.1), which AC-SYN-023.6 checks by script. A chunked `displace` with `V` input vertices and `n = ceil(F / JOB_STEP_BUDGET_UNITS)` chunks runs as follows. Chunk 0 first builds the vertex normals of the `displace` row of `nodes/noise-pattern-material.md` (the area-weighted sums in triangle index order) and keeps them in the job state, then processes vertices `[0, floor(V / n))`; chunk `k` processes the vertices `[floor(k·V / n), floor((k+1)·V / n))`, in index order; each vertex is independent of every other vertex given the stored normals, so the result equals the unchunked result bit for bit. Chunk `k < n − 1` reports `JOB_STEP_BUDGET_UNITS` units and the last chunk reports `F − (n − 1)·JOB_STEP_BUDGET_UNITS`, so the units of a node sum to `F`. A future operation whose own fuel can exceed 2^20 must define its chunks in its catalog row in the same way and is not admitted otherwise.

Cancellation is checked before every work item. Its latency is therefore bounded by the largest item, `JOB_STEP_BUDGET_UNITS` units: for `displace` at the default limits one chunk is 1,048,576 units, that is `n = 7` chunks of 149,796 or 149,797 vertices at 8 octaves. The reference-machine test of TEST-SYN-081 measures the latency of that chunk.

Cancellation discards the state and the result is not observable as an error by queries (`contracts.md` §4). A job never reads a clock and never shares state with another job. The sequence of
states depends only on the request, so the result is identical whether the run takes one step or many.

## 12. Requirements and invariants

The requirements for this document are REQ-SYN-010 to REQ-SYN-013 and REQ-SYN-017 in `requirements-runtime.md`. The
invariants are INV-SYN-003 and INV-SYN-004 in `invariants.md`.
