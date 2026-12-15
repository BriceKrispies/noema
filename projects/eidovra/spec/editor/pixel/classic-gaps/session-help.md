# Parity gaps: reopening closed documents, Open Recent, crash recovery list, Help entries, full reset

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-800 to REQ-PXL-806 and TEST-PXL-800 to TEST-PXL-806. Decisions: ADR-1150.
The file `index.md` of this directory lists every gap file and the matrix rows they close. Contracts: §3 (session layer), §8 (time), §9.1
(`sprite` is an PXL namespace; `document`, `autosave` and `project` are PER's; `prefs` and `ui` are UI's).

Sources, all fetched 2026-12-07: the pixel editor Data Recovery page (https://www.pixel-editor.org/docs/data-recovery/) states that File > Open Recent >
Reopen Closed File (Ctrl+Shift+T) reopens a closed sprite, that closed sprites are kept in memory for 15 minutes by default (Edit > Preferences > Files),
that the Home tab shows a Recover Files button after an unexpected close, and that a session item is recovered by double-click or by Recover Sprite.
The Reset Preferences page (https://www.pixel-editor.org/docs/reset-preferences/) says to close the application and delete every file in the folder of
`pixel-editor.ini`. Where a page is silent the decision is Eidovra's and is marked.

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-800 | Reopen the most recent or a named closed document |
| Requirement | REQ-PXL-801 | Retention of a closed document and its undo information, with the time limit |
| Requirement | REQ-PXL-802 | Open Recent order, deduplication and limit |
| Requirement | REQ-PXL-803 | List of recoverable sessions left by a crash |
| Requirement | REQ-PXL-804 | Recovery of one listed session to the last committed batch |
| Requirement | REQ-PXL-805 | Help menu entries: a stated link or a stated refusal each |
| Requirement | REQ-PXL-806 | Full preferences reset on a fresh profile |
| Command | cmd:sprite.reopen_closed | Reopen a retained closed document |
| Query | qry:sprite.closed_documents | List the retained closed documents |
| Type | type:ClosedDocumentRecord | One retained closed document |
| Type | type:ClosedDocuments | The retained list, in session state |

## 2. Reopening a closed document

### 2.1 Session record

#### type:ClosedDocumentRecord

- **Owner:** PXL

```rust
/// Retained when a document tab is closed. Lives in SessionState (ARCH field `closed_documents`); never in a document.
pub struct ClosedDocumentRecord {
    pub serial: u64,                  // 1, 2, 3 ... per session, never reused
    pub document: Id<Document>,       // the id the document had; reopening restores it
    pub title: SmolStr,               // tab title at close
    pub untitled_index: Option<u32>,  // N of Untitled-N, kept so the title is restored (part D §3.3)
    pub closed_at: Timestamp,         // epoch ms of the closing command's tick time
    pub head: RevisionId,             // head of the checked-out branch after the optional reset of cmd:document.close
    pub saved: bool,                  // head equals the saved head; always true after a close with `confirmed` of a dirty document
    pub undo_entries: u32,            // entries in the retained undo stack; 0 when the close discarded a dirty head
}
```

#### type:ClosedDocuments

- **Owner:** PXL

```rust
pub const CLOSED_DOCUMENTS_MAX: usize = 16;      // decision, ADR-1150

/// Newest first. At most CLOSED_DOCUMENTS_MAX records.
pub struct ClosedDocuments { pub records: Vec<ClosedDocumentRecord>, pub next_serial: u64 }
```

Rules:

1. A closing command of PER (`cmd:document.close`, payload `{ document, confirmed }`, ADR-0869) appends one record at the front in the same transition,
   as `persistence/closed-documents.md` §1 states. A clean document keeps its head and its full undo stack. A dirty document is refused with `err:document.unsaved_changes` unless
   `confirmed` is true; with `confirmed` the dirty head is first reset to the saved head, so the record has `saved` true, `head` equal to the saved head and `undo_entries` 0 (the
   unsaved edits are discarded and are not recoverable by reopening; ADR-1155). No path keeps unsaved edits across a close.
2. Appending a 17th record drops the oldest record and releases its retained undo information.
3. The record and the retained undo stack of PER's `UndoStack` for that document are released together (§2.3).
4. `serial` is `next_serial` at the time of the append, and `next_serial` then increases by one.

At the start of a session the list is empty (S16 of `architecture/state-model.md`) and the first record takes serial 1 (`serial: 1, 2, 3 ... per session`).

```noema closed_documents.empty
def closed_documents.empty :: closed_documents.
closed_documents.empty := ClosedDocuments(array.empty(), 1).
```

Two small definitions let the criteria of §5 pass a step as a function:

```noema closed_documents.steps
def pxl.reopen_nth :: int -> result(id(document)).
pxl.reopen_nth(J) := cmd:sprite.reopen_closed(None(), pxl.close_abc_state(J)).

def pxl.record_of :: id(document) -> closed_document_record -> bool.
pxl.record_of(D, R) := document(R) == D.
```


### 2.2 Commands

**Decision predicates of §2.2.** `closed.no_record(State, Document)` holds when no retained record is selected: for `None()` the list `ClosedDocuments.records` is empty, and for `Some(d)` no record has `document` equal to `d`. `document.open_limit_reached(State)` holds when the document limit of the persistence owner (64 open documents, `persistence/` and this section) is reached. `closed.reopened_state(State, Document)` and `closed.reopened_document(State, Document)` are the state and the `Id<Document>` of the reopened document of the Semantics paragraph. The rows follow the `Errors` line.

### cmd:sprite.reopen_closed — Reopen a closed document

- **Satisfies:** REQ-PXL-800, REQ-PXL-801
- **Gating:** REQ-PXL-800, REQ-PXL-801
- **Effects:** none
- **Limits:** none
- **Payload:** `ReopenClosed { document: Option<Id<Document>> }`. `None` selects the newest record; `Some(d)` selects the record whose `document` is `d`.
- **Result:** `Id<Document>` of the reopened document, with its tab appended at the end of the tab list (part D §3.2) and activated.
- **Errors:** err:sprite.closed_not_found, err:document.too_many_open (PER)
- **Undo:** NoEntry (part D §4.1 class `NoEntry`: it restores a tab and creates no history entry; the restored undo stack is exactly the one retained).
- **Surfaces:** UI: `ui:menu.file.reopen_closed` (File > Open Recent submenu `ui:menu.file.open_recent` (via the form, panel or submenu it opens), row Reopen Closed File) with the default chord `Mod+Shift+T`
  (dropped on the web by `shortcuts/index.md` §4.3, where the menu entry is the surface); MCP tool `sprite_reopen_closed`; CLI `eidovra sprite reopen`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `closed.no_record(State, Document)` | `err:sprite.closed_not_found` | `REQ-PXL-800` |
| 2 | `document.open_limit_reached(State)` | `err:document.too_many_open` | `REQ-PXL-800` |
| 3 | `true` | `ok(closed.reopened_state(State, Document), closed.reopened_document(State, Document), [])` | `REQ-PXL-800`, `REQ-PXL-801` |

**Semantics.** The command removes the selected record, restores the tab (`title`, `untitled_index`), sets the document's active-branch head to `head`,
restores the retained undo stack with its cursor at the position it had at close (an empty stack when the record has `undo_entries` 0), and sets `dirty` to false, because the record always holds a saved head. It refuses without change when the
document limit of 64 is reached (`err:document.too_many_open`).

### qry:sprite.closed_documents — List retained closed documents

- **Satisfies:** REQ-PXL-800, REQ-PXL-802
- **Gating:** REQ-PXL-800, REQ-PXL-801, REQ-PXL-802
- **Limits:** none
- **Parameters:** none.
- **Result:** `Vec<ClosedDocumentRecord>`, newest first. Its emptiness decides whether the Reopen Closed File entry is enabled.
- **Errors:** none.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `true` | `ok(closed.records(State))` | `REQ-PXL-800`, `REQ-PXL-801`, `REQ-PXL-802` |

### 2.3 Retention and the time limit

The limit is the preference `files.closed_retention_min`, in minutes, default 15 (the documented pixel editor default), range 0 to 1440; 0 disables retention
and no record is appended. The preference is stored in `SessionState.closed_retention_min` (`u32`, range 0..=1440, default 15; `architecture/state-model.md` §2, rule S17) by its preference command, and records expire in step 4a of `cmd:app.tick` (`architecture/commands.md` §5). The key is registered by this requirement in group `files` (`classic/part-d-preferences.md` lists the group; its table is not
edited by this file).

The core removes expired records in its tick handler: on `Command::App(AppCommand::Tick { now })`, every record with `now - closed_at >= limit * 60_000` ms is removed
and its retained undo information is released. Expiry therefore depends only on explicit tick times (contracts §8: scheduling and session state) and never on a
wall clock read inside a command. `cmd:sprite.reopen_closed` itself does not read `issued_at`.

## 3. Requirements

### REQ-PXL-800 — Reopen a closed document

- **Statement:** `cmd:sprite.reopen_closed` reopens the newest retained closed document, or the one named, as one transition that restores the tab, the saved head revision and the retained undo stack; a missing record returns `err:sprite.closed_not_found` and changes nothing.
- **Priority:** must

#### AC-PXL-800.1 — Round trip of a close and a reopen

- **Criterion:** For 500 generated documents with 1 to 40 edits, closing and reopening restores a document whose title equals the title at close and whose dirty flag is false. For a clean document the content hash equals the hash before the close and the undo entry count and cursor equal the values at close. For a dirty document closed with `confirmed`, the content hash equals the hash of the saved head, `undo_entries` is 0, and a close without `confirmed` returns `err:document.unsaved_changes` and appends no record. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_closed_document_case,
        holds(title(closed.reopened(D)) == title(document_at_close(D)) and (\+ dirty(closed.reopened(D)))))
    & all(D, pxl_closed_document_case,
        (holds((\+ dirty(document_at_close(D)))))
        => holds(content_hash(closed.reopened(D)) == content_hash(document_at_close(D))
                 and history.entry_count(closed.reopened(D)) == history.entry_count(document_at_close(D))
                 and history.cursor(closed.reopened(D)) == history.cursor(document_at_close(D))))
    & all(D, pxl_closed_document_case,
        (holds(dirty(document_at_close(D))))
        => holds(content_hash(closed.reopened(D)) == content_hash(saved_head(document_at_close(D)))
                 and undo_entries(array.at(closed.records(cmd.after(state(D), close_confirmed(D))), 0)) == 0
                 and cmd:document.close(document(D), false, state(D)) == Err("document.unsaved_changes")
                 and array.len(closed.records(cmd.after(state(D), close_unconfirmed(D)))) == array.len(closed.records(state(D))))).
evidence := [sampled(gen.ClosedDocumentCase, 500), sampled(gen.ClosedDocumentCase, 500), sampled(gen.ClosedDocumentCase, 500)].
```

#### AC-PXL-800.2 — Selection and refusal

- **Criterion:** After closing 3 documents A, B, C in that order, three reopens without a payload return C, B, A. A fourth call returns `err:sprite.closed_not_found`, and the state hash is unchanged by the failing call. At 64 open documents the reopen returns `err:document.too_many_open` and the record stays listed. Zero exceptions in 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.map(pxl.reopen_nth, array.range(0, 3))
                   == [Ok("C"), Ok("B"), Ok("A")]
                   and cmd:sprite.reopen_closed(None(), pxl.close_abc_state(3)) == Err("sprite.closed_not_found")
                   and cmd.after(pxl.close_abc_state(3), ReopenClosed(None())) == pxl.close_abc_state(3))
    & all(K, pxl_too_many_open_case,
        holds(cmd:sprite.reopen_closed(document(K), state(K)) == Err("document.too_many_open")
              and array.any(pxl.record_of(closed.selected(state(K), document(K))), closed.records(state(K))))).
evidence := [concrete, sampled(gen.TooManyOpenCase, 100)].
```

### REQ-PXL-801 — Retention of the closed document and its undo information

- **Statement:** A closed document stays reopenable with its undo information for `files.closed_retention_min` minutes (default 15) measured on tick times, at most 16 records are kept, and undo after a reopen behaves as before the close.
- **Priority:** must

#### AC-PXL-801.1 — Time limit

- **Criterion:** With the default limit, a document closed at tick time `t` is listed by `qry:sprite.closed_documents` after a `Command::App(AppCommand::Tick { now })` with `now = t + 899_999` ms, and absent after a Tick with `now = t + 900_000` ms or later, because expiry runs only in the Tick handler (section 2.3 and `persistence/closed-documents.md` section 1, rule 3); a query made at `t + 900_000` ms with no Tick at or after that time still lists the record, and the test harness delivers the Tick before each query. With `files.closed_retention_min` = 0 no record is ever listed. Zero differences over 200 generated tick sequences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_closed_tick_case,
        holds(tick.record_kept(15, closed_at(record(T)) + 899999, record(T))
              and (\+ tick.record_kept(15, closed_at(record(T)) + 900000, record(T)))
              and (\+ tick.record_kept(15, closed_at(record(T)) + 900000 + extra_ms(T), record(T)))
              and array.any(qry:sprite.closed_documents(state(T)), R => R == record(T))
              and array.len(closed.records(cmd.after(state(T), close_with_retention(T, 0)))) == 0)).
