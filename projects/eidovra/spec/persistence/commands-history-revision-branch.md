# Commands and queries: history.*, revision.*, branch.*, autosave.*

Owner: PER. Namespaces `history`, `revision`, `branch`, `autosave` (contracts §9.1) and the PER queries of the same
nouns. Shared rules are in `commands-project-document.md` §1. Model and algorithms: `revisions-branches.md`,
`history-undo.md`, `diff-merge.md`, `autosave-recovery.md`.

**Document errors (ADR-1643 item 28).** Every command and query of this file that takes a document returns `err:document.not_found` when the id is not a document of any project (`document_exists`, `commands-project-document.md` §1) and `err:document.not_open` when the document is known but not open (`open_document.exists`); `err:document.not_found` is checked first. The two rows have different guards in every decision table below. [checks: AC-PER-565.3, AC-PER-567.3, AC-PER-576.8, AC-PER-577.2]

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.per_undo_limit_min` | `1` | entries | `REQ-PER-043` |
| `limit.per_undo_limit_max` | `1000` | entries | `REQ-PER-043` |
| `limit.per_checkpoint_name_max` | `64` | bytes | `ADR-0852` |
| `limit.per_revision_command_max` | `16777216` | bytes | `REQ-PER-044` |
| `limit.per_loaded_revisions_max` | `4096` | revisions | `ADR-0863` |
| `limit.per_dag_walk_max` | `4096` | revisions | `ADR-0863` |
| `limit.per_resident_branches_max` | `64` | branches | `REQ-PER-035` |
| `limit.per_branches_per_document_max` | `256` | branches | `REQ-PER-033` |
| `limit.per_branches_per_project_max` | `8192` | branches | `REQ-PER-033` |
| `limit.per_autosave_interval_min_ms` | `5000` | milliseconds | `REQ-PER-123` |
| `limit.per_autosave_interval_max_ms` | `3600000` | milliseconds | `REQ-PER-123` |
| `limit.per_revision_message_bytes_max` | `256` | bytes | `REQ-PER-061` |
| `limit.per_revision_list_max` | `1000` | revisions per page | `REQ-PER-030` |
[checks: AC-PER-560.1, AC-PER-560.2, AC-PER-561.1, AC-PER-562.1, AC-PER-562.2, AC-PER-562.3, AC-PER-563.1, AC-PER-563.2, AC-PER-563.3, AC-PER-561.2, AC-PER-577.7]

## 1. history.*

### type:HistoryCommand — Payload enum of the history namespace

- **Owner:** PER

```rust
pub enum HistoryCommand {
    Undo { document: Id<Document> },
    Redo { document: Id<Document> },
    Goto { document: Id<Document>, position: u32 },
    Configure { document: Id<Document>, limit: u32, non_linear: bool },
}
```

### cmd:history.undo — Undo the last step of the actor's bound branch

- **Satisfies:** REQ-PER-040, REQ-PER-041, REQ-PER-046
- **Gating:** REQ-PER-040, REQ-PER-041, REQ-PER-042, REQ-PER-046
- **Effects:** eff:Store
- **Limits:** none
- **Generator:** gen.HistoryUndo
- **Payload:** `{ document: Id<Document> or null }`; `null` selects the project stack of the actor (`history-undo.md` §4, ADR-1560).
- **Result:** `{ label: String, affected: AffectedRefs or null, head: RevisionId }`; for the project stack `head` is the new head of the `project` branch.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:history.nothing_to_undo`, `err:history.project_conflict`, `err:project.degraded`.
- **Undo:** `NoEntry`. Undo creates no entry (PXL REQ-PXL-768).
- **Surfaces:** Edit > Undo; shortcut `Mod+Z`; MCP `history_undo`; CLI `eidovra-headless history undo`.

Algorithm: `history-undo.md` §4.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Document \== null, \+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-040` |
| 2 | `Document \== null, \+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-040` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-040` |
| 4 | `history.stack_undo_empty(State, Actor, Document)` | `err:history.nothing_to_undo` | `REQ-PER-040` |
| 5 | `history.project_entry_stale(State, Actor, Document)` | `err:history.project_conflict` | `REQ-PER-040`, `REQ-PER-046` |
| 6 | `true` | `ok(history.undone_state(State, Actor, Document), history.undo_result(State, Actor, Document), [Store(ref_updates(Document, history.undo_moves(State, Actor, Document)))])` | `REQ-PER-041`, `REQ-PER-046`, `INV-PER-011` |

`Actor` is the actor of the command envelope. `history.stack(State, Actor, Document)` is the undo stack of the branch bound to `Actor` for `Document` (history-undo.md §4, step 1; ADR-0867), or the project stack of `Actor` when `Document` is `null` (ADR-1560), and `history.project_entry_stale(State, Actor, Document)` holds when `Document` is `null` and a table entry of the newest project entry no longer holds the value the entry recorded as `after` (history-undo.md §4, H9), and `history.stack_undo_empty(State, Actor, Document)` holds when its `undo` is empty. `open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `history.undone_state(State, Actor, Document)` is the state after steps 2 to 4 of history-undo.md §4 for the newest entry of that stack. `history.undo_result(State, Actor, Document)` is `UndoResult(label, affected, head)` of that step, where `affected` is `None()` when the entry has none and `head` the new head of the bound branch. `history.undo_moves(State, Actor, Document)` is the list of the `RefUpdate` records of the moves of the step, reason `Undo` (H3); the step emits one `Store(ref_updates(...))` effect carrying them.

```noema gen.HistoryUndo
def gen.HistoryUndo :: u64 -> u64 -> id(document).
gen.HistoryUndo(Seed, Case) := Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)).
```

### cmd:history.redo — Redo the next step

- **Satisfies:** REQ-PER-041
- **Gating:** REQ-PER-040, REQ-PER-041, REQ-PER-042, REQ-PER-046
- **Effects:** eff:Store
- **Limits:** none
- **Generator:** gen.HistoryRedo
- **Payload:** `{ document: Id<Document> or null }`, as `history.undo`.
- **Result:** as `history.undo`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:history.nothing_to_redo`, `err:history.project_conflict`, `err:project.degraded`.
- **Undo:** `NoEntry`.
- **Surfaces:** Edit > Redo; shortcut `Mod+Shift+Z`; MCP `history_redo`; CLI `eidovra-headless history redo`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Document \== null, \+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-041` |
| 2 | `Document \== null, \+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-041` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-041` |
| 4 | `history.stack_redo_empty(State, Actor, Document)` | `err:history.nothing_to_redo` | `REQ-PER-041` |
| 5 | `history.project_entry_stale(State, Actor, Document)` | `err:history.project_conflict` | `REQ-PER-041`, `REQ-PER-046` |
| 6 | `true` | `ok(history.redone_state(State, Actor, Document), history.redo_result(State, Actor, Document), [Store(ref_updates(Document, history.redo_moves(State, Actor, Document)))])` | `REQ-PER-041`, `REQ-PER-046` |

`Actor` is the actor of the command envelope. `history.stack_redo_empty(State, Actor, Document)` holds when the `redo` of the undo stack of the branch bound to `Actor` for `Document` is empty (history-undo.md §4). `open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `history.redone_state(State, Actor, Document)` is the state after the mirror of the undo steps for the next redo entry (history-undo.md §4, Redo). `history.redo_result(State, Actor, Document)` is `UndoResult(label, affected, head)` of that step, as for `history.undo`. `history.redo_moves(State, Actor, Document)` is the list of the `RefUpdate` records of the moves, reason `Redo`; the step emits one `Store(ref_updates(...))` effect carrying them.

```noema gen.HistoryRedo
def gen.HistoryRedo :: u64 -> u64 -> id(document).
gen.HistoryRedo(Seed, Case) := Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)).
```

The generators draw a document id of the kernel image (`mechanical-forms.md` §8); `rand.range` is defined in `mechanical-forms.md` §7. The criteria of `history.undo` and `history.redo` (AC-PER-041.1, AC-PER-041.2, AC-PER-046.1) are property tests over generated sequences, and the generator supplies only the payload of each step.

### cmd:history.goto — Move the cursor to an entry

- **Satisfies:** REQ-PER-040
- **Gating:** REQ-PER-040, REQ-PER-041, REQ-PER-046
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ document: Id<Document> or null, position: u32 }` (`null` selects the project stack), where `position` is the number of undo entries after the move (`history-undo.md` §4).
- **Result:** `{ steps: u32, head: RevisionId }`, where `steps` is the number of undo or redo steps performed (a group step counts once) and `head` the head of the branch after the move.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:history.position_out_of_range`, `err:history.project_conflict`, `err:project.degraded`.
- **Undo:** `NoEntry`.
- **Surfaces:** History panel, click on an entry; MCP `history_goto`; CLI `eidovra-headless history goto <position>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Document \== null, \+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-040` |
| 2 | `Document \== null, \+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-040` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-040` |
| 4 | `Position > history.entry_count(State, Actor, Document)` | `err:history.position_out_of_range` | `REQ-PER-040` |
| 5 | `history.project_entry_stale(State, Actor, Document)` | `err:history.project_conflict` | `REQ-PER-040`, `REQ-PER-046` |
| 6 | `true` | `ok(history.goto_state(State, Actor, Document, Position), history.goto_result(State, Actor, Document, Position), [Store(ref_updates(Document, history.goto_moves(State, Actor, Document, Position)))])` | `REQ-PER-040` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `Actor` is the actor of the command envelope. `history.entry_count(State, Actor, Document)` is the sum of the lengths of `undo` and `redo` of the undo stack of the branch bound to `Actor` for `Document`, so `Position` ranges over `0` to that sum (history-undo.md §4, Goto). `history.goto_state(State, Actor, Document, Position)` is the state after the repeated undo or redo steps that move the active stack to `Position`, applied atomically (history-undo.md §4). `history.goto_result(State, Actor, Document, Position)` is `GotoResult(steps, head)`, where `steps` is the number of undo or redo steps performed, a group step counting once. `history.goto_moves(State, Actor, Document, Position)` is the list of the `RefUpdate` records of the moves performed, reason `Undo` or `Redo`; the goto emits one `Store(ref_updates(...))` effect carrying them, or none when no move is performed.

### cmd:history.configure — Set the undo limit and mode

- **Satisfies:** REQ-PER-043, REQ-PER-042
- **Gating:** REQ-PER-042, REQ-PER-043
- **Effects:** none
- **Limits:** limit.per_undo_limit_min, limit.per_undo_limit_max
- **Payload:** `{ document: Id<Document>, limit: u32, non_linear: bool }`. `limit` in `UNDO_LIMIT_MIN..=UNDO_LIMIT_MAX`.
- **Result:** `()`. Lowering `limit` removes the oldest entries of every stack of the document.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:history.limit_invalid` (details `limit`, `min`, `max`).
- **Undo:** `NoEntry`.
- **Surfaces:** Preferences > Undo; MCP `history_configure`; CLI `eidovra-headless history configure --limit <n> [--non-linear]`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-043` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-043` |
| 3 | `Limit < limit.per_undo_limit_min or Limit > limit.per_undo_limit_max` | `err:history.limit_invalid` | `REQ-PER-043` |
| 4 | `true` | `ok(history.configured_state(State, Document, Limit, NonLinear), none(), [])` | `REQ-PER-042`, `REQ-PER-043` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `history.configured_state(State, Document, Limit, NonLinear)` is the state in which the undo cursor of `Document` has `limit` equal to `Limit` and `non_linear` equal to `NonLinear`, and every stack of the document keeps its newest `Limit` undo entries (history-undo.md §8).

## 2. revision.*

### type:RevisionCommand — Payload enum of the revision namespace

- **Owner:** PER

```rust
pub enum RevisionCommand {
    Checkpoint {
        document: Id<Document>,
        name: CheckpointName,
        #[user_authored]
        message: String,
    },
    CheckpointDelete { document: Id<Document>, name: CheckpointName },
    Load { document: Id<Document>, revision: RevisionId },
    Revert { document: Id<Document>, branch: BranchId, revision: RevisionId },
    Compare { document: Id<Document>, from: Option<RevisionId>, to: RevisionId, threshold: u32 },
}

/// Name of a named checkpoint: 1..=64 bytes, NFC, no control characters, unique per document (ADR-0852).
pub struct CheckpointName(#[user_authored] String);
```

### cmd:revision.checkpoint — Name the current head

- **Satisfies:** REQ-PER-061
- **Gating:** REQ-PER-061, REQ-PER-111
- **Effects:** eff:Store
- **Limits:** limit.per_checkpoint_name_max, limit.per_revision_message_bytes_max
- **Generator:** gen.CheckpointCreate
- **Payload:** `{ document: Id<Document>, name: CheckpointName, message: String }`. `message` ≤ `limit.per_revision_message_bytes_max` (256 bytes).
- **Result:** `{ checkpoint: ContentHash, revision: RevisionId }`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:revision.checkpoint_exists` (details `name`),
  `err:revision.checkpoint_name_invalid` (details `reason`), `err:revision.message_too_long` (details `max`), `err:project.degraded`.
- **Undo:** `NoEntry`.
- **Surfaces:** History panel, Name checkpoint; MCP `revision_checkpoint`; CLI `eidovra-headless revisions checkpoint <name>`.

Algorithm: create a `Checkpoint` object (kind 17) with body `CheckpointBody` whose `revision` is the `RevisionRef` of the
checked-out head, emit `Store(Append)` with the object and a `Checkpoint(Named { document, name, named })` record, and add
the name to the document's checkpoint index. A checkpoint does not change any head. [checks: AC-PER-564.1]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-061` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-061` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-061` |
| 4 | `checkpoint.name_exists(State, Document, Name)` | `err:revision.checkpoint_exists` | `REQ-PER-061`, `AC-PER-061.1` |
| 5 | `checkpoint.name_invalid(Name, limit.per_checkpoint_name_max)` | `err:revision.checkpoint_name_invalid` | `REQ-PER-061`, `ADR-0852` |
| 6 | `str.byte_len(Message) > limit.per_revision_message_bytes_max` | `err:revision.message_too_long` | `REQ-PER-061` |
| 7 | `true` | `ok(checkpoint.added_state(State, Replica, Document, Name), checkpoint.result(State, Document, Name), [])` | `REQ-PER-061`, `REQ-PER-111` |

`Replica` is the replica of the command envelope. `open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `checkpoint.name_exists(State, Document, Name)` holds when `Name` is in the checkpoint index of `Document`. `checkpoint.name_invalid(Name, Limit)` holds when `Name` is not between 1 and `Limit` bytes long, is not in NFC, or holds a control character (ADR-0852). `checkpoint.added_state(State, Replica, Document, Name)` is the state in which the `Checkpoint` object is stored and `Name` is added to the index of `Document`; no head changes (REQ-PER-061). `checkpoint.result(State, Document, Name)` is `CheckpointResult(checkpoint, revision)`, where `checkpoint` is the hash of the stored object and `revision` the head of the checked-out branch.

```noema gen.CheckpointCreate
def gen.CheckpointCreate :: u64 -> u64 -> checkpoint_create.
gen.CheckpointCreate(Seed, Case) :=
    Checkpoint(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        CheckpointName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.per_checkpoint_name_max))),
        "").
