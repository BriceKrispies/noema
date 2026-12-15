# Serialization: canonical binary encoding, object envelope, schema gate, JSON form

Owner: DATA. Contract basis: `architecture/contracts.md` §10 (numerics), §15 (persistence summary),
ADR-0006 (canonical postcard encoding and BLAKE3 addressing; an encoding never changes for a given
schema version), ADR-0202 (external enum tagging in both encodings; JSON integers above 2^53 - 1 are
strings). Storage layout, pack files and migrations are PER's; this file fixes the bytes and the gate.
Crate: `eidovra-base` (encoder) and `eidovra-data` (types).

## 1. Two encodings of one value

| Encoding | Use | Rules |
|---|---|---|
| Canonical binary | Object store, content hashes, derived-id keys (`identity.md` §3), job inputs across worker boundaries | §2 to §5 |
| JSON | MCP tool arguments and results, CLI and SDK input and output, inspection, test fixtures | §6 |

Both are derived from the same serde derives on the same Rust types (ADR-0202). No second type
definition exists for JSON. A value that encodes to one form decodes from the other to an equal value
(REQ-DATA-024).

## 2. Canonical binary rules (postcard profile)

| Rust shape | Encoding |
|---|---|
| `u16`, `u32`, `u64`, `usize` used as counters, lengths or ordinals | postcard unsigned varint, minimal length |
| `i64` (`Timestamp`) | postcard zigzag varint, minimal length |
| `i8`, `i16`, `i32`, `i128` | postcard zigzag varint, minimal length (ADR-1174) |
| `u128` | postcard unsigned varint, minimal length (ADR-1174) |
| `bool` | one byte, `0x00` or `0x01`; any other byte is `err:validate.decode_failed` |
| `Option<T>` | `0x00` for `None`; `0x01` followed by `T` for `Some` |
| `String`, `SmolStr`, names, tags, schema names | varint byte length, then UTF-8 bytes; the text must be NFC (§2.1) |
| `Vec<T>` | varint element count, then elements in order |
| `Vec<u8>` of a byte string (the `Blob` of `PropertyValue`, ADR-1272) | varint byte length, then the raw bytes; no per-byte encoding |
| struct | fields in declaration order, no names, no padding |
| enum | varint variant index (declaration order, from 0), then the payload of that variant |
| `OrdMap<K, V>` | varint entry count, then `(K, V)` pairs in strictly ascending `K` order |
| `OrdSet<K>` | varint element count, then elements in strictly ascending order |
| `f64` | 8 bytes, IEEE 754 binary64, little-endian, after normalizing `-0.0` to `+0.0` (§2.2) |
| `f32` | 4 bytes, IEEE 754 binary32, little-endian, after normalizing `-0.0` to `+0.0` (§2.2, the same rule as `f64`) (ADR-1174) |
| `char` | postcard unsigned varint of its Unicode scalar value (ADR-1174) |
| `[T; N]` | the `N` elements in order, each by its own row, with no count: the length is part of the type (ADR-1174) |
| `Id<T>` | 16 bytes, `raw` big-endian, fixed length (no varint) |
| `ReplicaId` | varint of the 63-bit value |
| `ContentHash` | 32 raw bytes |
| `SemanticKey`, `SemanticTag`, `SchemaId` | as `String` of their canonical text |

Ascending `K` order for ids is ascending `raw` order, which equals the lexicographic order of the
big-endian bytes; this is why ids are big-endian.

### 2.1 Text normalization

Every string field holds NFC text. The encoder never normalizes silently: the command that writes a
string normalizes it at ingestion (project-document.md §4 rejects non-NFC input with
`err:validate.invalid_name`), and the encoder asserts NFC. The decoder rejects non-NFC text with
`err:validate.non_canonical`.

### 2.2 Floats

- Encode: if `v == 0.0` the bit pattern written is `0x0000_0000_0000_0000`, which maps `-0.0` to `+0.0`;
  otherwise the IEEE bit pattern is written little-endian.
- NaN and both infinities are rejected by the encoder (`err:validate.non_finite`) and by the decoder.
- Subnormal values are encoded as their bit patterns; they are finite and legal.

The rows added by ADR-1174 (owner decision of 2026-12-12) are the signed and wide integers, `f32`, `char` and the fixed
array. Their worked bytes are in section 2.6.

### 2.3 The varint, the text, the byte string and the hash as definitions (WG-6764)

The architecture units state their canonical encodings by this table ("canonical encoding of serialization.md §2"): `canonical(kind)` of `incremental-computation.md` §1.1, `canonical(effect)` of `effects-jobs.md` §3.1. The block restates the four rows of §2 they use, bit for bit. `canon.varint(N)` is the postcard unsigned varint of the row "`u16`, `u32`, `u64`, `usize` used as counters, lengths or ordinals" with the minimal length: seven bits of `N` per byte, least significant group first, bit 7 set on every byte but the last (LEB128). `canon.str(S)` is the row "`String`, `SmolStr`, names": the varint of the byte length, then the UTF-8 bytes (the text is NFC, §2.1; every name an encoding here is ASCII). `canon.bytes(Bs)` is the row `Vec<T>` for `T = u8`: the varint of the element count, then the bytes. `canon.hash(H)` is the row `ContentHash`: its 32 raw bytes, with no count. An enum is the varint of its variant index, which for the enums of the architecture units is below 128 and so is one byte (`canon.varint` of the index). These are the only rows the blocks of `incremental-computation.md` §1.1 and `effects-jobs.md` §3.1 read; the rest of §2 is not restated here.

```noema canon.postcard
def canon.low7 :: int -> u8.
canon.low7(N) := N rem 128.

def canon.varint_go :: int -> array(u8) -> array(u8).
canon.varint_go(N, Acc) :=
    ( N < 128 -> array.concat(Acc, [N]) ; canon.varint_go(N / 128, array.concat(Acc, [canon.low7(N) + 128])) ).

def canon.varint :: int -> array(u8).
canon.varint(N) := canon.varint_go(N, array.empty()).

def canon.str_bytes :: str -> array(u8).
canon.str_bytes(S) := array.tabulate(str.byte_len(S), K, str.byte_at(S, K)).

def canon.str :: str -> array(u8).
canon.str(S) := array.concat(canon.varint(str.byte_len(S)), canon.str_bytes(S)).

def canon.bytes :: array(u8) -> array(u8).
canon.bytes(Bs) := array.concat(canon.varint(array.len(Bs)), Bs).

def canon.hash :: content_hash -> array(u8).
canon.hash(H) := case(H, [ ContentHash(B) => B ]).

def canon.times256 :: int -> int -> int.
canon.times256(Acc, _) := Acc * 256.

def canon.pow256 :: int -> int.
canon.pow256(K) := array.fold(canon.times256, 1, array.range(0, K)).

def canon.add :: int -> int -> int.
canon.add(A, B) := A + B.

def canon.le_int :: array(u8) -> int.
canon.le_int(Bs) := array.fold(canon.add, 0, array.tabulate(array.len(Bs), K, array.at(Bs, K) * canon.pow256(K))).
```

