# Storage layouts: pack file, directory form, browser OPFS, locks and platform adapters

Owner: PER. Contract basis: contracts §15 (native: single pack or directory; browser: OPFS, with File System Access
or upload/download for files outside it), ADR-0006, ADR-0859 (single writer, read-only opens, degraded projects),
ADR-0862 (commit points), ADR-0865 (pending batch and lock handover). The core (`eidovra-store`) never performs I/O. The
adapters `eidovra-store-fs` (native) and `eidovra-store-opfs` (browser) execute `StoreRequest`s (`store-api.md`) and
realise the layouts below.

## 1. Which layout a project uses

| Layout | Where | Adapter | Form |
|---|---|---|---|
| Pack file | Native: any user path with extension `.eidovra`. Browser: `eidovra/projects/<project-text>.eidovra` in OPFS | `eidovra-store-fs`, `eidovra-store-opfs` | `pack-format.md` |
| Directory | Native only: a directory named `<name>.eidovra.d` | `eidovra-store-fs` | §2 |
| Cache file | Native: `<name>.eidovra.cache`; browser: `eidovra/cache/<project-text>.cache` | both | a pack with `Object` records of kind 19 only (`dependencies-cache-gc.md` §4) |

The pack and the directory of one name never collide: the pack is `<name>.eidovra` and the directory is
`<name>.eidovra.d`, so the two paths differ. A native open of a path that is a pack opens the pack; a path that is a
directory with the `.eidovra.d` suffix opens the directory; any other path is `err:store.not_found`. A project is opened
in exactly one layout. Save-as converts between layouts (`import-export.md`). The text form `<project-text>` is the
`Id<Project>` text form of DATA `identity.md` §2, so it contains only Crockford characters and the prefix. [checks: PC-C4-28, PC-C4-29, AC-PER-660.1, AC-PER-660.2, AC-PER-660.3, AC-PER-660.4, AC-PER-660.5]

### REQ-PER-660 — A native open dispatches on the path form, and a project has one layout

- **Statement:** A native open of a pack path opens the pack, a path with the `.eidovra.d` suffix opens the directory, and any other path is refused with `err:store.not_found`; a pack and a directory of one name have different paths, so a project is opened in exactly one layout.
- **Priority:** must

#### AC-PER-660.1 — Pack and directory paths of one name differ

- **Criterion:** For every project name `N`, the pack path `N.eidovra` and the directory path `N.eidovra.d` are two different paths. Fails when, for some name, the two paths are equal, or the pack path is not `N` followed by `.eidovra`, or the directory path is not `N` followed by `.eidovra.d`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(N, project_name,
        holds(pack_path(N) == str.concat(N, ".eidovra") and dir_path(N) == str.concat(N, ".eidovra.d")
            and pack_path(N) \== dir_path(N))).
evidence := universal.
```

#### AC-PER-660.2 — A native open of a pack path opens the pack

- **Criterion:** A native open of a path that is a pack file opens that pack and reports the pack layout. Fails when the open reports any other layout, opens another store, or returns an error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_pack_file("x.eidovra")].
do := [project.open(native_path("x.eidovra"))].
expect := [opened_layout == Pack(), opened_store_path == native_path("x.eidovra")].
```

#### AC-PER-660.3 — A native open of a `.eidovra.d` directory opens the directory

- **Criterion:** A native open of a path that is a directory with the `.eidovra.d` suffix opens the directory form and reports the directory layout. Fails when the open opens a pack, reports another layout, or returns an error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_directory("x.eidovra.d")].
do := [project.open(native_path("x.eidovra.d"))].
expect := [opened_layout == Directory(), opened_store_path == native_path("x.eidovra.d")].
```

#### AC-PER-660.4 — A native open of any other path is not found

- **Criterion:** A native open of any path that is neither a pack nor a directory with the `.eidovra.d` suffix returns `err:store.not_found`. Fails when such an open succeeds or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_path_neither_pack_nor_directory("notes.txt")].
do := [project.open(native_path("notes.txt"))].
expect := [open_result == Err("store.not_found")].
```

#### AC-PER-660.5 — A project is opened in exactly one layout

- **Criterion:** Each open of a project uses exactly one layout, which is the layout of the path it opened. Fails when an open uses zero layouts or two or more layouts.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_project_open()].
do := [project.open(each_project_path())].
expect := [layouts_used_per_open == 1].
```

#### AC-PER-660.6 — A pack and a directory of one base name are different paths, and save-as needs force

- **Criterion:** A pack `x.eidovra` and a directory `x.eidovra.d` of the same base name are different paths, and save-as to a path that already exists succeeds only with `force`. Fails when the two paths are equal, or save-as to an existing path succeeds without `force`, or it is refused with `force`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_pack_file("x.eidovra"), native_directory("x.eidovra.d")].
do := [project.save_as(native_path("x.eidovra")), project.save_as(native_path("x.eidovra"), force())].
expect := [save_as_without_force_succeeds == false, save_as_with_force_succeeds == true, pack_path_equals_directory_path == false].
```

#### AC-PER-660.7 — Storage cleared between sessions reports not found

- **Criterion:** After the user clears OPFS storage between sessions, the next open of the project reports `err:store.not_found`. Fails when the next open succeeds or reports another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_storage_cleared_between_sessions()].
do := [project.open(opfs_project_path())].
expect := [open_result == Err("store.not_found")].
```

## 2. Directory form

```text
<name>.eidovra.d/
  manifest                  canonical DirManifest (§2.1), written at creation and replaced when compaction changes `generation`
  commit                    canonical DirCommit (§2.2), replaced atomically by every commit
  objects/<hh>/<hash>       one object envelope per file; <hash> is 64 lowercase hex characters, <hh> its first two
  tmp/                      staging area; emptied on every writer open
```

### 2.1 DirManifest

```rust
pub struct DirManifest {
    pub format_version: u16,        // 1
    pub project_id: Id<Project>,
    pub created_at: Timestamp,
    pub generation: u64,            // incremented by each directory compaction
}
```

### 2.2 DirCommit

```rust
pub struct DirCommit {
    pub seq: u64,                                            // commit counter, +1 per commit
    pub heads: OrdMap<Id<Branch>, RevisionRef>,              // every branch head (pack RefUpdate state)
    pub counters: OrdMap<ReplicaId, u64>,                    // working id counters (ADR-0862)
    pub checkpoints: Vec<CheckpointRecord>,                  // latest Save, latest Autosave, and every Named checkpoint
}
```

`commit` is the directory's commit point. It is the only mutable file of the form, and it is replaced by writing
`tmp/commit`, syncing it, and renaming it over `commit` (D1). The objects a commit names are written and synced before
it; they are immutable and content-addressed, so a crash before the rename leaves unreferenced objects only. [checks: AC-PER-661.1, AC-PER-661.2, AC-PER-661.3]

Write protocol for one append batch (one top-level command's revision):

1. Write each new object to `tmp/` (file name = its hash), `fsync` it, then rename it to `objects/<hh>/<hash>`.
   An existing object file with the same hash is not rewritten (REQ-PER-012).
2. Write the new `DirCommit` to `tmp/commit` with `seq + 1`, `fsync` it, and rename it over `commit`.
3. `fsync` the directory.
[checks: AC-PER-661.4, AC-PER-661.5, AC-PER-661.6, AC-PER-661.7]

A crash before step 2 leaves the previous `commit`, which is the state before the command. A crash during step 2 leaves
either the old or the new `commit`, because rename is atomic. A `tmp/` file that remains is deleted by the next writer
open. Every head named in `commit` names a revision whose objects exist (INV-PER-002). The directory form therefore
commits all heads of a batch at one point, which is the directory's equivalent of the `Commit` record. [checks: AC-PER-661.8, AC-PER-661.9, AC-PER-661.10, AC-PER-661.11, AC-PER-661.12]

A `commit` file whose head names a missing object is `err:store.object_missing` for that branch only: the branch is
shown as unavailable and the rest of the project opens. [checks: AC-PER-661.13]

### 2.3 Equivalence with the pack

The directory form and the pack hold the same objects, heads, counters and checkpoints. Converting either way copies
the reachable closure (`import-export.md`). REQ-PER-020 states the equivalence. [checks: AC-PER-020.2, AC-PER-020.1]

### REQ-PER-020 — Directory and pack are equivalent

- **Statement:** For every project state, opening its directory form and its pack form gives equal logical state, equal branch heads, equal checkpoints and equal revision histories.
- **Priority:** must

#### AC-PER-020.1 — Layout equivalence

- **Criterion:** For 1,000 generated histories (up to 300 commands each), saving the project as a directory and as a pack and opening both yields equal `ProjectState` values and equal `ContentHash` of the `ProjectRoot` of every branch head, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, history(max_commands(300)))].
forward := [save_as(directory_layout()), save_as(pack_layout())].
backward := [open(directory_store()), open(pack_store())].
expect := [opened_directory_state == opened_pack_state, root_hashes_per_branch_head(directory_store()) == root_hashes_per_branch_head(pack_store())].
samples := 1000.
```

