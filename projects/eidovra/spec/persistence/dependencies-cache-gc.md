# Dependencies, derived cache and garbage collection

Owner: PER. Contract basis: contracts §3 (derived data is a cache, never truth), §9.2 (`DerivedArtifact`); ARCH
`state-model.md` (derived values are not in `ProjectState`); DATA `serialization.md` (object kinds). Object kinds:
`object-model.md` §2 and §4.1. ADR-0858 (garbage collection and derived data), ADR-0861 (roots name revisions by hash).

## 1. Dependencies

A document's **dependencies** are the objects it names: its `ObjectRef`s to the scope (the `ProjectRoot` names the `Project`),
to its sprites, to their cel buffers and pixel tiles, and its `Id<Document>` references to other documents
(`object-model.md` §3.1). Its assets are not separate dependencies: they are embedded in its `Document` object (ADR-0211).

### 1.1 Recorded references

- The references of a stored object are the `ObjectRef` and `ContentHash` fields of its body, in canonical order. The body
  decoder of the object's kind extracts them (`object-model.md` §4.1, the kind registry); `encode_object` returns bytes only (`object-model.md`
  §4). The scan records them in the object index with the object (`pack-format.md` §4.1 carries the bytes). They are not a
  separate record.
- Cross-document references are the `Id<Document>` values of the stored `Document` field `outgoing`. The set is derived from the
  rows R17, R21, R33 and R35 of DATA `references.md` through the project's `AssetLocator` (DATA `serialization.md` §4.1,
  ADR-0220), so it is a function of the document and the locator, not of the document alone; open checks it
  (`object-model.md` §3.1). The values are not hashes; a referring object therefore never depends on another document's head.

### REQ-PER-090 — Recorded references equal the references of the body

- **Statement:** For every object written or scanned, the references in the object index equal the hashes named by its canonical body, and no other hash.
- **Priority:** must

#### AC-PER-090.1 — Refs equal body references

- **Criterion:** For 10,000 generated objects of all kinds, the references in the index equal the independently extracted set of hashes in the body, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, stored_object,
        holds(index_references(O) == independently_extracted_hashes(O))).
evidence := sampled(gen.StoredObject, 10000).
```

### 1.2 Referrers

`referrers(D)` is the set of documents `X` of the project whose stored `outgoing` set contains `D`. It is computed by the
`Referrers` store round (`store-api.md` §2): the boundary reads the `Document` object of every document in
`ProjectRoot::documents` (at most `MAX_DOCUMENTS_PER_PROJECT` = 1,024 objects, in rounds of at most 256), decodes only the
`outgoing` field, and re-enters the command with the list in id order. The round reads each document at most once. Documents
already resident are used without a read. [checks: PC-C3-96, AC-PER-600.1, AC-PER-600.2, AC-PER-600.3]

### REQ-PER-600 — Referrers reads each stored document at most once
- **Statement:** A Referrers round reads the `Document` object of each non-resident document at most once, reads no resident document, reads in rounds of at most 256 objects, and re-enters its command with the collected `outgoing` list in id order when a round completes.
- **Priority:** must

#### AC-PER-600.1 — Each document is read at most once
- **Criterion:** A Referrers run reads the `Document` object of each non-resident document exactly once and reads no resident document. Fails when a document is read more than once, or a resident document is read.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-resident-documents")].
do := [referrers_run(project)].
expect := [max_reads_per_document == 1, resident_document_reads == 0].
```

#### AC-PER-600.2 — Document reads are grouped in rounds of at most 256
- **Criterion:** A Referrers run reads the documents of a project of up to `MAX_DOCUMENTS_PER_PROJECT` = 1,024 documents in rounds of at most 256 objects. Fails when a round reads more than 256 document objects.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-at-document-limit")].
do := [referrers_run(project)].
expect := [largest_round_size =< 256].
```

#### AC-PER-600.3 — The command is re-entered with the list in id order
- **Criterion:** When a Referrers round completes, the command is re-entered with the collected `outgoing` list in id order. Fails when the command is not re-entered when a round completes, or the re-entry list is not in id order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-documents-in-rounds")].
do := [referrers_run(project)].
expect := [reentered_after_round_completion == true, reentry_list == sorted_by_id(collected_outgoing_list)].
```