`canon.le_int(Bs)` is the integer whose little-endian bytes are `Bs`; it reads the bytes of a hash as the `u128::from_le_bytes` of `identity.md` §3.1 step 5 does. The worked examples are in `incremental-computation.md` §1.1.

### 2.4 The remaining rows as definitions (WG-6781)

The rows of §2 that the object and revision encodings read are restated as blocks, one per row, bit for bit. `canon.bool` is the `bool` row. `canon.zigzag` is the zigzag varint of an `i64`: a non-negative `N` is the varint of `2N`, a negative one the varint of `-2N - 1`. `canon.timestamp` is the `Timestamp` row; its range (`MIN_MS..=MAX_MS`, identity.md §5) is non-negative, so it is the varint of `2 * ms`. `canon.replica` is the `ReplicaId` row (the varint of the 63-bit value). `canon.id` is the `Id<T>` row: 16 bytes, the `raw` value big-endian, which is `Hi` then `Lo`, each eight bytes big-endian (`traceability/mechanical-forms.md` section 8). `canon.hash` (§2.3) is the `ContentHash` row, and an `ObjectRef<T>` is the `ContentHash` row of its `hash` field. An `Option<T>` row is written per element type (`canon.opt_id`, `canon.opt_hash`, `canon.opt_actor`); a `Vec<T>` or a set row is `canon.list` of the encoded elements, a map row is `canon.list` of the key then value pairs, taken in the key order of the kernel image (`mechanical-forms.md` section 8). A tuple is its members in order, as a struct is (§2, struct row). `canon.actor` is the `ActorId` row: `ActorId` is a validated `SmolStr`, so its text is the `String` row.

```noema canon.rows
def canon.bool :: bool -> array(u8).
canon.bool(B) := ( B -> [1] ; [0] ).

def canon.zigzag :: int -> array(u8).
canon.zigzag(N) := ( N >= 0 -> canon.varint(2 * N) ; canon.varint(0 - 2 * N - 1) ).

def canon.timestamp :: timestamp -> array(u8).
canon.timestamp(T) := case(T, [ Timestamp(N) => canon.zigzag(N) ]).

def canon.replica :: replica_id -> array(u8).
canon.replica(R) := canon.varint(replica_id.value(R)).

def canon.byte_of :: int -> u8.
canon.byte_of(N) := N rem 256.

def canon.be_u64 :: int -> array(u8).
canon.be_u64(N) := array.tabulate(8, K, canon.byte_of(N / canon.pow256(7 - K))).

def canon.id :: id(any) -> array(u8).
canon.id(X) := case(X, [ Id(Hi, Lo) => array.concat(canon.be_u64(Hi), canon.be_u64(Lo)) ]).

def canon.opt_id :: option(id(any)) -> array(u8).
canon.opt_id(O) := case(O, [ None() => [0], Some(X) => array.concat([1], canon.id(X)) ]).

def canon.opt_hash :: option(content_hash) -> array(u8).
canon.opt_hash(O) := case(O, [ None() => [0], Some(H) => array.concat([1], canon.hash(H)) ]).

def canon.actor :: actor_id -> array(u8).
canon.actor(A) := case(A, [ ActorId(S) => canon.str(S) ]).

def canon.opt_actor :: option(actor_id) -> array(u8).
canon.opt_actor(O) := case(O, [ None() => [0], Some(A) => array.concat([1], canon.actor(A)) ]).

def canon.cat :: array(u8) -> array(u8) -> array(u8).
canon.cat(A, B) := array.concat(A, B).

def canon.join :: array(array(u8)) -> array(u8).
canon.join(Parts) := array.fold(canon.cat, [], Parts).

def canon.list :: array(array(u8)) -> array(u8).
canon.list(Parts) := array.concat(canon.varint(array.len(Parts)), canon.join(Parts)).

def canon.tag :: int -> array(u8) -> array(u8).
canon.tag(Tag, Bytes) := array.concat(canon.varint(Tag), array.concat(canon.varint(array.len(Bytes)), Bytes)).

def canon.tag_when :: bool -> int -> array(u8) -> array(u8).
canon.tag_when(Present, Tag, Bytes) := ( Present -> canon.tag(Tag, Bytes) ; array.empty() ).
```

### 2.5 Derived encoders (WG-6781, ADR-1174)

The encoding of §2 depends only on the shape of a type, so the encoders are derived from the declarations and are not written per type.

- **Name.** `canon.encode.<T>` is the encoder of the type `T`, where `<T>` is the name of the type as the name of its type section
  or, for a type declared in a Rust block outside any section, the name of the Rust declaration. `canon.encode.<T>(X)` is
  the encoding of the value `X` of type `T` by the rows of §2 applied to the shape of `T`:
  - a struct: the encodings of its fields in declaration order, with no names, no count and no padding;
  - an enum: the varint of the variant index (declaration order, from 0, §3), then the encodings of the payload fields of
    that variant in order;
  - `Vec<T>` and a set: `canon.list` of the encoded elements (the element count, then the elements; a set in ascending key order);
  - `[T; N]`: the `N` encoded elements in order, with no count (`canon.join`, ADR-1174);
  - `OrdMap<K, V>`: `canon.list` of the pairs `(K, V)`, each the join of the encoding of the key and of the value, in
    ascending key order;
  - `Option<T>`: the varint `0` for `None`, or the varint `1` followed by the encoding of the value (the enum rule, which
    gives the row of §2);
  - a tuple: its members in order, as a struct is;
  - a primitive field: the row block of §2.3, §2.4 and the blocks below that states it (`canon.str` for `String`, `canon.bool`
    for `bool`, `canon.varint` for `u16`, `u32`, `u64`, `u128`, `canon.zigzag` for `i8`, `i16`, `i32`, `i64`,
    `i128`, one byte `[X]` for `u8`, `canon.bytes` for a byte sequence, `canon.f32` for `f32`, `canon.f64` for `f64`, `canon.char`
    for `char`, nothing for `()`), and the row block of an id or a hash for `Id`, `ContentHash`, `ReplicaId`, `Timestamp` and
    `ActorId` (`canon.id`, `canon.hash`, `canon.replica`, `canon.timestamp`, `canon.actor`).
    A field of any other declared type `U` is `canon.encode.<U>` of that field.
  - **Instances of a generic type (ADR-1174).** A generic type `G<A1, ..., An>` has no encoder of its declaration. Each
    instantiation a field uses has one encoder, `canon.encode.G.<a1>_..._<an>`, derived from the declaration with its type
    parameters replaced by the arguments. An argument is named by its type and its shape: a primitive by its name (`f32`),
    a declared type by its name, `Vec<T>` by `Vec_<T>`, `[T; N]` by `Arr_<T>` (so `Curve<f32>` is `canon.encode.Curve.f32`,
    `Gen<[u8; 2]>` is `canon.encode.Gen.Arr_u8`, and `Gen<Vec<u8>>` is `canon.encode.Gen.Vec_u8`), `Option<T>` by `Option_<T>`,
    and an argument that is itself an instance by its name with its arguments in the same form. The encoder of an instance is
    placed in the file of the type that declares `G`. A type with a field `c: Curve<f32>` calls `canon.encode.Curve.f32` on it.
