# Native single-file pack format

Owner: PER. Contract basis: contracts §15 (append-only pack with checksummed records), ADR-0006 (native store is a
single append-only pack or a directory), ADR-0851 (record layout and recovery rule), ADR-0862 (batch commit and the
state restored after a crash), ADR-0865 (lock handover on replacement). The pack is the byte format of the native
project file and of the browser project file in OPFS (`layouts.md` §3). The format is defined here byte by byte; the
adapters only move bytes.

## 1. Overview

A pack is a 64-byte header followed by a sequence of records. Each record is a 24-byte header, a payload, and a
32-byte BLAKE3 digest. Records are only appended. Four record types exist:

| Type | Name | Payload |
|---|---|---|
| 1 | `Object` | An object envelope and its hash (§4.1) |
| 2 | `RefUpdate` | One branch head written as a whole (§4.2) |
| 3 | `Checkpoint` | A save, autosave or named checkpoint marker (§4.3) |
| 4 | `Commit` | The close of one append batch: its record count, digest and id counters (§4.4) |

Records are grouped in **batches**. A batch is the records of one `Append` request followed by exactly one `Commit`
record. The file's meaning is the replay of its committed batches in order. A reader reconstructs the object index,
the branch heads and the checkpoints from the committed records alone (ADR-0851, ADR-0862).

## 2. File header

All integers are little-endian unless marked BE.

| Offset | Size | Field | Value |
|---|---|---|---|
| 0 | 8 | `magic` | ASCII `EIDOPACK` |
| 8 | 2 | `format_version` | `1` |
| 10 | 2 | `reserved` | `0` |
| 12 | 16 | `project_id` | `Id<Project>` raw value, BE (DATA identity §2) |
| 28 | 8 | `created_at` | `Timestamp` milliseconds, i64 |
| 36 | 8 | `generation` | Pack generation, starts at 1, incremented by each compaction (§6) |
| 44 | 20 | `reserved` | all zero |

Total 64 bytes. A header whose `magic` is not `EIDOPACK`, whose reserved bytes are not zero, or whose
`format_version` is zero is `err:store.corrupt`. A `format_version` greater than `1` is `err:store.unsupported_format`. [checks: AC-PER-687.1, AC-PER-687.2]

```rust
pub const PACK_MAGIC: [u8; 8] = *b"EIDOPACK";
pub const PACK_FORMAT_VERSION: u16 = 1;
pub const PACK_HEADER_BYTES: u64 = 64;
pub const RECORD_MAGIC: [u8; 4] = *b"EREC";
pub const RECORD_HEADER_BYTES: u64 = 24;
pub const RECORD_DIGEST_BYTES: u64 = 32;
pub const RECORD_PAYLOAD_MAX: u32 = 64 * 1024 * 1024 + 32;  // OBJECT_BYTES_MAX + 32: an Object payload is hash + envelope
pub const COMMIT_PAYLOAD_MAX: u32 = 128 * 1024;             // Commit payload: 48 fixed bytes + counters (§4.4)
pub const MAX_PACK_OBJECTS: u64 = 4_194_304;                    // Object records per pack (ADR-0870)
pub const SCAN_CHUNK_BYTES: u32 = 8 * 1024 * 1024;              // scan read size (ADR-0870)
pub const PACK_BYTES_MAX_NATIVE: u64 = 16 * 1024 * 1024 * 1024; // 16 GiB
pub const PACK_BYTES_MAX_WASM: u64 = 1024 * 1024 * 1024;        // 1 GiB; wasm32 address space (§8.3)

pub struct PackHeader {
    pub project_id: Id<Project>,
    pub created_at: Timestamp,
    pub generation: u64,
}
```

## 3. Record layout

```text
offset  size  field
0       4     magic            ASCII "EREC"
4       1     record_type      1 Object, 2 RefUpdate, 3 Checkpoint, 4 Commit; other values are corrupt
5       1     flags            must be 0 in format version 1
6       2     reserved         must be 0
8       8     seq              record sequence number, first record of a generation is 1, +1 per record
16      4     payload_len      bytes of payload, at most RECORD_PAYLOAD_MAX (COMMIT_PAYLOAD_MAX for type 4)
20      4     reserved         must be 0
24      n     payload          n = payload_len, layout by record_type (§4)
24+n    32    digest           BLAKE3-256 over bytes [0, 24+n): header and payload
```

The record occupies `24 + n + 32` bytes. The digest covers the header, so a changed `seq`, `record_type` or
`payload_len` fails verification. There is no other checksum. A writer asked to write a record whose payload exceeds
`RECORD_PAYLOAD_MAX` (or `COMMIT_PAYLOAD_MAX` for type 4) refuses it with `err:store.record_too_large` and writes
nothing; an `Object` envelope within `OBJECT_BYTES_MAX` never reaches this refusal, because its record payload is at most
`RECORD_PAYLOAD_MAX` (object-model.md §4). [checks: AC-PER-010.3, AC-PER-687.3, AC-PER-687.4]

### REQ-PER-010 — Record layout is exact and verifiable

- **Statement:** Every record has the layout of §3; a writer produces exactly this layout, and a reader accepts a record only when its magic, type, flags, reserved fields, length bound and digest are valid.
- **Priority:** must

#### AC-PER-010.1 — Writer output is canonical

- **Criterion:** For 10,000 generated records of every type, the bytes written equal the layout of §3 computed independently by the test oracle, with zero differing bytes; the digest recomputed by the oracle matches in 100% of cases.
- **Verification:** conformance
- **Class:** exact

```test
kind := conformance.
given := [generated(10000, record(every_record_type))].
reference := independent_test_oracle_record_layout.
expect := [bytes_written == oracle_layout_bytes, oracle_recomputed_digest_matches == true].
tolerance := exact.
```

#### AC-PER-010.2 — Reader rejects every single-byte corruption

- **Criterion:** For 10,000 generated records, flipping any one byte of the header or payload or digest yields a rejection (never an accepted record with different content), in 100% of flips.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(R, generated_record,
        all(K, byte_position,
            holds(array.any(record_positions(R), Same(K)))
            => holds(reader_rejects(flip_byte(R, K))))).
evidence := sampled(gen.Record, 10000).
```

#### AC-PER-010.3 — Record occupies 24 + n + 32 bytes
- **Criterion:** For every record, the bytes it occupies equal 24 plus its payload length n plus 32. Fails when the size on disk of any record differs from 24 + n + 32.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, record_case, holds(record_size_bytes(R) == 24 + record_payload_len(R) + 32)).
evidence := universal.
```

## 4. Payloads

### 4.1 `Object` (type 1)

```text
payload = hash (32 bytes, ContentHash) || object_bytes (the object envelope, DATA serialization §4)
```

The writer checks `BLAKE3-256(object_bytes) == hash` before writing (INV-PER-001). A record whose object does not
hash to its `hash` field is `err:store.corrupt`. An object record whose payload is shorter than 33 bytes is corrupt. [checks: AC-PER-688.1, AC-PER-688.2, AC-PER-688.3]