#### AC-PER-020.2 — Conversion copies the reachable closure

- **Criterion:** Converting a project between directory form and pack copies its reachable closure to the other form, and both forms then hold the same objects, heads, counters and checkpoints. Fails when a conversion copies an object outside the reachable closure, or the two forms differ in a head, counter or checkpoint.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_in_directory_form(), project_in_pack_form()].
do := [convert_to_pack(directory_form()), convert_to_directory(pack_form())].
expect := [copied_objects == reachable_closure(), heads_equal_across_forms == true, counters_equal_across_forms == true, checkpoints_equal_across_forms == true].
```

### REQ-PER-661 — A directory commit writes objects first and replaces `commit` by rename

- **Statement:** A directory commit writes and syncs every object it names, writes the new `DirCommit` to `tmp/commit`, syncs it and renames it over `commit`, then syncs the directory; `commit` is the only mutable file a commit replaces, a crash before the rename leaves only unreferenced immutable objects, and every commit read names only revisions whose objects exist.
- **Priority:** must

#### AC-PER-661.1 — The commit point is replaced by rename

- **Criterion:** A directory commit replaces `commit` by writing `tmp/commit`, syncing it and renaming it over `commit`, and no other mutable file of the form is written. Fails when a commit writes `commit` in place, or writes any other mutable file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [directory_store_with_history(), each_commit()].
do := [commit_batch(), trace_file_writes()].
expect := [mutable_files_written == ["commit"], commit_write_sequence == ["write tmp/commit", "sync tmp/commit", "rename tmp/commit to commit"]].
```

#### AC-PER-661.2 — Objects are synced before the commit rename

- **Criterion:** Every object a commit names is written and synced before the rename of `tmp/commit` over `commit`. Fails when the commit rename happens before the sync of any object the commit names.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [directory_store_with_history(), batch_naming_new_objects()].
do := [commit_batch(), trace_sync_order()].
expect := [objects_synced_before_commit_rename == true].
```

#### AC-PER-661.3 — A crash before the commit rename leaves unreferenced objects only

- **Criterion:** A crash before the commit rename leaves only immutable objects that no commit names. Fails when such a crash leaves a commit that names a missing object, or changes an existing object file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [crash_injected_before_commit_rename()].
do := [reopen_directory_store()].
expect := [referenced_objects_missing == 0, existing_object_files_changed == 0, objects_left_unreferenced_only == true].
```

#### AC-PER-661.4 — Each new object is written to `tmp/` by hash, synced, then renamed into `objects/`

- **Criterion:** Each new object of a batch is written to `tmp/` under its hash, synced, and then renamed to `objects/<hh>/<hash>`, in that order. Fails when an object is renamed into `objects/` before it is synced, or is written under a name other than its hash.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_with_new_objects()].
do := [commit_batch(), trace_object_writes()].
expect := [each_object_written_to_tmp_by_hash == true, each_object_synced_before_rename == true, each_rename_target_is_objects_hh_hash == true].
```

#### AC-PER-661.5 — An existing object file with the same hash is not rewritten

- **Criterion:** When an object file with the same hash already exists, a commit does not rewrite it. Fails when a commit writes or modifies an object file whose hash already exists.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_naming_an_existing_object()].
do := [commit_batch()].
expect := [existing_object_rewritten == false].
```

#### AC-PER-661.6 — The commit step writes `seq + 1` to `tmp/commit`, syncs it and renames it

- **Criterion:** The commit step writes the new `DirCommit` to `tmp/commit` with `seq` one more than the current `seq`, syncs it, and renames it over `commit`. Fails when the committed `seq` is not the previous `seq` plus one, or `tmp/commit` is renamed before it is synced.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [directory_store_with_commit(seq_before)].
do := [commit_batch()].
expect := [committed_seq == seq_before + 1, tmp_commit_synced_before_rename == true].
```

#### AC-PER-661.7 — The directory is synced after the commit rename

- **Criterion:** After the commit rename, the directory is synced before the commit returns. Fails when a commit returns success without a sync of the directory after the rename.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [directory_store_with_history()].
do := [commit_batch(), trace_directory_syncs()].
expect := [directory_synced_after_rename == true].
```

#### AC-PER-661.8 — A crash before step 2 leaves the previous commit

- **Criterion:** A crash before step 2 of a directory commit leaves the previous `commit`, which is the state before the command. Fails when the state opened after such a crash differs from the state before the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [crash_injected_before_step_2_of_commit()].
do := [reopen_directory_store()].
expect := [opened_state == state_before_command(), opened_commit_file == previous_commit()].
```

#### AC-PER-661.9 — A crash during step 2 leaves the old or the new commit

- **Criterion:** A crash during step 2 leaves either the old `commit` or the new `commit`, because rename is atomic. Fails when the reopened store has a `commit` that is neither the old nor the new one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [crash_injected_during_step_2_of_commit()].
do := [reopen_directory_store()].
expect := [opened_commit_file == previous_commit() or opened_commit_file == new_commit()].
```

#### AC-PER-661.10 — A `tmp/` file left by a crash is deleted by the next writer open

- **Criterion:** A file that remains in `tmp/` after a crash is deleted by the next writer open. Fails when a writer open completes with a `tmp/` file from an earlier crash still present.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [tmp_file_left_by_crash()].
do := [open_read_write()].
expect := [tmp_files_after_writer_open == 0].
```

#### AC-PER-661.11 — Every head of a commit names a revision whose objects exist

- **Criterion:** For every directory commit read, every head named in `commit` names a revision whose objects exist (INV-PER-002). Fails when a head named by a read commit names a revision with a missing object or a revision that does not exist.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_directory_commit_read()].
do := [open_directory_store()].
expect := [each_head_revision_present == true, each_head_objects_present == true].
```

