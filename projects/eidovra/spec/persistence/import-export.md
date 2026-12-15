# Import and export of stored projects

Owner: PER. Contract basis: contracts §9.1 (`project.import`, `project.export`), DATA `project-document.md` and
`identity.md` (ids, `Id::derived`). Commands: `commands-project-document.md` §2. Storage: `store-api.md` §2 (`CopyClosure`),
`layouts.md` §1 (layouts, browser locations).

## 1. Export

`project.export { project, location }` writes a complete copy of the project's reachable state to a target store. The
export is a `CopyClosure` (`store-api.md` §2) of the roots of `dependencies-cache-gc.md` §2, with no derived artifacts
(`dependencies-cache-gc.md` §4). The binding and heads of the source are unchanged (REQ-PER-054). [checks: AC-PER-621.1, AC-PER-621.2, AC-PER-621.3]

Locations: the target is a `StoreLayoutTarget` (`commands-project-document.md` §2). In the browser the target may be a
`Download` location (the store is offered as a file) or an `Opfs` location chosen by the user through a file picker; both
are adapter behaviours of PLAT (CI-PER-09). An export to a `Download` location is written to the adapter's temporary
location and handed over when complete; a failed hand-over reports `err:store.write_failed`. [checks: PC-C4-19, PC-C4-20]

Export never writes engine or runtime formats. Those are EXP's compiled outputs (EXP `export/`), not this command. [checks: PC-C4-21, AC-PER-621.4]

## 2. Import

`project.import { source, mode }` creates a new project from a stored project. [checks: PC-C4-22]

- `mode = Copy`: every id in the source is replaced by a fresh authored id, following §3. The source is unchanged. The
  imported documents are baselines (`commands-project-document.md` §2); history is not copied. These baselines are not
  replayable (ADR-0868, `replay-determinism.md` §2).
- `mode = KeepIds`: the source ids are kept. This is allowed only when none of them is open in the session, otherwise
  `err:project.already_open` or `err:document.already_open`. The copy set is the closure of the source's roots of
  `dependencies-cache-gc.md` §2: every branch head, every `Save` head and checkpoint head, the revisions that these name, the
  revisions their `parents` and `inputs` name, the `pre_root` of each of those revisions, and every object reachable from them. Objects
  are copied by hash without re-encoding, so each keeps its hash. Derived artifacts are not copied (§1), and undo stacks and
  closed-document records are session data, not copied. KeepIds writes no revision: the source's revisions are the history of the
  new project. The new project is a new store, so no counter is combined with another: its `id_counters` are the source's
  `ProjectRoot.id_counters`, and its working counters are the maximum of the source's `Commit` counters (ADR-0862 clause 4). A
  closure with a dangling reference is refused with `err:validate.import_invalid`. Every revision of the copy is replayable
  (ADR-0868 clause 3).
[checks: AC-PER-622.1, AC-PER-622.2, AC-PER-622.3, AC-PER-623.1, AC-PER-623.2, AC-PER-623.3, AC-PER-623.4, AC-PER-099.1]

The import pipeline is the open pipeline (`store-api.md` §4) on the source, read-only, followed by a copy into a new
store. For `Copy`, the import reads the `ProjectRoot` at the head of the `project` branch and the `Project`, `Document`,
`Sprite`, `CelBuffer` and `PixelTile` objects it names (assets are embedded in their `Document` object, ADR-0211), each at
the head of its document's `main` branch; it does not read `Revision`
objects. [checks: AC-PER-624.1, AC-PER-624.2, AC-PER-624.3]

**Browser sources.** A `BrowserHandle` or `Download` source is read through the adapter (CI-PER-09); its bytes are checked
against `IMPORT_SOURCE_MAX_BYTES_WASM` (§4) before the pipeline starts. [checks: AC-PER-103.1]

### 2.1 Destination of an import

The destination is fixed in the transition, before any request is emitted, and it is a scratch store:

- Native host: `<platform temporary directory>/eidovra-scratch/<project-text>.eidovra` (`layouts.md` §3.4).
- Browser: `eidovra/drafts/<project-text>.eidovra` (`layouts.md` §3.1).
[checks: PC-C4-23, PC-C4-24]

`<project-text>` is the text form (`layouts.md` §1) of the new project's id, which the command allocates in the transition; for
`Copy` the id map of §3 is computed first. [checks: PC-C4-25]