### 4.2 `RefUpdate` (type 2)

The payload is one canonical encoding (DATA `serialization.md` §2) of

```rust
pub struct RefUpdate {
    pub branch: Id<Branch>,                     // BranchId (revisions-branches.md §4)
    pub head: Option<RevisionRef>,              // None removes the head (branch deleted)
    pub expected_old: Option<RevisionId>,       // head id before the update; None for a create
    pub reason: RefReason,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RefReason { Create, Commit, Undo, Redo, GoTo, FastForward, Merge, Revert, Delete, Compact, Recovery }
```

Reading applies the update when `expected_old` equals the current head id (or both are absent for a create). A
mismatch is `err:store.corrupt` because a writer only appends updates that it computed from the same state. The
branch definition itself is not in a `RefUpdate`: it is in the `ProjectRoot` of the revision that created it
(`revisions-branches.md` §4). `RefReason::Recovery` marks heads reset by `project.discard_recovery`
(`commands-project-document.md` §2). [checks: PC-C4-39, AC-PER-689.1, AC-PER-689.2]

### 4.3 `Checkpoint` (type 3)

```rust
pub struct CheckpointRecord {
    pub kind: CheckpointKind,
    pub project: Id<Project>,
    pub heads: OrdMap<Id<Branch>, RevisionRef>,     // every branch head at this moment (Save, Autosave)
    pub open_documents: OrdMap<Id<Document>, Id<Branch>>, // Save only: the documents open and their checked-out branch
    pub document: Option<Id<Document>>,             // Named and NamedDeleted
    pub name: Option<CheckpointName>,               // Named and NamedDeleted (commands-history-revision-branch.md §2)
    pub named: Option<ContentHash>,                 // Named: hash of the Checkpoint object (kind 17)
    pub at: Timestamp,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CheckpointKind { Save, Autosave, Named, NamedDeleted }
```

- `Save` records the heads that the user saved and the documents that were open. `saved_at` of each document is the
  head of its checked-out branch in the latest `Save` record. A document with no `Save` record is dirty from its
  creation.
- `Autosave` records the heads written by the last autosave (`autosave-recovery.md`). It never changes `saved_at`.
- `Named` records a named checkpoint of one document. `NamedDeleted` removes the name from the index. Both are
  applied in record order, so the name index after a scan is the result of replaying them (REQ-PER-111).
[checks: AC-PER-689.3, AC-PER-689.4]

### 4.4 `Commit` (type 4)

```rust
pub struct CommitRecord {
    pub first_seq: u64,                                 // seq of the first record of the batch
    pub count: u32,                                     // number of records of the batch, excluding this one
    pub batch_digest: ContentHash,                      // BLAKE3-256 over the 32-byte digests of those records, in order
    pub counters: OrdMap<ReplicaId, u64>,               // working id counters after the batch (ADR-0862)
}
```

The payload is `first_seq` (u64 LE), `count` (u32 LE), four zero bytes, `batch_digest` (32 bytes), then the
canonical postcard encoding of `counters`. The fixed part is 48 bytes; the payload is at most `COMMIT_PAYLOAD_MAX`.
`count` is at least 1. A `Commit` whose count, first sequence number or digest does not match the staged records is
`err:store.corrupt`. [checks: AC-PER-690.1, AC-PER-690.2]

### REQ-PER-011 — Records are written only by append, in sequence

- **Statement:** A pack is only ever extended at its end. Each record's `seq` is one more than the previous record's `seq` in the same generation, starting at 1, and a writer never rewrites or moves earlier bytes except through compaction (§6).
- **Priority:** must

#### AC-PER-011.1 — Append-only sequence

- **Criterion:** For 1,000 generated command sequences with random record types, the file prefix after every step is byte-identical to the prefix after the previous step; the `seq` values are exactly 1..=N with no gap and no repeat, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, command_sequence_random_records,
        all(St, append_step,
            holds(array.any(steps(Q), Same(St)))
            => holds(file_prefix_bytes(after(St), file_length(before(St))) == file_bytes(before(St))
                and record_seqs(after(St)) == array.tabulate(record_count(after(St)), I, I + 1)))).
evidence := sampled(gen.CommandSequenceRandomRecords, 1000).
```

### REQ-PER-012 — Duplicate objects are not written twice

- **Statement:** A writer appends an `Object` record only when the object's hash is not already in the pack's object index.
- **Priority:** must

#### AC-PER-012.1 — Deduplication

- **Criterion:** For 10,000 generated append batches drawn from a pool of 500 objects, the number of `Object` records in the file equals the number of distinct hashes written, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Bs, append_batch_set(500),
        holds(object_record_count(Bs) == distinct_hashes_written(Bs))).
evidence := sampled(gen.AppendBatches(500), 10000).
```

## 5. Durability, batches and writes

| Level | Operation | Guarantee |
|---|---|---|
| D0 | `Append` | The batch's records and its `Commit` are written with write calls that return success. After a process crash the batch is present; after a power loss it may be absent. |
| D1 | `Sync` | D0 followed by a flush of the file's data to the storage device (native: `FlushFileBuffers` on Windows, `fsync` on POSIX; OPFS: `FileSystemSyncAccessHandle.flush()`). After `Sync` returns, the batches are durable across power loss. |
[checks: AC-PER-691.1, AC-PER-691.2]

Commands append revisions at D0 (`autosave-recovery.md` §1). `project.save`, `project.save_as`, `project.close`,
`project.compact` and autosave use D1. A record is never considered written until its effect returns success
(`store-api.md`). A batch is **committed** when its `Commit` record is written; a batch without a verified `Commit` is
never applied. [checks: AC-PER-691.3]

### REQ-PER-013 — A returned append is visible after a process crash

- **Statement:** Once a D0 `Append` effect reports success, every record in that batch is readable by the next scan after a process crash or kill (no power loss), and the batch is either entirely committed or entirely absent after any crash (torn batches are truncated by §7).
- **Priority:** must

#### AC-PER-013.1 — Crash injection

- **Criterion:** In 2,000 runs that kill the writer at a random byte offset during an append batch, the scan after restart applies exactly the batches whose `Append` reported success and no record of a batch whose `Commit` is absent or does not verify; 100% of runs.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Rn, writer_kill_run,
        holds(applied_batches(Rn) == successful_append_batches(Rn)
            and unverified_batch_records_applied(Rn) == 0)).
