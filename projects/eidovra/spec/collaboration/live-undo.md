# Per-actor selective undo on a shared branch

Owner: COL. Decisions: ADR-1603 (undo as new commands, the revision kind `Undo`), ADR-1610 (who may undo). Model:
[index.md](index.md). Basis: `persistence/diff-merge.md` §3 (the three-way table), `persistence/history-undo.md` (classes,
H7, H9), `persistence/replay-determinism.md` (inputs and replay).

## 1. What undoing my change means

Several people edit one shared branch. Undo must not revert other people's work, and it must not move the branch head back
(that would discard every later revision of everyone). So undo on a shared branch is **selective**: it removes the effect of
one revision `T` that the calling actor authored, and keeps everything that anyone did after `T`, as one **new** revision on top.

Precisely: for each document `d` that `T` changed, with `before(T, d)` the value of `d` in `T.pre_root`, `after(T, d)` its value
in `T.root` and `current(d)` its value at the shared head now, the undone value is the three-way merge of
`diff-merge.md` §3 with

| Merge input | Value |
|---|---|
| base | `after(T, d)` |
| ours | `current(d)` |
| theirs | `before(T, d)` |

Read through the merge table, row by row, this means:

| What happened to a key since `T` | Undo result | Why |
|---|---|---|
| nobody changed the key after `T` (ours = base) | `before(T)` of the key: `T`'s change is reverted | "only theirs changed" |
| `T` did not change the key (theirs = base) | `current`: someone else's later change stays | "only ours changed" |
| someone changed the key after `T` to a value different from both | **conflict** `BothModified`: refused | the later change cannot be kept and `T` reverted at once |
| someone changed it back to `before(T)` already | `current` (= `before(T)`) | "both changed identically" |
| `T` created the key and nobody touched it since | the key is removed | "removed on theirs, ours unchanged" |
| `T` created a container and someone edited inside it since | **conflict** `ModifiedRemoved`: refused | removing it would remove the other person's edit |
| `T` removed a key | the key is restored with `before(T)` | "added on theirs" |
| `T` removed a key and someone added the same key since | **conflict** `BothAdded`, or equal: kept | ids are never reused (contracts §6.1), so this occurs only for keyed children such as names |

Project-scope tables (`history-undo.md` §2.1) are undone with the same table per table entry key (it is the rule H9 of
`history-undo.md`, generalised from "every entry still holds `after`" to the three-way table, which agrees with H9 when
`T` is the newest change of every entry it lists). The registry (branch definitions, the document list, `id_counters`) is
never changed by an undo (H7): a `Registry` or `Baseline` revision is not a target.

**Order values.** `diff-merge.md` §3 renumbers the ordering fields of a merged container `0, 1, 2, ...`. For `live.undo` and
`live.redo` that renumbering is applied to a container only when the merged ordering values of its children are not unique;
a container whose merged values are already unique keeps them. Without this exception every undo that touches a container would
rewrite the order values of siblings that other people set, and their own later undo would then find the key changed after their
revision and refuse with `BothModified`. The exception is deterministic, so replay (index.md §7.2) recomputes it, and
REQ-PER-082 (unique order values in a merged container) still holds.

**Authorization.** `live.undo` and `live.redo` need `Write(live)` and, for every document `T` changed, the write right on that
document at its scope, and for a project-scope table the write right on that table (`security/capabilities.md` §4.2, ADR-1610
item 2); a missing right is `err:permission.denied` before the decision table, and nothing about the target is revealed. A
document-scoped member (index.md §10.2) who once held a wider share therefore cannot undo, or read the label of, a change to a
document outside its view.

**All or nothing.** An undo of `T` either produces every document and table entry of the merge, or is refused with every
conflict listed, and nothing changes. A `Transaction` target is undone across all its documents in one revision or not at all.

**Redo** is the same operation applied to the revision `U` that undid `T`: it removes the effect of `U`, which re-applies `T`'s
change where nobody has changed those keys since.

**Order.** The command names its target explicitly. The interface's Undo picks the newest entry of the actor's derived undo
list (§3), so in the normal case undo is "my last change"; any older entry of the list may be undone too (selective). An
undo is decided on the room's state when it is sequenced (L4 of index.md), so a change by someone else that lands between
the click and the sequencing makes the undo conflict and refuse, never misapply.

