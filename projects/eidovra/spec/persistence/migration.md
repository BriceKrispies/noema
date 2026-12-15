# Format migration

Owner: PER. Contract basis: contracts §9.1 (`project.open` reports `err:store.unsupported_format` for unknown versions),
DATA `serialization.md` (schema versions in the object envelope). Pack and directory versions: `pack-format.md` §1,
`layouts.md` §2. The first migration that rewrites a revision is recorded in its own ADR.

## 1. Versions

Three versions are recorded:

| Version | Where | Meaning |
|---|---|---|
| `PACK_FORMAT_VERSION` | pack header (`pack-format.md` §1) | the pack record layout; 1 in version 1 |
| `DIR_FORMAT_VERSION` | `manifest` of the directory form (`layouts.md` §2.1, `DirManifest.format_version`) | the directory layout; 1 in version 1; the manifest's `generation` changes on compaction, not the format |
| `schema` | each object envelope (`object-model.md` §2) | the schema of one kind's body; owned by DATA |

A reader accepts the versions it knows and refuses others with `err:store.unsupported_format` (details `found`, `known_max`). [checks: AC-PER-094.2]

## 2. Migration chain

A migration converts one object kind and schema version to the next, **decode-then-encode per object**: each object of the
kind is decoded with its old schema, transformed by a pure function, and encoded again with the new schema. Its object
hash changes if its bytes change. [checks: AC-PER-095.3, AC-PER-675.1]

```rust
pub trait Migration {
    const KIND: ObjectKind;      // the object kind this migration rewrites (object-model.md §2)
    const FROM: u32;             // schema version of the envelope before
    const TO: u32;               // schema version after
    fn decode_old(input: &[u8]) -> Result<OldBody, MigrationError>;   // no I/O, no clock, no randomness
    fn transform(old: OldBody) -> Result<NewBody, MigrationError>;
    fn encode_new(new: &NewBody) -> Vec<u8>;                          // canonical encoding (DATA serialization.md)
}

```

