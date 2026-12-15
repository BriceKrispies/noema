# Undo, redo, history cursors, revert

Owner: PER. Contract basis: contracts §3 (undo cursors are session state; undoable layers are `project`), §15 (undo
and redo move a session's cursor along its branch's history), §9.2 (`UndoStack`); ARCH `transition.md` §4.3 (one
revision per top-level command); ASE `editor/pixel-editor/parity/part-d-session.md` §4 (operation classes, linear and
non-linear modes, limit 100, exact restore; ADR-0499). ADR-0853 is this file's model, as amended by ADR-0864 (one entry
moves every document branch its revision moved).

## 1. Rules

| Rule | Statement |
|---|---|
| H1 | Undo and redo restore the exact document values of the entry. They never replay a command. |
| H2 | Undo moves the heads recorded in the entry's `moves` to their `before` revisions. Each move is a document branch head (ADR-0864). |
| H3 | Undo and redo create no revision. They write one `RefUpdate` per moved branch (reason `Undo` or `Redo`) and nothing else. |
| H4 | Each branch of a document has its own undo stack. The branch an actor has bound to the document selects the stack (`revisions-branches.md` §6, ADR-0867). |
| H5 | Undo and redo change only the branches named by their entry. A document entry names document branches and never the `project` branch. A project entry (class `ProjectEdit`, §2.1) names the `project` branch and no other, and changes only the project-scope table entries it lists. |
| H6 | Session values (selection, view, tool settings, playback, onion skin) are never in a stack. |
| H7 | Undo never lowers `ProjectState::id_counters` and never changes the registry (project scope, branch definitions, document list). Registry changes are not undoable (§2). Project-scope table edits are not registry changes: they are `ProjectEdit` and undoable (§2.1, ADR-1560). |
| H8 | Saving does not change any stack (ASE REQ-ASE-765). |
| H9 | The project undo stack of an actor's session is separate from the document stacks (§3.2a). An entry of it is undone only when every table entry it lists still holds the value the entry recorded as `after`; otherwise the undo is refused with `err:history.project_conflict` and changes nothing. |
| H10 | On a shared branch of a live room (`collaboration/index.md`), undo and redo are `live.undo` and `live.redo`: selective, per actor, and new revisions of kind `Undo` (ADR-1603). `history.undo`, `history.redo`, `history.goto` and `history.configure` of a shared branch are refused there by the live gate (`architecture/transition.md` §3.2). Outside a room, the rebuild of §6 for a branch with revisions of several actors keeps only the opening actor's revisions newer than the newest revision of any other actor (`live-undo.md` §5). |
[checks: AC-PER-640.1, AC-PER-640.2, AC-PER-641.1, AC-PER-641.2, AC-PER-641.3, AC-PER-642.1, AC-PER-640.4, AC-PER-643.1, AC-PER-640.3, AC-PER-644.1, AC-PER-644.2, AC-PER-646.1, AC-PER-646.2, AC-PER-646.3, AC-PER-041.1]

## 2. Operation classes

Each top-level command has one class. The class decides the revision's `undoable` flag and whether an undo entry is
pushed. The classes are the ASE `UndoClass` values (`editor/pixel-editor/parity/part-d-session.md` §4.1), extended to every
namespace:

| Class | Commands | Revision | Undo entry |
|---|---|---|---|
| `Edit` | every command that changes the content of one document: DATA, SYN, ASE draw, layer, cel and palette commands of a sprite, EDIT, ANI, ENV, RIG, PHY parameter commands, `document.set_kind`, `document.set_description`, `document.rename`, `revision.asset_restore`, `branch.merge` | yes, `kind = Edit` or `Merge` | yes; moves the document branch |
| `Transaction` | `txn.apply` as one command, over one or more documents of one project, and the project-wide commands `project.batch_apply`, `dep.repair` and `scene.override_promote` (one revision over every changed document; `scene.override_promote` is `Edit` when it changes one document) | yes, `kind = Transaction` | yes, one entry; moves every document branch the revision moved |
| `ProjectEdit` | every command whose target is a project-scope table (§2.1): a field of `Libraries`, a table of `Project` | yes, `kind = Edit` on the `project` branch, `undoable = true` | yes, on the actor's project stack (§3.2a) |
| `Registry` | `branch.create`, `branch.delete`, `document.delete`, and commands that change project scope, the branch definitions or the document list | yes, `kind = Registry` | no: `undoable = false` (H7) |
| `Baseline` | `project.new`, `document.create`, `project.import` (per document) | yes, `kind = Baseline` | no |
| `Promote` | `branch.fast_forward` | no revision (`revisions-branches.md` §9) | yes; a move of the target head |
| `Revert` | `revision.revert` | yes, `kind = Revert` | yes |
| `NoEntry` | `app.*`, `diag.*`, `selection.*`, `prefs.*`, `ui.*`, `tool.*`, `color.*`, view and onion commands, `history.*`, `branch.checkout`, `branch.load`, `branch.unload`, `branch.load_history`, `document.open`, `document.close`, `project.open`, `project.close`, `project.save*`, `project.export`, `autosave.*`, `revision.checkpoint*`, `revision.load`, `revision.compare`, export and sheet commands | no unless the command changes project content (then `undoable = false`) | no |
[checks: AC-PER-643.2, AC-PER-040.1]

### 2.1 Project-scope tables are undoable edits (owner decision of 2026-12-13, ADR-1560)

This is the one definition of the project-scope tables; no other file lists them. A **project-scope table** is each field of
`Libraries` (palettes, materials, patterns, brushes, generators, colour ramps, fonts, `audio`, `easings`, `camera_presets`,
`lighting_presets`), each table of `Project` (ADR-1507: `fx_presets`, `bitmap_fonts`, `reference_boards`, `dither_tiles`,
`hw_profiles`, `library_catalog`, `export_pipelines`, `export_naming`, `atlas_sets`, `engine_sync_targets`). The pin table
`ProjectRoot::pins` is not one: pins are garbage-collection roots of the store, not authored data, and stay `Registry` (ADR-0875). The class of a command is decided by its target and not by its namespace (`library-scope.md` §2).

- A `ProjectEdit` command records one revision of kind `Edit` whose `moved` list is `[project]`; the revision has `undoable = true`
  and moves no document branch.
- It pushes one entry on the **project stack** of the actor's session (§3.2a), subject to the same limit as a document stack.
- The `Undo` field of every `ProjectEdit` command (every command whose target is a project-scope table, §2.1, the closed set of this class) states only what one step restores. It may name the class `ProjectEdit` with a reference to this section, and it does not restate the class: no revision kind, no `undoable` flag, no `moved` list and no limit (ADR-1643 item 33). [checks: PC-C5-1]
- Any actor that holds the command's grant at project scope may issue it, agents included. There is no refusal specific to agents
  (`library-scope.md` §1, rule 2). A project-scope table has one value for the whole project, so the change is visible to every
  actor and branch at its next command; it is not isolated by a document branch.
- Reverting an entry removes only what the entry lists; entries other actors changed since are not touched (H9).
- `Registry` keeps its meaning: project scope, branch definitions, the document list and the pin table.
[checks: PC-C4-17, AC-PER-642.2, AC-PER-642.3, AC-PER-642.4, AC-PER-642.5, AC-PER-642.6]

A command that changes project content and is `NoEntry` by this table is an error in the class table; the revision is
recorded with `undoable = false`, so that history stays consistent (no silent loss of a change). [checks: AC-PER-644.3]

An `Edit` revision that also moved the `project` branch (because it changed a counter or a reference) is undoable for its
document part; undo leaves the `project` branch where it is (H5). [checks: AC-PER-644.4]

## 3. Types

### type:UndoCursor — Undo state of one open document

- **Owner:** PER

```rust
pub struct UndoCursor {
    pub stacks: OrdMap<BranchId, UndoStack>,      // one stack per branch of the document, built on first checkout (§6)
    pub limit: u32,                                // UNDO_LIMIT_DEFAULT = 100; range UNDO_LIMIT_MIN..=UNDO_LIMIT_MAX
    pub non_linear: bool,                          // false by default (linear)
}

pub const UNDO_LIMIT_DEFAULT: u32 = 100;
pub const UNDO_LIMIT_MIN: u32 = 1;
pub const UNDO_LIMIT_MAX: u32 = 1000;
```

### type:UndoStack — The undo and redo entries of one branch

- **Owner:** PER

```rust
pub struct UndoStack {
    pub undo: Vector<UndoEntry>,                   // last element is the newest; at most `limit` entries
    pub redo: Vector<UndoEntry>,                   // last element is the next to redo
}
```

### type:UndoEntry — One reversible step

- **Owner:** PER

```rust
pub struct UndoEntry {
    pub moves: Vec<UndoMove>,                      // document branches of this document moved by the step; never includes `project`
    pub group: Option<RevisionId>,                 // Some(r) when the step of revision r moved several documents (§3.1, §4); the same r names the entry of each of them
    pub label: String,                             // the command label (`Revision::label`)
    pub affected: Option<AffectedRefs>,            // ASE type; names the layers and frames the step changed
    pub deltas: Vec<EntityDelta>,                  // at most MAX_REVISION_CHANGES; document entities only
}

pub struct UndoMove {
    pub branch: Id<Branch>,
    pub before: RevisionRef,                       // head to restore on undo
    pub after: RevisionRef,                        // head to restore on redo
}

pub struct EntityDelta {
    pub key: EntityKey,                            // revisions-branches.md §2
    pub before: Option<EntityValue>,
    pub after: Option<EntityValue>,
}

/// The in-memory value of one document entity, shared by `Arc` with the working state.
pub enum EntityValue {
    Document(Arc<Document>),                       // DATA type
}
```

### 3.1 Entries from revisions

For a revision `r` of kind `Edit`, `Transaction`, `Merge` or `Revert` with `undoable = true`: for each document `D` that `r` moved,
the stack of `D` receives one entry with the `UndoMove`s of the branches of `D` in `r.moved`. A revision that moved one document
branch sets `group = None`. A revision that moved several documents sets `group = Some(r)` on the entry of each of them, so that
§4 can undo the step as one. Each such move is `UndoMove { branch: b, before: previous(b), after: r }`
(`previous(b)` is `None` only for a baseline, which is not undoable). For each `EntityChange c` of `r` whose key is a
document, a delta with `before` the value of `c.before` and `after` the value of `c.after`. The values are the decoded
objects, held by `Arc`. The `project` branch move, if any, is not part of the entry (H5). [checks: AC-PER-647.1, AC-PER-647.2, AC-PER-643.3, AC-PER-643.4, AC-PER-647.3]

### 3.2a The project stack

One `ProjectUndoStack` exists per actor session, in session state like `UndoCursor` (contracts §3). It holds entries of `ProjectEdit`
revisions only; the `Edit`, `Transaction`, `Merge` and `Revert` entries of §3.1 never go there.

### type:ProjectUndoStack — The undo and redo entries of one actor's project edits

- **Owner:** PER

```rust
pub struct ProjectUndoStack {
    pub undo: Vector<ProjectUndoEntry>,            // last element is the newest; at most `UndoCursor.limit` entries
    pub redo: Vector<ProjectUndoEntry>,
}

pub struct ProjectUndoEntry {
    pub revision: RevisionRef,                     // the ProjectEdit revision on the `project` branch; `after` of the move
    pub previous: RevisionRef,                     // the project head before it; `before` of the move
    pub label: String,
    pub deltas: Vec<ProjectDelta>,                 // at most MAX_REVISION_CHANGES
}

pub struct ProjectDelta {
    pub table: ProjectTableKey,                    // the project-scope table of section 2.1 and the entry key inside it
    pub before: Option<ProjectEntryValue>,         // None: the entry did not exist
    pub after: Option<ProjectEntryValue>,          // None: the entry was removed
}
```

`ProjectTableKey` and `ProjectEntryValue` are the decoded entry key and value of the table named in section 2.1, held by `Arc`.

### 3.2 Entries from fast-forward