**Write path of `KeepIds`.** The copy is `Store(CopyClosure { location: source, roots, extra_records: [], target: scratch,
layout: Pack, purpose: Import { project } })` (`store-api.md` §2), one request, so `import_outstanding` is 1. The closure is copied by hash, so every object keeps its hash. [checks: AC-PER-623.5]

**Write path of `Copy`.** `CopyClosure` is not used, because every object of a `Copy` is re-encoded (§3). The transition
encodes the objects of the copy in canonical form (`store-encoding.md`) and emits them as `StoreRecord::Object` records in
rounds, each round at most `MAX_APPEND_BATCH_BYTES` (`store-api.md` §7): [checks: AC-PER-625.1, AC-PER-099.4]

1. Round 1 is `Store(StoreRequest::Create { location: scratch, layout: Pack, project: <new id>, created_at: issued_at,
   initial: <round 1>, purpose: Import { project } })`.
2. Each further round is `Store(StoreRequest::Append { project: <new id>, location: scratch, sync: Buffered, records:
   <round k>, purpose: Import { project } })`. The transition emits all rounds in one effect list, in order (ADR-0106), and
   sets `StoreBinding.import_outstanding` of the new project to the number of rounds (`store-api.md` §5).
3. The rounds hold, in this order: the `Document`, `Sprite`, `CelBuffer` and `PixelTile` objects of §3 in ascending order
   of their new ids; the `Project` and `ProjectRoot` objects of the copy; and the `Baseline` `Revision` objects that
   `revisions-branches.md` §5 and `commands-project-document.md` §2 give for an import (not replayable, ADR-0868). The last
   round also holds one `RefUpdate` per branch of the copy (the `project` branch and each document's `main` branch), with
   reason `Create` and `expected_old: None` (`pack-format.md` §4.2). The last round is an `Append` with `sync: Flushed`
   (every other round is `Buffered`).
4. Each `Created`, `Appended` or `Copied` output with purpose `Import` decrements `import_outstanding`. The output that brings
   it to zero binds the project (below). A failed round with purpose `Import` fails the import with its adapter code, and
   nothing is bound (`store-api.md` §3, Import row).
[checks: AC-PER-625.2, AC-PER-625.3, AC-PER-625.4, AC-PER-625.5, AC-PER-626.1, AC-PER-626.2, AC-PER-626.3, AC-PER-626.4, AC-PER-626.5, AC-PER-099.4]

The new project is bound with `location: None`
and `scratch` set to that location (`store-api.md` §5.1), so it is unsaved and `Import` writes no `Save` batch. The copy becomes a
named store only when `cmd:project.save_as` names a location; SCN-06 step 18 saves that way. An import never writes to a
user-chosen location, and its scratch store follows the rules of any unsaved project (`layouts.md` §3.4). [checks: PC-C4-26, AC-PER-627.1, AC-PER-627.2, AC-PER-627.3]

## 3. Id mapping

For `Copy`, the mapping is total and deterministic:

1. Each source `Id<T>` maps to `alloc_authored` in the target project's id counters (DATA REQ-DATA-004), in the order of a
   sorted traversal of the source scope and then documents by their source id. The resulting map is recorded in the
   `id_map` field of the `evt:project.opened` completion event (`_interfaces.md`, Owned events).
2. Every reference in a body is rewritten through the map. A reference to an id outside the source is an error
   `err:validate.import_invalid` (DATA).
3. Derived ids are recomputed, not copied. An id produced by `Id::derived` over a `DerivationKey` (DATA identity.md) is
   recomputed over the remapped key, and the origin bit of the source id is kept, so a derived id stays derived and
   remains reproducible from its inputs after import (REQ-PER-099 extension). A derived id whose key references an
   unmapped id is `err:validate.import_invalid`.
4. Derived artifacts (kind 19 objects) are not copied.
[checks: PC-C4-27, AC-PER-628.1, AC-PER-628.2, AC-PER-628.3, AC-PER-628.4]

### Override anchor after `Copy` (AC-PER-099.2)

An override of a linked instance (ANI, RIG or DATA override anchor) refers to its anchor by id. After `Copy`, the anchor is
rewritten through the map like any reference, so an override in the imported project still resolves to the imported
anchor, and never to an anchor of the source project. [checks: AC-PER-099.2]

### REQ-PER-099 — Import maps ids completely and refuses dangling references

- **Statement:** A `Copy` import maps every id of the source to a fresh authored id, rewrites every reference through the map, recomputes derived ids over the remapped keys, and creates a project whose content equals the source under the map; a source with a dangling reference is refused.
- **Priority:** must

#### AC-PER-099.1 — Import content

- **Criterion:** For 500 generated source stores, the imported project's decoded content equals the source content under the id map, every id in the result is fresh, and the 50 generated dangling-reference sources are refused with `err:validate.import_invalid` and no project created, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, source_store), generated(50, dangling_reference_source)].
forward := [project.import(source_store, Copy)].
backward := [decoded_content_of_imported_project()].
expect := [decoded_content == id_mapped(source_decoded_content, id_map), every_id_is_fresh(), every_dangling_import == Err("validate.import_invalid"), projects_created_for_dangling == 0].
samples := 500.
```

#### AC-PER-099.2 — Override anchor after copy

- **Criterion:** For 500 generated sources with overrides of linked anchors, after `Copy` every override's anchor reference equals the mapped anchor id, and no reference in the imported project names an id of the source, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, source_with_linked_anchor_overrides)].
forward := [project.import(source_store, Copy)].
backward := [references_of_imported_project()].
expect := [override_anchor_references == mapped_anchor_ids, array.len(references_naming_source_ids()) == 0].
samples := 500.
```

#### AC-PER-099.3 — KeepIds copy replays

- **Criterion:** For 200 generated source stores, a `KeepIds` import copies every object of the closure with its source hash, creates no revision, and replays every revision of the imported history to its `root` (REQ-PER-096), in 100% of cases.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(200, source_store)].
do := [project.import(source_store, KeepIds)].
expect := [copied_object_hashes == closure_source_hashes, revisions_created_by_import == 0, every_imported_revision_replays_to_root()].
```

#### AC-PER-099.4 — Copy writes rounds, never a closure

- **Criterion:** For 200 generated `Copy` imports, the request sequence contains no `CopyClosure`, its first request is a `Create` and every later one an `Append`, each with purpose `Import`, every round is at most `MAX_APPEND_BATCH_BYTES`, the last round holds one `RefUpdate` per branch of the copy with `expected_old` `None`, and the objects of the scratch store decode to the content of the source under the id map, in 100% of imports.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, copy_import_source)].
do := [project.import(copy_import_source, Copy)].
expect := [request_kinds_contain_copy_closure() == false, first_request_kind == Create(), all_later_request_kinds == Append(), every_request_purpose == Import(), every_round_bytes =< limit.per_append_batch_bytes_max, last_round_ref_updates_expected_old == None(), scratch_decoded_content == id_mapped(source_content, id_map)].
```

