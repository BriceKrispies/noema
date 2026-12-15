# EDIT `conflict.*` commands and queries

Owner: EDIT (namespace `conflict`, contracts §9.1). Command enum `Command::Conflict(ConflictCommand)`. The data model and
the resolution table are in `model.md` §7; the detection algorithm is in `reconciliation.md`. Conflicts are never
created by a command in this namespace; they are created only by reconciliation, so `conflict.*` commands only resolve.

## 1. Payload types

### type:ConflictCommand — Payload enum of the `conflict` namespace

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum ConflictCommand {
    Keep { project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> },
    Reanchor { project: Id<Project>, document: Id<Document>, conflict: Id<Conflict>, candidate: EditAnchor },
    Discard { project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> },
    Bake { project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> },
    Reconcile { project: Id<Project>, document: Id<Document> },
}
```

### type:ConflictQuery — Payload enum of the `conflict` queries

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub enum ConflictQuery {
    List { project: Id<Project>, document: Id<Document>, layer: Option<Id<OverrideLayer>> },
    Get { project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> },
    Preview { project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> },
}
```

### type:ConflictSummary — One row of `qry:conflict.list`

- **Owner:** EDIT

```rust
#[derive(Clone, Debug, PartialEq)]
pub struct ConflictSummary {
    pub conflict: Id<Conflict>,
    pub layer: Id<OverrideLayer>,
    pub entry: OverrideEntryKey,
    pub kind: ConflictKind,
    pub acknowledged: bool,
    pub candidate_count: u32,
    pub bakeable: bool,          // the answer of the table in model.md §7.1 for this payload
}
```

`ConflictResolution` (model.md §7) is the typed form of the four resolving commands; `Keep`, `Reanchor`, `Discard` and `Bake`
map to it one-to-one. `ConflictCommand::Reconcile` has no resolution.

## 2. Commands

"Gates" in the Errors lines below are the standard gates of `overrides-commands.md` (`err:validate.project_not_open`, `err:project.not_found`,
`err:document.not_found`). Every command of this file runs reconciliation and may therefore also return `err:validate.id_exhausted`
(reconciliation.md §1); no command here has a conflict-count refusal (ADR-0518).

### cmd:conflict.keep — Acknowledge a conflict