### 1.3 Residency

Sprites, cel buffers and pixel tiles of a document are loaded on demand. A `Document` object names its sprites by hash, and
a `Sprite` object names its cel buffers by hash, and a `CelBuffer` object names its tiles by hash; the core emits
a `ReadObjects` for those not yet resident before the first command that touches them. A missing object is
`err:store.object_missing`, and the document is marked unavailable; other documents of the project are unaffected. [checks: PC-C3-97, AC-PER-601.1, AC-PER-601.2]

### REQ-PER-601 — Document objects load their sprites, cel buffers and tiles on demand
- **Statement:** Sprites, cel buffers and pixel tiles of a document are loaded on demand, before the first command that touches them, and a missing stored object refuses only the document that names it.
- **Priority:** must

#### AC-PER-601.1 — Sprites, cel buffers and tiles load on demand
- **Criterion:** Sprites, cel buffers and pixel tiles of a document are loaded on demand: none is read before the first command that touches it, and the core emits a `ReadObjects` for the objects of that command before it runs. Fails when a sprite, cel-buffer or tile object is read before the first command that touches it, or that command runs without the `ReadObjects`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document-with-sprites-cels-and-tiles")].
do := [open_document(document), first_command_touching_sprite(document)].
expect := [objects_read_before_first_touch == [], read_objects_emitted_before_first_command == true].
```

#### AC-PER-601.2 — A missing object refuses only its document
- **Criterion:** When a stored object named by a document is missing, the command returns `err:store.object_missing`, the document is marked unavailable, and the other documents of the project stay available. Fails when the error code differs, the named document stays available, or another document becomes unavailable.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-two-documents"), object_missing(sprite_of_first_document)].
do := [open_document(first_document), open_document(second_document)].
expect := [error_code(1) == "store.object_missing", document_state(first_document) == Unavailable(), document_state(second_document) == Available()].
```

## 2. Reachability and retention

The **roots** of the store are:

1. The head of every branch: `RevisionRef::object` of every entry of the branch heads (`refs` of the directory form, `RefUpdate`
   records in the pack).
2. Every checkpoint object: the `named` hash of each surviving `Named` checkpoint, and the latest `Save` and `Autosave`
   checkpoint records.
3. The revisions named by the moves of the retained undo entries of every open document: `UndoMove::before` and `after`
   within the undo limit (`history-undo.md` §3), and of every cursor in `PersistenceSession::closed_undo` while its
   `ClosedDocumentRecord` exists (`commands-project-document.md` §3.1). Entries beyond the limit are not roots.
4. The `pre_root` of every revision of roots 1 to 3, and the revisions named by `parents` and `inputs` of those revisions,
   transitively.
6. The revisions named by the `Capture`s of every `Document.timelapses` entry in a root of 1 to 3 (`animation/paint-timelapse.md` §3, owner-decided 2026-12-12). This is the pin of a timelapse: it is derived from the stored document, adds no field to `ProjectRoot` and no entry to `pins`, and ends when the timelapse is deleted (the next compaction after that revision stops naming them). Each named revision's `pre_root` and parents are kept as in root 4, so a capture can be replayed.
5. Every object reachable from the objects of roots 1 to 4 and 6 through the stored forms (`Project`, `ProjectRoot`, `Document`,
   `Sprite`, `CelBuffer`, `PixelTile`, `Revision` and `Checkpoint` objects).

The **reachable set** is the closure of the roots under references. Every other object is **unreachable** and may be
removed by compaction. Derived artifacts are not in the reachable set (§4).