(`commands-project-document.md` REQ-PER-055 references this requirement.)

## 4. Security and limits

- Import never follows references outside the source store. A reference to a path, a URL or a store outside the source is
  not a reference: the body's fields are typed ids and hashes, and only hashes present in the source are resolved.
- Import validates each decoded object with the DATA validators before it is written (`err:validate.import_invalid`).
- `IMPORT_SOURCE_MAX_BYTES` = 4 GiB natively; `IMPORT_SOURCE_MAX_BYTES_WASM` = 1 GiB in the browser (wasm32 address space).
  A larger source is refused before it is read with `err:store.source_too_large` (details `limit`, `actual`). The
  command-level batch limit `err:store.batch_too_large` applies to appends, not to import sources.
[checks: AC-PER-629.1, AC-PER-629.2, AC-PER-629.3, AC-PER-103.2]

### REQ-PER-103 — Import sources above the limit are refused before reading

- **Statement:** A source larger than the platform's `IMPORT_SOURCE_MAX_BYTES` (or `_WASM`) is refused with `err:store.source_too_large` before any object is decoded, and no project is created.
- **Priority:** must

#### AC-PER-103.1 — Size gate

- **Criterion:** For 200 generated sources with sizes around each limit, the command returns `err:store.source_too_large` exactly when the size exceeds the limit for the platform, with no decode and no project created, in 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, import_source,
        holds((cmd:project.import(S) == Err("store.source_too_large"))
            == (source_size(S) > import_source_limit(platform(S)))))
    & all(S, import_source,
        (holds(cmd:project.import(S) == Err("store.source_too_large"))
            => holds(decoded_objects(S) == 0 and projects_created(S) == 0))).
