# Store requests: folder writes, audit appends and browser handles

Owner: PER. These are the `StoreRequest` variants `WriteFolder` and `AppendAudit` and the conversion of a file pick into a
`StoreLocation::BrowserHandle`. The variant lists are in `store-api.md` §2; the purposes and the result routing are in
`store-api.md` §3. Contract basis: contracts §5 (`Effect::Store`), §15 (persistence is a store behind effects), and the
export and security documents named in each section.

### type:StoreFile — One file of a folder write

- **Owner:** PER

```rust
pub struct StoreFile {
    pub path: String,       // '/'-separated, relative to the folder; no '..', no leading '/', no empty segment, no duplicate
    pub bytes: Vec<u8>,     // the complete file
    pub sha256: [u8; 32],   // SHA-256 of bytes (FIPS 180-4), the same rule as PLAT's FileWriteEntry (platforms/types.md §2)
}
```

## 1. Folder writes (`WriteFolder`)

`WriteFolder` is the browser route of `cmd:export.write` (`export/compile-pipeline.md`, `ExportDestination::BrowserStorage`). The
request carries every file, so the adapter needs no core state (REQ-PER-026). `folder` names `eidovra/exports/<folder>/`
(`layouts.md` §3.1) and must match `[a-z0-9._-]{1,128}`; otherwise `err:store.location_invalid`. `files` are in package order.
The origin-private file system moves single files only, so the adapter writes the folder directly, under this protocol: [checks: PC-C4-62, AC-PER-116.2]

1. Before any write, recompute the SHA-256 of every file. A mismatch returns `err:store.corrupt` (details `path`) and writes nothing.
2. If the folder exists and `overwrite` is false, return `err:store.target_exists` (details `folder`) before any write.
3. Create the folder when absent. For each file in order, write it through `createWritable()`, call `close()`, read it back
   and verify its SHA-256 before the next file.
4. On the first failure, remove the entries this request created (the files, and the folder if this request created it). If
   every removal succeeds, the destination is unchanged and the result is `err:store.write_failed` (details `reason`, `path`).
   If a removal fails, the result is `err:store.write_partial` (details `written`, the paths that remain, and `failed`, the
   path that failed), and the write is not atomic.
5. With `overwrite` true, a file replaced before a failure is not restored. That case is always `err:store.write_partial`, with
   the replaced paths in `written`.
6. Success returns `FolderWritten { files_written, bytes_written, atomic: false }`.
[checks: AC-PER-116.3, AC-PER-116.4, AC-PER-116.5, AC-PER-116.6, AC-PER-116.7, AC-PER-116.8]

The export command maps these codes to its own `err:export.*` codes; `export/compile-pipeline.md` owns that mapping.

### REQ-PER-116 — A folder write never reports success for an unverified file

- **Statement:** A `WriteFolder` request leaves the destination unchanged, or reports `err:store.write_partial` with the entries
  that remain. It reports success only after every file has been read back and matched its SHA-256.
- **Priority:** must

#### AC-PER-116.1 — Folder write protocol

- **Criterion:** For 2,000 generated folder writes, with a failure injected at every file position and with an existing folder
  under both `overwrite` values, the destination is unchanged or the result is `err:store.write_partial` naming every remaining
  entry, and a success is returned only when every file read back with its SHA-256; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(W, folder_write,
        holds(destination_unchanged(W) or (write_result(W) == Err("store.write_partial") and remaining_entries(W) == all_remaining_entries(W)))
        & (holds(write_result(W) == Ok()) => holds(every_file_read_back_sha256_matches(W)))).