#### AC-PER-661.12 — A batch commits all its heads at one point

- **Criterion:** A directory batch commits all heads of the batch at one point, the rename of `commit`. Fails when a reader of the directory can observe some heads of one batch moved and others not yet moved.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_moving_several_branch_heads()].
do := [commit_batch(), observe_heads_before_and_after_rename()].
expect := [array.all(observed_head_states, S => S == old_head_set() or S == new_head_set()), array.len(observed_head_states) >= 2].
```

#### AC-PER-661.13 — A missing object refuses only its branch

- **Criterion:** A `commit` whose head names a missing object gives `err:store.object_missing` for that branch only: the branch is shown as unavailable and the rest of the project opens. Fails when the error is reported for another branch, or the project fails to open, or the branch is shown as available.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [commit_whose_head_names_missing_object(branch_b)].
do := [project.open(directory_project())].
expect := [branch_b_result == Err("store.object_missing"), branch_b_shown_unavailable == true, other_branches_open == true].
```

## 3. Browser OPFS layout

### 3.1 Directory tree

```text
OPFS root
  eidovra/
    projects/<project-text>.eidovra    pack file (pack-format.md), one per project
    drafts/<project-text>.eidovra      scratch pack of a project never saved (§3.4)
    exports/<folder>/<path>            files of a WriteFolder export package (store-requests-io.md §1)
    cache/<project-text>.cache         cache pack (derived artifacts), optional and deletable
    tmp/<name>.compact                 compaction staging file, deleted on the next writer open
```

Recent-project lists and other preferences are UI data and are not in OPFS (contracts §3, `preferences`). [checks: PC-C4-30]

### 3.2 Access rules

- Writable opens use `FileSystemSyncAccessHandle`, which exists only in dedicated workers. The OPFS adapter runs in such
  a worker (`runtime.md` §3 and §5). An open handle is exclusive: a second `createSyncAccessHandle` on the same file
  fails, and the adapter reports it as `err:store.locked`.
- Read-only opens use `getFile()` and read a snapshot. They take no lock and never truncate (`pack-format.md` §7 rule 2).
- Appends are `write(bytes, { at: end })` for each record of the batch, then the `Commit` record, then `flush()` for D1
  durability. Tail truncation is `truncate(length)`.
- Quota: before each append batch the adapter reads `navigator.storage.estimate()`. A batch larger than the estimated
  remaining quota is refused before any byte is written with `err:platform.storage_quota_exceeded` (PLAT, `platforms/browser-host.md`
  §5); the project is not degraded and keeps the batch as pending. A `QuotaExceededError` from any
  write is reported as `err:store.write_failed` with reason `quota_exceeded`; the project then becomes degraded (§5).
- Persistence: at the first explicit save the adapter calls `navigator.storage.persist()`. The result is reported as a
  diagnostic (`store.persist_denied` when refused). Denied persistence does not change PER behaviour; the browser may
  evict the data, and the UI warns through `Notify` (UI).
- Cache writes that fail for quota are skipped without error; the cache is optional (`dependencies-cache-gc.md` §4).
[checks: AC-PER-022.5, AC-PER-022.6, AC-PER-665.3, AC-PER-021.2, AC-PER-021.3, AC-PER-021.4, AC-PER-023.2, AC-PER-662.1, AC-PER-662.2]

### 3.3 Replacement and handover

Compaction writes `tmp/<name>.compact` through a sync handle, flushes it, closes the handle, and then: [checks: PC-C4-31]

1. `move()` of the staging file over `projects/<project-text>.eidovra`, when the browser supports `move()`. Otherwise
   compaction is refused with `err:store.compaction_unsupported`; the project remains valid and the user can save-as to
   a native file.
2. Open a sync access handle on the moved file, which takes the lock (§4), and continue as writer.
[checks: AC-PER-663.1, AC-PER-663.2, AC-PER-663.3]

Between steps 1 and 2 no handle is held by this writer. Another tab may take the handle in that window; the adapter then
closes the project with `err:store.locked`. The compacted file is complete on disk, so the next writer open reads it. [checks: AC-PER-663.4, AC-PER-663.5]

### REQ-PER-663 — Browser compaction hands the project file over by move, then reopens it under a handle

- **Statement:** Browser compaction replaces the project file by `move()` only where the browser supports it, and otherwise is refused with `err:store.compaction_unsupported` while the project stays valid; the writer then reopens the moved file under a sync access handle, and a second tab that takes the handle in between closes the project with `err:store.locked` while the compacted file stays complete.
- **Priority:** must

#### AC-PER-663.1 — Compaction moves the staging file over the project file where `move()` is supported

- **Criterion:** When the browser supports `move()`, compaction moves the staging file over `projects/<project-text>.eidovra`. Fails when the browser supports `move()` and the project file is not replaced by the staging file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_supports_move(), compaction_staged_in_tmp()].
do := [compact()].
expect := [project_file_replaced_by_staging == true, compaction_result == Ok()].
```

#### AC-PER-663.2 — Without `move()` compaction is refused and the project stays valid

- **Criterion:** Where the browser does not support `move()`, compaction is refused with `err:store.compaction_unsupported`, the project remains valid, and the user can save-as to a native file. Fails when compaction runs without `move()`, or the refusal has another code, or the project is invalid after it, or save-as to a native file is not possible.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_without_move()].
do := [compact()].
expect := [compaction_result == Err("store.compaction_unsupported"), project_valid_after_refusal == true, save_as_to_native_file_possible == true].
```

#### AC-PER-663.3 — The writer reopens the moved file under a sync access handle

- **Criterion:** After compaction moves the file, the writer opens a sync access handle on the moved file, which takes the lock, and continues as writer. Fails when the writer continues without holding the lock on the moved file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [compaction_moved_file()].
do := [open_sync_access_handle_on_moved_file(), continue_as_writer()].
expect := [moved_file_locked_by_writer == true, writer_continues == true].
```

#### AC-PER-663.4 — Another tab taking the handle between the two steps closes the project

- **Criterion:** When another tab takes the handle between steps 1 and 2 of the compaction handover, the adapter closes the project with `err:store.locked`. Fails when the project stays open with this writer, or closes with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [another_tab_takes_handle_between_steps_1_and_2()].
do := [compact()].
expect := [project_state_after == Closed(), close_error == Err("store.locked")].
```

#### AC-PER-663.5 — The compacted file is complete after such a close

- **Criterion:** After the adapter closes the project with `err:store.locked` during the handover, the compacted file is complete on disk and the next writer open reads it. Fails when the compacted file is incomplete, or the next writer open reads the old content.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_closed_with_store_locked_during_handover()].
do := [open_read_write()].
expect := [compacted_file_complete == true, opened_content == compacted_content()].
```

### REQ-PER-021 — OPFS writes are durable at the stated level

- **Statement:** The OPFS adapter reports an append as successful only after its `write` calls and its `flush()` return; a quota failure is never reported as success.
- **Priority:** must

#### AC-PER-021.1 — Failure injection

- **Criterion:** With a test double that fails the k-th `write` or `flush` for every k in 1..=200 of a 200-command run, no command reports success for a record that the double did not persist, and the reopened state equals the last successful state; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(K, operation_index,
        holds(no_unpersisted_success(run_with_failure_at(K))
            and reopened_state(run_with_failure_at(K)) == last_successful_state(run_with_failure_at(K)))).
evidence := exhaustive.
```

#### AC-PER-021.2 — An append is written in record order, then its commit record, then flushed

