# Store API: StoreRequest, StoreOutput, purposes, routing and failures

Owner: PER. Contract basis: contracts §5 (effects are data; `Effect::Store` is executed only by a boundary adapter;
results re-enter as commands), ARCH `effects-jobs.md` §1.1 and §2 (`EffectOutput::Store`, `cmd:effect.result`),
ARCH `runtime.md` §3 (the store executor is sequential) and R3, ADR-0106 (effects run in list order), ADR-0860 (purpose
routing), ADR-0863 (historic loads), ADR-0865 (pending batch). The adapters `eidovra-store-fs` and `eidovra-store-opfs`
implement the layouts of `layouts.md`.

## 1. Rules

1. Transitions never perform I/O. A command that needs stored data emits `Effect::Store(StoreRequest)` and completes;
   its result arrives later as `cmd:effect.result` (ARCH §2).
2. Every request carries a `StorePurpose` and an `EffectId`. The adapter echoes both in its `StoreOutput`. PER's handler
   finds the requesting command by the `EffectId`, which is recorded with its command in `effects_in_flight` (ARCH S3),
   and dispatches on the purpose, which must equal the purpose recorded under that id (§3). A result can therefore always be
   attributed to the command that asked for it, even after the state has changed, and even for the purposes that name no
   command (ADR-1643 item 38). [checks: AC-PER-025.2]
3. Requests for one project are executed in emission order (ARCH ADR-0106). A read emitted after an append sees the
   append.
4. A transition never waits for a read. When a command needs a value that is not resident or a revision that is not
   loaded (`revisions-branches.md` §7, ADR-0863), it is refused with a typed error that names what is missing, and the
   boundary issues a `Load` or `LoadHistory` request and then retries the command.
5. Every request carries every byte and every location it needs: the `location` of the store it addresses is part of the
   request, so an adapter executes it without reading core state (REQ-PER-026).
[checks: AC-PER-026.2, AC-PER-720.1]

## 2. Types

### type:StoreLocation — Where a project's bytes live

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum StoreLocation {
    Native { token: FileToken },            // the adapter-issued token of a pack or `.eidovra.d` directory (`platforms/native-host.md` §5.3, §10.1); the adapter keeps token -> path, and path text never enters the core (INV-PLAT-005)
    Opfs { name: String },                  // file name inside eidovra/projects/ or eidovra/drafts/ (layouts.md §3.1); [a-z0-9._-]{1,128}
    BrowserHandle { token: FileToken },     // the token of a FileRef from a user pick (PLAT, platforms/types.md §2); the adapter keeps token -> handle (`store-requests-io.md` §3)
    Audit,                                  // the private audit directory of audit-and-secrets.md rule A1; accepted only by AppendAudit (`store-requests-io.md` §2)
    Download { file_name: String },         // write-only: a stream written to the user's download (save-as or export in the browser)
    CacheOf(Box<StoreLocation>),            // the cache pack of a Native or Opfs location (layouts.md §1); never a Download or BrowserHandle
    Scratch { project: Id<Project> },       // the scratch store of a project never saved (layouts.md §3.4); the boundary resolves it to the platform path or the OPFS draft file
    Remote { service: ServiceOrigin, project: Id<Project> }, // a hosted project (ADR-1602): the local replica is the cache pack of this location, synchronised by eff:Sync (service/sync.md); the boundary holds the credential
}
```

`Scratch` names the scratch store of one project by id, so the core never holds a path: the boundary resolves it to
`<platform temporary directory>/eidovra-scratch/<project-text>.eidovra` (native) or `eidovra/drafts/<project-text>.eidovra` (browser), as layouts.md §3.4 states (ADR-1172 item 3).

```noema store_location.scratch
def store_location.scratch :: id(project) -> store_location.
store_location.scratch(P) := Scratch(P).
```

`BrowserHandle` and `Download` are browser-only; a native adapter refuses them with `err:store.location_invalid`. `Native` is native-only; the browser adapter refuses it the same way. `Audit` is accepted only by `AppendAudit` (`store-requests-io.md` §2); every other request that names it is refused with `err:store.location_invalid`. `FileToken` is PLAT's type (`platforms/types.md` §2), referenced here and not defined here.
A `BrowserHandle` is read through a snapshot (`getFile()`) for `Open` and written in one stream for `Append` of a
`save_as` copy; the handle's size bound is `PACK_BYTES_MAX_WASM` (`pack-format.md` §8.3). A `Download` is produced by
`CopyClosure` in streamed chunks of at most 8 MiB, and its end is reported only after the browser finished the write. [checks: PC-C4-55, AC-PER-721.1, AC-PER-721.2, AC-PER-721.3, AC-PER-721.4, AC-PER-721.5]

### type:ServiceOrigin — The hosted service a remote project lives on

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ServiceOrigin {
    pub host: String,                       // the service's registrable host name, lower case, [a-z0-9.-]{1,253}; always https and wss (ADR-1602)
}
```

The core holds only the origin; the boundary holds the credential for it (ADR-1601 item 6) and refuses any origin the build is not
configured for (`platforms/browser-host.md` §11.1). [checks: AC-PER-722.1]

### type:StoreLayout — Physical layout of a store

- **Owner:** PER

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StoreLayout { Pack, Directory }   // Directory only for Native (layouts.md §2)
```

### type:OpenMode — Access requested for an open store

- **Owner:** PER

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OpenMode { ReadWrite, ReadOnly }
```

### type:SyncLevel — Durability requested for an append

- **Owner:** PER

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SyncLevel { Buffered /* D0 */, Flushed /* D1 */ }
```

### type:StorePurpose — The reason a request exists, echoed in its result

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StorePurpose {
    OpenStep { project: Id<Project>, step: OpenStep },     // open pipeline, §4
    Append { project: Id<Project>, revision: Option<RevisionId> }, // None for a batch without a revision (save checkpoint, autosave)
    Save { project: Id<Project> },
    Autosave { project: Id<Project> },
    Load { project: Id<Project>, revision: RevisionRef, for_branch: Option<Id<Branch>>, step: LoadStep },
    LoadHistory { project: Id<Project>, command: CommandId },   // ancestry rounds of one command (ADR-0863)
    Referrers { project: Id<Project>, document: Id<Document>, command: CommandId }, // outgoing sets of every document (dependencies-cache-gc.md §1.2)
    Compact { project: Id<Project> },
    SaveAs { project: Id<Project>, target: StoreLocation },
    Recovery { project: Id<Project> },
    Probe { location: StoreLocation, step: OpenStep },   // autosave.probe: read-only scan of one candidate store (`autosave-recovery.md` §4.1); only the steps Scan, Heads and Roots
    CacheIo { project: Id<Project> },
    Close { project: Id<Project> },
    Delete { location: StoreLocation },
    Import { project: Id<Project> },                // project.import: copy of the source into the new scratch store (import-export.md §2.1)
    Audit,                                          // AppendAudit (`store-requests-io.md` §2): no project
    FolderWrite { folder: String },                 // WriteFolder (`store-requests-io.md` §1): no project
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OpenStep { Scan, Heads, Roots, Documents, History }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LoadStep { Revision, Root, Document }   // branch.load reads Revision, then Root, then the Document object
```

### type:StoreRecord — One record of an append batch

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StoreRecord {
    Object { hash: ContentHash, bytes: Vec<u8> },   // bytes = object envelope; verified by the writer
    RefUpdate(RefUpdate),                           // pack-format.md §4.2
    Checkpoint(CheckpointRecord),                   // pack-format.md §4.3
}
```

The adapter writes the `Commit` record of every batch itself (`pack-format.md` §4.4); it is not a `StoreRecord`. [checks: AC-PER-027.2]

### type:StoreRequest — The request enum of `Effect::Store`

- **Owner:** PER

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StoreRequest {
    /// Create an empty store and write its first batch (pack header, or directory with manifest and commit).
    Create { location: StoreLocation, layout: StoreLayout, project: Id<Project>, created_at: Timestamp,
             initial: Vec<StoreRecord>, purpose: StorePurpose },
    /// Open an existing store and scan it (pack-format.md §7). Writes take the lock of layouts.md §4.
    Open { location: StoreLocation, mode: OpenMode, wait_lock_ms: u32, purpose: StorePurpose },
    /// Append one batch: all records and one Commit, or none is committed (REQ-PER-027).
    Append { project: Id<Project>, location: StoreLocation, sync: SyncLevel, records: Vec<StoreRecord>, purpose: StorePurpose },
    /// Make every committed batch durable (D1).
    Sync { project: Id<Project>, location: StoreLocation, purpose: StorePurpose },
    /// Read objects by hash. Missing hashes are reported, not errors. A `CacheOf` location reads the cache pack.
    ReadObjects { location: StoreLocation, hashes: Vec<ContentHash>, purpose: StorePurpose },
    /// Rewrite the reachable closure of `roots` into a new generation (pack-format.md §6).
    Compact { project: Id<Project>, location: StoreLocation, roots: Vec<ContentHash>, purpose: StorePurpose },
    /// Copy the closure of `roots` by hash into a new store at `target` (save-as, export, KeepIds import; import-export.md). A `Copy` import never uses it: it writes re-encoded objects by `Create` and `Append` (import-export.md §2.1). `extra_records` are
    /// batches that exist only in memory (the pending batch of a degraded project, ADR-0865); their objects are copied too.
    CopyClosure { project: Id<Project>, location: StoreLocation, roots: Vec<ContentHash>, extra_records: Vec<StoreRecord>,
                  target: StoreLocation, layout: StoreLayout, purpose: StorePurpose },
    /// Release the project's handle. Writers release their lock. Emitted only after a `Sync` of the same location in the
    /// same command (commands-project-document.md §2, ADR-0869).
    Close { project: Id<Project>, location: StoreLocation, purpose: StorePurpose },
    /// Remove a file or directory (recovery discard, scratch removal). Requires `ConfirmedByUser` in the command that issued it.
    Delete { location: StoreLocation, purpose: StorePurpose },
    /// Append one security audit record to `StoreLocation::Audit` (`store-requests-io.md` §2). Synchronous; never part of an undo group.
    AppendAudit { record: SecurityAuditRecord, purpose: StorePurpose },   // type:SecurityAuditRecord (SEC)
    /// Write a named folder of files under `eidovra/exports/<folder>/` in the origin-private storage (`store-requests-io.md` §1).
    WriteFolder { folder: String, files: Vec<StoreFile>, overwrite: bool, purpose: StorePurpose },
}
```

