# Transactions and revision grouping

Owner: PER. Contract basis: ARCH `transition.md` §4.3 (one envelope, one revision per top-level command) and REQ-ARCH-031
(transaction atomicity); ARCH `commands.md` (`txn.apply`); ASE `part-d-session.md` §4 (undo grouping). ADR-0855 records the
grouping rule; ADR-0864 records that one revision moves every changed branch.

## 1. Unit of revision

A **top-level command** is the unit of revision and of undo. Every top-level command that changes the project creates at
most one revision (`revisions-branches.md` §3) and at most one undo entry (`history-undo.md` §2). A `txn.apply` command is
one top-level command containing an ordered list of sub-commands; it is one revision and one undo entry.

Sub-commands are never revisions. A sub-command of a transaction that fails fails the whole transaction (ARCH REQ-ARCH-031). [checks: AC-PER-101.2]

## 2. Coalescing

There is **no time-based coalescing** in version 1. Two commands issued 50 ms apart are two revisions and two undo entries.
Coalescing by the caller is done with `txn.apply`. The reason is that time-based merging depends on the clock, which would
make revisions depend on timing and break replay (`replay-determinism.md` §2). ASE's stroke-level grouping is a UI
concern: the UI submits one `cmd:draw.stroke` per stroke (`editor/pixel-editor/tools/stroke-model.md` §1, every pixel-changing tool except the paint bucket and the gradient is one command per stroke), and one `txn.apply` for an operation of several commands, so one drag is one history entry whatever its duration (ADR-1643 item 39). [checks: PC-C4-64, AC-PER-101.3, AC-PER-101.4]

## 3. Atomicity

A top-level command is atomic in the state: its `transition` returns either the complete new state and effects, or an error
and no state change (ARCH `transition.md` §3). The store side is atomic by the batch rule of `store-api.md` §1: the revision,
its objects, its `RefUpdate` records and its `Commit` record are one `Append` batch, and a batch is either fully committed
or absent after a crash (`pack-format.md` §5). [checks: AC-PER-100.2]

A batch whose records do not fit in one append (`MAX_APPEND_BATCH_BYTES`, 256 MiB) is refused with `err:store.batch_too_large`
before any record is written; the command that produced it fails and changes no state (the revision is not created). [checks: AC-PER-100.3]

### REQ-PER-100 — One revision per successful top-level command, atomically stored

- **Statement:** A top-level command that succeeds and changes the project appends one batch containing its revision objects, its ref updates and its commit record; a crash before the batch's commit record is durable leaves no trace of the revision.
- **Priority:** must

#### AC-PER-100.1 — Crash atomicity of a revision

- **Criterion:** For 5,000 generated commands with crash points at every byte of each command's batch (sampled to 10,000 points), after reopen the store contains either the complete revision, its ref updates and its commit record, or none of them, in 100% of points.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, crash_point,
        holds(reopened_revision_parts(K) == complete_revision_parts(K)
            or reopened_revision_parts(K) == none_parts())).
evidence := sampled(gen.CrashPointOfCommand(5000), 10000).
```

#### AC-PER-100.2 — A top-level command is atomic in the state

- **Criterion:** For every top-level command, when its `transition` result is `Ok`, the result carries the new state and effects of that command, and when the result is an error, the state after the command is the state before it. Fails when an error result leaves the state changed, or an `Ok` result carries a state or effects that differ from the state and effects after the command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, top_level_command,
        (holds((\+ is_ok(transition(C)))) => holds(state_after(C) ~~ state_before(C)))
        & (holds(is_ok(transition(C))) => holds(state_of(transition(C)) ~~ state_after(C) and effects_of(transition(C)) ~~ effects_after(C)))).
evidence := universal.
```

#### AC-PER-100.3 — Oversized batch is refused before any record

- **Criterion:** When the records of a batch exceed `MAX_APPEND_BATCH_BYTES` (256 MiB), the command returns `err:store.batch_too_large` before any record is written, changes no state and creates no revision. Fails when a record is written, the command succeeds, or a revision is created.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("oversized_append_batch", command_whose_batch_exceeds(limit.per_append_batch_bytes_max))].
do := [command()].
expect := [command_result == Err("store.batch_too_large"), records_written == 0, state_after_command == state_before_command, revisions_created == 0].
```

### REQ-PER-101 — Transactions are one undo step

- **Statement:** A `txn.apply` that succeeds creates one revision (kind `Transaction`) and one undo entry; a `txn.apply` that fails creates neither.
- **Priority:** must

#### AC-PER-101.1 — Transaction unit

- **Criterion:** For 2,000 generated transactions with 1 to 20 sub-commands, where a generated fraction fails, the revision and undo-entry counts increase by one for each success and by zero for each failure, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, transaction(1, 20),
        holds(revision_count(after(T)) - revision_count(before(T)) == (txn_succeeded(T) -> 1 ; 0)
            and undo_entry_count(after(T)) - undo_entry_count(before(T)) == (txn_succeeded(T) -> 1 ; 0))).
evidence := sampled(gen.Transaction(1, 20), 2000).
```

#### AC-PER-101.2 — A failing sub-command fails the transaction

- **Criterion:** For a `txn.apply` in which one sub-command fails, the transaction fails as a whole and none of its sub-commands becomes a revision. Fails when the transaction succeeds or a sub-command creates a revision.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("transaction_with_one_failing_subcommand")].
do := [txn.apply(each_subcommand())].
expect := [transaction_result_is_error == true, revisions_created_by_subcommands == 0].
```

#### AC-PER-101.3 — No time-based coalescing

- **Criterion:** Two commands issued 50 ms apart produce two revisions and two undo entries. Fails when the two commands produce one revision or one undo entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two_commands_issued_50_ms_apart")].
do := [first_command(), second_command()].
expect := [revision_count_delta == 2, undo_entry_count_delta == 2].
```