Retention policy in version 1 (`REVISION_RETENTION_DEFAULT`): all revisions reachable from branch heads and checkpoints
are kept; revisions reachable only through discarded linear redo paths are unreachable once no undo entry names them, and
are removed at compaction. The `history/` parked branches are branches: they are roots until deleted. [checks: AC-PER-091.2, AC-PER-091.3, AC-PER-091.4]

### REQ-PER-091 — Compaction keeps exactly the reachable set

- **Statement:** After compaction, the object set equals the reachable set defined in §2, and every reachable object decodes and validates.
- **Priority:** must

#### AC-PER-091.1 — Reachable set equality

- **Criterion:** For 500 generated histories with branches, checkpoints, undo entries, registry revisions and deleted branches, the object set after compaction equals the independently computed reachable set, and every object in it decodes, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history,
        holds(compacted_object_set(H) == reachable_object_set(H)
            and array.all(compacted_object_set(H), decodes))).
evidence := sampled(gen.StoreHistory, 500).
```

(`commands-project-document.md` REQ-PER-057 references this requirement.)

#### AC-PER-091.2 — Revisions reachable from heads and checkpoints are kept
- **Criterion:** After compaction every revision reachable from a branch head or a checkpoint is kept. Fails when a revision reachable from a branch head or a checkpoint is absent after compaction.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history, holds(array.all(revisions_from_heads_or_checkpoints(H), R => revision_kept(H, R)))).
evidence := universal.
```

#### AC-PER-091.3 — Redo-only revisions unnamed by undo entries are removed
- **Criterion:** A revision reachable only through a discarded linear redo path, and named by no undo entry, is removed at compaction. Fails when such a revision is kept after compaction.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history, holds(array.all(unnamed_redo_only_revisions(H), R => (\+ revision_kept(H, R))))).
evidence := universal.
```

#### AC-PER-091.4 — A parked branch is a root until it is deleted
- **Criterion:** A parked branch of the `history/` directory is a root of the store exactly while it is not deleted. Fails when a parked branch that is not deleted is not a root, or a deleted one is still a root.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history, holds(array.all(parked_branches(H), B => root_branch(H, B) == (\+ branch_deleted(H, B))))).
evidence := universal.
```

#### AC-PER-091.5 — Compaction keeps every object reachable from a root
- **Criterion:** Compaction never removes an object reachable from a root, so the uncommitted work of an agent on its branch is retained. Fails when an object reachable from a root, or an uncommitted agent work object, is absent after compaction.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, store_history, holds(array.all(reachable_from_roots(H), O => object_kept(H, O))))
    & all(H, store_history, holds(array.all(uncommitted_agent_work_objects(H), O => object_kept(H, O)))).
evidence := [universal, universal].
```

## 3. Garbage collection

GC is the operation that removes unreachable objects. It runs as part of `project.compact` (`commands-project-document.md`
§2), never during a command, and it is never automatic in version 1. [checks: AC-PER-602.1, AC-PER-602.2]

Algorithm (mark and sweep, in the writer):

1. Mark: traverse the roots of §2 with an explicit stack; visited set keyed by hash. The traversal is bounded by the number
   of objects in the store index.
2. Sweep: write the reachable objects in batches with their commits, followed by the heads and checkpoints, into a new
   store file (pack: `pack-format.md` §6; directory: `tmp/` then `objects/` and the `commit` file, `layouts.md` §2).
3. Replace the store atomically, per the platform rules of `pack-format.md` §8.2 and the lock handover of `layouts.md` §4.
4. On failure before the replace, the old store is untouched and `err:store.compaction_failed` is returned.
[checks: AC-PER-603.1, AC-PER-603.2, AC-PER-603.3, AC-PER-603.4]

### REQ-PER-602 — Garbage collection runs only inside project compaction
- **Statement:** Garbage collection runs only as part of `project.compact`, never during a command, and never automatically in version 1.
- **Priority:** must

#### AC-PER-602.1 — Commands never collect garbage
- **Criterion:** Running a command on a project that holds unreachable objects removes no object, and `project.compact` removes all of them. Fails when a command removes an object, or compaction leaves an unreachable object in the store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unreachable-objects")].
do := [run_command(), project_compact()].
expect := [removed_by_command == 0, unreachable_objects_after_compaction == 0].
```