`roots` in `Compact` and `CopyClosure` are object hashes computed by the core (`dependencies-cache-gc.md` §2): for every
branch head, `RevisionRef::object`; for every retained checkpoint, the `named` hash or the checkpoint's object hash; for
every undo entry within its limit, the `object` of each moved `RevisionRef`. The adapter walks the object graph from
those roots using the stored forms: a `Revision` object names its `parents` and its `root`, a `ProjectRoot` names its
documents, and each further stored form names its own children (`object-model.md` §3). The core passes no closure. [checks: AC-PER-723.1, AC-PER-723.2]

### type:ScanSummary — What an open learned from the file

- **Owner:** PER

```rust
pub struct ScanSummary {
    pub header: PackHeader,                                  // pack-format.md §2 (for directories, from the manifest)
    pub records: u64,                                        // committed records
    pub objects: u64,
    pub heads: OrdMap<Id<Branch>, RevisionRef>,              // latest head per branch after replay
    pub counters: OrdMap<ReplicaId, u64>,                    // from the last Commit (ADR-0862)
    pub checkpoints: Vec<CheckpointRecord>,                  // latest Save and Autosave, and every Named not deleted, in `at` order
    pub tail: TailState,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TailState {
    Clean,
    UncommittedTruncated { bytes: u64 },   // a writer open truncated an uncommitted or torn tail (pack-format.md §7 rule 1)
    UncommittedReported { bytes: u64 },    // the read-only report of the same condition
}
```

### type:StoreOutput — The result of a request, echoing its purpose

- **Owner:** PER

```rust
pub enum StoreOutput {
    Created { purpose: StorePurpose },
    Opened { purpose: StorePurpose, layout: StoreLayout, mode: OpenMode, scan: ScanSummary },
    Appended { purpose: StorePurpose, first_seq: u64, last_seq: u64 },
    Synced { purpose: StorePurpose, durable_seq: u64 },
    Objects { purpose: StorePurpose, found: Vec<(ContentHash, Vec<u8>)>, missing: Vec<ContentHash> },
    Compacted { purpose: StorePurpose, generation: u64, objects_kept: u64, bytes_before: u64, bytes_after: u64 },
    Copied { purpose: StorePurpose, objects: u64 },
    Closed { purpose: StorePurpose },
    Deleted { purpose: StorePurpose },
    AuditAppended { purpose: StorePurpose, hash: [u8; 32] },     // hash = SecurityAuditRecord::hash
    FolderWritten { purpose: StorePurpose, files_written: u32, bytes_written: u64, atomic: bool },
}
```

`EffectOutput::Store(StoreOutput)` is ARCH's variant (`effects-jobs.md` §2). The adapter returns a failure as
`EffectFailure` with a PER code (§6) and the same effect id, so the failure also carries the purpose through the
effect id (`EffectId` is recorded in `effects_in_flight`, ARCH S3). [checks: PC-C4-56, AC-PER-029.2]

### 2.1 Folder writes, audit appends and browser handles

The `StoreFile` type, the `WriteFolder` protocol (REQ-PER-116), the `AppendAudit` request (REQ-PER-117) and the
browser-handle conversion (REQ-PER-119) are specified in `store-requests-io.md`. The variants are listed in §2 of this file.

The canonical encoding of requests and outputs is in `store-encoding.md` (REQ-PER-131).

## 3. Result routing

When `cmd:effect.result` carries `Ok(EffectOutput::Store(out))`, the ARCH handler removes the effect from
`effects_in_flight` and calls PER's `apply_store_output(state, session, out)`. That function matches on the purpose: [checks: AC-PER-025.3]

| Purpose | Handler action | Revision created |
|---|---|---|
| `OpenStep { step }` | Continues the open pipeline (§4); emits the next `Store` request | no |
| `Append { project, revision }` | Records `durable_seq` on the binding and removes the pending batch. A failure with `err:store.write_failed` or `err:store.pack_too_large` keeps the batch as pending and marks the project degraded (`layouts.md` §5). A failure with `err:platform.storage_quota_exceeded` keeps the batch as pending and does not degrade the project (§6, `layouts.md` §3.2). No other code is an Append failure. | no |
| `Save { project }` | Sets `saved_at` of every document to its checked-out head and `saved_heads` to the heads of the save record; binding `durable_seq` | no |
| `Autosave { project }` | Records the autosave checkpoint as durable (`autosave-recovery.md` §2) | no |
| `Load { project, revision, for_branch, step }` | `Revision` stores the decoded revision in the `RevisionIndex`; `Root` stores the root's document reference; `Document` stores the document value, in the `RevisionIndex`, and in the resident values when `for_branch` is set (`revisions-branches.md` §7) | no |
| `LoadHistory { project, command }` | Stores the decoded revisions in the `RevisionIndex` and emits the next round for the command, or re-enters the command when the walk is complete | no |
| `Referrers { project, document, command }` | Stores the decoded `outgoing` sets of the project's documents in the session; re-enters the command with the referrer list (`dependencies-cache-gc.md` §1.2) | no |
| `Compact { project }` | Swaps the binding to the new generation; sets `durable_seq` to the new file's `last_seq` | no |
| `SaveAs { project, target }` | Rebinds the project to `target` after the copy is durable, clears the pending batch, then emits the `Save` batch to the new location | no |
| `Recovery { project }` | Completes recovery (`autosave-recovery.md` §4) | no |
| `Probe { location, step }` | Runs the steps `Scan`, `Heads` and `Roots` on a `ReadOnly` open, then decides recoverability and updates the `RecoveryList` (`autosave-recovery.md` §4.1); builds no project state | no |
| `CacheIo { project }` | Stores cache hits as resident derived values (`dependencies-cache-gc.md` §4) | no |
| `Close { project }` | Removes the binding; the `Sync` emitted before it has already set `durable_seq` | no |
| `Import { project }` | Routes the copy of `import-export.md` §2.1. Each `Created`, `Appended` or `Copied` output decrements `StoreBinding.import_outstanding`; the output that reaches zero completes `evt:project.opened` for the project, adds it to `open_projects`, and writes no `Save` batch, so the project stays unsaved. A failed result sets `import_outstanding` to `None`, removes the binding and completes `evt:project.open_failed` with the failure code | no |
| `Audit` | None in PER: the runtime's `append_audit` consumes the hash before the new state is stored (`security/audit-and-secrets.md`, write key) | no |
| `FolderWrite { folder }` | None in PER: the result returns to the export command through its effect id (`export/compile-pipeline.md`) | no |
| `Delete { location }` | No state change beyond the command's own result | no |
[checks: PC-C4-57, PC-C4-58, PC-C4-59, AC-PER-025.5, AC-PER-025.6, AC-PER-025.7, AC-PER-025.8, AC-PER-025.9, AC-PER-025.10, AC-PER-025.11, AC-PER-025.12, AC-PER-025.13, AC-PER-025.14, AC-PER-025.15, AC-PER-025.16, AC-PER-025.17, AC-PER-025.18]

**Store-output path of a failure.** A failed store request reaches PER as the `Err(EffectFailure)` of `cmd:effect.result`, and
the handler of its purpose announces the failure through the failure event of the command that emitted the request
(the `Announced errors` field of that command names the code and its event). The announcement carries the code and changes no state beyond the table above. A code that
only the write can detect, `err:store.write_failed` and `err:store.compaction_failed`, is therefore never returned by a
command call and is not a decision row; every other code of section 6 that the adapter can detect before the write is
an input of the command (`store.reports(Code, Target)`, rule 8 of `commands-project-document.md` section 1) and is returned
by the call. [checks: AC-PER-029.15, AC-PER-029.16, AC-PER-029.1]

A `StoreOutput` whose purpose is inconsistent with the request that produced it (for example an `Appended` output for a
`Save` purpose) is `err:effect.invalid_result` (ARCH). Purpose consistency is checked by the adapter against the
request, so the core never has to guess. [checks: AC-PER-025.4]

### REQ-PER-025 — Every stored result routes to exactly one handler by purpose

- **Statement:** A `StoreOutput` changes state only through `apply_store_output`, which dispatches on its purpose as §3 states; no other PER code reads a store result.
- **Priority:** must

#### AC-PER-025.1 — Routing table