- **Satisfies:** REQ-EDIT-014
- **Gating:** REQ-EDIT-012, REQ-EDIT-014, REQ-EDIT-018, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> }`.
- **Result:** `EditReceipt::Reconciled { changed, conflicts_opened: 0, conflicts_closed }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:conflict.not_found`, `err:override.pixel_mode_mismatch` and `err:override.pixel_outside_view` (kind `ViewChanged` only, step 1 below), `err:validate.id_exhausted` (derived: the preamble of this file says every command runs reconciliation, which can return it).
- **Undo:** restores the previous `acknowledged` flag and, for `ViewChanged`, the previous `view_hash` and state.
- **Surfaces:** MCP `conflict_keep`; CLI `eidovra conflict keep`. UI: `ui:control.generation_params.conflict_keep` (the "Keep" button of the Conflicts section of `ui:panel.generation_params`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ conflict.exists(State, Document, Conflict)` | `err:conflict.not_found` | `REQ-EDIT-014` |
| 6 | `conflict.kind(State, Document, Conflict) == 'ViewChanged' and keep.view_mode_differs(State, Document, Conflict)` | `err:override.pixel_mode_mismatch` | `AC-EDIT-018.6`, `AC-EDIT-014.6` |
| 7 | `conflict.kind(State, Document, Conflict) == 'ViewChanged' and keep.covered_pixel_outside_view(State, Document, Conflict)` | `err:override.pixel_outside_view` | `AC-EDIT-014.6` |
| 8 | `alloc.exhausted(State, Replica, keep.new_id_count(State, Document, Conflict))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 9 | `true` | `ok(conflict.keep_state(State, Document, Conflict), Reconciled(keep.changed(State, Document, Conflict), 0, keep.closed(State, Document, Conflict)), [])` | `AC-EDIT-014.3`, `REQ-EDIT-014` |

Algorithm by kind (model.md §7.1):
1. If the kind is `ViewChanged`: the command refuses with `err:override.pixel_mode_mismatch` when the sprite's colour mode
   differs from the payload's mode, and with `err:override.pixel_outside_view` (`x`, `y` of the first covered pixel outside the
   new view, in raster order) when a covered pixel lies outside `ViewState::view_width` × `view_height`. Otherwise it sets the
   entry's payload `view_hash` to the current `view_hash` of its binding, then runs reconciliation. The entry resolves and
   becomes Active; its conflict closes.
2. If the kind is `SurfaceStretched`: the conflict closes and the entry's `record.surface` extent is re-baselined to the
   current extent (reconciliation.md §5, ADR-0511). Reconciliation then finds the entry resolved and unstretched.
3. Otherwise: set `acknowledged = true`. Run reconciliation. A `Parked` entry stays parked until its anchor resolves.

Keep is a decision by the author that the current state is intended. It never deletes data.

### cmd:conflict.reanchor — Move an entry to a candidate anchor

- **Satisfies:** REQ-EDIT-014, REQ-EDIT-002
- **Gating:** REQ-EDIT-002, REQ-EDIT-011, REQ-EDIT-012, REQ-EDIT-014, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, conflict: Id<Conflict>, candidate: EditAnchor }`.
- **Result:** `EditReceipt::Reconciled { changed: true, conflicts_opened: 0, conflicts_closed: 1 }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:conflict.not_found`, `err:conflict.candidate_invalid` (the candidate is not in `candidates` of the conflict; or the kind does not offer re-anchoring (model.md §7.1); or the candidate no longer resolves; or the candidate's compatibility with the payload fails (model.md §6.2)), `err:validate.id_exhausted` (derived: the preamble of this file says every command runs reconciliation, which can return it).
- **Undo:** restores the entry's previous anchor, record and state, and the conflict.
- **Surfaces:** MCP `conflict_reanchor`; CLI `eidovra conflict reanchor --candidate <index>`. UI: `ui:control.generation_params.conflict_reanchor` (the candidate list of the Conflicts section of `ui:panel.generation_params`, with thumbnails from the preview; §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ conflict.exists(State, Document, Conflict)` | `err:conflict.not_found` | `REQ-EDIT-014` |
| 6 | `\+ conflict.candidate_in_list(State, Document, Conflict, Candidate) or \+ conflict.offers_reanchor(State, Document, Conflict) or \+ conflict.candidate_resolves(State, Document, Candidate) or \+ conflict.candidate_compatible(State, Document, Conflict, Candidate) or conflict.reanchor_leaves_unresolved(State, Document, Conflict, Candidate)` | `err:conflict.candidate_invalid` | `AC-EDIT-014.2`, `INV-EDIT-005` |
| 7 | `alloc.exhausted(State, Replica, conflict.reanchor_new_id_count(State, Document, Conflict))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 8 | `true` | `ok(conflict.reanchored_state(State, Document, Conflict, Candidate), Reconciled(true, 0, 1), [])` | `REQ-EDIT-014`, `REQ-EDIT-002` |

Algorithm:
1. The candidate must equal one element of `conflict.candidates` under the canonical equality of model.md §5 (canonical form of `EditAnchor`).
2. Replace the entry's `anchor` with the candidate. Replace `record` by the record of the candidate's current resolution (including `raw` when the candidate is a Surface anchor on a `Mesh`-bodied generated node).
3. Set the entry Active and remove the conflict. Run reconciliation; it must resolve the entry (INV-EDIT-005). If it does not, the command is an internal error and is refused without change.

Re-anchoring does not change the payload. For `Surface` anchors the candidate keeps the same `(u, v)`, so the edit keeps its surface
coordinates on the new node (ADR-0502).

### cmd:conflict.discard — Remove the entry of a conflict

- **Satisfies:** REQ-EDIT-014, REQ-EDIT-022
- **Gating:** REQ-EDIT-012, REQ-EDIT-014, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> }`.
- **Result:** `EditReceipt::Reconciled { changed: true, conflicts_opened: 0, conflicts_closed: 1 }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:conflict.not_found`, `err:validate.id_exhausted` (derived: the preamble of this file says every command runs reconciliation, which can return it).
- **Undo:** restores the entry, its record, its state and the conflict with its candidates, preview and `last_good`.
- **Surfaces:** MCP `conflict_discard`; CLI `eidovra conflict discard`. UI: `ui:control.generation_params.conflict_discard` (the "Discard" button of the Conflicts section of `ui:panel.generation_params`, which asks for confirmation).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ conflict.exists(State, Document, Conflict)` | `err:conflict.not_found` | `REQ-EDIT-014` |
| 6 | `alloc.exhausted(State, Replica, conflict.discard_new_id_count(State, Document, Conflict))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 7 | `true` | `ok(conflict.discarded_state(State, Document, Conflict), Reconciled(true, 0, 1), [])` | `REQ-EDIT-014`, `REQ-EDIT-022` |

Algorithm: remove the entry from its layer and the conflict from `document.conflicts`. Run reconciliation (it changes nothing else).

### cmd:conflict.bake — Materialize a parked or stretched entry into authored data

- **Satisfies:** REQ-EDIT-014, REQ-EDIT-020
- **Gating:** REQ-EDIT-012, REQ-EDIT-014, REQ-EDIT-020, REQ-EDIT-022, REQ-EDIT-023, REQ-EDIT-024, REQ-EDIT-025, REQ-EDIT-026
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> }`.
- **Result:** `EditReceipt::Baked { baked_nodes, layers_removed: 0, detached: None }` (bake.md §5).
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found, err:document.not_open` (the standard gates), `err:conflict.not_found`, `err:conflict.not_bakeable` (the kind is not bakeable for this payload, model.md §7.1), `err:bake.shared_node`, `err:bake.hash_mismatch`, `err:bake.limit_exceeded`, `err:override.output_unavailable` (the effective asset of the node needs a generator output that is not stored), `err:validate.id_exhausted` (the reconciliation after the bake, §2 preamble).
- **Undo:** restores every node, layer, cel and binding the bake changed, and the conflict and entry.
- **Surfaces:** MCP `conflict_bake`; CLI `eidovra conflict bake`. UI: `ui:control.generation_params.conflict_bake` (the "Bake" button of the Conflicts section of `ui:panel.generation_params`, shown only for bakeable kinds).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059`, `persistence/commands-project-document.md` section 1 rule 1 |
| 5 | `\+ conflict.exists(State, Document, Conflict)` | `err:conflict.not_found` | `REQ-EDIT-014` |
| 6 | `\+ conflict.is_bakeable(State, Document, Conflict)` | `err:conflict.not_bakeable` | `AC-EDIT-014.1` |
| 7 | `conflict.node_shared(State, Document, Conflict) or \+ conflict.node_has_mesh(State, Document, Conflict)` | `err:bake.shared_node` | `AC-EDIT-014.4` |
| 8 | `conflict.baseline_output_missing(State, Document, Conflict)` | `err:override.output_unavailable` | `AC-EDIT-023.4` |
| 9 | `conflict.bake_closure_exceeds_nodes(State, Document, Conflict)` | `err:bake.limit_exceeded` | `REQ-EDIT-023` |
| 10 | `conflict.exactness_fails(State, Document, Conflict)` | `err:bake.hash_mismatch` | `AC-EDIT-014.4` |
| 11 | `alloc.exhausted(State, Replica, conflict.bake_new_id_count(State, Document, Conflict))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 12 | `true` | `ok(conflict.baked_state(State, Document, Conflict, Replica), Baked(conflict.stored_count(State, Document, Conflict), 0, None()), [])` | `REQ-EDIT-014`, `REQ-EDIT-020` |

The algorithm is bake.md §5 and uses `last_good` for the payload.

### cmd:conflict.reconcile — Run reconciliation on a document

- **Satisfies:** REQ-EDIT-012
- **Gating:** REQ-EDIT-012, REQ-EDIT-022, REQ-EDIT-024, REQ-EDIT-025
- **Effects:** none
- **Limits:** none
- **Payload:** `{ project: Id<Project>, document: Id<Document> }`.
- **Result:** `EditReceipt::Reconciled { changed, conflicts_opened, conflicts_closed }`.
- **Errors:** `err:validate.project_not_open`, `err:project.not_found`, `err:document.not_found` (the standard gates), `err:validate.id_exhausted` (the preamble of this file: every command runs reconciliation; derived, see the ledger).
- **Undo:** restores the previous layers and conflicts if `changed` was `true`.
- **Surfaces:** MCP `conflict_reconcile`; CLI `eidovra conflict reconcile`. UI: none, because reconciliation runs automatically after every relevant transition (reconciliation.md §1); the command serves automation and replay.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `project.exists(State, Project) and \+ project.open.exists(State, Project)` | `err:validate.project_not_open` | `ADR-0210` |
| 2 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 3 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 4 | `reconcile.changes(State, Document) and alloc.exhausted(State, Replica, reconcile.new_id_count(State, Document))` | `err:validate.id_exhausted` | `AC-EDIT-012.4` |
| 5 | `\+ reconcile.changes(State, Document)` | `ok(State, Reconciled(false, 0, 0), [])` | `INV-EDIT-007`, `AC-EDIT-012.1` |
| 6 | `true` | `ok(reconcile.state(State, Document), Reconciled(true, reconcile.opened(State, Document), reconcile.closed(State, Document)), [])` | `REQ-EDIT-012`, `REQ-EDIT-022` |

Algorithm: `reconcile_document` (reconciliation.md §1) with the current inputs. Idempotent: a second run has `changed = false` and allocates
no ids (INV-EDIT-007).

## 3. Queries

### qry:conflict.list — List conflicts

- **Satisfies:** REQ-EDIT-013
- **Gating:** REQ-EDIT-013, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, layer: Option<Id<OverrideLayer>> }`.
- **Result:** `Vec<ConflictSummary>` in ascending conflict id order, (`type:ConflictSummary`; `bakeable` is the answer of the table in model.md §7.1 for this payload).
- **Errors:** `err:project.not_found`, `err:document.not_found`, `err:override.layer_not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `conflict.layer_filter_absent(State, Document, Layer)` | `err:override.layer_not_found` | `REQ-EDIT-013` |
| 4 | `true` | `ok(conflict.summaries(State, Document, Layer))` | `REQ-EDIT-013`, `AC-EDIT-013.3` |

### qry:conflict.get — Read one conflict

- **Satisfies:** REQ-EDIT-013, REQ-EDIT-015
- **Gating:** REQ-EDIT-013, REQ-EDIT-015, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> }`.
- **Result:** the `Conflict` value (model.md §7), with `last_good` included.
- **Errors:** `err:conflict.not_found`, `err:project.not_found`, `err:document.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `\+ conflict.exists(State, Document, Conflict)` | `err:conflict.not_found` | `REQ-EDIT-013` |
| 4 | `true` | `ok(conflict.value(State, Document, Conflict))` | `REQ-EDIT-013`, `REQ-EDIT-015` |

### qry:conflict.preview — Preview of one conflict

- **Satisfies:** REQ-EDIT-015
- **Gating:** REQ-EDIT-015, REQ-EDIT-024, REQ-EDIT-025
- **Limits:** none
- **Parameters:** `{ project: Id<Project>, document: Id<Document>, conflict: Id<Conflict> }`.
- **Result:** `ConflictPreview` (model.md §7). Stored with the conflict, so the query is a read; it does not recompute the tree.
- **Errors:** `err:conflict.not_found`, `err:project.not_found`, `err:document.not_found`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ project.exists(State, Project)` | `err:project.not_found` | `ADR-0210` |
| 2 | `\+ document.stored.exists(State, Project, Document)` | `err:document.not_found` | `ADR-0210` |
| 3 | `\+ conflict.exists(State, Document, Conflict)` | `err:conflict.not_found` | `REQ-EDIT-015` |
| 4 | `true` | `ok(conflict.preview_of(State, Document, Conflict))` | `REQ-EDIT-015` |

## 4. Surfaces summary

| Command | MCP tool | CLI |
|---|---|---|
| `cmd:conflict.keep` | `conflict_keep` | `eidovra conflict keep` |
| `cmd:conflict.reanchor` | `conflict_reanchor` | `eidovra conflict reanchor` |
| `cmd:conflict.discard` | `conflict_discard` | `eidovra conflict discard` |
| `cmd:conflict.bake` | `conflict_bake` | `eidovra conflict bake` |
| `cmd:conflict.reconcile` | `conflict_reconcile` | `eidovra conflict reconcile` |

Queries: `conflict_list`, `conflict_get`, `conflict_preview`.
