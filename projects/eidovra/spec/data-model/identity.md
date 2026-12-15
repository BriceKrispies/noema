# Identity: identifiers, replicas, derivation, hashes, timestamps, schema versions

Owner: DATA. Governing rules: `architecture/contracts.md` §6 (identity), §8 (time), §10 (numerics).
Decisions: ADR-0200 (Id layout and text form), ADR-0201 (replica allocation and counter
monotonicity), ADR-0007 (authored and derived ids, accepted by the principal architect), ADR-0209 (kind-separated
derived ids), ADR-0212 (JSON rule for u64-class values), ADR-0214 (derive-key construction of derived ids, which
supersedes ADR-0207).
Crate: `eidovra-base` (contracts §9.2 and crate-graph.md). Every type in this file is available to
all domain crates without any dependency on another domain crate.

## 1. The identifier type

### type:IdKind — Compile-time prefix of an entity type

- **Owner:** DATA

```rust
use core::marker::PhantomData;

/// Implemented by every entity type. The prefix is unique across the whole table in prefixes.md
/// (INV-DATA-002). The trait is implemented by the owner crate of the entity type.
pub trait IdKind: 'static {
    /// Exactly three lowercase ASCII letters, `[a-z]{3}`.
    const PREFIX: &'static str;
}
```

### type:Id — Typed 128-bit identifier

- **Owner:** DATA

```rust
/// A 128-bit identifier of entity type `T`. Equality, ordering and hashing use `raw` only.
/// `T` is a zero-size marker; an `Id<Asset>` and an `Id<Node>` are different Rust types with
/// different text prefixes even when their `raw` values are equal.
pub struct Id<T: IdKind> {
    raw: u128,
    _kind: PhantomData<fn() -> T>,
}

pub const ORIGIN_BIT: u32 = 127;
pub const DERIVED_FLAG: u128 = 1u128 << 127;
pub const REPLICA_SHIFT: u32 = 64;
pub const REPLICA_MAX: u64 = (1u64 << 63) - 1;            // 63-bit replica field
pub const COUNTER_MASK: u128 = (1u128 << 64) - 1;         // bits 0..=63
pub const DERIVED_PAYLOAD_MASK: u128 = (1u128 << 127) - 1; // bits 0..=126

impl<T: IdKind> Clone for Id<T> { fn clone(&self) -> Self { *self } }
impl<T: IdKind> Copy for Id<T> {}
impl<T: IdKind> PartialEq for Id<T> { fn eq(&self, o: &Self) -> bool { self.raw == o.raw } }
impl<T: IdKind> Eq for Id<T> {}
impl<T: IdKind> PartialOrd for Id<T> {
    fn partial_cmp(&self, o: &Self) -> Option<core::cmp::Ordering> { Some(self.cmp(o)) }
}
impl<T: IdKind> Ord for Id<T> {
    fn cmp(&self, o: &Self) -> core::cmp::Ordering { self.raw.cmp(&o.raw) }
}
impl<T: IdKind> core::hash::Hash for Id<T> {
    fn hash<H: core::hash::Hasher>(&self, h: &mut H) { self.raw.hash(h) }
}

impl<T: IdKind> Id<T> {
    /// Authored id: bit 127 = 0, bits 64..=126 = replica, bits 0..=63 = counter.
    /// Precondition: `replica` is a valid `ReplicaId` (a value obtained from `ReplicaId::new`).
    pub fn authored(replica: ReplicaId, counter: u64) -> Self;
    /// Built-in id (replica 0): bit 127 = 0, replica field = 0, bits 0..=63 = `counter`. Defined only on
    /// `Id<Generator>` and on the one evaluation id of `Id<GeneratorInstance>` (§1.2). Not callable by a project writer (§1.1).
    pub fn is_native(&self) -> bool;
    /// Derived id: see §3. Pure function of the canonical encoding of `key`.
    pub fn derived(key: &DerivationKey) -> Self;
    /// Origin from bit 127.
    pub fn origin(&self) -> Origin;
    /// `Some` for authored ids with replica `1 ..= REPLICA_MAX`; `None` for derived ids and for built-in ids (replica 0).
    pub fn replica(&self) -> Option<ReplicaId>;
    /// `Some` for authored ids and built-in ids; `None` for derived ids.
    pub fn counter(&self) -> Option<u64>;
    pub fn raw(&self) -> u128;
    /// 16 bytes, big-endian `raw`. Used by the canonical encoding (serialization.md §2).
    pub fn to_bytes(&self) -> [u8; 16];
    /// No validation beyond the 128-bit range; see INV-DATA-001 for the layout rule that
    /// decoders apply to the bytes they read.
    pub fn from_bytes(b: [u8; 16]) -> Self;
    /// Text form (§2). `to_text` never fails.
    pub fn to_text(&self) -> String;
    pub fn parse(text: &str) -> Result<Self, IdParseError>;
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Origin { Authored, Derived }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IdParseError {
    /// The prefix is not `T::PREFIX`.
    Prefix,
    /// The body is not 26 characters.
    Length,
    /// A body character is outside the Crockford alphabet after case folding.
    Digit,
    /// The first body character is greater than `7`, so the value exceeds 128 bits.
    Overflow,
}
```

### REQ-DATA-001 — Every entity carries a stable 128-bit identifier with a fixed layout

- **Statement:** Every entity type listed in `prefixes.md` is identified by an `Id<T>` whose bit 127 states its origin and whose remaining bits follow §1.1. An identifier never changes, is never renumbered, and is never reused within a project, including after the entity is deleted.
- **Priority:** must