```

`str.printable_ascii(S, K, N)` is a string of `N` printable ASCII bytes drawn from the sub-seed `S` (`seeds.md`). The message is drawn empty, which is valid for every payload (REQ-PER-061).

### type:CheckpointBody — Body of a checkpoint object

- **Owner:** PER

```rust
pub struct CheckpointBody {
    pub project: Id<Project>,
    pub document: Id<Document>,
    pub revision: RevisionRef,      // the head of the checked-out branch when the name was given
    pub name: CheckpointName,
    #[user_authored]
    pub message: String,
    pub at: Timestamp,              // issued_at of the envelope (metadata)
}
```

### cmd:revision.checkpoint_delete — Remove a checkpoint name

- **Satisfies:** REQ-PER-061, REQ-PER-111
- **Gating:** REQ-PER-061, REQ-PER-111
- **Effects:** none
- **Limits:** none
- **Generator:** gen.CheckpointDelete
- **Payload:** `{ document: Id<Document>, name: CheckpointName }`.
- **Result:** `()`. The name is removed from the index by a `Checkpoint(NamedDeleted { document, name })` record, which
  survives reopen (REQ-PER-111). The checkpoint object stays in the store until compaction, when it is unreachable
  (`dependencies-cache-gc.md` §2).
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:revision.checkpoint_not_found`, `err:project.degraded`.
- **Undo:** `NoEntry`.
- **Surfaces:** History panel, Delete checkpoint; MCP `revision_checkpoint_delete`; CLI `eidovra-headless revisions checkpoint-delete <name>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-061` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-061` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-061` |
| 4 | `\+ checkpoint.name_exists(State, Document, Name)` | `err:revision.checkpoint_not_found` | `REQ-PER-061`, `REQ-PER-111` |
| 5 | `true` | `ok(checkpoint.removed_state(State, Document, Name), none(), [])` | `REQ-PER-061`, `REQ-PER-111` |

`checkpoint.name_exists(State, Document, Name)` holds when `Name` is in the checkpoint index of `Document`. `project.is_degraded(State, Document)` holds when the project that holds `Document` is degraded (layouts.md section 5). `checkpoint.removed_state(State, Document, Name)` is the state in which `Name` is no longer in the checkpoint index of `Document`; no head changes.

```noema gen.CheckpointDelete
def gen.CheckpointDelete :: u64 -> u64 -> checkpoint_delete.
gen.CheckpointDelete(Seed, Case) :=
    CheckpointDelete(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        CheckpointName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, 64)))).
```

### cmd:revision.load — Make a revision and its document value loaded

- **Satisfies:** REQ-PER-109
- **Gating:** REQ-PER-109
- **Effects:** eff:Store
- **Limits:** limit.per_loaded_revisions_max
- **Payload:** `{ document: Id<Document>, revision: RevisionId }`. `revision` is a revision reachable from a head of the document, or a head.
- **Result:** `()`. Completion is `evt:revision.loaded` after the `Load` purpose has stored the
  `Revision`, its `pre_root` and the document value (`store-api.md` §3).
- **Errors:** synchronous: `err:document.not_found`, `err:revision.not_found`, `err:revision.limit_exceeded`
  (`MAX_LOADED_REVISIONS`), `err:project.opening`. Asynchronous: `err:store.object_missing`, `err:store.corrupt`.
- **Undo:** `NoEntry`.
- **Surfaces:** History panel, when a revision is opened for diff or revert; MCP `revision_load`; CLI `eidovra-headless revisions load <id>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-PER-109` |
| 2 | `revision.not_reachable(State, Document, Revision)` | `err:revision.not_found` | `REQ-PER-109` |
| 3 | `revision.loaded_count(State) >= limit.per_loaded_revisions_max and \+ revision.indexed(State, Revision)` | `err:revision.limit_exceeded` | `REQ-PER-109` |
| 4 | `document.project_opening(State, Document)` | `err:project.opening` | `REQ-PER-109` |
| 5 | `false` | `err:store.object_missing` | `REQ-PER-109` |
| 6 | `false` | `err:store.corrupt` | `REQ-PER-109` |
| 7 | `true` | `ok(State, none(), [Store(load_revision(Document, Revision))])` | `REQ-PER-109` |

Rows 5 and 6 are defensive rows: the codes are produced by the completion of the `Load` step, not by this command, so no synchronous guard can hold; the rows are kept, with `false` guards, so that every code of `Errors` has a row (`mechanical-forms.md` §3). `revision.indexed(State, Revision)` holds when `Revision` is a key of the `RevisionIndex`; a load of an indexed revision adds no entry, so the cap refuses only a load that would add one. `revision.not_reachable(State, Document, Revision)` holds when `Revision` is neither a head of `Document` nor reachable from a head through `parents` over the `RevisionIndex`. `revision.loaded_count(State)` is the number of revisions in the `RevisionIndex` of the project. `document.project_opening(State, Document)` holds when the project that holds `Document` has a location whose open pipeline is running (commands-project-document.md §1, gate). The state is unchanged until the completion event (REQ-PER-109). [checks: PC-C3-70, PC-C3-71]

### cmd:revision.revert — Restore a document of a branch to before a revision

- **Satisfies:** REQ-PER-044, REQ-PER-109
- **Gating:** REQ-PER-040, REQ-PER-044, REQ-PER-109
- **Effects:** eff:Store
- **Limits:** limit.per_dag_walk_max, limit.per_revision_command_max
- **Generator:** gen.RevisionRevert
- **Payload:** `{ document: Id<Document>, branch: BranchId, revision: RevisionId }`. `branch` is a resident branch of `document`; an agent actor may name only a
  branch it owns.
- **Result:** `{ revision: RevisionId }` of the new `Revert` revision.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:branch.not_resident`, `err:branch.document_mismatch`,
  `err:branch.checked_out_by_agent`, `err:revision.not_found`, `err:revision.not_head`, `err:revision.not_loaded`,
  `err:branch.history_not_loaded`, `err:branch.history_too_deep`, `err:project.degraded`, `err:revision.command_too_large`.
- **Undo:** `Edit` (`Revert` kind, undoable). Undo restores the head before the revert.
- **Surfaces:** History panel, Revert to before this step; MCP `revision_revert`; CLI `eidovra-headless revisions revert <id> [--branch <name>]`.
[checks: PC-C3-56, AC-PER-565.1, AC-PER-565.2, AC-PER-565.4, PC-C3-62, AC-PER-568.1, AC-PER-568.2, AC-PER-568.3, PC-C3-64, AC-PER-569.4, AC-PER-569.5]

Algorithm: `history-undo.md` §5.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-044` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-044` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-044` |
| 4 | `\+ branch.is_resident(State, Branch)` | `err:branch.not_resident` | `REQ-PER-044`, `REQ-PER-109` |
| 5 | `\+ branch.belongs_to(State, Branch, Document)` | `err:branch.document_mismatch` | `REQ-PER-044` |
| 6 | `branch.owned_by_other(State, Branch, Actor)` | `err:branch.checked_out_by_agent` | `REQ-PER-044`, `AC-PER-044.2` |
| 7 | `revision.walk(State, Branch, Revision, limit.per_dag_walk_max) == walk.not_found or \+ revision.changed_document(State, Document, Revision)` | `err:revision.not_found` | `REQ-PER-044` |
| 8 | `revision.walk(State, Branch, Revision, limit.per_dag_walk_max) == walk.not_loaded` | `err:branch.history_not_loaded` | `REQ-PER-109` |
| 9 | `revision.walk(State, Branch, Revision, limit.per_dag_walk_max) == walk.too_deep` | `err:branch.history_too_deep` | `REQ-PER-044` |
| 10 | `\+ revision.is_head_value(State, Branch, Document, Revision)` | `err:revision.not_head` | `REQ-PER-044`, `AC-PER-044.1` |
| 11 | `\+ revision.pre_root_loaded(State, Document, Revision)` | `err:revision.not_loaded` | `REQ-PER-109` |
| 12 | `revision.command_bytes(State, Actor, Document, Branch, Revision) > limit.per_revision_command_max` | `err:revision.command_too_large` | `REQ-PER-044` |
| 13 | `true` | `ok(revision.reverted_state(State, Actor, Document, Branch, Revision), revision.revert_result(State, Actor, Branch), [Store(revert_revision(Document, Branch, Revision))])` | `REQ-PER-044`, `REQ-PER-040`, `AC-PER-044.1` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). Rows 1 to 3 are the shared gates of `commands-project-document.md` §1; rows 4 to 12 follow the checks of history-undo.md §5 (step 1 for rows 4 to 9, step 2 for row 10, step 3 for row 11), with the ownership check of `AC-PER-044.2` after the branch checks. `Actor` is the actor of the command envelope. `branch.is_resident` and `branch.belongs_to(State, Branch, Document)` are as in `revisions-branches.md` §7. `branch.owned_by_other(State, Branch, Actor)` holds when `Branch` has an owner, an agent session, that is not `Actor` (revisions-branches.md §6, step 2). `revision.walk(State, Branch, Revision, Bound)` is the classification of the walk of step 1 from `head(Branch)` through `parents` over the `RevisionIndex`, at most `Bound` revisions: `walk.found` when `Revision` is reached, `walk.not_found` when the walk ends without it, `walk.not_loaded` when an ancestor is not loaded, and `walk.too_deep` when the walk would visit more than `Bound` revisions. `revision.changed_document(State, Document, Revision)` holds when `Revision` changed `Document`. `revision.is_head_value(State, Branch, Document, Revision)` holds when the document value at `head(Branch)` equals the document value after `Revision` (history-undo.md §5, step 2). `revision.pre_root_loaded(State, Document, Revision)` holds when the `Revision` object and its `pre_root` are loaded (step 3). `revision.command_bytes(...)` is the length in bytes of the encoded command of the revert. `revision.reverted_state(...)` is the state after step 4 of history-undo.md §5: a `Revert` revision on `Branch` with the restored document value and its undo entry (REQ-PER-040). `revision.revert_result(State, Actor, Branch)` is `RevisionResult(id)` of the new revision, the id that the commit steps of `revisions-branches.md` §3 allocate.

```noema gen.RevisionRevert
def gen.RevisionRevert :: u64 -> u64 -> revision_revert.
gen.RevisionRevert(Seed, Case) :=
    Revert(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        Id(0, rand.range(seed.derive(Seed, "branch"), Case, 1, 1024)),
        Id(0, rand.range(seed.derive(Seed, "revision"), Case, 1, 1024))).
```

### cmd:revision.compare — Render two revisions and compare the pixels

- **Satisfies:** REQ-PER-110
- **Gating:** REQ-PER-109, REQ-PER-110
- **Effects:** eff:Job
- **Limits:** none
- **Generator:** gen.RevisionCompare
- **Payload:** `{ document: Id<Document>, from: Option<RevisionId>, to: RevisionId, threshold: u32 }`. `from` may be `None` (the empty document). `threshold` is the per-channel
  difference that counts as a difference (`diff-merge.md` §4).
- **Result:** `()`. The comparison is a job; its result is a derived artifact (`dependencies-cache-gc.md` §4) and is
  announced by `evt:revision.compared`. The result body is in `diff-merge.md` §4.
- **Errors:** synchronous: `err:document.not_found`, `err:revision.not_loaded` (the document values of `from` and `to` are not
  loaded). Asynchronous (the job finishes `Failed`): `err:revision.render_failed`, and `err:revision.diff_too_large` (more regions
  than `DIFF_REGIONS_MAX`, `diff-merge.md` §4). The region count is known only once the job has compared the pixels, so no synchronous
  refusal is made for it.
- **Undo:** `NoEntry`.
- **Surfaces:** History panel, Compare with; MCP `revision_compare`; CLI `eidovra-headless revisions compare <from> <to>`.
[checks: PC-C3-57, AC-PER-566.1, AC-PER-566.2, AC-PER-566.3, AC-PER-566.4]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-PER-110` |
| 2 | `\+ revision.values_loaded(State, Document, From, To)` | `err:revision.not_loaded` | `REQ-PER-109`, `AC-PER-110.3` |
| 3 | `false` | `err:revision.render_failed` | `REQ-PER-110` |
| 4 | `false` | `err:revision.diff_too_large` | `REQ-PER-110`, `AC-PER-110.3` |
| 5 | `true` | `ok(State, none(), [Job(revision_render_diff(Document, From, To, Threshold))])` | `REQ-PER-110`, `AC-PER-110.1` |

Rows 3 and 4 are defensive rows: the job finishes `Failed` with the code, and the command never returns it (AC-PER-110.3); the `false` guards keep every code of `Errors` with a row. `revision.values_loaded(State, Document, From, To)` holds when the document values of `From` (true when `From` is `None()`) and of `To` are in the `RevisionIndex`. `From` is `None()` for the empty document.

```noema gen.RevisionCompare
def gen.RevisionCompare :: u64 -> u64 -> revision_compare.
gen.RevisionCompare(Seed, Case) :=
    Compare(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        rand.pick(seed.derive(Seed, "from"), Case, [None(), Some(Id(0, rand.range(seed.derive(Seed, "from_id"), Case, 1, 1024)))]),
        Id(0, rand.range(seed.derive(Seed, "to"), Case, 1, 1024)),
        rand.range(seed.derive(Seed, "threshold"), Case, 0, 255)).
```

## 3. branch.*

### type:BranchCommand — Payload enum of the branch namespace

- **Owner:** PER

```rust
pub enum BranchCommand {
    Create { document: Id<Document>, name: BranchName, from: Option<RevisionId>, owner: Option<ActorId> },
    Checkout { document: Id<Document>, branch: BranchId },
    Load { document: Id<Document>, branch: BranchId },
    LoadHistory { document: Id<Document>, branch: BranchId, depth: u32 },
    Unload { document: Id<Document>, branch: BranchId },
    FastForward { document: Id<Document>, source: BranchId, target: BranchId, expected_head: RevisionId },
    Merge {
        document: Id<Document>,
        source: BranchId,
        target: BranchId,
        #[user_authored]
        message: String,
    },
    Delete { document: Id<Document>, branch: BranchId },
}
```

### cmd:branch.create — Create a branch of a document

- **Satisfies:** REQ-PER-033, REQ-PER-035
- **Gating:** REQ-PER-033, REQ-PER-035, REQ-PER-040
- **Effects:** none
- **Limits:** limit.per_branches_per_document_max, limit.per_branches_per_project_max, limit.id_counter_max
- **Generator:** gen.BranchCreate
- **Payload:** `{ document: Id<Document>, name: BranchName, from: Option<RevisionId>, owner: Option<ActorId> }`. `from` defaults to the head of the actor's bound branch. `owner` is set by MCP `agent.open` only.
- **Result:** `{ branch: BranchId }`. The new branch is resident and its head is `from`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:project.degraded`, `err:branch.name_invalid` (details `reason`),
  `err:branch.name_exists`, `err:branch.reserved_name`, `err:branch.limit_exceeded`, `err:revision.not_found`,
  `err:branch.document_mismatch` (`from` belongs to another document), `err:branch.not_resident` (`from` is not a resident
  head), `err:validate.id_exhausted`.
- **Undo:** `Registry` (`undoable = false`). Creating a branch is a registry change (`revisions-branches.md` §10).
  (Agent-session creation is `agent.open`, whose transaction contains this command.)