`branch.fast_forward` pushes an entry with one move `(target, before = h_t, after = h_s)`, `label = "Promote branch"`, `group = None`, and
one delta for the document (before: the target's document, after: the source's document). The registry is unchanged
(`revisions-branches.md` §9). No revision carries this move, so neither the entry nor any entry below it is rebuilt on reopen (§6, REQ-PER-045). [checks: AC-PER-648.1, AC-PER-648.2, AC-PER-648.3]

## 4. Undo, redo and new edits

**Undo.** `history.undo { document }`:

1. Let `b` be the branch bound to the envelope's actor for `document` (the checked-out branch for the human actor) and
   `S` its undo stack. If `S.undo` is empty, return `err:history.nothing_to_undo`.
2. Pop `e` from `S.undo`. If `e.group = Some(r)`, also pop from the undo stack of every other document that `r` moved the entry with
   group `r` (the transition reads every cursor of `PersistenceSession.undo`, `revisions-branches.md` §12). The popped entries are one
   undo step. Apply the `before` values of their deltas to the working state of each document.
3. For each `UndoMove m` of each popped entry, set `head(m.branch) := m.before` (`RefUpdate` reason `Undo`, `expected_old` = `m.after.id`).
4. Push each popped entry onto the redo stack of its document. Return `Ok` with `affected = e.affected`, label and the new head of `b`.
[checks: AC-PER-649.1, AC-PER-649.2, AC-PER-649.3, AC-PER-649.4, AC-PER-649.5, AC-PER-649.6]

**Undo of a project entry.** `history.undo { document: null }` pops the newest entry `e` of the actor's `ProjectUndoStack`. If
`S.undo` of the project stack is empty it returns `err:history.nothing_to_undo`. For each `ProjectDelta d` of `e`, the current value
of the entry must equal `d.after`; if any does not (another actor changed it since), the undo is refused with
`err:history.project_conflict` (details: `table`, the entry key) and nothing changes (H9). Otherwise the project working state takes
each `d.before`, the `project` head moves to `e.previous` (`RefUpdate` reason `Undo`), and `e` is pushed on the redo stack. Redo is the
mirror with `d.after`. `history.goto` takes the same `document: null`. The application's Edit > Undo sends the `document` of the
active document when the newest entry of that document's stack was issued after the newest project entry (by `issued_at` of the
revision, then revision id), and `null` otherwise. [checks: AC-PER-645.1, AC-PER-645.2, AC-PER-645.3, AC-PER-645.4, AC-PER-645.5, AC-PER-645.6]

**Redo.** `history.redo { document }` is the mirror: pop from `S.redo`, apply `after` values, set each move's head to
`after` (`RefUpdate` reason `Redo`), push onto `S.undo`. An empty redo stack is `err:history.nothing_to_redo`. [checks: AC-PER-650.1, AC-PER-649.7]

**New edit after undo.** When a new undoable revision is pushed and `S.redo` is not empty:

- In **linear** mode (`non_linear = false`, the default) `S.redo` is cleared. The discarded revisions stay in the DAG
  until compaction decides they are unreachable (`dependencies-cache-gc.md` §2).
- In **non-linear** mode the discarded path is kept as a parked branch. The tip of the discarded path is the head that
  was current before the first undo of the run, which is `S.redo.first().moves[b].after` (the first element of `redo` is the entry
  undone first, because redo is pushed in undo order; a run is the undo steps since the last new edit, and the redo stack holds exactly that run). The parked branch is named `history/<n>`, where `<n>` is the smallest positive integer for
  which no branch of the document has that name. Its `base` is the tip and its head is the tip. Creating it is part of the
  same command: the revision moves the `project` branch for the registry change (the new definition and its counter), and
  its document move is the new edit. The parked branch is a normal branch of the document: it appears in
  `qry:branch.list` and can be checked out to inspect it (checkout of a `history/` branch is allowed to its own document
  only). `S.redo` is then cleared.
[checks: AC-PER-651.1, AC-PER-651.2, AC-PER-651.3, AC-PER-651.4, AC-PER-651.5, AC-PER-042.1]

**Limit.** After a push, while `S.undo.len() > limit`, the oldest entry is removed from the front and its deltas are
released from memory. A removed entry with `group = Some(r)` takes its siblings with the same `r` out of the undo stacks of the other
moved documents, wherever they sit in those stacks, in the same transition, so no group is undone in part. The revisions it named remain in the DAG and in the store; the entry can no longer be undone
(ASE REQ-ASE-764). [checks: AC-PER-652.1, AC-PER-652.2, AC-PER-652.3]

**Goto.** `history.goto { document, position }` moves the active stack to `position` undo entries. `position` ranges
over `0 ..= S.undo.len() + S.redo.len()`; it is performed as repeated undo or redo steps, atomically: all steps apply,
or none (a step failure aborts the whole goto). Out of range: `err:history.position_out_of_range`. [checks: AC-PER-652.4, AC-PER-652.5, AC-PER-650.2, AC-PER-650.3]

### REQ-PER-040 — Each command class creates the entries its table states

- **Statement:** A top-level command pushes exactly one undo entry if and only if its class in §2 is `Edit`, `Transaction`, `Promote` or `Revert` and it changed document content, or `ProjectEdit` and it changed a project-scope table; the entry goes to the document stack or the project stack respectively. `Registry`, `NoEntry` and `Baseline` commands push none.
- **Priority:** must

#### AC-PER-040.1 — Entry count

- **Criterion:** For 2,000 generated command sequences mixing all classes, run with the undo limit set to 2,000 (above every sequence length), the number of undo entries (document stacks and the project stack together) after each command equals the previous count plus one for each command of class `Edit`, `Transaction`, `Promote`, `Revert` or `ProjectEdit` that changed document content or a project-scope table (one entry per command, `Transaction` included, §2), and is unchanged by every other command, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, command_sequence_mixing_classes,
        all(C, command_step,
            holds(array.any(steps(Q), Same(C)))
            => holds(undo_entry_count(after(C)) == undo_entry_count(before(C))
                + ((entry_class(C) == Edit() or entry_class(C) == Transaction()
                    or entry_class(C) == Promote() or entry_class(C) == Revert() or entry_class(C) == ProjectEdit()) and changed_document_content(C) -> 1 ; 0)))).
evidence := sampled(gen.CommandSequenceMixingClasses(2000), 2000).
```

### REQ-PER-041 — Undo and redo restore exact states

- **Statement:** After undoing `k` entries and redoing them, the document values equal the values before the undo; after each undo the document values equal the values at the new heads.
- **Priority:** must

#### AC-PER-041.2 — Multi-document undo is one step

- **Criterion:** For 2,000 generated transactions over 2 to 8 open documents of one project, a `history.undo` of any of the changed documents restores every changed document and every moved head together, and one `history.redo` restores them again, with zero differences, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, multi_document_transaction,
        all(D, document_id,
            holds(array.any(changed_documents(T), Same(D)))
            => holds(changed_document_values(cmd:history.undo(T, D), T) == changed_document_values(before(T), T)
                and heads_moved(cmd:history.undo(T, D)) == heads_before(T)
                and changed_document_values(cmd:history.redo(T, D), T) == changed_document_values(after(T), T)
                and heads_moved(cmd:history.redo(T, D)) == heads_after(T)))).
evidence := sampled(gen.MultiDocumentTransaction(2, 8), 2000).
```

#### AC-PER-041.1 — Exact restore

- **Criterion:** For 10,000 generated edit sequences of up to 50 commands, undoing all entries reproduces each intermediate document hash exactly, and redoing all reproduces each post-command document hash exactly, with zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, edit_sequence,
        all(I, step_index,
            holds(array.any(step_indices(Q), Same(I)))
            => holds(document_hash(undo_to(Q, I)) == intermediate_hash(Q, I)
                and document_hash(redo_to(Q, I)) == post_command_hash(Q, I)))).
evidence := sampled(gen.EditSequence(50), 10000).
```

### REQ-PER-042 — Linear discard by default, parked branches in non-linear mode

- **Statement:** In linear mode a new undoable revision after undo leaves the redo stack empty; in non-linear mode the discarded path is kept as a `history/` branch whose head is the discarded tip, and no discarded revision is lost while it is reachable.
- **Priority:** must

#### AC-PER-042.1 — Redo discard and parking

- **Criterion:** For 1,000 generated sequences with one or more undo steps followed by an edit: in linear mode the redo count after the edit is zero; in non-linear mode the number of `history/` branches increases by one, the parked head equals the head before the first undo of the run (`S.redo.first().moves[b].after`, the head that was current before any step of the run was undone), with two or more undo steps included, and the parked name is the smallest unused `history/<n>`, in 100% of sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, undo_then_edit_case,
        holds(undo_steps(Q) >= 1)
        => ((holds(non_linear_mode(Q) == false) => holds(redo_count_after_edit(Q) == 0))
            & (holds(non_linear_mode(Q) == true)
                => holds(history_branch_count(after_edit(Q)) == history_branch_count(before_edit(Q)) + 1
                    and parked_head(after_edit(Q)) == first_redo_after(Q)
                    and parked_name(after_edit(Q)) == smallest_unused_history_name(before_edit(Q)))))).
evidence := sampled(gen.UndoThenEdit, 1000).
```

### REQ-PER-043 — The undo limit bounds retained entries

- **Statement:** `S.undo.len() <= limit` after every transition; when a push exceeds the limit the oldest entry is dropped first.
- **Priority:** must

#### AC-PER-043.1 — Limit

- **Criterion:** For 500 generated sessions with limits 1 to 200 and 1,000 edits each, the undo length never exceeds the limit and the retained entries are the newest, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Ss, limited_session,
        all(St, session_step,
            holds(array.any(steps(Ss), Same(St)))
            => holds(array.len(undo_stack(after(St))) =< undo_limit(Ss)
                and undo_stack(after(St)) == newest_entries(pushed_entries(after(St)), undo_limit(Ss))))).
evidence := sampled(gen.LimitedSession(200, 1000), 500).
```

### REQ-PER-046 — Undo never changes the registry or lowers counters

- **Statement:** `history.undo` and `history.redo` never change the project scope, the branch definitions, the document list or `id_counters`, and no registry change is undoable.
- **Priority:** must

#### AC-PER-046.1 — Registry isolation of undo

- **Criterion:** For 2,000 generated sequences mixing `Edit`, `Registry` and `Promote` commands with undo and redo, the scope, branch definitions, document list and every id counter are unchanged by every undo and redo, and the counters after each step are not less than before, in 100% of steps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, mixed_undo_redo_sequence,
        all(St, sequence_step,
            holds(array.any(steps(Q), Same(St)))
            => ((holds(is_undo_or_redo(St)) => holds(project_scope(after(St)) == project_scope(before(St))
                    and branch_definitions(after(St)) == branch_definitions(before(St))
                    and document_list(after(St)) == document_list(before(St))
                    and id_counters(after(St)) == id_counters(before(St))))
                & holds(id_counters_not_less(after(St), before(St)))))).
evidence := sampled(gen.MixedUndoRedoSequence, 2000).
```

## 5. Revert

`revision.revert { document, branch, revision }` restores the document value of a branch to its value before a chosen
revision, as a new revision on that branch. A human actor may name any resident branch of the document; an agent actor
may name only a branch it owns (`err:branch.checked_out_by_agent` otherwise). A person therefore undoes an agent's change
by naming the agent's branch, with no checkout: the agent branch is resident after `branch.load` and is reverted by name.
Inspection needs no checkout either: `qry:revision.list`, `qry:revision.get` and `revision.load` read the branch by name.
The verb `revert` is a `HistoryRewrite` verb (`security/capabilities.md`, `history.rewrite`): a human actor holds it, and
an agent holds it only where its grants include it. [checks: AC-PER-653.1, AC-PER-654.1, AC-PER-654.2, AC-PER-654.3, AC-PER-654.4]

Algorithm:

1. `branch` must be resident (`err:branch.not_resident` otherwise) and belong to `document`. `revision` must be reachable
   from `head(branch)` through `parents` over the `RevisionIndex` (at most `DAG_WALK_MAX` revisions). A `revision`
   that is not reachable is `err:revision.not_found`; an unloaded ancestor is `err:branch.history_not_loaded`.
   The revision must have changed `document`. Otherwise `err:revision.not_found`.
2. The document value at `head(branch)` must equal the document value after `revision` (no later change to `document` on
   this branch). Otherwise `err:revision.not_head`. This keeps revert free of three-way conflicts; a general revert is
   `branch.merge` (`diff-merge.md`).
3. The value of `document` before `revision` is the object `pre_root.documents[document]` of `revision`. Its `Revision`
   object and its `pre_root` must be loaded (`revision.load`), otherwise `err:revision.not_loaded`.
4. Create a `Revision` of kind `Revert` on `branch` with `parents = [head(branch)]`, `moved = [branch]`,
   `inputs = [head(branch), revision]` (ADR-0868), the restored document value, `undoable = true`, label `Revert`.
[checks: AC-PER-654.5, AC-PER-653.2, AC-PER-654.6, AC-PER-653.3, AC-PER-653.4, AC-PER-654.7, AC-PER-654.8]

### REQ-PER-044 — Revert restores a document exactly or refuses

- **Statement:** A revert either restores the document value before the chosen revision as the new head's document value, or refuses with a code and changes nothing.
- **Priority:** must

#### AC-PER-044.1 — Exact or refused

- **Criterion:** For 2,000 generated histories, a revert succeeds exactly when the chosen revision is reachable from the branch head, changed the document, and no later revision changed it on the branch; on success the new document hash equals the document hash in the chosen revision's `pre_root`; on failure the head is unchanged; zero violations.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, revert_history,
        holds((cmd:revision.revert(H) == Ok())
            == (reachable_from_head(H) and changed_document(H) and (\+ later_change_on_branch(H))))
        & (holds(cmd:revision.revert(H) == Ok())
            => holds(document_hash(head_document_after(H)) == document_hash(pre_root_document(H))))
        & (holds(cmd:revision.revert(H) \== Ok())
            => holds(head_after(H) == head_before(H)))).
evidence := sampled(gen.RevertHistory, 2000).
```

#### AC-PER-044.2 — A person reverts an agent revision by name, without checkout

- **Criterion:** For 1,000 generated sessions in which an agent session committed revisions on an agent branch, a human actor that has not bound that branch reverts one of those revisions by naming the branch; the result equals the revert of the same revision after a checkout, the human binding is unchanged, and an agent actor that does not own the branch is refused with `err:branch.checked_out_by_agent`, in 100% of cases.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(1000, agent_session_with_committed_revisions(agent_branch))].
do := [cmd:revision.revert(human_actor, agent_branch, revision), checkout_then_revert(human_actor, agent_branch, revision), cmd:revision.revert(other_agent_actor, agent_branch, revision)].
expect := [revert_by_name_result == revert_after_checkout_result, human_binding_after == human_binding_before, other_agent_result == Err("branch.checked_out_by_agent")].
```

## 6. Persistence of history

- Undo stacks are session state. They are not written to the store.
- **Rebuild on open.** `project.open` rebuilds the undo stack of the checked-out branch `b` of each reopened document. It
  starts at `head(b)` and follows the chain of `b`: from a revision `r` whose `moved` list names `b`, the next revision is
  the `previous` of the `BranchMove` of `b` in `r` (`revisions-branches.md` §2), not the first element of `parents`. It walks
  at most `DAG_WALK_MAX` revisions and collects the most recent `limit` undoable revisions on the way (a revision with
  `undoable = false` that names `b` is walked and not collected). **The walk stops at the first revision whose `moved` list
  does not name `b`.** Such a revision is the head set by `branch.fast_forward` (§3.2), the `from` revision of
  `branch.create`, or the base of an earlier fast-forward; a stack cannot extend across it, because the move that crossed it
  has no revision (INV-PER-007 would fail, and an undo of an entry below it would find a head that is not that entry's
  `after`). The rebuilt stack is therefore the entries of the pre-close stack that are newer than its newest `Promote branch`
  entry (all of the pre-close stack when it holds none), and the counts are: with `n` undoable revisions on the chain of `b`
  above the stop and no fast-forward entry in the pre-close stack, the rebuilt stack holds `min(n, limit)` entries, equal to
  the pre-close stack, including when the pre-close stack was saturated at `limit` (a `Promote branch` entry that the limit
  already dropped from the pre-close stack does not shorten the rebuilt stack, because the `limit` newer entries are collected
  before the stop is reached). The entries use the decoded
  `before` and `after` values of the collected revisions' changes (`store-api.md` §4, step `History`). The rebuild reads
  at most `DAG_WALK_MAX` `Revision` objects and, for each collected revision, the changed document objects before and after
  (at most 2 × `changes` objects per revision, `changes` at most `MAX_REVISION_CHANGES`).
- **Lazy stacks.** The undo stack of a branch that is not checked out is built on its first checkout or binding in the
  session, with the same read bound. No stack is rebuilt by a command that does not need it.
- **Memory.** A stack holds at most `limit` entries; their values are `Arc`-shared with the revisions read, so the memory
  of a stack is bounded by `limit` times the changed sub-values of one revision (§11).
- **Redo does not survive a close in linear mode.** Non-linear parked branches do survive, because they are branches.
  Recorded as ADR-0853 consequence.
- Undo and redo counts are restored by the rebuild only up to `limit`; history beyond the limit is still in the DAG
  (`dependencies-cache-gc.md` §2) and can be recovered by `branch.checkout` of a `history/` branch or by
  `qry:revision.list`.
[checks: AC-PER-656.1, AC-PER-655.1, AC-PER-655.2, AC-PER-657.1, AC-PER-655.3, AC-PER-656.2, AC-PER-659.1, AC-PER-655.4, AC-PER-655.5, AC-PER-655.6, AC-PER-657.2, AC-PER-656.3, AC-PER-656.4, AC-PER-656.5, AC-PER-656.6]

### REQ-PER-045 — Reopened history gives the same undo steps

- **Statement:** For a project saved and reopened, the undo entries of every checked-out branch equal the entries of the pre-close undo stack that are newer than its newest `Promote branch` entry (the whole stack when it has none), with the same moves, labels and values, and the redo stacks are empty: a promote move has no revision, so the rebuild of §6 stops at it and restores neither it nor the entries below it.
- **Priority:** must

#### AC-PER-045.1 — Round trip of history

- **Criterion:** For 1,000 generated histories without a fast-forward, with up to 200 undoable commands and limits 1 to 150 (at least 300 of them saturated at the limit when closed), the sequence of undo entries of the checked-out branches after reopen equals the sequence before close in 100% of cases, with redo stacks empty.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(1000, history(no_fast_forward, max_undoable_commands(200), limit_range(1, 150))), at_least(300, saturated_at_limit_when_closed())].
forward := [project.save_and_close()].
backward := [project.open()].
expect := [undo_entries_after_reopen == undo_entries_before_close, redo_stacks_after_reopen == array.empty()].
samples := 1000.
```

#### AC-PER-045.3 — Fast-forward round trip

- **Criterion:** For 500 generated histories that include fast-forwards, with limits 1 to 150 and at least 100 of the histories saturated (pre-close undo length equal to the limit when the project is closed), after reopen the undo entries of every checked-out branch equal the pre-close entries newer than the newest `Promote branch` entry (the same moves, labels, values and `group`), the rebuilt stack holds no entry at or below that entry, and for a history without a `Promote branch` entry in its pre-close stack (including one whose promote entry the limit already dropped) the rebuilt length equals the pre-close length, in 100% of cases.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(500, history(with_fast_forward, limit_range(1, 150))), at_least(100, saturated_at_limit_when_closed())].
forward := [project.save_and_close()].
backward := [project.open()].
expect := [undo_entries_after_reopen == entries_newer_than_newest_promote(pre_close_stack()), array.len(rebuilt_entries_at_or_below_promote()) == 0, (has_promote_entry(pre_close_stack()) or rebuilt_length() == pre_close_length())].
samples := 500.
```

#### AC-PER-045.2 — Open time with history

- **Criterion:** Opening a project of 2 open documents on their checked-out branches, each with 100 undoable revisions in its first-parent chain (one changed document per revision, `limit` 100), completes the `History` step within 3,000 ms on the class HW-A of `performance/hardware.md` §3, as the 95th percentile of 20 runs, and reads no more than `DAG_WALK_MAX` + 2 × 100 × `changes` objects per document; 100% of runs within the bound.
- **Verification:** perf-regression
- **Class:** approximate (tolerance: the 3,000 ms bound and the object count stated above)

```test
kind := perf_regression.
workload := "WL-OPEN-HIST".
hardware := "HW-A".
percentile := 95.
threshold := [bound(history_step_ms, "AC-PERF-066.1"), bound(objects_read_per_document, "AC-PERF-066.2")].
runs := 20.
pass_share := 100.
expect := [history_step_ms =< 3000, objects_read_per_document =< limit.per_dag_walk_max + 2 * 100 * 1].
```

### REQ-PER-640 — Undo and redo replay nothing, create no revision and hold no session values

- **Statement:** Undo and redo never replay a command, create no revision and write one `RefUpdate` per moved branch, with reason `Undo` or `Redo`, and nothing else; saving the project changes no undo or redo stack; and no undo stack holds a session value (selection, view, tool settings, playback, onion skin).
- **Priority:** must

#### AC-PER-640.1 — No command replayed

- **Criterion:** During `cmd:history.undo` and `cmd:history.redo` of a scripted editing run, no command is replayed: the number of commands executed during each of them is 0. Fails when any command is executed during an undo or a redo.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scripted editing run with one undo and one redo")].
do := [cmd:history.undo(document), cmd:history.redo(document)].
expect := [commands_replayed_by_undo == 0, commands_replayed_by_redo == 0].
```

#### AC-PER-640.2 — One RefUpdate per moved branch

- **Criterion:** Undo and redo create no revision; each one writes one `RefUpdate` per branch its entry moved, with reason `Undo` for undo and `Redo` for redo, and no other write. Fails when a revision is created, when the number of `RefUpdate` writes differs from the number of moved branches, or when a reason differs from `Undo` (undo) or `Redo` (redo).
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with undo entries that each move one or more branches")].
do := [cmd:history.undo(document), cmd:history.redo(document)].
expect := [revisions_created_by_undo_and_redo == 0, ref_updates_by_undo == moved_branch_count(undone_entry), array.all(ref_update_reasons_by_undo, R => R == Undo()), array.all(ref_update_reasons_by_redo, R => R == Redo()), writes_other_than_ref_updates == 0].
```

#### AC-PER-640.3 — Save changes no stack

- **Criterion:** Saving the project changes no undo or redo stack: the undo and redo stacks of every document and the project undo stack are equal before and after `cmd:project.save`. Fails when the save adds, removes or changes any stack entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open project with non-empty undo, redo and project stacks")].
do := [cmd:project.save()].
expect := [undo_and_redo_stacks_after == undo_and_redo_stacks_before, project_stack_after == project_stack_before].
```

#### AC-PER-640.4 — No session value in a stack

- **Criterion:** After a scripted run that changes selection, view, tool settings, playback and onion skin, no entry of any undo or redo stack holds a session value: the number of session values found in the stacks is 0. Fails when any stack entry carries a selection, view, tool-setting, playback or onion-skin value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scripted run that changes selection, view, tool settings, playback and onion skin")].
do := [run_script("session_changes")].
expect := [session_values_in_stacks == 0].
```

### REQ-PER-641 — Each branch has its own undo stack, and an entry changes only the branches it names

- **Statement:** The branch an actor has bound to a document selects that document's undo stack; undo and redo change only the branches named by their entry; a document entry names document branches and never the `project` branch; switching bindings does not affect the previous branch's stack; and an agent cannot reach another branch's undo stack.
- **Priority:** must

#### AC-PER-641.1 — Bound branch's stack is used