#### AC-PER-602.2 — Garbage collection is never automatic
- **Criterion:** With no `project.compact` call, running commands on a project that holds unreachable objects leaves every unreachable object in the store. Fails when an unreachable object is removed without a `project.compact` call.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project-with-unreachable-objects")].
do := [run_commands_without_compaction(), wait_for_idle_period()].
expect := [unreachable_objects_after == unreachable_objects_before].
```

### REQ-PER-603 — Compaction marks the reachable set, sweeps it into a new store and replaces the store atomically
- **Statement:** Compaction marks exactly the objects reachable from the roots, writes them with the heads and checkpoints into a new store file, replaces the store atomically, and leaves the old store untouched when it fails before the replace.
- **Priority:** must

#### AC-PER-603.1 — Compaction marks exactly the reachable set
- **Criterion:** Compaction marks exactly the objects reachable from the roots of section 2, and no other object. Fails when the marked set differs from the reachable set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("store-with-roots-and-unreachable-objects")].
do := [project_compact()].
expect := [marked_objects == reachable_objects].
```

#### AC-PER-603.2 — Compaction sweeps the reachable set into a new store file
- **Criterion:** Compaction writes the reachable objects with their commits, then the heads and checkpoints, into a new store file, and writes no unreachable object. Fails when a reachable object, head or checkpoint is missing from the new store file, or an unreachable object is written into it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("store-with-roots-and-unreachable-objects")].
do := [project_compact()].
expect := [new_store_objects == reachable_objects, new_store_heads == heads_before_compaction, new_store_checkpoints == checkpoints_before_compaction].
```

#### AC-PER-603.3 — The store is replaced atomically
- **Criterion:** Compaction replaces the store atomically under the platform rules of `pack-format.md` section 8.2 and the lock handover of `layouts.md` section 4, so that at each injected crash point the store is either the complete old store or the complete new store. Fails when a crash point leaves a store that is neither the complete old store nor the complete new store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("store-with-roots-and-unreachable-objects"), crash_points_of_replace()].
do := [project_compact_with_crash_at_each_point()].
expect := [store_is_old_or_new_at_each_crash_point == true].
```

#### AC-PER-603.4 — A failure before the replace leaves the old store untouched
- **Criterion:** When compaction fails before the replace, the old store bytes are unchanged and the command returns `err:store.compaction_failed`. Fails when the store bytes change, or the error code differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("store-with-roots-and-unreachable-objects"), failure_injected_before_replace()].
do := [project_compact()].
expect := [store_bytes_after == store_bytes_before, error_code(1) == "store.compaction_failed"].
```

### REQ-PER-092 — Compaction preserves every root's content

- **Statement:** Compaction preserves the decoded content of every root and every reachable object; a store reopened after compaction equals the store before, for every branch head and checkpoint.
- **Priority:** must

#### AC-PER-092.1 — Content preservation

- **Criterion:** For 500 generated stores, the decoded content of every root before compaction equals its decoded content after, and the reopened heads are equal, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, store)].
forward := [compact()].
backward := [reopen()].
expect := [decoded_root_content_after == decoded_root_content_before, reopened_heads == heads_before_compaction].
samples := 500.
```

## 4. Derived cache

A **derived artifact** is data computed from a revision's content by a registered derivation: a thumbnail, a sheet preview,
a compiled export intermediate, a revision render comparison. Derived artifacts are kind 19 objects (`object-model.md`
§4.1), and their existence never changes a head.