evidence := sampled(gen.WriterKillRun, 2000).
```

## 6. Compaction

Compaction rewrites the reachable content of a pack into a new file. Its inputs are the object index, the branch heads,
the checkpoints and the roots of `dependencies-cache-gc.md` §2. [checks: PC-C4-40, AC-PER-014.3]

1. Create `<name>.compact-<generation+1>` next to the pack (`layouts.md` §2 and §3.1 name the staging file). Write the
   header with `generation + 1`.
2. Write every reachable `Object` record, in ascending hash order, in batches of at most `MAX_APPEND_BATCH_BYTES`; each
   batch is closed by its `Commit`.
3. Write one `RefUpdate` per live branch head (reason `Compact`), in ascending `BranchId` order, in the final batch. Each has
   `expected_old: None` (a create on the new generation, since the new file holds no earlier head) and `head` equal to the
   live head before compaction. A writer that records the pre-compaction head id as `expected_old` would make every later
   open of the pack fail with `err:store.corrupt` (§4.2).
4. Write the latest `Save` and `Autosave` checkpoint and every surviving `Named` checkpoint, in order of `at`, then kind,
   in the final batch, with its `Commit`.
5. Sync the temporary file (D1).
6. Lock the temporary file (`layouts.md` §4), replace the pack by renaming the temporary file over it (§8.2), then
   switch the writer's handle to the renamed file.
[checks: AC-PER-692.1, AC-PER-692.2, AC-PER-692.3, AC-PER-692.4, AC-PER-692.5, AC-PER-692.6]

A compaction that fails before step 6 leaves the pack unchanged. A temporary file that remains after a restart is
deleted by the next writer that holds the lock, after the pack has verified. Compaction keeps no record of the old
generation except the `Compact` reasons; no history is lost, because history is the set of revisions, which are
objects. [checks: PC-C4-41, AC-PER-692.7, AC-PER-692.8, AC-PER-014.2]

### REQ-PER-014 — Compaction is atomic and keeps all reachable content

- **Statement:** After a compaction the pack contains every object reachable from its branch heads, checkpoints and named checkpoints, and no other object; the replacement is atomic, so a reader sees either the old file or the new file.
- **Priority:** must

#### AC-PER-014.1 — Reachability preserved

- **Criterion:** For 500 generated packs with random histories, the set of object hashes after compaction equals the reachable set computed independently, and every branch head and checkpoint decodes to the same logical state; every `Compact` `RefUpdate` has `expected_old` `None`, and the compacted pack opens with `err:store.corrupt` for no branch and with every head equal to its pre-compaction head, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pack_history,
        holds(compacted_object_hashes(P) == independent_reachable_hashes(P)
            and every_head_and_checkpoint_decodes_equal(P)
            and all_compact_ref_expected_old_none(P)
            and store_corrupt_branches_after_open(P) == array.empty()
            and heads_after_open(P) == heads_before_compaction(P))).
evidence := sampled(gen.PackHistory, 500).
```

#### AC-PER-014.2 — Crash during compaction

- **Criterion:** For 1,000 runs that kill the compactor at a random step before step 6, the pack opened afterwards is byte-identical to the pack before compaction, and the temporary file is removed by the next writer open, in 100% of runs.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Rn, compaction_kill_run,
        (holds(kill_step(Rn) < 6)
            => holds(pack_bytes_after_reopen(Rn) == pack_bytes_before_compaction(Rn)
                and (\+ temp_file_exists_after_writer_open(Rn))))).
evidence := sampled(gen.CompactionKillRun, 1000).
```

#### AC-PER-014.3 — Compaction keeps reachable content only
- **Criterion:** After project compaction the new file holds every reachable object and no unreachable one, in a file separate from the old pack. Fails when an unreachable object is in the new file, a reachable one is missing, or the new file is the old file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_history(), reachable_objects(), unreachable_objects()].
do := [project_compact()].
expect := [new_file_holds_all_reachable == true, unreachable_objects_in_new_file == 0, new_file_is_separate_from_old == true].
```

#### AC-PER-014.4 — Windows native replacement is durable
- **Criterion:** On Windows native the temporary file is written and synced before the rename, and the rename is MoveFileExW with MOVEFILE_REPLACE_EXISTING and MOVEFILE_WRITE_THROUGH, so the replacement is durable when it returns. Fails when the temporary file is not synced before the rename or the rename uses other flags.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_on_windows_native()].
do := [project_compact()].
expect := [temp_file_synced_before_rename == true, rename_call == "MoveFileExW", rename_flags == "MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH", replacement_durable_on_return == true].
```

#### AC-PER-014.5 — POSIX replacement is followed by a directory sync
- **Criterion:** On POSIX native the rename is followed by a directory sync. Fails when the directory sync does not follow the rename.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_on_posix_native()].
do := [project_compact()].
expect := [rename_then_directory_sync == true].
```

#### AC-PER-014.6 — Windows writer share flags and lock
- **Criterion:** The Windows writer opens the pack with FILE_SHARE_READ, FILE_SHARE_WRITE and FILE_SHARE_DELETE, so the rename is permitted while its old handle is open, and the temporary file is locked before the rename. Fails when the share flags differ, the rename is refused while the old handle is open, or the temporary file is not locked before the rename.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [writer_open_on_windows_native()].
do := [project_compact()].
expect := [writer_share_flags == "FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE", rename_while_old_handle_open == true, temp_locked_before_rename == true].
```

#### AC-PER-014.7 — Browser replacement with move()
- **Criterion:** In the browser the staging file is moved over the pack with the sync access handle closed first, and compaction without move() is refused with err:store.compaction_unsupported. Fails when the handle is open during the move, the move does not replace the pack, or compaction without move() is not refused with that code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_in_opfs(), browser_with_move(), browser_without_move()].
do := [compact_in(browser_with_move()), compact_in(browser_without_move())].
expect := [sync_handle_closed_before_move == true, move_over_pack == true, result(2) == Err("store.compaction_unsupported")].
```

## 7. Scanning and crash recovery

Opening a pack reads it once from the start, sequentially, in chunks of at most `SCAN_CHUNK_BYTES`. The scan holds the
object index (one 48-byte entry per `Object` record, at most `MAX_PACK_OBJECTS` records) and the staged records of one
batch; a pack whose `Object` record count would exceed `MAX_PACK_OBJECTS` is refused with `err:store.pack_too_large`
(details `reason = object_count`) before the index is extended. The open budget and its measurement are in AC-PER-015.3
(ADR-0870). The scan stages the records of the current batch and applies the batch when its `Commit` verifies. It keeps the expected sequence number `s` (starting at 1), the byte offset `o` of the next
record (starting at 64), and the offset `c` of the end of the last committed batch (starting at 64). [checks: PC-C4-42, AC-PER-693.1]

```text
scan(file):
  read header; validate (§2)
  o = 64; s = 1; c = 64; staged = []
  loop:
    if file_len - o == 0: stop CLEAN at o
    if file_len - o < 24 + 32: stop TORN at o
    read header at o
    if magic != "EREC" or type not in {1,2,3,4} or flags != 0 or reserved != 0: stop BAD at o
    if payload_len > (type == 4 ? COMMIT_PAYLOAD_MAX : RECORD_PAYLOAD_MAX): stop BAD at o
    if o + 24 + payload_len + 32 > file_len: stop TORN at o
    read payload and digest; if digest != BLAKE3(bytes[o .. o+24+payload_len]): stop BAD at o
    if seq != s: stop BAD at o
    if type != 4: staged.push(record); o += 24 + payload_len + 32; s += 1; continue
    verify Commit: count == len(staged), first_seq == staged[0].seq (or s if empty is refused: count >= 1),
                   batch_digest == BLAKE3 over the staged records' digests in order
    if verification fails: stop BAD at o
    apply staged records, then the Commit; staged = []; c = o + 24 + payload_len + 32
    o += 24 + payload_len + 32; s += 1
  classify the stop:
    CLEAN with staged empty: nothing to do
    CLEAN with staged non-empty, or TORN, or BAD without a valid successor (below):
        the bytes from c to file end are an uncommitted or damaged tail
    BAD with a valid successor: err:store.corrupt (offset o). The pack is not modified.
```