- **Criterion:** After an actor binds branch B of a document, `cmd:history.undo` of that document acts on the undo stack of B, and the undo stacks of every other branch of the document are unchanged. Fails when the stack used is not the stack of B, or when the undo stack of any other branch changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with branches A and B, each with undo entries")].
do := [bind(actor, branch("B"), document), cmd:history.undo(document)].
expect := [stack_used_by_undo == undo_stack(branch("B")), undo_stacks_of_other_branches_after == undo_stacks_of_other_branches_before].
```

#### AC-PER-641.2 — Only named branches change

- **Criterion:** Undo and redo change only the branches named by their entry: after `cmd:history.undo` and `cmd:history.redo` of a document, the head of every branch the entry does not name equals its head before the command. Fails when the head of any branch the entry does not name changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with three branches and an undo entry that names branch A")].
do := [cmd:history.undo(document), cmd:history.redo(document)].
expect := [heads_of_unnamed_branches_after == heads_of_unnamed_branches_before].
```

#### AC-PER-641.3 — Document entries never name the project branch

- **Criterion:** Every move of every entry of a document stack names a branch of that document, and none names the `project` branch. Fails when an entry of a document stack holds a move for the `project` branch or for a branch of another document.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("scripted run of document edits on two documents, each with branches")].
do := [run_script("document_edits")].
expect := [entries_moving_project_branch == 0, entries_moving_other_document_branches == 0].
```

#### AC-PER-641.4 — Switching bindings leaves the previous stack alone

- **Criterion:** After an actor switches its binding from branch A to branch B and runs `cmd:history.undo`, the undo stack of A equals its value before the switch, and the undo stacks of all other branches are unchanged. Fails when the undo changes the stack of A or of any branch other than B.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with branches A and B, each with undo entries, actor bound to A")].
do := [bind(actor, branch("B"), document), cmd:history.undo(document)].
expect := [undo_stack_of_previous_branch_after == undo_stack_of_previous_branch_before, stacks_of_other_branches_after == stacks_of_other_branches_before].
```

#### AC-PER-641.5 — An agent cannot reach another branch's stack

- **Criterion:** An undo issued by an agent actor on a document acts only on the undo stack of the branch bound to that agent, and the undo stack of every other branch of the document is unchanged. Fails when the agent's undo changes the undo stack of a branch not bound to it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with an agent-bound branch and a human-bound branch, both with undo entries")].
do := [cmd:history.undo(document, actor_agent)].
expect := [undo_stack_of_human_branch_after == undo_stack_of_human_branch_before, stack_used_by_agent_undo == undo_stack(agent_branch)].
```

### REQ-PER-642 — A ProjectEdit records one project revision and one project entry, and changes only the entries it lists

- **Statement:** A `ProjectEdit` command records one revision of kind `Edit` whose `moved` list is `[project]` and that moves no document branch; it pushes one entry on the actor's project stack under the same limit as a document stack; any actor holding the project-scope grant may issue it, agents included, with no agent-specific refusal; its change is visible to every actor and branch at their next command; a project entry names the `project` branch and no other; and undoing it removes only the table entries it lists.
- **Priority:** must

#### AC-PER-642.1 — A project entry names the project branch only

- **Criterion:** Every move of a `ProjectEdit` project entry names the `project` branch and no other branch, and every delta of that entry names a table entry the command listed. Fails when a move of a project entry names a branch other than `project`, or a delta names a table entry the command did not list.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with one ProjectEdit command on a listed table entry")].
do := [run_project_edit(listed_entry)].
expect := [branches_moved_by_project_entry == [project_branch()], tables_changed_by_project_entry == listed_tables(listed_entry)].
```

#### AC-PER-642.2 — One Edit revision that moves only project

- **Criterion:** A `ProjectEdit` command records exactly one new revision, of kind `Edit`, with `moved` equal to `[project]` and `undoable` true, and no document head changes. Fails when the number of revisions recorded is not one, when `moved` is not `[project]`, when `undoable` is false, or when any document head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with one document and a library table")].
do := [run_project_edit(listed_entry)].
expect := [revisions_created == 1, kind_of_new_revision == Edit(), moved_of_new_revision == [project_branch()], undoable_of_new_revision == true, document_heads_after == document_heads_before].
```

#### AC-PER-642.3 — One project entry, under the same limit

- **Criterion:** A `ProjectEdit` command pushes exactly one entry on the actor's project stack, and that stack never holds more entries than the undo limit: its length after the command is the smaller of its length before plus one and the undo limit. Fails when the length after the command is not `min(length before + 1, undo limit)`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor whose project undo stack holds the undo limit of entries")].
do := [run_project_edit(listed_entry)].
expect := [project_stack_length_after == min(project_stack_length_before + 1, undo_limit(actor))].
```

#### AC-PER-642.4 — Any grant holder, agents included, may issue it

- **Criterion:** A `ProjectEdit` command issued by any actor that holds the project-scope grant is accepted, agent actors included: its result is `Ok` for a human actor and for an agent actor holding that grant. Fails when an actor holding the grant receives an error result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with a human actor and an agent actor, both holding the project-scope grant")].
do := [run_project_edit(listed_entry, human_actor), run_project_edit(listed_entry, agent_actor)].
expect := [is_ok(result(1)), is_ok(result(2))].
```

#### AC-PER-642.5 — A project-scope change is visible at the next command

- **Criterion:** After a `ProjectEdit` changes a table entry, every actor and every branch reads the changed value at its next command. Fails when any actor or branch reads the value from before the change at its next command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("two actors on two branches of one project with a library table entry")].
do := [run_project_edit(entry, new_value), read_project_entry_by_all_actors_and_branches(entry)].
expect := [array.all(values_read_after_change, V => V == new_value)].
```

#### AC-PER-642.6 — Undoing a project entry removes only what it lists

- **Criterion:** Undoing a project entry changes only the table entries that the entry lists, and entries that other actors changed since are not touched. Fails when the undo changes a table entry the undone entry does not list, or changes an entry another actor changed since.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project entries of actor A on tables T1 and T2, then actor B changes an entry of table T3")].
do := [cmd:history.undo(null)].
expect := [array.all(changed_table_entries_by_undo, E => array.any(listed_entries(undone_entry), Same(E))), entries_changed_by_other_actors_after == entries_changed_by_other_actors_before].
```

### REQ-PER-643 — The class of a project-scope command, its project entry and the group of a multi-document revision

- **Statement:** Every command whose target is a project-scope table has class `ProjectEdit` and an undoable revision; a `ProjectEdit` that changes a project-scope table pushes exactly one undo entry on the project stack; a revision that moved several documents sets `group = Some(r)` on the entry of each of them; and `previous(b)` of a move of an undoable revision is never `None`, and a baseline revision is never undoable.
- **Priority:** must

#### AC-PER-643.1 — Project-scope table commands are ProjectEdit and undoable

- **Criterion:** Every command whose target is a project-scope table (section 2.1) has class `ProjectEdit`, and its revision has `undoable` true. Fails when such a command has a class other than `ProjectEdit`, or its revision has `undoable` false.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_scope_table_command,
        holds(command_class(C) == ProjectEdit() and undoable(revision_of(C)))).
evidence := universal.
```

#### AC-PER-643.2 — One project entry per project-table change

- **Criterion:** A `ProjectEdit` command that changes a project-scope table pushes exactly one undo entry on the project stack. Fails when the number of entries pushed on the project stack by such a command is not one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, project_table_change_command,
        holds(pushed_project_entries(C) == 1)).
evidence := universal.
```

#### AC-PER-643.3 — Group of a multi-document revision

- **Criterion:** A revision that moved two or more documents sets `group = Some(r)` on the entry of each of them, where `r` is that revision, so that undo takes the step as one. Fails when an entry of such a revision has a group other than `Some(r)`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, undoable_revision,
        holds(array.len(moved_documents(R)) > 1)
        => holds(array.all(moved_documents(R), D => group_of_entry(R, D) == Some(R)))).
evidence := universal.
```

#### AC-PER-643.4 — Previous of a move is None only for a non-undoable baseline

- **Criterion:** For an undoable revision, `previous(b)` of each of its moves is not `None`; a revision whose kind is `Baseline` is never undoable. Fails when an undoable revision has a move whose `previous` is `None`, or a baseline revision is undoable.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, revision,
        holds(undoable(R))
        => holds(array.all(moves_of(R), M => previous(M) \== None())))
    & all(R, revision,
        holds(kind(R) == Baseline())
        => holds((\+ undoable(R)))).
evidence := [universal, universal].
```

### REQ-PER-644 — The project stack is separate, a project undo conflict changes nothing, and NoEntry or Edit commands that change project content

- **Statement:** The project undo stack of an actor's session is separate from the document stacks; an undo of a project entry is refused with `err:history.project_conflict` and changes nothing when another actor has changed a listed table entry; a `NoEntry` command that changes project content records its revision with `undoable` false and pushes no entry; and an `Edit` revision that also moved the `project` branch is undoable for its document part.
- **Priority:** must

#### AC-PER-644.1 — Project stack separate from document stacks

- **Criterion:** After a `ProjectEdit` and an `Edit` command, the project undo stack holds the project entry, no document stack holds a project entry, and the project stack holds no document entry. Fails when a project entry appears on a document stack, or a document entry appears on the project stack.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("one document and one project-scope table, no undo entries yet")].
do := [run_project_edit(listed_entry), run_document_edit(document)].
expect := [project_entries_on_document_stacks == 0, document_entries_on_project_stack == 0, project_entries_on_project_stack == 1].
```

#### AC-PER-644.2 — Undo of a project entry refused on conflict

- **Criterion:** An undo of a project entry is refused with `err:history.project_conflict` and changes nothing when another actor has changed a table entry the entry lists after the entry was recorded. Fails when the undo succeeds, returns another code, or changes any table entry or head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project entry of actor A on a listed table entry, then actor B changes that table entry")].
do := [cmd:history.undo(null)].
expect := [result(1) == Err("history.project_conflict"), project_state_after == project_state_before].
```

#### AC-PER-644.3 — NoEntry project change is recorded undoable false

- **Criterion:** A command that changes project content and is `NoEntry` by the class table records its revision with `undoable` false and pushes no undo entry. Fails when its revision is recorded with `undoable` true, or any undo entry is pushed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("NoEntry command that changes project content")].
do := [run_noentry_project_change()].
expect := [undoable_of_new_revision == false, undo_entries_pushed == 0].
```

#### AC-PER-644.4 — Edit that moved the project branch is undoable for its document part

- **Criterion:** An `Edit` revision that also moved the `project` branch is undoable for its document part: `cmd:history.undo` of its document restores the document values and document heads before the revision, and leaves the `project` head where it is. Fails when the undo restores a different document value or head, or moves the `project` head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("Edit revision that changed a document and moved the project branch by a counter")].
do := [cmd:history.undo(document)].
expect := [document_values_after == document_values_before_revision, project_head_after == project_head_before_undo].
```

### REQ-PER-645 — Undo, redo and goto of a project entry

- **Statement:** `cmd:history.undo` with `document` null pops the newest entry of the actor's project undo stack and returns `err:history.nothing_to_undo` when that stack is empty; it is refused with `err:history.project_conflict` when a listed table entry no longer holds its `after` value; otherwise it applies the `before` values and moves the `project` head to `e.previous`; redo mirrors it with the `after` values; and `cmd:history.goto` with `document` null steps the project stack.
- **Priority:** must

#### AC-PER-645.1 — Undo pops the newest project entry

- **Criterion:** `cmd:history.undo` with `document` null pops the newest entry of the actor's project undo stack: the popped entry is the newest entry before the command, and the project undo length falls by one. Fails when another entry is popped, or the length does not fall by one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor with three project entries on the project undo stack")].
do := [cmd:history.undo(null)].
expect := [popped_project_entry == newest_project_entry_before, project_undo_length_after == project_undo_length_before - 1].
```

#### AC-PER-645.2 — Empty project stack refuses undo