- **Criterion:** For each of the 17 purpose variants of the `StorePurpose` enum (§2), enumerated from the enum definition, a generated result with that purpose changes exactly the state fields listed in §3 for that row and no others, checked by comparing the state before and after for 1,000 generated states per variant; 100% of cases.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(K, store_purpose_variant, all(C, purpose_state_case,
        holds(changed_fields(apply_store_output(state(C), result_for_purpose(K, C))) == listed_fields_of_section_3(K)))).
evidence := sampled_each(gen.PurposeStateCase, 1000).
```

#### AC-PER-025.2 — Result attributed to the requesting command through its purpose

- **Criterion:** A store result is attributed to the command that asked for it through its `EffectId`, recorded with that command in `effects_in_flight`, and its `StorePurpose` equals the purpose recorded under that id; the attribution still holds after the state has changed, for every purpose including those that name no command, such as `Save` (rule 2 of section 1, ADR-1643 item 38). Fails when a result is attributed to another command, or to none, or when its purpose differs from the recorded one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two commands in flight", ["cmd:project.save", "cmd:history.goto"]), "state changed by a third command before either result arrives"].
do := [deliver_store_result(effect_id_of("cmd:history.goto")), deliver_store_result(effect_id_of("cmd:project.save"))].
expect := [attributed_to(1) == "cmd:history.goto", attributed_to(2) == "cmd:project.save", purpose_matches_recorded(1) == true, purpose_matches_recorded(2) == true].
```

#### AC-PER-025.3 — Effect result reaches the store handler

- **Criterion:** When `cmd:effect.result` carries `Ok(Store(Out))`, the effect is removed from `effects_in_flight` and `apply_store_output(state, session, Out)` is called with that output. Fails when the effect id is still in `effects_in_flight` after the result, or when `apply_store_output` is called with another output or is not called.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [effect_in_flight("E1"), store_output_of_effect("E1", Out)].
do := [effect_result(Ok(Store(Out)))].
expect := [effect_in_flight_after("E1") == false, apply_store_output_input == Out].
```

#### AC-PER-025.4 — Purpose inconsistent with its request is an invalid result

- **Criterion:** A `StoreOutput` whose purpose is inconsistent with the request that produced it, such as an `Appended` output for a `Save` purpose, is `Err("effect.invalid_result")`, and the adapter checks purpose consistency against the request. Fails when such an output is applied, when it is returned with another code, or when the adapter does not make the check.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_request(Save("P1"))].
do := [adapter_answers(store_request(Save("P1")), Appended(Save("P1"), 1, 1))].
expect := [result == Err("effect.invalid_result"), output_applied == false, purpose_check_by_adapter == true].
```

#### AC-PER-025.5 — Open step output continues the open pipeline

- **Criterion:** A `StoreOutput` with purpose `OpenStep { step }` for the steps `Scan`, `Heads`, `Roots` and `Documents` continues the open pipeline by emitting the next `Store` request and creates no revision; the `History` step completes the open as section 4 states. Fails when one of those four outputs emits no next `Store` request, or when any of these outputs creates a revision.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [open_in_progress("P1")].
do := [deliver_output(OpenStep("P1", Scan())), deliver_output(OpenStep("P1", Heads())), deliver_output(OpenStep("P1", Roots())), deliver_output(OpenStep("P1", Documents()))].
expect := [next_store_request_emitted_for_each == true, revisions_created == 0].
```

#### AC-PER-025.6 — Append output records durability and failures keep the batch

- **Criterion:** A `StoreOutput` with purpose `Append { project, revision }` records `durable_seq` on the binding and removes the pending batch. A failure `err:store.write_failed` or `err:store.pack_too_large` keeps the batch as pending and marks the project degraded, a failure `err:platform.storage_quota_exceeded` keeps the batch as pending without degrading the project, and no other code is an Append failure. Fails when a success leaves the batch pending or records no `durable_seq`, when `write_failed` or `pack_too_large` drops the batch or does not degrade the project, when quota degrades the project or drops the batch, or when another code is accepted as an Append failure.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [binding_with_pending_batch("P1", B)].
do := [deliver_output(Appended(Append("P1", Some(R1)), 1, 5)), deliver_failure(Append("P1", Some(R1)), "store.write_failed"), deliver_failure(Append("P1", Some(R1)), "store.pack_too_large"), deliver_failure(Append("P1", Some(R1)), "platform.storage_quota_exceeded")].
expect := [durable_seq_recorded_on_success == true, pending_batch_removed_on_success == true, pending_batch_kept_after_write_failed == true, degraded_after_write_failed == true, pending_batch_kept_after_pack_too_large == true, degraded_after_pack_too_large == true, pending_batch_kept_after_quota == true, degraded_after_quota == false, other_code_is_append_failure == false].
```

#### AC-PER-025.7 — Save output sets saved heads and durable sequence

- **Criterion:** A `StoreOutput` with purpose `Save { project }` sets `saved_at` of every document to its checked-out head, sets `saved_heads` to the heads of the save record, binds `durable_seq`, and creates no revision. Fails when a document's `saved_at` differs from its checked-out head, when `saved_heads` differs from the heads of the save record, when `durable_seq` is not bound, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents("P1", checked_out_heads(H)), save_record("P1", heads(H))].
do := [deliver_output(Appended(Save("P1"), 1, 3))].
expect := [saved_at_equals_checked_out_head == true, saved_heads_equal_save_record_heads == true, durable_seq_bound == true, revisions_created == 0].
```

#### AC-PER-025.8 — Autosave output records the checkpoint as durable

- **Criterion:** A `StoreOutput` with purpose `Autosave { project }` records the autosave checkpoint as durable (`autosave-recovery.md` section 2) and creates no revision. Fails when the autosave checkpoint is not recorded as durable, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [autosave_checkpoint_pending("P1")].
do := [deliver_output(Appended(Autosave("P1"), 1, 2))].
expect := [checkpoint_recorded_durable == true, revisions_created == 0].
```

#### AC-PER-025.9 — Load output stores the decoded value by step

- **Criterion:** A `StoreOutput` with purpose `Load { project, revision, for_branch, step }` stores the decoded revision in the `RevisionIndex` at step `Revision`, the root's document reference at step `Root`, and the document value in the `RevisionIndex` at step `Document`, and also in the resident values when `for_branch` is set; it creates no revision. Fails when a step stores into another table, when a `Document` value is not resident under a set `for_branch`, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [load_pending("P1", R1, Some(B1))].
do := [deliver_output(Objects(Load("P1", R1, Some(B1), Revision()), revision_objects, [])), deliver_output(Objects(Load("P1", R1, Some(B1), Root()), root_objects, [])), deliver_output(Objects(Load("P1", R1, Some(B1), Document()), document_objects, []))].
expect := [revision_in_revision_index_after_revision_step == true, root_reference_stored_after_root_step == true, document_in_revision_index_after_document_step == true, document_resident_when_for_branch_set == true, revisions_created == 0].
```

#### AC-PER-025.10 — Load history output stores revisions and continues the walk

- **Criterion:** A `StoreOutput` with purpose `LoadHistory { project, command }` stores the decoded revisions in the `RevisionIndex`, emits the next round for `command` while the walk is not complete, and re-enters `command` when the walk is complete; it creates no revision. Fails when a decoded revision is not stored, when an incomplete walk emits no next round, when a complete walk does not re-enter the command, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [history_walk("P1", "C1", round(1))].
do := [deliver_output(Objects(LoadHistory("P1", "C1"), decoded_revisions, []))].
expect := [decoded_revisions_in_revision_index == true, next_round_emitted_while_walk_open == true, command_reentered_when_walk_complete == true, revisions_created == 0].
```

#### AC-PER-025.11 — Referrers output stores outgoing sets and re-enters the command

- **Criterion:** A `StoreOutput` with purpose `Referrers { project, document, command }` stores the decoded `outgoing` set of every document of the project in the session and re-enters `command` with the referrer list (`dependencies-cache-gc.md` section 1.2), and creates no revision. Fails when an `outgoing` set of a project document is not stored, when `command` is not re-entered with the referrer list, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_documents("P1", documents(D1, D2))].
do := [deliver_output(Objects(Referrers("P1", D1, "C1"), outgoing_sets, []))].
expect := [outgoing_set_stored_for_each_document == true, command_reentered_with_referrer_list == true, revisions_created == 0].
```

#### AC-PER-025.12 — Compact output swaps the binding to the new generation

- **Criterion:** A `StoreOutput` with purpose `Compact { project }` swaps the binding to the new generation and sets `durable_seq` to the `last_seq` of the new file, and creates no revision. Fails when the binding still names the old generation, when `durable_seq` differs from the `last_seq` of the new file, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [binding("P1", generation(1))].
do := [deliver_output(Compacted(Compact("P1"), 2, 10, 500, 300))].
expect := [binding_generation == 2, durable_seq == new_file_last_seq, revisions_created == 0].
```

#### AC-PER-025.13 — Save-as output rebinds after the copy is durable

- **Criterion:** A `StoreOutput` with purpose `SaveAs { project, target }` rebinds the project to `target` only after the copy is durable, clears the pending batch, and then emits the `Save` batch to the new location; it creates no revision. Fails when the binding names `target` before the copy is durable, when the pending batch is not cleared, when no `Save` batch is emitted to the new location after the rebinding, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("P1", pending_batch(B1)), copy_durable("P1") == false].
do := [deliver_output(Copied(SaveAs("P1", Scratch("P1")), 12)), mark_copy_durable("P1")].
expect := [binding_target_before_durable == false, binding_target_after_durable == target_of("P1"), pending_batch_after == None(), save_batch_emitted_to_target == true, revisions_created == 0].
```

#### AC-PER-025.14 — Recovery output completes recovery

- **Criterion:** A `StoreOutput` with purpose `Recovery { project }` completes recovery as `autosave-recovery.md` section 4 states, and creates no revision. Fails when recovery is not completed, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [recovery_pending("P1")].
do := [deliver_output(Appended(Recovery("P1"), 1, 1))].
expect := [recovery_completed == true, revisions_created == 0].
```