evidence := [sampled(gen.ImportSource, 200), sampled(gen.ImportSource, 200)].
```

#### AC-PER-103.2 — err:store.batch_too_large does not apply to import sources
- **Criterion:** The command-level batch limit err:store.batch_too_large applies to appends, not to import sources. Fails when the batch limit is applied to an import source.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [import_source_under_source_limit_above_append_batch_limit("s")].
do := [project_import("s", Copy)].
expect := [batch_limit_applied_to_import == false].
```

### REQ-PER-132 — Text quoted from an imported file is annotated `user_authored`

- **Statement:** Every field of a PER type that can carry text quoted from an imported or opened store file (the import report) has the `#[user_authored]` attribute in its type definition, so that the generated registry lists it under `user_authored` (`data-model/annotations.md` §1 and §2) and SEC wraps it as `UntrustedText` (REQ-SEC-035). The fields are `MigrationError::DecodeFailed.reason` (`migration.md` §2), `Revision.message` and `CheckpointBody.message` (copied from the file by `KeepIds` and by `Load`), the strings of `CheckpointName` and `BranchName`, and the `message` fields of `RevisionCommand::Checkpoint` and `BranchCommand::Merge`. The counts of an import and the `err:` codes are generated text and carry no annotation.
- **Priority:** must

#### AC-PER-132.1 — Annotated fields are listed in the registry

- **Criterion:** The generated registry lists under `user_authored` exactly these PER entries: `DecodeFailed.reason` (of `MigrationError`), `Revision.message`, `CheckpointBody.message`, `CheckpointName.0`, `BranchName.0`, `Checkpoint.message` (of `RevisionCommand`) and `Merge.message` (of `BranchCommand`), each named by its variant as `identifiers.md` §8 requires for enum variant fields; and the registry check finds zero PER fields of type `String` that carry text quoted from a file and lack the annotation. Zero differences.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(user_authored_per_entries() == [entry("MigrationError", "DecodeFailed.reason"), entry("Revision", "message"), entry("CheckpointBody", "message"), entry("CheckpointName", "0"), entry("BranchName", "0"), entry("RevisionCommand", "Checkpoint.message"), entry("BranchCommand", "Merge.message")])
    & holds(unannotated_file_text_fields("PER") == 0).
evidence := [static("generated registry (traceability/registry.json)"), static("the registry check")].
```

### REQ-PER-621 — Export copies the reachable state and writes no derived or engine artifacts
- **Statement:** Export writes a complete copy of the reachable state to a target store, with no derived artifacts and no engine or runtime format, and leaves the source binding and heads unchanged.
- **Priority:** must

#### AC-PER-621.1 — Export writes a complete copy of the reachable state
- **Criterion:** project.export writes a complete copy of the project's reachable state to a target store. Fails when the target store does not hold the whole reachable state of the source.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_project_with_reachable_state("p")].
do := [project_export("p", target_store("t"))].
expect := [target_reachable_state_equals_source == true, missing_reachable_objects == 0].
```

#### AC-PER-621.2 — Export writes no derived artifacts
- **Criterion:** project.export writes no derived artifacts (dependencies-cache-gc.md section 4). Fails when the export writes any derived artifact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_project("p")].
do := [project_export("p", target_store("t"))].
expect := [derived_artifacts_written == 0].
```

#### AC-PER-621.3 — Export leaves the source binding and heads unchanged
- **Criterion:** The binding and heads of the source are unchanged by project.export. Fails when the source binding or any source head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_bound_with_heads("p")].
do := [project_export("p", target_store("t"))].
expect := [source_binding_after == source_binding_before, source_heads_after == source_heads_before].
```

#### AC-PER-621.4 — Export never writes engine or runtime formats
- **Criterion:** Export never writes engine or runtime formats. Fails when the export writes any engine or runtime format file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_project("p")].
do := [project_export("p", target_store("t"))].
expect := [engine_format_files_written == 0, runtime_format_files_written == 0].
```

#### AC-PER-621.5 — A browser export to a picked Opfs location writes the store there

- **Criterion:** In the browser, an export to an `Opfs` location chosen through a file picker writes the store to that chosen location and to no other location. Fails when the store is written to another location, or is not written to the chosen one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("browser project open, file picker returns the Opfs location chosen by the user")].
do := [cmd:project.export(location_opfs_picked())].
expect := [store_written_to == chosen_opfs_location, store_written_elsewhere == false].
```