evidence := sampled(gen.TickSequence, 200).
```

#### AC-PXL-801.2 — Undo information is retained and released

- **Criterion:** For 200 generated clean documents with 5 to 100 history entries, after close and reopen the undo entry count and cursor equal the values at close, and one undo restores the state before the last entry (content hash equality). After expiry or after the 17th later close, PER holds no undo stack for the dropped record (store object count of the stack equals zero). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(D, pxl_clean_history_case,
        holds(history.entry_count(closed.reopened(D)) == history.entry_count(document_at_close(D))
              and history.cursor(closed.reopened(D)) == history.cursor(document_at_close(D))
              and content_hash(history.undone_state(closed.reopened_state(D), actor(D), document(D)))
                  == content_hash(history.state_before_entry(document_at_close(D), history.entry_count(document_at_close(D)) - 1))
              and map.size(undo_cursors(persistence_of(closed.dropped_state(D)))) == map.size(undo_cursors(persistence_of(state(D)))) - 1)).
evidence := sampled(gen.CleanDocumentWithHistory, 200).
```

### REQ-PXL-802 — Open Recent order, deduplication and limit

- **Statement:** The Open Recent submenu lists recent files newest first with at most one entry per path, shows at most `min(files.recent_limit, ShellLimits::RECENT_MAX)` entries (16 with the defaults), and its Reopen Closed File entry is enabled exactly when `qry:sprite.closed_documents` is not empty.
- **Priority:** must