evidence := sampled(gen.FolderWrite, 2000).
```

#### AC-PER-116.2 — Folder name pattern and package order

- **Criterion:** A `WriteFolder` request is refused with `err:store.location_invalid` exactly when its `folder` does not match `[a-z0-9._-]{1,128}`, and its `files` are written in package order. Fails when a `folder` matching the pattern is refused with `err:store.location_invalid`, when a `folder` not matching it is not refused with that code, or when a file is written out of package order.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, folder_write_request,
        holds(folder_name_matches(folder(W), "[a-z0-9._-]{1,128}") == (write_result(W) \== Err("store.location_invalid")))
        & holds(files_written_in_order(W) == files(W))).
evidence := universal.
```

#### AC-PER-116.3 — Hashes recomputed before any write

- **Criterion:** Before any write, the adapter recomputes the SHA-256 of every file of a `WriteFolder`; a mismatch returns `err:store.corrupt` with details `path` and writes nothing. Fails when a file is written before every hash is recomputed, when a mismatch returns another code or other details, or when any entry is written after a mismatch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [write_folder_request(files(F1, F2_with_wrong_sha256))].
do := [run_write_folder()].
expect := [hashes_recomputed_before_first_write == true, result == Err("store.corrupt"), details_path == "F2", entries_written == 0].
```

#### AC-PER-116.4 — Existing folder without overwrite

- **Criterion:** When the folder exists and `overwrite` is false, `WriteFolder` returns `err:store.target_exists` with details `folder` before any write. Fails when the code differs, when the details do not name `folder`, or when any file is written first.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [folder_exists("x")].
do := [write_folder_without_overwrite(folder("x"), files)].
expect := [result == Err("store.target_exists"), details_folder == "x", writes_before_result == 0].
```

#### AC-PER-116.5 — Each file closed and read back before the next

- **Criterion:** For each file in order, the adapter writes it through `createWritable()`, calls `close()`, reads it back and verifies its SHA-256, all before the next file is written. Fails when the operations on a file do not come in that order, or when the next file starts before the previous one is verified.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [write_folder_request(files(F1, F2))].
do := [run_write_folder()].
expect := [operation_sequence == [create_writable("F1"), close("F1"), read_back("F1"), create_writable("F2"), close("F2"), read_back("F2")]].
```

#### AC-PER-116.6 — First failure removes created entries

- **Criterion:** On the first failure the adapter removes the entries this request created; if every removal succeeds the destination is unchanged and the result is `err:store.write_failed` with details `reason` and `path`, and if a removal fails the result is `err:store.write_partial` with details `written`, the paths that remain, and `failed`, the path that failed. Fails when a created entry remains after successful removals, when the destination changes after `write_failed`, when `write_failed` is returned although a removal failed, or when `write_partial` is returned although every removal succeeded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [write_folder_request(files), fault_at_file_position(2)].
do := [run_write_folder_with_removal("succeeds"), run_write_folder_with_removal("fails_for_F1")].
expect := [first_result == Err("store.write_failed"), first_destination_unchanged == true, first_details == ["reason", "path"], second_result == Err("store.write_partial"), second_details == ["written", "failed"]].
```

#### AC-PER-116.7 — Replaced file with overwrite true

- **Criterion:** With `overwrite` true, a file replaced before a failure is not restored, and that case is always `err:store.write_partial` with the replaced paths listed in `written`. Fails when a replaced file is restored, when such a case returns `err:store.write_failed`, or when a replaced path is missing from `written`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [folder_exists("x"), write_folder_request_overwrite_true(files), fault_after_replacement_at_position(2)].
do := [run_write_folder()].
expect := [replaced_file_restored == false, result == Err("store.write_partial"), written_contains_replaced_paths == true].
```

#### AC-PER-116.8 — Success returns FolderWritten

- **Criterion:** A successful `WriteFolder` returns `FolderWritten { files_written, bytes_written, atomic: false }`. Fails when a successful write returns any other value, or sets `atomic` to true.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, folder_write_request,
        holds(write_succeeds(W)) => holds(write_result(W) == Ok(FolderWritten(files_written(W), bytes_written(W), false)))).
evidence := universal.
```