```rust
pub struct DerivedArtifactBody {
    pub derivation: DerivationId,          // registered in the table below
    pub derivation_version: u32,
    pub input: ContentHash,                // the object hash of the input (a Document, a ProjectRoot, a Revision or a PixelTile); for derivation 2, the hash of the encoded pair of render hashes (§4.1)
    pub params: Vec<u8>,                   // canonical encoding of the derivation's parameters, at most 4 KiB
    pub output: Vec<u8>,                   // the derived bytes, at most DERIVED_OUTPUT_MAX_BYTES
    pub output_hash: ContentHash,          // blake3::hash(output), computed by the writer and verified on every read (ADR-0871)
}

pub const DERIVED_OUTPUT_MAX_BYTES: u32 = 16 * 1024 * 1024;
pub const CACHE_BYTES_MAX: u64 = 256 * 1024 * 1024;     // size bound of one cache pack (§4.2)

/// Identifier of a registered derivation. Owned by PER for the registry; each entry names its owning area.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct DerivationId(pub u16);
```

### 4.1 Registry of derivations

| `DerivationId` | Derivation | Owner | Input kind |
|---|---|---|---|
| 1 | Thumbnail of a document value | REN | `Document` |
| 2 | `DERIVATION_REVISION_RENDER_DIFF`: render comparison of two revisions (`diff-merge.md` §4) | PER (job), REN (renders) | Two inputs: `input` is `blake3::hash` of the canonical encoding of the ordered pair `(from render hash, to render hash)`, and `params` holds the threshold and the view list |
| 3 | Compiled export intermediate | EXP | `ProjectRoot` |

The registry is closed: a derivation is added by its owner with a new id and a version. Ids 4 to 65535 are unassigned. [checks: PC-C3-98, AC-PER-604.1]

### 4.2 Rules

1. **Cache, not truth.** A derived artifact is valid only when `derivation`, `derivation_version`, `input` and `params`
   match the current request, and `blake3::hash(output)` equals `output_hash`. A mismatch of the key means a miss, not an
   error. A mismatch of `output_hash` is also a miss: the artifact is discarded, the caller recomputes, and the diagnostic
   `store.derived_corrupt` is recorded with the key. It never changes a head, a revision or a document value (ADR-0871).
2. **Lookup key.** The lookup key is `(derivation, derivation_version, input, hash(params))`. Lookups use the object index
   of the cache pack; no artifact is found by position. A two-input derivation (id 2) builds its `input` from both inputs as
   §4.1 states, so the key is still one `ContentHash`; a comparison of the same two renders with the same threshold hits the same key.
3. **Stale and bounded cache.** A stale artifact (old version) is ignored and removed at the next compaction of the cache
   pack. The cache pack is bounded by `CACHE_BYTES_MAX`. When an insertion would exceed the bound, the oldest artifacts
   by record sequence are removed until it fits; the removal order is therefore a function of the write sequence.
4. **Quota.** A cache write that fails for quota or disk space is skipped without error; a failed cache write never
   degrades the project.
5. **Never required.** Every derived value must be recomputable from the input. A store with all derived artifacts removed
   opens and produces identical heads and content (INV-PER-009).
[checks: AC-PER-093.3, AC-PER-093.4, AC-PER-604.2, AC-PER-605.1, AC-PER-605.2]

### REQ-PER-093 — Derived artifacts never change heads or content

- **Statement:** Adding, removing or changing a derived artifact changes no head, no revision and no document value, and a lookup for a non-matching key is a miss.
- **Priority:** must

#### AC-PER-093.1 — Cache transparency

- **Criterion:** For 1,000 generated stores, removing every kind 19 object changes no head and no decoded document, and every lookup after removal is a miss that recomputes an output equal to the removed one, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, cache_store,
        holds(heads(remove_derived(St)) == heads(St)
            and decoded_documents(remove_derived(St)) == decoded_documents(St))
        & all(K, derived_key,
            holds(array.any(lookups_after_removal(St), Same(K)))
            => holds(lookup(remove_derived(St), K) == Miss()
                and recomputed_output(remove_derived(St), K) == removed_output(St, K)))).