## 2. Commands

### cmd:live.undo — Undo one of my own changes on the shared branch

- **Satisfies:** REQ-COL-014, REQ-COL-015
- **Gating:** REQ-COL-014, REQ-COL-015, REQ-COL-016, REQ-COL-002
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ document: Option<Id<Document>>, target: RevisionId }`; `document` is a document `target` changed, or `None` when `target` is a project-scope table edit on the `project` branch.
- **Result:** `{ revision: RevisionId, label: String, documents: Vec<Id<Document>> }`: the new `Undo` revision, its label, and the documents it changed.
- **Errors:** `err:live.not_in_room`, `err:revision.not_loaded`, `err:live.undo_not_own`, `err:live.undo_kind`, `err:live.undo_not_on_branch`, `err:live.undo_target_gone`, `err:live.undo_conflict`, `err:live.nothing_to_undo`, `err:live.undo_invalid`.
- **Undo:** creates a revision of kind `Undo`; the derived lists of §3 offer it for `live.redo`.
- **Surfaces:** Edit > Undo while the project is live (the interface sends `live.undo` for the newest entry of the actor's undo list); shortcut `Mod+Z`; the History panel's entry menu "Undo this change"; MCP `live_undo` (agents hold no `Write(live)` and are refused, ADR-1610); CLI `eidovra-headless live undo` (refused outside a room).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ live.in_room(State)` | `err:live.not_in_room` | `REQ-COL-002` |
| 2 | `\+ revision_index.has(State, Target)` | `err:revision.not_loaded` | `REQ-COL-014` |
| 3 | `revision.actor(State, Target) \== Actor` | `err:live.undo_not_own` | `REQ-COL-014` |
| 4 | `\+ live.undoable_kind(State, Target)` | `err:live.undo_kind` | `REQ-COL-014` |
| 5 | `\+ live.target_on_branch(State, Document, Target)` | `err:live.undo_not_on_branch` | `REQ-COL-014` |
| 6 | `live.target_documents_gone(State, Target)` | `err:live.undo_target_gone` | `REQ-COL-015` |
| 7 | `live.revert_conflicts(State, Target) \== []` | `err:live.undo_conflict` | `REQ-COL-015` |
| 8 | `live.revert_is_noop(State, Target)` | `err:live.nothing_to_undo` | `REQ-COL-015` |
| 9 | `\+ live.revert_valid(State, Target)` | `err:live.undo_invalid` | `REQ-COL-015` |
| 10 | `true` | `ok(live.reverted_state(State, Actor, Replica, Envelope, Target), live.revert_result(State, Target), [Store(live.revert_batch(State, Actor, Replica, Envelope, Target))])` | `REQ-COL-014`, `REQ-COL-015`, `REQ-COL-016` |

Definitions (§4 states them as blocks): `live.in_room(State)` holds when `State.session.live` is `Some`. `revision_index.has(State, T)`
holds when the `Revision` `T` and the document values of its `pre_root` and `root` for every document it changed are in the
`RevisionIndex` (the room loads them before the call, as a live `Merge` loads its base, `replay-determinism.md` §3 step 4; a
client predicting an undo whose target is not loaded skips the prediction, index.md §7.1). `revision.actor(State, T)` is the
`actor` field of `T`. `live.undoable_kind(State, T)` holds when `T.undoable` is true and either `T.kind` is `Edit`, `Transaction`,
`Merge` or `Revert`, or `T.kind` is `Undo` and the command of `T` is `live.redo`: an `Undo` revision that undid a change is reversed
only by `live.redo`, so `live.undo` never creates a revision that the lists of §3 do not know how to offer again.
`live.target_on_branch(State, D, T)` holds when the `moved` list of `T` names the shared branch of `D` (the `project` branch when
`D` is `None`) in `State.session.live`; it reads `T` and the session's `live` only, never a chain of revisions, because replay
(index.md §7.2) must reach the same decision from `pre_root` and `inputs` (INV-COL-005). Heads of shared branches only move forward in a room (L10), so a revision
that moved the shared branch is on its chain. `live.target_documents_gone(State, T)`
holds when a document that `T` changed is no longer in the project's document list. `live.revert_conflicts(State, T)` is the
list of `MergeConflict` of §1 over every document and table entry `T` changed, in `DiffKey` order (`diff-merge.md` §5).
`live.revert_is_noop(State, T)` holds when the merge result equals the current value of every document and table entry.
`live.revert_valid(State, T)` holds when the merged `ProjectRoot` passes the DATA validators (as `err:branch.merge_invalid`
does for a merge, `diff-merge.md` §5). `live.reverted_state` is the state with the merged values and the new revision of §4
recorded; `live.revert_batch` is its store batch (the objects and one `RefUpdate` per moved branch, reason `Commit`).