- **Criterion:** An OPFS append writes each record of the batch at the end of the file, then the `Commit` record, then calls `flush()`, and reports success only after `flush()` returns. Fails when the `Commit` record is written before the last record of the batch, or success is reported before `flush()` returns.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_append_batch()].
do := [append_batch()].
expect := [write_sequence == records_then_commit_record(), flush_after_commit == true, success_reported_after_flush == true].
```

#### AC-PER-021.3 — A batch larger than the estimated quota is refused before any byte is written

- **Criterion:** Before each append batch the OPFS adapter reads `navigator.storage.estimate()`, and a batch larger than the estimated remaining quota is refused with `err:platform.storage_quota_exceeded` before any byte is written. Fails when the estimate is not read before the batch, or any byte is written for the refused batch, or the refusal has another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_batch_larger_than_estimated_remaining_quota()].
do := [append_batch()].
expect := [append_result == Err("platform.storage_quota_exceeded"), bytes_written == 0, estimate_read_before_batch == true].
```

#### AC-PER-021.4 — A batch refused for quota keeps the project undegraded and the batch pending

- **Criterion:** A batch refused for quota leaves the project not degraded and keeps the batch as pending. Fails when the project becomes degraded after the refusal, or the refused batch is dropped rather than kept as pending.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_batch_refused_for_quota()].
do := [append_batch()].
expect := [project_degraded == false, batch_kept_as_pending == true].
```

### REQ-PER-662 — Browser persistence is requested at first save, and the cache is optional

- **Statement:** At the first explicit save the browser adapter calls `navigator.storage.persist()` and reports the result as a diagnostic, and a cache write that fails for quota is skipped without error.
- **Priority:** must

#### AC-PER-662.1 — Persistence is requested at the first explicit save

- **Criterion:** At the first explicit save the adapter calls `navigator.storage.persist()`, and reports the result as a diagnostic, `store.persist_denied` when the browser refuses, without changing the behaviour of the persistence layout. Fails when the first explicit save does not call `persist()`, or a refusal is not reported as `store.persist_denied`, or a refusal changes the layout's behaviour.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_host_with_persistence_refused()].
do := [first_explicit_save()].
expect := [persist_called == true, persist_diagnostic == "store.persist_denied", layout_behaviour_changed == false].
```

#### AC-PER-662.2 — A cache write that fails for quota is skipped without error

- **Criterion:** A cache write that fails for quota is skipped without an error, because the cache is optional. Fails when a quota-failed cache write reports an error, or marks the project degraded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [cache_write_fails_for_quota()].
do := [write_cache_entry()].
expect := [cache_write_reports_error == false, project_degraded == false].
```

#### AC-PER-662.3 — Denied persistence is reported and warned through Notify

- **Criterion:** When `navigator.storage.persist()` is refused at the first save, the diagnostic `store.persist_denied` is reported and the UI warns through `eff:Notify`, and the save result equals the result of the same save when persistence is granted. Fails when no `store.persist_denied` diagnostic is reported, no `eff:Notify` is emitted, or the save result differs from the granted run.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("browser project saved to Opfs for the first time, navigator.storage.persist() refused")].
do := [cmd:project.save()].
expect := [persist_diagnostic == "store.persist_denied", notify_effects_emitted == 1, save_result == save_result_when_granted].
```

### 3.4 Scratch stores of unsaved projects

A project that has never been saved keeps its scratch pack in `<platform temporary directory>/eidovra-scratch/<project-text>.eidovra` (native) or in
`eidovra/drafts/<project-text>.eidovra` (browser). Draft packs count against the origin quota. They are kept until one
of three events: `project.save_as` moves the content to a chosen location and the draft is deleted; `project.close`
with `discard_scratch` deletes it after confirmation (`commands-project-document.md` §2); or `project.discard_recovery`
on a recovered draft. On startup the adapter lists `drafts/` and reports each draft as a recoverable project; a draft
is never deleted at startup, because it may hold the only copy of unsaved work. [checks: AC-PER-664.1, AC-PER-664.2, AC-PER-664.3, AC-PER-664.4, AC-PER-664.5, AC-PER-664.6, AC-PER-664.7]

The core names such a store as `StoreLocation::Scratch { project }` (`store-api.md` section 2). The boundary resolves that value to the native path or the browser draft file above; the path and the draft file name never enter the core.

### REQ-PER-664 — Draft packs are kept until an explicit discard, and startup never deletes one

- **Statement:** A project that has never been saved keeps its draft pack in the platform scratch location (native) or `eidovra/drafts` (browser), drafts count against the origin quota, a draft is deleted only by save-as, by close with `discard_scratch` after confirmation, or by discarding a recovered draft, and startup lists each draft as recoverable without deleting it.
- **Priority:** must

#### AC-PER-664.1 — An unsaved project keeps its draft at the scratch location

- **Criterion:** A project that has never been saved keeps its scratch pack at `<platform temporary directory>/eidovra-scratch/<project-text>.eidovra` on native platforms and at `eidovra/drafts/<project-text>.eidovra` in the browser. Fails when the draft of an unsaved project is kept at any other location on either platform.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_never_saved()].
do := [project.new(), locate_scratch_pack()].
expect := [native_scratch_path == native_temporary_path("eidovra-scratch", project_text()), browser_scratch_path == opfs_path("eidovra/drafts", project_text())].
```

#### AC-PER-664.2 — Draft packs count against the origin quota

- **Criterion:** Draft packs count against the origin quota. Fails when the bytes of a draft pack are not counted in the origin's storage use.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [draft_pack_present()].
do := [measure_origin_storage_use()].
expect := [draft_bytes_counted_in_origin_quota == true].
```

#### AC-PER-664.3 — Save-as moves the content and deletes the draft

- **Criterion:** `project.save_as` moves the content of a draft to the chosen location and deletes the draft. Fails when the content at the chosen location differs from the draft's content, or the draft still exists afterwards.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [unsaved_project_with_draft()].
do := [project.save_as(chosen_location())].
expect := [content_at_chosen_location == draft_content(), draft_exists_after == false].
```

#### AC-PER-664.4 — Close with `discard_scratch` deletes the draft after confirmation

- **Criterion:** `project.close` with `discard_scratch` deletes the draft after confirmation (`commands-project-document.md` §2). Fails when the draft still exists after a confirmed close with `discard_scratch`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [unsaved_project_with_draft(), discard_confirmed()].
do := [project.close(discard_scratch())].
expect := [draft_exists_after == false].
```

#### AC-PER-664.5 — Discarding a recovered draft deletes it

- **Criterion:** `project.discard_recovery` on a recovered draft deletes that draft. Fails when the recovered draft still exists after `project.discard_recovery`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recovered_draft_present()].
do := [project.discard_recovery()].
expect := [draft_exists_after == false].
```

#### AC-PER-664.6 — Startup lists each draft as a recoverable project

- **Criterion:** On startup the adapter lists `drafts/` and reports each draft as a recoverable project. Fails when a draft in `drafts/` is not reported, or is reported as something other than recoverable.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_draft_in_drafts_folder()].
do := [adapter_startup()].
expect := [reported_as_recoverable == drafts_listed, drafts_not_reported == 0].
```

#### AC-PER-664.7 — Startup deletes no draft