- **Criterion:** `cmd:history.undo` with `document` null on an empty project undo stack returns `err:history.nothing_to_undo` and changes no state. Fails when it returns another result or changes any state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor with an empty project undo stack")].
do := [cmd:history.undo(null)].
expect := [result(1) == Err("history.nothing_to_undo"), state_after == state_before].
```

#### AC-PER-645.3 — Project conflict refuses undo and changes nothing

- **Criterion:** A project entry undo is refused with `err:history.project_conflict` when a table entry it lists no longer holds its recorded `after` value, and changes nothing. Fails when the undo applies, or when any table entry or head changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project entry whose listed table entry was changed by another actor after it was recorded")].
do := [cmd:history.undo(null)].
expect := [result(1) == Err("history.project_conflict"), state_after == state_before].
```

#### AC-PER-645.4 — Successful project undo applies before values and moves the head

- **Criterion:** A project entry undo that succeeds sets each listed table entry to its `before` value and moves the `project` head to `e.previous`. Fails when a listed entry keeps its `after` value, or the `project` head is not `e.previous`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project entry whose listed table entries still hold their after values")].
do := [cmd:history.undo(null)].
expect := [listed_entries_after == before_values_of_entry, project_head_after == previous_of_entry].
```

#### AC-PER-645.5 — Redo of a project entry applies after values

- **Criterion:** Redo of a project entry applies each listed table entry's `after` value. Fails when a listed entry holds its `before` value after the redo.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project entry that was undone and whose listed table entries hold their before values")].
do := [cmd:history.redo(null)].
expect := [listed_entries_after == after_values_of_entry].
```

#### AC-PER-645.6 — Goto with document null steps the project stack

- **Criterion:** `cmd:history.goto` with `document` null steps the project undo stack to the given position and changes no document stack. Fails when the project undo length after the goto differs from the position, or any document stack changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project undo stack with four entries, two of them undone")].
do := [cmd:history.goto(null, target_position)].
expect := [project_undo_length_after == target_position, document_stacks_after == document_stacks_before].
```

#### AC-PER-645.7 — Edit > Undo sends the active document or null

- **Criterion:** The application's Edit > Undo sends `Some(active document)` when the newest entry of the active document's stack was issued after the newest project entry (by `issued_at`, then revision id), and `None()` otherwise. Fails when the payload differs from this rule in any undo state.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, undo_state,
        holds(app.edit_undo_document(S) == (history.issued_after(history.newest_document_entry(S), history.newest_project_entry(S)) -> Some(active_document(S)) ; None()))).
evidence := universal.
```

### REQ-PER-646 — Live rooms: undo and redo of shared branches, and the rebuild outside a room

- **Statement:** On a shared branch of a live room, undo and redo are `cmd:live.undo` and `cmd:live.redo`, which are selective per actor and create revisions of kind `Undo`; `history.undo`, `history.redo`, `history.goto` and `history.configure` on a shared branch are refused by the live gate; and, outside a room, the rebuild of a branch with revisions of several actors keeps only the opening actor's revisions newer than the newest revision of every other actor.
- **Priority:** must

#### AC-PER-646.1 — Live undo and redo create Undo revisions

- **Criterion:** On a shared branch of a live room, undo and redo are `cmd:live.undo` and `cmd:live.redo`: each creates revisions of kind `Undo` and changes no revision of another actor. Fails when undo on a shared branch uses `cmd:history.undo`, when a created revision is not of kind `Undo`, or when a revision by another actor is changed.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("live room with a shared branch holding revisions of two actors")].
do := [cmd:live.undo(actor_a, shared_document), cmd:live.redo(actor_a, shared_document)].
expect := [array.all(kinds_of_revisions_created, K => K == Undo()), revisions_of_other_actors_changed == 0].
```

#### AC-PER-646.2 — History commands refused by the live gate on a shared branch

- **Criterion:** `cmd:history.undo`, `cmd:history.redo`, `cmd:history.goto` and `cmd:history.configure` on a shared branch of a live room are refused by the live gate with `err:live.not_in_room`, and change no state. Fails when any of the four succeeds on the shared branch, returns another code, or changes any state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("live room with a shared branch")].
do := [cmd:history.undo(shared_document), cmd:history.redo(shared_document), cmd:history.goto(shared_document, 0), cmd:history.configure(shared_document, limit.per_undo_limit_min)].
expect := [result(1) == Err("live.not_in_room"), result(2) == Err("live.not_in_room"), result(3) == Err("live.not_in_room"), result(4) == Err("live.not_in_room"), state_after == state_before].
```

#### AC-PER-646.3 — Rebuild outside a room keeps only the opening actor's newer revisions

- **Criterion:** Outside a room, the rebuild of a branch that has revisions of several actors keeps only the opening actor's revisions that are newer than the newest revision of every other actor. Fails when a revision of another actor is kept in the rebuilt stack, or when an opening actor's revision newer than that newest revision is dropped.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch with revisions of an opening actor and of another actor interleaved, opened outside a room")].
do := [project.open()].
expect := [array.all(revisions_in_rebuilt_stack, R => actor_of(R) == opening_actor), rebuilt_stack_revisions == opening_revisions_newer_than_newest_other_revision].
```

### REQ-PER-647 — Revision entries: one entry per moved document, group None for one branch, one delta per document change

- **Statement:** An undoable revision of kind `Edit`, `Transaction`, `Merge` or `Revert` that moves documents gives each moved document's undo stack one entry, whose moves are the `UndoMove`s of that document's branches in `r.moved`; a revision that moved one document branch sets `group = None` on its entry; and each `EntityChange` of a document gives one delta with the change's `before` and `after` values.
- **Priority:** must

#### AC-PER-647.1 — One entry per moved document

- **Criterion:** For an undoable revision of kind `Edit`, `Transaction`, `Merge` or `Revert` that moves documents, each moved document's undo stack receives exactly one entry for it, whose moves are the `UndoMove`s of that document's branches in `r.moved`. Fails when a moved document's undo stack receives zero or two entries for the revision, or an entry's moves are not those branches' moves.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("undoable revisions of kinds Edit, Transaction, Merge and Revert, each moving one or more documents")].
do := [run_revisions(revisions)].
expect := [array.all(moved_documents_of_revisions, D => entries_pushed_for_document(D) == 1), moves_of_entries == document_branch_moves_in_moved].
```

#### AC-PER-647.2 — Group None for a single-branch revision

- **Criterion:** For an undoable revision that moved one document branch, the entry has `group = None`. Fails when its group is `Some` of any revision.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("undoable revision that moved one document branch")].
do := [run_revision()].
expect := [group_of_entry == None()].
```

#### AC-PER-647.3 — One delta per document change

- **Criterion:** For each `EntityChange` of an undoable revision whose key is a document, the entry carries one delta whose `before` is the change's `before` and whose `after` is the change's `after`. Fails when a document change has no delta, or a delta's `before` or `after` differs from its change's values.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("undoable revision with document EntityChange entries")].
do := [run_revision()].
expect := [array.len(deltas_of_entry) == array.len(document_entity_changes(revision)), array.all(document_entity_changes(revision), C => array.any(deltas_of_entry, D => before_of_delta(D) == before_of_change(C) and after_of_delta(D) == after_of_change(C)))].
```

### REQ-PER-648 — Fast-forward entry: one move, label, no group, unchanged registry, not rebuilt

- **Statement:** `cmd:branch.fast_forward` pushes one entry with one move `(target, before = h_t, after = h_s)`, label `Promote branch`, `group = None` and one delta for the document; it leaves the registry unchanged; and after a save and reopen neither the promote entry nor any entry below it is rebuilt.
- **Priority:** must

#### AC-PER-648.1 — Promote entry shape

- **Criterion:** `cmd:branch.fast_forward` pushes one undo entry with one move `(target, before = h_t, after = h_s)`, label `Promote branch`, `group = None` and one delta for the document. Fails when the entry's move is not `(target, h_t, h_s)`, its label is not `Promote branch`, its group is not `None`, or it does not carry exactly one delta.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("target branch and source branch of one document")].
do := [cmd:branch.fast_forward(target_branch, source_branch)].
expect := [pushed_entries == 1, move_of_entry == move(target_branch, head_target_before, head_source), label_of_entry == "Promote branch", group_of_entry == None(), array.len(deltas_of_entry) == 1].
```

#### AC-PER-648.2 — Fast-forward leaves the registry unchanged

- **Criterion:** `cmd:branch.fast_forward` leaves the registry unchanged: the project scope, the branch definitions, the document list and every id counter are equal before and after. Fails when any of them differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("target branch and source branch of one document")].
do := [cmd:branch.fast_forward(target_branch, source_branch)].
expect := [project_scope_after == project_scope_before, branch_definitions_after == branch_definitions_before, document_list_after == document_list_before, id_counters_after == id_counters_before].
```

#### AC-PER-648.3 — Promote entry and entries below it are not rebuilt on reopen

- **Criterion:** After the project is saved and reopened, neither the `Promote branch` entry nor any entry below it is rebuilt: the rebuilt undo stack holds no entry at or below the promote entry. Fails when the rebuilt stack holds the promote entry or an entry below it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project whose checked-out branch has undo entries below a fast-forward entry")].
do := [project.save_and_close(), project.open()].
expect := [array.len(rebuilt_entries_at_or_below_promote()) == 0].
```

### REQ-PER-649 — Undo and redo steps: stack, values, heads, redo push and result

- **Statement:** `cmd:history.undo` acts on the undo stack of the branch `b` bound to the envelope's actor for the document, returns `err:history.nothing_to_undo` on an empty stack, applies the `before` values of the popped entries, sets each moved head to its `before` revision with reason `Undo`, pushes the popped entries onto the document's redo stack, and returns `Ok` with `affected`, the label and the new head of `b`; `cmd:history.redo` on an empty redo stack returns `err:history.nothing_to_redo`.
- **Priority:** must

#### AC-PER-649.1 — Undo acts on the bound branch's stack

- **Criterion:** `cmd:history.undo` acts on the undo stack of the branch `b` bound to the envelope's actor for the document, and on no other stack. Fails when the popped entry comes from the undo stack of any branch other than `b`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("actor bound to branch B of a document with undo entries on branches A and B")].
do := [cmd:history.undo(document)].
expect := [stack_popped_from == undo_stack(bound_branch(actor, document))].
```

#### AC-PER-649.2 — Empty undo stack refuses undo

- **Criterion:** `cmd:history.undo` on an empty undo stack returns `err:history.nothing_to_undo` and changes no state. Fails when it returns any other result or changes any state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document whose bound branch has an empty undo stack")].
do := [cmd:history.undo(document)].
expect := [result(1) == Err("history.nothing_to_undo"), state_after == state_before].
```

#### AC-PER-649.3 — Undo applies before values to the working state

- **Criterion:** `cmd:history.undo` applies the `before` values of the deltas of its popped entries to the working state of each document. Fails when a document's value in the working state after the undo differs from the `before` value of its delta.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with one undo entry whose deltas hold before values")].
do := [cmd:history.undo(document)].
expect := [array.all(deltas_of_popped_entries, D => working_value_after(key_of(D)) == before_of_delta(D))].
```

#### AC-PER-649.4 — Undo sets each moved head to its before revision

- **Criterion:** `cmd:history.undo` sets `head(m.branch)` to `m.before` for every move `m` of the popped entries, with a `RefUpdate` of reason `Undo` whose expected old value is `m.after.id`. Fails when a moved head is not its `before` revision, or its `RefUpdate` has another reason or another expected old value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with an undo entry that moves two branches")].
do := [cmd:history.undo(document)].
expect := [array.all(moves_of_popped_entries, M => head_after(branch_of(M)) == before_of(M) and refupdate_reason_of(branch_of(M)) == Undo() and refupdate_expected_old_of(branch_of(M)) == id_of(after_of(M)))].
```

#### AC-PER-649.5 — Popped entries go to the redo stack

- **Criterion:** `cmd:history.undo` pushes each popped entry onto the redo stack of its document. Fails when a popped entry is not on the redo stack of its document after the undo.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with two undo entries on the bound branch")].
do := [cmd:history.undo(document)].
expect := [array.all(popped_entries, E => array.any(redo_stack_after(document), Same(E)))].
```