- **Primitive blocks.** The derivation calls the named blocks of §2.3, §2.4 and the following ones. `canon.f64` is the `f64`
  row of §2.2: the value `-0.0` gives the bits of `+0.0`, and every other finite value gives its IEEE 754 bit pattern as eight
  bytes, little-endian. `canon.f32` is the `f32` row: the same rule with four bytes. `canon.char` is the `char` row. The argument
  is finite (REQ-DATA-025); the encoder does not reject it, so the finiteness check is the caller's, as §2.2 requires.

```noema canon.f64
def canon.le_u64 :: int -> array(u8).
canon.le_u64(N) := array.tabulate(8, K, canon.byte_of(N / canon.pow256(K))).

def canon.f64 :: f64 -> array(u8).
canon.f64(X) := ( X == 0.0 -> canon.le_u64(0) ; canon.le_u64(f64.bits(X)) ).
```

```noema canon.rows_1174
def canon.le_u32 :: int -> array(u8).
canon.le_u32(N) := array.tabulate(4, K, canon.byte_of(N / canon.pow256(K))).

def canon.f32 :: f32 -> array(u8).
canon.f32(X) := ( f32.bits(X) == 2147483648 -> canon.le_u32(0) ; canon.le_u32(f32.bits(X)) ).

def canon.char :: char -> array(u8).
canon.char(C) := canon.varint(char.scalar(C)).
```

`canon.f32` writes the bits of `f32.bits(X)`; the sign-only pattern `0x8000_0000` (`-0.0`) is the bit pattern that `canon.f64` maps to `+0.0`, so the two rules agree on every finite value.

- **Derived for every type.** The translator emits `canon.encode.<T>` for every declared type that has no type parameter. A block named `canon.encode.<T>`
  in the specification overrides the derivation of that type. Such a block is written only where the derivation would be wrong.
  Two rows of §2 need one:
  - `ContentHash` is `[u8; 32]`, whose 32 bytes carry no count; the derivation of `[T; N]` (§2.5) gives the same bytes, and the
    override is kept as the row's statement;
  - `SchemaId` is `<name>@<version>` in text (components.md §5), whereas its fields `name` and `version` would derive to the
    name and then the varint of the version; the row is the text of both, as one `String`.

```noema canon.encode.overrides
def canon.encode.ContentHash :: content_hash -> array(u8).
canon.encode.ContentHash(H) := canon.hash(H).

def canon.encode.SchemaId :: schema_id -> array(u8).
canon.encode.SchemaId(S) := case(S, [ SchemaId(N, V) => canon.str(str.concat(N, str.concat("@", u32.to_text(V)))) ]).
```

- **Derived as stated.** `ReplicaId` (one `u64`), `Timestamp` (one `i64`), `ActorId`, `SemanticKey` and `SemanticTag` (one
  `String` each, with a private field) derive to the bytes of their rows, so they need no override. The
  §3.2 layer flags are nine `bool` fields in the order of the table, so `canon.encode.LayerFlags` is the derivation and
  needs no override either. `NormalisedContentHash(pub [u8; 32])` and the other fixed arrays derive as §2.5 states.
- **Holes.** A derived encoder is one hole, with the reason named, where §2 does not state the bytes or the translator
  cannot read the shape: `spec.canon-discriminant-not-position` (an enum with explicit discriminants, whose §4 encoding is the discriminant, not the
  position), `spec.canon-sealed-body` (a body with hidden fields or a body that is only a comment, whose bytes the specification does not state),
  and `tr.canon-type-not-translated:<T>`. The derivation of a field of a primitive with no row is never a hole
  now: `i8`, `i16`, `i32`, `i128`, `u128`, `f32`, `char` have rows (§2, §2.6). The rows that the translator cannot translate are
  holes of the blocks that state them, not of the types that use them: `canon.char` (`tr.no-kernel-mapping:char.scalar`). `f32.bits` is
  the kernel's binary32 bit cast (`fToBits` at width `f32`, a `u32`). An instance whose type is a hole, or whose declaration has a
  hole reason, is a hole at the instance; a field that calls an instance is not a hole of its owner.
- **Uninhabited enums.** An enum with no variant (`ValidateCommand`, the payload of a query-only namespace) has no value, so its
  encoder is never applied: the derivation is the named failure `unreachable("canon.uninhabited")` (`traceability/mechanical-forms.md` §2),
  not a hole, and the `Command` encoder that dispatches to it stays whole.
- **Object bodies.** The Project body (kind 2) and the Document body (kind 3) of §4.1 are not the derived encoders of `Project`
  and `Document`: a body omits `documents` and holds `sprites` by reference, and the kind-3 body holds the derived `outgoing` set.
  Their encodings are stated where the object is written (`persistence/commands-project-document.md`).

### 2.6 Worked examples of the rows of ADR-1174

Each row gives the value, its type and its bytes in the canonical encoding of section 2. The check of `translate.py selftest`
(`worked_bytes.py`) recomputes every row from the rules of this section and compares it with the bytes written here.

| Type | Value | Bytes |
|---|---|---|
| `i32` | `-1` | `01` |
| `i32` | `1` | `02` |
| `i16` | `-64` | `7F` |
| `i16` | `64` | `80 01` |
| `u128` | `300` | `AC 02` |
| `f32` | `1.0` | `00 00 80 3F` |
| `f32` | `-0.0` | `00 00 00 00` |
| `char` | `'A'` | `41` |
| `char` | `U+20AC` | `AC 41` |
| `[u8; 3]` | `[1, 2, 3]` | `01 02 03` |

### REQ-DATA-023 — Canonical encoding is unique and round-trips