- **Criterion:** A draft is never deleted at startup, because it may hold the only copy of unsaved work. Fails when any draft file present before startup is absent after startup.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_draft_in_drafts_folder()].
do := [adapter_startup()].
expect := [draft_files_after_startup == draft_files_before_startup].
```

## 4. Locks and open modes

| Mode | Who | Native (Windows) | Native (POSIX) | Browser |
|---|---|---|---|---|
| `ReadWrite` | One writer per project file | `LockFileEx` exclusive on byte 0 of the pack, non-blocking; the handle is opened with `FILE_SHARE_READ \| FILE_SHARE_WRITE \| FILE_SHARE_DELETE` | `flock(LOCK_EX \| LOCK_NB)` on the pack | exclusive sync access handle |
| `ReadOnly` | Any number of readers, including while a writer runs | no lock; the file is opened with `FILE_SHARE_READ \| FILE_SHARE_WRITE \| FILE_SHARE_DELETE` | no lock | `getFile()` snapshot |
[checks: AC-PER-022.2, AC-PER-022.3, AC-PER-022.4, AC-PER-665.1, AC-PER-665.2]

In the browser, if a `ReadOnly` open of an `Opfs` store is refused by the browser with `NoModificationAllowedError` because another tab
holds the file under an exclusive sync access handle (the §3.2 snapshot read normally succeeds; a browser that blocks it is covered here), the adapter returns the refusal as `err:store.locked` (no `holder` detail). A
`ReadOnly` open of a `BrowserHandle` pick never meets a lock, because the picked file is not an origin-private file. [checks: AC-PER-665.4, AC-PER-665.5]

A writer that cannot take its lock fails with `err:store.locked` (details: `holder` when the platform reports it). With
`wait_lock_ms > 0` the adapter retries until that many milliseconds have elapsed, then fails with the same code. The
headless CLI maps `err:store.locked` to exit code 4 (`automation/headless.md`). A read-only open is always allowed, except for the browser refusal above; its
commands fail with `err:store.read_only` (exit code 2 in the CLI). [checks: AC-PER-665.6, AC-PER-665.7, AC-PER-665.8, AC-PER-665.9, AC-PER-022.1]

**Handover on native replacement.** The writer creates the staging file, syncs it, takes the exclusive lock on the
staging file, and only then renames it over the pack (`pack-format.md` §8.2). The lock is held on the inode that becomes
the pack, so no other process can lock the new pack between the rename and the writer's switch of handle. The writer
closes its handle to the old file after the switch. A process that opens the pack path during the rename sees either the
old file (locked by the writer until its close) or the new file (locked by the writer); in both cases it gets
`err:store.locked` if it asks for write access. [checks: AC-PER-024.2, AC-PER-024.1]

Locks are released by the operating system when the handle closes or the process ends. No lock file is created, so
no stale lock can remain after a crash. [checks: AC-PER-022.7, AC-PER-022.8]

### REQ-PER-022 — At most one writer per project file

- **Statement:** At any moment at most one writer holds the write lock of a pack or directory, and a writer that holds the lock sees the file's records only through its own appends and the verified scan.
- **Priority:** must

#### AC-PER-022.1 — Exclusion

- **Criterion:** For 1,000 generated interleavings of two processes opening one pack read-write, exactly one open succeeds at each instant and the other fails with `err:store.locked`, and no two writers produce overlapping record sequences; 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, two_process_interleaving(pack, read_write))].
do := [interleave(open_read_write(process_a), open_read_write(process_b))].
expect := [concurrent_successful_opens_at_each_instant() == 1, failed_open_result == Err("store.locked"), overlapping_writer_records() == 0].
```

#### AC-PER-022.2 — Windows ReadWrite takes an exclusive, non-blocking LockFileEx lock on byte 0

- **Criterion:** On Windows, a `ReadWrite` open takes `LockFileEx` exclusive on byte 0 of the pack, non-blocking, with the handle opened with `FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE`; a second `ReadWrite` open of the same pack gets `err:store.locked`. Fails when the lock is shared, taken on another byte, blocking, or built with other share flags, or the second open succeeds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [windows_host(), pack_open_read_write_by_process_a()].
do := [process_b_open_read_write(pack)].
expect := [lock_kind == "exclusive", lock_offset == 0, lock_blocking == false, share_flags == "read_write_delete", process_b_result == Err("store.locked")].
```

#### AC-PER-022.3 — POSIX ReadWrite takes `flock(LOCK_EX | LOCK_NB)` on the pack

- **Criterion:** On POSIX a `ReadWrite` open takes `flock(LOCK_EX | LOCK_NB)` on the pack, so one writer per project file; a second `ReadWrite` open gets `err:store.locked`. Fails when the lock is not an exclusive non-blocking `flock`, or the second open succeeds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [posix_host(), pack_open_read_write_by_process_a()].
do := [process_b_open_read_write(pack)].
expect := [flock_operation == "LOCK_EX | LOCK_NB", process_b_result == Err("store.locked")].
```

#### AC-PER-022.4 — Browser ReadWrite takes an exclusive sync access handle

- **Criterion:** A `ReadWrite` open in the browser takes an exclusive sync access handle on the pack file. Fails when the handle is not exclusive, or a second handle on the same file is granted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_pack_file()].
do := [open_read_write_in_browser()].
expect := [handle_kind == "sync_access_exclusive", second_handle_result == Err("store.locked")].
```

#### AC-PER-022.5 — Writable browser opens use the sync access handle in a dedicated worker

- **Criterion:** Writable opens in the browser use `FileSystemSyncAccessHandle`, which exists only in dedicated workers, and the OPFS adapter runs in such a worker. Fails when a writable open obtains its handle outside a dedicated worker.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_adapter_started()].
do := [open_read_write_in_browser()].
expect := [handle_obtained_in_dedicated_worker == true, handle_obtained_on_main_thread == false].
```

#### AC-PER-022.6 — A second `createSyncAccessHandle` on the same file fails as `err:store.locked`

- **Criterion:** While an open handle holds a file, a second `createSyncAccessHandle` on that file fails, and the adapter reports it as `err:store.locked`. Fails when the second call returns a handle, or the adapter reports another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sync_access_handle_held_by_first_tab()].
do := [create_sync_access_handle_on_same_file()].
expect := [second_handle_result == Err("store.locked")].
```

#### AC-PER-022.7 — The operating system releases a lock when its handle closes or its process ends

- **Criterion:** Locks are released by the operating system when the holding handle closes or the holding process ends. Fails when a lock remains held after its handle is closed, or after its process has ended.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [process_holding_pack_lock()].
do := [close_lock_handle(), end_holding_process()].
expect := [lock_released_on_handle_close == true, lock_released_on_process_end == true].
```

#### AC-PER-022.8 — No lock file means no stale lock after a crash

- **Criterion:** No lock file is created for a writer lock, so after a writer process crashes its successor can open read-write without `err:store.locked`. Fails when a lock file is created, or the successor's read-write open is refused after the crash.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [writer_crashes_while_holding_lock()].
do := [open_read_write_after_crash()].
expect := [lock_file_created == false, successor_open_result == Ok()].
```

### REQ-PER-024 — The lock is never unheld during replacement

- **Statement:** During compaction replacement the pack path is always locked by the writer or by no process that could append; no second writer opens the new pack read-write while the first writer is still active.
- **Priority:** must

#### AC-PER-024.1 — Handover window

- **Criterion:** For 500 generated compactions with a second process attempting a read-write open at every step of the replacement (before the lock on the staging file, after the rename, and after the switch), the second open returns `err:store.locked` in every attempt that happens while the writer is active and succeeds only after the writer closes, in 100% of attempts.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(500, compaction)].
do := [second_process_open_read_write(at_before_staging_lock()), second_process_open_read_write(at_after_rename()), second_process_open_read_write(at_after_switch())].
expect := [every_attempt_while_writer_active_result == Err("store.locked"), every_attempt_after_writer_close_result == Ok()].
```