#### AC-DATA-001.1 — Authored layout

- **Criterion:** For 1,000,000 pairs (replica uniform over `1 ..= REPLICA_MAX`, counter uniform over `0 ..= 2^64-1`), `Id::authored` gives `origin() == Authored`, `replica()` equal to the input replica and `counter()` equal to the input counter, in 100% of samples.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, authored_pair,
        holds(id.origin(id.authored(replica(P), counter(P))) == Authored()
              and id.replica(id.authored(replica(P), counter(P))) == Some(replica(P))
              and id.counter(id.authored(replica(P), counter(P))) == Some(counter(P)))).
evidence := sampled(gen.AuthoredPair, 1000000).
```

#### AC-DATA-001.2 — Derived layout

- **Criterion:** For 1,000,000 random `DerivationKey` values, `Id::derived` gives `origin() == Derived` and `replica() == None` in 100% of samples, and bit 127 of `raw()` is 1.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, derivation_key,
        holds(id.origin(id.derived(K)) == Derived()
              and id.replica(id.derived(K)) == None()
              and id.raw_value(id.derived(K)) >= 170141183460469231731687303715884105728)).
evidence := sampled(gen.DerivationKey, 1000000).
```

#### AC-DATA-001.3 — No reuse after deletion

- **Criterion:** In a sequence of 100,000 random create and delete operations on one project with one replica, no authored id is returned twice (zero reuses), counting ids of deleted entities.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, id_operation_sequence,
        holds(array.is_distinct(id.returned_authored_ids(S)))).
evidence := sampled(gen.IdOperationSequence(100000), 1).
```

#### AC-DATA-001.4 — Decoder layout check

- **Criterion:** For a sample of 1,000,000 random 16-byte patterns (uniform bytes) plus 1,000,000 patterns drawn from the rule boundaries (bit 127 flipped, replica field `0`, `1`, `REPLICA_MAX`, `REPLICA_MAX + 1`), the decoder of `Id<T>` accepts exactly the patterns whose bit 127 is 1 (derived), or whose bit 127 is 0 and whose replica field is in `1 ..= REPLICA_MAX` (authored), or, for `T = Generator`, whose bit 127 is 0, whose replica field is `0` and whose counter is in `1 ..= NATIVE_ID_COUNTER_MAX`, or, for `T = GeneratorInstance`, whose bit 127 is 0, whose replica field is `0` and whose counter is `0` (built-in, §1.2). Every other pattern is rejected with `err:validate.decode_failed`. Accuracy 100% over the sample.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, id_type, all(P, bytes16,
        holds(id.accepts_pattern(T, P)
              == (id.bit127(P) == 1
                  or (id.bit127(P) == 0 and 1 =< id.replica_bits(P) and id.replica_bits(P) =< 9223372036854775807)
                  or (T == Generator() and id.bit127(P) == 0 and id.replica_bits(P) == 0 and 1 =< id.counter_bits(P) and id.counter_bits(P) =< 14)
                  or (T == GeneratorInstance() and id.bit127(P) == 0 and id.replica_bits(P) == 0 and id.counter_bits(P) == 0)))
        & (holds((\+ id.accepts_pattern(T, P))) => holds(id.decode_as(T, P) == Err("validate.decode_failed"))))).
evidence := sampled(gen.IdPattern, 2000000).
```

## 1.1 Bit layout

| Bits | Authored id (origin 0) | Derived id (origin 1) |
|---|---|---|
| 127 | `0` | `1` |
| 64..=126 | ReplicaId, 63 bits, value `1 ..= 2^63-1` | low bits of the hash (part of the 127-bit payload) |
| 0..=63 | per-replica counter, `0 ..= 2^64-1` | low bits of the hash (part of the 127-bit payload) |

Derived ids use bits 0..=126 as one 127-bit field. Replica `0` is reserved: it never appears in an id that a project
writer allocates, so an all-zero authored payload is not a valid id.

### 1.2 The built-in namespace (replica 0; DEF-DATA-R4-345)

Replica `0` is the **built-in namespace**: ids of entities that the build defines and every project shares. Its only
users are the native generator libraries of `synthesis/libraries-and-mounts.md` §2, the fourteen `GrmKind` variants, whose
generator id has replica `0` and counter `k` for the variant at 1-based position `k`, and the evaluation instance below. The namespace is closed:

```rust
/// Number of native generator libraries; the valid built-in counters are `1 ..= NATIVE_ID_COUNTER_MAX`.
pub const NATIVE_ID_COUNTER_MAX: u64 = 14;

/// Capability held only by the native library registry of SYN (`synthesis/libraries-and-mounts.md`). It has no public
/// constructor outside that registry, so no command, no decoder of project data and no project writer can obtain it.
pub struct NativeIdRegistry { /* sealed */ }

/// A built-in counter, `1 ..= NATIVE_ID_COUNTER_MAX`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct NativeCounter(u8);
impl NativeCounter {
    /// `None` when `k == 0` or `k > NATIVE_ID_COUNTER_MAX`; no error code is raised, the caller holds a build constant.
    pub fn new(k: u8) -> Option<NativeCounter>;
}

impl NativeIdRegistry {
    /// The id with replica 0 and counter `k`. Total: the counter type carries the range.
    pub fn generator_id(&self, k: NativeCounter) -> Id<Generator>;
    /// The evaluation instance: replica 0, counter 0, raw value 0 (below).
    pub fn eval_neutral_instance(&self) -> Id<GeneratorInstance>;
}
```