#### AC-PER-025.15 — Probe output runs the read-only steps and builds no state

- **Criterion:** A `StoreOutput` with purpose `Probe { location, step }` runs the steps `Scan`, `Heads` and `Roots` on a `ReadOnly` open, decides recoverability, updates the `RecoveryList`, and builds no project state. Fails when the probe opens the store `ReadWrite`, runs a step other than `Scan`, `Heads` or `Roots`, builds a `ProjectState`, or does not update the `RecoveryList`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [candidate_store(L1)].
do := [deliver_output(Probe(L1, Scan()))].
expect := [open_mode == ReadOnly(), steps_run == [Scan(), Heads(), Roots()], recoverability_decided == true, recovery_list_updated == true, project_state_built == false].
```

#### AC-PER-025.16 — Cache output stores hits as resident derived values

- **Criterion:** A `StoreOutput` with purpose `CacheIo { project }` stores each cache hit as a resident derived value (`dependencies-cache-gc.md` section 4) and creates no revision. Fails when a cache hit is not stored as a resident derived value, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [cache_hits("P1", [H1, H2])].
do := [deliver_output(Objects(CacheIo("P1"), [H1, H2], []))].
expect := [each_hit_resident_derived_value == true, revisions_created == 0].
```

#### AC-PER-025.17 — Close output removes the binding after the sync

- **Criterion:** A `StoreOutput` with purpose `Close { project }` removes the binding, and the `Sync` emitted before it has already set `durable_seq`; it creates no revision. Fails when the binding of the project remains after the output, when the close is applied before the `Sync` output has set `durable_seq`, or when a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [binding("P1"), sync_emitted_before_close("P1")].
do := [deliver_output(Synced(sync_purpose("P1"), 9)), deliver_output(Closed(Close("P1")))].
expect := [binding_present_after_close == false, durable_seq_set_by_sync == true, revisions_created == 0].
```

#### AC-PER-025.18 — Import output counts down and completes the open

- **Criterion:** A `StoreOutput` with purpose `Import { project }` decrements `import_outstanding` for each `Created`, `Appended` or `Copied` output; the output that makes it zero completes `evt:project.opened`, adds the project to `open_projects`, and writes no `Save` batch, so the project stays unsaved. A failed result sets `import_outstanding` to `None`, removes the binding and completes `evt:project.open_failed` with the failure code. Fails when a counted output leaves `import_outstanding` unchanged, when the last one does not complete `evt:project.opened`, when a `Save` batch is written, or when a failed result leaves the binding or `import_outstanding` set.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [import_in_progress("P1", outstanding(3)), import_in_progress("P2", outstanding(1))].
do := [deliver_output(Created(Import("P1"))), deliver_output(Appended(Import("P1"), 1, 2)), deliver_output(Copied(Import("P1"), 4)), deliver_failure(Import("P2"), "store.corrupt")].
expect := [outstanding_after_each_counted_output == [2, 1, 0], evt_project_opened_completed_at_zero == true, added_to_open_projects == true, save_batch_written == false, outstanding_of_failed_import == None(), binding_of_failed_import_removed == true, evt_project_open_failed_code == "store.corrupt"].
```

### REQ-PER-026 — Requests are emitted only from transitions and carry all their data

- **Statement:** A `StoreRequest` contains every byte, every name and every location it needs. Adapters execute it without reading core state, and the same request sequence produces the same store bytes on every platform.
- **Priority:** must

#### AC-PER-026.1 — Adapter independence

- **Criterion:** For 500 generated request sequences, the native adapter and a memory adapter used as oracle produce byte-identical pack contents, and the oracle needs no core state beyond the request, in 100% of sequences.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(500, store_request_sequence)].
reference := memory_adapter_oracle(request_only).
expect := [native_pack_bytes == oracle_pack_bytes, oracle_core_state_beyond_request() == 0].
tolerance := exact.
```

#### AC-PER-026.2 — Transitions never perform store I/O

- **Criterion:** A command that needs stored data emits `Effect::Store(StoreRequest)` and completes, its result arrives later as `cmd:effect.result`, and the transition itself performs no I/O. Fails when the command performs a store read or write before it completes, when it completes without emitting a `Store` request, or when its result does not arrive as `cmd:effect.result`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [command_needing_store_data("C1")].
do := [run_command("C1")].
expect := [store_io_during_transition == false, emitted_effects == [Store(store_request_of("C1"))], command_completed == true, result_arrives_as_effect_result == true].
```

## 4. The open pipeline

Opening a project is a sequence of five store requests, each emitted by the handler of the previous result. The partial
open is kept in the binding (§5), so no other command can observe a half-open project. [checks: AC-PER-720.2, AC-PER-028.1]

| Step | Request | Handler action |
|---|---|---|
| `Scan` | `Open { ReadWrite or ReadOnly }` | Stores the `ScanSummary`. Emits `ReadObjects` of the `RevisionRef::object` of every head in `heads`. |
| `Heads` | `ReadObjects` of the head revisions | Decodes the `Revision` objects, checking their hashes and their ids (`revision_id_of`, ADR-0861); emits `ReadObjects` of the `root` of the `project` head and of every checked-out head. |
| `Roots` | `ReadObjects` of the `ProjectRoot` objects | Decodes them (branch definitions, document references, id counters); emits `ReadObjects` of the scope and of the `Document` objects of every document in `ProjectRoot::documents` (rounds of at most 256, at most `MAX_DOCUMENTS_PER_PROJECT`), because the project's `AssetLocator` is derived from all of them. The working counters are the per-replica maximum of the root's counters and the scan's counters (`Commit` record, ADR-0862). |
| `Documents` | `ReadObjects` of scope and documents | Builds the `ProjectState` (`eidovra-data` types) and the session's heads; derives `outgoing(D)` for every document and compares it with the stored set (`object-model.md` §3.1, INV-DATA-033), and a mismatch fails the open with `err:store.corrupt` (`reason` `outgoing_mismatch`); emits `ReadObjects` of the `Revision` objects of the checked-out branches' undo entries (step `History`). |
| `History` | `ReadObjects` of undo history | Rebuilds the undo stack of each checked-out branch from at most `DAG_WALK_MAX` revisions of the chain of the branch (the `previous` of its own move in each revision, stopping at the first revision that does not move it, `history-undo.md` §6), reading the `Revision` objects first and then the changed document objects of the collected entries (`history-undo.md` §6); other branches get no stack at open. Adds the project to `SessionState.open_projects` in the transition that applies this step's output (ADR-0090 item 1; rule S20 of `state-model.md`) and completes the open by emitting `evt:project.opened`. |
[checks: AC-PER-724.1, AC-PER-724.2, AC-PER-724.3, AC-PER-724.4, AC-PER-724.5]

Assets, sprites and pixel tiles of a document are read on demand: a `Document` object names them by hash, and the core
emits a `ReadObjects` for those not yet resident before the first command that touches them
(`dependencies-cache-gc.md` §1.3 defines the residency rule). A missing object is `err:store.object_missing`, and the
project opens with that document marked unavailable. [checks: AC-PER-724.6, AC-PER-724.7]

The open restores the state of the last committed batch (ADR-0862). `recovery_pending` is set when the restored heads
differ from the heads of the latest `Save` (`autosave-recovery.md` §4). Read-only and read-write opens run the same
steps. [checks: AC-PER-720.3, AC-PER-072.1]

### REQ-PER-027 — An append batch is all or nothing

- **Statement:** An `Append` request writes all of its records as one batch closed by one `Commit`; a batch that exceeds `MAX_APPEND_BATCH_BYTES` (or `MAX_APPEND_BATCH_BYTES_WASM` on wasm32) is refused before any record is written.
- **Priority:** must

#### AC-PER-027.1 — Batch atomicity

- **Criterion:** For 5,000 generated batches with crash points at every record boundary and inside every record, after reopen either every record of a batch is applied or none is, in 100% of points; an oversized batch returns `err:store.batch_too_large` with the file length unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(B, batch_with_crash_point,
        holds(applied_record_count(reopened(B)) == batch_record_count(B)
            or applied_record_count(reopened(B)) == 0))
    & all(B, oversized_batch,
        holds(append_result(B) == Err("store.batch_too_large")
            and file_length_after(B) == file_length_before(B))).
evidence := [sampled(gen.BatchWithCrashPoint, 5000), universal].
```

#### AC-PER-027.2 — The adapter writes the Commit record

- **Criterion:** The adapter writes the `Commit` record of every batch itself, so `StoreRecord` declares only `Object`, `RefUpdate` and `Checkpoint`. Fails when `StoreRecord` declares a variant other than these three, or when a batch's `Commit` record is supplied in its records instead of written by the adapter.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := holds(store_record_variants() == [Object(), RefUpdate(), Checkpoint()])
    & all(B, append_batch, holds(commit_record_written_by_adapter(B))).
evidence := [static("store-api.md section 2, type StoreRecord"), static("pack-format.md section 4.4")].
```

#### AC-PER-027.3 — An Append batch is one command's complete revision