A **valid successor** of a BAD stop at `o` is a record starting at some offset `p > o` whose magic, type, flags,
reserved fields and length bound are valid, whose digest verifies over its own bytes, and whose `seq` is greater than
`s`. The search tests candidate offsets in increasing order, and it is bounded by `RESYNC_CANDIDATES_MAX` = 65,536
candidates and `RESYNC_HASH_BYTES_MAX` = 1 GiB of hashed bytes. When a bound is reached before a successor is found,
the stop is reported as `err:store.corrupt` with details `reason = scan_limit`, which is the safe result: the file is
not modified and the user chooses a recovery. [checks: AC-PER-015.4, AC-PER-016.2]

Rules:

1. A writer (lock holder, `layouts.md` §4) truncates the file to `c` when the stop leaves an uncommitted or damaged
   tail with no valid successor, and then continues appending. Each truncation is reported as diagnostic
   `store.tail_truncated` with the number of bytes removed.
2. A read-only open never modifies the file. It reports the tail as a warning and serves the committed records up to `c`.
3. A `err:store.corrupt` result never truncates data. The user chooses a recovery (`project.recover`,
   `autosave-recovery.md`), or opens the last committed prefix read-only.
4. The state restored after a crash is the state of the last committed batch (ADR-0862).
[checks: AC-PER-015.5, AC-PER-015.6, AC-PER-015.7, AC-PER-015.8]

### REQ-PER-015 — Recovery stops at the last committed batch and never discards a valid later record

- **Statement:** Opening a pack after a crash yields the state of the longest prefix of committed batches. A damaged record that is followed by a valid record is reported as corruption and the file is not truncated.
- **Priority:** must

#### AC-PER-015.1 — Torn tail recovery

- **Criterion:** For 5,000 generated packs cut at random offsets, the scan returns exactly the records of the longest prefix of committed batches, truncates the file to that prefix length when open for writing, and reports the tail as TORN, uncommitted, or BAD-without-successor; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Pk, cut_pack,
        holds(scan_records(Pk) == longest_committed_prefix_records(Pk)
            and truncated_length_when_opened_for_writing(Pk) == longest_committed_prefix_length(Pk)
            and (tail_report_kind(Pk) == Torn() or tail_report_kind(Pk) == Uncommitted()
                or tail_report_kind(Pk) == BadWithoutSuccessor()))).
evidence := sampled(gen.CutPack, 5000).
```

#### AC-PER-015.2 — Mid-file corruption is refused

- **Criterion:** For 5,000 generated packs with one flipped byte in a middle record followed by at least one valid record, the open returns `err:store.corrupt` with the offset of the damaged record and the file length is unchanged; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Pk, pack_with_middle_corruption,
        holds(open_result(Pk) == Err("store.corrupt")
            and error_detail(open_result(Pk), "offset") == damaged_record_offset(Pk)
            and file_length_after_open(Pk) == file_length_before_open(Pk))).
evidence := sampled(gen.MiddleCorruptionPack, 5000).
```

#### AC-PER-015.3 — Open budget and object bound

- **Criterion:** Opening the pack `WL-PACK-A` (`performance/workloads.md` §3: 1,000,000 `Object` records, 300,000,064 bytes, about 286 MiB) completes within 3,000 ms on the class HW-A of `performance/hardware.md` §3, measured as the 95th percentile of 20 runs with the harness of `performance/measurement.md`; and a generated pack with `MAX_PACK_OBJECTS + 1` `Object` records is refused with `err:store.pack_too_large` (`reason = object_count`) with the file length unchanged, in 100% of cases.
- **Verification:** perf-regression
- **Class:** approximate (tolerance: the 3,000 ms bound, stated above)

```test
kind := perf_regression.
workload := "WL-PACK-A".
hardware := "HW-A".
percentile := 95.
threshold := [bound(pack_open_ms, "AC-PERF-065.1")].
runs := 20.
expect := [pack_open_ms =< 3000, refused_pack_result == Err("store.pack_too_large"), refused_pack_reason == "object_count", refused_pack_object_count == 4194305, refused_pack_file_length_unchanged == true].
```

#### AC-PER-015.4 — Valid successor
- **Criterion:** A candidate offset is a valid successor of a BAD stop at o exactly when it is a record starting at p > o whose magic, type, flags, reserved fields and length bound are valid, whose digest verifies, and whose seq is greater than the expected sequence number. Fails when a candidate satisfying every condition is not a valid successor, or a candidate violating one is.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, successor_case, holds(is_valid_successor(C) == (offset(C) > bad_stop_offset(C) and magic_valid(C) and record_type_valid(C) and flags_valid(C) and reserved_valid(C) and length_bound_valid(C) and digest_verifies(C) and seq(C) > expected_seq(C)))).
evidence := universal.
```

#### AC-PER-015.5 — Writer truncates an uncommitted tail
- **Criterion:** A writer that meets an uncommitted or damaged tail with no valid successor truncates the file to the end c of the last committed batch and then continues appending. Fails when the file is not truncated to c, or the writer cannot append afterwards.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_uncommitted_tail_no_successor()].
do := [writer_open()].
expect := [file_length == committed_prefix_length, append_after_open_succeeds == true].
```

#### AC-PER-015.6 — Truncation is reported
- **Criterion:** Each truncation is reported as diagnostic store.tail_truncated with the number of bytes removed. Fails when a truncation is not reported, is reported under another code, or reports the wrong byte count.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_uncommitted_tail_no_successor(), pack_with_damaged_tail_no_successor()].
do := [writer_open()].
expect := [diagnostic_code == "store.tail_truncated", diagnostic_bytes_removed == tail_length()].
```

#### AC-PER-015.7 — Read-only open never modifies the file
- **Criterion:** A read-only open never modifies the file, reports the damaged tail as a warning, and serves the committed records up to c. Fails when the file bytes change, the tail is not reported as a warning, or the served records differ from the committed records up to c.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_damaged_tail()].
do := [open_read_only()].
expect := [file_bytes_unchanged == true, tail_reported_as_warning == true, served_records == committed_records_up_to_c].
```