- `Id::authored` keeps its precondition unchanged (a valid `ReplicaId`, `1 ..= REPLICA_MAX`) and can never return a
  built-in id. `ReplicaId::new(0)` stays `ReplicaError::Zero`. `alloc_authored` never uses replica 0 and never changes
  `id_counters` for it.
- No project writer can obtain replica 0: `ReplicaId` has no zero value, the allocator takes a `ReplicaId`, the envelope
  field `CommandEnvelope::replica` is a `ReplicaId`, and `NativeIdRegistry` is not constructible by project code.
- The decoder accepts a replica field of `0` only for `Id<Generator>` with a counter in `1 ..= NATIVE_ID_COUNTER_MAX`
  (INV-DATA-001). For every other type, every other counter, and every derived layout the rules of §1.1 apply unchanged.
- **Evaluation instance (DEF-DATA-R7-722).** The id `Id<GeneratorInstance>` with replica `0` and counter `0` (raw value `0`, text
  `gin_00000000000000000000000000`) is reserved for evaluation: it is `EVAL_NEUTRAL_INSTANCE`, the root under which evaluation
  derives the bone ids of `joint_chain` (`synthesis/nodes/constraint-attach-deform.md` §4.2). The built-in constructor
  `NativeIdRegistry::eval_neutral_instance` returns it; the decoder accepts exactly this pattern for `Id<GeneratorInstance>`
  (INV-DATA-001); `Id::derived` accepts a `DerivationRoot::GeneratorInstance` that holds it, because `Id::derived` is total over
  every `DerivationKey` and checks no root. No allocation produces it: `alloc_authored` uses replicas `1 ..= REPLICA_MAX`, so the
  replica-0 value is outside every writer's namespace, whatever the counter. No `GeneratorInstance` of a document has this id:
  a key of `Document::generators` equal to it is an INV-DATA-001 error.
- A built-in id is authored (`origin() == Authored`), its `replica()` is `None` and its `counter()` is `Some(k)`. Its text
  form follows §2; for `k = 1` the body is `00000000000000000000000001`.
- Built-in ids are exempt from INV-DATA-027 and INV-DATA-028 (validation.md; AC-DATA-001.7), and never counted in `id_counters`.

## 2. Text form

- Text form: `<prefix>_<body>`, where `<prefix>` is `T::PREFIX` (lowercase) and `<body>` is 26
  characters of Crockford base32 (uppercase on output).
- Alphabet: `0123456789ABCDEFGHJKMNPQRSTVWXYZ` (the letters I, L, O and U are excluded).
- Encoding: the 128-bit `raw` value is left-padded with two zero bits to 130 bits and split into 26
  groups of 5 bits, most significant group first. The first body character therefore encodes bits
  127..=125 and is always in `0..=7`.
- Decoding (`parse`): the prefix must equal `T::PREFIX` exactly (case-sensitive). The body is
  case-folded to uppercase. `I` and `L` decode as `1`, `O` decodes as `0`, and `U` is rejected as
  `Digit`. The body length must be 26 (`Length`); the first character must be `0..=7` (`Overflow`).
- The text of every id is exactly 30 bytes (3 prefix letters + `_` + 26 body characters, with the
  4-byte prefix `xxx_` counted once). Example: an asset id is `ast_` followed by 26 uppercase
  characters.

**The encoding as a definition (WG-6746).** `id.text(Prefix, Hi, Lo)` is the text of an id whose entity type has the prefix `Prefix` (`prefixes.md`); the prefix is an argument because `Id<T>` is `Id(Hi, Lo)` in the kernel and `T` is a phantom that does not appear in the value (`traceability/mechanical-forms.md` section 8). The block restates the bullets above: `raw` is `Hi * 2^64 + Lo`, the body character `K` (0 to 25, most significant first) is the 5-bit group of `raw` starting at bit `125 - 5 * K`, and the alphabet is the Crockford one of the second bullet. Group 0 holds bits 127 to 125, so it is in `0..=7` as the third bullet says. Everything is exact integer arithmetic; `>>` and `/\` act on non-negative values.

```noema id.text
def id.alphabet :: str.
id.alphabet := "0123456789ABCDEFGHJKMNPQRSTVWXYZ".

def id.raw :: int -> int -> int.
id.raw(Hi, Lo) := (Hi * 18446744073709551616) + Lo.

def id.digit :: int -> int -> str.
id.digit(Raw, K) := str.slice(id.alphabet, (Raw >> (125 - (5 * K))) /\ 31, 1).

def id.cat :: str -> str -> str.
id.cat(A, B) := str.concat(A, B).

def id.body :: int -> str.
id.body(Raw) := array.fold(id.cat, "", array.tabulate(26, K, id.digit(Raw, K))).