#### AC-PXL-802.1 — Order and limit

- **Criterion:** For 500 generated sequences of 1 to 60 open and save events with repeated paths, `ui:menu.file.open_recent` lists the distinct paths in reverse order of last use, truncated to 16 entries, and `cmd:prefs.recent_add` of a listed path moves it to the front without a duplicate. With `files.recent_limit` = 5 it lists 5. Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, pxl_recent_events_case,
        holds(pxl.open_recent_paths(pxl.run(state(E), commands(E)))
              == array.take(array.dedup(array.reverse(pxl.touched_paths(commands(E)))), 16)
              and pxl.open_recent_paths(pxl.run(pxl.recent_limit_state(state(E), 5), commands(E)))
                  == array.take(array.dedup(array.reverse(pxl.touched_paths(commands(E)))), 5)
              and pxl.open_recent_paths(cmd.after(pxl.run(state(E), commands(E)), recent_add(pxl.listed_path(E))))
                  == ui.recent_front(pxl.listed_path(E), pxl.open_recent_paths(pxl.run(state(E), commands(E)))))).
evidence := sampled(gen.RecentEventSequence, 500).
```

### REQ-PXL-803 — List of recoverable sessions

The list is the result of `qry:autosave.recoverable` (`persistence/autosave-recovery.md` §4) after `cmd:autosave.probe` at host start, shown by `ui:panel.recovery`; this requirement is satisfied through them (REQ-PER-120).

- **Statement:** At application start (after `cmd:autosave.probe`), and on request from the Home view, the application lists, through `qry:autosave.recoverable`, every project whose store reports `recovery_pending` (REQ-PER-072), each with the project name, the time of its last autosave marker and the number of its dirty documents; a project with no pending recovery is not listed.
- **Priority:** must

#### AC-PXL-803.1 — Listing after a simulated crash

- **Criterion:** For 200 generated stores, each with random save, edit and autosave batches followed by a simulated crash at a random byte offset (the injection of AC-PER-073.1), the entries of `qry:autosave.recoverable` (after `cmd:autosave.probe` at host start) are exactly those whose reopened heads differ from their save heads, and each entry's dirty document count equals the count of documents whose head differs from the saved head (AC-PER-120.1, REQ-PER-120). Zero differences.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, pxl.recovery_store_case,
        holds(array.map(qry:autosave.recoverable(pxl.probed(S)), E => location(E))
              == array.map(array.filter(projects(S), P => pxl.reopened_head(P) \== pxl.saved_head(P)), P => location(P))
              and array.all(qry:autosave.recoverable(pxl.probed(S)),
                    E => dirty_documents(E) == array.count(documents(pxl.project_of(S, location(E))),
                                                 D => pxl.reopened_head(D) \== pxl.saved_head(D))))).
evidence := sampled(gen.RecoveryStore, 200).
```