#### AC-PER-621.6 — A Download export is staged and handed over when complete

- **Criterion:** An export to a `Download` location writes the store to the adapter's temporary location and hands it over only when the write is complete. Fails when the first write goes anywhere other than the temporary location, or the store is handed over before the write is complete.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("browser project open")].
do := [cmd:project.export(location("Download"))].
expect := [first_write_location == "adapter temporary location", handed_over_after_write_complete == true].
```

#### AC-PER-621.7 — A failed hand-over reports store.write_failed

- **Criterion:** A failed hand-over of a `Download` export reports `err:store.write_failed`. Fails when the export reports success or any other code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("browser project open"), fault("hand-over of the Download export fails")].
do := [cmd:project.export(location("Download"))].
expect := [result == Err("store.write_failed")].
```

### REQ-PER-622 — Copy import keeps the source and copies no history
- **Statement:** A Copy import leaves the source unchanged, copies no history and binds baselines that are not replayable.
- **Priority:** must

#### AC-PER-622.1 — Copy import leaves the source unchanged
- **Criterion:** A project.import with mode Copy leaves the source unchanged. Fails when any byte of the source store changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [source_bytes_after == source_bytes_before].
```

#### AC-PER-622.2 — Copy import copies no history
- **Criterion:** Imported documents of a Copy import are baselines and no history is copied. Fails when a non-baseline revision of the source history is copied.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [copied_history_revisions == 0].
```

#### AC-PER-622.3 — Copy baselines are not replayable
- **Criterion:** The imported baselines of a Copy import are not replayable. Fails when any imported baseline is replayable.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [imported_baselines_replayable == false].
```

### REQ-PER-623 — KeepIds import keeps ids, copies the closure and refuses open ids
- **Statement:** A KeepIds import keeps the source ids, is refused while one of them is open, copies only the closure without derived artifacts, undo stacks or closed-document records, takes the source counters and issues one CopyClosure request.
- **Priority:** must

#### AC-PER-623.1 — KeepIds refused when an id is open
- **Criterion:** A KeepIds import is allowed only when none of its ids is open in the session, and otherwise returns err:project.already_open or err:document.already_open. Fails when it is accepted with an open id or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s"), document_open_in_session("d1")].
do := [project_import("s", KeepIds)].
expect := [error_code(1) == "document.already_open" or error_code(1) == "project.already_open"].
```

#### AC-PER-623.2 — KeepIds copies no derived artifacts, undo stacks or closed-document records
- **Criterion:** KeepIds does not copy derived artifacts, undo stacks or closed-document records. Fails when the copy contains any of them.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", KeepIds)].
expect := [copied_derived_artifacts == 0, copied_undo_stacks == 0, copied_closed_document_records == 0].
```

#### AC-PER-623.3 — KeepIds id counters
- **Criterion:** A KeepIds copy has id_counters equal to the source's ProjectRoot.id_counters, and working counters equal to the maximum of the source's Commit counters. Fails when either counter value differs.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, keepids_source_store, holds(per.id_counters(per.keepids_copy(S)) == root_id_counters(S)) & holds(per.working_counters(per.keepids_copy(S)) == max_commit_counter(S))).
evidence := universal.
```

#### AC-PER-623.4 — KeepIds refuses a dangling closure
- **Criterion:** A KeepIds closure with a dangling reference is refused with err:validate.import_invalid. Fails when it is accepted or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_with_dangling_reference("s")].
do := [project_import("s", KeepIds)].
expect := [error_code(1) == "validate.import_invalid"].
```

#### AC-PER-623.5 — KeepIds issues one CopyClosure request
- **Criterion:** A KeepIds import issues one request, so import_outstanding is 1. Fails when the number of requests or import_outstanding differs from one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", KeepIds)].
expect := [copy_closure_requests == 1, import_outstanding == 1].
```

### REQ-PER-624 — Import reads the source read-only at the main heads
- **Statement:** Import reads the source read-only, at the head of each document main branch, and reads no Revision objects.
- **Priority:** must