### TEST-PER-732 — Folder write name, order and result
- **Verifies:** AC-PER-116.2, AC-PER-116.8
- **Method:** property

### TEST-PER-733 — Folder write protocol
- **Verifies:** AC-PER-116.3, AC-PER-116.4, AC-PER-116.5, AC-PER-116.6, AC-PER-116.7
- **Method:** integration

## 2. Audit appends (`AppendAudit`)

The boundary writes each `type:SecurityAuditRecord` (`security/audit-and-secrets.md` §2.1) with
`StoreRequest::AppendAudit { record, purpose: Audit }` to `StoreLocation::Audit`, the directory `audit` of that document's rule A1.
The adapter appends the record to the current audit file, flushes it, and returns `AuditAppended { hash }` with `hash` equal to
`record.hash`. The append is synchronous (SEC rule A5): the adapter completes the write before it returns, and the runtime waits
for the result before it stores the new session state (`runtime.md` §2, rule R3a; SEC rule A7). A failed append returns
`err:store.write_failed` (details `reason`). An audit append is never part of an undo group: it is not a revision, it moves no
branch head, and it touches no project store. [checks: AC-PER-117.2, AC-PER-117.3, AC-PER-117.4]

### REQ-PER-117 — An audit append is durable before its result is used

- **Statement:** `AppendAudit` returns `AuditAppended` only after the record is written and flushed; a crash leaves the audit file
  holding a prefix of the appended records whose hashes chain.
- **Priority:** must

#### AC-PER-117.1 — Audit crash prefix

- **Criterion:** For 10,000 generated audit sequences with a crash injected at every byte offset of the audit file, after reopen
  the file holds a prefix of the appended records with consistent `prev_hash` links, and every append that returned
  `AuditAppended` is in that prefix; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(A, audit_crash_sequence,
        holds(reopened_file_is_prefix_of_appended(A) and prev_hash_links_consistent(A))
        & holds(successful_appends_in_prefix(A) == successful_appends(A))).
evidence := sampled(gen.AuditCrashSequence, 10000).
```

#### AC-PER-117.2 — Boundary request and audit append result

- **Criterion:** The boundary sends `AppendAudit { record, purpose: Audit }` to `StoreLocation::Audit` for each `SecurityAuditRecord`, and the adapter appends the record, flushes it, and returns `AuditAppended` with `hash` equal to `record.hash`. Fails when the request names another location or purpose, when the record is not flushed before the result is returned, or when the returned hash differs from `record.hash`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [security_audit_record("R1")].
do := [boundary_writes_audit_record("R1")].
expect := [request_location == Audit(), request_purpose == Audit(), flushed_before_result == true, audit_appended_hash == record_hash("R1")].
```

#### AC-PER-117.3 — Failed audit append

- **Criterion:** A failed audit append returns `err:store.write_failed` with details `reason`. Fails when the code differs, or when the `reason` detail is absent.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [audit_file_unwritable()].
do := [append_audit_record("R1")].
expect := [result == Err("store.write_failed"), reason_detail_present == true].
```

#### AC-PER-117.4 — Audit append is outside every undo group

- **Criterion:** An audit append is never part of an undo group: it creates no revision, moves no branch head, and touches no project store. Fails when an audit append creates a revision, moves a branch head, or writes to a project store.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("P1", heads(H1))].
do := [append_audit_record("R1")].
expect := [revisions_created == 0, branch_heads_after == heads_before, project_store_touched == false].
```

### TEST-PER-734 — Audit append
- **Verifies:** AC-PER-117.2, AC-PER-117.3, AC-PER-117.4
- **Method:** integration

## 3. Browser handles from file picks