### REQ-PXL-804 — Recovering a listed session

Recovery is `cmd:autosave.recover` (`persistence/autosave-recovery.md` §4, REQ-PER-120, AC-PER-120.1), issued by the Recover control of `ui:panel.recovery`.

- **Statement:** Choosing Recover Files on a listed project (double-click, or select then Recover) opens it through `cmd:autosave.recover` with the Keep action of REQ-PER-072: the state is the last committed batch, no uncommitted batch appears, every changed document is dirty, and the entry disappears from the list once the project is saved or its recovery is discarded (`cmd:project.discard_recovery`).
- **Priority:** must

#### AC-PXL-804.1 — Recovery equals the last committed batch

- **Criterion:** For the 200 stores of AC-PXL-803.1, recovering each listed project yields a state whose content hash equals the hash recorded by the last committed batch before the crash, and every document with a differing head is dirty. After `cmd:project.save` the project is no longer listed (AC-PER-120.1). Zero differences.
- **Verification:** property
- **Class:** exact

The commands that list the sessions (`cmd:autosave.probe`, `qry:autosave.recoverable`) and recover one (`cmd:autosave.recover`) are PER's, and the panel that shows the list is `ui:panel.recovery` (UI). This area states the behaviour above. The retention of the pixel editor's "edited sprite data kept for 1 week" has no
Eidovra counterpart: committed batches stay in the project store without a time limit (ADR-1150).