- **Surfaces:** Branches panel, New branch; MCP `branch_create`; CLI `eidovra-headless branches create <name>`.
[checks: PC-C3-58, PC-C3-59, AC-PER-567.1, AC-PER-567.2]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-033` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-033` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-033` |
| 4 | `branch.name_fails_grammar(Name)` | `err:branch.name_invalid` | `REQ-PER-033`, `AC-PER-033.1` |
| 5 | `branch.name_taken(State, Document, Name)` | `err:branch.name_exists` | `REQ-PER-033`, `AC-PER-033.2` |
| 6 | `branch.name_reserved(Name)` | `err:branch.reserved_name` | `REQ-PER-033` |
| 7 | `branch.count_document(State, Document) >= limit.per_branches_per_document_max or branch.count_project(State) >= limit.per_branches_per_project_max` | `err:branch.limit_exceeded` | `REQ-PER-033` |
| 8 | `\+ revision.indexed(State, branch.start_revision(State, Actor, Document, From))` | `err:revision.not_found` | `REQ-PER-035` |
| 9 | `\+ revision.of_document(State, Document, branch.start_revision(State, Actor, Document, From))` | `err:branch.document_mismatch` | `REQ-PER-033` |
| 10 | `\+ branch.resident_head(State, Document, branch.start_revision(State, Actor, Document, From))` | `err:branch.not_resident` | `REQ-PER-035` |
| 11 | `branch.ids_exhausted(State, Replica, limit.id_counter_max)` | `err:validate.id_exhausted` | `REQ-PER-040`, `ADR-0201` |
| 12 | `true` | `ok(branch.created_state(State, Replica, Document, Name, branch.start_revision(State, Actor, Document, From), Owner), branch.create_result(State, Replica), [])` | `REQ-PER-033`, `REQ-PER-040` |

`open_document.exists(State, Document)` holds when `Document` is open in the session (commands-project-document.md §1, rule 1). `Actor` is the actor of the command envelope and `Replica` its replica. `branch.name_fails_grammar(Name)` holds when `Name` fails the grammar of `revisions-branches.md` §4; `branch.name_reserved(Name)` when it is a reserved name or uses a reserved prefix (§4), except for the name that `agent.open` builds with `BranchName::reserved` for the `cmd:branch.create` of its own transition (`owner` set, REQ-PER-033). `branch.name_taken(State, Document, Name)` holds when `Name` is already a branch name of `Document`. `branch.count_document` and `branch.count_project` are the numbers of branches of `Document` and of the project. `branch.start_revision(State, Actor, Document, From)` is `From` when it is `Some`, and otherwise the head of the branch bound to `Actor` for `Document`. `revision.indexed(State, Revision)` holds when `Revision` is in the `RevisionIndex`; `revision.of_document(State, Document, Revision)` when it belongs to `Document`; `branch.resident_head(State, Document, Revision)` when it is the head of a resident branch of `Document`. `branch.ids_exhausted(State, Replica, Limit)` holds when the counter of `Replica` in `id_counters(project(State))` (absent is 0) is at least `Limit` (`identity.md` section 4.1, as `sprite.ids_exhausted`). `branch.created_state(...)` is the state with the branch definition added by one `Registry` revision and its head `from`, recorded by a `RefUpdate` of reason `Create`. `branch.create_result(State, Replica)` is `BranchResult(id)` of the new branch id.

```noema gen.BranchCreate
def gen.BranchCreate :: u64 -> u64 -> branch_create.
gen.BranchCreate(Seed, Case) :=
    BranchCreate(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        BranchName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 0, 129))),
        rand.pick(seed.derive(Seed, "from"), Case, [None(), Some(Id(0, rand.range(seed.derive(Seed, "revision"), Case, 1, 1024)))]),
        None()).
```

`str.printable_ascii` is as in `revision.checkpoint`. The name length runs from 0 to 129 bytes and includes the refusal class of `AC-PER-033.1` (empty and over-long strings), so the generator draws invalid names on purpose. [checks: PC-C3-60, PC-C3-61, AC-PER-033.1]

### cmd:branch.checkout — Bind the acting actor to a branch of an open document

- **Satisfies:** REQ-PER-034, REQ-PER-035
- **Gating:** REQ-PER-034, REQ-PER-035
- **Effects:** none
- **Limits:** none
- **Generator:** gen.BranchCheckout
- **Payload:** `{ document: Id<Document>, branch: BranchId }`. The binding is that of the envelope's actor (ADR-0867).
- **Result:** `()`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:branch.not_found`, `err:branch.document_mismatch`,
  `err:branch.not_resident`, `err:branch.checked_out_by_agent`.
- **Undo:** `NoEntry`. Binding is session state; the undo stacks of all branches are kept (CI-MCP-02 answered). Undo after a
  checkout is therefore the undo of the branch that the actor is bound to after the checkout; no undo entry reverses a
  binding (rulings R4.2).
- **Attribution (rulings R4.2, ADR-0867).** A revision made through a command whose envelope names an actor is recorded on
  the branch bound to that actor for the command's document (`revisions-branches.md` §2 and §6). `cmd:branch.checkout`
  remains as the binding command of the Human UI (Branches panel) and of the CLI (`eidovra-headless branches checkout`); a
  command of any other actor needs no checkout, because the binding is selected by its envelope's actor. Agent sessions
  do not issue `branch.checkout`; MCP's per-envelope checkout is withdrawn (CI-PER-10, DEF-MCP-R2-734).
- **Surfaces:** Branches panel, Switch; MCP `branch_checkout`; CLI `eidovra-headless branches checkout <name>`. Agent sessions need no
  checkout to act on their own branch (`mcp/agent-sessions.md` §5.1 withdrawn by rulings R4.2).

Algorithm: `revisions-branches.md` §6.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-034` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-034` |
| 3 | `\+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-PER-035` |
| 4 | `\+ branch.belongs_to(State, Branch, Document)` | `err:branch.document_mismatch` | `REQ-PER-034` |
| 5 | `\+ branch.is_resident(State, Branch)` | `err:branch.not_resident` | `REQ-PER-035`, `AC-PER-035.1` |
| 6 | `branch.owned_by_other(State, Branch, Actor)` | `err:branch.checked_out_by_agent` | `REQ-PER-034`, `AC-PER-034.2` |
| 7 | `true` | `ok(branch.checked_out_state(State, Actor, Document, Branch), none(), [])` | `REQ-PER-034`, `AC-PER-034.1` |

Rows 1 and 2 are the shared gates; rows 3 to 5 are step 1 of `revisions-branches.md` §6 and row 6 is step 2. `open_document.exists(State, Document)` holds when `Document` is open in the session (commands-project-document.md §1, rule 1). `Actor` is the actor of the command envelope. `branch.exists`, `branch.belongs_to` and `branch.is_resident` are as in `revisions-branches.md` §6 and §7; `branch.owned_by_other(State, Branch, Actor)` holds when `Branch` has an agent owner that is not `Actor` (revisions-branches.md §6, step 2). `branch.checked_out_state(State, Actor, Document, Branch)` is the state in which the binding of `(Actor, Document)` is `Branch`, with the working value of `Document` moved as step 3 of `revisions-branches.md` §6 states for the human actor and unchanged for any other actor; no other value, registry or undo stack changes (REQ-PER-034).

```noema gen.BranchCheckout
def gen.BranchCheckout :: u64 -> u64 -> branch_checkout.
gen.BranchCheckout(Seed, Case) :=
    Checkout(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        Id(0, rand.range(seed.derive(Seed, "branch"), Case, 1, 1024))).
```

### cmd:branch.load — Make a branch's head resident

- **Satisfies:** REQ-PER-035
- **Gating:** REQ-PER-035
- **Effects:** eff:Store
- **Limits:** limit.per_resident_branches_max
- **Payload:** `{ document: Id<Document>, branch: BranchId }`.
- **Result:** `()`. Completion is `evt:branch.loaded` (ARCH domain-events) after the three `Load` steps
  (`revisions-branches.md` §7) have stored the document value.
- **Errors:** synchronous: `err:branch.not_found`, `err:branch.limit_exceeded` (`MAX_RESIDENT_BRANCHES`), `err:project.opening`.
  Asynchronous (in the completion event): `err:store.object_missing`, `err:store.corrupt`.
- **Undo:** `NoEntry`.
- **Surfaces:** Branches panel, when a non-resident branch is selected; MCP `branch_load`; CLI `eidovra-headless branches load <name>`.
[checks: PC-C3-63, AC-PER-569.1, AC-PER-569.2, AC-PER-569.3]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-PER-035` |
| 2 | `branch.resident_count(State, Document) >= limit.per_resident_branches_max and \+ branch.is_resident(State, Document, Branch)` | `err:branch.limit_exceeded` | `REQ-PER-035` |
| 3 | `document.project_opening(State, Document)` | `err:project.opening` | `REQ-PER-035` |
| 4 | `false` | `err:store.object_missing` | `REQ-PER-035` |
| 5 | `false` | `err:store.corrupt` | `REQ-PER-035` |
| 6 | `true` | `ok(State, none(), [Store(load_branch(Document, Branch))])` | `REQ-PER-035` |

Rows 4 and 5 are asynchronous (the completion event carries them, `revisions-branches.md` §7), so no synchronous guard holds. `branch.resident_count(State, Document)` is the number of resident branches of the project, and `branch.is_resident(State, Document, Branch)` holds when the head of `Branch` is a resident value; a load of a resident branch adds nothing, so the cap refuses only a load that would add one. `document.project_opening(State, Document)` holds when the project that holds `Document` has a location whose open pipeline is running (commands-project-document.md §1, gate). The state is unchanged until the completion event.

(No generator for `branch.load`: no acceptance criterion of its Gating requirement draws generated cases of this command.)

### cmd:branch.load_history — Load the ancestry of a branch

- **Satisfies:** REQ-PER-109
- **Gating:** REQ-PER-109
- **Effects:** eff:Store
- **Limits:** limit.per_loaded_revisions_max, limit.per_dag_walk_max
- **Payload:** `{ document: Id<Document>, branch: BranchId, depth: u32 }`, `depth` ≤ `limit.per_dag_walk_max`.
- **Result:** `()`. Completion is `evt:history.loaded` after the `LoadHistory` rounds have stored
  the ancestry up to `depth` revisions.
- **Errors:** synchronous: `err:branch.depth_too_large` (details `max`), `err:branch.not_found`, `err:revision.limit_exceeded`. Asynchronous: `err:store.object_missing`,
  `err:store.corrupt`.
- **Undo:** `NoEntry`.
- **Surfaces:** History panel, Load older history; MCP `branch_load_history`; CLI `eidovra-headless branches load-history <name> --depth <n>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Depth > limit.per_dag_walk_max` | `err:branch.depth_too_large` | `REQ-PER-109` |
| 2 | `\+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-PER-109` |
| 3 | `revision.loaded_count(State) >= limit.per_loaded_revisions_max and \+ branch.history_indexed(State, Document, Branch, Depth)` | `err:revision.limit_exceeded` | `REQ-PER-109` |
| 4 | `false` | `err:store.object_missing` | `REQ-PER-109` |
| 5 | `false` | `err:store.corrupt` | `REQ-PER-109` |
| 6 | `true` | `ok(State, none(), [Store(load_history(Document, Branch, Depth))])` | `REQ-PER-109` |

Rows 4 and 5 are defensive rows, asynchronous as for `branch.load`. `branch.history_indexed(State, Document, Branch, Depth)` holds when every revision of the first-parent walk of `Branch` up to `Depth` revisions is a key of the `RevisionIndex`; such a load adds no entry, so the cap refuses only a load that would add one. The bound `depth` ≤ `limit.per_dag_walk_max` is refused by row 1.

### cmd:branch.unload — Release a branch's resident value

- **Satisfies:** REQ-PER-035
- **Gating:** REQ-PER-035
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, branch: BranchId }`.
- **Result:** `()`. The value is removed from `resident`; the head is kept.
- **Errors:** `err:branch.not_found`, `err:branch.in_use` (bound by any actor, or owned by an open agent session).
- **Undo:** `NoEntry`.
- **Surfaces:** Branches panel, Unload; MCP `branch_unload`; CLI `eidovra-headless branches unload <name>`.
[checks: PC-C3-65, AC-PER-570.1, AC-PER-570.2, AC-PER-573.1, AC-PER-573.2, AC-PER-573.3]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-PER-035` |
| 2 | `branch.in_use(State, Branch)` | `err:branch.in_use` | `REQ-PER-035` |
| 3 | `true` | `ok(branch.unloaded_state(State, Document, Branch), none(), [])` | `REQ-PER-035` |

`branch.in_use(State, Branch)` holds when an actor binds `Branch` or an open agent session owns it (`revisions-branches.md` §10). `branch.unloaded_state(State, Document, Branch)` is the state in which the value of `Branch` is removed from `resident` and its head is kept.

### cmd:branch.fast_forward — Promote a branch by fast-forward

- **Satisfies:** REQ-PER-036, REQ-PER-109
- **Gating:** REQ-PER-036, REQ-PER-040, REQ-PER-109
- **Effects:** eff:Store
- **Limits:** limit.per_dag_walk_max
- **Generator:** gen.BranchFastForward
- **Payload:** `{ document: Id<Document>, source: BranchId, target: BranchId, expected_head: RevisionId }`. MCP's `promote` composes this command
  (`mcp/generic-tools.md` §6).
- **Result:** `{ head: RevisionId }`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:branch.not_found`, `err:branch.document_mismatch`,
  `err:branch.head_moved` (details `expected`, `actual`), `err:branch.not_fast_forward`, `err:branch.scope_diverged`,
  `err:branch.history_too_deep`, `err:branch.history_not_loaded` (details `missing`), `err:branch.not_resident` (the target
  or source document value is not resident), `err:branch.checked_out_by_agent` (the target is owned by an agent
  session other than the actor), `err:project.degraded`.
- **Undo:** `Promote` (`history-undo.md` §2): a move of the target head with an undo entry and no revision.
- **Surfaces:** Branches panel, Promote; MCP `promote` (through this command) and `branch_fast_forward`; CLI `eidovra-headless promote`.
[checks: AC-PER-571.1, AC-PER-571.2]

Algorithm: `revisions-branches.md` §9.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-036` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-036` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-036` |
| 4 | `\+ branch.exists(State, Source) or \+ branch.exists(State, Target)` | `err:branch.not_found` | `REQ-PER-036` |
| 5 | `\+ branch.belongs_to(State, Source, Document) or \+ branch.belongs_to(State, Target, Document)` | `err:branch.document_mismatch` | `REQ-PER-036` |
| 6 | `\+ branch.is_resident(State, Source) or \+ branch.is_resident(State, Target)` | `err:branch.not_resident` | `REQ-PER-109`, `AC-PER-109.1` |
| 7 | `\+ branch.heads_indexed(State, Source, Target)` | `err:branch.history_not_loaded` | `REQ-PER-109`, `AC-PER-109.1` |
| 8 | `branch.owned_by_other(State, Target, Actor)` | `err:branch.checked_out_by_agent` | `REQ-PER-036` |
| 9 | `branch.head(State, Target) \== ExpectedHead` | `err:branch.head_moved` | `REQ-PER-036`, `AC-PER-036.1` |
| 10 | `branch.ff_walk(State, Source, Target, limit.per_dag_walk_max) == walk.not_loaded` | `err:branch.history_not_loaded` | `REQ-PER-109`, `AC-PER-109.1` |
| 11 | `branch.ff_walk(State, Source, Target, limit.per_dag_walk_max) == walk.too_deep` | `err:branch.history_too_deep` | `REQ-PER-036` |
| 12 | `branch.ff_walk(State, Source, Target, limit.per_dag_walk_max) == walk.not_reached` | `err:branch.not_fast_forward` | `REQ-PER-036`, `AC-PER-036.1` |
| 13 | `branch.walk_moved_project(State, Source, Target)` | `err:branch.scope_diverged` | `REQ-PER-036` |
| 14 | `true` | `ok(branch.fast_forwarded_state(State, Document, Source, Target), branch.ff_result(State, Source), [Store(ref_update_fast_forward(Document, Target, Source))])` | `REQ-PER-036`, `AC-PER-036.1` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `branch.owned_by_other(State, Branch, Actor)` holds when `Branch` has an agent owner that is not `Actor` (revisions-branches.md §6, step 2). Rows 1 to 3 are the shared gates. Rows 4 to 9 follow step 1 and step 2 of `revisions-branches.md` §9; the ownership check of row 8 comes after the residency checks, as in `branch.checkout`. `Actor` is the actor of the command envelope; `ExpectedHead` is the payload field `expected_head`. `branch.head(State, Branch)` is the head of `Branch`. `branch.heads_indexed(State, Source, Target)` holds when the revisions of both heads are in the `RevisionIndex`. `branch.ff_walk(State, Source, Target, Bound)` is the classification of step 3: the breadth-first walk of the parents of `head(Source)` over the `RevisionIndex`, at most `Bound` revisions, returning `walk.reached` when `head(Target)` is found, `walk.not_loaded` when a parent is not loaded, `walk.too_deep` beyond the bound and `walk.not_reached` when the walk ends without `head(Target)`. `branch.walk_moved_project(State, Source, Target)` holds when a revision on that walk moved the `project` branch (step 4). `branch.fast_forwarded_state(...)` is the state after step 5: the head of `Target` is `head(Source)`, the document value is replaced, and the undo entry of §3.2 of `history-undo.md` is pushed. `branch.ff_result(State, Source)` is `FastForwardResult(head(Source))`. The effect is the `RefUpdate` of reason `FastForward` and no revision is created.

```noema gen.BranchFastForward
def gen.BranchFastForward :: u64 -> u64 -> branch_fast_forward.
gen.BranchFastForward(Seed, Case) :=
    FastForward(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        Id(0, rand.range(seed.derive(Seed, "source"), Case, 1, 512)),
        Id(0, rand.range(seed.derive(Seed, "target"), Case, 513, 1024)),
        Id(0, rand.range(seed.derive(Seed, "expected"), Case, 1, 1024))).
