# Closed documents: retention of the record and of the undo stack

Owner: PER. Contract basis: contracts §3 (session layer); ASE `editor/pixel-editor/parity-gaps/session-help.md` §2 (`ClosedDocumentRecord`,
`ClosedDocuments`, REQ-ASE-800 to REQ-ASE-801); ADR-0869 (close has no force flag); ADR-0874 (this decision);
`commands-project-document.md` §3 (`cmd:document.close`); `history-undo.md` §3 (`UndoCursor`); `revisions-branches.md` §12
(`PersistenceSession`).

## 1. Retention of a closed document

The rules apply to every successful `cmd:document.close` when the preference `files.closed_retention_min` (ASE) is greater
than 0; with 0 the close appends no record and drops the undo cursor, as before. [checks: AC-PER-121.1]

1. **The record.** `serial` is `closed_documents.next_serial`, which then increases by one. `document` is the closed id, `title`
   and `untitled_index` are the tab values at close, `closed_at` is the time of the closing command's tick (`last_tick`, never a
   clock read inside the command), `head` is the head of the document's checked-out branch after the optional reset, `saved` is
   true when that head equals the saved head (always true after a close with `confirmed`, which resets a dirty head), and
   `undo_entries` is the number of entries in the retained stack of that branch.
2. **The undo stack is kept with the record.** The `UndoCursor` of the document (`history-undo.md` §3) moves from
   `PersistenceSession::undo` (its only home, keyed by document id; `OpenDocument` holds no cursor) into
   `PersistenceSession::closed_undo`, keyed by `serial`. An entry with `group = Some(r)` (`history-undo.md` §3.1) is removed from the open stacks of the other
   documents that `r` moved, and the retained cursor keeps only the entries whose `group` is `None`, so no group is split between a
   retained cursor and an open stack. When the close discarded a dirty head, the
   retained cursor holds empty stacks and the record's `undo_entries` is 0, because the entries named revisions that the reset
   made unreachable from the head. The revisions named by the retained entries stay roots of the store while the record exists
   (`dependencies-cache-gc.md` §2).
3. **Release.** The cursor is released, and `closed_undo[serial]` is removed, in the same transition that removes the record:
   on `cmd:sprite.reopen_closed` (the command takes the cursor back into `PersistenceSession::undo`), on expiry in the tick
   handler (ASE `parity-gaps/session-help.md` §2.3, state-model S17), when the 17th later close evicts the oldest record
   (`CLOSED_DOCUMENTS_MAX` = 16), and on `project.close`, which removes every record whose document belongs to the project together with
   its cursor. No cursor exists without a record, and no record exists without its cursor.
4. **Reopen gates.** Reopening a record uses the gates of `document.open`: `err:document.too_many_open` at 64 open documents
   and `err:document.already_open` when the id is open. A refusal leaves the record and the cursor in place.
[checks: AC-PER-121.2, AC-PER-121.3, AC-PER-121.4, AC-PER-121.5, AC-PER-121.6, AC-PER-121.7, AC-PER-121.8, AC-PER-121.9, AC-PER-121.10]


## 2. Requirement

### REQ-PER-121 — A closed document keeps its undo stack exactly while its record exists

- **Statement:** `document.close` appends the `ClosedDocumentRecord` and keeps the undo cursor of the document under the record's serial, and the cursor is released in the same transition that removes the record.
- **Priority:** must

#### AC-PER-121.1 — Record, retention and release

- **Criterion:** For 500 generated sessions of 1 to 40 document closes, reopens, ticks and project closes with `files.closed_retention_min` between 0 and 30, after every command the set of serials in `PersistenceSession::closed_undo` equals the set of serials of the records of `closed_documents` for that project, a close of a clean document yields a record whose `undo_entries` equals the entry count of the cursor before the close, a close with `confirmed` of a dirty document yields a record with `saved` true and `undo_entries` 0, and with retention 0 no record and no cursor exists, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, closed_run,
        all(St, closed_step,
            holds(array.any(run_steps(R), Same(St)))
            => ((holds(closed_undo_serials(after(St)) == record_serials(after(St), project(St)))
                & (holds(is_clean_close(St)) => holds(undo_entries(record(after(St))) == undo_entry_count(cursor_before(St)))))
                & (holds(is_confirmed_dirty_close(St)) => holds(saved(record(after(St))) and undo_entries(record(after(St))) == 0))
                & (holds(closed_retention_min(R) == 0) => holds(no_record(after(St)) and no_cursor(after(St))))))).
evidence := sampled(gen.ClosedRun, 500).
```

#### AC-PER-121.2 — The record takes the next serial

- **Criterion:** Each successful `cmd:document.close` with `files.closed_retention_min` above 0 creates a `ClosedDocumentRecord` whose `serial` is the value of `closed_documents.next_serial`, and then increases that counter by one. Fails when the record serial differs from the counter before the close, or the counter does not increase by exactly one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, closed_close_case,
        holds(closed_retention_min(St) > 0)
        => holds(serial(record(after(St))) == next_serial(before(St))
                 and next_serial(after(St)) == next_serial(before(St)) + 1)).
evidence := universal.
```

