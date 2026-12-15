# Document activation and revert commands

Owner: PER. Extends `commands-project-document.md` §3 (the `document.*` namespace; payload enum `type:DocumentCommand`, variants
`Activate` and `Revert`). Requirement: REQ-PER-059 (document lifecycle commands keep the session and the project consistent).
Decisions: ADR-0022 items 4 and 5 (the shell), ADR-0869 (confirmed, no force flag), DEF-PER-R7-920 and DEF-PER-R7-921.

### cmd:document.activate — Make an open document the active document

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-PER-059
- **Effects:** none
- **Limits:** none
- **Payload:** `{ document: Id<Document> }`.
- **Result:** `()`. `SessionState.active_document` is set to `Some(document)`; setting the document that is already active
  changes nothing and succeeds. The entry of `document` in `SessionState.active` is set by `active.ensure` (`state-model.md` section 2.3), so an absent entry is the initial value and a present one is kept (ADR-1163, item 3). No store request, no revision and no undo entry.
- **Errors:** `err:document.not_found` (the document is not a document of any project), `err:document.not_open` (it is not a key of
  `SessionState.documents`).
- **Undo:** `NoEntry`.
- **Surfaces:** document tab selection (the shell issues it for every change of the active tab, ADR-0022 item 4); MCP `document_activate`; CLI `eidovra-headless document activate`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-059` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 3 | `true` | `ok(active.set(State, Document), none(), [])` | `REQ-PER-059`, `AC-PER-059.2` |

The rows follow the order of the `Errors` field (rule 7 of `commands-project-document.md` section 1). `document_exists(S, D)` holds when `D` is a document of a project in `projects(S)`. `documents(session(S))` is the map of open documents (`SessionState.documents`). `active.set(S, D)` is `S` with `active_document` set to `Some(D)` and `active` set to `active.ensure(S, D)` (`state-model.md` section 2.3, ADR-1163); when `D` is already the active document the state is unchanged, and no store request or undo entry results.

```noema active.set
def active.set :: app_state -> id(document) -> app_state.
active.set(State, D) :=
    Ens is active.ensure(State, D),
    S1 is app_state.with_session(State, session_state.with_active(session(State), Ens)),
    app_state.with_session(S1, session_state.with_active_document(session(S1), Some(D))).
```

### cmd:document.revert — Discard unsaved changes and keep the document open

- **Satisfies:** REQ-PER-059
- **Gating:** REQ-PER-044, REQ-PER-059
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `{ document: Id<Document>, confirmed: bool }`.
- **Result:** `()`. The head of the checked-out branch of the actor's binding for `document` is reset to its saved head
  (`RefUpdate` reason `Recovery`, the reset that `cmd:document.close` with `confirmed` performs), so `is_dirty` becomes false and
  the working document equals the saved head's document (INV-PER-004). The undo stack of that branch is emptied, because its
  entries name revisions that are no longer reachable from the head (as in `closed-documents.md` rule 2), and the redo stack is
  emptied. The document stays open and stays the active document if it was. The discarded revisions stay in the store until
  compaction. A document that is not dirty is not changed: the command returns `err:document.not_dirty`.
- **Errors:** `err:document.not_found`, `err:document.not_open`, `err:document.not_dirty`,
  `err:store.confirmation_required` (when `confirmed` is false), `err:document.in_use` (an agent session holds a branch of the document).
- **Undo:** `NoEntry`.
- **Surfaces:** File > Revert to saved (the shell adds the row, ADR-0022 item 5); MCP `document_revert`; CLI `eidovra-headless document revert`. Authorization: `HistoryRewrite` (the verb `revert`) and `DestructiveConfirm` (`confirmed`), so an agent is refused (SEC `capabilities.md` §4.2).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ document_exists(State, Document)` | `err:document.not_found` | `REQ-PER-059` |
| 2 | `\+ open_document.exists(State, Document)` | `err:document.not_open` | `REQ-PER-059` |
| 3 | `\+ dirty(State, Document)` | `err:document.not_dirty` | `AC-PER-059.2` |
| 4 | `Confirmed == false` | `err:store.confirmation_required` | `REQ-PER-044`, `ADR-0869` |
| 5 | `agent_holds(State, Document)` | `err:document.in_use` | `REQ-PER-059` |
| 6 | `true` | `ok(document.reverted_state(State, Document), none(), [Store(reset_recovery(Document))])` | `REQ-PER-044`, `INV-PER-004` |

The rows follow the order of the `Errors` field (rule 7 of `commands-project-document.md` section 1). `document_exists` and `documents` are as in `cmd:document.activate`. `dirty(S, D)` holds when the checked-out head of `D` on the actor's binding differs from its saved head. `agent_holds(S, D)` holds when an agent session holds a branch of `D`. `document.reverted_state(S, D)` resets the head of that branch to its saved head and empties its undo stack and its redo stack; `D` stays open and stays the active document if it was. `Store(reset_recovery(Document))` is the `RefUpdate` of reason `Recovery` in an `Append` batch, with the document id flattened (D12).

#### AC-PER-059.2 — Activation, close of the active document and revert

- **Criterion:** For 2,000 generated sessions with 1 to 8 open documents, `cmd:document.activate` of an open document sets `active_document` to it and returns `()`, of a closed document returns `err:document.not_open` and of an unknown id returns `err:document.not_found` with `active_document` unchanged; `cmd:document.open` and `cmd:document.create` leave `active_document` unchanged; `cmd:document.close` of the active document sets it to `None` and of another document leaves it unchanged; and `cmd:document.revert` with `confirmed = true` of a dirty document makes `is_dirty` false, empties its undo and redo stacks and keeps it open, of a clean document returns `err:document.not_dirty`, and with `confirmed = false` returns `err:store.confirmation_required` with the state unchanged, in 100% of cases.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, document_session,
        holds(cmd:document.activate(S, open_document(S)) == Ok()
            and active_document(next(S, cmd:document.activate(S, open_document(S)))) == Some(open_document(S)))
        & holds(cmd:document.activate(S, closed_document(S)) == Err("document.not_open")
            and active_document(next(S, cmd:document.activate(S, closed_document(S)))) == active_document(S))
        & holds(cmd:document.activate(S, unknown_document(S)) == Err("document.not_found")
            and active_document(next(S, cmd:document.activate(S, unknown_document(S)))) == active_document(S))
        & holds(active_document(next(S, cmd:document.open(S))) == active_document(S)
            and active_document(next(S, cmd:document.create(S))) == active_document(S))
        & holds(active_document(next(S, cmd:document.close(S, active_document_id(S)))) == None()
            and active_document(next(S, cmd:document.close(S, other_open_document(S)))) == active_document(S))
        & holds(cmd:document.revert(S, dirty_document(S), true) == Ok()
            and (\+ document_is_dirty(next(S, cmd:document.revert(S, dirty_document(S), true)), dirty_document(S)))
            and array.len(undo_stack(next(S, cmd:document.revert(S, dirty_document(S), true)), dirty_document(S))) == 0
            and array.len(redo_stack(next(S, cmd:document.revert(S, dirty_document(S), true)), dirty_document(S))) == 0
            and map.has(documents(session(next(S, cmd:document.revert(S, dirty_document(S), true)))), dirty_document(S)))
        & holds(cmd:document.revert(S, clean_document(S), true) == Err("document.not_dirty"))
        & holds(cmd:document.revert(S, dirty_document(S), false) == Err("store.confirmation_required")
            and (next(S, cmd:document.revert(S, dirty_document(S), false)) ~~ S))).
evidence := sampled(gen.DocumentSession(1, 8), 2000).
```