#### AC-PER-649.6 — Undo returns Ok with affected, label and new head

- **Criterion:** `cmd:history.undo` returns `Ok` whose `affected` is the popped entry's `affected`, whose label is that entry's label, and whose head is the new head of `b`. Fails when the result is not `Ok`, or any of the three differs from its expected value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with one undo entry on the bound branch")].
do := [cmd:history.undo(document)].
expect := [is_ok(result(1)), field(result(1), "affected") == affected_of(popped_entry), field(result(1), "label") == label_of(popped_entry), field(result(1), "head") == head_after(bound_branch)].
```

#### AC-PER-649.7 — Redo on an empty redo stack is refused

- **Criterion:** `cmd:history.redo` on an empty redo stack returns `err:history.nothing_to_redo` and changes no state. Fails when it returns another result or changes any state.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document whose bound branch has an empty redo stack")].
do := [cmd:history.redo(document)].
expect := [result(1) == Err("history.nothing_to_redo"), state_after == state_before].
```

### REQ-PER-650 — Redo restores post-command values; goto positions are 0 to the stack total

- **Statement:** `cmd:history.redo` leaves the document values equal to the post-command values with each moved head at its `after` revision; every goto position from 0 to the undo length plus the redo length inclusive is not refused with `err:history.position_out_of_range`; and a goto position below 0 or above that total returns `err:history.position_out_of_range`.
- **Priority:** must

#### AC-PER-650.1 — Redo restores post-command values and after heads

- **Criterion:** `cmd:history.redo` leaves the document values equal to the post-command values, and moves each moved head to the `after` revision of its move. Fails when a document value differs from its post-command value, or a moved head differs from its `after` revision.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, redo_case,
        holds(document_values(cmd:history.redo(R)) == post_command_values(R)
              and array.all(moves_of_redo_entry(R), M => head_of(branch(M), cmd:history.redo(R)) == after(M)))).
evidence := universal.
```

#### AC-PER-650.2 — Valid goto positions are not refused

- **Criterion:** For `cmd:history.goto`, every position `P` with `0 =< P =< undo length + redo length` is not refused with `err:history.position_out_of_range`. Fails when such a position is refused with that code.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, goto_case,
        holds(0 =< position(C) and position(C) =< array.len(undo_of(C)) + array.len(redo_of(C)))
        => holds(cmd:history.goto(C) \== Err("history.position_out_of_range"))).
evidence := universal.
```

#### AC-PER-650.3 — Out-of-range goto is refused

- **Criterion:** `cmd:history.goto` with a position below 0 or above the undo length plus the redo length returns `err:history.position_out_of_range`. Fails when such a goto returns any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, goto_case,
        holds(position(C) < 0 or position(C) > array.len(undo_of(C)) + array.len(redo_of(C)))
        => holds(cmd:history.goto(C) == Err("history.position_out_of_range"))).
evidence := universal.
```

### REQ-PER-651 — New edit after undo: linear discard, non-linear parked branch, registry move, cleared redo

- **Statement:** A new undoable revision after an undo keeps the discarded revisions in the DAG until compaction; in non-linear mode the discarded path becomes a `history/<n>` branch whose base and head are the discarded tip, listed by `qry:branch.list` and checkable only by its own document; the same command moves the `project` branch for the registry change; and the redo stack is cleared.
- **Priority:** must

#### AC-PER-651.1 — Discarded revisions stay in the DAG in linear mode

- **Criterion:** In linear mode, the revisions discarded by a new edit after an undo remain in the revision DAG until compaction decides they are unreachable. Fails when a discarded revision leaves the DAG before compaction.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document in linear mode with an undo followed by a new edit that discards revisions")].
do := [cmd:history.undo(document), run_edit(document)].
expect := [array.all(discarded_revisions, R => revision_in_dag(R))].
```

#### AC-PER-651.2 — Parked branch base and head are the discarded tip

- **Criterion:** In non-linear mode, the `history/<n>` branch created by a new edit after an undo has its `base` and its head equal to the tip of the discarded path. Fails when either differs from that tip.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document in non-linear mode with an undo followed by a new edit")].
do := [cmd:history.undo(document), run_edit(document)].
expect := [base_of_parked_branch == discarded_tip, head_of_parked_branch == discarded_tip].
```

#### AC-PER-651.3 — Parked branch is listed and checkable by its own document only

- **Criterion:** The parked `history/` branch appears in `qry:branch.list` and can be checked out by its own document, and a checkout by another document is refused. Fails when it is not listed, its own document's checkout fails, or another document's checkout succeeds.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with a parked history branch, and a second document")].
do := [cmd:branch.checkout(document, parked_branch), cmd:branch.checkout(other_document, parked_branch)].
expect := [listed_by_branch_list(parked_branch) == true, is_ok(result(1)), is_err(result(2))].
```

#### AC-PER-651.4 — The same command moves the project branch and the document

- **Criterion:** The command of a new edit that parks the discarded path moves the `project` branch for the registry change and moves the document to the new edit. Fails when the project branch does not move in that command, or the document does not move to the new edit in it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("non-linear document after an undo")].
do := [run_edit(document)].
expect := [project_branch_moved_by_command == true, document_head_moved_to_new_edit == true].
```

#### AC-PER-651.5 — Redo stack cleared after parking

- **Criterion:** In non-linear mode, the redo stack is cleared by the new edit that parks the discarded path. Fails when the redo stack holds any entry after the command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document in non-linear mode with one undone entry")].
do := [run_edit(document)].
expect := [redo_stack_length_after == 0].
```

### REQ-PER-652 — Limit removal and goto steps

- **Statement:** When a push exceeds the undo limit the oldest entry is removed from the front; the siblings of a removed group entry leave the other stacks in the same transition; the revisions a removed entry named stay in the DAG and the store while the entry can no longer be undone; `cmd:history.goto` moves the active stack to the given position; and a goto whose step fails applies no step.
- **Priority:** must

#### AC-PER-652.1 — Oldest entry removed when the limit is exceeded

- **Criterion:** When a push exceeds the undo limit, the oldest entry of the undo stack is removed from the front, and the undo length after the push equals the undo limit. The release of its deltas from memory is not observable and is not checked here. Fails when the removed entry is not the oldest entry before the push, or the undo length after the push differs from the undo limit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("undo stack at the limit")].
do := [run_edit(document)].
expect := [entry_removed == oldest_entry_before, undo_length_after == undo_limit(document)].
```

#### AC-PER-652.2 — Group siblings removed in the same transition

- **Criterion:** When the removed entry has a group `Some(r)`, its siblings with the same `r` are removed from the undo stacks of the other moved documents in the same transition, so that no group is undone in part. Fails when a sibling with the same group remains in any other stack after the transition.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("multi-document revision entries at the limit")].
do := [run_edit_over_documents(documents)].
expect := [siblings_of_removed_group_remaining == 0].
```

#### AC-PER-652.3 — Revisions of a removed entry stay in the DAG and store

- **Criterion:** An entry removed by the limit leaves the revisions it named in the DAG and in the store, and the entry can no longer be undone. Fails when a revision it named leaves the DAG or the store, or the entry is still in an undo stack.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("undo stack at the limit with a known oldest entry")].
do := [run_edit(document), undo_until_empty(document)].
expect := [revisions_named_by_removed_entry_in_dag == true, entry_in_undo_stack(removed_entry) == false].
```

#### AC-PER-652.4 — Goto moves the active stack to the position

- **Criterion:** `cmd:history.goto` moves the active stack to the given position: after a goto to position P the undo stack holds P entries. Fails when the undo length after the command differs from P.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with undo and redo entries")].
do := [cmd:history.goto(document, target_position)].
expect := [undo_length_after == target_position].
```

#### AC-PER-652.5 — A failing goto step applies nothing

- **Criterion:** When a step of `cmd:history.goto` fails, no step is applied: all steps apply, or none. Fails when a goto that returns an error leaves any step applied.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("goto whose second step fails")].
do := [cmd:history.goto(document, target_position)].
expect := [is_err(result(1)), state_after == state_before].
```

### REQ-PER-653 — Revert: restored value as a new revision, and the refusal codes

- **Statement:** A successful `cmd:revision.revert` restores the document value before the chosen revision as a new revision on the branch; a revision not reachable from the branch head, or one that did not change the document, is refused with `err:revision.not_found`; and a later change to the document on the branch is refused with `err:revision.not_head` with no change to the head.
- **Priority:** must

#### AC-PER-653.1 — Successful revert restores the value as one new revision

- **Criterion:** A successful `cmd:revision.revert` restores the document value of the branch to its value before the chosen revision, as one new revision on the branch. Fails when the document value at the new head differs from the value before the revision, or the number of revisions added is not one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, revert_history,
        holds(cmd:revision.revert(H) == Ok())
        => holds(document_value_at_head(H) == document_value_before_revision(H) and revision_count_delta(H) == 1)).
evidence := universal.
```

#### AC-PER-653.2 — Unreachable revision refused with not_found

- **Criterion:** `cmd:revision.revert` on a revision that is not reachable from the branch head returns `err:revision.not_found`. Fails when such a revision is reverted with any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, revert_history,
        holds((\+ reachable_from_head(H)))
        => holds(cmd:revision.revert(H) == Err("revision.not_found"))).
evidence := universal.
```

#### AC-PER-653.3 — Revision that did not change the document refused with not_found

- **Criterion:** `cmd:revision.revert` on a revision that did not change the document returns `err:revision.not_found`. Fails when such a revision is reverted with any other result.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, revert_history,
        holds((\+ changed_document(H)))
        => holds(cmd:revision.revert(H) == Err("revision.not_found"))).
evidence := universal.
```

#### AC-PER-653.4 — Later change refused with not_head and no change

- **Criterion:** When a later change to the document exists on the branch, `cmd:revision.revert` returns `err:revision.not_head` and leaves the head unchanged. Fails when the result is any other value, or the head changes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(H, revert_history,
        holds(later_change_on_branch(H))
        => holds(cmd:revision.revert(H) == Err("revision.not_head") and head_after(H) == head_before(H))).
evidence := universal.
```

### REQ-PER-654 — Revert by name, inspection by name, and the revert grant

- **Statement:** A human actor reverts a resident branch of the document by naming it, without checkout; a person undoes an agent's change by naming the agent's branch, with a result equal to the revert after checkout and no change of binding; `qry:revision.list`, `qry:revision.get` and `revision.load` read a branch by name; an agent may revert only where its grants include `history.rewrite`; a branch that is not resident, or belongs to another document, is refused with `err:branch.not_resident`; an unloaded ancestor gives `err:branch.history_not_loaded`; an unloaded revision or `pre_root` gives `err:revision.not_loaded`; and a successful revert creates a `Revert` revision with the listed parents, moved, inputs and `undoable` true.
- **Priority:** must

#### AC-PER-654.1 — Human reverts a resident branch by name

- **Criterion:** A human actor names a resident branch of the document in `cmd:revision.revert` and no checkout is needed: the revert succeeds without a prior `cmd:branch.checkout`. Fails when the revert of a resident branch is refused for lack of a checkout.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with a resident branch the human actor has not checked out")].
do := [cmd:revision.revert(document, resident_branch, revision)].
expect := [is_ok(result(1))].
```

#### AC-PER-654.2 — Person reverts an agent revision by naming the agent branch

- **Criterion:** A person reverts an agent revision by naming the agent's branch without checkout; the document value equals the value of the same revert done after a checkout, and the human binding is unchanged. Fails when the two document values differ, or the human binding changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent session with a committed revision on the agent branch")].
do := [cmd:revision.revert(human_actor, agent_branch, revision), checkout_then_revert(human_actor, agent_branch, revision)].
expect := [document_value_after_1 == document_value_after_2, binding_after == binding_before].
```

#### AC-PER-654.3 — Inspection reads a branch by name

- **Criterion:** `qry:revision.list`, `qry:revision.get` and `revision.load` read a branch by its name without checkout. Fails when any of them is refused for lack of a checkout.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("resident branch that is not checked out")].
do := [qry:revision.list(document, branch), qry:revision.get(document, branch, revision), revision.load(document, branch, revision)].
expect := [is_ok(result(1)), is_ok(result(2)), is_ok(result(3))].
```