```

### cmd:branch.merge — Three-way structural merge

- **Satisfies:** REQ-PER-062, REQ-PER-063, REQ-PER-109
- **Gating:** REQ-PER-040, REQ-PER-062, REQ-PER-063, REQ-PER-081, REQ-PER-082, REQ-PER-083, REQ-PER-084, REQ-PER-109
- **Effects:** eff:Store
- **Limits:** limit.per_dag_walk_max
- **Generator:** gen.BranchMerge
- **Payload:** `{ document: Id<Document>, source: BranchId, target: BranchId, message: String }`. Algorithm: `diff-merge.md` §3.
- **Result:** `{ revision: RevisionId }` when the merge is clean (a `Merge` revision on `target` with parents
  `[head(target), head(source)]`). A conflicting merge returns the conflicts and changes nothing.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:branch.not_found`, `err:branch.document_mismatch`,
  `err:branch.merge_conflict` (details `conflicts`: list of `{ key, path, reason }`), `err:branch.merge_invalid` (the merged
  project fails validation: details `issues`), `err:branch.merge_ambiguous_base` (a criss-cross history),
  `err:branch.not_resident`, `err:branch.history_not_loaded` (details `missing`), `err:branch.history_too_deep`,
  `err:branch.scope_diverged` (the registry of `source` and `target` differs), `err:branch.checked_out_by_agent`,
  `err:project.degraded`.
- **Undo:** `Edit`.
- **Surfaces:** Branches panel, Merge into; MCP `branch_merge` (merge of agent branches is not granted by default, `mcp/security.md`);
  CLI `eidovra-headless branches merge`.
[checks: PC-C3-66, AC-PER-572.1, AC-PER-062.1]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-062` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-062` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-062` |
| 4 | `\+ branch.exists(State, Source) or \+ branch.exists(State, Target)` | `err:branch.not_found` | `REQ-PER-062` |
| 5 | `\+ branch.belongs_to(State, Source, Document) or \+ branch.belongs_to(State, Target, Document)` | `err:branch.document_mismatch` | `REQ-PER-062` |
| 6 | `\+ branch.is_resident(State, Source) or \+ branch.is_resident(State, Target)` | `err:branch.not_resident` | `REQ-PER-109`, `AC-PER-109.1` |
| 7 | `branch.owned_by_other(State, Target, Actor)` | `err:branch.checked_out_by_agent` | `REQ-PER-062` |
| 8 | `branch.registry_differs(State, Source, Target)` | `err:branch.scope_diverged` | `REQ-PER-062`, `REQ-PER-082` |
| 9 | `branch.merge_base(State, Source, Target, limit.per_dag_walk_max) == merge.not_loaded` | `err:branch.history_not_loaded` | `REQ-PER-109`, `AC-PER-109.1` |
| 10 | `branch.merge_base(State, Source, Target, limit.per_dag_walk_max) == merge.too_deep` | `err:branch.history_too_deep` | `REQ-PER-062` |
| 11 | `branch.merge_base(State, Source, Target, limit.per_dag_walk_max) == merge.ambiguous` | `err:branch.merge_ambiguous_base` | `REQ-PER-084`, `AC-PER-084.1` |
| 12 | `array.len(branch.merge_conflicts(State, Source, Target)) > 0` | `err:branch.merge_conflict` | `REQ-PER-063`, `AC-PER-063.1` |
| 13 | `\+ branch.merged_root_valid(State, Source, Target)` | `err:branch.merge_invalid` | `REQ-PER-062` |
| 14 | `true` | `ok(branch.merged_state(State, Document, Source, Target), merge.result(State, Target), [Store(merge_revision(Document, Target))])` | `REQ-PER-062`, `REQ-PER-081`, `REQ-PER-083`, `REQ-PER-040` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `branch.owned_by_other(State, Branch, Actor)` holds when `Branch` has an agent owner that is not `Actor` (revisions-branches.md §6, step 2). Rows 1 to 3 are the shared gates. The order of rows 4 to 14 follows `diff-merge.md` §2 and §5: both heads resident, equal registries, then the base, then the conflicts of §3 and the validation of the merged root. `Actor` is the actor of the command envelope. `branch.registry_differs` holds when the registries of the two heads disagree in the sense of `diff-merge.md` §2 (project scope, document list and the branch definitions the source's history names since the base; `id_counters` are not compared and are merged by taking the larger value per replica, ADR-1603 item 10). `branch.merge_base(State, Source, Target, Bound)` is `merge.not_loaded` when the base revision or an ancestor is not in the `RevisionIndex`, `merge.too_deep` when the walk of §2.1 exceeds `Bound`, `merge.ambiguous` when it has two or more minimal common ancestors or when there is none and the two heads are not both baselines of the project (§2.1), and `merge.found` otherwise. `branch.merge_conflicts(State, Source, Target)` is the list of conflicts of the table of `diff-merge.md` §3, in `DiffKey` order. `branch.merged_root_valid` holds when the merged `ProjectRoot` passes the DATA validators (`diff-merge.md` §5). `branch.merged_state(...)` is the state with the `Merge` revision on `target` and its `moved` list naming `target` alone. `merge.result(State, Target)` is `MergeResult(revision)` of that revision.

```noema gen.BranchMerge
def gen.BranchMerge :: u64 -> u64 -> branch_merge.
gen.BranchMerge(Seed, Case) :=
    Merge(Id(0, rand.range(seed.derive(Seed, "document"), Case, 1, 1024)),
        Id(0, rand.range(seed.derive(Seed, "source"), Case, 513, 1024)),
        Id(0, rand.range(seed.derive(Seed, "target"), Case, 1, 512)),
        "").
```

The source and the target are drawn from disjoint ranges, so a generated pair is never the same branch.

### cmd:branch.delete — Delete a branch

- **Satisfies:** REQ-PER-033
- **Gating:** REQ-PER-033, REQ-PER-040
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, branch: BranchId }`.
- **Result:** `()`.
- **Errors:** `err:branch.not_found`, `err:branch.document_mismatch`, `err:project.degraded`, `err:branch.in_use`, `err:branch.default_protected`
  (`main` or `project`).
- **Undo:** `Registry` (`undoable = false`). The revisions of the branch remain in the store until compaction.
- **Surfaces:** Branches panel, Delete; MCP `branch_delete`; CLI `eidovra-headless branches delete <name>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-PER-033` |
| 2 | `\+ branch.belongs_to(State, Branch, Document)` | `err:branch.document_mismatch` | `REQ-PER-033` |
| 3 | `project.is_degraded(State, Document)` | `err:project.degraded` | `REQ-PER-033` |
| 4 | `branch.in_use(State, Branch)` | `err:branch.in_use` | `REQ-PER-033` |
| 5 | `branch.is_default(State, Branch)` | `err:branch.default_protected` | `REQ-PER-033` |
| 6 | `true` | `ok(branch.deleted_state(State, Document, Branch), none(), [])` | `REQ-PER-033`, `REQ-PER-040` |

`branch.in_use(State, Branch)` holds when an actor binds `Branch` or an open agent session owns it (`revisions-branches.md` §10). `branch.is_default(State, Branch)` holds when `Branch` is `main` or `project`. `branch.deleted_state(State, Document, Branch)` is the state in which the definition is removed by one `Registry` revision and the head is removed (`RefUpdate` of reason `Delete`, revisions-branches.md §10).

## 4. autosave.*

### type:AutosaveCommand — Payload enum of the autosave namespace

- **Owner:** PER

```rust
pub enum AutosaveCommand {
    Configure { enabled: bool, interval_ms: u32 },
    Run { project: Id<Project> },
    Flush { project: Id<Project> },
}
```

### cmd:autosave.configure — Set the autosave interval

- **Satisfies:** REQ-PER-070
- **Gating:** REQ-PER-070, REQ-PER-123
- **Effects:** eff:Timer
- **Limits:** limit.per_autosave_interval_min_ms, limit.per_autosave_interval_max_ms
- **Payload:** `{ enabled: bool, interval_ms: u32 }`. `interval_ms` in `AUTOSAVE_INTERVAL_MIN_MS..=AUTOSAVE_INTERVAL_MAX_MS`.
- **Result:** `()`. Re-arms the timer `autosave.<project>` for every open project through `cmd:app.timer_set`.
- **Errors:** `err:autosave.invalid_interval` (details `min`, `max`, `actual`).
- **Undo:** `NoEntry`.
- **Surfaces:** Preferences > Autosave; MCP `autosave_configure`; CLI `eidovra-headless autosave configure --interval <ms>`.
[checks: AC-PER-574.1, AC-PER-123.1]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `IntervalMs < limit.per_autosave_interval_min_ms or IntervalMs > limit.per_autosave_interval_max_ms` | `err:autosave.invalid_interval` | `REQ-PER-123`, `AC-PER-123.1` |
| 2 | `true` | `ok(autosave.configured_state(State, Enabled, IntervalMs), none(), [Timer(autosave.timer_requests(State, Enabled, IntervalMs))])` | `REQ-PER-070`, `REQ-PER-123` |

`autosave.configured_state(State, Enabled, IntervalMs)` is the state in which `enabled` and `interval_ms` of the `AutosaveState` of every open project hold the payload values (`autosave-recovery.md` §2). `autosave.timer_requests(State, Enabled, IntervalMs)` is one `TimerRequest` per open project with key `autosave.<project>`: armed at `IntervalMs` when `Enabled` is true, and cancelled when it is false, because the host arms the timer only with autosave enabled (autosave-recovery.md §2).

### cmd:autosave.run — Autosave one project (host-issued)

- **Satisfies:** REQ-PER-070, REQ-PER-071
- **Gating:** REQ-PER-070, REQ-PER-071
- **Effects:** eff:Store
- **Limits:** none
- **Generator:** gen.AutosaveRun
- **Payload:** `{ project: Id<Project> }`. Issued by the host when `DomainEvent::TimerFired` for the key `autosave.<project-text>` is observed
  (ARCH domain-events). Gated by the SEC capability `host.clock` (Host trust only). Human and agent actors are refused with `err:permission.denied` (AC-PER-070.2); `security/capabilities.md` §4.2 maps `cmd:autosave.run` and `cmd:autosave.probe` to `HostClock` (scope-free), taking precedence over the default `Write(<ns>)` row.
- **Result:** `()`. When the project has no unsaved change since the last autosave, nothing is written.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:project.degraded`.
- **Undo:** `NoEntry`.
- **Surfaces:** host only (no menu); MCP `autosave_run` (accepted from Host trust only, `security/capabilities.md` `host.clock`); CLI `eidovra-headless autosave run <project>`, which is refused for the `cli` actor with `err:permission.denied` (exit 6, before the store is touched): `eidovra-headless` arms no autosave timer, runs as `cli` with Human trust and holds no `host.clock` (AUTO `headless.md` §2, REQ-AUTO-016, `automation/cli.md` §4.5, ADR-1017 item 4); for an explicit durable pass it uses `autosave.flush` (`eidovra-headless autosave flush <project>`), which writes the same `Autosave` checkpoint (ADR-0869, DEF-PER-R1-029).
[checks: PC-C3-67, AC-PER-574.2, AC-PER-574.3, AC-PER-574.4, AC-PER-574.5]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-070` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-070` |
| 3 | `project.is_degraded(State, Project)` | `err:project.degraded` | `REQ-PER-070` |
| 4 | `project.is_read_only(State, Project)` | `ok(State, none(), [])` | `REQ-PER-071`, `AC-PER-071.1` |
| 5 | `\+ autosave.pending(State, Project)` | `ok(State, none(), [])` | `REQ-PER-070`, `AC-PER-070.1` |
| 6 | `true` | `ok(State, none(), [Store(autosave_append(Project))])` | `REQ-PER-070`, `AC-PER-070.1` |

The authorization of `host.clock` is checked on the envelope before this table, as the shared rules of `commands-project-document.md` §1 and `security/capabilities.md` §4.2 state; `err:permission.denied` is therefore not a row of this table. `project.is_degraded(State, Project)` holds when the project refuses writes after a store failure (layouts.md section 5). `project.is_read_only(State, Project)` holds when the project was opened read-only (REQ-PER-071). `autosave.pending(State, Project)` is `pending` of the `AutosaveState` of the project (autosave-recovery.md §2). The state is unchanged on every row: `pending` is set to false only when the output of the append arrives (autosave-recovery.md §2). [checks: PC-C3-68, PC-C3-69, AC-PER-575.3]

```noema gen.AutosaveRun
def gen.AutosaveRun :: u64 -> u64 -> autosave_run.
gen.AutosaveRun(Seed, Case) :=
    AutosaveRun(Id(0, rand.range(seed.derive(Seed, "project"), Case, 1, 64))).
```

### cmd:autosave.flush — Make pending work durable now

- **Satisfies:** REQ-PER-070
- **Gating:** REQ-PER-070
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ project: Id<Project> }`.
- **Result:** `()`. Writes an `Autosave` checkpoint with a `Sync` and does not change the saved heads.
- **Errors:** `err:project.not_found`, `err:validate.project_not_open`, `err:project.degraded`.
- **Undo:** `NoEntry`.
- **Surfaces:** none in the UI (durability is automatic); MCP `autosave_flush`; CLI `eidovra-headless autosave flush <project>`.
[checks: AC-PER-575.1, AC-PER-575.2]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-070` |
| 2 | `\+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `REQ-PER-070` |
| 3 | `project.is_degraded(State, Project)` | `err:project.degraded` | `REQ-PER-070` |
| 4 | `true` | `ok(State, none(), [Store(autosave_append(Project))])` | `REQ-PER-070` |

`project.is_degraded(State, Project)` holds when the project refuses writes after a store failure (layouts.md section 5). `flush` does the same as `run` regardless of `pending` (autosave-recovery.md §2), so it has no row for the read-only or pending checks. The state is unchanged: the saved heads are not changed (REQ-PER-070).

Algorithm for `run` and `flush`: `autosave-recovery.md` §2.

## 5. Queries

All queries are answered on closed projects too (DATA `project-document.md` §6) when the project is in `projects`. A
query reads only the state and the persistence session; it never reads the store (`contracts.md` §4). [checks: AC-PER-576.1, AC-PER-576.2]

### type:RevisionSummary — One revision in a list

- **Owner:** PER

```rust
pub struct RevisionSummary {
    pub id: RevisionId,
    pub kind: RevisionKind,
    pub label: String,
    pub actor: ActorId,
    pub issued_at: Timestamp,
    pub undoable: bool,
    pub moved: Vec<Id<Branch>>,
    pub parents: Vec<RevisionId>,
}
```