evidence := sampled(gen.CacheStore, 1000).
```

#### AC-PER-093.2 — Seeded corruption of a cached output

- **Criterion:** For 1,000 generated cache packs in which one byte of one stored `output` is flipped under an unchanged key, the warm lookup of that key is a miss that records `store.derived_corrupt` with the key, the recomputed output equals the original output, and no head, revision or document value changes, in 100% of cases (ADR-0871).
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Pk, corrupted_cache_pack,
        holds(warm_lookup(Pk) == Miss()
            and last_diagnostic(Pk) == Diagnostic("store.derived_corrupt", key(Pk))
            and recomputed_output(Pk) == original_output(Pk))
        & holds(heads_after(Pk) == heads_before(Pk)
            and revisions_after(Pk) == revisions_before(Pk)
            and decoded_documents_after(Pk) == decoded_documents_before(Pk))).
evidence := sampled(gen.CorruptedCachePack, 1000).
```

#### AC-PER-093.3 — A non-matching key is a miss, not an error
- **Criterion:** A derived artifact lookup whose key does not match the current request is a miss, and the mismatch is not reported as an error. Fails when the lookup reports an error or returns the stored artifact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("cache-pack-with-artifact"), key_with_mismatched_field()].
do := [lookup_with_mismatched_key()].
expect := [lookup_result == Miss(), error_reported == false].
```

#### AC-PER-093.4 — The lookup key is the listed tuple
- **Criterion:** The lookup key of a derived artifact is the tuple of its derivation, its derivation version, its input and the hash of its params. Fails when the key a lookup uses differs from that tuple in any field.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, derived_lookup, holds(lookup_key(K) == Key(derivation(K), derivation_version(K), input(K), hash(params(K))))).
evidence := universal.
```

#### AC-PER-093.5 — A derived artifact failing either check is ignored
- **Criterion:** A derived artifact whose input hash does not match, or whose `output_hash` does not equal the hash of its output, is ignored and never used. Fails when an artifact failing either check is used.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("cache-pack-with-input-hash-mismatch"), fixture("cache-pack-with-output-hash-mismatch")].
do := [lookup_artifact(1), lookup_artifact(2)].
expect := [artifact_used(1) == false, artifact_used(2) == false].
```

### REQ-PER-604 — The derivation registry is closed and each derived artifact has one lookup key
- **Statement:** No derivation is registered under an id from 4 to 65535, and two requests with the same inputs and parameters share one derived key.
- **Priority:** must

#### AC-PER-604.1 — Derivation ids 4 to 65535 are unassigned
- **Criterion:** For every derivation id of the 16-bit type from 4 to 65535, no derivation is registered under that id. Fails when a derivation is registered under an id from 4 to 65535.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(I, u16, holds(I >= 4) => holds((\+ derivation_registered(I)))).
evidence := exhaustive.
```

#### AC-PER-604.2 — Identical comparisons share one derived key
- **Criterion:** A render comparison request built again from the same two render hashes and the same threshold has the same derived key as the first request. Fails when some such pair of requests has different derived keys.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, comparison_request, holds(derived_key(C) == derived_key(same_renders_and_threshold(C)))).
evidence := universal.
```

### REQ-PER-605 — Stale artifacts are ignored and removed, and cache writes never degrade a project
- **Statement:** A stale derived artifact is ignored and removed at the next compaction of the cache pack, and a cache write that fails for quota or disk space is skipped without error.
- **Priority:** must

#### AC-PER-605.1 — Stale artifacts are ignored and removed at compaction
- **Criterion:** A derived artifact of an old derivation version is ignored by lookup and is removed at the next compaction of the cache pack. Fails when lookup returns the stale artifact, or it is still in the cache pack after compaction.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("cache-pack-with-stale-artifact")].
do := [lookup_stale_artifact(), compact_cache_pack()].
expect := [lookup_result == Miss(), stale_artifact_present_after_compaction == false].
```