#### AC-PER-024.2 — A process opening the pack during the rename gets `err:store.locked` for write access

- **Criterion:** A process that opens the pack path during the rename of a compaction sees either the old file or the new file, and in both cases it gets `err:store.locked` if it asks for write access. Fails when such a process gets a writable handle, or an error other than `err:store.locked`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [compaction_in_progress()].
do := [second_process_open_read_write(at_rename())].
expect := [open_during_rename_result == Err("store.locked"), writable_handle_obtained == false].
```

#### AC-PER-024.3 — A rename delayed by a scanner is retried up to the limit, then the compaction fails

- **Criterion:** A rename-based replacement that is delayed by a scanner is retried for up to `REPLACE_RETRY_MS` = 2,000 ms, then fails the compaction with `err:store.compaction_failed`, and the old pack is kept. Fails when the retry runs longer than `REPLACE_RETRY_MS`, or the compaction fails with another code, or the old pack is not kept.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [rename_blocked_by_scanner_for_the_whole_retry_window()].
do := [compact()].
expect := [limit.replace_retry_ms == 2000, retry_elapsed_ms =< limit.replace_retry_ms, compaction_result == Err("store.compaction_failed"), old_pack_kept == true].
```

### REQ-PER-665 — Read-only opens take no lock, and a writer that cannot lock fails with `err:store.locked`

- **Statement:** A read-only open takes no lock and succeeds while a writer runs, except that a browser refusal is reported as `err:store.locked`; a writer with `wait_lock_ms` greater than 0 retries until that many milliseconds have elapsed and then fails with `err:store.locked`, which the headless CLI maps to exit code 4; and the commands of a read-only open fail with `err:store.read_only`, exit code 2 in the CLI.
- **Priority:** must

#### AC-PER-665.1 — A native ReadOnly open takes no lock while a writer runs

- **Criterion:** A native `ReadOnly` open takes no lock, and any number of such readers can be open while a writer runs. Fails when a `ReadOnly` open takes a lock, or is refused while a writer holds the pack.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_writer_holds_pack(), native_readers_open_read_only()].
do := [open_one_more_read_only_reader()].
expect := [reader_opened == true, lock_taken_by_reader == false].
```

#### AC-PER-665.2 — A browser ReadOnly open reads a `getFile()` snapshot without a lock

- **Criterion:** A browser `ReadOnly` open uses `getFile()` and reads a snapshot, and takes no lock. Fails when the open reads the file through a sync access handle, or takes a lock.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_pack_held_by_writer_handle()].
do := [open_read_only_in_browser()].
expect := [read_source == "getFile_snapshot", lock_taken == false].
```

#### AC-PER-665.3 — A browser read-only open takes no lock and never truncates

- **Criterion:** Browser read-only opens use `getFile()`, take no lock, and never truncate the file (`pack-format.md` §7 rule 2). Fails when a read-only open takes a lock or issues a truncation of the file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_pack_file()].
do := [open_read_only_in_browser()].
expect := [lock_taken == false, truncations_issued == 0].
```

#### AC-PER-665.4 — A browser refusal of a ReadOnly open is reported as `err:store.locked` without holder detail

- **Criterion:** When the browser refuses a `ReadOnly` open of an `Opfs` store with `NoModificationAllowedError` because another tab holds the file under an exclusive sync access handle, the adapter returns `err:store.locked` with no `holder` detail. Fails when the refusal is returned with another code, or carries a `holder` detail.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_store_held_by_other_tab_refusing_snapshot_read()].
do := [open_read_only_in_browser()].
expect := [open_result == Err("store.locked"), holder_detail_present == false].
```

#### AC-PER-665.5 — A ReadOnly open of a browser handle pick never meets a lock

- **Criterion:** A `ReadOnly` open of a `BrowserHandle` pick never meets a lock, because the picked file is not an origin-private file. Fails when the open of a picked file is refused with `err:store.locked` or takes a lock.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_handle_pick_held_by_another_tab()].
do := [open_read_only_of_browser_handle()].
expect := [open_result \== Err("store.locked"), lock_met == false].
```

#### AC-PER-665.6 — A writer with `wait_lock_ms` retries until the wait has elapsed, then fails with `err:store.locked`

- **Criterion:** A writer with `wait_lock_ms` greater than 0 whose lock is held elsewhere retries until that many milliseconds have elapsed, then fails with `err:store.locked`. Fails when the failure is returned before `wait_lock_ms` has elapsed, or the code is not `err:store.locked`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [lock_held_elsewhere_for_the_whole_wait()].
do := [open_read_write(wait_lock_ms(wait_ms))].
expect := [open_result == Err("store.locked"), elapsed_ms >= wait_ms, retries_attempted >= 1].
```

#### AC-PER-665.7 — The headless CLI maps `err:store.locked` to exit code 4

- **Criterion:** The headless CLI maps `err:store.locked` to exit code 4 (`automation/headless.md`). Fails when the CLI exits with any other code for `err:store.locked`.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(headless_exit_code(Err("store.locked")) == 4).
evidence := concrete.
```

#### AC-PER-665.8 — A native read-only open is allowed while a writer holds the lock

- **Criterion:** A native read-only open is allowed while a writer holds the lock (the browser refusal of AC-PER-665.4 is the only exception). Fails when a native read-only open is refused while a writer holds the lock.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_store_with_writer_holding_lock()].
do := [open_read_only_native()].
expect := [open_result == Ok()].
```

#### AC-PER-665.9 — Store commands of a read-only open fail with `err:store.read_only`, exit code 2 in the CLI

- **Criterion:** The commands of a read-only open fail with `err:store.read_only`, which is exit code 2 in the CLI. Fails when a store command of a read-only open succeeds, or fails with another code, or the CLI exits with a code other than 2.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [read_only_open_of_store()].
do := [run_store_write_command_from_cli()].
expect := [command_result == Err("store.read_only"), cli_exit_code == 2].
```

## 5. Degraded projects

A project becomes **degraded** when an append, sync or compaction returns a write failure after the transition has already
stored the command's state change (ARCH `runtime.md` R3 orders effects after the state is stored, so a failing write
cannot roll the state back). The failed batch is kept in the binding as `pending` (`store-api.md` §5, ADR-0865). A
degraded project: [checks: AC-PER-023.3, AC-PER-023.1]

- keeps its in-memory state and continues to answer queries;
- refuses every further command that would create a revision, or a store record, with `err:project.degraded` (details:
  `project`, `cause`);
- still accepts `project.save_as` to a new location, which writes the reachable closure of the current state, with the
  pending batch passed as `extra_records` (`store-api.md` §2);
- reports the cause in the diagnostics ring (`diag` namespace, ARCH).
[checks: AC-PER-023.4, AC-PER-023.5, AC-PER-023.6]

Only `project.save_as` leaves the degraded state, because it establishes a new complete store. The degraded flag and the
pending batch are session state (`store-api.md` §5), not persisted. [checks: AC-PER-023.7, AC-PER-023.8]

### REQ-PER-023 — Failed writes are never silent

- **Statement:** After a failed write the project is degraded (§5); the batch that failed is retained as pending; every command that would write is refused until `project.save_as` completes; and the store written by `project.save_as` holds exactly the state at the failure.
- **Priority:** must

#### AC-PER-023.1 — No silent divergence

- **Criterion:** For 1,000 generated runs with a write failure injected at a random step, after the failure every command that would create a revision returns `err:project.degraded`, and the store written by `save_as` reopens to the state current at the failure (`ProjectState` equal, every head equal), in 100% of runs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, run_with_injected_write_failure(random_step))].
do := [each_revision_creating_command(), project.save_as(new_location)].
expect := [every_revision_command_result == Err("project.degraded"), reopened_state_after_save_as == state_at_failure, reopened_heads_after_save_as == heads_at_failure].
```