### type:ProjectQuery — Payload enum of the `project` namespace

- **Owner:** PER

One variant per `qry:project.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum ProjectQuery {
    List,
    Get { project: Id<Project> },
}
```

### qry:project.list — List projects

- **Satisfies:** REQ-PER-050
- **Gating:** REQ-PER-050
- **Limits:** none
- **Parameters:** none.
- **Result:** `[{ project, name, open: bool, location, layout, degraded }]`, in id order.
- **Errors:** none.
[checks: AC-PER-576.3]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(project.summaries(State))` | `REQ-PER-050` |

`project.summaries(State)` is the array of the records of the result, one per key of `projects(State)`, in id order, with `open` true for the keys of `open_projects(session(State))`.

### qry:project.get — One project

- **Satisfies:** REQ-PER-050
- **Gating:** REQ-PER-050
- **Limits:** none
- **Parameters:** `{ project: Id<Project> }`.
- **Result:** the same record as `project.list`, plus `branches` (count) and `documents` (count).
- **Errors:** `err:project.not_found`.
[checks: AC-PER-576.4, AC-PER-576.5]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-050` |
| 2 | `true` | `ok(project.summary_with_counts(State, Project))` | `REQ-PER-050` |

`project.summary_with_counts(State, Project)` is the record of `project.list` for `Project` with the counts of its branches and documents.

### type:DocumentQuery — Payload enum of the `document` namespace

- **Owner:** PER

One variant per `qry:document.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum DocumentQuery {
    List { project: Id<Project> },
    Head { document: Id<Document> },
}
```

### qry:document.list — Documents of a project

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-PER-059
- **Limits:** none
- **Parameters:** `{ project: Id<Project> }`.
- **Result:** `[{ document, name, kind, open: bool, checked_out: BranchId or null, dirty: bool }]`, in id order.
- **Errors:** `err:project.not_found`.
[checks: AC-PER-576.6]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-059` |
| 2 | `true` | `ok(document.summaries(State, Project))` | `REQ-PER-059` |

`document.summaries(State, Project)` is the array of the records of the result for the documents of `Project`, in id order; `checked_out` is the branch bound to the session's human actor, and `dirty` is `checked_out` head not equal to the saved head.

### qry:document.head — Head of the branch bound to the requesting actor

- **Satisfies:** REQ-PER-035
- **Gating:** REQ-PER-034, REQ-PER-035
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`. The actor is the envelope's actor (`QueryEnvelope`, rulings R2.2).
- **Result:** `{ branch: BranchId, head: RevisionId, saved: Option<RevisionId>, dirty: bool }`. Used by MCP's document precondition
  (`mcp/agent-sessions.md` §5.2).
- **Errors:** `err:document.not_found`, `err:document.not_open`.
[checks: AC-PER-576.7]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-035` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-035` |
| 3 | `true` | `ok(document.head_record(State, Actor, Document))` | `REQ-PER-035`, `AC-PER-034.3` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `Actor` is the envelope's actor. `document.head_record(State, Actor, Document)` is the record of the branch bound to `Actor` for `Document`, its head, its saved head (the `Save` head of that branch) and whether the head differs from it.

### type:HistoryQuery — Payload enum of the `history` namespace

- **Owner:** PER

One variant per `qry:history.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum HistoryQuery {
    List { document: Id<Document> },
}
```

### qry:history.list — Undo and redo entries

- **Satisfies:** REQ-PER-040
- **Gating:** REQ-PER-040
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `{ undo: [{ label, affected }], redo: [{ label, affected }], position: u32, limit: u32, non_linear: bool, branches: [BranchId] }`,
  oldest first.
- **Errors:** `err:document.not_found`, `err:document.not_open`.
[checks: AC-PER-577.1]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-040` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-040` |
| 3 | `true` | `ok(history.listing(State, Actor, Document))` | `REQ-PER-040` |

`open_document.exists(State, Document)` holds when `Document` is open in the session, and `project.is_degraded(State, Document)` holds when the project that holds it is degraded (commands-project-document.md §1, rules 1 and 2; layouts.md §5). `Actor` is the envelope's actor. `history.listing(State, Actor, Document)` is the record of the undo and redo stacks of the branch bound to `Actor` for `Document`, with `position` the number of undo entries, `limit` and `non_linear` of the cursor and `branches` the branches of the document that have a stack.

### type:RevisionQuery — Payload enum of the `revision` namespace

- **Owner:** PER

One variant per `qry:revision.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum RevisionQuery {
    Get { revision: RevisionId },
    List { document: Id<Document>, branch: BranchId, cursor: Option<RevisionId>, limit: u32 },
    Checkpoints { document: Id<Document> },
    Diff { document: Id<Document>, from: Option<RevisionId>, to: RevisionId, key: Option<DiffKey> },
}
```

### qry:revision.get — One revision

- **Satisfies:** REQ-PER-030
- **Gating:** REQ-PER-030
- **Limits:** none
- **Parameters:** `{ revision: RevisionId }`.
- **Result:** the `Revision` fields of `revisions-branches.md` §2 except `command.bytes`, which is returned as a length.
  Available only when the revision is in the `RevisionIndex`.
- **Errors:** `err:revision.not_loaded`.
[checks: AC-PER-577.3]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ revision.indexed(State, Revision)` | `err:revision.not_loaded` | `REQ-PER-030` |
| 2 | `true` | `ok(revision.view(State, Revision))` | `REQ-PER-030` |

`revision.indexed(State, Revision)` holds when `Revision` is a key of the `RevisionIndex` of the project. An id that no loaded revision or head refers to is answered `err:revision.not_loaded`: a query never reads the store (`contracts.md` §4), so it cannot tell an unknown id from a revision that is not loaded, and the code `err:revision.not_found` is not used by this query. `revision.view(State, Revision)` is the record of the fields of `revisions-branches.md` §2 with `command.bytes` replaced by its length.

### qry:revision.list — Revisions of a branch

- **Satisfies:** REQ-PER-030
- **Gating:** REQ-PER-030, REQ-PER-109
- **Limits:** limit.per_revision_list_max
- **Parameters:** `{ document: Id<Document>, branch: BranchId, cursor: Option<RevisionId>, limit: u32 }`. `limit` ≤ `limit.per_revision_list_max`. `cursor` is the last `RevisionId` of the previous page.
- **Result:** `{ items: [RevisionSummary], next: Option<RevisionId> }`, first-parent order, newest first, over the loaded
  revisions only.
- **Errors:** `err:revision.limit_invalid` (details `max`), `err:document.not_found`, `err:branch.not_found`, `err:branch.document_mismatch`, `err:branch.history_not_loaded`
  (details `missing`: the first unloaded revision of the chain).
[checks: AC-PER-577.4, AC-PER-577.5, AC-PER-577.6]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit > limit.per_revision_list_max` | `err:revision.limit_invalid` | `REQ-PER-030` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-PER-030` |
| 3 | `\+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-PER-030` |
| 4 | `\+ branch.belongs_to(State, Branch, Document)` | `err:branch.document_mismatch` | `REQ-PER-030` |
| 5 | `revision.page_reaches_unloaded(State, Branch, Cursor, Limit)` | `err:branch.history_not_loaded` | `REQ-PER-030` |
| 6 | `true` | `ok(revision.page(State, Branch, Cursor, Limit))` | `REQ-PER-030` |
[checks: PC-C3-72, PC-C3-73, AC-PER-577.8]

`revision.page_reaches_unloaded(State, Branch, Cursor, Limit)` holds when the first-parent walk from `Cursor`, or from the head of `Branch` when `Cursor` is none, reaches a revision that is not loaded before `Limit` items are collected; `revision.page(State, Branch, Cursor, Limit)` is the page of loaded revisions of that walk and the `next` cursor. The `limit` bound of 1,000 is `limit.per_revision_list_max`, refused by row 1. The walk reaches an unloaded revision, and the page is an error, when the first-parent walk meets one before the page is full (the first unloaded revision is the detail `missing`).

### qry:revision.checkpoints — Named checkpoints

- **Satisfies:** REQ-PER-061
- **Gating:** REQ-PER-061
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `[{ name, revision, message, at }]`, in name order.
- **Errors:** `err:document.not_found`.
[checks: AC-PER-578.1, AC-PER-578.2]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-PER-061` |
| 2 | `true` | `ok(checkpoint.listing(State, Document))` | `REQ-PER-061` |

`checkpoint.listing(State, Document)` is the array of the records of the checkpoint index of `Document`, in name order.

### type:BranchQuery — Payload enum of the `branch` namespace

- **Owner:** PER

One variant per `qry:branch.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum BranchQuery {
    List { document: Id<Document> },
}
```

### qry:branch.list — Branches of a document

- **Satisfies:** REQ-PER-033
- **Gating:** REQ-PER-033
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `[{ branch, name, owner, head, base, resident, bound_by_session }]`, in name order.
- **Errors:** `err:document.not_found`.
[checks: AC-PER-578.3, AC-PER-578.4]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `REQ-PER-033` |
| 2 | `true` | `ok(branch.listing(State, Document))` | `REQ-PER-033` |

`branch.listing(State, Document)` is the array of the records of the branches of `Document`, in name order.

### qry:autosave.status — Autosave state of a project

- **Satisfies:** REQ-PER-070
- **Gating:** REQ-PER-070
- **Limits:** none
- **Parameters:** `{ project: Id<Project> }`.
- **Result:** `{ enabled, interval_ms, last_autosave_at, last_save_at, pending_changes: bool, recovery_pending: bool }`.
- **Errors:** `err:project.not_found`.
[checks: AC-PER-578.5, AC-PER-578.6]

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `REQ-PER-070` |
| 2 | `true` | `ok(autosave.status_record(State, Project))` | `REQ-PER-070` |

`autosave.status_record(State, Project)` is the record of the `AutosaveState` of `Project` (autosave-recovery.md §2) with `pending_changes` equal to its `pending` and `recovery_pending` equal to its `recovery_pending`.

Diff queries (`qry:revision.diff`) are specified in `diff-merge.md` §1; the render comparison is the command
`revision.compare` of §2.

## 6. Requirements

### REQ-PER-061 — Checkpoints are immutable names for revisions

- **Statement:** A named checkpoint refers to one revision, never moves, and is unique by name within its document; a checkpoint name never changes a head.
- **Priority:** must

#### AC-PER-061.1 — Uniqueness and stability

- **Criterion:** For 10,000 generated checkpoint, delete and commit sequences, names are unique per document after every step, a checkpoint's revision never changes, and no head changes because of a checkpoint command, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, checkpoint_sequence,
        all(St, checkpoint_step,
            holds(array.any(run_steps(R), Same(St)))
            => (holds(names_unique_per_document(after(St)))
                & holds(array.all(checkpoint_names(before(St)), N => (\+ has_checkpoint(after(St), N)) or checkpoint_revision(after(St), N) == checkpoint_revision(before(St), N)))
                & (holds(is_checkpoint_command(St)) => holds(heads(after(St)) == heads(before(St))))))).
evidence := sampled(gen.CheckpointSequence, 10000).
```

### REQ-PER-111 — Checkpoint names survive reopen exactly as deleted or created

- **Statement:** The name index of a store after a scan is the result of applying its `Named` and `NamedDeleted` records in order; a deleted name stays deleted after reopen, and a name is never restored by a scan.
- **Priority:** must

#### AC-PER-111.1 — Name index after reopen

- **Criterion:** For 2,000 generated sequences of checkpoint and checkpoint-delete commands with a reopen after each step, the names reported after reopen equal the names of the model, and a deleted name never reappears, in 100% of steps.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(2000, checkpoint_and_delete_sequence)].
forward := [apply_commands_with_reopen_after_each_step()].
backward := [reported_names_after_reopen()].
expect := [reported_names_after_reopen == model_names(), array.len(reappeared_deleted_names()) == 0].
samples := 2000.
```

### REQ-PER-062 — Clean three-way merge produces one merge revision

- **Statement:** A merge with no conflicts creates exactly one `Merge` revision on the target whose parents are the target head and the source head, and whose project state equals the merged state of `diff-merge.md` §5.
- **Priority:** must

#### AC-PER-062.1 — Merge revision

- **Criterion:** For 2,000 generated branch pairs without conflicts, the result has two parents in the stated order, a `root` equal to the merged state's `ProjectRoot` hash, `moved` equal to the target alone, and exactly one new revision, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, merge_clean_branch_pair,
        holds(cmd:branch.merge(P) == Ok()
            and parents(merge_revision(P)) == [target_head(P), source_head(P)]
            and root(merge_revision(P)) == project_root_hash(merged_state(P))
            and moved(merge_revision(P)) == [target(P)]
            and array.len(new_revisions(P)) == 1)).
evidence := sampled(gen.MergeCleanBranchPair, 2000).
```

### REQ-PER-063 — Conflicts are reported and never resolved silently

- **Statement:** A merge with at least one conflict changes no head and creates no revision; the response lists every conflict with its key and path.
- **Priority:** must

#### AC-PER-063.1 — No silent resolution

- **Criterion:** For 2,000 generated branch pairs with conflicts, the merge returns `err:branch.merge_conflict` listing exactly the conflicts computed by `diff-merge.md` §3, and the heads are unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, merge_conflicting_branch_pair,
        holds(cmd:branch.merge(P) == Err("branch.merge_conflict")
            and conflicts_listed(P) == merge_conflicts(P)
            and heads_after_merge(P) == heads_before_merge(P))).
evidence := sampled(gen.MergeConflictingBranchPair, 2000).
```

### REQ-PER-560 — Undo limit bounds
- **Statement:** The undo limit that `history.configure` accepts lies between `limit.per_undo_limit_min` and `limit.per_undo_limit_max` entries, and a limit below the minimum is refused.
- **Priority:** must

#### AC-PER-560.1 — Lower bound of the undo limit
- **Criterion:** The minimum undo limit is 1 entry, and for 1,000 generated `history.configure` cases with an open document, a limit below `limit.per_undo_limit_min` is refused with `err:history.limit_invalid`. Fails when the minimum is not 1 or such a case is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_undo_limit_min == 1)
    & all(C, history_configure_case,
        holds(history_configure_gates_pass(C) and limit(C) < limit.per_undo_limit_min)
        => holds(cmd:history.configure(C) == Err("history.limit_invalid"))).
evidence := [concrete, sampled(gen.HistoryConfigureCase, 1000)].
```

#### AC-PER-560.2 — Upper bound of the undo limit
- **Criterion:** The maximum undo limit is 1000 entries, and for 1,000 generated `history.configure` cases with an open document, a limit above `limit.per_undo_limit_max` is refused with `err:history.limit_invalid`. Fails when the maximum is not 1000 or such a case is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_undo_limit_max == 1000)
    & all(C, history_configure_case,
        holds(history_configure_gates_pass(C) and limit(C) > limit.per_undo_limit_max)
        => holds(cmd:history.configure(C) == Err("history.limit_invalid"))).
evidence := [concrete, sampled(gen.HistoryConfigureCase, 1000)].
```

### REQ-PER-561 — Checkpoint name, message and text bounds
- **Statement:** A checkpoint name is at most `limit.per_checkpoint_name_max` bytes, a revision message is at most `limit.per_revision_message_bytes_max` bytes, and a checkpoint name is validated as text and never becomes a path.
- **Priority:** must

#### AC-PER-561.1 — Checkpoint name length
- **Criterion:** The checkpoint name limit is 64 bytes, and for 1,000 generated `revision.checkpoint` cases whose name is longer than 64 bytes, the command is refused with `err:revision.checkpoint_name_invalid`. Fails when the limit is not 64 or a longer name is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_checkpoint_name_max == 64)
    & all(C, checkpoint_name_case,
        holds(checkpoint_gates_pass(C) and str.byte_len(name(C)) > limit.per_checkpoint_name_max)
        => holds(cmd:revision.checkpoint(C) == Err("revision.checkpoint_name_invalid"))).