```formal
statement := all(S, pxl.recovery_store_case,
        holds(array.all(qry:autosave.recoverable(pxl.probed(S)),
                E => pxl.state_hash_of(cmd.after(pxl.probed(S), AutosaveRecover(location(E)))) == pxl.last_committed_hash(S, location(E))
                     and array.all(documents(pxl.project_of(cmd.after(pxl.probed(S), AutosaveRecover(location(E))), location(E))),
                           D => ( pxl.reopened_head(D) \== pxl.saved_head(D) -> dirty(D) ; true ))
                     and array.all(qry:autosave.recoverable(cmd.after(cmd.after(pxl.probed(S), AutosaveRecover(location(E))), ProjectSave(location(E)))),
                           X => location(X) \== location(E))))).
evidence := sampled(gen.RecoveryStore, 200).
```

### REQ-PXL-805 — Help menu entries

- **Statement:** Each Help entry of the pixel editor documentation is either mapped to an Eidovra Help row that opens a stated target, or refused with a stated reason, as the table of §4 states; no Help entry is left undecided.
- **Priority:** must

#### AC-PXL-805.1 — Complete Help table

- **Criterion:** The ten pixel editor entries of §4 (Documentation, Quick Reference, FAQ, Tutorial, Feedback, Known Issues, Bug Report, Troubleshooting, Data Recovery, Reset Preferences) each have exactly one row in §4 with a status of mapped or refused, and each mapped row names a `ui:menu.` identifier that exists in `frontend/application-shell/menus-tools-window-settings-help.md`. Zero rows without a status, zero unknown identifiers.
- **Verification:** inspection
- **Class:** exact