### type:MigrationError — Why a migration or an import decode refused

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MigrationError {
    FieldNotRepresentable { kind: ObjectKind, field: &'static str },   // REQ-PER-094..095 refusal
    DecodeFailed {
        kind: ObjectKind,
        /// Decoder text that can quote bytes of the imported file (REQ-PER-132).
        #[user_authored]
        reason: String,
    },
    NonDeterministic,                                                  // never produced by a valid migration; a test asserts it
}
```

The chain for a store version `v` runs `FROM = v`, `v+1`, … until the current version, per object kind. Each migration is
registered once with its kind. Version 1 is the first native schema for every kind, so the chain is empty in version 1;
this section defines how later migrations are added. [checks: AC-PER-677.1, AC-PER-677.2]

Rules:

1. **Pure.** A migration reads only its input bytes and its `transform` is a pure function. Its output is written through
   the normal store path, as a full rewrite (a compaction, `pack-format.md` §6), in one or more batches.
2. **Object level and map.** Migrations change object hashes. The migration writes a **migration map** (`MigrationMap`,
   object kind 21) in the same batch as the rewritten objects. Refs and roots are then rewritten through the map. A
   `Revision` object is rewritten only when its body names a rewritten hash (`parents`, `pre_root`, `root`, `changes`);
   its `RevisionId` is derived from its object hash (`revisions-branches.md` §2), so a rewritten revision gets a new
   `RevisionId`, and the map gives the old-to-new pairs that replay and diff resolve (`replay-determinism.md` §4).
3. **Fixtures.** Every migration ships with one fixture per supported old version: a store file with known content and the
   expected decoded content after migration. A migration that changes decoded content is a breaking change and requires an
   ADR.
4. **No silent loss.** A migration that cannot represent a field refuses with `err:store.migration_failed` (details `kind`,
   `field`) and leaves the store unchanged (`pack-format.md` §5: a batch without its `Commit` is never applied; the write
   protocol of the layout is `layouts.md` §2).
5. **Read-only opens.** A read-only open of an older version migrates in memory and does not write. The project shows the
   format as read-only until saved (`err:store.read_only` for writes).
[checks: AC-PER-095.4, AC-PER-675.2, AC-PER-675.3, AC-PER-676.1, AC-PER-094.3]

### 2.1 MigrationMap (object kind 21)

```rust
/// Body of a kind 21 object. Pairs are sorted by `old`; `count` equals the number of pairs.
pub struct MigrationMap {
    pub from_format: u32,         // the version the map leaves
    pub to_format: u32,           // the version the map enters
    pub count: u32,
    pub pairs: Vec<(ContentHash, ContentHash)>,   // (old object hash, new object hash), sorted by old
}
```

The map is written in the same batch as the rewritten objects and the refs that point to them, so a crash keeps all or none
(`pack-format.md` §5). Its canonical encoding is: `from_format` (u32 LE), `to_format` (u32 LE), `count` (u32 LE), then
`count` pairs of 32-byte old hash and 32-byte new hash, in ascending order of the old hash.

### REQ-PER-094 — Unknown versions are refused, known versions open

- **Statement:** A store whose version is greater than the reader's maximum is refused with `err:store.unsupported_format` and no write; every version up to the maximum opens, through the migration chain.
- **Priority:** must

#### AC-PER-094.1 — Version gate

- **Criterion:** For every version number from 1 to 65,535, the reader accepts exactly the versions it lists as known, and refuses the others with `err:store.unsupported_format` and no store write, in 100% of cases. Version 0 is not in this range: a header with version 0 is `err:store.corrupt` (`pack-format.md` §2).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(V, format_version,
        holds(reader_accepts(V) == known_format_version(V))
        & (holds((\+ known_format_version(V)))
            => holds(reader_open(V) == Err("store.unsupported_format") and store_writes(V) == 0)))
    & holds(header_open(0) == Err("store.corrupt")).
evidence := [exhaustive, concrete].
```

#### AC-PER-094.2 — An unknown version is refused with its details

- **Criterion:** A reader that meets a store version it does not know refuses it with `err:store.unsupported_format`, whose details are `found`, the version in the store, and `known_max`, the largest version the reader knows. Fails when an unknown version is accepted, or is refused with another code, or the details `found` or `known_max` are not those values.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, format_version,
        holds((\+ known_format_version(V)))
        => holds(reader_open_error(V) == Err("store.unsupported_format")
            and error_detail(reader_open_error(V), "found") == V
            and error_detail(reader_open_error(V), "known_max") == max_known_format_version())).
evidence := universal.
```

#### AC-PER-094.3 — A read-only open of an older version migrates in memory and writes nothing

- **Criterion:** A read-only open of an older version migrates in memory and writes nothing; the format is shown as read-only until saved, and writes refuse with `err:store.read_only`. Fails when the store bytes change during the read-only open, or the format is not shown as read-only, or a write is not refused with `err:store.read_only`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_at_older_version_than_reader()].
do := [open_read_only(), attempt_write()].
expect := [migrated_in_memory == true, store_bytes_after_open == store_bytes_before_open, format_shown == "read_only", write_result == Err("store.read_only")].
```

### REQ-PER-095 — Migrations are pure and fixture-checked

- **Statement:** Every migration is a pure function of its input bytes, and its output decodes to the content the fixture states.
- **Priority:** must

#### AC-PER-095.1 — Fixture equality

- **Criterion:** For every registered migration and every fixture, the migrated store decodes to the expected content, and two runs of the migration on the same bytes produce identical output, in 100% of fixtures.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each(registered_migration), each(fixture)].
do := [migrate(each_fixture(), run_1), migrate(each_fixture(), run_2)].
expect := [decoded_migrated_content == fixture_expected_content, run_1_output == run_2_output].
```

#### AC-PER-095.2 — Synthetic migration fixture

- **Criterion:** A single test-only migration (kind `Document`, `FROM = 1`, `TO = 2`, a synthetic field addition) is registered in the test build only; opening a fixture store at version 1 yields the transformed document, a `MigrationMap` of kind 21 with the expected pairs, and the refs rewritten through it, in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [test_only_migration(kind(document), from(1), to(2), synthetic_field_addition()), migration_registered_in(test_build()), fixture_store(version(1))].
do := [project.open(fixture_store)].
expect := [opened_document == transformed_document(fixture_store), migration_map_kind == 21, migration_map_pairs == expected_migration_pairs(fixture_store), refs_rewritten_through_map(fixture_store)].
```