#### AC-PER-654.4 — Revert allowed to an agent only with history.rewrite

- **Criterion:** An agent calls `cmd:revision.revert` only where its grants include `history.rewrite`: an agent without the grant is refused, and an agent with it succeeds. Fails when an agent without the grant reverts successfully, or an agent with the grant is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("agent without the history.rewrite grant"), fixture("agent with the history.rewrite grant")].
do := [cmd:revision.revert(agent_without_grant, document, branch, revision), cmd:revision.revert(agent_with_grant, document, branch, revision)].
expect := [is_err(result(1)), is_ok(result(2))].
```

#### AC-PER-654.5 — Non-resident or foreign branch refused

- **Criterion:** `cmd:revision.revert` on a branch that is not resident, or that belongs to another document, returns `err:branch.not_resident`. Fails when either case returns another result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch that is not resident"), fixture("resident branch of another document")].
do := [cmd:revision.revert(document, unloaded_branch, revision), cmd:revision.revert(document, branch_of_other_document, revision)].
expect := [result(1) == Err("branch.not_resident"), result(2) == Err("branch.not_resident")].
```

#### AC-PER-654.6 — Unloaded ancestor gives history_not_loaded

- **Criterion:** `cmd:revision.revert` that walks an unloaded ancestor returns `err:branch.history_not_loaded`. Fails when such a revert returns any other result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch whose ancestor history is not loaded")].
do := [cmd:revision.revert(document, branch, revision_above_unloaded_ancestor)].
expect := [result(1) == Err("branch.history_not_loaded")].
```

#### AC-PER-654.7 — Unloaded revision or pre_root gives not_loaded

- **Criterion:** `cmd:revision.revert` on a revision whose `Revision` object or `pre_root` is not loaded returns `err:revision.not_loaded`. Fails when the result is any other value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("revision whose Revision object or pre_root is not loaded")].
do := [cmd:revision.revert(document, branch, revision)].
expect := [result(1) == Err("revision.not_loaded")].
```

#### AC-PER-654.8 — Successful revert creates a Revert revision

- **Criterion:** A successful `cmd:revision.revert` creates a `Revision` of kind `Revert` on the branch, with `parents` equal to the head before, `moved` equal to the branch, `inputs` equal to the head before and the chosen revision, and `undoable` true. Fails when the kind, parents, moved, inputs or undoable of the new revision differ.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("branch with a head and a revision that changed the document")].
do := [cmd:revision.revert(document, branch, revision)].
expect := [kind_of_new_revision == Revert(), parents_of_new_revision == [head_before], moved_of_new_revision == [branch], inputs_of_new_revision == [head_before, revision], undoable_of_new_revision == true].
```

### REQ-PER-655 — Rebuild on open: walk, previous move, bounded reads, lazy stacks

- **Statement:** `project.open` rebuilds the undo stack of each reopened document's checked-out branch by following the `previous` of the branch's `BranchMove` rather than the first parent; the walk stops at the first revision whose `moved` list does not name the branch; the collected entries use the decoded `before` and `after` values of the changes; the stack of a branch not checked out is built on its first checkout or binding; and a command that does not need a stack rebuilds none.
- **Priority:** must

#### AC-PER-655.1 — Checked-out branch's stack rebuilt on open

- **Criterion:** `project.open` rebuilds the undo stack of the checked-out branch of each reopened document, with the length it had before the close up to the limit. Fails when a reopened document's checked-out branch has no rebuilt stack, or a rebuilt length differs from the pre-close length capped at the limit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("saved project with two documents, each with a checked-out branch and undo entries")].
do := [project.save_and_close(), project.open()].
expect := [array.all(reopened_documents, D => rebuilt_stack_length(checked_out_branch(D)) == min(undo_length_before_close(D), undo_limit(D)))].
```

#### AC-PER-655.2 — Walk follows previous of the BranchMove

- **Criterion:** The next revision in the rebuild walk is the `previous` of the `BranchMove` of `b` in the revision, not the first element of its `parents`. Fails when the walk's next revision is the first parent of a revision where it differs from the `previous` of that `BranchMove`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("revision whose first parent differs from the previous of its BranchMove of the checked-out branch")].
do := [project.save_and_close(), project.open()].
expect := [next_walked_revision == previous_of_branch_move(revision, branch)].
```

#### AC-PER-655.3 — Walk stops at a revision that does not name the branch

- **Criterion:** The rebuild walk stops at the first revision whose `moved` list does not name the branch `b`, and walks no revision beyond it. Fails when a revision beyond the first one whose `moved` list does not name `b` is walked or collected.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("chain of revisions of branch b with a revision below the newest entries whose moved list does not name b")].
do := [project.save_and_close(), project.open()].
expect := [walk_stop_revision == first_revision_not_naming_branch, revisions_walked_beyond_stop == 0].
```

#### AC-PER-655.4 — Entries use decoded before and after values

- **Criterion:** The entries of the rebuilt stack use the decoded `before` and `after` values of the changes of the collected revisions. Fails when a rebuilt delta's `before` or `after` differs from the decoded value of its change.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("saved project with undoable revisions whose changes are stored")].
do := [project.save_and_close(), project.open()].
expect := [array.all(rebuilt_deltas, D => before_of_delta(D) == decoded_before_of(D) and after_of_delta(D) == decoded_after_of(D))].
```

#### AC-PER-655.5 — Stack of an unchecked-out branch built on first checkout

- **Criterion:** The undo stack of a branch that is not checked out is built on its first checkout or binding in the session, with the same read bound. Fails when the stack is built before the first checkout or binding, or is built with a different read bound.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open project with a branch that is not checked out")].
do := [cmd:branch.checkout(document, branch_b)].
expect := [stack_built_before_first_checkout == false, stack_built_on_checkout == true, read_bound_of_stack == limit.per_dag_walk_max].
```

#### AC-PER-655.6 — A command that does not need a stack rebuilds none

- **Criterion:** A command that does not need an undo stack rebuilds none: `qry:branch.list` on an open project reports zero stacks rebuilt. Fails when a stack is rebuilt by that command.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open project with branches that are not checked out")].
do := [qry:branch.list(document)].
expect := [stacks_rebuilt == 0].
```

### REQ-PER-656 — Reopened state: no stack in the store, counts up to the limit, redo empty in linear mode, parked branches survive, history recoverable

- **Statement:** Saving a project writes no undo or redo stack to the store; after a reopen the rebuilt length is the smaller of the undoable revisions above the stop and the limit; a linear-mode reopen leaves every redo stack empty; non-linear parked branches survive a close and reopen; the restored counts are at most the limit; and history beyond the limit is recoverable by checkout of a `history/` branch or by `qry:revision.list`.
- **Priority:** must

#### AC-PER-656.1 — No undo or redo stack written to the store

- **Criterion:** Saving a project writes no undo stack and no redo stack to the store. Fails when the store receives an undo stack or a redo stack.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("open project with undo and redo stacks")].
do := [cmd:project.save()].
expect := [undo_stacks_written_to_store == 0, redo_stacks_written_to_store == 0].
```

#### AC-PER-656.2 — Rebuilt length is min(n, limit)

- **Criterion:** A project with no fast-forward entry, reopened, has a rebuilt undo stack of `min(n, limit)` entries, where `n` is the number of undoable revisions on the chain of the branch above the stop. Fails when the rebuilt length differs from `min(n, limit)`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with n undoable revisions on the checked-out branch and no fast-forward entry")].
do := [project.save_and_close(), project.open()].
expect := [rebuilt_length == min(undoable_revisions_on_chain, undo_limit(document))].
```

#### AC-PER-656.3 — Linear-mode reopen leaves redo empty

- **Criterion:** After a project is closed and reopened in linear mode, every redo stack is empty. Fails when any redo stack holds an entry after the reopen.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("linear-mode project with a non-empty redo stack")].
do := [project.save_and_close(), project.open()].
expect := [redo_stacks_after_reopen == array.empty()].
```

#### AC-PER-656.4 — Non-linear parked branches survive reopen

- **Criterion:** Non-linear parked `history/` branches survive a close and reopen of the project. Fails when a parked branch present before the close is absent after the reopen.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("non-linear project with a parked history branch")].
do := [project.save_and_close(), project.open()].
expect := [parked_branches_after_reopen == parked_branches_before_close].
```

#### AC-PER-656.5 — Restored counts are at most the limit

- **Criterion:** The undo and redo counts restored by the rebuild on reopen are at most the undo limit, for a project whose history is beyond the limit. Fails when a restored count exceeds the limit.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project whose history is beyond the limit")].
do := [project.save_and_close(), project.open()].
expect := [undo_count_after_reopen =< undo_limit(document), redo_count_after_reopen =< undo_limit(document)].
```

#### AC-PER-656.6 — History beyond the limit is recoverable

- **Criterion:** Each revision beyond the limit is recoverable by `qry:revision.list` or by `cmd:branch.checkout` of a `history/` branch that holds it. Fails when a revision beyond the limit is in neither the query result nor a checked-out history branch.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project with history beyond the limit")].
do := [qry:revision.list(document, branch), cmd:branch.checkout(document, history_branch)].
expect := [array.all(revisions_beyond_limit, R => array.any(revisions_listed_by_query, Same(R)) or array.any(revisions_of_history_branch, Same(R)))].
```

### REQ-PER-657 — Walk bounds, stack size, and configure pushes no entry

- **Statement:** The rebuild walk reads at most `limit.per_dag_walk_max` revisions and collects the most recent undoable revisions up to the limit, walking and skipping an unundoable revision that names the branch; a stack holds at most `limit` undo entries after every transition; and `cmd:history.configure` is a `NoEntry` command that pushes no undo entry.
- **Priority:** must

#### AC-PER-657.1 — Walk bounded and collects the newest undoable revisions

- **Criterion:** The rebuild walk visits at most `limit.per_dag_walk_max` revisions and collects the most recent `limit` undoable revisions it walks; a revision with `undoable` false that names the branch is walked and not collected. Fails when the walk visits more than `limit.per_dag_walk_max` revisions, collects a revision other than the newest undoable walked revisions up to the limit, or collects an unundoable revision naming the branch.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, rebuild_walk,
        holds(array.len(walked(W)) =< limit.per_dag_walk_max)
        & holds(collected(W) == newest_undoable(walked(W), limit_of(W)))
        & holds(array.all(unundoable_naming_branch(W), R => array.any(walked(W), Same(R)) and (\+ array.any(collected(W), Same(R)))))).
evidence := universal.
```

#### AC-PER-657.2 — Undo stack holds at most limit entries

- **Criterion:** After every transition, an undo stack holds at most `limit` undo entries. Fails when the number of undo entries of a stack exceeds its limit. The Arc-sharing of the entries with the revisions read is not checked here.
- **Verification:** property
- **Class:** exact

```formal
statement := all(K, undo_stack,
        holds(array.len(undo_entries(K)) =< limit_of_stack(K))).
evidence := universal.
```

#### AC-PER-657.3 — Configure is NoEntry and pushes no entry

- **Criterion:** `cmd:history.configure` is a `NoEntry` command and pushes no undo entry. Fails when its class is not `NoEntry`, or it pushes an undo entry.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, configure_case,
        holds(command_class(cmd:history.configure(C)) == NoEntry() and pushed_entry_count(cmd:history.configure(C)) == 0)).