evidence := [concrete, sampled(gen.CheckpointNameCase, 1000)].
```

#### AC-PER-561.2 — Revision message length
- **Criterion:** The revision message limit is 256 bytes, and for 1,000 generated `revision.checkpoint` cases with a valid, unused name whose message is longer than 256 bytes, the command is refused with `err:revision.message_too_long`. Fails when the limit is not 256 or such a message is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_revision_message_bytes_max == 256)
    & all(C, checkpoint_create_case,
        holds(checkpoint_gates_pass(C) and str.byte_len(message(C)) > limit.per_revision_message_bytes_max)
        => holds(cmd:revision.checkpoint(C) == Err("revision.message_too_long"))).
evidence := [concrete, sampled(gen.CheckpointCreateCase, 1000)].
```

#### AC-PER-561.3 — Checkpoint name is text, never a path
- **Criterion:** Every checkpoint name is validated as text and no checkpoint name is converted to a filesystem path. Fails when a name passes without text validation or any conversion yields a path.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(N, checkpoint_name,
        holds(checkpoint.validated_as_text(N) and checkpoint.as_path(N) == None())).
evidence := static("checkpoint name validation and every conversion of CheckpointName in the revision.checkpoint implementation").
```

### REQ-PER-562 — Revision command, loaded revision and walk bounds
- **Statement:** A revert command is at most `limit.per_revision_command_max` bytes, at most `limit.per_loaded_revisions_max` revisions are loaded, and a history walk longer than `limit.per_dag_walk_max` revisions is refused.
- **Priority:** must

#### AC-PER-562.1 — Revision command size
- **Criterion:** The revision command limit is 16777216 bytes (16 MiB), and for 1,000 generated `revision.revert` cases whose command is larger than that limit, the command is refused with `err:revision.command_too_large`. Fails when the limit is not 16777216 or such a command is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_revision_command_max == 16777216)
    & all(C, revision_revert_case,
        holds(revert_value_gates_pass(C) and command_bytes(C) > limit.per_revision_command_max)
        => holds(cmd:revision.revert(C) == Err("revision.command_too_large"))).
evidence := [concrete, sampled(gen.RevisionRevertCase, 1000)].
```

#### AC-PER-562.2 — Loaded revisions
- **Criterion:** The loaded revision limit is 4096 revisions, and for 1,000 generated `revision.load` cases that would add a revision to a project already holding 4096 loaded revisions, the load is refused with `err:revision.limit_exceeded`. Fails when the limit is not 4096 or such a load is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_loaded_revisions_max == 4096)
    & all(C, revision_load_case,
        holds(revision_load_gates_pass(C) and revision.loaded_count(state(C)) >= limit.per_loaded_revisions_max and (\+ revision.indexed(state(C), revision(C))))
        => holds(cmd:revision.load(C) == Err("revision.limit_exceeded"))).
evidence := [concrete, sampled(gen.RevisionLoadCase, 1000)].
```

#### AC-PER-562.3 — DAG walk bound
- **Criterion:** The DAG walk limit is 4096 revisions, and for 1,000 generated `revision.revert` cases whose first-parent walk exceeds that limit, the command is refused with `err:branch.history_too_deep`. Fails when the limit is not 4096 or such a walk is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_dag_walk_max == 4096)
    & all(C, revision_revert_case,
        holds(revert_gates_pass(C) and revision.walk(state(C), branch(C), revision(C), limit.per_dag_walk_max) == walk.too_deep)
        => holds(cmd:revision.revert(C) == Err("branch.history_too_deep"))).
evidence := [concrete, sampled(gen.RevisionRevertCase, 1000)].
```

### REQ-PER-563 — Resident and per-document branch bounds
- **Statement:** At most `limit.per_resident_branches_max` branches are resident, at most `limit.per_branches_per_document_max` branches are created per document and at most `limit.per_branches_per_project_max` per project.
- **Priority:** must

#### AC-PER-563.1 — Resident branches
- **Criterion:** The resident branch limit is 64, and for 1,000 generated `branch.load` cases that would make a 65th branch resident, the load is refused with `err:branch.limit_exceeded`. Fails when the limit is not 64 or such a load is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_resident_branches_max == 64)
    & all(C, branch_load_case,
        holds(branch_load_gates_pass(C) and branch.resident_count(state(C), document(C)) >= limit.per_resident_branches_max and (\+ branch.is_resident(state(C), document(C), branch(C))))
        => holds(cmd:branch.load(C) == Err("branch.limit_exceeded"))).
evidence := [concrete, sampled(gen.BranchLoadCase, 1000)].
```

#### AC-PER-563.2 — Branches per document
- **Criterion:** The branches-per-document limit is 256, and for 1,000 generated `branch.create` cases on a document already holding 256 branches, the command is refused with `err:branch.limit_exceeded`. Fails when the limit is not 256 or such a create is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_branches_per_document_max == 256)
    & all(C, branch_create_case,
        holds(branch_create_gates_pass(C) and branch.count_document(state(C), document(C)) >= limit.per_branches_per_document_max)
        => holds(cmd:branch.create(C) == Err("branch.limit_exceeded"))).
evidence := [concrete, sampled(gen.BranchCreateCase, 1000)].
```

#### AC-PER-563.3 — Branches per project
- **Criterion:** The branches-per-project limit is 8192, and for 1,000 generated `branch.create` cases on a project already holding 8192 branches, the command is refused with `err:branch.limit_exceeded`. Fails when the limit is not 8192 or such a create is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_branches_per_project_max == 8192)
    & all(C, branch_create_case,
        holds(branch_create_gates_pass(C) and branch.count_project(state(C)) >= limit.per_branches_per_project_max)
        => holds(cmd:branch.create(C) == Err("branch.limit_exceeded"))).
evidence := [concrete, sampled(gen.BranchCreateCase, 1000)].
```

### REQ-PER-564 — A checkpoint records an object and a name
- **Statement:** Naming the checked-out head as a checkpoint appends a `Checkpoint` object and a `Named` record to the store and indexes the name.
- **Priority:** must

#### AC-PER-564.1 — Checkpoint append and index
- **Criterion:** With a document open and a branch checked out, naming a checkpoint appends one `Checkpoint` object and one `Checkpoint(Named { document, name, named })` record, and the name is in the checkpoint index of the document. Fails when either record is missing, a record is appended with a different name, or the name is not indexed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), checked_out_head("doc", "main")].
do := [checkpoint("doc", "release-1")].
expect := [appended_checkpoint_objects == 1, appended_named_records == [named_record("doc", "release-1")], checkpoint_index_has("doc", "release-1") == true].
```

### REQ-PER-565 — Revert restores the head before the revision
- **Statement:** An agent actor may revert only a branch it owns, a successful revert returns a new `Revert` revision, and undoing a revert restores the head from before it.
- **Priority:** must

#### AC-PER-565.1 — Agent branch ownership on revert
- **Criterion:** With an agent session owning `own-branch` and not owning `other-branch`, a `revision.revert` naming `own-branch` succeeds and one naming `other-branch` returns `err:branch.checked_out_by_agent`. Fails when the owned branch is refused or the other branch is accepted.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [agent_session_owns("own-branch"), document_open("doc")].
do := [revert("doc", "own-branch", "rev-2"), revert("doc", "other-branch", "rev-2")].
expect := [is_ok(result(1)), result(2) == Err("branch.checked_out_by_agent")].
```

#### AC-PER-565.2 — Revert result
- **Criterion:** A `revision.revert` that succeeds returns `{ revision: RevisionId }` naming a new revision of kind `Revert`. Fails when the returned revision is not new or its kind is not `Revert`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), checked_out_head("doc", "main")].
do := [revert("doc", "main", "rev-2")].
expect := [kind_of(field(result(1), "revision")) == Revert(), field(result(1), "revision") \== "rev-2"].
```

#### AC-PER-565.3 — Revert refusal codes
- **Criterion:** For generated `revision.revert` cases, the listed refusal codes are returned for their conditions: `err:document.not_found`, `err:document.not_open`, `err:branch.not_resident`, `err:branch.document_mismatch`, `err:branch.checked_out_by_agent`, `err:revision.not_found`, `err:revision.not_head`, `err:revision.not_loaded`, `err:branch.history_not_loaded`, `err:branch.history_too_deep`, `err:project.degraded` and `err:revision.command_too_large`. Fails when a listed code is returned for another condition or a condition returns none of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, revision_revert_case,
        holds((\+ document_exists(state(C), document(C)))
              => cmd:revision.revert(state(C), actor(C), payload(C)) == Err("document.not_found")))
    & all(C, revision_revert_case,
        holds(document_exists(state(C), document(C)) and (\+ open_document.exists(state(C), document(C)))
              => cmd:revision.revert(state(C), actor(C), payload(C)) == Err("document.not_open"))).
evidence := [sampled(gen.RevisionRevertCase, 1000), sampled(gen.RevisionRevertCase, 1000)].
```

#### AC-PER-565.4 — Undo of a revert
- **Criterion:** After a successful `revision.revert`, undo restores the head that the branch had before the revert. Fails when the head after undo differs from the head before the revert.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), checked_out_head("doc", "main")].
do := [head_before("doc", "main"), revert("doc", "main", "rev-2"), undo("doc")].
expect := [head_after_undo("doc", "main") == head_before("doc", "main")].
```

### REQ-PER-566 — Revision compare runs as a job
- **Statement:** `revision.compare` compares the pixels of two revisions as a job, the empty document serves as the base when `from` is none, a failed render or an oversized diff finishes the job as failed, and no synchronous refusal is made for the region count.
- **Priority:** must

#### AC-PER-566.1 — Compare from the empty document
- **Criterion:** A `revision.compare` with `from` set to none compares the target revision against the empty document. Fails when the comparison base is anything other than the empty document.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), revision_loaded("doc", "rev-3")].
do := [compare("doc", None(), "rev-3", 0)].
expect := [comparison_base(job(1)) == empty_document()].
```

#### AC-PER-566.2 — Compare is a job
- **Criterion:** A `revision.compare` runs as one job and its result is announced by `evt:revision.compared`. Fails when no job is started, the command returns a value other than `()`, or the event is not announced.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), revisions_loaded("doc", ["rev-2", "rev-3"])].
do := [compare("doc", "rev-2", "rev-3", 0), await_job(1)].
expect := [jobs_started == 1, is_ok(result(1)), announced_events == ["evt:revision.compared"]].
```

#### AC-PER-566.3 — Render failure finishes the job failed
- **Criterion:** When the render of a revision fails, the compare job finishes `Failed` with `err:revision.render_failed`. Fails when the job finishes with any other outcome.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), revisions_loaded("doc", ["rev-2", "rev-3"]), fixture("revision-render-fails")].
do := [compare("doc", "rev-2", "rev-3", 0), await_job(1)].
expect := [result(2) == JobFailed("revision.render_failed")].
```

#### AC-PER-566.4 — No synchronous refusal for region count
- **Criterion:** A `revision.compare` whose diff has more regions than `DIFF_REGIONS_MAX` is accepted synchronously and its job finishes `Failed` with `err:revision.diff_too_large`. Fails when the command returns `err:revision.diff_too_large` synchronously or the job does not finish with that code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), revisions_loaded("doc", ["rev-2", "rev-3"]), fixture("diff-over-regions-max")].
do := [compare("doc", "rev-2", "rev-3", 0), await_job(1)].
expect := [is_ok(result(1)), result(2) == JobFailed("revision.diff_too_large")].
```

### REQ-PER-567 — Branch creation
- **Statement:** A `branch.create` without `from` starts at the head of the actor's bound branch, a successful create makes the new branch resident with its head at `from`, and the refusal codes of `branch.create` are returned for their conditions.
- **Priority:** must

#### AC-PER-567.1 — Default start revision
- **Criterion:** A `branch.create` whose `from` is omitted starts the new branch at the head of the branch bound to the actor. Fails when the new head differs from the bound branch head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), checked_out_head("doc", "main")].
do := [create_branch("doc", "feature", None())].
expect := [branch_head("doc", "feature") == branch_head("doc", "main")].
```

#### AC-PER-567.2 — Successful create
- **Criterion:** A successful `branch.create` returns `{ branch: BranchId }`, the new branch is resident, and its head is `from`. Fails when the branch is not resident or its head differs from `from`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), revision_loaded("doc", "rev-2")].
do := [create_branch("doc", "feature", "rev-2")].
expect := [branch_resident("doc", "feature") == true, branch_head("doc", "feature") == "rev-2", is_ok(result(1))].
```

#### AC-PER-567.3 — Branch create refusal codes
- **Criterion:** For generated `branch.create` cases, the listed refusal codes are returned for their conditions: `err:document.not_found`, `err:document.not_open`, `err:project.degraded`, `err:branch.name_invalid`, `err:branch.name_exists`, `err:branch.reserved_name`, `err:branch.limit_exceeded`, `err:revision.not_found`, `err:branch.document_mismatch`, `err:branch.not_resident` and `err:validate.id_exhausted`. Fails when a listed code is returned for another condition or a condition returns none of them.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_create_case,
        holds((\+ document_exists(state(C), document(C)))
              => cmd:branch.create(state(C), actor(C), payload(C)) == Err("document.not_found")))
    & all(C, branch_create_case,
        holds(document_exists(state(C), document(C)) and (\+ open_document.exists(state(C), document(C)))
              => cmd:branch.create(state(C), actor(C), payload(C)) == Err("document.not_open"))).
evidence := [sampled(gen.BranchCreateCase, 1000), sampled(gen.BranchCreateCase, 1000)].
```

### REQ-PER-568 — Checkout binds the actor and keeps undo stacks
- **Statement:** `branch.checkout` binds the envelope's actor to a branch, keeps the undo stacks of all branches, and records a revision made by an actor on the branch bound to that actor.
- **Priority:** must

#### AC-PER-568.1 — Checkout binding
- **Criterion:** A successful `branch.checkout` sets the binding of the envelope's actor for the document to the named branch. Fails when the binding after checkout is not that branch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_exists("doc", "feature")].
do := [checkout("doc", "feature")].
expect := [binding("actor-a", "doc") == "feature"].
```

#### AC-PER-568.2 — Checkout keeps undo stacks
- **Criterion:** A `branch.checkout` keeps the undo stacks of all branches unchanged. Fails when the undo entries of any branch differ before and after the checkout.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), edits_recorded("doc", "main", 3)].
do := [checkout("doc", "feature"), checkout("doc", "main")].
expect := [undo_entries("doc", "main") == 3, undo_entries("doc", "feature") == undo_entries_before("doc", "feature")].
```

#### AC-PER-568.3 — Attribution of an actor's revision
- **Criterion:** A revision made by a command whose envelope names an actor is recorded on the branch bound to that actor for the document. Fails when the head of that bound branch does not advance and another branch's head advances.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_bound("doc", "feature", "actor-a")].
do := [command_as("actor-a", "doc", edit("doc"))].
expect := [branch_head("doc", "feature") == revision_made, branch_head("doc", "main") == head_before("doc", "main")].
```

### REQ-PER-569 — Branch load and history load complete by event
- **Statement:** `branch.load` and `branch.load_history` complete with their completion events after the store steps, and their refusal codes are returned for their conditions.
- **Priority:** must