#### AC-PER-624.1 — Import reads the source read-only and copies into a new store
- **Criterion:** The import reads the source read-only and then copies it into a new store. Fails when the source is written or the copy is not written into a new store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [source_writes == 0, copy_written_to_new_store == true].
```

#### AC-PER-624.2 — Copy reads objects at the head of each main branch
- **Criterion:** Copy reads the named objects at the head of each document's main branch. Fails when an object is read at any other head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [objects_read_at_main_head == objects_read, objects_read_at_other_heads == 0].
```

#### AC-PER-624.3 — Copy reads no Revision objects
- **Criterion:** A Copy import does not read Revision objects. Fails when any Revision object is read.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [revision_objects_read == 0].
```

### REQ-PER-625 — Copy import encodes canonically and emits ordered rounds
- **Statement:** A Copy import encodes its objects in canonical form and emits all its rounds in one effect list, in order, with import_outstanding equal to the number of rounds.
- **Priority:** must

#### AC-PER-625.1 — Copy encodes objects in canonical form
- **Criterion:** A Copy import encodes the objects of the copy in canonical form. Fails when a copied object is not in canonical form.
- **Verification:** property
- **Class:** exact

```formal
statement := all(O, copy_object, holds(per.is_canonical(per.copy_encoding(O)))).
evidence := universal.
```

#### AC-PER-625.2 — All rounds are emitted in one effect list, in order
- **Criterion:** The Copy transition emits all rounds in one effect list, in order. Fails when the rounds are split over effect lists or emitted out of order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source_needing_rounds("s")].
do := [project_import("s", Copy)].
expect := [rounds_in_one_effect_list == true, rounds_emitted_in_order == true].
```

#### AC-PER-625.3 — import_outstanding equals the number of rounds
- **Criterion:** The Copy transition sets StoreBinding.import_outstanding to the number of rounds. Fails when it differs from the number of rounds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source_needing_rounds("s")].
do := [project_import("s", Copy)].
expect := [import_outstanding_after_transition == rounds_emitted()].
```

#### AC-PER-625.4 — Content objects are in ascending order of new id
- **Criterion:** The Document, Sprite, CelBuffer and PixelTile objects of the rounds are in ascending order of their new ids. Fails when they are not in that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, copy_source_case, holds(per.content_objects_in_ascending_new_id_order(S) == true)).
evidence := universal.
```

#### AC-PER-625.5 — Project and ProjectRoot follow the content objects
- **Criterion:** The Project and ProjectRoot objects of the copy follow the content objects. Fails when either precedes a content object or the ProjectRoot precedes the Project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source("s")].
do := [project_import("s", Copy)].
expect := [project_after_content_objects == true, projectroot_after_project == true].
```

### REQ-PER-626 — Copy import last round, outstanding count and failure
- **Statement:** The last round of a Copy import holds one RefUpdate per branch and is a Flushed Append; each import output decrements import_outstanding; the output that brings it to zero binds the project; a failed Import round fails the import with nothing bound.
- **Priority:** must

#### AC-PER-626.1 — The last round holds one RefUpdate per branch
- **Criterion:** The last round holds one RefUpdate per branch of the copy, with reason Create and expected_old None. Fails when a branch's last-round RefUpdate count is not one, or its reason is not Create, or its expected_old is not None.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, copy_branch, holds(per.last_round_ref_update_count(B) == 1) & holds(per.last_round_ref_update_reason(B) == Create()) & holds(per.last_round_ref_update_expected_old(B) == None())).
evidence := universal.
```

#### AC-PER-626.2 — The last round is a Flushed Append, others Buffered
- **Criterion:** The last round is an Append with sync Flushed, and every other round is Buffered. Fails when the last round is not an Append with sync Flushed or another round is not Buffered.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source("s")].
do := [project_import("s", Copy)].
expect := [last_round_kind == "Append", last_round_sync == "Flushed", other_rounds_sync == "Buffered"].
```

#### AC-PER-626.3 — Import outputs decrement import_outstanding
- **Criterion:** Each Created, Appended or Copied output with purpose Import decrements import_outstanding. Fails when one of these outputs does not decrement it by one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [import_with_rounds_outstanding(3)].
do := [round_output("Created", "Import"), round_output("Appended", "Import"), round_output("Copied", "Import")].
expect := [import_outstanding_after_step(1) == 2, import_outstanding_after_step(2) == 1, import_outstanding_after_step(3) == 0].
```