#### AC-PER-023.2 — A `QuotaExceededError` from a browser write is `err:store.write_failed` and degrades the project

- **Criterion:** A `QuotaExceededError` from any browser write is reported as `err:store.write_failed` with reason `quota_exceeded`, and the project then becomes degraded (§5). Fails when the write reports another code or reason, or the project is not degraded after the failure.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_write_raises_quota_exceeded_error()].
do := [write_record()].
expect := [write_result == Err("store.write_failed"), write_failure_reason == "quota_exceeded", project_degraded == true].
```

#### AC-PER-023.3 — The failed batch of a degraded project is kept as pending

- **Criterion:** When an append, sync or compaction returns a write failure after the transition has stored the command's state, the failed batch is kept in the binding as `pending` (`store-api.md` §5, ADR-0865). Fails when the batch that failed is absent from the binding's pending batch after the write failure.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [append_fails_after_state_change_stored()].
do := [command_that_writes()].
expect := [binding_pending_batch == failed_batch(), project_degraded == true].
```

#### AC-PER-023.4 — A degraded project keeps its in-memory state and answers queries

- **Criterion:** A degraded project keeps its in-memory state and continues to answer queries. Fails when a query on a degraded project is refused, or the in-memory state changes because of the degradation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [degraded_project()].
do := [each_query()].
expect := [queries_answered == true, in_memory_state_changed == false].
```

#### AC-PER-023.5 — A degraded project refuses every revision-creating or record-creating command

- **Criterion:** A degraded project refuses every further command that would create a revision, or a store record, with `err:project.degraded`, whose details are `project` and `cause`. Fails when such a command succeeds, or is refused with another code, or the error lacks the `project` or `cause` details.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [degraded_project(), each_command_creating_revision_or_store_record()].
do := [run_each_command()].
expect := [each_result == Err("project.degraded"), error_detail_project_present == true, error_detail_cause_present == true].
```

#### AC-PER-023.6 — A degraded project reports its cause in the diagnostics ring

- **Criterion:** A degraded project reports the cause of the degradation in the diagnostics ring, in the `diag` namespace. Fails when no entry with the cause is in the `diag` namespace of the diagnostics ring after the degradation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [degraded_project_by_write_failure()].
do := [read_diagnostics_namespace("diag")].
expect := [diagnostics_contains_cause == true].
```

#### AC-PER-023.7 — Only `project.save_as` leaves the degraded state

- **Criterion:** Only `project.save_as` leaves the degraded state, because it establishes a new complete store: every other command leaves the project degraded, and `project.save_as` clears the state. Fails when a command other than `project.save_as` clears the degraded state, or `project.save_as` completes and leaves the project degraded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [degraded_project()].
do := [each_command_other_than_save_as(), project.save_as(new_location())].
expect := [degraded_after_other_commands == true, degraded_after_save_as == false].
```

#### AC-PER-023.8 — The degraded flag and the pending batch are not persisted

- **Criterion:** The degraded flag and the pending batch are session state (`store-api.md` §5), so a degraded project that is saved and then reopened has neither the flag nor the pending batch. Fails when the reopened project is degraded, or has a pending batch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [degraded_project_with_pending_batch()].
do := [save_as(new_location()), reopen_project()].
expect := [degraded_after_reopen == false, pending_batch_after_reopen == none()].
```

### TEST-PER-660 — Layout selection by path form

- **Verifies:** AC-PER-660.1, AC-PER-660.2, AC-PER-660.3, AC-PER-660.4, AC-PER-660.5, AC-PER-660.6, AC-PER-660.7
- **Method:** property for AC-PER-660.1; integration for the other opens, save-as and OPFS storage cleared

### TEST-PER-661 — Directory commit point, write order and crash states

- **Verifies:** AC-PER-661.1, AC-PER-661.2, AC-PER-661.3, AC-PER-661.4, AC-PER-661.5, AC-PER-661.6, AC-PER-661.7, AC-PER-661.8, AC-PER-661.9, AC-PER-661.10, AC-PER-661.11, AC-PER-661.12, AC-PER-661.13
- **Method:** integration (scripted directory commits with injected crashes and trace of file operations)

### TEST-PER-662 — Browser persistence request and optional cache writes

- **Verifies:** AC-PER-662.1, AC-PER-662.2, AC-PER-662.3
- **Method:** integration (browser host double with persistence refused and quota failures)

### TEST-PER-663 — Browser compaction handover

- **Verifies:** AC-PER-663.1, AC-PER-663.2, AC-PER-663.3, AC-PER-663.4, AC-PER-663.5
- **Method:** integration (compaction with and without `move()`, a second tab taking the handle between steps)

### TEST-PER-664 — Draft packs of unsaved projects

- **Verifies:** AC-PER-664.1, AC-PER-664.2, AC-PER-664.3, AC-PER-664.4, AC-PER-664.5, AC-PER-664.6, AC-PER-664.7
- **Method:** integration (save-as, close with discard, discard of a recovered draft, startup listing)

### TEST-PER-665 — Lock-free reads, lock failures and read-only refusals

- **Verifies:** AC-PER-665.1, AC-PER-665.2, AC-PER-665.3, AC-PER-665.4, AC-PER-665.5, AC-PER-665.6, AC-PER-665.7, AC-PER-665.8, AC-PER-665.9
- **Method:** integration for AC-PER-665.1 to AC-PER-665.6, AC-PER-665.8 and AC-PER-665.9; unit for AC-PER-665.7 (exit code mapping)

### TEST-PER-666 — Platform path mapping, case rule and wasm32 boundary

- **Verifies:** AC-PER-666.1, AC-PER-666.2, AC-PER-666.3, AC-PER-666.4
- **Method:** integration for AC-PER-666.1 to AC-PER-666.3; static-analysis for AC-PER-666.4 (crate graph and source search)

### TEST-PER-667 — Adapter verification, symbolic links and credentials

- **Verifies:** AC-PER-667.1, AC-PER-667.2, AC-PER-667.3
- **Method:** integration (corrupted bytes on disk and in OPFS, symbolic link at the directory-form path, layout writes with an agent token)

### TEST-PER-668 — Equivalence conversion and append, quota and pending behaviour

- **Verifies:** AC-PER-020.2, AC-PER-021.2, AC-PER-021.3, AC-PER-021.4
- **Method:** integration

### TEST-PER-669 — Lock primitives per platform and lock release

- **Verifies:** AC-PER-022.2, AC-PER-022.3, AC-PER-022.4, AC-PER-022.5, AC-PER-022.6, AC-PER-022.7, AC-PER-022.8
- **Method:** integration (two processes or tabs on one pack, process end and crash)

### TEST-PER-670 — Degraded projects and failed writes

- **Verifies:** AC-PER-023.2, AC-PER-023.3, AC-PER-023.4, AC-PER-023.5, AC-PER-023.6, AC-PER-023.7, AC-PER-023.8
- **Method:** integration (write failure injection, degraded command refusals, save-as and reopen)

### TEST-PER-671 — Handover window and replacement retry

- **Verifies:** AC-PER-024.2, AC-PER-024.3
- **Method:** integration (second process open during the rename; scanner delay on the rename)

## 6. Platform notes

- **Paths.** Native stores are named in the core by `StoreLocation::Native { token }` (`store-api.md` §2); the adapter maps each token to a UTF-8 path. Windows long paths (over 260 characters) require the
  `\\?\` prefix, which the adapter adds. Path text never enters the core or any record.
- **Case.** Windows and macOS file systems are case-insensitive. Directory-form file names are lowercase hex or lowercase
  text; the adapter never creates two names that differ only by case.
- **Antivirus and indexers.** A replacement by rename can be delayed by scanners. The adapter retries the rename for up to
  `REPLACE_RETRY_MS` = 2,000 ms, then fails the compaction with `err:store.compaction_failed` and keeps the old pack.
- **wasm32.** The core compiles for wasm32 (crate-graph §5). The OPFS adapter is the only code that touches browser
  storage. Size bounds of wasm32 are in `pack-format.md` §8.3.
[checks: PC-C4-32, AC-PER-666.1, AC-PER-666.2, AC-PER-666.3, AC-PER-024.3, AC-PER-666.4]

### REQ-PER-666 — Native paths stay in the adapter, names never differ by case, and the core is browser-free

- **Statement:** The native adapter maps each store token to a UTF-8 path and adds the `\\?\` prefix to Windows paths longer than 260 characters, path text never enters the core or a record, directory-form names are lowercase and never differ only by case, and the core compiles for wasm32 with the OPFS adapter as the only code that touches browser storage.
- **Priority:** must

#### AC-PER-666.1 — Windows paths over 260 characters get the long-path prefix

- **Criterion:** On Windows the adapter adds the `\\?\` prefix to a native path longer than 260 characters. Fails when a path longer than 260 characters is used without the prefix.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [windows_host(), native_path_longer_than_260_characters()].
do := [native_open(native_path_longer_than_260_characters())].
expect := [adapter_added_long_path_prefix == true].
```