#### AC-PER-569.1 — Branch load completion
- **Criterion:** A `branch.load` completes with `evt:branch.loaded` after its three `Load` steps have stored the document value. Fails when the completion event is announced before the store holds the document value or is not announced.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_not_resident("doc", "feature")].
do := [load_branch("doc", "feature"), await_completion(1)].
expect := [completion_event(1) == "evt:branch.loaded", document_value_stored("doc", "feature") == true].
```

#### AC-PER-569.2 — Branch load refusal codes
- **Criterion:** For 1,000 generated `branch.load` cases, a branch that does not exist is refused with `err:branch.not_found`, a resident-cap refusal with `err:branch.limit_exceeded`, and a project that is opening with `err:project.opening`. Fails when any of the three conditions returns another result.
- **Verification:** property
- **Class:** exact


```formal
statement := all(C, branch_load_case,
        (holds((\+ branch.exists(state(C), branch(C)))) => holds(cmd:branch.load(C) == Err("branch.not_found")))
        & (holds(branch.exists(state(C), branch(C))
                 and branch.resident_count(state(C), document(C)) >= limit.per_resident_branches_max
                 and (\+ branch.is_resident(state(C), document(C), branch(C))))
           => holds(cmd:branch.load(C) == Err("branch.limit_exceeded")))
        & (holds(branch.exists(state(C), branch(C))
                 and (branch.resident_count(state(C), document(C)) < limit.per_resident_branches_max or branch.is_resident(state(C), document(C), branch(C)))
                 and document.project_opening(state(C), document(C)))
           => holds(cmd:branch.load(C) == Err("project.opening")))).
evidence := sampled(gen.BranchLoadCase, 1000).
```

#### AC-PER-569.3 — Asynchronous load errors
- **Criterion:** When an object is missing or corrupt during a branch load, the completion event carries `err:store.object_missing` or `err:store.corrupt`. Fails when the completion event carries neither code or carries a code when the store is intact.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), fixture("store-object-missing")].
do := [load_branch("doc", "feature"), await_completion(1)].
expect := [completion_error(1) == "err:store.object_missing"].
```

#### AC-PER-569.4 — History load completion
- **Criterion:** A `branch.load_history` completes with `evt:history.loaded` after the `LoadHistory` rounds have stored the ancestry up to `depth` revisions. Fails when the event is announced before the ancestry is stored or is not announced.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_exists("doc", "feature")].
do := [load_history("doc", "feature", 16), await_completion(1)].
expect := [completion_event(1) == "evt:history.loaded", ancestry_stored("doc", "feature", 16) == true].
```

#### AC-PER-569.5 — History load refusal codes
- **Criterion:** For 1,000 generated `branch.load_history` cases, a depth above `limit.per_dag_walk_max` is refused with `err:branch.depth_too_large`, a branch that does not exist with `err:branch.not_found`, and a load that would exceed `limit.per_loaded_revisions_max` with `err:revision.limit_exceeded`. Fails when any of the three conditions returns another result.
- **Verification:** property
- **Class:** exact


```formal
statement := all(C, branch_load_history_case,
        (holds(depth(C) > limit.per_dag_walk_max) => holds(cmd:branch.load_history(C) == Err("branch.depth_too_large")))
        & (holds(depth(C) =< limit.per_dag_walk_max and (\+ branch.exists(state(C), branch(C))))
           => holds(cmd:branch.load_history(C) == Err("branch.not_found")))
        & (holds(depth(C) =< limit.per_dag_walk_max and branch.exists(state(C), branch(C))
                 and revision.loaded_count(state(C)) >= limit.per_loaded_revisions_max
                 and (\+ branch.history_indexed(state(C), document(C), branch(C), depth(C))))
           => holds(cmd:branch.load_history(C) == Err("revision.limit_exceeded")))).
evidence := sampled(gen.BranchLoadHistoryCase, 1000).
```

### REQ-PER-570 — Unload keeps the head
- **Statement:** `branch.unload` removes a branch's value from the resident set and keeps its head, and it refuses a branch that is in use.
- **Priority:** must

#### AC-PER-570.1 — Unload keeps the head
- **Criterion:** A `branch.unload` removes the value of the branch from `resident` and keeps its head. Fails when the branch is still resident afterwards or its head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_resident("doc", "feature")].
do := [head_before("doc", "feature"), unload_branch("doc", "feature")].
expect := [branch_resident("doc", "feature") == false, branch_head("doc", "feature") == head_before("doc", "feature")].
```

#### AC-PER-570.2 — Unload of an in-use branch
- **Criterion:** A `branch.unload` of a branch that is in use returns `err:branch.in_use`. Fails when such an unload succeeds.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_unload_case,
        holds(branch.exists(state(C), branch(C)) and branch.in_use(state(C), branch(C)))
        => holds(cmd:branch.unload(C) == Err("branch.in_use"))).
evidence := sampled(gen.BranchUnloadCase, 1000).
```

### REQ-PER-571 — Fast-forward moves the target head and is undone as a promotion
- **Statement:** A successful `branch.fast_forward` moves the target head to the source head, and its undo is a `Promote` move with an undo entry and no revision.
- **Priority:** must

#### AC-PER-571.1 — Fast-forward moves the target head
- **Criterion:** For 1,000 generated `branch.fast_forward` cases that pass every gate of the decision table, the head of the target becomes the head of the source. Fails when any such case leaves the target head unchanged or sets it to another revision.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_fast_forward_case,
        holds(fast_forward_gates_pass(C))
        => holds(branch.head(next_state(C), target(C)) == branch.head(state(C), source(C)))).
evidence := sampled(gen.BranchFastForwardCase, 1000).
```

#### AC-PER-571.2 — Undo of a fast-forward
- **Criterion:** After a `branch.fast_forward`, undo moves the target head back, adds an undo entry and creates no revision. Fails when the target head is not restored, no undo entry exists, or the revision count changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_ahead("doc", "feature", "main")].
do := [head_before("doc", "main"), fast_forward("doc", "feature", "main"), undo("doc")].
expect := [branch_head("doc", "main") == head_before("doc", "main"), undo_promote_entries("doc") == 1, revision_count_after_undo == revision_count_before].
```

### REQ-PER-572 — Merge refuses diverged registries
- **Statement:** `branch.merge` refuses source and target whose registries differ with `err:branch.scope_diverged`.
- **Priority:** must

#### AC-PER-572.1 — Diverged registries
- **Criterion:** For 1,000 generated `branch.merge` cases that pass the gates before the registry check, a pair whose registries differ is refused with `err:branch.scope_diverged`. Fails when such a pair is merged or refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_merge_case,
        holds(merge_gates_pass(C) and branch.registry_differs(state(C), source(C), target(C)))
        => holds(cmd:branch.merge(C) == Err("branch.scope_diverged"))).
evidence := sampled(gen.BranchMergeCase, 1000).
```

### REQ-PER-573 — Branch deletion
- **Statement:** `branch.delete` refuses `main` and `project` with `err:branch.default_protected`, refuses a branch in use with `err:branch.in_use`, and leaves the revisions of a deleted branch in the store.
- **Priority:** must

#### AC-PER-573.1 — Default branches are protected
- **Criterion:** For 1,000 generated `branch.delete` cases that pass the existence, document, degraded and in-use gates, deleting `main` or `project` is refused with `err:branch.default_protected`. Fails when such a delete succeeds or is refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_delete_case,
        holds(delete_gates_pass(C) and branch.is_default(state(C), branch(C)))
        => holds(cmd:branch.delete(C) == Err("branch.default_protected"))).
evidence := sampled(gen.BranchDeleteCase, 1000).
```

#### AC-PER-573.2 — Revisions stay after delete
- **Criterion:** After a `branch.delete`, the revisions of the deleted branch remain in the store until compaction. Fails when a revision of the deleted branch is removed from the store before compaction.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_with_revisions("doc", "feature", 4)].
do := [delete_branch("doc", "feature")].
expect := [revisions_in_store("doc", "feature") == 4].
```

#### AC-PER-573.3 — Deleting an in-use branch
- **Criterion:** For 1,000 generated `branch.delete` cases, deleting a branch that does not exist returns `err:branch.not_found`, a branch that belongs to another document returns `err:branch.document_mismatch`, a branch of a degraded project returns `err:project.degraded`, each for a case that meets its condition and none of the earlier ones, and deleting a branch that is in use, in a case that passes the existence, document and degraded gates, returns `err:branch.in_use`. Fails when such a delete succeeds or is refused with another code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_delete_case,
        (holds((\+ branch.exists(state(C), branch(C))))
            => holds(cmd:branch.delete(C) == Err("branch.not_found")))
        & (holds(branch.exists(state(C), branch(C)) and (\+ branch.belongs_to(state(C), branch(C), document(C))))
            => holds(cmd:branch.delete(C) == Err("branch.document_mismatch")))
        & (holds(branch.exists(state(C), branch(C)) and branch.belongs_to(state(C), branch(C), document(C))
                 and project.is_degraded(state(C), document(C)))
            => holds(cmd:branch.delete(C) == Err("project.degraded")))
        & (holds(delete_gates_before_in_use_pass(C) and branch.in_use(state(C), branch(C)))
            => holds(cmd:branch.delete(C) == Err("branch.in_use")))).
evidence := sampled(gen.BranchDeleteCase, 1000).
```

### REQ-PER-574 — Autosave configuration and the host timer
- **Statement:** `autosave.configure` re-arms the autosave timer of every open project, the host issues `autosave.run` when the timer fires, and `autosave.run` is refused to the CLI actor and for missing, closed or degraded projects.
- **Priority:** must

#### AC-PER-574.1 — Configure re-arms the timer
- **Criterion:** A successful `autosave.configure` re-arms the timer `autosave.<project>` for every open project at the configured interval. Fails when any open project's timer is not re-armed or is armed at another interval.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1", "p2"])].
do := [configure_autosave(true, 60000)].
expect := [timer("autosave.p1") == 60000, timer("autosave.p2") == 60000].
```

#### AC-PER-574.2 — Host issues run on timer
- **Criterion:** When the host observes `DomainEvent::TimerFired` for `autosave.<project>`, the host issues `autosave.run` for that project. Fails when no `autosave.run` is issued for the project or one is issued for another project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1"]), autosave_enabled("p1")].
do := [timer_fired("autosave.p1")].
expect := [host_issued("autosave.run", "p1") == 1].
```

#### AC-PER-574.3 — Autosave run refusal codes
- **Criterion:** For 1,000 generated `autosave.run` cases, a project that does not exist is refused with `err:project.not_found`, a project that exists but is not open with `err:validate.project_not_open`, and an open degraded project with `err:project.degraded`. Fails when any of the three cases returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, autosave_run_case,
        (holds((\+ project.exists(state(C), project(C)))) => holds(cmd:autosave.run(C) == Err("project.not_found")))
        & (holds(project.exists(state(C), project(C)) and (\+ project.open.exists(state(C), project(C))))
           => holds(cmd:autosave.run(C) == Err("validate.project_not_open")))
        & (holds(project.exists(state(C), project(C)) and project.open.exists(state(C), project(C))
                 and project.is_degraded(state(C), project(C)))
           => holds(cmd:autosave.run(C) == Err("project.degraded")))).
evidence := sampled(gen.AutosaveRunCase, 1000).
```

#### AC-PER-574.4 — CLI autosave run is refused before the store
- **Criterion:** An `autosave run` issued by the `cli` actor is refused with `err:permission.denied` before the store is touched. Fails when the command reads or writes the store, or returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1"]), actor("cli")].
do := [autosave_run("p1")].
expect := [result(1) == Err("permission.denied"), store_touches == 0].
```

#### AC-PER-574.5 — CLI durable pass writes the autosave checkpoint
- **Criterion:** A durable pass requested from the CLI through `autosave flush` writes the same `Autosave` checkpoint as `autosave.run` writes. Fails when the checkpoint kind written differs from `Autosave`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1"]), actor("cli"), unsaved_change("p1")].
do := [autosave_flush("p1")].
expect := [checkpoint_kind_written("p1") == "Autosave", checkpoint_written_with_sync("p1") == true].
```

### REQ-PER-575 — Autosave flush
- **Statement:** `autosave.flush` writes an `Autosave` checkpoint with a `Sync`, leaves the saved heads unchanged, is refused for missing, closed or degraded projects, and does the same as `autosave.run` regardless of pending changes.
- **Priority:** must

#### AC-PER-575.1 — Flush writes the checkpoint
- **Criterion:** A successful `autosave.flush` writes an `Autosave` checkpoint with a `Sync` and does not change the saved heads. Fails when no such checkpoint is written or a saved head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1"]), unsaved_change("p1")].
do := [saved_heads_before("p1"), autosave_flush("p1")].
expect := [checkpoint_kind_written("p1") == "Autosave", checkpoint_written_with_sync("p1") == true, saved_heads_after("p1") == saved_heads_before("p1")].
```

#### AC-PER-575.2 — Flush refusal codes
- **Criterion:** For 1,000 generated `autosave.flush` cases, a project that does not exist is refused with `err:project.not_found`, a project that exists but is not open with `err:validate.project_not_open`, and an open degraded project with `err:project.degraded`. Fails when any of the three cases returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, autosave_flush_case,
        (holds((\+ project.exists(state(C), project(C)))) => holds(cmd:autosave.flush(C) == Err("project.not_found")))
        & (holds(project.exists(state(C), project(C)) and (\+ project.open.exists(state(C), project(C))))
           => holds(cmd:autosave.flush(C) == Err("validate.project_not_open")))
        & (holds(project.exists(state(C), project(C)) and project.open.exists(state(C), project(C))
                 and project.is_degraded(state(C), project(C)))
           => holds(cmd:autosave.flush(C) == Err("project.degraded")))).
evidence := sampled(gen.AutosaveFlushCase, 1000).
```

#### AC-PER-575.3 — Flush ignores pending changes
- **Criterion:** `autosave.flush` writes its checkpoint whether or not changes are pending, and the saved heads are unchanged. Fails when a flush with no pending change writes nothing or a saved head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1"]), no_pending_changes("p1")].
do := [autosave_flush("p1")].
expect := [checkpoint_kind_written("p1") == "Autosave", saved_heads_after("p1") == saved_heads_before("p1")].
```

### REQ-PER-576 — Project and document queries
- **Statement:** Queries answer on closed projects that are listed in `projects`, read only the state and the persistence session, list projects and documents in id order, and refuse unknown projects and documents with their not-found codes.
- **Priority:** must

#### AC-PER-576.1 — Query on a closed project
- **Criterion:** A query naming a closed project that is listed in `projects` is answered with a value. Fails when such a query is refused or answered with an error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_listed_closed("p1")].
do := [query("project.get", "p1")].
expect := [is_ok(result(1))].
```

#### AC-PER-576.2 — Queries never read the store
- **Criterion:** Every `qry:` query reads only the application state and the persistence session and never reads the store. Fails when a query path reads the store.
- **Verification:** static-analysis
- **Class:** exact

```formal
statement := all(Q, query_case, holds(store_reads_of(Q) == 0)).
evidence := static("the call graph of every qry: function of commands-history-revision-branch.md section 5, against contracts.md section 4").
```

#### AC-PER-576.3 — Project list order
- **Criterion:** `qry:project.list` returns one record per project in id order, with `open` true for the projects open in the session. Fails when the records are not in id order or an open project reports `open` false.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects(["p3", "p1", "p2"]), projects_open(["p2"])].
do := [query("project.list")].
expect := [ids(result(1)) == ["p1", "p2", "p3"], open_flag(result(1), "p2") == true].
```

#### AC-PER-576.4 — Project record with counts
- **Criterion:** `qry:project.get` returns the record of `project.list` plus the counts of branches and documents of the project. Fails when a count differs from the number of branches or documents of the project.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_documents("p1", 2), branches_of("p1", 3)].
do := [query("project.get", "p1")].
expect := [field(result(1), "branches") == 3, field(result(1), "documents") == 2].
```

#### AC-PER-576.5 — Unknown project
- **Criterion:** `qry:project.get` for a project that does not exist returns `err:project.not_found`. Fails when it returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_get_case,
        holds((\+ project.exists(state(C), project(C)))) => holds(qry:project.get(C) == Err("project.not_found"))).
