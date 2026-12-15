# Canonical encoding of store requests and outputs

Owner: PER. The types are defined in `store-api.md` §2. Contract basis: ADR-0006; DATA `serialization.md` §2 (postcard profile); PLAT `browser-store-worker.md` (DEF-PER-R7-876).

The browser store worker transfers `StoreRequest` and `StoreOutput` as bytes (`platforms/browser-store-worker.md` §2). Their
canonical encoding is the postcard profile of DATA `serialization.md` §2 (ADR-0006) with no additional rule: a struct is its
fields in declaration order, an enum is a varint variant index in declaration order counted from 0 followed by the payload
of that variant, `Option` is `0x00` or `0x01` and the value, `Vec` is a varint count and the elements, `u32` and `u64` are
minimal varints, `Timestamp` is a zigzag varint, `bool` is one byte, `String` is a varint length and NFC UTF-8 bytes, `Id<T>`
is 16 bytes, `ContentHash` and `[u8; 32]` are 32 raw bytes with no length prefix, and `Box<T>` is the encoding of `T`. The
variant indices are fixed by the order of the declarations of this file and are part of the format:

| Type | Variant order (index from 0) |
|---|---|
| `StoreRequest` | `Create` 0, `Open` 1, `Append` 2, `Sync` 3, `ReadObjects` 4, `Compact` 5, `CopyClosure` 6, `Close` 7, `Delete` 8, `AppendAudit` 9, `WriteFolder` 10 |
| `StoreOutput` | `Created` 0, `Opened` 1, `Appended` 2, `Synced` 3, `Objects` 4, `Compacted` 5, `Copied` 6, `Closed` 7, `Deleted` 8, `AuditAppended` 9, `FolderWritten` 10 |
| `StorePurpose` | `OpenStep` 0, `Append` 1, `Save` 2, `Autosave` 3, `Load` 4, `LoadHistory` 5, `Referrers` 6, `Compact` 7, `SaveAs` 8, `Recovery` 9, `Probe` 10, `CacheIo` 11, `Close` 12, `Delete` 13, `Import` 14, `Audit` 15, `FolderWrite` 16 |
| `StoreLocation` | `Native` 0, `Opfs` 1, `BrowserHandle` 2, `Audit` 3, `Download` 4, `CacheOf` 5 |
| `StoreLayout` | `Pack` 0, `Directory` 1 |
| `OpenMode` | `ReadWrite` 0, `ReadOnly` 1 |
| `SyncLevel` | `Buffered` 0, `Flushed` 1 |
| `OpenStep` | `Scan` 0, `Heads` 1, `Roots` 2, `Documents` 3, `History` 4 |
| `LoadStep` | `Revision` 0, `Root` 1, `Document` 2 |
| `StoreRecord` | `Object` 0, `RefUpdate` 1, `Checkpoint` 2 |
| `TailState` | `Clean` 0, `UncommittedTruncated` 1, `UncommittedReported` 2 |

The nested types `RefUpdate`, `CheckpointRecord` and `PackHeader` are encoded by `pack-format.md` §4 and §2, `FileToken` and
`StoreFile` by their owners (`platforms/types.md` §2, `store-requests-io.md` §1), and `SecurityAuditRecord` by SEC. The `RevisionRef`
and `Id<T>` fields use the encodings of `revisions-branches.md` §2 and DATA `identity.md`. A decoder refuses bytes with an
unknown variant index, a non-minimal varint, a non-canonical `bool`, trailing bytes or a count that exceeds the remaining
bytes with `err:validate.decode_failed` (DATA), and the worker then reports `err:platform.message_decode_failed` (PLAT). The
encoding of a value is unique, so two equal values give equal bytes. A new variant is appended at the end of its enum and
bumps the store-worker protocol version (PLAT); a variant is never reordered or removed. [checks: PC-C4-61, AC-PER-131.2, AC-PER-131.3, AC-PER-131.4]

### REQ-PER-131 — Store requests and outputs have one canonical encoding

- **Statement:** `StoreRequest`, `StoreOutput` and the types they contain encode canonically as stated in this file, so that the bytes of a value are unique, decode to the same value, and carry the variant indices of the table.
- **Priority:** must

#### AC-PER-131.1 — Round trip and variant indices

- **Criterion:** For 20,000 generated `StoreRequest` values and 20,000 generated `StoreOutput` values covering every variant, decoding the encoding returns an equal value and re-encoding returns identical bytes in 100% of cases; the first byte of the encoding of a request or output equals its variant index of the variant table for each of the 11 request variants and 11 output variants; and each of 2,000 mutated byte strings (an index above the last variant, a trailing byte, a non-minimal varint, a `bool` byte of 2) is refused with `err:validate.decode_failed`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(20000, store_request), generated(20000, store_output), generated(2000, mutated_bytes(index_above_last_variant, trailing_byte, non_minimal_varint, bool_byte_2))].
forward := [encode(value)].
backward := [decode(encoded)].
expect := [decode(encode(value)) == value, encode(decode(encode(value))) == encode(value), array.len(request_variants) == 11, array.all(request_variants, V => array.get(encode(V), 0) == variant_index(V)), array.len(output_variants) == 11, array.all(output_variants, V => array.get(encode(V), 0) == variant_index(V)), decode(mutated_bytes) == Err("validate.decode_failed")].
samples := 20000.
```

#### AC-PER-131.2 — Decoder refusals and the worker message code

- **Criterion:** A decoder refuses bytes with an unknown variant index, a non-minimal varint, a non-canonical `bool`, trailing bytes, or a count that exceeds the remaining bytes with `err:validate.decode_failed`, and the store worker then reports `err:platform.message_decode_failed`. Fails when any of these five byte forms is decoded without `err:validate.decode_failed`, or when the worker does not report `err:platform.message_decode_failed` for a refused message.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [mutated_bytes("unknown_variant_index"), mutated_bytes("non_minimal_varint"), mutated_bytes("non_canonical_bool"), mutated_bytes("trailing_byte"), mutated_bytes("count_over_remaining_bytes")].
do := [decode_each_and_send_to_store_worker()].
expect := [all_decode_results_validate_decode_failed == true, all_worker_reports_message_decode_failed == true].
```

#### AC-PER-131.3 — Equal values encode to equal bytes

- **Criterion:** Two equal values of the store types encode to equal bytes, because the encoding of a value is unique. Fails when two equal values have different encodings.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, store.value_pair, holds((first(P) == second(P)) => (encode(first(P)) == encode(second(P))))).
evidence := universal.
```

#### AC-PER-131.4 — Variant indices are append-only

- **Criterion:** A new store variant is appended at the end of its enum and bumps the store-worker protocol version, and no variant is reordered or removed, so every variant index of the tables of this file equals its index in the previous protocol version. Fails when a variant has a different index from the previous protocol version, when a variant is removed, or when a new variant is not last in its enum or the protocol version is not bumped.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(E, store.encoded_enum, holds(array.all(variants(E), V => variant_index(E, V) == previous_variant_index(E, V))))
    & holds(new_variants_last_and_version_bumped()).
evidence := [static("the variant tables of store-encoding.md against the protocol history recorded in platforms/browser-store-worker.md"), static("the variant tables of store-encoding.md against the protocol version bump rule of platforms/browser-store-worker.md")].
```

### TEST-PER-736 — Decoder refusals
- **Verifies:** AC-PER-131.2
- **Method:** integration

### TEST-PER-738 — Canonical encoding is unique
- **Verifies:** AC-PER-131.3
- **Method:** property

### TEST-PER-739 — Variant indices append-only
- **Verifies:** AC-PER-131.4
- **Method:** static-analysis