#### AC-PER-626.4 — The output that brings import_outstanding to zero binds the project
- **Criterion:** The output that brings import_outstanding to zero binds the project. Fails when the project is bound before that output or is not bound by it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [import_with_rounds_outstanding(2)].
do := [round_output("Created", "Import"), round_output("Appended", "Import")].
expect := [project_bound_after_step(1) == false, project_bound_after_step(2) == true].
```

#### AC-PER-626.5 — A failed Import round fails the import
- **Criterion:** A failed round with purpose Import fails the import with its adapter code, and nothing is bound. Fails when the import returns another code or binds the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [import_with_rounds_outstanding(2)].
do := [round_failed("Import", "adapter_code")].
expect := [error_code(1) == adapter_code_of_round(1), project_bound == false].
```

### REQ-PER-627 — Copy import is unsaved until project.save_as
- **Statement:** A Copy import is bound unsaved with location None and writes no Save batch; it becomes a named store only when project.save_as names a location, and it never writes to a user-chosen location.
- **Priority:** must

#### AC-PER-627.1 — A copy is bound unsaved with no Save batch
- **Criterion:** The new project of a Copy import is bound with location None and is unsaved, with no Save batch. Fails when it has a location, a Save batch is written, or it is saved.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s")].
do := [project_import("s", Copy)].
expect := [bound_location == None(), save_batches_written == 0, project_unsaved == true].
```

#### AC-PER-627.2 — The copy becomes a named store only on save_as
- **Criterion:** The copy becomes a named store only when cmd:project.save_as names a location. Fails when the copy is named before the save_as or is not named after it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [imported_unsaved_project("p")].
do := [project_save_as("p", "L")].
expect := [store_named_before_save_as == false, store_named_after_save_as == true].
```

#### AC-PER-627.3 — An import never writes to a user-chosen location
- **Criterion:** An import never writes to a user-chosen location. Fails when an import writes any byte to such a location.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_store("s"), user_chosen_location("U")].
do := [project_import("s", Copy)].
expect := [writes_to_user_location == 0].
```

### REQ-PER-628 — Copy import allocates and maps ids
- **Statement:** A Copy import allocates fresh ids in sorted traversal order, records the id map in evt:project.opened, recomputes derived ids over the remapped keys, and refuses a derived id whose key is unmapped.
- **Priority:** must

#### AC-PER-628.1 — Fresh ids are allocated in sorted traversal order
- **Criterion:** Ids are allocated in the order of a sorted traversal of the source scope, and then documents by their source id. Fails when the allocation order differs from that order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, copy_source_case, holds(per.allocation_order(S) == per.sorted_traversal_then_documents_by_source_id(S))).
evidence := universal.
```

#### AC-PER-628.2 — The id map is recorded in project.opened
- **Criterion:** The resulting id map is recorded in the id_map field of the evt:project.opened completion event. Fails when the completion event is another event or its id_map differs from the import's map.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source("s")].
do := [project_import("s", Copy)].
expect := [completion_event == "evt:project.opened", field(completion_event, "id_map") == id_map_of_import()].
```

#### AC-PER-628.3 — A derived id is recomputed over the remapped key
- **Criterion:** A derived id is recomputed over the remapped key, and the origin bit of the source id is kept. Fails when it is not recomputed over the remapped key or its origin bit changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source_with_derived_id("s", "d1")].
do := [project_import("s", Copy)].
expect := [derived_id_of_copy == id_derived(apply_id_map(id_map, derivation_key_of_source("d1"))), origin_bit_of_copy == origin_bit_of_source].
```

#### AC-PER-628.4 — A derived id with an unmapped key is refused
- **Criterion:** A derived id whose key references an unmapped id is err:validate.import_invalid. Fails when it is accepted or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [copy_source_with_derived_id_unmapped_key("s")].
do := [project_import("s", Copy)].
expect := [error_code(1) == "validate.import_invalid"].
```

### REQ-PER-629 — Import never follows outside references
- **Statement:** Import never follows references outside the source store, resolves only hashes present in the source, and validates each decoded object before it is written.
- **Priority:** must

#### AC-PER-629.1 — References outside the source are not followed
- **Criterion:** Import never follows references outside the source store. Fails when an import follows a path, a URL or a store outside the source.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_with_reference_outside_store("s")].
do := [project_import("s", Copy)].
expect := [references_followed_outside_source == 0, external_reads == 0].
```