#### AC-PER-666.2 — Path text never enters the core or any record

- **Criterion:** Native path text never enters the core or any record. Fails when a record or a core value written by a command contains the native path text of the store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_store_at_known_path()].
do := [run_commands_that_write_records()].
expect := [path_text_in_core == false, path_text_in_records == false].
```

#### AC-PER-666.3 — Directory-form names are lowercase and never differ only by case

- **Criterion:** Directory-form file names are lowercase hex or lowercase text, and the adapter never creates two names that differ only by case, including on case-insensitive file systems. Fails when a created name contains an uppercase letter, or two created names differ only by case.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [directory_form_on_case_insensitive_file_system()].
do := [create_directory_form_entries()].
expect := [all_names_lowercase == true, names_differing_only_by_case == 0].
```

#### AC-PER-666.4 — The core builds for wasm32, and only the OPFS adapter touches browser storage

- **Criterion:** The core compiles for wasm32 (crate-graph §5), and the OPFS adapter is the only code that touches browser storage. Fails when the core fails to compile for wasm32, or a source file outside `eidovra-store-opfs` uses a browser storage API.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(core_builds_for_wasm32())
    & all(F, source_file, holds(touches_browser_storage(F)) => holds(crate_of(F) == opfs_adapter())).
evidence := [static("crate-graph section 5: the core builds for wasm32"), static("source search for browser storage APIs")].
```

## 7. Security considerations

- The adapters trust nothing read from disk or OPFS: every byte is verified by `pack-format.md` §7 or the directory checks
  of §2 before the core sees it.
- The native adapter never follows a symbolic link when creating the directory form, and creates all files with
  owner-only permissions where the platform supports them.
- No layout stores a credential. Agent tokens are never persisted (MCP `agent-sessions.md`, INV-MCP-001).
[checks: AC-PER-667.1, AC-PER-667.2, AC-PER-667.3]

### REQ-PER-667 — Adapters verify every byte, never follow a symbolic link, and store no credential

- **Statement:** The adapters verify every byte read from disk or OPFS (`pack-format.md` §7, or the directory checks of §2) before the core sees it, the native adapter never follows a symbolic link when it creates the directory form and creates its files with owner-only permissions where the platform supports them, and no layout stores a credential.
- **Priority:** must

#### AC-PER-667.1 — Every byte read is verified before the core sees it

- **Criterion:** The adapters verify every byte read from disk or OPFS by `pack-format.md` §7 or the directory checks of §2 before the core sees it. Fails when the core receives a byte that failed those checks, from disk or from OPFS.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_corrupted_byte_on_disk(), each_corrupted_byte_in_opfs()].
do := [adapter_reads_store()].
expect := [core_received_unverified_bytes == false].
```

#### AC-PER-667.2 — The native adapter does not follow a symbolic link and uses owner-only permissions

- **Criterion:** The native adapter never follows a symbolic link when creating the directory form, and creates all files with owner-only permissions where the platform supports them. Fails when the directory form is created through a symbolic link, or a created file is readable by others where owner-only permissions are supported.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [symbolic_link_at_directory_form_path()].
do := [create_directory_form()].
expect := [symbolic_link_followed == false, file_permissions_owner_only_where_supported == true].
```

#### AC-PER-667.3 — No layout stores a credential

- **Criterion:** No layout stores a credential, and agent tokens are never persisted (MCP `agent-sessions.md`, INV-MCP-001). Fails when any layout file written by a command contains a credential or an agent token.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_layout_form(), agent_session_with_token()].
do := [save_project_with_agent_session()].
expect := [credential_stored_in_any_layout == false, agent_token_persisted == false].
```

## 8. Edge cases

- A pack and a directory of the same base name (`x.eidovra` and `x.eidovra.d`) are different paths. Save-as to an
  existing path requires `force` (`commands-project-document.md` §2).
- A directory form whose `commit` names a missing object: `err:store.object_missing` for that branch; the branch is
  shown as unavailable and the rest of the project opens (§2.2).
- OPFS storage cleared by the user between sessions: the next open reports `err:store.not_found`.
[checks: PC-C4-33, AC-PER-660.6, AC-PER-660.7]

## 9. Testing

TEST-PER-020 to TEST-PER-024 in `tests.md`.

## 10. Acceptance criteria

REQ-PER-020 to REQ-PER-024 (§2, §3, §4, §5).

## References

- WHATWG File System Standard, https://fs.spec.whatwg.org/
- MDN, Origin private file system, https://developer.mozilla.org/docs/Web/API/File_System_API/Origin_private_file_system
- MDN, `FileSystemSyncAccessHandle`, https://developer.mozilla.org/docs/Web/API/FileSystemSyncAccessHandle
- MDN, `StorageManager.persist()`, https://developer.mozilla.org/docs/Web/API/StorageManager/persist
- Microsoft, `LockFileEx`, https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-lockfileex
- Microsoft, `CreateFileW` share modes, https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-createfilew
- POSIX `flock(2)`, https://man7.org/linux/man-pages/man2/flock.2.html