- **Statement:** Every domain value has exactly one canonical binary encoding under §2 to §5. Decoding a canonical encoding gives an equal value, and re-encoding that value gives the original bytes. Non-canonical encodings are rejected, never normalized.
- **Priority:** must

#### AC-DATA-023.1 — Round trip and uniqueness

- **Criterion:** For 100,000 random values of each top-level type (`ProjectState` subtrees, `Document`, `Asset`, `Component`, `Provenance`, `DerivationKey`), `decode(encode(v)) == v` and `encode(decode(encode(v))) == encode(v)`, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [random_values(100000, project_state_subtree), random_values(100000, document), random_values(100000, asset), random_values(100000, component), random_values(100000, provenance), random_values(100000, derivation_key)].
forward := [canon.encode].
backward := [canon.decode].
expect := [canon.decode(canon.encode(given)) == given, canon.encode(canon.decode(canon.encode(given))) == canon.encode(given)].
```

#### AC-DATA-023.2 — Non-canonical rejection

- **Criterion:** For 100,000 mutations of canonical bytes that produce an overlong varint, a non-minimal length, a `bool` byte other than `0x00` or `0x01`, an unsorted map, a duplicate set element, a non-NFC string, or trailing bytes, the decoder returns `Err(err:validate.non_canonical)` or `Err(err:validate.decode_failed)` in 100% of cases and never returns `Ok`.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(B, mutated_canonical_bytes, holds(canon.decode(B) == Err("validate.non_canonical") or canon.decode(B) == Err("validate.decode_failed"))).
evidence := sampled(gen.MutatedCanonicalBytes, 100000).
```

#### AC-DATA-023.3 — Layer flags are all encoded

- **Criterion:** For all 512 combinations of the nine `LayerFlags` fields, the encoding of a `Layer` carries the nine bytes of §3.2 in the stated order and decodes to an equal value, so `movement_locked` and `derived` survive; a JSON `LayerFlags` object without `movement_locked` and `derived` decodes with both `false`, and one without `visible` is rejected, in 100% of cases.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(F, layer_flags,
        holds(canon.decode_layer_flags(canon.encode_layer_flags(F)) == F
              and array.len(canon.encode_layer_flags(F)) == 9
              and canon.encode_layer_flags(F) == layer.flag_bytes_in_order(F)))
    & all(J, layer_flags_json_without_movement_locked_and_derived,
        holds(json.decode_layer_flags(J) == Ok(layer.flags_with_defaults(J, false, false))))
    & all(J, layer_flags_json_without_visible,
        holds(json.decode_layer_flags(J) == Err("validate.decode_failed"))).
evidence := [exhaustive, universal, universal].
```

### REQ-DATA-025 — Floats never enter domain state as NaN or infinity

- **Statement:** Every `f64` in domain state is finite. Encoders, decoders, command ingestion and every owner's constructors reject NaN and infinities, and `-0.0` is stored as `+0.0`.
- **Priority:** must

#### AC-DATA-025.1 — Rejection

- **Criterion:** For each of 1,000,000 generated `f64` bit patterns (including all NaN payloads, both infinities, `-0.0`, `+0.0`, `f64::MIN_POSITIVE`, subnormals and random patterns), the encoder accepts exactly the finite values, emits `+0.0` for `-0.0`, and rejects the rest with `err:validate.non_finite`: 100% classification accuracy.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X, f64,
        holds(canon.encode_f64(X) == (f64.finite(X) -> Ok(canon.f64(f64.canonical_zero(X))) ; Err("validate.non_finite")))).
evidence := sampled(gen.F64Bits, 1000000).
```

## 3. Enum tagging and variant order

- Enum variants are encoded by index (§2). The index is the variant's position in its Rust declaration.
- Reordering variants, inserting a variant before an existing one, or removing one is a major schema
  change. Appending a variant at the end of an enum is a minor change (§5).
- `Component` and `ComponentKey` declaration orders are fixed by `components.md` §1.
- Every enum in this specification follows the same rule.

### 3.1 Component index

The canonical variant index of `Component` is: Geometry 0, Surface 1, MaterialRef 2, Skeleton 3,
Skin 4, Sockets 5, Colliders 6, PhysicsBody 7, Constraints 8, AnimationBinding 9, RenderLayer 10,
ExportMeta 11, Semantic 12, Provenance 13, Extension 14, PhysicsDefaults 15, Modifiers 16, SpriteMesh 17, Slots 18. `ComponentKey` uses the same indices.

### 3.2 Layer flags in the project encoding (DEF-DATA-R7-792)

`Layer` is ASE's type (`editor/pixel-editor/structure/types.md`) and is held inside `Sprite`; its flags are the struct `type:LayerFlags`.
Under the struct rule of §2 each field is one `bool` byte (`0x00` or `0x01`) in declaration order, so `LayerFlags` encodes as
exactly nine bytes, and the canonical encoding of every `Layer` carries all nine fields:

| Position | Field | Notes |
|---|---|---|
| 0 | `visible` | |
| 1 | `locked` | inverse of the file's Editable bit |
| 2 | `movement_locked` | the file's lock-movement bit (`formats/ase-chunks.md` §3) |
| 3 | `background` | |
| 4 | `reference` | |
| 5 | `prefer_linked_cels` | |
| 6 | `continuous` | |
| 7 | `collapsed` | |
| 8 | `derived` | not a file bit: the derived layer of ASE `selection/derived-layers.md` §2; it is stored so that the model round trips |

- **Default for old data.** The schema 1.0 rules contain all nine fields from the first release, so a binary object of schema 1.0
  never lacks one. A sprite that a migration (PER) reads from a schema without `movement_locked` or without `derived` gets `false` for the missing
  field; the migration writes the current encoding. In JSON (§6) an object of `LayerFlags` in which `movement_locked` or `derived` is
  absent decodes with `false`; this default applies only to these two fields, every other missing field is an error, and
  unknown fields remain an error.
- **Round trip.** `decode(encode(layer)) == layer` for every combination of the nine flags, and importing an `.pixel-editor` file and
  exporting it keeps `movement_locked` (AC-ASE-601.4); `derived` is never written to a file.

## 4. Object envelope and content hashes