def id.text :: str -> int -> int -> str.
id.text(Prefix, Hi, Lo) := str.concat(str.concat(Prefix, "_"), id.body(id.raw(Hi, Lo))).
```

#### AC-DATA-001.6 — Evaluation instance id

- **Criterion:** `NativeIdRegistry::eval_neutral_instance()` has `raw() == 0`, `origin() == Authored`, `replica() == None`, `counter() == Some(0)`, `is_native()` true and the text `gin_00000000000000000000000000`, and `parse(to_text(id)) == id`. The decoder accepts the replica-0 pattern with counter 0 for `Id<GeneratorInstance>` and rejects it with `err:validate.decode_failed` for every other `T`, and rejects replica-0 patterns of `Id<GeneratorInstance>` with a counter other than 0. `Id::derived` of 10,000 keys rooted at `DerivationRoot::GeneratorInstance(eval_neutral_instance())` returns derived ids (bit 127 set) that are equal for equal keys and pairwise distinct for distinct keys. A `Document` whose `generators` map has this key fails `validate.document` with INV-DATA-001. `Id::authored` and `alloc_authored` never return it in 1,000,000 samples each. Accuracy 100%.
- **Verification:** property
- **Class:** exact
- **Formal:** ? The criterion makes a claim about 10,000 pairs of generated keys and documents (`Id::derived` distinct for distinct keys, equal for equal keys, and a document clause that uses an unnamed "a Document whose generators map has this key"). Pairwise distinctness is a relation between pairs, and the text does not say how many pairs are checked (all pairs of the 10,000 keys, or sampled pairs); which document does the Document clause use: any document built from these keys, or a fixed one?

#### AC-DATA-001.5 — Built-in ids

- **Criterion:** For every `k` in `1 ..= NATIVE_ID_COUNTER_MAX`, `NativeIdRegistry::generator_id(k)` gives an id with `origin() == Authored`, `replica() == None`, `counter() == Some(k)`, `raw() == k` and text `gen_` followed by the 26-character Crockford body of `k`, and `parse(to_text(id)) == id`. For `T` other than `Generator`, and for `Generator` counters `0` and `NATIVE_ID_COUNTER_MAX + 1`, the decoder rejects the replica-0 pattern with `err:validate.decode_failed`. `Id::authored` and `alloc_authored` return no id with replica `0` in 1,000,000 samples each, and `ReplicaId::new(0)` is `ReplicaError::Zero`. Accuracy 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, u64,
        (holds(1 =< K and K =< 14)
            => holds(id.origin(id.generator_id(K)) == Authored() and id.replica(id.generator_id(K)) == None()
                     and id.counter(id.generator_id(K)) == Some(K) and id.raw_value(id.generator_id(K)) == K
                     and id.to_text(id.generator_id(K)) == str.concat("gen_", id.crockford_body(K))
                     and id.parse(id.to_text(id.generator_id(K))) == Ok(id.generator_id(K)))))
    & all(T, id_type, all(K, u64,
        (holds(K =< 15 and (\+ (T == GeneratorInstance() and K == 0)) and (T \== Generator() or K == 0 or K == 15))
            => holds(id.decode_as(T, id.replica0_pattern(K)) == Err("validate.decode_failed")))))
    & all(S, authored_sample, holds(id.replica_field(id.authored_sample(S)) \== 0))
    & all(S, alloc_sample, holds(id.replica_field(alloc.authored_sample(S)) \== 0))
    & holds(replica_id.new(0) == Err(Zero())).
evidence := [exhaustive, exhaustive, sampled(gen.AuthoredSample, 1000000), sampled(gen.AllocSample, 1000000), concrete].
```

#### AC-DATA-001.7 — Built-in ids pass the counter and replica rules

- **Criterion:** For 10,000 generated documents that each use the fourteen native generator ids (`generator_id(k)` for `k` in `1 ..= NATIVE_ID_COUNTER_MAX`) and the evaluation instance as a derivation root, with authored ids and `id_counters` entries of replicas `1 ..= REPLICA_MAX` in the normal way, `validate.document` and `validate.project` report zero INV-DATA-027 issues and zero INV-DATA-028 issues. A document whose `id_counters` holds the key `0` reports exactly one INV-DATA-028 issue for that key. Built-in ids never change `id_counters`. Accuracy 100%.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, document_using_native_ids,
        holds(validation.issue_count(validation.document_report(D), "INV-DATA-027") == 0
              and validation.issue_count(validation.document_report(D), "INV-DATA-028") == 0
              and validation.issue_count(validation.project_report(project_of(D)), "INV-DATA-027") == 0
              and validation.issue_count(validation.project_report(project_of(D)), "INV-DATA-028") == 0
              and id_counters(D) == id_counters_without_native_ids(D)))
    & all(D, document_with_zero_counter_key,
        holds(validation.issue_count(validation.document_report(D), "INV-DATA-028") == 1)).
evidence := [sampled(gen.DocumentUsingNativeIds, 10000), universal].
```

### REQ-DATA-002 — Identifiers have one canonical text form that round-trips

- **Statement:** The text form of an id is `<prefix>_<body>` per §2. `parse(to_text(id)) == Ok(id)` for every id, and `parse` rejects every other string with the error variant of §2.
- **Priority:** must

#### AC-DATA-002.1 — Round trip

- **Criterion:** For 1,000,000 random ids of random types from the prefix table, `Id::parse(&id.to_text()) == Ok(id)` in 100% of samples, and `to_text()` has length 30 bytes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, id(any),
        holds(id.parse(id.to_text(I)) == Ok(I) and str.byte_len(id.to_text(I)) == 30)).
evidence := sampled(gen.AnyId, 1000000).
```

#### AC-DATA-002.2 — Rejection classes