- **Criterion:** An `Append` batch is the complete set of records of one top-level command's revision. Fails when a batch omits a record of its command's revision, or contains a record of another revision.
- **Verification:** property
- **Class:** exact
[checks: AC-PER-027.3, AC-PER-027.4]

```formal
statement := all(B, append_batch, holds(batch_records(B) == revision_records(revision_of_top_level_command(B)))).
evidence := universal.
```

#### AC-PER-027.4 — Append batch size bounds

- **Criterion:** The total encoded size of an `Append` batch is bounded by `MAX_APPEND_BATCH_BYTES` = 256 MiB natively and `MAX_APPEND_BATCH_BYTES_WASM` = 64 MiB on wasm32. Fails when either constant has another value.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.max_append_batch_bytes == 268435456 and limit.max_append_batch_bytes_wasm == 67108864).
evidence := concrete.
```

### REQ-PER-115 — Authored ids are never reissued after a reopen

- **Statement:** The working id counters after an open are the per-replica maximum of the counters of the latest `Commit` record and of the `ProjectRoot` of the `project` head and of every checked-out head (the `Roots` step of §4), so an id allocated before a save, a crash or a close is not allocated again after the reopen (REQ-DATA-001, INV-DATA-027).
- **Priority:** must

#### AC-PER-115.1 — No reissue across reopen

- **Criterion:** For 2,000 generated sequences of commands that allocate authored ids, with a save, a close, a crash at a generated byte offset, or a reopen after each step, every id allocated in the sequence is unique across the whole sequence, and the counters after each reopen equal the counters before the close, in 100% of steps.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(2000, id_allocating_sequence(events(save, close, crash_at_generated_offset, reopen_after_each_step)))].
forward := [run_sequence()].
backward := [reopen()].
expect := [allocated_ids_unique_across_sequence == true, counters_after_reopen == counters_before_close].
samples := 2000.
```

### REQ-PER-028 — Opening never exposes a partial project

- **Statement:** A project appears in `open_projects` only after its open pipeline completes. While the pipeline runs, a command that opens or loads the same location (`cmd:project.open`, `cmd:project.import`, `cmd:autosave.recover`, `cmd:revision.load`, `cmd:branch.load`) is refused with `err:project.opening`, and every other command that names the project is refused by the project gate with `err:validate.project_not_open` (ADR-0090 item 2); the gate never returns `err:project.opening`.
- **Priority:** must

#### AC-PER-028.1 — Command during open

- **Criterion:** For 1,000 generated interleavings of commands with the five open steps, no command observes a project in `open_projects` before its `History` step has completed, every command of the opening class issued during the open returns `err:project.opening`, and every other command that names the project returns `err:validate.project_not_open` and never `err:project.opening`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, interleaving(commands, open_steps(scan, heads, roots, documents, history)))].
do := [issue_each_command_during_open()].
expect := [project_in_open_projects_before_history_completes == false, every_opening_class_result == Err("project.opening"), every_other_command_result == Err("validate.project_not_open"), other_command_results_contain(Err("project.opening")) == false].
```

## 5. Store binding in session state

Each open project has a binding. It is session state (ARCH `SessionState`, through the persistence session of
`revisions-branches.md` §12), not part of `ProjectState`, and it is never persisted. This is the type ARCH needs
(`_interfaces.md`, CI-PER-02).

### type:StoreBinding — Per-project persistence state of the session

- **Owner:** PER

```rust
pub struct StoreBinding {
    pub location: Option<StoreLocation>,      // None for a project never saved (scratch store only)
    pub scratch: Option<StoreLocation>,       // the scratch store of an unsaved project (§5.1)
    pub layout: Option<StoreLayout>,
    pub mode: OpenMode,
    pub durable_seq: u64,                     // last record sequence known durable (D1 sync)
    pub saved_heads: OrdMap<Id<Branch>, RevisionRef>, // heads recorded by the latest Save checkpoint; source of saved_at
    pub opening: Option<OpenProgress>,        // Some while the open pipeline runs (§4)
    pub history_walks: OrdMap<CommandId, Vec<RevisionRef>>, // frontier of each ancestry walk in progress (ADR-0863)
    pub pending: Option<Vec<StoreRecord>>,    // the batch of a failed append, kept for save-as (ADR-0865)
    pub degraded: Option<DegradedCause>,      // layouts.md §5
    pub import_outstanding: Option<u32>,      // Copy or KeepIds import: requests not yet answered (import-export.md §2.1); None otherwise
}

pub struct OpenProgress { pub step: OpenStep, pub scan: Option<ScanSummary> }

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DegradedCause { WriteFailed { code: ErrorCode }, SyncFailed { code: ErrorCode }, CompactFailed { code: ErrorCode } }
```

With no project opened there is no location, no scratch store, no layout, no head, no walk, no pending batch, no degradation and no import outstanding, and `durable_seq` is 0. `mode` has no stated value without a project; the reading chosen is `ReadWrite`, the mode of a store that is not read-only (ledger WG-6730, row 2).

```noema store_binding.initial
def store_binding.initial :: store_binding.
store_binding.initial :=
    StoreBinding(None(), None(), None(), ReadWrite(), 0, map.empty(), None(), map.empty(), None(), None(), None()).
```

### 5.1 Scratch stores

A project that was never saved has `location: None` and a scratch store. The scratch store is created at the path of `layouts.md` §3.4 (native:
`<platform temporary directory>/eidovra-scratch/<project-text>.eidovra`; browser: `eidovra/drafts/<project-text>.eidovra`), so that the write-ahead guarantee holds for untitled projects
too (`layouts.md` §3.4). `project.save_as` copies the closure to the chosen location and sets `location`. A scratch store
is deleted after its project is saved, closed with `discard_scratch`, or discarded by recovery, as
`commands-project-document.md` §2 states. [checks: PC-C4-60, AC-PER-725.1, AC-PER-725.2]

## 6. Failures

`EffectFailure.code` is one of the codes in `errors.md` §1, or `err:platform.file_handle_expired` for a browser handle (`store-requests-io.md` §3), or `err:platform.storage_quota_exceeded` and `err:platform.storage_unavailable` from the browser adapter (`platforms/errors.md`). The adapter sets `retryable = true` only for lock waits
and transient I/O, never for corruption or quota. [checks: AC-PER-029.3]

| Failure | Code | Retryable | Result |
|---|---|---|---|
| Another writer holds the lock | `err:store.locked` | yes, with `wait_lock_ms` | open fails; nothing is bound |
| Pack or object damaged | `err:store.corrupt` | no | open fails or project opens read-only (`pack-format.md` §7) |
| Write or flush failed | `err:store.write_failed` | no | project degraded; batch kept as pending (`layouts.md` §5) |
| Pack would exceed its size bound | `err:store.pack_too_large` | no | the append is refused; the project is degraded |
| Compaction failed before replacement | `err:store.compaction_failed` | yes | old generation kept |
| Unsupported format version | `err:store.unsupported_format` | no | open fails |
| Object not in store | `err:store.object_missing` | no | document unavailable |
| Record above its payload bound | `err:store.record_too_large` | no | the append is refused before any record is written |
| Location kind not supported by the adapter | `err:store.location_invalid` | no | request refused; nothing written |
| Folder destination exists and `overwrite` is false | `err:store.target_exists` | no | nothing written (`store-requests-io.md` §1) |
| Folder write failed part way | `err:store.write_partial` | no | not atomic; the remaining entries are listed (`store-requests-io.md` §1) |
| Estimated remaining origin quota below the batch size (browser) | `err:platform.storage_quota_exceeded` | no | refused before any byte of the batch is written; the project keeps its pending batch and is not degraded; `project.save_as` and `project.import` leave their source and saved heads unchanged (`commands-project-document.md` §2) |
| Origin-private storage denied (browser) | `err:platform.storage_unavailable` | no | nothing written; the host offers download-on-save (`StoreLocation::Download`) |
| Browser handle token not held by the adapter | `err:platform.file_handle_expired` | no | open or import fails; nothing bound (`store-requests-io.md` §3) |
[checks: AC-PER-029.4, AC-PER-029.5, AC-PER-029.6, AC-PER-029.7, AC-PER-029.8, AC-PER-029.9, AC-PER-029.10, AC-PER-029.11, AC-PER-029.12, AC-PER-029.13, AC-PER-029.14]

### REQ-PER-029 — Store failures are values and never panic

- **Statement:** Every adapter failure returns an `EffectFailure` with a PER code from `errors.md`; the core treats it as data and never panics on a store result.
- **Priority:** must

#### AC-PER-029.1 — Failure mapping

- **Criterion:** For 10,000 injected failures across all request kinds, each returns exactly one `EffectFailure` with the code of the table in §6, and the process does not panic; a write failure announces `err:store.write_failed` and a compaction failure announces `err:store.compaction_failed` in the failure event of the command, never in the call; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(F, injected_failure,
        holds(array.len(effect_failures(F)) == 1
            and failure_code(F) == table_6_code(request_kind(F))
            and (\+ process_panicked(F)))
        & (holds(failure_code(F) == "store.write_failed")
            => holds(announced_in_failure_event(F, "store.write_failed") and (\+ returned_by_call(F, "store.write_failed"))))
        & (holds(failure_code(F) == "store.compaction_failed")
            => holds(announced_in_failure_event(F, "store.compaction_failed") and (\+ returned_by_call(F, "store.compaction_failed"))))).
evidence := sampled(gen.InjectedFailure, 10000).
```