evidence := universal.
```

### REQ-PER-658 — Configure, baseline, failing transaction and limit one

- **Statement:** `cmd:history.configure` changes the cursor's `limit` and `non_linear` to the given values, and lowering `limit` drops the oldest entries of every stack of the document; a baseline is never in an undo stack and undoing the first entry above it reaches the baseline head; a transaction with a failing sub-command creates no revision and no entry; and with an undo limit of one, each new edit replaces the single entry.
- **Priority:** must
[checks: AC-PER-658.1, AC-PER-658.2, AC-PER-657.3]

#### AC-PER-658.1 — Configure sets limit and non_linear

- **Criterion:** `cmd:history.configure` changes the cursor's `limit` and `non_linear` to the values given. Fails when either value after the command differs from the value given.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with the default limit and linear mode")].
do := [cmd:history.configure(document, new_limit, new_non_linear)].
expect := [limit_after == new_limit, non_linear_after == new_non_linear].
```

#### AC-PER-658.2 — Lowering limit drops the oldest entries of every stack

- **Criterion:** Lowering `limit` with `cmd:history.configure` drops the oldest entries of every undo stack of the document, so that each stack keeps its newest entries up to the new limit. Fails when any undo stack of the document holds more entries than the new limit, or keeps an entry older than a retained one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with several branches whose undo stacks exceed the new limit")].
do := [cmd:history.configure(document, new_limit, non_linear_before)].
expect := [array.all(branches_of_document, B => array.len(undo_stack_after(B)) =< new_limit), array.all(branches_of_document, B => undo_stack_after(B) == newest_entries(undo_stack_before(B), new_limit))].
```

#### AC-PER-658.3 — Baseline is never in an undo stack

- **Criterion:** A baseline is never in an undo stack, and the first entry above a baseline undoes to the baseline head. Fails when a baseline revision appears in any undo stack, or undoing the first entry above a baseline leaves a head different from the baseline head.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document created by document.create with one edit on top of the baseline")].
do := [cmd:history.undo(document)].
expect := [baseline_in_any_undo_stack == false, head_after_undo == baseline_head].
```

#### AC-PER-658.4 — Failing transaction leaves no revision and no entry

- **Criterion:** A transaction with a failing sub-command fails as a whole: it creates no revision and pushes no undo entry. Fails when any revision is created, any undo entry is pushed, or the transaction result is not an error.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("transaction whose second sub-command fails")].
do := [cmd:txn.apply(transaction)].
expect := [is_err(result(1)), revisions_created == 0, undo_entries_pushed == 0].
```

#### AC-PER-658.5 — Undo limit of one keeps one entry

- **Criterion:** With an undo limit of one, the undo stack holds one entry after each edit, so that each new edit replaces the entry; one undo then restores the state before the second edit, and one redo restores the state after it. Fails when the undo stack holds more or fewer than one entry after an edit, or one undo and one redo do not restore those states.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("document with undo limit one")].
do := [run_edit(document, edit_1), run_edit(document, edit_2), cmd:history.undo(document), cmd:history.redo(document)].
expect := [array.all(undo_lengths_after_each_edit, L => L == 1), state_after_undo == state_after_edit_1, state_after_redo == state_after_edit_2].
```

### REQ-PER-659 — Rebuild on open reads at most limit.per_dag_walk_max Revision objects

- **Statement:** The rebuild of the undo stacks on `project.open` reads at most `limit.per_dag_walk_max` `Revision` objects.
- **Priority:** must

#### AC-PER-659.1 — Revision objects read on open are bounded

- **Criterion:** The rebuild on open reads at most `limit.per_dag_walk_max` `Revision` objects. Fails when a reopen reads more `Revision` objects than that bound.
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-OPEN-HIST".
unit := "Revision object read".
threshold := at_most(limit.per_dag_walk_max).
given := [fixture("project with a long undo chain on each open document")].
expect := [revision_objects_read_on_open =< limit.per_dag_walk_max].
```

### TEST-PER-640 — Undo and redo replay nothing, create no revision and hold no session values

- **Verifies:** AC-PER-640.1, AC-PER-640.2, AC-PER-640.3, AC-PER-640.4
- **Method:** integration

### TEST-PER-641 — Branch stacks, bindings and agent reach

- **Verifies:** AC-PER-641.1, AC-PER-641.2, AC-PER-641.3, AC-PER-641.4, AC-PER-641.5
- **Method:** integration

### TEST-PER-642 — ProjectEdit revision, entry, grants and visibility

- **Verifies:** AC-PER-642.1, AC-PER-642.2, AC-PER-642.3, AC-PER-642.4, AC-PER-642.5, AC-PER-642.6
- **Method:** integration

### TEST-PER-643 — Entry class, group and previous (formal)

- **Verifies:** AC-PER-643.1, AC-PER-643.2, AC-PER-643.3, AC-PER-643.4
- **Method:** property

### TEST-PER-644 — Project stack separation, conflicts and NoEntry project changes

- **Verifies:** AC-PER-644.1, AC-PER-644.2, AC-PER-644.3, AC-PER-644.4
- **Method:** integration

### TEST-PER-645 — Project undo, redo and goto

- **Verifies:** AC-PER-645.1, AC-PER-645.2, AC-PER-645.3, AC-PER-645.4, AC-PER-645.5, AC-PER-645.6, AC-PER-645.7
- **Method:** integration

### TEST-PER-646 — Live rooms and the rebuild outside a room

- **Verifies:** AC-PER-646.1, AC-PER-646.2, AC-PER-646.3
- **Method:** integration

### TEST-PER-647 — Revision entries

- **Verifies:** AC-PER-647.1, AC-PER-647.2, AC-PER-647.3
- **Method:** integration

### TEST-PER-648 — Fast-forward entry

- **Verifies:** AC-PER-648.1, AC-PER-648.2, AC-PER-648.3
- **Method:** integration

### TEST-PER-649 — Undo and redo steps

- **Verifies:** AC-PER-649.1, AC-PER-649.2, AC-PER-649.3, AC-PER-649.4, AC-PER-649.5, AC-PER-649.6, AC-PER-649.7
- **Method:** integration

### TEST-PER-650 — Redo values and goto positions (formal)

- **Verifies:** AC-PER-650.1, AC-PER-650.2, AC-PER-650.3
- **Method:** property

### TEST-PER-651 — New edit after undo and parked branches

- **Verifies:** AC-PER-651.1, AC-PER-651.2, AC-PER-651.3, AC-PER-651.4, AC-PER-651.5
- **Method:** integration

### TEST-PER-652 — Limit removal and goto steps

- **Verifies:** AC-PER-652.1, AC-PER-652.2, AC-PER-652.3, AC-PER-652.4, AC-PER-652.5
- **Method:** integration

### TEST-PER-653 — Revert result and refusal codes (formal)

- **Verifies:** AC-PER-653.1, AC-PER-653.2, AC-PER-653.3, AC-PER-653.4
- **Method:** property

### TEST-PER-654 — Revert by name, inspection and refusals

- **Verifies:** AC-PER-654.1, AC-PER-654.2, AC-PER-654.3, AC-PER-654.4, AC-PER-654.5, AC-PER-654.6, AC-PER-654.7, AC-PER-654.8
- **Method:** integration

### TEST-PER-655 — Rebuild walk on open and lazy stacks

- **Verifies:** AC-PER-655.1, AC-PER-655.2, AC-PER-655.3, AC-PER-655.4, AC-PER-655.5, AC-PER-655.6
- **Method:** integration

### TEST-PER-656 — Reopened state and history beyond the limit

- **Verifies:** AC-PER-656.1, AC-PER-656.2, AC-PER-656.3, AC-PER-656.4, AC-PER-656.5, AC-PER-656.6
- **Method:** integration

### TEST-PER-657 — Walk bounds, stack size and configure (formal)

- **Verifies:** AC-PER-657.1, AC-PER-657.2, AC-PER-657.3
- **Method:** property

### TEST-PER-658 — Configure, baseline, failing transaction and limit one

- **Verifies:** AC-PER-658.1, AC-PER-658.2, AC-PER-658.3, AC-PER-658.4, AC-PER-658.5
- **Method:** integration

### TEST-PER-659 — Rebuild read count (counted)

- **Verifies:** AC-PER-659.1
- **Method:** perf-regression

## 7. Invariants

### INV-PER-007 — Undo entries chain

- **Statement:** For each stack, every entry's move on a branch `b` has `before` equal to the `after` of the entry below it in the undo list that moved `b`, or to the revision the stack was rebuilt from (the `previous` of the oldest retained entry's move, which is the revision at which the rebuild stopped or the one beyond the `limit`).
- **Verification:** property

```formal
statement := all(K, undo_stack,
        all(E, undo_entry, all(M, undo_move,
            holds(array.any(entries_of(K), Same(E)) and array.any(moves_of(E), Same(M)))
            => holds((has_entry_below_moving(K, E, branch(M)) and before(M) == after_of_entry_below(K, E, branch(M)))
                or before(M) == rebuilt_from(K, branch(M)))))).
evidence := universal.
```

### INV-PER-011 — Undo never moves the project branch

- **Statement:** No undo entry names the `project` branch, and no `history.undo`, `history.redo` or `history.goto` changes the head of the `project` branch.
- **Verification:** static-analysis

```formal
statement := all(E, undo_entry,
        all(M, undo_move,
            holds(array.any(moves_of(E), Same(M)))
            => holds(branch(M) \== project_branch())))
    & all(C, history_command,
        holds(project_head(after_command(C)) == project_head(before_command(C)))).
evidence := [static("history-undo.md sections 3.1 and 4"), static("history-undo.md sections 3.1 and 4")].
```

## 8. Configuration commands

`history.configure { document, limit, non_linear }` changes the cursor's `limit` and `non_linear` (ASE preferences
`undo.limit` and `undo.non_linear`). Lowering `limit` drops the oldest entries of every stack of the document. The
command is `NoEntry`.

## 9. Errors

`err:history.nothing_to_undo`, `err:history.nothing_to_redo`, `err:history.position_out_of_range`,
`err:history.limit_invalid`, `err:revision.not_head`, `err:revision.not_found`, `err:revision.not_loaded`,
`err:branch.history_not_loaded`, `err:branch.not_resident` (all in `errors.md`).

## 10. Edge cases

- **Undo past a baseline.** The baseline has `undoable = false`, so it is never in a stack; the first entry above a
  baseline undoes to the baseline head.
- **Undo across bindings.** Undo acts on the stack of the branch the calling actor has bound at the time of the call;
  switching bindings and undoing does not affect the previous branch's stack (H4).
- **Undo of a transaction with a failing sub-command.** The transaction fails as a whole (ARCH REQ-ARCH-031); it has no
  revision and no entry.
- **Limit one.** A stack of one entry: each new edit replaces the entry; undo once, redo once.
- **Entry after a registry change.** A `Registry` revision between two edits does not appear in any stack; undoing the
  later edit restores only its document values, and the branch created by the registry change remains.
[checks: AC-PER-658.3, AC-PER-641.4, AC-PER-658.4, AC-PER-658.5]

## 11. Platform, security, testing

- Undo values are `Arc`-shared; the memory bound is `limit` times the changed sub-values (AC-PERF-023.3: the retained bytes of a history never exceed the sum of what each step newly allocated), and the budgets are the byte figures of AC-PERF-023.1 (100 entries, at most 256 MiB on `HW-A` and `HW-B`) and AC-PERF-023.2 (1000 entries, at most 512 MiB) (ADR-1643 item 34). [checks: AC-PERF-023.1, AC-PERF-023.2, AC-PERF-023.3]
- An agent cannot reach another branch's stack. Undo is by document, and the agent's document is the one bound to its
  checked-out branch (MCP REQ-MCP-027).
- TEST-PER-040 to TEST-PER-046 in `tests.md`.
[checks: PC-C4-18, AC-PER-641.5]

## 12. Acceptance criteria

REQ-PER-040 to REQ-PER-046 (§4 to §6); INV-PER-007 and INV-PER-011 (§7). INV-PER-004 is stated in `revisions-branches.md` §13.

## References

- ASE parity source for operation classes and limits: `editor/pixel-editor/parity/part-d-session.md` §4 (this repository).
- pixel editor user documentation on undo history, https://www.pixel-editor.org/docs/undo/ (behaviour cited by the parity matrix; the
  page itself is not normative for this specification).