### type:ObjectKind — Kind of one stored object

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u16)]
pub enum ObjectKind {
    /// Per-project root: project metadata and document list. Field layout owned by PER; DATA fixes its encoding rules.
    ProjectRoot = 1,
    /// One `Project` value in its stored form: every field except `documents` (§4.1; ADR-0216).
    Project = 2,
    /// One `Document` value in its stored form: every field, with every `Asset` embedded (§4.1; ADR-0211, ADR-0216).
    Document = 3,
    // 4 is reserved and never assigned (ADR-0211; it was the removed `Asset` object kind).
}
```

The object-kind registry is complete as follows (`prefixes.md` is the registry for ids; this table is the registry for
object kinds). A value encoded under an unregistered kind is `err:validate.decode_failed`.

| Kind | Name | Body | Owner |
|---|---|---|---|
| 1 | `ProjectRoot` | the PER registry of §3 of `persistence/object-model.md` | PER |
| 2 | `Project` | the `Project` value without `documents` (§4.1) | DATA type, PER stored form |
| 3 | `Document` | the PER stored form S3 of the `Document`: every field, with every `Asset` embedded and `sprites` held by reference (§4.1) | DATA type, PER stored form (ADR-0211, ADR-0216) |
| 4 | reserved | none: never assigned (ADR-0211, ADR-0216); an envelope of kind 4 is refused as an unregistered kind | none |
| 5 to 15 | reserved for DATA | not yet assigned | DATA |
| 16 | `Revision` | `Revision` (`persistence/revisions-branches.md` §2) | PER |
| 17 | `Checkpoint` | `CheckpointBody` | PER |
| 18 | `PixelTile` | the RAS tile payload (S7) | PER stored form, RAS payload |
| 19 | `DerivedArtifact` | `DerivedArtifactBody` | PER |
| 20 | `Sprite` | `StoredSprite` (S5) | PER stored form, ASE type |
| 21 | `MigrationMap` | `MigrationMap` (`persistence/migration.md` §2.1) | PER |
| 22 | `CelBuffer` | `StoredPixelBuffer` (S6), the stored form of one cel pixel buffer, referenced by hash from its sprite | PER stored form, RAS type (rulings-r1 R9.2, ADR-0872) |
| 23 to 65535 | reserved for registration by other owners of object bodies | none yet | the registering owner |

Kinds 16 to 22 are registered by PER (`persistence/object-model.md` §4.1; DATA confirms the numbers, CI-PER-03,
ADR-0216 item 5).

Kind 22 decodes as `StoredPixelBuffer`, whose `width` and `height` (ADR-1171, decision D2) are read with the buffer. A decoded
buffer one of whose tiles holds a non-empty pixel outside `0 .. width` by `0 .. height` is rejected with `err:validate.non_canonical`
(`raster/pixel-buffer.md` section 8.6, ADR-1171 decision D6).

### 4.1 Stored forms of Project and Document (ADR-0216)

- **Kind 2, `Project` body.** The `Project` value with `documents` removed. Its fields, in declaration order, are `id`,
  `name`, `libraries`, `art_direction`, `export_profiles` and `created_at`. The documents of a project are kind-3
  objects, listed by hash in PER's `ProjectRoot` (`persistence/object-model.md` §3, rule S1). A project object never
  contains a document.
- **Kind 3, `Document` body.** The complete `Document` value in declaration order, with every `Asset` of `assets`
  embedded in canonical form (ADR-0211). There is no separate kind for an asset, so an edit to one asset re-encodes the
  whole document object. `sprites` are not embedded (rulings-r1 R9.2, which decides ADR-0216 §3): the kind-3 body holds
  `sprites` as `OrdMap<Id<Sprite>, ObjectRef<Sprite>>`, the type of PER's stored form S3 (`persistence/object-model.md` §3).
  `ObjectRef<Sprite>` is a typed reference whose only encoded field is `hash: ContentHash`, the content hash of that sprite's
  kind-20 object (`StoredSprite`, PER `persistence/object-model.md` §4.1); the type parameter is a compile-time marker and adds no
  bytes, so the canonical bytes of each value are the 32 bytes of its `ContentHash`. Each sprite is its own content-addressed object, and the
  cel pixel buffers are separate blobs referenced by hash from the sprite object. Unchanged sprites are therefore shared
  between revisions and branches, and an edit rewrites only the changed blobs, the sprite object and the document body.
  The logical `Document` value of §2 still holds `Sprite` values; only the stored body references them.
- **Kind 3, `outgoing` field.** The kind-3 body is the PER stored form S3 (`persistence/object-model.md` §3 and §3.1) and so
  carries one field that the logical `Document` of §2 does not have: the derived `outgoing: OrdSet<Id<Document>>`, the set of
  other documents the content names. It is part of the body. Its place in the field order is last: the body encodes the `Document`
  fields in the declaration order of `project-document.md` §2 (`id`, `kind`, `assets`, `sprites` as `ObjectRef<Sprite>` values,
  `generators`, `scenes`, `clips`, `render_bindings`, `overrides`, `conflicts`, `art_direction`, `export_profiles`, `metadata`) and
  then `outgoing`. It is encoded as an `OrdSet<Id<Document>>` under §2 (a length prefix, then the ids in ascending order).
  Its value is defined as follows (DEF-DATA-R7-120, ADR-0220): `outgoing(D)` is the set of documents `H(a) ≠ D`, where `a` ranges over
  the assets and scenes named by the rows R17, R21, R33 and R35 in the content of `D`, and `H(a)` is the document that holds `a`,
  found through the `AssetLocator` of the project (project-document.md §1.3). An `AssetRef` names its asset by id only (ENV
  `AssetRef { project, asset }`), so the holder is not a function of the document value alone: `outgoing` is a function of the
  document and the project's locator. The stored set is written by the writer at the same revision as the project root. It changes
  only when the content of `D` changes, because an asset cannot move between documents and cannot be deleted while a row R17, R21,
  R33 or R35 names it (commands-asset.md). The decoder reads the field without recomputing it. PER refuses a project whose stored
  set differs from the derived set on open (`err:store.corrupt`, INV-DATA-033). The conformance vector of the kind-3 body (TEST-DATA-043)
  includes a document with a non-empty `outgoing`.
- Both bodies use the rules of §2 and §3 with no additional encoding. Each body has a conformance vector (TEST-DATA-043).

### 4.3 Tagged fields of a stored record (ADR-1562, closes OQ-int-A2)

A stored record that ADR-1507 and its successors extend (`Project`, `Libraries`, `Document`, `Sprite`) is the join of its **fixed fields**,
in declaration order, and then its **tagged fields**. One rule, defined once here:

1. A tagged field is `varint(tag)`, then `varint(n)` with `n` the byte length of its value, then the `n` canonical bytes of the value
   (the encoding of its type under §2). `canon.tag(Tag, Bytes)` is that row.
2. A tagged field that is absent is not written. A table is absent when it is empty, an optional field when it is `None`, and
   `Project.export_naming` when it equals `naming_convention.identity`. A record with no tagged field present therefore ends after its fixed
   fields, byte for byte as a record of schema 1.0 did.
3. Tagged fields are written in strictly ascending tag order.
4. A reader decodes the fixed fields, then reads tagged fields until the body ends. It **skips** a tag it does not know, by its length, and
   keeps no value for it (a view-mode reader, `persistence/evolution.md` §2 rule 2, reports it as opaque). It refuses a tag that is equal to the
   previous tag with `err:validate.tag_duplicate` and a tag below the previous tag with `err:validate.tag_out_of_order`. A length that runs past
   the end of the body is `err:validate.decode_failed`.
5. A tag number belongs to one field of one record for ever: it is never reused, and a retired field keeps its number (`persistence/evolution.md` §2 rule 5).
   A new optional field takes the next unused number and is a minor schema change.

The tag registry (every other field of these records is fixed):

| Record | Tag | Field |
|---|---|---|
| `Project` | 1 to 10 | `fx_presets`, `bitmap_fonts`, `reference_boards`, `dither_tiles`, `hw_profiles`, `library_catalog`, `export_pipelines`, `export_naming`, `atlas_sets`, `engine_sync_targets` |
| `Libraries` | 1 to 4 | `audio`, `easings`, `camera_presets`, `lighting_presets` |
| `Document` | 1 to 5 | `timelapses`, `catalog`, `asset_lineages`, `external_links`, `tile_kits` |
| `Sprite` | 1 to 8 | `fx`, `hardware`, `cycles`, `palette_policy`, `material_groups`, `bake_links`, `directional_sets`, `render_references` |

The `Libraries` fixed fields are `palettes`, `materials`, `brushes`, `generators`, `colour_ramps`, `patterns`, `fonts` (`libraries.body`).

#### REQ-DATA-038 — Tagged fields round-trip, skip and refuse by name

- **Statement:** A tagged field is written only when present, in ascending tag order; a reader skips unknown tags and refuses duplicate and out-of-order tags by name; decoding then encoding a record with only known tags returns the same bytes.
- **Priority:** must

#### AC-DATA-038.1 — Round trip and absence

- **Criterion:** For 10,000 generated `Project`, `Libraries`, `Document` and `Sprite` values, decoding the encoding returns the value, the encoding of a value whose optional fields are all empty or `None` is the fixed fields alone, and each tag is present exactly when its field is non-empty.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, tagged_record_case,
        holds(data.decode_record(data.encode_record(V)) == V)
        & holds(data.tags_present(data.encode_record(V)) == data.non_empty_tags(V))).
evidence := sampled(gen.TaggedRecordCase, 10000).
```