#### AC-PER-015.8 — Corruption result never truncates
- **Criterion:** A err:store.corrupt result never truncates data. Fails when an open that returns err:store.corrupt truncates the file.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_mid_file_corruption_and_valid_successor()].
do := [writer_open()].
expect := [error_code == "store.corrupt", file_length_unchanged == true].
```

### REQ-PER-016 — The scan bound holds on adversarial payloads

- **Statement:** A payload that contains the record magic cannot make the successor search exceed its candidate or hashed-byte bound, and a search that reaches a bound refuses without modifying the file.
- **Priority:** must

#### AC-PER-016.1 — Adversarial resynchronisation

- **Criterion:** For 500 generated packs whose object payloads contain `EREC` at every 16-byte offset, with one corrupted record in the middle, the successor search examines at most `RESYNC_CANDIDATES_MAX` candidates and hashes at most `RESYNC_HASH_BYTES_MAX` bytes, and returns either the corruption result with the offset or the `scan_limit` reason with the file unchanged; 100% of cases.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(Pk, adversarial_resync_pack,
        holds(resync_candidates_examined(Pk) =< limit.per_resync_candidates_max
            and resync_hashed_bytes(Pk) =< limit.per_resync_hash_bytes_max)
        & holds((open_result(Pk) == Err("store.corrupt") and error_detail(open_result(Pk), "offset") == damaged_record_offset(Pk))
            or (error_detail(open_result(Pk), "reason") == "scan_limit" and file_length_after_open(Pk) == file_length_before_open(Pk)))).
evidence := sampled(gen.AdversarialResyncPack, 500).
```

#### AC-PER-016.2 — Bounded search refuses without modifying the file
- **Criterion:** When the successor search reaches a bound before a successor is found, the open returns err:store.corrupt with reason scan_limit and the file length is unchanged. Fails when a search that reached a bound without a successor is not refused with that code and reason, or the file length changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Pk, bounded_search_case, holds(search_bound_reached(Pk) and (\+ successor_found(Pk))) => holds(open_result(Pk) == Err("store.corrupt") and error_detail(open_result(Pk), "reason") == "scan_limit" and file_length_after_open(Pk) == file_length_before_open(Pk))).
evidence := universal.
```

### REQ-PER-687 — Pack header and record size limits
- **Statement:** A pack header is 64 bytes and is refused with err:store.corrupt when its magic, reserved bytes or format version is wrong, and with err:store.unsupported_format when its version is above 1; a writer refuses a record whose payload exceeds its limit and writes nothing, and an Object envelope within OBJECT_BYTES_MAX never reaches that refusal.
- **Priority:** must

#### AC-PER-687.1 — Header gate
- **Criterion:** A pack header is 64 bytes, and a header whose magic is not EIDOPACK, whose reserved bytes are not zero, or whose format_version is zero is err:store.corrupt. Fails when the header is not 64 bytes, or such a header opens without err:store.corrupt.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(pack_header_bytes() == 64)
    & all(H, pack_header_case, holds(magic_bad(H) or reserved_nonzero(H) or format_version(H) == 0) => holds(open_header(H) == Err("store.corrupt"))).
evidence := [concrete, universal].
```

#### AC-PER-687.2 — Unsupported format version
- **Criterion:** A header whose format_version is greater than 1 is err:store.unsupported_format. Fails when such a header is not refused with that code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, pack_header_case, holds(format_version(H) > 1) => holds(open_header(H) == Err("store.unsupported_format"))).
evidence := universal.
```

#### AC-PER-687.3 — Record payload above its limit is refused
- **Criterion:** A writer asked to write a record whose payload exceeds RECORD_PAYLOAD_MAX (COMMIT_PAYLOAD_MAX for type 4) refuses it with err:store.record_too_large and writes nothing. Fails when such a record is written, or is refused with bytes written.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, record_write_case, holds(payload_len(W) > (record_type(W) == 4 -> limit.commit_payload_max ; limit.record_payload_max)) => holds(write_record(W) == Err("store.record_too_large") and bytes_written(W) == 0)).
evidence := universal.
```

#### AC-PER-687.4 — Object envelope never reaches the record refusal
- **Criterion:** An Object envelope within OBJECT_BYTES_MAX never reaches the record_too_large refusal, because its record payload is at most RECORD_PAYLOAD_MAX. Fails when such an envelope is refused with err:store.record_too_large, or its record payload exceeds RECORD_PAYLOAD_MAX.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, object_envelope_case, holds(envelope_len(E) =< limit.object_bytes_max) => holds(write_object_record(E) \== Err("store.record_too_large") and 32 + envelope_len(E) =< limit.record_payload_max)).
evidence := universal.
```

### REQ-PER-688 — Object record hash check
- **Statement:** A writer checks BLAKE3-256 of an object against its hash before writing an Object record; a record whose object does not hash to its hash field is err:store.corrupt; an Object record with a payload shorter than 33 bytes is corrupt.
- **Priority:** must

#### AC-PER-688.1 — Hash checked before write
- **Criterion:** Before writing an Object record the writer checks BLAKE3-256 of the object bytes against the hash, and writes the record when they agree. Fails when a record is written without that check, or a matching record is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [object_record_pending("H1", object_bytes_hashing_to("H1"))].
do := [writer_append_object()].
expect := [hash_checked_before_write == true, record_written == true].
```

#### AC-PER-688.2 — Hash mismatch on a record is corrupt
- **Criterion:** An Object record whose object does not hash to its hash field is err:store.corrupt. Fails when such a record is accepted, or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [object_record_with_hash_mismatch()].
do := [scan_pack()].
expect := [error_code == "store.corrupt", record_refused == true].
```

#### AC-PER-688.3 — Short Object payload is corrupt
- **Criterion:** An Object record whose payload is shorter than 33 bytes is corrupt. Fails when such a record does not scan as err:store.corrupt.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, object_record_case, holds(record_payload_len(R) < 33) => holds(scan_outcome(R) == Err("store.corrupt"))).
evidence := universal.
```

### REQ-PER-689 — RefUpdate and checkpoint records
- **Statement:** A RefUpdate is applied when its expected_old equals the current head, and a mismatch is err:store.corrupt; a Recovery RefUpdate marks a head reset by project.discard_recovery; Save records give the saved heads, the open documents and saved_at, and Autosave records give the last autosave heads without changing saved_at.
- **Priority:** must

#### AC-PER-689.1 — RefUpdate applied when expected_old matches
- **Criterion:** A RefUpdate whose expected_old equals the current head is applied, and one whose expected_old does not match is err:store.corrupt. Fails when a matching update is not applied, or a mismatching one is not err:store.corrupt.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_update("H_old", "H_new"), pack_with_update_mismatch("H_x", "H_y")].
do := [scan_pack(1), scan_pack(2)].
expect := [result(1) == Ok(), head_after_scan(1) == "H_new", result(2) == Err("store.corrupt")].
```

#### AC-PER-689.2 — Recovery reason marks a discarded head
- **Criterion:** A RefUpdate with reason Recovery marks a head reset by project.discard_recovery. Fails when a Recovery RefUpdate does not mark its head as reset by that command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(U, ref_update_case, holds(ref_reason(U) == Recovery()) => holds(heads_reset_by(U) == "project.discard_recovery")).
evidence := universal.
```