### cmd:live.redo — Redo one of my own undone changes

- **Satisfies:** REQ-COL-014, REQ-COL-015
- **Gating:** REQ-COL-014, REQ-COL-015, REQ-COL-016, REQ-COL-002
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ document: Option<Id<Document>>, target: RevisionId }`; `target` is a revision of kind `Undo` by the caller whose command is `live.undo`.
- **Result:** as `live.undo`.
- **Errors:** `err:live.not_in_room`, `err:revision.not_loaded`, `err:live.undo_not_own`, `err:live.redo_not_undo`, `err:live.undo_not_on_branch`, `err:live.undo_target_gone`, `err:live.undo_conflict`, `err:live.nothing_to_redo`, `err:live.undo_invalid`.
- **Undo:** creates a revision of kind `Undo`; the derived lists of §3 offer it for `live.undo`.
- **Surfaces:** Edit > Redo while the project is live; shortcut `Mod+Shift+Z`; MCP `live_redo` (refused for agents, ADR-1610); CLI `eidovra-headless live redo`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ live.in_room(State)` | `err:live.not_in_room` | `REQ-COL-002` |
| 2 | `\+ revision_index.has(State, Target)` | `err:revision.not_loaded` | `REQ-COL-014` |
| 3 | `revision.actor(State, Target) \== Actor` | `err:live.undo_not_own` | `REQ-COL-014` |
| 4 | `\+ live.is_undo_of_change(State, Target)` | `err:live.redo_not_undo` | `REQ-COL-014` |
| 5 | `\+ live.target_on_branch(State, Document, Target)` | `err:live.undo_not_on_branch` | `REQ-COL-014` |
| 6 | `live.target_documents_gone(State, Target)` | `err:live.undo_target_gone` | `REQ-COL-015` |
| 7 | `live.revert_conflicts(State, Target) \== []` | `err:live.undo_conflict` | `REQ-COL-015` |
| 8 | `live.revert_is_noop(State, Target)` | `err:live.nothing_to_redo` | `REQ-COL-015` |
| 9 | `\+ live.revert_valid(State, Target)` | `err:live.undo_invalid` | `REQ-COL-015` |
| 10 | `true` | `ok(live.reverted_state(State, Actor, Replica, Envelope, Target), live.revert_result(State, Target), [Store(live.revert_batch(State, Actor, Replica, Envelope, Target))])` | `REQ-COL-014`, `REQ-COL-015`, `REQ-COL-016` |

`live.is_undo_of_change(State, T)` holds when the `kind` of `T` is `Undo` and the command of `T` is `live.undo`. The other names are
those of `cmd:live.undo`.

### cmd:live.bind — Bind my documents to a branch other than the shared one, or back