#### AC-PER-605.2 — A quota failure on a cache write is skipped silently
- **Criterion:** A cache write that fails for quota or disk space is skipped without an error and never degrades the project. Fails when the write reports an error to the caller, or the project becomes degraded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("cache-pack-at-quota")].
do := [write_cache_artifact()].
expect := [write_error_reported == false, project_degraded == false].
```

### REQ-PER-112 — The cache pack stays within its bound and evicts in a fixed order

- **Statement:** After every cache insertion the cache pack holds at most `CACHE_BYTES_MAX` bytes of artifacts, and the artifacts removed are the oldest by record sequence.
- **Priority:** must

#### AC-PER-112.1 — Cache bound

- **Criterion:** For 2,000 generated insertion sequences of artifacts of random sizes up to `DERIVED_OUTPUT_MAX_BYTES`, the cache size after each insertion is at most `CACHE_BYTES_MAX`, and the set of artifacts retained equals the newest set that fits, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, cache_insertion_sequence,
        all(St, cache_insertion_step,
            holds(array.any(steps(Q), Same(St)))
            => holds(cache_bytes(after(St)) =< limit.per_cache_bytes_max
                and retained_artifacts(after(St)) == newest_set_that_fits(St)))).
evidence := sampled(gen.CacheInsertionSequence(limit.per_derived_output_max_bytes), 2000).
```

## 5. Invariants

### INV-PER-009 — Derived data is optional

- **Statement:** For every store, the heads and decoded roots are the same with and without every derived artifact.
- **Verification:** property

```formal
statement := all(St, store,
        holds(heads(without_derived(St)) == heads(St)
            and decoded_roots(without_derived(St)) == decoded_roots(St))).
evidence := universal.
```

### INV-PER-010 — Roots are reachable

- **Statement:** Every object named by a root is present in the store.
- **Verification:** property

```formal
statement := all(St, store,
        all(O, object_hash,
            holds(array.any(root_object_refs(St), Same(O)))
            => holds(store_has_object(St, O)))).
evidence := universal.
```

## 6. Errors

`err:store.compaction_failed`, `err:store.compaction_unsupported`, `err:store.object_missing`, `err:store.corrupt`,
`err:store.write_failed` (all in `errors.md`). A missing derived artifact is never an error. [checks: PC-C3-99]

## 7. Security considerations

- Derived artifacts are verified by their input hash and their `output_hash` before use; an artifact that fails either check is ignored (ADR-0871).
- Compaction never removes an object reachable from a root, so an agent's uncommitted work on its branch is retained.
[checks: AC-PER-093.5, AC-PER-091.5]

## 8. Testing

TEST-PER-090 to TEST-PER-093 and TEST-PER-112 in `tests.md`.

### TEST-PER-600 — Referrer, residency, collection and cache-refusal scripted runs
- **Verifies:** AC-PER-600.1, AC-PER-600.2, AC-PER-600.3, AC-PER-601.1, AC-PER-601.2, AC-PER-602.1, AC-PER-602.2, AC-PER-603.1, AC-PER-603.2, AC-PER-603.3, AC-PER-603.4, AC-PER-605.1, AC-PER-605.2, AC-PER-093.3, AC-PER-093.5
- **Method:** integration

### TEST-PER-601 — Formal rules of the reachable set, lookup key and registry
- **Verifies:** AC-PER-091.2, AC-PER-091.3, AC-PER-091.4, AC-PER-091.5, AC-PER-093.4, AC-PER-604.1, AC-PER-604.2
- **Method:** property, exhaustive

## 9. Acceptance criteria

REQ-PER-090 to REQ-PER-093 and REQ-PER-112 (§1 to §4); INV-PER-009 and INV-PER-010 (§5).

## References

- Mark and sweep garbage collection, https://en.wikipedia.org/wiki/Tracing_garbage_collection
- Git's garbage collection of unreachable objects (same model), https://git-scm.com/docs/git-gc