#### AC-PER-689.3 — Save record
- **Criterion:** A Save record records the saved heads and the open documents; saved_at of each document is the head of its checked-out branch in the latest Save record; a document with no Save record is dirty from its creation. Fails when the record's heads or open documents differ, saved_at differs from that head, or a document without a Save record is not dirty.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(2), checked_out_heads()].
do := [project_save()].
expect := [save_record_heads == heads_before_save, saved_at_matches_checked_out_head == true, document_without_save_is_dirty == true].
```

#### AC-PER-689.5 — First batch of a new pack
- **Criterion:** The first batch written by project.new holds the Object records of the baseline ProjectRoot and the Project value, the RefUpdate for the reserved project branch and its baseline checkpoint, then one Commit. Fails when the batch holds other records, lacks one of these, or is not closed by a single Commit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_new_fixture()].
do := [project_new()].
expect := [first_batch_object_kinds == ["ProjectRoot", "Project"], first_batch_refupdate_branch == "project", first_batch_has_baseline_checkpoint == true, first_batch_commit_count == 1, first_batch_closed_by_single_commit == true, first_batch_other_record_count == 0, first_batch_last_record_kind == "Commit"].
```

#### AC-PER-689.4 — Autosave record
- **Criterion:** An Autosave record records the heads written by the last autosave and never changes saved_at. Fails when the record's heads differ from those of the last autosave or saved_at changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents(2), last_autosave_saved_at("T0")].
do := [autosave()].
expect := [autosave_record_heads == heads_at_autosave, saved_at_unchanged == true].
```

### REQ-PER-690 — Commit record payload and consistency
- **Statement:** A Commit payload is first_seq (u64 LE), count (u32 LE), four zero bytes, batch_digest (32 bytes), then the postcard counters, with a fixed part of 48 bytes; a Commit with count 0, or whose count, first sequence number or digest does not match the staged records, is err:store.corrupt.
- **Priority:** must

#### AC-PER-690.1 — Commit payload layout
- **Criterion:** The Commit payload has a fixed part of 48 bytes laid out as first_seq (u64 LE), count (u32 LE), four zero bytes and batch_digest (32 bytes), followed by the postcard encoding of counters. Fails when the fixed part is not 48 bytes or a field is encoded in another order or form.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, commit_payload_case, holds(commit_fixed_part_len(C) == 48 and commit_first_seq_bytes(C) == le_u64(first_seq(C)) and commit_count_bytes(C) == le_u32(count(C)) and commit_zero_bytes(C) == [0, 0, 0, 0] and commit_digest_bytes(C) == batch_digest(C) and commit_counters_bytes(C) == postcard(counters(C)))).
evidence := universal.
```

#### AC-PER-690.2 — Commit consistency with staged records
- **Criterion:** A Commit whose count is 0, or whose count, first sequence number or digest does not match the staged records, is err:store.corrupt. Fails when such a Commit is accepted, or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, commit_case, holds(count(C) == 0 or count(C) \== staged_count(C) or first_seq(C) \== staged_first_seq(C) or batch_digest(C) \== staged_digest(C)) => holds(commit_check(C) == Err("store.corrupt"))).
evidence := universal.
```

### REQ-PER-691 — Durability levels of appends, syncs and operations
- **Statement:** A D0 append that reports success is present after a process crash; a D1 sync makes batches durable across power loss; project.save, project.save_as, project.close, project.compact and autosave use D1, and commands append at D0.
- **Priority:** must

#### AC-PER-691.1 — D0 append survives a process crash
- **Criterion:** After a D0 append reports success, the batch is present after a process crash. Fails when a batch whose append reported success is missing after a process crash.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_staged_with_commit()].
do := [append_d0(), simulate_process_crash()].
expect := [append_returned_success == true, batch_present_after_crash == true].
```

#### AC-PER-691.2 — D1 sync makes batches durable
- **Criterion:** After Sync returns, the batches are durable across power loss, and the file data has been flushed to the device. Fails when a batch is absent after a simulated power loss following a returned Sync, or the data was not flushed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_appended_d0()].
do := [sync_d1(), simulate_power_loss()].
expect := [sync_returned == true, flush_reached_device == true, batches_durable_after_power_loss == true].
```

#### AC-PER-691.3 — Durability level per operation
- **Criterion:** project.save, project.save_as, project.close, project.compact and autosave use D1, and every command appends revisions at D0. Fails when one of those operations is not at D1, or a command appends at another level.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(durability_level("project.save") == D1() and durability_level("project.save_as") == D1() and durability_level("project.close") == D1() and durability_level("project.compact") == D1() and durability_level("autosave") == D1())
    & all(K, command_case, holds(durability_of(K) == D0())).
evidence := [concrete, universal].
```

### REQ-PER-692 — Compaction writes a new generation
- **Statement:** Compaction creates <name>.compact-<generation+1> with header generation + 1, writes reachable Object records in ascending hash order in batches of at most MAX_APPEND_BATCH_BYTES each closed by a Commit, writes one Compact RefUpdate per live head with expected_old None in ascending BranchId order, writes the latest Save and Autosave and surviving Named checkpoints in the final batch, syncs the temporary file at D1, deletes a leftover temporary file only after the pack has verified, and keeps no record of the old generation except Compact reasons.
- **Priority:** must

#### AC-PER-692.1 — Staging file name and generation
- **Criterion:** Compaction creates <name>.compact-<generation+1> next to the pack with header generation + 1. Fails when the staging file has another name or its header generation is not generation + 1.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_at_generation(1), reachable_objects()].
do := [compact_step(1)].
expect := [staging_file_name == "<name>.compact-2", staging_header_generation == 2].
```

#### AC-PER-692.2 — Object batches in ascending hash order
- **Criterion:** Every reachable Object record is written in ascending hash order, in batches of at most MAX_APPEND_BATCH_BYTES, each batch closed by its Commit. Fails when an object is out of ascending hash order, a batch exceeds MAX_APPEND_BATCH_BYTES, or a batch is not closed by its Commit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_at_generation(1), reachable_objects()].
do := [compact_step(2)].
expect := [objects_written_in_ascending_hash_order == true, largest_batch_bytes =< limit.max_append_batch_bytes, every_batch_closed_by_commit == true].
```

#### AC-PER-692.3 — Compaction RefUpdates are creates of live heads
- **Criterion:** Each compaction RefUpdate has reason Compact and expected_old None, and the RefUpdates are in ascending BranchId order. Fails when a compaction RefUpdate has another reason or a non-None expected_old, or the BranchIds are not ascending.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, compaction_case, holds(array.all(compact_ref_updates(C), U => ref_reason(U) == Compact() and expected_old(U) == None()) and branch_ids_ascending(compact_ref_updates(C)))).
evidence := universal.
```

#### AC-PER-692.4 — Compacted heads equal the live heads
- **Criterion:** Each compacted head equals the live head before compaction, and the compacted pack reopens with every head unchanged and no err:store.corrupt. Fails when a head differs from its pre-compaction value or the reopened pack returns err:store.corrupt.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [live_head("H7")].
do := [compact_pack(), reopen_pack()].
expect := [head_after_reopen == "H7", reopen_result == Ok()].
```