#### AC-DATA-038.2 — Unknown tags are skipped

- **Criterion:** For 10,000 generated records with one extra tagged field of an unregistered tag appended in ascending position, decoding returns the record without the extra field and without error.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, unknown_tag_case,
        holds(data.decode_record(data.with_unknown_tag(V)) == data.record_of(V))).
evidence := sampled(gen.UnknownTagCase, 10000).
```

#### AC-DATA-038.3 — Duplicate and out-of-order tags are refused

- **Criterion:** For 10,000 generated bodies whose tagged fields repeat a tag or descend, decoding returns `err:validate.tag_duplicate` for a repeated tag and `err:validate.tag_out_of_order` for a descending one, in 100 % of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, bad_tag_order_case,
        holds(data.decode_outcome(B) == data.expected_tag_error(B))).
evidence := sampled(gen.BadTagOrderCase, 10000).
```

### type:ObjectHeader — Fixed header of every stored object

- **Owner:** DATA

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ObjectHeader {
    pub magic: [u8; 4],          // b"EIDO"
    pub kind: ObjectKind,
    pub schema: SchemaVersion,   // identity.md §5: the smallest (major, minor) whose rules contain every variant used
}
```

### type:ObjectEnvelope — Header and body of one object

- **Owner:** DATA

```rust
pub struct ObjectEnvelope {
    pub header: ObjectHeader,
    /// Canonical bytes of the value under the rules of §2 to §3.
    pub body: Vec<u8>,
}
```

- The encoded object is `postcard(header) || postcard(value)`. The header is encoded with the §2 rules:
  `magic` as four raw bytes, `kind` as a varint of its discriminant, `schema.major` and `schema.minor` as varints.
- `ContentHash(object) = BLAKE3-256(encoded object bytes)`, the hash of the full bytes including the header.
- Encoding is deterministic: the same value and the same schema produce the same bytes on every platform
  (§7).

### 4.2 Object bytes and the content hash as definitions (WG-6781)

The envelope of §4 is `postcard(header) || value`: the header of §4 (`magic` as four raw bytes, `kind` as the varint of its
discriminant, `schema.major` and `schema.minor` as varints), then the canonical bytes of the value. `ContentHash` is `BLAKE3-256` of
those bytes (`std.hash.blake3`, plain hash, not derive-key mode). The kind numbers are the discriminants of §4 and of the registry
table: 1 `ProjectRoot`, 2 `Project`, 3 `Document`, 16 `Revision`. The writer sets the schema to `CURRENT_SCHEMA` (identity.md §5,
1.1, which adds the tagged fields of §4.3).

```noema object.envelope
def object.magic :: array(u8).
object.magic := [69, 73, 68, 79].

def object.current_schema :: schema_version.
object.current_schema := SchemaVersion(1, 1).

def object.header :: int -> array(u8).
object.header(KindCode) :=
    case(object.current_schema,
         [ SchemaVersion(Major, Minor) =>
             array.concat(object.magic,
                 array.concat(canon.varint(KindCode),
                     array.concat(canon.varint(Major), canon.varint(Minor)))) ]).

def object.bytes :: int -> array(u8) -> array(u8).
object.bytes(KindCode, Body) := array.concat(object.header(KindCode), Body).