- **Satisfies:** REQ-COL-010
- **Gating:** REQ-COL-010, REQ-COL-002
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document>, branch: Option<BranchId> }`; `None` restores the shared branch.
- **Result:** `{ document: Id<Document>, branch: BranchId }`: the actor's binding after the command.
- **Errors:** `err:live.not_in_room`, `err:branch.not_found`, `err:branch.document_mismatch`, `err:live.bind_not_owner`.
- **Undo:** `NoEntry`: a binding is session data (`revisions-branches.md` §12).
- **Surfaces:** the offline-conflict dialog's "Save the rest to a branch" (index.md §12, row 3) and the branch menu of the live document ("Work on my branch here"); MCP `live_bind` (refused for agents, ADR-1610); CLI `eidovra-headless live bind`.

The command is of room class `Local` (index.md §4): it changes only the caller's binding in the client's own runtime and never
reaches the room, which holds every actor bound to the shared branches (index.md §5.1, L17); a `live.bind` that is proposed anyway is
refused with `err:live.not_shareable`. The commands issued under a private binding are `Private` and are applied by the client to
its own branch, by the client's private replica (index.md §5.2).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ live.in_room(State)` | `err:live.not_in_room` | `REQ-COL-002` |
| 2 | `Branch \== None() and \+ branch.exists(State, Branch)` | `err:branch.not_found` | `REQ-COL-010` |
| 3 | `Branch \== None() and branch.document_of(State, Branch) \== Some(Document)` | `err:branch.document_mismatch` | `REQ-COL-010` |
| 4 | `Branch \== None() and branch.owner_of(State, Branch) \== Some(Actor)` | `err:live.bind_not_owner` | `REQ-COL-010` |
| 5 | `true` | `ok(live.bound_state(State, Actor, Document, Branch), live.bind_result(State, Actor, Document, Branch), [])` | `REQ-COL-010` |

`branch.owner_of(State, B)` is `BranchDef.owner` of `B`. In a hosted project a branch created by a member or agent actor has that
actor as its owner (ADR-1610 item 3). A shared branch has no owner, so it is bound only with `None`. `live.bound_state` sets `bindings[(Actor, Document)]` to `Branch`, or to the shared branch of
`Document` for `None()`.

### qry:live.undo_stack — The caller's undo and redo lists on a shared branch

- **Satisfies:** REQ-COL-016
- **Gating:** REQ-COL-016
- **Limits:** limit.per_dag_walk_max, limit.undo_status_max
- **Parameters:** `{ document: Option<Id<Document>> }`; `None` gives the lists of the `project` branch.
- **Result:** `{ undo: Vec<LiveUndoEntry>, redo: Vec<LiveUndoEntry>, complete: bool }`, newest first; `complete` is false when the walk met an unloaded revision before `limit.per_dag_walk_max` revisions or the start of the chain. Entries of revisions that changed a document outside the caller's view are left out (index.md §10.2).
- **Errors:** `err:live.not_in_room`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ live.in_room(State)` | `err:live.not_in_room` | `REQ-COL-002` |
| 2 | `true` | `ok(live.stacks(State, Actor, Document, limit.per_dag_walk_max, limit.undo_status_max))` | `REQ-COL-016` |

## 3. The derived undo and redo lists

The lists are not stored anywhere. They are a function of the shared branch's chain and the actor, so every runtime that holds
the chain computes the same lists, they survive reconnects, room restarts and the closing of the project, and two devices of one
account see one list.

### type:LiveUndoEntry

- **Owner:** COL

```rust
pub struct LiveUndoEntry {
    pub target: RevisionId,       // the revision live.undo (or live.redo) names
    pub label: String,            // the label of the change it stands for
    pub issued_at: Timestamp,     // of the revision
    pub status: UndoStatus,       // what the operation would do now (below)
}