#### AC-PER-029.2 — Adapter failure carries the effect id

- **Criterion:** When the adapter fails a request, it returns an `EffectFailure` with a PER code and the same effect id as the request, so the purpose is carried through the effect id. Fails when the failure carries a different effect id, when it has no PER code, or when the purpose recorded under that effect id differs from the request's purpose.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [effect_in_flight("E7", Save("P1"))].
do := [adapter_fails(effect("E7"), "store.locked")].
expect := [failure_effect_id == "E7", failure_code_is_per_code == true, purpose_recorded_for_effect("E7") == Save("P1")].
```

#### AC-PER-029.3 — Failure codes and the retryable flag

- **Criterion:** Every `EffectFailure.code` is one of the codes of `errors.md` section 1, `err:platform.file_handle_expired`, `err:platform.storage_quota_exceeded` or `err:platform.storage_unavailable`, and `retryable` is true only for lock waits and transient I/O, never for corruption or quota. Fails when a failure carries a code outside that set, when `retryable` is true for `store.corrupt` or a quota code, or when `retryable` is true for a failure that is neither a lock wait nor transient I/O.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [injected_failures_of_every_request_kind()].
do := [run_each_injected_failure()].
expect := [every_code_in_errors_or_platform_set == true, retryable_only_for_lock_wait_or_transient_io == true, retryable_for_corrupt_or_quota == false].
```

#### AC-PER-029.4 — Another writer holds the lock

- **Criterion:** When another writer holds the lock, the open fails with `err:store.locked`, which is retryable with `wait_lock_ms`, and nothing is bound. Fails when the code is not `err:store.locked`, when `retryable` is false, when the retry does not wait `wait_lock_ms`, or when the project is bound after the failure.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [lock_held_by_other_writer("P1")].
do := [open_store(location("P1"), ReadWrite(), wait_lock_ms)].
expect := [result == Err("store.locked"), retryable == true, retry_waits_wait_lock_ms == true, project_bound == false].
```

#### AC-PER-029.5 — Damaged pack or object

- **Criterion:** A pack or object that is damaged fails with `err:store.corrupt`, which is not retryable, and the open fails or the project opens read-only. Fails when the code differs, when `retryable` is true, or when the project opens read-write.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_damaged("P1")].
do := [open_store(location("P1"), ReadWrite(), wait_lock_ms)].
expect := [result == Err("store.corrupt"), retryable == false, open_failed_or_read_only == true, opened_read_write == false].
```

#### AC-PER-029.6 — Failed write or flush

- **Criterion:** A failed write or flush returns `err:store.write_failed`, which is not retryable; the project is degraded and its batch is kept as pending. Fails when the code differs, when it is retryable, when the project is not degraded, or when the batch is dropped.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("P1", pending_batch(B))].
do := [fail_write(Append("P1", None()))].
expect := [result == Err("store.write_failed"), retryable == false, degraded == true, pending_batch == B].
```

#### AC-PER-029.7 — Pack would exceed its size bound

- **Criterion:** A pack that would exceed its size bound fails with `err:store.pack_too_large`, which is not retryable; the append is refused and the project is degraded. Fails when the code differs, when it is retryable, when the append is accepted, or when the project is not degraded.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("P1")].
do := [append_exceeding_pack_size_bound("P1")].
expect := [result == Err("store.pack_too_large"), retryable == false, append_accepted == false, degraded == true].
```

#### AC-PER-029.8 — Compaction fails before replacement

- **Criterion:** A compaction that fails before the replacement returns `err:store.compaction_failed`, which is retryable, and the old generation is kept. Fails when the code differs, when `retryable` is false, or when the binding names the new generation.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("P1", generation(1))].
do := [fail_compaction_before_replacement("P1")].
expect := [result == Err("store.compaction_failed"), retryable == true, old_generation_kept == true].
```

#### AC-PER-029.9 — Object not in the store

- **Criterion:** An object that is not in the store fails with `err:store.object_missing`, which is not retryable, and its document becomes unavailable. Fails when the code differs, when it is retryable, or when the document stays available.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_referencing_absent_object("P1", H1)].
do := [read_document_with_absent_object("P1", H1)].
expect := [result == Err("store.object_missing"), retryable == false, document_unavailable == true].
```

#### AC-PER-029.10 — Record above its payload bound

- **Criterion:** A record above its payload bound fails with `err:store.record_too_large`, which is not retryable, and the append is refused before any record is written. Fails when the code differs, when it is retryable, when the append is accepted, or when any record of the batch is written.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project("P1")].
do := [append_with_record_above_payload_bound("P1")].
expect := [result == Err("store.record_too_large"), retryable == false, records_written == 0].
```

#### AC-PER-029.11 — Location kind not supported by the adapter

- **Criterion:** A request whose location kind the adapter does not support fails with `err:store.location_invalid`, which is not retryable, and nothing is written. Fails when the code differs, when it is retryable, or when any byte is written.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_adapter()].
do := [request_with_unsupported_location(Download("export.eidovra"))].
expect := [result == Err("store.location_invalid"), retryable == false, bytes_written == 0].
```

#### AC-PER-029.12 — Folder destination exists and overwrite is false

- **Criterion:** A folder destination that exists when `overwrite` is false fails with `err:store.target_exists`, which is not retryable, and nothing is written. Fails when the code differs, when it is retryable, or when any entry is written.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [folder_exists("x")].
do := [write_folder_without_overwrite(folder("x"), files)].
expect := [result == Err("store.target_exists"), retryable == false, entries_written == 0].
```

#### AC-PER-029.13 — Origin quota below the batch size

- **Criterion:** A batch larger than the estimated remaining origin quota fails with `err:platform.storage_quota_exceeded`, which is not retryable, and is refused before any byte of the batch is written; the project keeps its pending batch and is not degraded, and `project.save_as` and `project.import` leave their source and saved heads unchanged. Fails when the code differs, when it is retryable, when any byte is written, when the pending batch is lost, when the project is degraded, or when a source or saved head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_project("P1", pending_batch(B), remaining_quota_below_batch_size(B))].
do := [append_batch_over_quota("P1"), project_save_as_over_quota("P1"), project_import_over_quota("P1")].
expect := [result == Err("platform.storage_quota_exceeded"), retryable == false, bytes_written == 0, pending_batch_after == B, degraded == false, source_and_saved_heads_unchanged == true].
```

#### AC-PER-029.14 — Origin-private storage denied

- **Criterion:** When origin-private storage is denied in the browser, the request fails with `err:platform.storage_unavailable`, which is not retryable, nothing is written, and the host offers download-on-save as `StoreLocation::Download`. Fails when the code differs, when it is retryable, when any byte is written, or when no download-on-save is offered.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_origin_storage_denied()].
do := [append_batch("P1")].
expect := [result == Err("platform.storage_unavailable"), retryable == false, bytes_written == 0, download_on_save_offered == true].
```

#### AC-PER-029.15 — Codes detected before the write reach the command

- **Criterion:** Every failure code of section 6 that the adapter can detect before the write, other than `err:store.write_failed` and `err:store.compaction_failed`, is an input of the command (`store.reports(Code, Target)`) and is returned by the call; those two codes are never returned by a command call. Fails when a detectable code is not returned by the call, when `err:store.write_failed` or `err:store.compaction_failed` is returned by a call, or when a code only the write can detect is an input of the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [failure_codes_detectable_before_write(), failure_codes_detected_only_by_write(["store.write_failed", "store.compaction_failed"])].
do := [run_command_with_each_failure()].
expect := [detectable_codes_returned_by_call == true, write_only_codes_returned_by_call == false, detectable_codes_are_reports_inputs == true].
```

#### AC-PER-029.16 — Failure announced in the failure event

- **Criterion:** A failed store request reaches PER as `Err(EffectFailure)` of `cmd:effect.result`, and the handler of its purpose announces the failure through the failure event of the command that emitted the request, carrying the code and changing no state beyond the table of section 3. Fails when the failure does not arrive as `Err(EffectFailure)` of `cmd:effect.result`, when no failure event of the emitting command carries the code, or when the handler changes state beyond its table row.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [command_emitted_request("C1", Save("P1"))].
do := [effect_result(Err(effect_failure(Save("P1"), "store.locked")))].
expect := [failure_arrives_as_err_effect_failure == true, failure_event_of_C1_carries_code == "store.locked", state_changed_beyond_table_row == false].
```

## 7. Batch size

An `Append` batch is the complete set of records of one top-level command's revision (`transactions.md` §2). Its total
encoded size is bounded by `MAX_APPEND_BATCH_BYTES` = 256 MiB natively and `MAX_APPEND_BATCH_BYTES_WASM` = 64 MiB on
wasm32 (`pack-format.md` §8.3). A batch above the bound is refused by the command with `err:store.batch_too_large` before
any record is emitted, so an atomic revision is never split across effects.

### REQ-PER-720 — Requests of one project run in emission order, and an open is a chain of requests

- **Statement:** Requests for one project execute in emission order and a read emitted after an append sees that append; an open issues its five requests one after another, each emitted by the handler of the previous result, and read-only and read-write opens run the same steps.
- **Priority:** must

#### AC-PER-720.1 — Emission order

- **Criterion:** Requests for one project execute in emission order, and a read emitted after an append sees the append. Fails when a request executes before a request emitted earlier for the same project, or when a read emitted after an append does not see the append.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_requests_for_project("P1", [Append(R1), ReadObjects(H1)])].
do := [execute_requests("P1")].
expect := [execution_order == emission_order, read_after_append_sees_append == true].
```