def hash_object :: array(u8) -> content_hash.
hash_object(Bytes) := ContentHash(std.hash.blake3(Bytes)).
```

The kind-2 body of §4.1 is the `Project` value without `documents`, in the order of the fields `id`, `name`, `libraries`,
`art_direction`, `export_profiles`, `created_at`. The tables added by WG-6849 follow the fixed fields as tagged fields (§4.3, ADR-1562). Its bytes are the rows of those fields: `export_profiles` is `OrdMap<Id, ExportProfile>`,
so it is the list of its pairs in ascending key order, each pair the join of the id row and the derived encoder of the value.
The object is the envelope of kind 2 over that body, and `project_scope.hash` is the content hash of that object (`ProjectScope`
changes are the Project object hashes, `persistence/revisions-branches.md` section 2).

```noema object.project
def object.project_body :: project -> array(u8).
object.project_body(P) :=
    case(P, [ Project(Pid, Name, _, Libs, Art, Exports, Created, Presets, Fonts, Boards, Dithers, HwProfiles, Catalog, Pipelines, Naming, Atlases, Syncs) =>
        canon.join([canon.id(Pid), canon.encode.ProjectName(Name), libraries.body(Libs), canon.encode.ArtDirection(Art),
                    canon.list(array.tabulate(map.size(Exports), K,
                        canon.join([canon.id(array.at(map.keys(Exports), K)),
                                    canon.encode.ExportProfile(array.at(map.values(Exports), K))]))),
                    canon.timestamp(Created),
                    canon.tag_when(map.size(Presets) > 0, 1,
                canon.list(array.tabulate(map.size(Presets), K,
                    canon.join([ canon.encode.FxPresetId(array.at(map.keys(Presets), K)), canon.encode.FxPreset(array.at(map.values(Presets), K)) ])))),
                    canon.tag_when(map.size(Fonts) > 0, 2,
                canon.list(array.tabulate(map.size(Fonts), K,
                    canon.join([ canon.encode.BitmapFontId(array.at(map.keys(Fonts), K)), canon.encode.BitmapFont(array.at(map.values(Fonts), K)) ])))),
                    canon.tag_when(map.size(Boards) > 0, 3,
                canon.list(array.tabulate(map.size(Boards), K,
                    canon.join([ canon.encode.RefBoardId(array.at(map.keys(Boards), K)), canon.encode.RefBoard(array.at(map.values(Boards), K)) ])))),
                    canon.tag_when(map.size(Dithers) > 0, 4,
                canon.list(array.tabulate(map.size(Dithers), K,
                    canon.join([ canon.encode.DitherTileId(array.at(map.keys(Dithers), K)), canon.encode.DitherTile(array.at(map.values(Dithers), K)) ])))),
                    canon.tag_when(map.size(HwProfiles) > 0, 5,
                canon.list(array.tabulate(map.size(HwProfiles), K,
                    canon.join([ canon.encode.HwProfileId(array.at(map.keys(HwProfiles), K)), canon.encode.HardwareProfile(array.at(map.values(HwProfiles), K)) ])))),
                    canon.tag_when(map.size(Catalog) > 0, 6,
                canon.list(array.tabulate(map.size(Catalog), K,
                    canon.join([ canon.encode.LibraryRef(array.at(map.keys(Catalog), K)), canon.encode.CatalogInfo(array.at(map.values(Catalog), K)) ])))),
                    canon.tag_when(map.size(Pipelines) > 0, 7,
                canon.list(array.tabulate(map.size(Pipelines), K,
                    canon.join([ canon.id(array.at(map.keys(Pipelines), K)), canon.encode.ExportPipeline(array.at(map.values(Pipelines), K)) ])))),
                    canon.tag_when(Naming \== naming_convention.identity, 8, canon.encode.NamingConvention(Naming)),
                    canon.tag_when(map.size(Atlases) > 0, 9,
                canon.list(array.tabulate(map.size(Atlases), K,
                    canon.join([ canon.id(array.at(map.keys(Atlases), K)), canon.encode.AtlasSet(array.at(map.values(Atlases), K)) ])))),
                    canon.tag_when(map.size(Syncs) > 0, 10,
                canon.list(array.tabulate(map.size(Syncs), K,
                    canon.join([ canon.id(array.at(map.keys(Syncs), K)), canon.encode.SyncTarget(array.at(map.values(Syncs), K)) ])))) ]) ]).

def libraries.body :: libraries -> array(u8).
libraries.body(Li) :=
    case(Li, [ Libraries(Pal, Mat, Bru, Gen, Ramps, Pats, Audio, Easings, Cams, Lights, Fonts) =>
        canon.join([ canon.list(array.tabulate(map.size(Pal), K, canon.join([ canon.id(array.at(map.keys(Pal), K)), canon.encode.LibraryPalette(array.at(map.values(Pal), K)) ]))),
            canon.list(array.tabulate(map.size(Mat), K, canon.join([ canon.id(array.at(map.keys(Mat), K)), canon.encode.Material(array.at(map.values(Mat), K)) ]))),
            canon.list(array.tabulate(map.size(Bru), K, canon.join([ canon.id(array.at(map.keys(Bru), K)), canon.encode.Brush(array.at(map.values(Bru), K)) ]))),
            canon.list(array.tabulate(map.size(Gen), K, canon.join([ canon.id(array.at(map.keys(Gen), K)), canon.encode.Generator(array.at(map.values(Gen), K)) ]))),
            canon.list(array.tabulate(map.size(Ramps), K, canon.join([ canon.id(array.at(map.keys(Ramps), K)), canon.encode.ColorRamp(array.at(map.values(Ramps), K)) ]))),
            canon.list(array.tabulate(map.size(Pats), K, canon.join([ canon.id(array.at(map.keys(Pats), K)), canon.encode.Pattern(array.at(map.values(Pats), K)) ]))),
            canon.list(array.tabulate(map.size(Fonts), K, canon.join([ canon.hash(array.at(map.keys(Fonts), K)), canon.encode.EmbeddedFont(array.at(map.values(Fonts), K)) ]))),
            canon.tag_when(map.size(Audio) > 0, 1,
                canon.list(array.tabulate(map.size(Audio), K,
                    canon.join([ canon.id(array.at(map.keys(Audio), K)), canon.encode.AudioAsset(array.at(map.values(Audio), K)) ])))),
            canon.tag_when(map.size(Easings) > 0, 2,
                canon.list(array.tabulate(map.size(Easings), K,
                    canon.join([ canon.encode.EasingName(array.at(map.keys(Easings), K)), canon.encode.CubicEasing(array.at(map.values(Easings), K)) ])))),
            canon.tag_when(map.size(Cams) > 0, 3,
                canon.list(array.tabulate(map.size(Cams), K,
                    canon.join([ canon.id(array.at(map.keys(Cams), K)), canon.encode.CameraPreset(array.at(map.values(Cams), K)) ])))),
            canon.tag_when(map.size(Lights) > 0, 4,
                canon.list(array.tabulate(map.size(Lights), K,
                    canon.join([ canon.id(array.at(map.keys(Lights), K)), canon.encode.LightingPreset(array.at(map.values(Lights), K)) ])))) ]) ]).