#### AC-PER-095.3 — Each object is decoded with its old schema, transformed purely, and encoded with the new schema

- **Criterion:** Each object of the migrated kind is decoded with its old schema, transformed by a pure function, and encoded again with the new schema. Fails when an object is encoded without passing through its old-schema decode, or the transform reads anything beyond its input bytes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_object_of_migrated_kind(), registered_migration()].
do := [migrate_each_object()].
expect := [decoded_with_old_schema == true, transform_read_only_input == true, encoded_with_new_schema == true].
```

#### AC-PER-095.4 — A migration writes its output through the normal store path as a full rewrite in batches

- **Criterion:** A migration's output is written through the normal store path, as a full rewrite (a compaction, `pack-format.md` §6), in one or more batches. Fails when the output is written by another path, or is not a full rewrite, or is written in zero batches.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_at_version_with_registered_migration()].
do := [run_migration()].
expect := [write_path == "normal_store_path", rewrite_kind == "compaction", batch_count >= 1].
```

### REQ-PER-113 — Migration replay uses the map

- **Statement:** A revision created before a migration replays after the migration: its `pre_root` and `root` are resolved through the migration map, and the replayed root equals the migrated root.
- **Priority:** must

#### AC-PER-113.1 — Replay across migration

- **Criterion:** For 500 generated histories migrated with the synthetic migration of AC-PER-095.2, replay of every revision through the map reproduces the migrated root hash in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(500, history), migrated_with(synthetic_migration())].
do := [replay_each_revision_through(migration_map())].
expect := [every_replayed_root_hash == migrated_root_hash].
```

### REQ-PER-675 — A migration changes object hashes, and records a map that rewrites refs and roots

- **Statement:** A migration changes the hash of every object whose bytes change; it writes a `MigrationMap` (kind 21) in the same batch as the rewritten objects, rewrites refs and roots through the map, and rewrites a `Revision` object only when its body names a rewritten hash, giving the rewritten revision a new `RevisionId`.
- **Priority:** must

#### AC-PER-675.1 — An object's hash changes when its bytes change

- **Criterion:** For every object, if a migration changes its bytes, its object hash changes. Fails when a migration changes an object's bytes and its object hash is unchanged.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, object_bytes,
        holds(migrated_bytes(B) \== B) => holds(object_hash(migrated_bytes(B)) \== object_hash(B))).
evidence := universal.
```

#### AC-PER-675.2 — The migration map is written in the same batch and refs and roots are rewritten through it

- **Criterion:** A migration writes a `MigrationMap` (object kind 21) in the same batch as the rewritten objects, and refs and roots are rewritten through the map. Fails when the map is written in a different batch from the rewritten objects, or a ref or root still names an old hash after the migration.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_objects_rewritten_by_migration()].
do := [run_migration()].
expect := [map_batch == rewritten_objects_batch, map_kind == 21, refs_and_roots_naming_old_hash == 0].
```

#### AC-PER-675.3 — A revision is rewritten only when its body names a rewritten hash, and gets a new RevisionId

- **Criterion:** A `Revision` object is rewritten only when its body names a rewritten hash (`parents`, `pre_root`, `root` or `changes`), a rewritten revision gets a new `RevisionId`, and the map gives the old-to-new pairs. Fails when a revision is rewritten though its body names no rewritten hash, or a rewritten revision keeps its old `RevisionId`, or the map omits its old-to-new pair.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [revisions_with_and_without_rewritten_hashes()].
do := [run_migration()].
expect := [revision_rewritten_only_when_body_names_rewritten_hash == true, rewritten_revision_gets_new_revision_id == true, map_gives_old_new_pairs == true].
```