#### AC-PER-101.4 — One drag is one history entry, two drags are two

- **Criterion:** In a sprite with an empty history, one slow drag with the Pencil that lasts two seconds adds one history entry, and a second drag made 50 ms after the first adds a second entry; one Undo then removes only the second stroke's pixels and leaves the first stroke drawn (ADR-1643 item 39). Fails when the long drag adds more than one entry, when the two drags merge into one entry, or when Undo removes more than the second stroke.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [workspace("ws.pixel_edit"), sprite_empty(), active_tool("Pencil"), history_length(0)].
do := [slow_drag_on_canvas(cell(2, 2), cell(30, 2), 2000), read_history_length(), drag_on_canvas(cell(2, 6), cell(30, 6)), read_history_length(), press("Ctrl+Z"), read_pixel(10, 2), read_pixel(10, 6)].
expect := [history_length_after_first == 1, history_length_after_second == 2, pixel_10_2_after_undo == "drawn", pixel_10_6_after_undo == "empty"].
```

## 4. Interaction with branches

A top-level command changes the branch bound to its actor for each open document it names (ADR-0867), and the `project` branch when the
registry changes (`revisions-branches.md` §3). A transaction may name several documents of one project: one revision
moves each changed document branch (ADR-0864), its `moved` list names each of them, and and each document it moved gets one
undo entry holding the `UndoMove`s of its own branches, all with the same `group` (`history-undo.md` §3.1, §4). Revisions are per project, not per document, so a cross-document change
is one undo step. A transaction that names documents of two projects is refused with `err:project.cross_project`
(DATA), since a revision belongs to one project. [checks: AC-PER-102.2, AC-PER-102.1, AC-PER-702.1]

A transaction whose sub-commands change a document that is not open in the session fails with `err:document.not_open`
before any sub-command runs. [checks: AC-PER-702.2]

### REQ-PER-102 — A multi-document transaction moves every changed branch in one revision

- **Statement:** A transaction that changes `n` document branches of one project creates one revision whose `moved` list names exactly those `n` branches (plus `project` when the registry changed), and one undo step: one undo entry per changed document, all sharing one `group`, whose moves together are the `n` document moves (`history-undo.md` §3.1).
- **Priority:** must

#### AC-PER-102.1 — Multi-document unit

- **Criterion:** For 2,000 generated transactions over 1 to 8 open documents of one project, the revision count increases by one, `moved` equals the set of changed branches, and the undo entries (one per changed document, all with the same `group`) carry together one move per changed document branch, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, multi_document_transaction(1, 8),
        holds(revision_count(after(T)) == revision_count(before(T)) + 1
            and set_of(moved(revision(T))) == set_of(changed_branches(T))
            and array.len(undo_entries_added(T)) == changed_document_count(T)
            and all_same_group(undo_entries_added(T))
            and moves_of_entries(undo_entries_added(T)) == changed_branch_moves(T))).
evidence := sampled(gen.MultiDocumentTransaction(1, 8), 2000).
```

#### AC-PER-102.2 — Bound branch moves, project branch only on registry change

- **Criterion:** A top-level command that names an open document moves the branch bound to its actor for that document, and moves the `project` branch only when the registry changes. Fails when the bound branch does not move, when another branch moves, or when `project` moves for a command that leaves the registry unchanged.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two_open_documents_of_one_project")].
do := [document_edit_by_actor(), registry_change_by_actor()].
expect := [bound_branch_moved_by_edit == true, project_moved_by_edit == false, project_moved_by_registry_change == true].
```

### REQ-PER-702 — Transaction scope is checked before any sub-command runs

- **Statement:** A transaction that names documents of two projects is refused with `err:project.cross_project`, and a transaction whose sub-commands change a document that is not open fails with `err:document.not_open` before any sub-command runs.
- **Priority:** must

#### AC-PER-702.1 — Cross-project transaction refused

- **Criterion:** A `txn.apply` that names documents of two projects returns `err:project.cross_project`. Fails when such a transaction returns any other result or succeeds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("documents_of_two_projects")].
do := [txn.apply(subcommands_naming_both_projects())].
expect := [transaction_result == Err("project.cross_project")].
```

#### AC-PER-702.2 — Closed document refused before any sub-command

- **Criterion:** A `txn.apply` whose sub-commands change a document that is not open in the session returns `err:document.not_open` before any sub-command runs. Fails when a sub-command runs before the refusal or the result is any other code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("transaction_changing_a_closed_document")].
do := [txn.apply(subcommands_changing_closed_document())].
expect := [transaction_result == Err("document.not_open"), subcommands_run == 0].
```

### TEST-PER-705 — Transaction scope suite
- **Verifies:** AC-PER-702.1, AC-PER-702.2
- **Method:** integration

### TEST-PER-706 — Atomic command property
- **Verifies:** AC-PER-100.2
- **Method:** property

### TEST-PER-707 — Transaction unit suite
- **Verifies:** AC-PER-100.3, AC-PER-101.2, AC-PER-101.3, AC-PER-101.4, AC-PER-102.2
- **Method:** integration

## 5. Errors

`err:store.batch_too_large`, `err:project.cross_project`, `err:document.not_open`, `err:revision.command_too_large`
(all in `errors.md`).

## 6. Testing

TEST-PER-100 to TEST-PER-102 in `tests.md`.

## 7. Acceptance criteria

REQ-PER-100 to REQ-PER-102 (§3, §4).