#### AC-PER-720.2 — Open issues five chained requests

- **Criterion:** Opening a project issues five store requests, for the steps `Scan`, `Heads`, `Roots`, `Documents` and `History`, each emitted by the handler of the previous result. Fails when the open issues other than five requests, when a step is emitted before the previous result arrives, or when a step is emitted by a handler other than that of the previous step.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_location("P1")].
do := [open_project("P1")].
expect := [store_requests_issued == 5, step_order == [Scan(), Heads(), Roots(), Documents(), History()], each_step_emitted_by_previous_result == true].
```

#### AC-PER-720.3 — Read-only and read-write opens run the same steps

- **Criterion:** A read-only open and a read-write open run the same steps in the same order. Fails when a read-only open runs a different set or order of steps than a read-write open.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_location("P1")].
do := [open_project_read_only("P1"), open_project_read_write("P1")].
expect := [steps_run_read_only == steps_run_read_write].
```

### TEST-PER-720 — Emission order and open chain
- **Verifies:** AC-PER-720.1, AC-PER-720.2, AC-PER-720.3
- **Method:** integration

### REQ-PER-721 — A store location is accepted only by the adapter kinds that support it

- **Statement:** Browser-only and native-only locations are refused by the other adapter, `Audit` is accepted only by `AppendAudit`, a browser handle is read and written as stated, a download is written in chunks of at most 8 MiB, and a download reports its end only after the browser has finished the write.
- **Priority:** must

#### AC-PER-721.1 — Browser-only and native-only locations

- **Criterion:** A `BrowserHandle` or `Download` request on a native adapter, and a `Native` request on the browser adapter, each fail with `err:store.location_invalid`. Fails when any of these three requests is accepted by the other adapter, or fails with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [native_adapter(), browser_adapter()].
do := [native_adapter_request(location(BrowserHandle("T1"))), native_adapter_request(location(Download("f.eidovra"))), browser_adapter_request(location(Native("T2")))].
expect := [native_browser_handle_result == Err("store.location_invalid"), native_download_result == Err("store.location_invalid"), browser_native_result == Err("store.location_invalid")].
```

#### AC-PER-721.2 — Audit location accepted only by AppendAudit

- **Criterion:** `StoreLocation::Audit` is accepted only by `AppendAudit`, and every other request that names it is refused with `err:store.location_invalid`. Fails when a request other than `AppendAudit` naming `Audit` is accepted, or is refused with another code, or when `AppendAudit` naming `Audit` is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [adapter_ready()].
do := [request_naming_audit(Open()), request_naming_audit(Delete()), append_audit_request()].
expect := [open_naming_audit_result == Err("store.location_invalid"), delete_naming_audit_result == Err("store.location_invalid"), append_audit_accepted == true].
```

#### AC-PER-721.3 — Browser handle read and written as stated

- **Criterion:** A `BrowserHandle` is read through a snapshot (`getFile()`) for `Open`, written in one stream for `Append` of a `save_as` copy, and its size bound is `PACK_BYTES_MAX_WASM`. Fails when `Open` reads the handle without a snapshot, when the `save_as` copy is written in more than one stream, or when a handle above `PACK_BYTES_MAX_WASM` is accepted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_handle("T1", size_at_bound("PACK_BYTES_MAX_WASM")), browser_handle("T2", size_above_bound("PACK_BYTES_MAX_WASM"))].
do := [open_handle("T1"), save_as_copy_to_handle("T1"), open_handle("T2")].
expect := [open_read_via_snapshot == true, save_as_stream_count == 1, handle_size_bound == "PACK_BYTES_MAX_WASM", handle_above_bound_accepted == false].
```

#### AC-PER-721.4 — Download written in chunks of at most 8 MiB

- **Criterion:** A `Download` produced by `CopyClosure` is written in streamed chunks of at most 8 MiB, that is 8388608 bytes per chunk. Fails when any chunk of any such download is larger than 8388608 bytes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, download_copy, holds(array.all(chunks(D), C => chunk_bytes(C) =< 8388608))).
evidence := universal.
```

#### AC-PER-721.5 — Download end reported after the browser write

- **Criterion:** A `Download` reports its end only after the browser has finished the write. Fails when the end of a download is reported before the browser's write has completed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [download_copy_in_progress("F1")].
do := [copy_closure_to_download("F1")].
expect := [end_reported_before_browser_write_finished == false, end_reported_after_browser_write_finished == true].
```

### TEST-PER-721 — Location support
- **Verifies:** AC-PER-721.1, AC-PER-721.2, AC-PER-721.3, AC-PER-721.5
- **Method:** integration

### REQ-PER-722 — The core holds no credential, file name or file token, and the boundary checks what it executes

- **Statement:** The core holds only a service origin, names files only through the location values of its binding or the user's save-as command, never receives a file name from a `BrowserHandle` token, emits `Delete` only with `ConfirmedByUser`, and the adapter verifies the bytes of each object against the requested hash.
- **Priority:** must

#### AC-PER-722.1 — Core holds only the service origin

- **Criterion:** The core holds only the `ServiceOrigin` of a remote project, the boundary holds the credential for it, and the boundary refuses any origin the build is not configured for. Fails when the core state holds a credential, or when the boundary accepts an origin the build is not configured for.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [remote_project("P1", origin("configured.host"))].
do := [store_request_for_origin(origin("unconfigured.host")), store_request_for_origin(origin("configured.host"))].
expect := [core_state_holds_credential == false, unconfigured_origin_refused == true, configured_origin_accepted == true].
```

#### AC-PER-722.2 — Files named only through the binding

- **Criterion:** Store requests name files only by the boundary's location values, and the core cannot name a file outside the project's binding, because `StoreLocation` values come from the binding or from a user's explicit save-as command. Fails when a store request carries a `StoreLocation` that is neither the binding's location nor the target of a user's save-as command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_binding("P1", location("L1"))].
do := [run_all_commands_of("P1")].
expect := [every_request_location_from_binding_or_save_as == true, locations_outside_binding_emitted == 0].
```

#### AC-PER-722.3 — Delete requires user confirmation

- **Criterion:** `Delete` is emitted only by commands that carry `ConfirmedByUser`, and the core refuses a `Delete` without it with `err:store.confirmation_required`. Fails when a `Delete` is emitted by a command without `ConfirmedByUser`, or when such a request is not refused with `err:store.confirmation_required`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [command_without_confirmation("C1", Delete(location("L1")))].
do := [run_command("C1")].
expect := [delete_emitted == false, result == Err("store.confirmation_required")].
```

#### AC-PER-722.4 — Object bytes verified against the requested hash

- **Criterion:** The adapter verifies the object bytes in every result against the requested hash, so a substituted object is refused with `err:store.corrupt`. Fails when a result returns bytes whose hash differs from the requested hash without `err:store.corrupt`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [object_store_with_substituted_bytes("P1", H1)].
do := [read_objects("P1", [H1])].
expect := [result == Err("store.corrupt"), substituted_bytes_returned == false].
```

#### AC-PER-722.5 — Tokens never reach the core or the store

- **Criterion:** A `BrowserHandle` token is an opaque key into the adapter's table, the core never receives a file name from it, and a `FileToken` is never written to the project store, a revision or the command log. Fails when a file name reaches the core from a token, or when a `FileToken` value appears in the project store, a revision or the command log.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_handle_pick("T1", file_name("notes.eidovra")), project("P1")].
do := [open_via_token("T1"), save_project("P1")].
expect := [file_name_received_by_core == false, file_token_in_project_store == false, file_token_in_revision == false, file_token_in_command_log == false].
```

### TEST-PER-723 — Core and boundary separation
- **Verifies:** AC-PER-722.1, AC-PER-722.2, AC-PER-722.3, AC-PER-722.4, AC-PER-722.5
- **Method:** integration

### REQ-PER-723 — Compaction and copy roots are object hashes computed by the core

- **Statement:** The `roots` of `Compact` and `CopyClosure` are the object hashes the core computes, and the adapter alone walks the object graph from them; the core passes no closure.
- **Priority:** must

#### AC-PER-723.1 — Roots are the computed object hashes

- **Criterion:** The `roots` of `Compact` and `CopyClosure` are, for every branch head, its `RevisionRef::object`; for every retained checkpoint, its `named` hash or its object hash; and for every undo entry within its limit, the `object` of each moved `RevisionRef`. Fails when a state yields roots that omit one of these hashes, or include a hash that none of these rules names.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, app_state, holds(compaction_roots(S) == union(branch_head_objects(S), checkpoint_root_hashes(S), undo_moved_objects_within_limit(S)))).
evidence := universal.
```

#### AC-PER-723.2 — Adapter walks the stored forms from the roots

- **Criterion:** The adapter walks the object graph from the roots using the stored forms (a `Revision` names its `parents` and its `root`, a `ProjectRoot` names its documents, and each further stored form names its children), and the request carries no closure. Fails when the request carries a closure field, or when the adapter follows an edge that no stored form names.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_object_graph("P1", revisions, project_roots, documents)].
do := [compact("P1", roots(R1)), copy_closure("P1", roots(R1))].
expect := [request_carries_closure == false, walked_edges_all_named_by_stored_forms == true].
```

### TEST-PER-724 — Compaction walk
- **Verifies:** AC-PER-723.2
- **Method:** integration

### TEST-PER-722 — Download chunk bound and computed roots
- **Verifies:** AC-PER-721.4, AC-PER-723.1
- **Method:** property