#### AC-PER-629.2 — Only hashes present in the source are resolved
- **Criterion:** Import resolves only hashes present in the source. Fails when a hash absent from the source is resolved.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_with_absent_hash("s")].
do := [project_import("s", Copy)].
expect := [is_subset(resolved_hashes, hashes_of_source) == true, absent_hash_resolved == false].
```

#### AC-PER-629.3 — Each decoded object is validated before it is written
- **Criterion:** Import validates each decoded object with the DATA validators before it is written, and refuses an invalid one with err:validate.import_invalid. Fails when an invalid object is written or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [source_with_invalid_object("s")].
do := [project_import("s", Copy)].
expect := [error_code(1) == "validate.import_invalid", invalid_objects_written == 0].
```

### TEST-PER-630 — Export suite
- **Verifies:** AC-PER-621.1, AC-PER-621.2, AC-PER-621.3, AC-PER-621.4
- **Method:** integration runs of project.export against a target store, with the source and derived-artifact checks.

### TEST-PER-631 — Copy import mode suite
- **Verifies:** AC-PER-622.1, AC-PER-622.2, AC-PER-622.3
- **Method:** integration runs of Copy imports: source bytes, history copied and replayability of baselines.

### TEST-PER-632 — KeepIds suite
- **Verifies:** AC-PER-623.1, AC-PER-623.2, AC-PER-623.3, AC-PER-623.4, AC-PER-623.5
- **Method:** integration runs of KeepIds imports: open-id refusal, copied session data, counters, dangling closure and request count.

### TEST-PER-633 — Source reading suite
- **Verifies:** AC-PER-624.1, AC-PER-624.2, AC-PER-624.3
- **Method:** integration runs of Copy imports checking source writes, read heads and revision reads.

### TEST-PER-634 — Round suite
- **Verifies:** AC-PER-625.1, AC-PER-625.2, AC-PER-625.3, AC-PER-625.4, AC-PER-625.5
- **Method:** integration runs of Copy import rounds; property statement of canonical encoding; ordering statement over generated sources.

### TEST-PER-635 — Last round and binding suite
- **Verifies:** AC-PER-626.1, AC-PER-626.2, AC-PER-626.3, AC-PER-626.4, AC-PER-626.5
- **Method:** integration runs of the last round, outstanding-count decrements, binding and round failure; property statement of the last-round RefUpdates.

### TEST-PER-636 — Unsaved import suite
- **Verifies:** AC-PER-627.1, AC-PER-627.2, AC-PER-627.3
- **Method:** integration runs of Copy imports and project.save_as; the user-location write check.

### TEST-PER-637 — Id mapping suite
- **Verifies:** AC-PER-628.1, AC-PER-628.2, AC-PER-628.3, AC-PER-628.4
- **Method:** integration runs of id maps, derived-id recomputation and the unmapped-key refusal; property statement of the allocation order.

### TEST-PER-638 — Import security suite
- **Verifies:** AC-PER-629.1, AC-PER-629.2, AC-PER-629.3
- **Method:** integration runs of imports over sources with outside references, absent hashes and invalid objects.

### TEST-PER-639 — Import batch-limit suite
- **Verifies:** AC-PER-103.2
- **Method:** integration run of an import source above the append batch limit.

### TEST-PER-805 — Verification of AC-PER-621.5, AC-PER-621.6, AC-PER-621.7

- **Verifies:** AC-PER-621.5, AC-PER-621.6, AC-PER-621.7
- **Method:** integration tests of the browser export locations (picked Opfs, Download staging) and of the failed hand-over, injected as a fault.

## 5. Errors

`err:project.limit_exceeded`, `err:validate.import_invalid`, `err:store.corrupt`, `err:store.unsupported_format`,
`err:project.already_open`, `err:document.already_open`, `err:store.source_too_large`, `err:store.write_failed`,
`err:store.location_invalid`.

## 6. Testing

TEST-PER-099, TEST-PER-103 and TEST-PER-132 in `tests.md`.

## 7. Acceptance criteria

REQ-PER-099 (§3, AC-PER-099.1 to AC-PER-099.4) and REQ-PER-103 (§4); REQ-PER-054 and REQ-PER-055 of
`commands-project-document.md`.

## References

- Id mapping on copy: a general renaming concept on import (no external source needed; normative text is this section).