/// Computed for the newest `limit.undo_status_max` entries of each list against the shared head; `Unknown` for older ones.
pub enum UndoStatus { Ready, Blocked { conflicts: u32 }, Unknown }
```

An entry whose operation would be `err:live.nothing_to_undo` or `err:live.nothing_to_redo` (the effect is already gone, because
someone changed the keys back identically) is a dead target: it is dropped from the lists and not shown. An entry whose operation
would be `err:live.undo_conflict` stays, marked `Blocked`, because the person may still undo it after the blocking change is
undone or after they reverse the conflict by hand. The interface's Edit > Undo sends `live.undo` for the newest entry when it is `Ready` or `Unknown`. When the newest entry
is `Blocked` it sends nothing, shows the blocking change and offers, by a second action the person confirms, the newest `Ready`
entry, so a blocked entry never swallows the shortcut and an older change is never undone without the person seeing which one.
`live.undo` and `live.redo` themselves take any entry, so the History panel can still try a blocked one.

The fold reads the actor's revisions on the chain in chronological order (oldest first). Each revision is one of three
sorts, read from its stored command (`CommandRecord`): a **change** (any undoable revision whose command is not `live.undo` or
`live.redo`), an **undo** `U` of target `T` (command `live.undo { target: T }`), or a **redo** `R` of target `U`
(command `live.redo { target: U }`).

| # | Revision by the actor | Undo list | Redo list | Ref |
|---|---|---|---|---|
| 1 | a change `D` | push `D` | cleared | `REQ-COL-016` |
| 2 | an undo `U` of `T` | remove `T` (wherever it is) | push `U` | `REQ-COL-016` |
| 3 | a redo `R` of `U` | push `R` | remove `U` (wherever it is) | `REQ-COL-016` |
| 4 | another actor's revision | unchanged | unchanged | `REQ-COL-016` |

After the fold the entries are given their `status` and dead entries are dropped (above); then the undo list keeps its newest
`UNDO_LIMIT_DEFAULT` entries (`history-undo.md` §3; the person's `history.configure`
limit when set). Row 3 is why undo after a redo works: undoing the redo revision `R` removes `R`'s effect, which is to undo `U`
again. Row 1 clears the redo list as linear undo does (`history-undo.md` §4); the undone revisions stay in history.

```noema live.stacks
def live.stacks :: app_state -> actor_id -> option(id(document)) -> int -> int -> live.undo_stacks.
live.stacks(State, Actor, Document, Max, StatusMax) :=
    Chain is live.actor_chain(State, Actor, Document, Max),
    Lists is array.fold(live.stack_step, live.lists_empty, revs(Chain)),
    live.with_status(State, LiveUndoStacks(array.take(array.reverse(undo(Lists)), live.undo_limit(State, Actor)), array.reverse(redo(Lists)), complete(Chain)), StatusMax).

def live.stack_step :: live.lists -> revision_view -> live.lists.
live.stack_step(L, R) :=
    case(live.sort_of(R), [ Change() => Lists(array.concat(undo(L), [entry(R)]), [])
                          , UndoOf(T) => Lists(array.filter(E => target(E) \== T, undo(L)), array.concat(redo(L), [entry(R)]))
                          , RedoOf(U) => Lists(array.concat(undo(L), [entry(R)]), array.filter(E => target(E) \== U, redo(L))) ]).
```

## 4. The revision of an undo or redo

The new revision `N` is an ordinary revision (`revisions-branches.md` §2) with:

| Field | Value |
|---|---|
| `kind` | `Undo` (a new variant of `RevisionKind`, ADR-1603; schema change before the cut-over of ADR-1607) |
| `pre_root` | the room's root before the command |
| `root` | the root with the merged values |
| `moved` | the shared branch of each document whose value changed, and `project` when a project-scope table changed; sorted by branch id |
| `parents` | the previous heads of the moved branches, in `moved` order |
| `inputs` | `[T]`: replay reads `before(T)` and `after(T)` from `T`'s `pre_root` and `root` (ADR-0868 is extended by ADR-1603 with this row) |
| `changes` | the entities whose object hash changed |
| `command` | the `live.undo` or `live.redo` command |
| `actor`, `replica`, `issued_at` | the proposer's actor and replica and the room's stamp (index.md §5.3) |
| `label` | `"Undo " + T.label` or `"Redo " + label of T's target`, truncated at a character boundary to `LABEL_MAX_BYTES` |
| `affected` | `T.affected` |
| `undoable` | `true` |

Replay of `N` (`replay-determinism.md` §3) loads `inputs = [T]` and the document values of `T`'s `pre_root` and `root`, and recomputes
the same merge from `pre_root(N)`; REQ-PER-096 therefore covers it, and index.md §9 needs nothing more.

A document-scoped member (index.md §10.2) may undo its own revisions: the room loads `T` and computes the revision; the
member never receives `T` or `N` as objects, only the resulting document value.

## 5. Outside a room

`live.undo`, `live.redo` and `live.bind` are refused outside a room (row 1). When a project that had live sessions is opened in the
desktop application without a room, the rebuild of `history-undo.md` §6 builds the person's undo stack of the checked-out branch
only from revisions whose `actor` is the opening actor, and it stops at the first revision (walking back from the head) whose
`actor` is another actor (ADR-1603 item 6). Head-moving undo of a change older than another person's revision would discard that
revision, so the stack never reaches past it. The person can still use `revision.revert`, or open the project live and use
`live.undo`.