evidence := sampled(gen.ProjectGetCase, 1000).
```

#### AC-PER-576.6 — Document list order
- **Criterion:** `qry:document.list` returns one record per document of the project in id order. Fails when the records are not in id order.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [documents_of("p1", ["d3", "d1", "d2"])].
do := [query("document.list", "p1")].
expect := [ids(result(1)) == ["d1", "d2", "d3"]].
```

#### AC-PER-576.7 — Document head record
- **Criterion:** `qry:document.head` returns the branch bound to the requesting actor, its head, its saved head and whether it is dirty. Fails when the returned branch is not the bound one or `dirty` differs from head not equal to saved head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), checked_out_head("doc", "main"), unsaved_change("doc")].
do := [query("document.head", "doc")].
expect := [field(result(1), "branch") == "main", field(result(1), "dirty") == true].
```

#### AC-PER-576.8 — Document head refusal codes
- **Criterion:** For a `qry:document.head` on a document that is unknown or not open, the listed codes `err:document.not_found` and `err:document.not_open` are returned for their conditions. Fails when a condition returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_head_case,
        holds((\+ document_exists(state(C), document(C)))
              => qry:document.head(state(C), actor(C), payload(C)) == Err("document.not_found")))
    & all(C, document_head_case,
        holds(document_exists(state(C), document(C)) and (\+ open_document.exists(state(C), document(C)))
              => qry:document.head(state(C), actor(C), payload(C)) == Err("document.not_open"))).
evidence := [sampled(gen.DocumentHeadCase, 1000), sampled(gen.DocumentHeadCase, 1000)].
```

### REQ-PER-577 — History and revision queries
- **Statement:** `qry:history.list` lists the undo and redo entries oldest first, `qry:revision.get` answers only indexed revisions, `qry:revision.list` pages loaded revisions in first-parent order with a cursor and refuses limits above `limit.per_revision_list_max` and walks that reach unloaded revisions.
- **Priority:** must

#### AC-PER-577.1 — History list order
- **Criterion:** `qry:history.list` returns the undo and redo entries oldest first with the position, limit, mode and branches. Fails when the undo entries are not oldest first.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), edits_recorded("doc", "main", 3)].
do := [query("history.list", "doc")].
expect := [field_order(result(1), "undo") == "oldest_first", array.len(field(result(1), "undo")) == 3].
```

#### AC-PER-577.2 — History list refusal codes
- **Criterion:** For a `qry:history.list` on a document that is unknown or not open, the listed codes `err:document.not_found` and `err:document.not_open` are returned for their conditions. Fails when a condition returns another result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, history_list_case,
        holds((\+ document_exists(state(C), document(C)))
              => qry:history.list(state(C), actor(C), payload(C)) == Err("document.not_found")))
    & all(C, history_list_case,
        holds(document_exists(state(C), document(C)) and (\+ open_document.exists(state(C), document(C)))
              => qry:history.list(state(C), actor(C), payload(C)) == Err("document.not_open"))).
evidence := [sampled(gen.HistoryListCase, 1000), sampled(gen.HistoryListCase, 1000)].
```

#### AC-PER-577.3 — Revision get only when indexed
- **Criterion:** `qry:revision.get` returns the revision record only when the revision is in the `RevisionIndex`, and otherwise returns `err:revision.not_loaded`. Fails when an indexed revision is refused or an unindexed one returns a record.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [revision_indexed("rev-2"), revision_not_indexed("rev-9")].
do := [query("revision.get", "rev-2"), query("revision.get", "rev-9")].
expect := [is_ok(result(1)), result(2) == Err("revision.not_loaded")].
```

#### AC-PER-577.4 — Revision list page
- **Criterion:** `qry:revision.list` returns a page of loaded revisions in first-parent order, newest first, with the next cursor. Fails when the items are not in first-parent order or the next cursor is not set when more loaded revisions remain.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_loaded_history("doc", "main", 25)].
do := [query("revision.list", "doc", "main", None(), 10)].
expect := [ids(field(result(1), "items")) == first_parent_newest_first("doc", "main", 10), field(result(1), "next") \== none].
```

#### AC-PER-577.5 — Page reaches an unloaded revision
- **Criterion:** When a page of `qry:revision.list` reaches an unloaded revision, the query returns `err:branch.history_not_loaded` with the first unloaded revision as `missing`. Fails when the page is returned with the unloaded revision included or the missing revision is not the first unloaded one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_loaded_history("doc", "main", 5), history_unloaded_after("doc", "main", 5)].
do := [query("revision.list", "doc", "main", None(), 10)].
expect := [result(1) == Err("branch.history_not_loaded"), field(result(1), "missing") == first_unloaded("doc", "main")].
```

#### AC-PER-577.6 — Next page cursor
- **Criterion:** The next page of `qry:revision.list` starts after the last `RevisionId` of the previous page. Fails when the first item of the second page is not the successor of the last item of the first page.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branch_loaded_history("doc", "main", 25)].
do := [query("revision.list", "doc", "main", None(), 10), query("revision.list", "doc", "main", field(result(1), "next"), 10)].
expect := [first_item(result(2)) == successor(last_item(result(1)))].
```

#### AC-PER-577.7 — Page limit
- **Criterion:** The page limit of `qry:revision.list` is 1000 revisions, and a request with a larger `limit` returns `err:revision.limit_invalid` with `max` set. Fails when the limit is not 1000 or a larger limit is accepted.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(limit.per_revision_list_max == 1000)
    & all(C, revision_list_case,
        holds(limit(C) > limit.per_revision_list_max)
        => holds(qry:revision.list(C) == Err("revision.limit_invalid"))).
evidence := [concrete, sampled(gen.RevisionListCase, 1000)].
```

#### AC-PER-577.8 — Walk reaches an unloaded revision
- **Criterion:** For 1,000 generated `qry:revision.list` cases whose first-parent walk meets an unloaded revision before the page is full, the query returns `err:branch.history_not_loaded`. Fails when such a page is returned without error.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, revision_list_case,
        holds(revision_list_gates_pass(C) and revision.page_reaches_unloaded(state(C), branch(C), cursor(C), limit(C)))
        => holds(qry:revision.list(C) == Err("branch.history_not_loaded"))).
evidence := sampled(gen.RevisionListCase, 1000).
```

### REQ-PER-578 — Checkpoint, branch and autosave listings
- **Statement:** `qry:revision.checkpoints` and `qry:branch.list` list records in name order, and `qry:autosave.status` returns the autosave state of a project; each refuses an unknown document or project with its not-found code.
- **Priority:** must

#### AC-PER-578.1 — Checkpoint list order
- **Criterion:** `qry:revision.checkpoints` returns one record per named checkpoint in name order. Fails when the records are not sorted by name.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), checkpoints_named("doc", ["zeta", "alpha", "mid"])].
do := [query("revision.checkpoints", "doc")].
expect := [names(result(1)) == ["alpha", "mid", "zeta"]].
```

#### AC-PER-578.2 — Checkpoint list for an unknown document
- **Criterion:** For 1,000 generated `qry:revision.checkpoints` cases whose document is not open, the query returns `err:document.not_found`. Fails when such a query returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, checkpoint_list_case,
        holds((\+ open_document.exists(state(C), document(C))))
        => holds(qry:revision.checkpoints(C) == Err("document.not_found"))).
evidence := sampled(gen.CheckpointListCase, 1000).
```

#### AC-PER-578.3 — Branch list order
- **Criterion:** `qry:branch.list` returns the branch records of the document in name order. Fails when the records are not sorted by name.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_open("doc"), branches_named("doc", ["feature-b", "feature-a", "main"])].
do := [query("branch.list", "doc")].
expect := [names(result(1)) == ["feature-a", "feature-b", "main"]].
```

#### AC-PER-578.4 — Branch list for an unknown document
- **Criterion:** For 1,000 generated `qry:branch.list` cases whose document is not open, the query returns `err:document.not_found`. Fails when such a query returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, branch_list_case,
        holds((\+ open_document.exists(state(C), document(C))))
        => holds(qry:branch.list(C) == Err("document.not_found"))).
evidence := sampled(gen.BranchListCase, 1000).
```

#### AC-PER-578.5 — Autosave status record
- **Criterion:** `qry:autosave.status` returns the record of the autosave state of the project, with `pending_changes` equal to its pending flag and `recovery_pending` equal to its recovery flag. Fails when either flag differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [projects_open(["p1"]), unsaved_change("p1"), recovery_pending("p1")].
do := [query("autosave.status", "p1")].
expect := [field(result(1), "pending_changes") == true, field(result(1), "recovery_pending") == true].
```

#### AC-PER-578.6 — Autosave status for an unknown project
- **Criterion:** For 1,000 generated `qry:autosave.status` cases whose project does not exist, the query returns `err:project.not_found`. Fails when such a query returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, autosave_status_case,
        holds((\+ project.exists(state(C), project(C))))
        => holds(qry:autosave.status(C) == Err("project.not_found"))).
evidence := sampled(gen.AutosaveStatusCase, 1000).
```

### REQ-PER-579 — Branch ownership on writes
- **Statement:** A write to a branch is refused unless the actor owns the branch, an agent session cannot bind or merge into a branch it does not own, and a human actor may revert a branch by name.
- **Priority:** must

#### AC-PER-579.1 — Writes need ownership
- **Criterion:** A write to a branch owned by an agent session is refused with `err:branch.checked_out_by_agent` unless the writing actor owns the branch. Fails when a non-owner write is accepted or the owner write is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [branch_owned_by_agent("doc", "feature", "agent-1"), document_open("doc")].
do := [write_to("doc", "feature", "human-1"), write_to("doc", "feature", "agent-1")].
expect := [result(1) == Err("branch.checked_out_by_agent"), is_ok(result(2))].
```

#### AC-PER-579.2 — Agent cannot bind or merge into a foreign branch
- **Criterion:** An agent session that binds or merges into a branch it does not own is refused with `err:branch.checked_out_by_agent`. Fails when either command succeeds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [branch_owned_by_agent("doc", "feature", "agent-2"), agent_session("agent-1")].
do := [bind_branch("agent-1", "doc", "feature"), merge_branch("agent-1", "doc", "feature", "main")].
expect := [result(1) == Err("branch.checked_out_by_agent"), result(2) == Err("branch.checked_out_by_agent")].
```

#### AC-PER-579.3 — Human reverts by branch name
- **Criterion:** A human actor may revert a branch that an agent owns by naming the branch in `revision.revert`. Fails when the human revert is refused with `err:branch.checked_out_by_agent`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [branch_owned_by_agent("doc", "feature", "agent-1"), document_open("doc"), actor("human-1")].
do := [revert("doc", "feature", "rev-2")].
expect := [result(1) \== Err("branch.checked_out_by_agent")].
```

REQ-PER-070 and REQ-PER-071 (autosave timing, saved heads, read-only behaviour) are specified in `autosave-recovery.md` §2 and §6.

### TEST-PER-560 — Undo limit bounds
- **Verifies:** AC-PER-560.1, AC-PER-560.2
- **Method:** property

### TEST-PER-561 — Checkpoint name, message and text bounds
- **Verifies:** AC-PER-561.1, AC-PER-561.2, AC-PER-561.3
- **Method:** property

### TEST-PER-562 — Revision command, loaded revision and walk bounds
- **Verifies:** AC-PER-562.1, AC-PER-562.2, AC-PER-562.3
- **Method:** property

### TEST-PER-563 — Resident and per-document branch bounds
- **Verifies:** AC-PER-563.1, AC-PER-563.2, AC-PER-563.3
- **Method:** property

### TEST-PER-564 — Named checkpoint append and index
- **Verifies:** AC-PER-564.1
- **Method:** integration

### TEST-PER-565 — Revert ownership, result and undo
- **Verifies:** AC-PER-565.1, AC-PER-565.2, AC-PER-565.3, AC-PER-565.4
- **Method:** integration

### TEST-PER-566 — Revision compare as a job
- **Verifies:** AC-PER-566.1, AC-PER-566.2, AC-PER-566.3, AC-PER-566.4
- **Method:** integration

### TEST-PER-567 — Branch creation
- **Verifies:** AC-PER-567.1, AC-PER-567.2, AC-PER-567.3
- **Method:** integration

### TEST-PER-568 — Checkout binding, undo stacks and attribution
- **Verifies:** AC-PER-568.1, AC-PER-568.2, AC-PER-568.3
- **Method:** integration

### TEST-PER-569 — Branch load and history load completion
- **Verifies:** AC-PER-569.1, AC-PER-569.2, AC-PER-569.3, AC-PER-569.4, AC-PER-569.5
- **Method:** integration

### TEST-PER-570 — Unload and in-use refusal
- **Verifies:** AC-PER-570.1, AC-PER-570.2
- **Method:** integration

### TEST-PER-571 — Fast-forward and its undo
- **Verifies:** AC-PER-571.1, AC-PER-571.2
- **Method:** property

### TEST-PER-572 — Merge with diverged registries
- **Verifies:** AC-PER-572.1
- **Method:** property

### TEST-PER-573 — Branch deletion
- **Verifies:** AC-PER-573.1, AC-PER-573.2, AC-PER-573.3
- **Method:** integration

### TEST-PER-574 — Autosave configuration, host timer and run refusals
- **Verifies:** AC-PER-574.1, AC-PER-574.2, AC-PER-574.3, AC-PER-574.4, AC-PER-574.5
- **Method:** integration

### TEST-PER-575 — Autosave flush
- **Verifies:** AC-PER-575.1, AC-PER-575.2, AC-PER-575.3
- **Method:** integration

### TEST-PER-576 — Project and document queries
- **Verifies:** AC-PER-576.1, AC-PER-576.2, AC-PER-576.3, AC-PER-576.4, AC-PER-576.5, AC-PER-576.6, AC-PER-576.7, AC-PER-576.8
- **Method:** integration

### TEST-PER-577 — History and revision queries
- **Verifies:** AC-PER-577.1, AC-PER-577.2, AC-PER-577.3, AC-PER-577.4, AC-PER-577.5, AC-PER-577.6, AC-PER-577.7, AC-PER-577.8
- **Method:** integration

### TEST-PER-578 — Checkpoint, branch and autosave listings
- **Verifies:** AC-PER-578.1, AC-PER-578.2, AC-PER-578.3, AC-PER-578.4, AC-PER-578.5, AC-PER-578.6
- **Method:** integration

### TEST-PER-579 — Branch ownership on writes
- **Verifies:** AC-PER-579.1, AC-PER-579.2, AC-PER-579.3
- **Method:** integration

## 7. Errors

Codes are listed in `errors.md`. This file uses `err:history.*`, `err:revision.*`, `err:branch.*`, `err:autosave.*`,
and the `err:project.*` and `err:document.*` codes of `commands-project-document.md` §5.

## 8. Security considerations

- Branch ownership is checked on every write (`checked_out_by_agent`, `owner`). An agent session cannot bind or merge into
  a branch it does not own (MCP REQ-MCP-027). A human actor may read any resident branch and revert a branch by name.
- `autosave.run` is host-only; an agent or a user command cannot force an autosave timer event.
- `revision.checkpoint` names are validated as text; they never become paths.
[checks: AC-PER-579.1, AC-PER-579.2, AC-PER-579.3, AC-PER-561.3]

## 9. Testing

TEST-PER-061 to TEST-PER-071, TEST-PER-111 in `tests.md`.

## 10. Acceptance criteria

REQ-PER-061 to REQ-PER-063 and REQ-PER-111 (§6); REQ-PER-070 and REQ-PER-071 are in `autosave-recovery.md` §10.

## References

- Git references and reflog conventions (named refs, immutable commits), https://git-scm.com/book/en/v2/Git-Internals-Git-References
