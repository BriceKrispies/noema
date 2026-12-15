# Eidos seeds, streams and semantic keys

Owner: SYN. Specifies how every random value of an Eidos run is derived from the instance seed, how part semantic keys and
ordinals are assigned so that identities survive parameter changes, how each generated part carries a fingerprint for EDIT,
and the naming patterns authors use to keep them stable. The primitives (`Seed::derive`, `draw_u64`, `draw_unit_f64`) are
contract §12 and ADR-0012; this document defines how Eidos uses them.

## 1. Principles

1. Every random value is a pure function of the instance seed, a stream key string and a draw index (contracts §12). There
   is no hidden generator state, so any value can be recomputed from its three inputs.
2. Streams are named by the **semantic key** of what they generate, so adding or removing one part does not change the
   random values of another part (contracts §12, brief §6).
3. Identity of generated entities is independent of seed and parameter values (`DerivationKey`, contracts §6.3). The seed changes
   the shape of a part; it never changes which part it is. Identity depends on the structure of the graph, on the part key
   strings and on the stable names that the author supplied (§4).

## 2. Streams

### 2.1 Semantic keys and stream keys

### type:SemanticKey

- **Owner:** SYN

The structural name of a part or a stream: a text value of the grammar `[a-z0-9][a-z0-9._-]*`, 1 to 64 bytes (rulings-r1 R3.4;
DATA's `SemanticTag` uses the same grammar). It is constructed only through `SemanticKey::new`, which returns
`err:generator.invalid_argument` (`reason` = `bad_stream_key`) for text outside the grammar. The canonical encoding is the
postcard string encoding of the text (`graph-model.md` §2). The domain grammars (GRM) use this type.

The grammar is that of `data-model/identity.md` §3.2 (the `SemanticKey` the derived-id rule stores in `DerivationKey`, ADR-0299, ADR-0274).
`SemanticKey` is the only key type of a part or a stream; `GenNodeKey` (`language/graph-model.md` §2) is a different type with its own pattern.

```rust
/// The maximum length of a semantic key in bytes (identity.md §3.2, ADR-0299).
pub const MAX_SEMANTIC_KEY_BYTES: usize = 64;

/// A semantic key: text of `[a-z0-9][a-z0-9._-]*`, 1 to MAX_SEMANTIC_KEY_BYTES bytes.
/// Private field; SemanticKey::new is the only constructor.
#[derive(Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct SemanticKey(SmolStr);

/// Why a text is not a semantic key. The checks run in this order; the first failure is returned.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum SemanticKeyError {
    Empty,                        // 0 bytes
    TooLong { bytes: u64 },       // more than MAX_SEMANTIC_KEY_BYTES bytes; bytes is the measured length
    BadFirstByte { at: u32 },     // byte 0 is not in [a-z0-9]
    BadByte { at: u32 },          // a later byte is not in [a-z0-9._-]; at is its byte offset
}

impl SemanticKey {
    /// Accepts exactly the texts of the grammar above. The canonical encoding of the key is the postcard string
    /// encoding of its text (graph-model.md §2): a varint byte length followed by the UTF-8 bytes.
    pub fn new(text: &str) -> Result<SemanticKey, SemanticKeyError>;
    pub fn as_str(&self) -> &str;
}
```

Error mapping. A SYN caller that receives a `SemanticKeyError` reports `err:generator.invalid_argument` with `arg` set to the
argument that carried the text and `reason` = `bad_stream_key` (the details `op`, `arg`, `reason` of `errors.md` §3). DATA's decoder reports `err:validate.decode_failed` with reason `semantic_key` for any `SemanticKeyError`
(identity.md §3.2). The variant is not part of the reported code, so the two mappings stay one-to-one with the grammar.

A random operation takes a required argument `stream: Str`. Its value is a **stream key string**, and it must be a valid
`SemanticKey`. A value that does not match is `err:generator.invalid_argument` (`op`, `arg` = `stream`, `reason` =
`bad_stream_key`).

`StreamKey` is ARCH's type (contracts §9.2, §12; ADR-0112). Its field is private and `StreamKey::new` is its only constructor.
Eidos builds every stream key as `StreamKey::new(text)` from a validated `SemanticKey` text (or from a stream key string
checked by the rule above), and no other construction exists in the synthesis code.

### 2.2 Stream seed

For an evaluation with instance seed `S` (a `Seed`, contracts §12), the stream seed of key `k` is

```
stream_seed(S, k) = S.derive(&StreamKey::new(k))
```

which is contracts §12's `Seed::derive`: the first 8 bytes, little-endian, of `blake3::derive_key("eidovra.seed.v1",
S.0.to_le_bytes() || k.as_bytes())` (BLAKE3 derive-key mode, rulings-r1 R3.1). The stream seed is a `u64`. It enters the node key of the random operation as the
`stream` field of `NodeKeyInput` (`evaluation.md` §4.2), so a change of seed or key changes exactly the keys of random
operations.

### 2.3 Draws

An operation that draws random values uses only `draw_unit_f64(stream_seed, index)` and `draw_u64(stream_seed, index)`
(contracts §12) with indices stated by the operation. The index space of one operation is `0..` and each operation
documents which indices it uses. Two random operations that use the same stream key draw the same values; this is deterministic and, in these semantic nodes, the author's choice (the one rule is `architecture/seeds.md` section 0 rule 3, which also names the scopes that refuse a repeated key). The catalog documents which indices each random operation consumes
(`nodes/noise-pattern-material.md`, `nodes/surface-and-composition.md`, `nodes/shape-and-topology.md`).

### 2.4 Stable and positional keys

The catalog provides two key constructors (ADR-0261):

```
key_of(base: Str, key: Str) -> Str            // base "." key
key_of_index(base: Str, index: Int) -> Str    // base "." decimal(index)
```

- `key_of` appends an **author-supplied stable name**. `key` must match the stream key grammar (§2.1); the result is validated
  against the `SemanticKey` grammar, so `base` must be a valid key too. A failure is `err:generator.invalid_argument`
  (arg `base` or `key`, reason `bad_stream_key`). Identities of all other elements are unchanged when an element with a
  different name is inserted or removed.
- `key_of_index` appends the decimal form of `index` (no sign, no leading zeros, `index >= 0`). A negative index is
  `err:generator.invalid_argument` (arg `index`). Inserting an element before an existing one renames every later element,
  so `key_of_index` is only for parts appended at the end of a count-driven loop (§4).

## 3. Part semantic keys

A `part(key: ...)` call sets the part's `SemanticKey` (`types.md` §3.1). The key string must match the `SemanticKey`
grammar, so a part key is a valid stream key as well. Authors name a part by its structural role: `leg.front.left`, `branch`,
`rib.upper`. This is the identity contract (ADR-0007, contracts §6.3).

## 4. Ordinals and loops

The `ordinal` field of a part is set by normalization (`evaluation.md` §8.3). Inside a loop, each iteration gets a distinct key
from a stable name, so its identity does not depend on its position:

```
let rib_names: List<Str> = ["upper", "middle", "lower"];
map(over: rib_names, body {
    let k = key_of(base: "rib", key: item);
    let p = part(key: k, body: ...);
    yield p;
})
```

With distinct keys, each iteration's part has ordinal 0 within its key, so inserting an iteration with another name does not
change any other identity. Loops over a count that is driven by a parameter use `key_of_index`, and then identities are stable
only for elements added or removed at the end of the count. The catalog documents this in the rows of `key_of` and
`key_of_index`.

Relying on ordinals alone for identity is valid only when the parts of a key are produced in a fixed number, because an
insertion before an existing part of the same emitter and key shifts the ordinals of the later parts (ADR-0259).

## 5. Derived ids and fingerprints of generated entities

For each `GenPart` of a generation output, the document layer creates a DATA node whose id is

```
Id::derived(DerivationKey {
    root: DerivationRoot::GeneratorInstance(the instance id),
    node_path: part.emitter,
    semantic_key: part.key,
    ordinal: part.ordinal,
})
```

(`data-model/identity.md` §3; contracts §6.3, with `DerivationRoot` of rulings-r1 R3.2). Eidos parts use only the
`GeneratorInstance` root: ENV's scatter rules use the same `DerivationKey` with the root `DerivationRoot::ScatterRule`, and their
keys are ENV's (`environments/`). This is the only way generated entities receive ids. Consequently:

- For parts whose emitter, key and ordinal are unchanged, the derived id is unchanged under any parameter change and any seed
  change.
- A part removed by a parameter change loses its id and its overrides become orphan conflicts (EDIT).
- A part that reappears with the same emitter, key and ordinal regains its id.

### 5.1 Fingerprint

Derived ids alone cannot detect that an override now denotes another element, so each part also carries
`GenPart.fingerprint` (`types.md` §3.1):

```
item_hash   = value hash of the innermost enclosing map item, or of the repeat state before the iteration;
              absent (None) at top level                        (evaluation.md §4.3)