### REQ-PER-724 — An open reads its steps in order, and objects are read on demand

- **Statement:** Each open step stores and emits what its row of section 4 states, and a document's assets, sprites and pixel tiles are read on first use; a missing object fails with `err:store.object_missing` and leaves its document unavailable.
- **Priority:** must

#### AC-PER-724.1 — Scan step

- **Criterion:** The `Scan` step of an `Open { ReadWrite or ReadOnly }` stores the `ScanSummary` and emits `ReadObjects` of the `RevisionRef::object` of every head in `heads`. Fails when the summary is not stored, or when the object of a head is not requested by the emitted `ReadObjects`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [store_with_heads("P1", heads(H1, H2))].
do := [open_store("P1", ReadWrite()), open_store("P1", ReadOnly())].
expect := [scan_summary_stored == true, read_objects_requested_for_each_head_object == true].
```

#### AC-PER-724.2 — Heads step

- **Criterion:** The `Heads` step decodes the `Revision` objects, checking their hashes and their ids (`revision_id_of`, ADR-0861), and emits `ReadObjects` of the `root` of the project head and of every checked-out head. Fails when a `Revision` with a wrong hash or id is accepted, or when the root of the project head or of a checked-out head is not requested.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [head_revisions("P1", [R1, corrupt_R2])].
do := [run_step(Heads())].
expect := [revision_hash_and_id_checked == true, corrupt_revision_accepted == false, roots_requested == roots_of_project_and_checked_out_heads].
```

#### AC-PER-724.3 — Roots step

- **Criterion:** The `Roots` step decodes the `ProjectRoot` objects and emits `ReadObjects` of the scope and of the `Document` objects of every document in `ProjectRoot::documents`, in rounds of at most 256 documents and at most `MAX_DOCUMENTS_PER_PROJECT` documents in total, because the `AssetLocator` is derived from all of them. Fails when a document of `ProjectRoot::documents` is not read, when a round requests more than 256 documents, or when more than `MAX_DOCUMENTS_PER_PROJECT` documents are requested.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_root("P1", documents(D1, D2, D3))].
do := [run_step(Roots())].
expect := [every_document_read == true, max_documents_per_round =< 256, documents_requested =< MAX_DOCUMENTS_PER_PROJECT].
```

#### AC-PER-724.4 — Documents step checks the outgoing sets

- **Criterion:** The `Documents` step builds the `ProjectState` and the session's heads, derives `outgoing(D)` for every document and compares it with the stored set, and a mismatch fails the open with `err:store.corrupt` and reason `outgoing_mismatch`. Fails when the `outgoing(D)` of a document is not compared with its stored set, or when a mismatch does not fail the open with `err:store.corrupt` and reason `outgoing_mismatch`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_stored_outgoing_set("P1", D1, mismatched)].
do := [run_step(Documents())].
expect := [project_state_and_session_heads_built == true, outgoing_compared_for_every_document == true, result == Err("store.corrupt"), corrupt_reason == "outgoing_mismatch"].
```

#### AC-PER-724.5 — History step rebuilds undo stacks and completes the open

- **Criterion:** The `History` step rebuilds the undo stack of each checked-out branch from at most `DAG_WALK_MAX` revisions, gives other branches no stack at open, adds the project to `SessionState.open_projects` in the transition that applies this step's output, and emits `evt:project.opened`. Fails when more than `DAG_WALK_MAX` revisions are walked for a branch, when another branch has an undo stack, when the project is not added to `open_projects` by that transition, or when `evt:project.opened` is not emitted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [checked_out_branch("P1", "B1"), other_branch("P1", "B2"), revision_chain("B1", longer_than_walk_limit)].
do := [run_step(History())].
expect := [revisions_walked_for_branch =< DAG_WALK_MAX, other_branch_has_undo_stack == false, project_in_open_projects_from_this_transition == true, evt_project_opened_emitted == true].
```

#### AC-PER-724.6 — Assets read on first use

- **Criterion:** A `Document` object names its assets, sprites and pixel tiles by hash, and the core emits a `ReadObjects` for those not yet resident before the first command that touches them. Fails when a command touches a named object that is not resident before a `ReadObjects` for it has been emitted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document("P1", D1, asset_hash(A1), not_resident(A1))].
do := [run_command_touching("P1", A1)].
expect := [read_objects_emitted_before_first_touch == true, touched_before_read == false].
```

#### AC-PER-724.7 — Missing object marks its document unavailable

- **Criterion:** A missing object fails with `err:store.object_missing`, and the project opens with that document marked unavailable. Fails when the project's open fails, when the document is not marked unavailable, or when the code is not `err:store.object_missing`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document("P1", D1, asset_hash(A1), absent_from_store(A1))].
do := [open_project("P1")].
expect := [object_missing_result == Err("store.object_missing"), project_opened == true, document_unavailable == true].
```

### TEST-PER-725 — Open steps and on-demand reads
- **Verifies:** AC-PER-724.1, AC-PER-724.2, AC-PER-724.3, AC-PER-724.4, AC-PER-724.5, AC-PER-724.6, AC-PER-724.7
- **Method:** integration

### REQ-PER-725 — An untitled project's scratch store lasts until the project is saved or discarded

- **Statement:** `project.save_as` copies the closure to the chosen location and sets the location, and a scratch store is deleted after its project is saved, closed with `discard_scratch`, or discarded by recovery.
- **Priority:** must

#### AC-PER-725.1 — Save-as copies the closure and sets the location

- **Criterion:** `project.save_as` of an untitled project copies the closure to the chosen location and sets `location` to that location. Fails when the copied closure differs from the closure of the project's scratch store, or when `location` is not set to the chosen location.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [untitled_project("P1", scratch("S1"))].
do := [project_save_as("P1", target("T1"))].
expect := [closure_copied_to_target == true, location_after == target("T1")].
```

#### AC-PER-725.2 — Scratch store deleted at its end

- **Criterion:** A scratch store is deleted after its project is saved, closed with `discard_scratch`, or discarded by recovery, as `commands-project-document.md` section 2 states. Fails when a scratch store still exists after one of these three events, or when a scratch store is deleted before its project is saved, closed with `discard_scratch`, or discarded by recovery.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scratch_store("P1", "S1"), scratch_store("P2", "S2"), scratch_store("P3", "S3")].
do := [save_project("P1"), close_with_discard_scratch("P2"), discard_by_recovery("P3")].
expect := [scratch_exists_after_save == false, scratch_exists_after_discard == false, scratch_exists_after_recovery_discard == false, scratch_deleted_before_its_event == false].
```

### TEST-PER-726 — Save-as and scratch store lifetime
- **Verifies:** AC-PER-725.1, AC-PER-725.2
- **Method:** integration

### TEST-PER-727 — Commit record written by the adapter
- **Verifies:** AC-PER-027.2
- **Method:** static-analysis

### TEST-PER-728 — Store output routing by purpose
- **Verifies:** AC-PER-025.2, AC-PER-025.3, AC-PER-025.4, AC-PER-025.5, AC-PER-025.6, AC-PER-025.7, AC-PER-025.8, AC-PER-025.9, AC-PER-025.10, AC-PER-025.11, AC-PER-025.12, AC-PER-025.13, AC-PER-025.14, AC-PER-025.15, AC-PER-025.16, AC-PER-025.17, AC-PER-025.18
- **Method:** integration

### TEST-PER-729 — Transitions perform no I/O
- **Verifies:** AC-PER-026.2
- **Method:** integration

### TEST-PER-730 — Append batch is one revision
- **Verifies:** AC-PER-027.3
- **Method:** property

### TEST-PER-731 — Failure table and announcements
- **Verifies:** AC-PER-029.2, AC-PER-029.3, AC-PER-029.4, AC-PER-029.5, AC-PER-029.6, AC-PER-029.7, AC-PER-029.8, AC-PER-029.9, AC-PER-029.10, AC-PER-029.11, AC-PER-029.12, AC-PER-029.13, AC-PER-029.14, AC-PER-029.15, AC-PER-029.16
- **Method:** integration

### TEST-PER-737 — Batch size constants
- **Verifies:** AC-PER-027.4
- **Method:** unit

## 8. Security considerations

- Store requests name files only by the boundary's location values. The core cannot name a file outside the project's
  binding, because `StoreLocation` values come from the binding or from a user's explicit save-as command.
- `Delete` is emitted only by commands that carry `ConfirmedByUser` (recovery discard and scratch removal); the core
  refuses it otherwise with `err:store.confirmation_required`.
- Object bytes in results are verified by the adapter against the requested hash, so a substituted object is
  `err:store.corrupt`.
- A `BrowserHandle` token is an opaque key into the adapter's table; the core never receives a file name from it. A `FileToken` is session data: it is never written to the project store, a revision or the command log.
[checks: AC-PER-722.2, AC-PER-722.3, AC-PER-722.4, AC-PER-722.5]

## 9. Testing

TEST-PER-025 to TEST-PER-029 in `tests.md`.

## 10. Acceptance criteria

REQ-PER-025 to REQ-PER-029 (§3 to §7), and REQ-PER-116, REQ-PER-117 and REQ-PER-119 (`store-requests-io.md` §1 to §3).

## References

- ARCH `architecture/effects-jobs.md` and `architecture/runtime.md` (this repository), for the effect and runner model.
- Ordering of effects and results: ADR-0106 (this repository).
- WHATWG File System Standard, https://fs.spec.whatwg.org/