def project_scope.hash :: project -> content_hash.
project_scope.hash(P) := hash_object(object.bytes(2, object.project_body(P))).
```

## 5. Schema versioning and the gate

`CURRENT_SCHEMA` is defined in `identity.md` §5 (major 1, minor 1: minor 1 adds the tagged fields of §4.3).

| Change | Required version change |
|---|---|
| Field added, removed, renamed or reordered in a struct | major |
| Variant inserted, removed or reordered in an enum | major |
| Variant appended to an enum | minor |
| Tagged field added to a record (§4.3) | minor |
| Semantic vocabulary member added (components.md §5.1) | minor |
| Change of any encoding rule in §2 to §4 | major |

Gate rules for an object with header `(major, minor)` read by a build whose schema is `CURRENT_SCHEMA`:

1. `magic` or `kind` is not recognized: `err:validate.decode_failed`.
2. `major < CURRENT.major`: decode through the migration chain for that major. PER owns the migrations;
   DATA guarantees each migration input decodes under its own major's rules.
3. `major > CURRENT.major`: `err:validate.schema_too_new`.
4. `major == CURRENT.major` and `minor > CURRENT.minor`: `err:validate.schema_too_new`.
5. Otherwise decode with the current rules.

A writer always sets the header to `CURRENT_SCHEMA`. An object written by an older build (an older minor of the same major) is
therefore readable by a newer build without migration: a record of minor 0 has no tagged field, which reads as every optional table
empty.

### REQ-DATA-026 — Schema versions gate every decode

- **Statement:** Every encoded object carries its schema version, and decoding follows §5 exactly: older majors migrate, newer majors and newer minors are refused, and no object is decoded under the wrong rules.
- **Priority:** must

#### AC-DATA-026.1 — Gate behaviour

- **Criterion:** For 10,000 generated objects with headers spanning major 0 to 3 and minor 0 to 3, the decoder's outcome matches rules 1 to 5 of §5 in 100% of cases, with major-0 objects routed to the migration chain.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, schema_header_object,
        holds(0 =< object.major(O) and object.major(O) =< 3 and 0 =< object.minor(O) and object.minor(O) =< 3)
        => holds(object.gate_outcome(O) == ((\+ object.magic_and_kind_known(O)) -> Err("validate.decode_failed")
             ; ((object.major(O) < 1) -> Migrate()
             ; ((object.major(O) > 1) -> Err("validate.schema_too_new")
             ; ((object.minor(O) > 1) -> Err("validate.schema_too_new") ; Decoded())))))).
evidence := sampled(gen.SchemaHeaderObject, 10000).
```

#### AC-DATA-026.2 — Writer schema

- **Criterion:** For 10,000 generated values, the header written is `CURRENT_SCHEMA` in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, encodable_value, holds(object.written_schema(V) == object.current_schema)).
evidence := sampled(gen.EncodableValue, 10000).
```

## 6. JSON form (MCP, CLI, SDK)

| Shape | JSON |
|---|---|
| struct | object with the Rust field names in `snake_case` |
| unit enum variant | string, variant name in `snake_case` (`"authored"`) |
| enum variant with payload | one-key object: `{ "generated": { ... } }` |
| `Id<T>` | text form string (identity.md §2), e.g. `"nod_01HV..."` |
| `ReplicaId`, `u64` counters | a JSON number when the value is at most `2^53 - 1`; otherwise a decimal string (ADR-0212; identity.md §4 uses this rule for `ReplicaId`). Test vectors: `1` is `1`; `9007199254740992` is `"9007199254740992"` |
| `Timestamp` | integer milliseconds |
| `f64` | JSON number, shortest round-trip representation; `-0.0` written as `0`; non-finite rejected |
| `ContentHash` | 64 lowercase hexadecimal characters |
| `OrdMap<K, V>` | array of `{ "key": K, "value": V }` in ascending key order |
| `OrdSet<K>` | array of `K` in ascending order |
| `Vec<u8>` (extension payloads) | standard base64 with padding |
| `Option<T>` | the value, or `null` |
| `Vec<T>` | array |
| `Vec2`, `Vec3`, `Quat` (GEO) | array of `f64` in component order: `[x, y]`, `[x, y, z]` or `[x, y, z, w]` |
| `Transform`, `Affine3` (GEO) | object with the field names of the Rust type: `Transform` has `translation`, `rotation`, `scale`; `Affine3` has `m`, `t` |
| `Mat3` (GEO) | object `{ "cols": [c0, c1, c2] }` with each `c_i` a `Vec3` array in column order, the form of `geometry/vectors-transform.md` REQ-GEO-009; `Affine3.m` takes this form |
| `NodeTransform` | one-key object: `{ "trs": Transform }` or `{ "affine": Affine3 }` (ADR-0215) |

- Deserialization rejects unknown fields and missing fields (`deny_unknown_fields`, no defaults). The only
  default permitted is an empty map or set for a field the command payload documents as optional
  (`operations.md`, Payload fields marked `optional`).
- A JSON object with duplicate keys is rejected.
- Integers outside `-(2^53 - 1) ..= 2^53 - 1` given as JSON numbers are rejected (they must be strings).

### REQ-DATA-024 — The JSON form is lossless and strict

- **Statement:** Every domain value converts to the JSON form of §6 and back to an equal value with the same canonical bytes. The JSON decoder rejects unknown fields, missing required fields, duplicate keys and out-of-range integer numbers.
- **Priority:** must

#### AC-DATA-024.1 — Lossless round trip

- **Criterion:** For 100,000 random values of the types listed in AC-DATA-023.1, `from_json(to_json(v))` has the same canonical bytes as `v` in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [random_values(100000, project_state_subtree), random_values(100000, document), random_values(100000, asset), random_values(100000, component), random_values(100000, provenance), random_values(100000, derivation_key)].
forward := [json.to_json].
backward := [json.from_json].
expect := [canon.encode(json.from_json(json.to_json(given))) == canon.encode(given)].
```

#### AC-DATA-024.2 — Strictness

- **Criterion:** For 50,000 mutated JSON documents (an added unknown field, a removed required field, a duplicated key, an integer above `2^53 - 1` as a JSON number), the decoder rejects 100% of them with `err:validate.decode_failed`.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(J, mutated_json_document, holds(json.decode(J) == Err("validate.decode_failed"))).
evidence := sampled(gen.MutatedJsonDocument(9007199254740991), 50000).
```

## 7. Cross-platform stability

- Canonical bytes are identical on native x86-64, native aarch64 and wasm32. No pointer-sized integer is
  written; `usize` lengths are varints of their value.
- The conformance vector set (TEST-DATA-023) holds canonical bytes and BLAKE3 digests of fixed sample
  values. Every platform reproduces them.

## Testing requirements

TEST-DATA-023 to TEST-DATA-026 and TEST-DATA-043 in `tests.md`; INV-DATA-026 in `validation.md`.