#### AC-PER-692.5 — Final batch checkpoints
- **Criterion:** The final batch holds the latest Save and Autosave checkpoint and every surviving Named checkpoint, in order of at and then kind, closed by its Commit. Fails when a required checkpoint is missing from the final batch or the order differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [save_checkpoint_at(10), autosave_checkpoint_at(20), named_checkpoints_surviving(3)].
do := [compact_step(4)].
expect := [final_batch_checkpoint_order == ["at", "kind"], final_batch_closed_by_commit == true].
```

#### AC-PER-692.6 — Temporary file synced before replacement
- **Criterion:** The temporary file is synced at D1 before the replacement. Fails when the replacement happens before the sync or the sync is not D1.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [compacted_temporary_file()].
do := [compact_step(5)].
expect := [temp_file_synced == true, sync_level == "D1"].
```

#### AC-PER-692.7 — Leftover temporary file
- **Criterion:** A temporary file that remains after a restart is deleted by the next writer that holds the lock, after the pack has verified. Fails when the leftover survives the next writer open, or is deleted before the pack has verified.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [temp_file_after_restart()].
do := [writer_open_with_lock()].
expect := [temp_file_exists == false, pack_verified_before_delete == true].
```

#### AC-PER-692.8 — No record of the old generation
- **Criterion:** Compaction keeps no record of the old generation except the Compact reasons. Fails when the compacted pack keeps any record of the old generation other than Compact reasons.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_at_generation(1)].
do := [compact_pack()].
expect := [old_generation_records_kept == 0, compact_reasons_retained == true].
```

#### AC-PER-692.9 — Two generations share no state
- **Criterion:** A reader that opens generation 2 while another reader has generation 1 open has no shared state with it, because the generations are independent files. Fails when the two readers share any state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_generation_1_open_by_reader_a(), pack_generation_2()].
do := [open_generation_2_as_reader_b()].
expect := [shared_state_between_readers == false, reader_a_still_reads_generation_1 == true].
```

### REQ-PER-693 — Opening a pack reads it once
- **Statement:** Opening a pack reads it once from the start, sequentially, in chunks of at most SCAN_CHUNK_BYTES.
- **Priority:** must

#### AC-PER-693.1 — Single sequential chunked read
- **Criterion:** Opening a pack reads it once from the start, sequentially, in chunks of at most SCAN_CHUNK_BYTES. Fails when the pack is read more than once, read out of order, or read in a chunk larger than SCAN_CHUNK_BYTES.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_of_large_size()].
do := [open_pack()].
expect := [read_passes == 1, read_order == "sequential", largest_chunk_bytes =< limit.scan_chunk_bytes].
```

### REQ-PER-694 — wasm32 pack and append limits
- **Statement:** On wasm32, an append that would grow an OPFS pack past PACK_BYTES_MAX_WASM fails with err:store.pack_too_large before any record is written; the append batch is limited to MAX_APPEND_BATCH_BYTES_WASM of 64 MiB; an import from a source larger than 1 GiB is refused.
- **Priority:** must

#### AC-PER-694.1 — Pack size limit on wasm32
- **Criterion:** On wasm32 an append that would grow an OPFS pack past PACK_BYTES_MAX_WASM fails with err:store.pack_too_large before any record is written. Fails when such an append is accepted, or writes any record before failing.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [opfs_pack_near_limit_wasm(), record_that_crosses_limit()].
do := [append_record()].
expect := [error_code == "store.pack_too_large", pack_bytes_after == pack_bytes_before, records_written == 0].
```

#### AC-PER-694.2 — Wasm append batch limit
- **Criterion:** MAX_APPEND_BATCH_BYTES_WASM is 64 MiB on wasm32. Fails when MAX_APPEND_BATCH_BYTES_WASM is not 64 MiB.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.max_append_batch_bytes_wasm == 64 * 1024 * 1024).
evidence := concrete.
```

#### AC-PER-694.3 — Import source limit on wasm32
- **Criterion:** An import from a source larger than IMPORT_SOURCE_MAX_BYTES_WASM (1 GiB) is refused on wasm32. Fails when such an import is accepted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [import_source_larger_than(limit.import_source_max_bytes_wasm)].
do := [import_project()].
expect := [import_refused == true, source_bytes_read == 0].
```

### REQ-PER-695 — Untrusted pack validation and aliasing
- **Statement:** Every field of a pack from an untrusted source is validated before use, and a record that fails a check stops the scan without execution; a pack whose project_id is already open is refused; record lengths are bounded before allocation; a batch whose staged records exceed MAX_APPEND_BATCH_BYTES stops the scan with err:store.corrupt and reason batch_too_large.
- **Priority:** must

#### AC-PER-695.1 — Fields validated before use
- **Criterion:** Every field of a pack from an untrusted source is validated before use, and a record that fails a check stops the scan without any record being executed. Fails when a field is used before validation, or a failing record does not stop the scan.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [untrusted_pack_with_invalid_field()].
do := [open_pack()].
expect := [field_validated_before_use == true, scan_stopped_at_failing_record == true, record_executed == false].
```

#### AC-PER-695.2 — Already-open project id refused
- **Criterion:** Opening a pack whose project_id is already open in the session is err:project.already_open. Fails when such a pack is opened, or refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_open_in_session("P1"), pack_declaring_project("P1")].
do := [open_pack()].
expect := [error_code == "project.already_open", project_state_aliased == false].
```

#### AC-PER-695.3 — Record length bounded before allocation
- **Criterion:** Record lengths are bounded before allocation by RECORD_PAYLOAD_MAX and COMMIT_PAYLOAD_MAX, so a hostile length does not allocate. Fails when a record length is allocated before it is bounded, or allocation exhausts memory.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [pack_with_hostile_record_length()].
do := [open_pack()].
expect := [allocation_before_length_check == 0, memory_exhausted == false].
```