`StoreLocation::BrowserHandle { token }` is made only from a `FileRef` that PLAT returned in a `FilePickOutput::Opened` for a pick
the user made. The UI command that receives the pick result issues `cmd:project.open { location: BrowserHandle { token: file.token },
mode, wait_lock_ms }` (or `cmd:project.import { source: BrowserHandle { token: file.token }, mode }`). It takes only the `token`
field: `display_name` is for display, and the `bytes` of the output are not used, because the adapter reads the file through
its handle (`platforms/browser-host.md`). `FilePickOutput::Cancelled` issues no command. The adapter looks the token up when it
executes the first `Open` request. A token it does not hold (released, or lost on an adapter restart) fails that request with
`err:platform.file_handle_expired` (details `token`). The failed open step clears `StoreBinding.opening` and emits
`evt:project.open_failed`, so nothing is bound. [checks: AC-PER-119.2, AC-PER-119.3, AC-PER-119.4, AC-PER-119.5]

### REQ-PER-119 — A browser handle is valid only while the adapter holds it

- **Statement:** An open or import from a `BrowserHandle` binds a project only when the adapter holds the token; otherwise it fails
  with `err:platform.file_handle_expired` and changes no state.
- **Priority:** must

#### AC-PER-119.1 — Expired handle

- **Criterion:** For 1,000 generated pick sequences with handle releases and adapter restarts, every open or import whose token the
  adapter holds binds one project, and every other one fails with `err:platform.file_handle_expired` and leaves `open_projects`
  unchanged; 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, pick_sequence(handle_releases, adapter_restarts))].
do := [open_or_import_each_token()].
expect := [held_token_opens_bind_one_project() == true, unheld_token_results == Err("platform.file_handle_expired"), open_projects_after_unheld == open_projects_before_unheld].
```

#### AC-PER-119.2 — Handle made only from a user's pick

- **Criterion:** `StoreLocation::BrowserHandle { token }` is made only from a `FileRef` that PLAT returned in a `FilePickOutput::Opened` for a pick the user made. Fails when a `BrowserHandle` location is built from any other `FileRef`, including one from a pick the user did not make.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pick_opened_by_user("T1")].
do := [make_browser_handle_location(file_ref("T1")), make_browser_handle_location(file_ref_without_opened_pick("T2"))].
expect := [handle_from_user_pick_built == true, handle_without_user_pick_built == false].
```

#### AC-PER-119.3 — Cancelled pick issues no command

- **Criterion:** A `FilePickOutput::Cancelled` issues no command. Fails when any command is issued after a cancelled pick.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pick_cancelled()].
do := [receive_pick_result()].
expect := [commands_issued == 0].
```

#### AC-PER-119.4 — Open command takes only the token

- **Criterion:** The UI command that receives an opened pick issues `cmd:project.open` or `cmd:project.import` with the `token` of the `FileRef` only, and the `display_name` and `bytes` of the pick output are not used. Fails when the command's location carries a `display_name` or `bytes` value, or when the open reads the picked bytes instead of the handle.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pick_opened(file_ref("T1", display_name("notes.eidovra"), bytes("B1")))].
do := [ui_command_handles_pick()].
expect := [open_location == BrowserHandle("T1"), display_name_used == false, bytes_used == false].
```

#### AC-PER-119.5 — Unheld token fails with details and an open_failed event

- **Criterion:** When the adapter does not hold the token, the first `Open` request fails with `err:platform.file_handle_expired` with details `token`; the open step clears `StoreBinding.opening`, emits `evt:project.open_failed`, and nothing is bound. Fails when the code differs, when the `token` detail is absent, when `opening` stays set, when `evt:project.open_failed` is not emitted, or when the project is bound.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [adapter_does_not_hold("T1")].
do := [open_handle("T1")].
expect := [result == Err("platform.file_handle_expired"), details_token == "T1", opening_cleared == true, evt_project_open_failed_emitted == true, project_bound == false].
```

### TEST-PER-735 — Browser handles from picks
- **Verifies:** AC-PER-119.2, AC-PER-119.3, AC-PER-119.4, AC-PER-119.5
- **Method:** integration