```test
kind := inspection.
procedure := ["take the ten pixel editor entries of section 4 of this file (Documentation, Quick Reference, FAQ, Tutorial, Feedback, Known Issues, Bug Report, Troubleshooting, Data Recovery, Reset Preferences)", "for each entry, check that exactly one row of section 4 has status mapped or refused", "for each mapped row, check that its menu identifier is defined in frontend/application-shell/menus-tools-window-settings-help.md"].
expect := [rows_without_status == 0, unknown_menu_identifiers == 0].
```

### REQ-PXL-806 — Full preferences reset

- **Statement:** `ui:menu.settings.reset_preferences` (`cmd:prefs.reset` with scope All) restores every preference group of `classic/part-d-preferences.md`, including the keymap, to its default and rewrites the preferences file with the default values; the file is not deleted, and no document, project or recent-file list other than the recent list preference is touched.
- **Priority:** must

#### AC-PXL-806.1 — Fresh profile equality

- **Criterion:** For 200 generated preference states (random values for every key of `part-d-preferences.md` within range, a random keymap), after `cmd:prefs.reset` with scope All, `qry:prefs.get` returns for each key the default of the table, the keymap equals the default table of `shortcuts/index.md` §5, and the bytes of the preferences file equal the bytes written for a fresh profile. Zero differences; the set of open documents and the document content hashes are unchanged.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, app_state,
        holds(array.all(prefs.keys(), K => qry:prefs.get(K, cmd.after(P, PrefsReset(All()))) == Ok(prefs.default(K)))
              and keymap(cmd.after(P, PrefsReset(All()))) == shortcuts.default_keymap()
              and prefs.file_bytes(cmd.after(P, PrefsReset(All()))) == prefs.file_bytes(app_state.fresh_profile())
              and map.keys(documents(session(cmd.after(P, PrefsReset(All()))))) == map.keys(documents(session(P)))
              and pxl.content_hashes(cmd.after(P, PrefsReset(All()))) == pxl.content_hashes(P))).