- **Criterion:** `parse` returns `Err(IdParseError::Prefix)` for a text whose prefix differs from `T::PREFIX`, `Err(IdParseError::Length)` for a body of length other than 26, `Err(IdParseError::Digit)` for a body character outside the alphabet after case folding (including `U`), and `Err(IdParseError::Overflow)` when the first body character is `8` or greater. Verified on 10,000 mutated strings: 100% classified correctly.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(T, data.id_text,
        (holds(prefix(T) \== type_prefix()) => holds(data.parse_id(T) == Err(Prefix())))
        & (holds(prefix(T) == type_prefix() and str.byte_len(body(T)) \== 26) => holds(data.parse_id(T) == Err(Length())))
        & (holds(prefix(T) == type_prefix() and str.byte_len(body(T)) == 26 and data.has_digit_outside_alphabet(body(T))) => holds(data.parse_id(T) == Err(Digit())))
        & (holds(prefix(T) == type_prefix() and str.byte_len(body(T)) == 26 and (\+ data.has_digit_outside_alphabet(body(T))) and data.first_body_char_value(T) >= 8) => holds(data.parse_id(T) == Err(Overflow())))).
evidence := sampled(gen.MutatedIdText, 10000).
```

## 3. Derived ids

### type:DerivationKey — Stable key of one generated entity

- **Owner:** DATA

```rust
/// Identifies a generated entity by structural role, never by parameter values or seed (ADR-0007).
/// The canonical encoding of this value is defined in serialization.md §2.
/// Traits: `Clone`, `Debug`, `PartialEq`, `Eq`, `Hash`, and `Ord` as stated below. `Ord` is not derived from the fields.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct DerivationKey {
    /// The entity that produces the generated value: an authored generator instance (SYN), or a scatter rule
    /// (ENV, rulings-r1 R3.2). Replaces the former `generator_instance` field (ADR-0214).
    pub root: DerivationRoot,
    /// Stable keys of the generator graph nodes from the root of the graph to the emitting node.
    /// Length `0..=MAX_GEN_PATH_DEPTH` (limits.md). Element type `GenNodeKey` is owned by SYN.
    pub node_path: Vec<GenNodeKey>,
    /// Role name, e.g. `leg.front.left`, `branch`, `trunk.0`. Type `type:SemanticKey` (SYN); text grammar in §3.2.
    pub semantic_key: SemanticKey,
    /// Index among siblings that have the same `semantic_key` under the same `node_path`.
    pub ordinal: u32,
}
```

**Ordering of `DerivationKey` (DEF-DATA-R7-124).** `impl Ord for DerivationKey` compares the canonical encodings of the two
keys (serialization.md §2) as byte strings, lexicographically ascending; `PartialOrd` returns `Some(self.cmp(other))`. The
encoding is injective, so this order is total and agrees with `Eq`. It is the order used by every ordered collection keyed by
`DerivationKey` (`Scene::overrides` in `environments/model-scene.md`, the member lists of ENV). Field-order comparison is not used,
because it would need `Ord` on `GenNodeKey` and `SemanticKey`, which are SYN types.

### type:DerivationRoot — The entity a derivation starts from

- **Owner:** DATA

```rust
/// Canonical encoding: variant index 0 for `GeneratorInstance`, 1 for `ScatterRule` (serialization.md §3).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum DerivationRoot {
    /// An authored instance of a generator, owned by SYN (prefix `gin`).
    GeneratorInstance(Id<GeneratorInstance>),
    /// A scatter rule of a scene, owned by ENV (prefix `sct`).
    ScatterRule(Id<ScatterRule>),
}
```

`GenNodeKey`, `GeneratorInstance` and `ScatterRule` are the types of SYN and ENV. DATA defines only the root enum.

### 3.0 Revision ids (ADR-0876; DEF-DATA-R7-883)

`Id::derived` is the construction for entities that have a `DerivationKey`. ADR-0876 admits exactly one more construction of a
derived-origin id: the `RevisionId` of PER is `raw = (u128::from_le_bytes(object_hash[0..16]) & DERIVED_PAYLOAD_MASK) | DERIVED_FLAG`,
where `object_hash` is the BLAKE3-256 `ContentHash` of the `Revision` object (ADR-0861 clause 2). It is used for `Revision`
objects only (prefix `rev`), it is computed by PER's `revision_id_of` and not by `Id::derived`, and the decoder of §1.1 accepts
it as any id with bit 127 set. For a revision id the origin bit means "content-derived from the object hash". Every other
type keeps the construction of §3.1. `architecture/contracts.md` §6.1 names this ADR by the amendment that the principal
architect grants by ADR (ADR-0017 route; raised as DEF-ARCH-R8-330).

### 3.1 Derivation algorithm

Binding source: contracts §6.3 and §6.1. The fixed refinements are:

1. `canonical_encoding(DerivationKey)` is the canonical encoding of serialization.md §2 applied to
   the value, with no object header.
2. The context string is the constant `"eidovra.derived-id.v1"` (ADR-0214). It is the context of BLAKE3's
   derive-key mode, not a key (rulings-r1 R3.1).
3. The key material is `x = T::PREFIX.as_bytes() || canonical_encoding(key)`, where `T` is the entity type of the
   `Id::<T>::derived` call and `T::PREFIX` is its three ASCII bytes (`[a-z]{3}`, identity.md §2, prefixes.md). The
   entity kind is therefore hashed in (ADR-0209). The prefix is fixed-length, so no length field is needed.
4. `h = blake3::derive_key("eidovra.derived-id.v1", x)`, a 32-byte output of BLAKE3's derive-key mode. No keyed hash
   and no intermediate key is used (ADR-0214, which supersedes ADR-0207).
5. `payload = u128::from_le_bytes(h[0..16]) & DERIVED_PAYLOAD_MASK`.
6. `raw = payload | DERIVED_FLAG`.
7. Two calls with equal `(T, key)` give equal ids. Calls whose `T` differs, or whose key differs in any field, give
   different ids except with BLAKE3 collision probability, which is not observable at test scale. Consequently a
   `Bone`, a `Collider` and a `Node` derived from one `DerivationKey` have three distinct ids (ADR-0209). This is
   the rule that INV-DATA-029 relies on for derived ids; no producer has to choose node paths to avoid it.
8. A derived id is never computed from parameter values, the seed, the generator definition or any
   revision data. This is what keeps ids stable under regeneration (ADR-0007).

Complexity: one canonical encoding and one BLAKE3 call over at most `3 + MAX_GEN_PATH_DEPTH * (MAX_SEMANTIC_KEY_BYTES + 16) + 64` bytes (limits.md).

Worked form: the derived id of a `Node` for key `k` is `blake3::derive_key("eidovra.derived-id.v1", b"nod" || enc(k))` truncated as in steps 5 and 6; a `Bone` uses `b"bon"`. The 128-bit values are the conformance vectors of TEST-DATA-003 (`tests.md`), the single source of the outputs.

### REQ-DATA-003 — Derived ids are a pure function of the entity kind and the derivation key

- **Statement:** `Id::<T>::derived` depends only on `T::PREFIX` and the canonical encoding of its `DerivationKey`. Changing generator parameters or the seed without changing the key keeps the id. Two entity kinds with the same key never share a derived id.
- **Priority:** must

#### AC-DATA-003.1 — Determinism across platforms

- **Criterion:** For 10,000 fixed `(T, key)` pairs stored as test vectors, the derived ids produced on native x86-64, native aarch64 and wasm32 are equal to the stored 128-bit values in 100% of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [derivation_test_vectors(10000), platform("native x86-64"), platform("native aarch64"), platform("wasm32")].
reference := stored_derived_id_values.
expect := [derived_ids == stored_derived_id_values].
```