fingerprint = ContentHash(blake3::derive_key("eidovra.eidos.fingerprint.v1",
                 canonical_encoding((part.emitter, part.key, item_hash))))
```

The loop index is not part of the fingerprint, so a named element keeps its fingerprint when other elements are inserted.
EDIT stores the fingerprint with each override. On regeneration, a part with the same id and an equal fingerprint keeps its
override; a part with the same id and a different fingerprint raises a conflict and is never reattached (ADR-0266). The
owner of the conflict rule is EDIT (`_interfaces.md`, Consumes).

### 5.2 Skeleton outputs: evaluation ids and instance-bound ids

A `Skeleton` value that evaluation produces carries evaluation ids, because `joint_chain` receives no instance id
(`nodes/constraint-attach-deform.md` §4.2). When the document layer stores or exposes an output `o` of type `Skeleton` for an
instance `I`, it applies `bind_skeleton(skeleton, I, o)`: the bone named `n` receives the id
`Id::<Bone>::derived(DerivationKey { root: DerivationRoot::GeneratorInstance(I), node_path: [o], semantic_key: SemanticKey::new(n), ordinal: 0 })`,
and every reference between bones of the skeleton is rewritten to the new ids. The function is pure and depends on the skeleton, `I`
and `o` only. It does not change the stored `GenerationOutput`, whose `output_hash` therefore equals for two instances with equal run
keys. Bone names are distinct (rule S5), so the instance-bound ids are distinct, and they are stable under every parameter and seed
change that keeps the bone names, as the part ids of §5 are.

## 6. Variation member seeds

A variation member's instance seed is derived from the variation set's base seed with the stream key
`variation.member.<index>` (`variation.md` §3.4). This is a seed derivation of the form of §2.2 with the member index in the key.

## 7. Invariants and requirements

INV-SYN-006 states that no random value depends on anything except the three inputs of §1. REQ-SYN-017 and REQ-SYN-018 in
`requirements-runtime.md` bind this document.