evidence := sampled(gen.PreferenceState, 200).
```

## 4. Help entries

the pixel editor's Help entries come from the documentation index and the Data Recovery, Reset Preferences and Troubleshooting pages. Eidovra rows are in
`frontend/application-shell/menus-tools-window-settings-help.md`.

| pixel editor entry | Status | Eidovra row or reason |
|---|---|---|
| Documentation | mapped | `ui:menu.help.documentation` |
| Quick Reference | refused | Eidovra's shortcut list is `ui:menu.help.keyboard`, generated from the live keymap; a separate static reference would duplicate it and drift |
| FAQ | refused | Eidovra publishes no FAQ page; the documentation target covers it |
| Tutorial | refused | No tutorial content exists in the specification; the documentation target covers it |
| Feedback | mapped | `ui:menu.help.report_issue` (one target for feedback and bugs) |
| Known Issues | mapped | `ui:menu.help.changelog` (known issues are part of the release notes) |
| Bug Report | mapped | `ui:menu.help.report_issue` |
| Troubleshooting | mapped | `ui:menu.help.show_log` (the diagnostics log panel is the troubleshooting aid) |
| Data Recovery | refused | The reference page is replaced by the in-application recovery list of REQ-PXL-803 and REQ-PXL-804; no external link is added |
| Reset Preferences | mapped | `ui:menu.settings.reset_preferences` (REQ-PXL-806); differs from pixel editor, which asks the user to delete the configuration folder by hand with the application closed |

## 5. Tests

### TEST-PXL-800 — Verification of the reopen criteria

- **Verifies:** AC-PXL-800.1, AC-PXL-800.2
- **Method:** property test of close and reopen over generated documents; unit test of order and refusals.

### TEST-PXL-801 — Verification of the retention criteria

- **Verifies:** AC-PXL-801.1, AC-PXL-801.2
- **Method:** property test over generated tick sequences with the default and the zero limit; store inspection of released undo objects.

### TEST-PXL-802 — Verification of the Open Recent criterion

- **Verifies:** AC-PXL-802.1
- **Method:** property test of the recent list through `cmd:prefs.recent_add` and the menu state query.

### TEST-PXL-803 — Verification of the recovery list

- **Verifies:** AC-PXL-803.1, AC-PXL-804.1
- **Method:** crash-injection property test over generated stores, using the injection of TEST-PER-073 (`persistence/tests.md`) for AC-PER-073.1, then recovery and save.

### TEST-PXL-805 — Verification of the Help table

- **Verifies:** AC-PXL-805.1
- **Method:** a reviewer reads the table of §4 against the registry of menu identifiers (a document requirement, so inspection applies).

### TEST-PXL-806 — Verification of the full reset

- **Verifies:** AC-PXL-806.1
- **Method:** unit test on a generated preference state, comparing the reset state and file bytes with a fresh profile.

## 6. Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.closed_not_found` | No retained record exists, or none for the named document. | `cmd:sprite.reopen_closed` |

## Generated cases of the criteria

The values that the acceptance criteria and invariants of this file quantify over: a case is one generated input of a criterion, its fields are read by the accessors of the `formal` blocks.

### type:PxlClosedDocumentCase

- **Owner:** PXL

```rust
/// A session in which a document is closed and then reopened from the retained list (AC-PXL-800.1).
pub struct PxlClosedDocumentCase {
    pub document: Id<Document>,
    pub state: AppState,
}
```

### type:PxlCleanHistoryCase

- **Owner:** PXL

```rust
/// A closed document that was clean and has a history (AC-PXL-801.2).
pub struct PxlCleanHistoryCase {
    pub actor: ActorId,
    pub document: Id<Document>,
    pub state: AppState,
}
```

### type:PxlClosedTickCase

- **Owner:** PXL

```rust
/// A retained closed-document record and a tick time after its retention (AC-PXL-801.1).
pub struct PxlClosedTickCase {
    pub extra_ms: u64,
    pub record: ClosedDocumentRecord,
    pub state: AppState,
}
```

### type:PxlRecentEventsCase

- **Owner:** PXL

```rust
/// A session and a sequence of commands that touch file paths (AC-PXL-802.1).
pub struct PxlRecentEventsCase {
    pub commands: Vec<Command>,
    pub state: AppState,
}
```

### type:PxlTooManyOpenCase

- **Owner:** PXL

```rust
/// A session at the open-document limit with a closed document to reopen (AC-PXL-800.2).
pub struct PxlTooManyOpenCase {
    pub document: Id<Document>,
    pub state: AppState,
}
```