#### AC-DATA-003.2 — Key sensitivity

- **Criterion:** For 100,000 random `(T, key)` pairs, changing exactly one of the five inputs (the entity type or one of the four `DerivationKey` fields) yields a different id in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, derived_key_change,
        holds(data.changes_exactly_one_input(C))
        => holds(id.derived_for(kind_a(C), key_a(C)) \== id.derived_for(kind_b(C), key_b(C)))).
evidence := sampled(gen.DerivedKeyChange, 100000).
```

#### AC-DATA-003.3 — Kind separation

- **Criterion:** For 100,000 random `DerivationKey` values, `Id::<Node>::derived(k)`, `Id::<Bone>::derived(k)`, `Id::<Collider>::derived(k)` and `Id::<Socket>::derived(k)` are pairwise distinct for every key (zero equal pairs).
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, derivation_key,
        holds(id.derived_for("nod", K) \== id.derived_for("bon", K)
              and id.derived_for("nod", K) \== id.derived_for("col", K)
              and id.derived_for("nod", K) \== id.derived_for("sck", K)
              and id.derived_for("bon", K) \== id.derived_for("col", K)
              and id.derived_for("bon", K) \== id.derived_for("sck", K)
              and id.derived_for("col", K) \== id.derived_for("sck", K))).
evidence := sampled(gen.DerivationKey, 100000).
```

### 3.2 Semantic key type and grammar

`type:SemanticKey` is owned by SYN (`synthesis/semantics/seeds-and-keys.md` §2.1; rulings-r1 R3.4; contracts §6.3).
DATA does not define the type and does not restate its grammar. Its constructor `SemanticKey::new` and its error are
SYN's. The grammar is `[a-z0-9][a-z0-9._-]*`, 1 to 64 bytes (`MAX_SEMANTIC_KEY_BYTES`, limits.md).

- **Canonical encoding.** The canonical encoding of a `SemanticKey` inside `DerivationKey` is the postcard string
  encoding of its text (serialization.md §2 and §3). No other encoding exists.
- **Scatter member keys.** The text `tile.{ix}.{iz}` (ENV, `environments/model-scene.md` §3.x) is valid under the grammar
  above: `ix` and `iz` are decimal integers with a leading `-` for a negative index, and `-` is in the admitted set
  `[a-z0-9._-]` after the first character. Each key text encodes to one fixed byte string, so `tile.-1.2` and `tile.1.-2`
  are distinct keys with distinct encodings.
- **Round trip.** A member key is stored as the text above and decoded through `SemanticKey::new`. Encoding the decoded
  key gives the same bytes; AC-DATA-003.4 states the check.
- **Decode.** The decoder calls `SemanticKey::new`. A text it rejects is `err:validate.decode_failed` with reason
  `semantic_key`.

Sibling uniqueness: within one `(root, node_path)` pair, the pair `(semantic_key, ordinal)` is unique. SYN assigns
ordinals in generator evaluation order over sorted inputs; DATA requires only uniqueness and checks it in validation
(INV-DATA-004 applies to effective views).

#### AC-DATA-003.4 — Semantic key text round trip

- **Criterion:** For 10,000 random tile index pairs `(ix, iz)` with `ix, iz` in `[-2^31, 2^31 - 1]`, the key text
  `tile.{ix}.{iz}` is accepted by `SemanticKey::new`, its canonical encoding decodes to the same text, and encoding that
  text again gives the same bytes, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, tile_index_pair,
        holds(-2147483648 =< ix(P) and ix(P) =< 2147483647 and -2147483648 =< iz(P) and iz(P) =< 2147483647)
        => holds(semantic_key.accepts(semantic_key.tile_text(P))
              and canon.decode_str(canon.str(semantic_key.tile_text(P))) == semantic_key.tile_text(P)
              and canon.str(canon.decode_str(canon.str(semantic_key.tile_text(P)))) == canon.str(semantic_key.tile_text(P)))).