#### AC-PER-695.4 — Batch staging bound
- **Criterion:** A batch whose staged records would exceed MAX_APPEND_BATCH_BYTES stops the scan with err:store.corrupt and reason batch_too_large. Fails when the scan continues staging, or the stop has another code or reason.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [batch_whose_staged_records_exceed_limit()].
do := [scan_pack()].
expect := [error_code == "store.corrupt", error_reason == "batch_too_large"].
```

## 8. Platform notes

### 8.1 Byte order and paths

All multi-byte integers are little-endian except the `Id` values in the header, which are big-endian as DATA defines
them. Pack paths are provided by the boundary and never appear inside a record (`store-api.md` §2: the request carries
the location; `layouts.md` §6).

### 8.2 Atomic replacement

The replacement of §6 (step 6) must be durable when it returns. On Windows the native host meets that rule with the call
of ADR-0918: the temporary file is written and `sync_all`ed before the rename, and the rename is `MoveFileExW` with
`MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH`. The recovery rule of REQ-PER-015 therefore holds on Windows as
written, with no weaker Windows rule. On POSIX the rename is followed by a directory sync. [checks: PC-C4-43, AC-PER-014.4, AC-PER-014.5]

| Platform | Replacement | Durability and lock |
|---|---|---|
| Windows (native) | `MoveFileExW(temp, target, MOVEFILE_REPLACE_EXISTING \| MOVEFILE_WRITE_THROUGH)` | The writer opens the pack with `FILE_SHARE_READ \| FILE_SHARE_WRITE \| FILE_SHARE_DELETE`, so the rename is permitted while the writer's handle to the old file is open. The temporary file is locked before the rename (`layouts.md` §4). |
| POSIX (native) | `rename(temp, target)` then `fsync` of the containing directory | `flock` is held on the temporary file's descriptor before the rename, so the lock is on the inode that becomes the pack. |
| Browser (OPFS) | `move()` of the staging file over the pack, with the sync access handle closed first | Sequence in `layouts.md` §3.3. Compaction is refused with `err:store.compaction_unsupported` when `move()` is absent. |
[checks: AC-PER-014.6, AC-PER-014.7]

### 8.3 wasm32 limits

On wasm32, `PACK_BYTES_MAX_WASM` (1 GiB) replaces `PACK_BYTES_MAX_NATIVE` for OPFS packs; an append that would grow a
pack past it fails with `err:store.pack_too_large` before any record is written. The append batch size is limited to
`MAX_APPEND_BATCH_BYTES_WASM` = 64 MiB on wasm32, which the pack's batch rule uses in place of the native 256 MiB.
Imports from a source larger than `IMPORT_SOURCE_MAX_BYTES_WASM` = 1 GiB are refused (`import-export.md` §4). [checks: AC-PER-694.1, AC-PER-694.2, AC-PER-694.3]

## 9. Security considerations

- A pack is data from an untrusted source (an imported file). Every field is validated before use: magic, reserved
  fields, lengths, digests, batch counts and the decode rules of DATA. A record that fails any check stops the scan
  (§7); no record is ever executed.
- A pack declares its `project_id`. Opening a pack whose `project_id` is already open in the session is
  `err:project.already_open`, so two files cannot alias one project's state.
- Record lengths are bounded before allocation (`RECORD_PAYLOAD_MAX`, `COMMIT_PAYLOAD_MAX`), so a hostile length cannot
  exhaust memory. The staged records of one batch are bounded by `MAX_APPEND_BATCH_BYTES` (scan rule 1 of §7 stops
  when staging would exceed it, with `err:store.corrupt`, reason `batch_too_large`).
[checks: AC-PER-695.1, AC-PER-695.2, AC-PER-695.3, AC-PER-695.4]

## 10. Edge cases

- **Empty pack.** A new pack has the header and no records. The first batch written by `project.new` is the `Object`
  records of the baseline `ProjectRoot` and the `Project` value, the `RefUpdate` for the reserved `project` branch and
  its baseline checkpoint, followed by one `Commit` (`revisions-branches.md` §5).
- **Record exactly at the size limit.** A payload of exactly `RECORD_PAYLOAD_MAX` bytes is accepted; one byte more is
  refused.
- **Two generations.** A reader that opens generation 2 while another reader has generation 1 open has no shared state;
  generations are independent files after the replacement.
- **Commit with no records.** A batch always has at least one record; a `Commit` with `count = 0` is `err:store.corrupt`.
[checks: PC-C4-44, AC-PER-689.5, AC-PER-692.9]

## 11. Testing

TEST-PER-010 to TEST-PER-016 in `tests.md`.

### TEST-PER-687 — Header and record size suite
- **Verifies:** AC-PER-687.1, AC-PER-687.2, AC-PER-687.3, AC-PER-687.4
- **Method:** property tests of the header gate and of the record write refusal.

### TEST-PER-688 — Object record check suite
- **Verifies:** AC-PER-688.1, AC-PER-688.2, AC-PER-688.3
- **Method:** integration tests of the hash check on write and on scan; property test of short payloads.

### TEST-PER-689 — RefUpdate and checkpoint suite
- **Verifies:** AC-PER-689.1, AC-PER-689.2, AC-PER-689.3, AC-PER-689.4, AC-PER-689.5
- **Method:** integration tests of RefUpdate application and of Save and Autosave records; property test of the Recovery reason.

### TEST-PER-690 — Commit record suite
- **Verifies:** AC-PER-690.1, AC-PER-690.2
- **Method:** property tests of the Commit payload layout and of Commit consistency.

### TEST-PER-691 — Durability suite
- **Verifies:** AC-PER-691.1, AC-PER-691.2, AC-PER-691.3
- **Method:** integration tests of D0 crash survival and D1 power-loss durability; unit check of the durability level per operation.

### TEST-PER-692 — Compaction suite
- **Verifies:** AC-PER-692.1, AC-PER-692.2, AC-PER-692.3, AC-PER-692.4, AC-PER-692.5, AC-PER-692.6, AC-PER-692.7, AC-PER-692.8, AC-PER-692.9
- **Method:** integration tests of each compaction step, the reopen and the leftover temporary file; property test of the Compact RefUpdates.

### TEST-PER-693 — Scan read suite
- **Verifies:** AC-PER-693.1
- **Method:** integration test of a single sequential chunked read of a large pack.

### TEST-PER-694 — wasm32 limits suite
- **Verifies:** AC-PER-694.1, AC-PER-694.2, AC-PER-694.3
- **Method:** integration tests of the OPFS size refusal and the import refusal; unit check of the wasm batch limit.

### TEST-PER-695 — Untrusted pack suite
- **Verifies:** AC-PER-695.1, AC-PER-695.2, AC-PER-695.3, AC-PER-695.4
- **Method:** integration tests of field validation, aliasing refusal, record length bound and batch staging bound.

### TEST-PER-696 — Pack additions suite
- **Verifies:** AC-PER-010.3, AC-PER-014.3, AC-PER-014.4, AC-PER-014.5, AC-PER-014.6, AC-PER-014.7, AC-PER-015.4, AC-PER-015.5, AC-PER-015.6, AC-PER-015.7, AC-PER-015.8, AC-PER-016.2
- **Method:** property test of record size; integration tests of compaction replacement, share flags, browser move and recovery; property tests of the valid-successor definition and the bounded search.

## 12. Acceptance criteria

REQ-PER-010 to REQ-PER-016 (§3 to §7).

## References

- BLAKE3 specification, https://github.com/BLAKE3-team/BLAKE3-specs
- Microsoft, `MoveFileExW`, https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-movefileexw
- Microsoft, `FlushFileBuffers`, https://learn.microsoft.com/windows/win32/api/fileapi/nf-fileapi-flushfilebuffers
- POSIX `rename(2)` and `fsync(2)` semantics, https://pubs.opengroup.org/onlinepubs/9699919799/functions/rename.html
- WHATWG File System Standard, `FileSystemSyncAccessHandle`, https://fs.spec.whatwg.org/