#### AC-PER-121.3 — closed_at is the tick of the closing command

- **Criterion:** The `closed_at` of a new `ClosedDocumentRecord` is the `last_tick` of the closing command, and the closing command reads no clock. Fails when `closed_at` differs from that tick, or the command reads a clock to set it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, closed_close_case,
        holds(closed_at(record(after(St))) == last_tick(state_at_command(St)))
        & holds((\+ clock_read(close_command(St))))).
evidence := universal.
```

#### AC-PER-121.4 — undo_entries equals the retained stack entry count after any close

- **Criterion:** For every close, `undo_entries` of the new record equals the number of entries in the retained undo stack of its branch. Fails when a close of any document leaves `undo_entries` different from that count.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, closed_close_case,
        holds(undo_entries(record(after(St))) == array.len(retained_stack(record(after(St)))))).
evidence := universal.
```

#### AC-PER-121.5 — Group entries leave the open stacks of the other documents

- **Criterion:** When a closed entry has `group = Some(r)`, its group entries are removed from the open stacks of the other documents that `r` moved, and the retained cursor keeps only entries whose `group` is `None`. Fails when a group entry remains on an open stack, or the retained cursor keeps an entry with a group.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, closed_group_case,
        holds(array.all(retained_entries(after(St)), E => group(E) == None()))
        & holds(array.all(open_stack_entries(after(St)), E => group(E) \== Some(closed_group(St))))).
evidence := universal.
```

#### AC-PER-121.6 — A dirty discard leaves empty stacks

- **Criterion:** When a close with `confirmed` discards a dirty head, the retained cursor holds empty undo and redo stacks and the record undo_entries is 0. Fails when a retained stack has any entry after such a close, or undo_entries is not 0.
- **Verification:** property
- **Class:** exact

```formal
statement := all(St, confirmed_dirty_close_case,
        holds(array.len(retained_undo_stack(record(after(St)))) == 0)
        & holds(array.len(retained_redo_stack(record(after(St)))) == 0)
        & holds(undo_entries(record(after(St))) == 0)).
evidence := universal.
```

#### AC-PER-121.7 — Retained revisions stay roots while the record exists

- **Criterion:** While a `ClosedDocumentRecord` exists, the revisions named by its retained undo entries stay roots of the store, so garbage collection keeps them. Fails when a garbage collection run removes one of those revisions while the record exists.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_history(3), closed_with_retention(30), edits_making_undo_entries(2)].
do := [close_document("d1"), gc_collect()].
expect := [retained_revisions_present(2) == true, record_exists(2) == true].
```

#### AC-PER-121.8 — The 17th close evicts the oldest record and its cursor

- **Criterion:** When the 17th close after a record is made evicts the oldest record, that record and its retained cursor are both removed, and 16 records remain. Fails when the evicted oldest record or its cursor remains, or the record count exceeds 16.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sixteen_closed_documents("p1")].
do := [close_document("d17")].
expect := [oldest_record_present(1) == false, oldest_cursor_present(1) == false, record_count(1) == 16].
```

#### AC-PER-121.9 — project.close removes the records and cursors of its project

- **Criterion:** `project.close` removes every closed-document record whose document belongs to the project, together with its cursor, and leaves the records of other projects. Fails when a record or cursor of the closed project remains, or a record of another project is removed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [closed_records("p1", 3), closed_records("p2", 2)].
do := [project_close("p1")].
expect := [records_of_project_after(1, "p1") == 0, cursors_of_project_after(1, "p1") == 0, records_of_project_after(1, "p2") == 2].
```

#### AC-PER-121.10 — A refused reopen leaves the record and its cursor

- **Criterion:** A reopen of a closed-document record is refused with `err:document.already_open` when its id is open, and with `err:document.too_many_open` when 64 documents are open, and each refusal leaves the record and its cursor in place. Fails when a refused reopen removes the record or its cursor, or returns another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [closed_record("d1"), closed_record("d2"), document_open("d1")].
do := [reopen_closed("d1"), open_documents_to(64), reopen_closed("d2")].
expect := [error_code(1) == "document.already_open", record_present_after(1) == true, cursor_present_after(1) == true, error_code(3) == "document.too_many_open", record_present_after(3) == true, cursor_present_after(3) == true].
```

### TEST-PER-557 — Closed document record, retention and release (new checks)
- **Verifies:** AC-PER-121.2, AC-PER-121.3, AC-PER-121.4, AC-PER-121.5, AC-PER-121.6, AC-PER-121.7, AC-PER-121.8, AC-PER-121.9, AC-PER-121.10
- **Method:** property, integration