evidence := sampled(gen.TileIndexPair, 10000).
```

## 4. Replicas and authored allocation

### type:ReplicaId — Id-allocation namespace of one writer

- **Owner:** DATA

```rust
/// Invariant: `1 <= .0 <= REPLICA_MAX`. Constructed only through `new`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ReplicaId(u64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReplicaError { Zero, TooLarge }

impl ReplicaId {
    pub fn new(v: u64) -> Result<Self, ReplicaError>;
    pub fn get(self) -> u64;
}
```

- Replica `0` is reserved and rejected with `Zero`. Values above `REPLICA_MAX` are rejected with `TooLarge`.
- Replica values come from the boundary (OS entropy on first use per installation, per agent
  session, or per CLI run) and enter the core inside `CommandEnvelope::replica`. The core never
  generates them.
- JSON form: a JSON number when the value is at most `2^53 - 1`, otherwise a decimal string. This is the rule of
  serialization.md §6 for every `u64`-class value; no other rule applies to `ReplicaId` (ADR-0212). Test vector:
  replica `1` is the JSON number `1`; replica `9007199254740992` (2^53) is the JSON string `"9007199254740992"`.

`ProjectState` (which holds `id_counters`) is defined in `project-document.md` §1.

### 4.1 Counters and allocation

`ProjectState::id_counters` maps each replica to the **next unused** counter value; an absent entry
means `0`. Allocation is pure:

```rust
/// Returns the new id and the state with the counter advanced.
pub fn alloc_authored<T: IdKind>(
    state: &ProjectState,
    replica: ReplicaId,
) -> Result<(Id<T>, ProjectState), ModelError>;
// next = state.id_counters.get(&replica).copied().unwrap_or(0)
// if next == u64::MAX  -> Err(err:validate.id_exhausted)
// id = Id::authored(replica, next); counters[replica] = next + 1
```

- `ModelError` is the DATA error enum of `errors.md` §1; the error of `alloc_authored` is `ModelError::IdExhausted`.
- `alloc_authored` fails exactly when the counter of the replica is `limit.id_counter_max`; an allocation of `n` ids from the counter `c` succeeds exactly when `c + n - 1 < limit.id_counter_max` (the allocations are consecutive, each `+ 1`).

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.id_counter_max` | `18446744073709551615` | counter value | `ADR-0201` |

- The counter is never decremented, including by undo (REQ-DATA-028).
- Counters are global to `ProjectState` (all projects of one state), so an id is never reused in any
  project of the state.

The allocation functions below are the blocks of the rule above. `alloc.counter(P, R)` is the next unused counter of
`R` in `P` (an absent entry is `0`). `alloc.sequence(P, R, N)` is the `N` ids `Id::authored(R, next + K)` for `K` in `0..N`,
`alloc.exhausted(S, R, N)` is true when `N` more ids would pass `limit.id_counter_max`, and `alloc.advance(S, R, N)` sets the counter of `R` to `next + N` in the state `S` (the same counter update as `alloc_authored`,
one step per id). `replica_id.value(R)` is the `u64` of the replica (`ReplicaId::get`).

```noema alloc
def replica_id.value :: replica_id -> u64.
replica_id.value(R) := case(R, [ ReplicaId(V) => V ]).

def alloc.counter :: project_state -> replica_id -> u64.
alloc.counter(P, R) := map.get_or(id_counters(P), R, 0).

def alloc.id_at :: project_state -> replica_id -> u64 -> id(any).
alloc.id_at(P, R, K) := Id(replica_id.value(R), alloc.counter(P, R) + K).

def alloc.sequence :: project_state -> replica_id -> u64 -> array(id(any)).
alloc.sequence(P, R, N) := array.tabulate(N, alloc.id_at(P, R)).

def alloc.exhausted :: app_state -> replica_id -> u64 -> bool.
alloc.exhausted(S, R, N) := alloc.counter(project(S), R) + N - 1 >= limit.id_counter_max.

def alloc.advance :: app_state -> replica_id -> u64 -> app_state.
alloc.advance(S, R, N) :=
    app_state.with_project_kept(S, project_state.with_id_counters(project(S),
        map.insert(id_counters(project(S)), R, alloc.counter(project(S), R) + N))).
```

### REQ-DATA-004 — Authored ids never collide across replicas and never repeat within a replica

- **Statement:** Two allocations in one state with different replicas never return equal ids, and two allocations with the same replica return different ids, for any interleaving of commands.
- **Priority:** must

#### AC-DATA-004.1 — Cross-replica disjointness

- **Criterion:** For 10,000 randomized interleavings of allocations across 8 replicas, the set of returned ids has size equal to the number of allocations (zero collisions).
- **Verification:** property
- **Class:** exact

```formal
statement := all(I, allocation_interleaving,
        holds(array.is_distinct(alloc.returned_ids(I)))).
evidence := sampled(gen.AllocationInterleaving(8), 10000).
```

#### AC-DATA-004.2 — Dry run is pure

- **Criterion:** An allocation performed in a `DryRun` envelope leaves `ProjectState` with an unchanged `ContentHash` of its canonical encoding in 100% of 10,000 trials.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, alloc_case,
        holds(project_state.content_hash(alloc.dry_run_state(state(C), replica(C))) == project_state.content_hash(state(C)))).