### REQ-PER-676 — A migration that cannot represent a field refuses and leaves the store unchanged

- **Statement:** A migration that cannot represent a field refuses with `err:store.migration_failed`, with details `kind` and `field`, and leaves the store unchanged.
- **Priority:** must

#### AC-PER-676.1 — A field the migration cannot represent refuses the migration and leaves the store unchanged

- **Criterion:** A migration that cannot represent a field refuses with `err:store.migration_failed` (details `kind` and `field`) and leaves the store unchanged (`pack-format.md` §5). Fails when the migration succeeds although a field is not representable, or the refusal has another code or lacks the `kind` and `field` details, or the store changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [migration_with_field_not_representable()].
do := [run_migration()].
expect := [migration_result == Err("store.migration_failed"), error_detail_kind_present == true, error_detail_field_present == true, store_unchanged == true].
```

### REQ-PER-677 — The migration chain runs from the stored version to the current one, and is empty at version 1

- **Statement:** The chain for a store version `v` runs `FROM = v`, `v+1`, up to the current version, per object kind, each migration is registered once with its kind, and version 1 is the first native schema for every kind so its chain is empty.
- **Priority:** must

#### AC-PER-677.1 — The chain from a store version runs to the current version, with each migration registered once

- **Criterion:** For every store version `v` and every object kind, the migration chain runs `FROM = v`, `v+1`, up to the current version, and each migration is registered once with its kind. Fails when the chain for some version and kind skips or repeats a version, or a migration is registered more than once.
- **Verification:** property
- **Class:** exact

```formal
statement := all(V, store_version,
        all(K, object_kind,
            holds(migration_chain(V, K) == migrations_from(V, K, current_version()))))
    & all(M, registered_migration,
        holds(array.count(registrations(), R => R == M) == 1)).
evidence := [universal, universal].
```

#### AC-PER-677.2 — Version 1 has an empty migration chain for every kind

- **Criterion:** For store version 1, the migration chain is empty for every object kind, because version 1 is the first native schema for every kind. Fails when the chain for version 1 contains any migration for any object kind.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(K, object_kind,
        holds(migration_chain(store_version(1), K) == [])).
evidence := exhaustive.
```

### TEST-PER-675

- **Verifies:** AC-PER-675.1, AC-PER-675.2, AC-PER-675.3
- **Method:** property for AC-PER-675.1; integration for AC-PER-675.2 and AC-PER-675.3 (migration run over a store with rewritten objects, refs and revisions)

### TEST-PER-676

- **Verifies:** AC-PER-676.1
- **Method:** integration (migration over a store with a field the migration cannot represent)

### TEST-PER-677

- **Verifies:** AC-PER-677.1, AC-PER-677.2
- **Method:** property for AC-PER-677.1; exhaustive for AC-PER-677.2

### TEST-PER-678

- **Verifies:** AC-PER-094.2, AC-PER-094.3
- **Method:** property for AC-PER-094.2; integration for AC-PER-094.3

### TEST-PER-679

- **Verifies:** AC-PER-095.3, AC-PER-095.4
- **Method:** integration (decode, transform and encode per object; migration write path)

## 3. Compatibility window

Version 1 is the first native version: there is no earlier native format to read. Imports from other tools are not
migrations; they are `project.import` (`import-export.md`).

## 4. Errors

`err:store.unsupported_format`, `err:store.migration_failed`, `err:store.read_only` (all in `errors.md`).

## 5. Testing

TEST-PER-094, TEST-PER-095, TEST-PER-113 in `tests.md`.

## 6. Acceptance criteria

REQ-PER-094, REQ-PER-095 (§2) and REQ-PER-113 (§2, replay across migration).

## References

- Semantic versioning of file formats (version gates and additive changes), https://semver.org/