evidence := sampled(gen.AllocCase, 10000).
```

## 5. Content hashes, timestamps and schema versions

### type:ContentHash — BLAKE3-256 digest of canonical bytes

- **Owner:** DATA

```rust
/// BLAKE3-256 of canonical bytes. Text form: 64 lowercase hexadecimal characters.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct ContentHash(pub [u8; 32]);

impl ContentHash {
    pub fn of(bytes: &[u8]) -> ContentHash; // blake3::hash
    pub fn to_hex(&self) -> String;
}
```

### type:Timestamp — Unix epoch milliseconds, UTC

- **Owner:** DATA

```rust
/// Metadata only (contracts §8). Never an input to a domain result.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Debug)]
pub struct Timestamp(i64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TimestampError { OutOfRange }

impl Timestamp {
    pub const MIN_MS: i64 = 0;                    // 1970-01-01T00:00:00.000Z
    pub const MAX_MS: i64 = 253_402_300_799_999;  // 9999-12-31T23:59:59.999Z
    pub fn new(ms: i64) -> Result<Self, TimestampError>; // accepts MIN_MS..=MAX_MS
    pub fn get(self) -> i64;
}
```

- Timestamps before 1970 are rejected: a project never needs them, and the range keeps the encoding
  a single variant.
- JSON form: integer milliseconds (serialization.md §6).

### type:SchemaVersion — Schema generation of one encoded object

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct SchemaVersion { pub major: u16, pub minor: u16 }

/// The schema this build writes and reads without migration.
pub const CURRENT_SCHEMA: SchemaVersion = SchemaVersion { major: 1, minor: 1 };   // 1.1: the tagged fields of serialization.md section 4.3
```

Gate rules are in `serialization.md` §5.

### REQ-DATA-005 — Content hashes and timestamps have fixed, validated representations

- **Statement:** `ContentHash` is the BLAKE3-256 digest of canonical bytes; `Timestamp` is restricted to `MIN_MS..=MAX_MS` milliseconds and is never an input to a domain result (contracts §8).
- **Priority:** must

#### AC-DATA-005.1 — Hash test vectors

- **Criterion:** For 20 fixed byte strings in the test suite (including the empty string and a 1 MiB input), `ContentHash::of` equals the digests published in the BLAKE3 test vectors for those inputs in 100% of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [fixed_byte_strings(20), includes("empty string"), includes("1 MiB")].
reference := blake3_test_vectors.
expect := [content_hash_of(given) == reference].
```

#### AC-DATA-005.2 — Timestamp range

- **Criterion:** `Timestamp::new` accepts exactly the integers in `MIN_MS..=MAX_MS`. Tested on the boundaries -1, 0, MAX_MS, MAX_MS+1 and 100,000 random values in and out of range: 100% classification accuracy.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := holds(is_ok(timestamp.new(-1)) == false and is_ok(timestamp.new(0)) == true and is_ok(timestamp.new(253402300799999)) == true and is_ok(timestamp.new(253402300800000)) == false)
    & all(T, i64, holds(is_ok(timestamp.new(T)) == (0 =< T and T =< 253402300799999))).
evidence := [concrete, sampled(gen.Int64, 100000)].
```

## 6. Entity types and prefixes

The prefix table is in `prefixes.md`. Rules:

- Every type `T` that is an entity implements `IdKind` with exactly one prefix from the table.
- Non-entity types (for example `Transform`, `Vec3`, `SemanticTag`, `Provenance`, `Component`,
  `ComponentKey`) implement no `IdKind`. A component is addressed as `(Id<Node>, ComponentKey)` and
  has no id of its own (ADR-0203).

### REQ-DATA-006 — One prefix per entity type, unique across the system

- **Statement:** Every entity type has exactly one three-letter lowercase prefix from `prefixes.md`, and no two entity types share a prefix. Owners of entity types outside DATA's table register new prefixes through a deficiency against DATA, never by choosing a prefix locally.
- **Priority:** must

#### AC-DATA-006.1 — Uniqueness

- **Criterion:** The prefix table contains no duplicate prefix and every prefix matches `[a-z]{3}`. Checked by the test `prefix_table_is_unique` over the table constant: 100% pass.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.is_distinct(prefix.table_prefixes))
    & all(R, prefix_row, holds(str.matches(prefix(R), "[a-z]{3}"))).
evidence := [concrete, exhaustive].
```

#### AC-DATA-006.2 — Coverage

- **Criterion:** Every `IdKind` implementor in the workspace appears in `prefixes.md` with the same Rust type name, checked by the test `every_entity_has_prefix` over the list of implementors: 100% coverage, zero extra rows.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.as_set(prefix.row_type_names) == array.as_set(id_kind.implementor_names)).
evidence := concrete.
```

## 7. Entity identity checklist

| Question | Answer |
|---|---|
| Is the id stable across save, load and undo? | Yes. The id is data inside the object encoding, and undo never reissues ids (REQ-DATA-028). |
| Is the id stable across regeneration? | Only for derived ids (§3). Authored ids never change. |
| Is the id stable across duplication? | No. Duplication allocates new authored ids for every copied entity (`operations.md`, `asset.duplicate`). |
| Is the id stable across import? | `cmd:project.import` in `KeepIds` mode keeps every id; in `Copy` mode every authored id is replaced and derived ids are recomputed (`persistence/import-export.md` §2 and §3). The ids of `references.md` §4 apply only where that section says so. |
| Can two agents create the same id? | No, when they use different replicas (REQ-DATA-004). |

## Testing requirements

TEST-DATA-001 to TEST-DATA-006 in `tests.md`; INV-DATA-001 and INV-DATA-003 in `validation.md`.
