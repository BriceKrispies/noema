# Parity gaps: Save Copy As, Repeat Last Export, Close All, Export Area (File menu)

Owner: PXL (area PXL, parity gap files). Identifiers: REQ-PXL-930 to REQ-PXL-932 and REQ-PXL-1120, TEST-PXL-930 to TEST-PXL-932 and TEST-PXL-1120. Decisions: ADR-1215 and ADR-1270.
The commands are in the `sprite` namespace (contracts §9.1), whose owner is PXL. `cmd:document.close` and `SessionState.closed_documents` are PER's and PXL's as `persistence/commands-project-document.md` and `classic-gaps/session-help.md` define them.

Sources, fetched 2026-12-12. The pixel editor Exporting page (https://www.pixel-editor.org/docs/exporting/) describes File > Export > Export As (Ctrl+Alt+Shift+S) and says that the dialog remembers the latest options so that the copy can be saved again; it names neither Save Copy As nor Repeat Last Export.
The menu definition of the application (https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml) shows that the command identifier `SaveFileCopyAs` is the one behind the menu text Export As (Ctrl+Alt+Shift+S), so "Save Copy As" is the internal name of Export As and not a separate feature. The same file lists `RepeatLastExport` (File > Export > Repeat Last Export, Ctrl+Shift+X) and `CloseAllFiles` (File > Close All, Ctrl+Shift+W).
The release notes (https://www.pixel-editor.org/release-notes/) do not mention any of the three. Where the pages are silent, the behaviour below is an Eidovra decision (ADR-1215).

## 1. Identifiers defined here

| Kind | Identifier | Purpose |
|---|---|---|
| Requirement | REQ-PXL-930 | Save Copy As: a copy in any export format that leaves the document, its location and its dirty state unchanged |
| Requirement | REQ-PXL-931 | Repeat Last Export: the last export of a document repeated with its remembered options |
| Requirement | REQ-PXL-932 | Close All: every open document closed in one transition |
| Command | cmd:sprite.repeat_last_export | Run the remembered export of a document again |
| Command | cmd:sprite.close_all | Close every open document |
| Query | qry:sprite.last_export | Read the remembered export of a document |
| Type | type:LastExport | The remembered export of one document |
| Error | err:sprite.no_last_export | The document has no remembered export |
| Error | err:sprite.no_open_documents | `cmd:sprite.close_all` with no open document |
| Requirement | REQ-PXL-1120 | Export Area: an export of the bounds of the selection, or of a given rectangle, as an image |
| Command | cmd:sprite.export_area | Export one rectangle of the sprite |
| Type | type:ExportArea | The area rule of Export Area |
| Error | err:sprite.export_area_no_selection | `cmd:sprite.export_area` with `Selection` and no selection |
| Error | err:sprite.export_area_crop_set | `cmd:sprite.export_area` with `options.crop` already set |

## 2. Save Copy As (REQ-PXL-930)

`cmd:sprite.export_file` (`formats/pxl-chunks.md` §8.4) is Eidovra's Save Copy As. It encodes the sprite in the format of `ExportOptions.format` (every exportable format of `formats/types.md` §1.1, so a native `.pixel-editor` copy, PNG, GIF and the others) and writes the bytes to a destination chosen by the user. It never
changes the document: the project, the document location, the checked-out head, the dirty state and the history are all as they were. This is the difference from `cmd:project.save_as`, which rebinds the project to the new location.
The File menu row is `ui:menu.file.save_copy_as` (label "Save copy as…", action `cmd:sprite.export_file` with a file pick, enabled by `sprite_active`), with the existing default chord `Mod+E` of `shortcuts/index.md` §5; the pixel editor's chord Ctrl+Alt+Shift+S is not bound, because `Mod+E` is the chord of the same command in the table of §5. The row is requested in WG-6967 (the menu tables are numbered by position, so this file does not edit them).
On success the command also writes the `LastExport` record of §3, so Repeat Last Export has something to repeat. [checks: PC-C1-37, PC-C1-38, PC-C1-39, PC-C1-40]

## 3. Repeat Last Export

### type:LastExport

- **Owner:** PXL

```rust
/// Session state, never part of a document and never saved: one record per open document (`SessionState.last_exports`, the same session field as the sheet export's last-used options, `sheets/index.md` section on `cmd:sheet.export`).
pub struct LastExport {
    pub document: Id<Document>,
    pub kind: LastExportKind,
    pub destination: Option<FileToken>,   // Some when the host retained the destination chosen at the last export (rule 4); None otherwise
    pub serial: u64,                      // 1, 2, 3 ... per session, never reused; the order of the exports
}

pub enum LastExportKind {
    File { sprite: Id<Sprite>, options: ExportOptions },   // set by cmd:sprite.export_file
    Sheet { request: SheetExportRequest },                 // set by cmd:sheet.export
}
```

Rules:

1. A successful `cmd:sprite.export_file` or `cmd:sheet.export` replaces the record of its document. A refused export leaves it as it was.
2. Closing the document (`cmd:document.close`, `cmd:sprite.close_all`) removes the record. A reopened document (`cmd:sprite.reopen_closed`) starts with none.
3. The record is session state and is lost at the end of the session (the pixel editor page says only that the dialog remembers the latest options).
4. **Retention (decided by the owner 2026-12-12 as recommended).** The `FileToken` that answers the `PickFile` of a successful export is kept in `destination` when the host allows it: a native host keeps the grant it made for the picked path; the browser host keeps it only where the browser file handle still has write permission (`queryPermission` answers granted, without prompting). A host that cannot keep it, an export whose destination was not chosen by a dialog (the CLI and the SDK, which give a destination of their own), and a token the host reports as no longer usable (the permission lapsed, the file or folder is gone) leave `destination` `None`. The token is never saved, never shown to a document, never part of a command envelope except as the answer of the host to a pick request, and dies with the session or with the record.
[checks: AC-PXL-931.5, AC-PXL-931.6, AC-PXL-931.7, AC-PXL-931.8, AC-PXL-931.9, AC-PXL-931.10, AC-PXL-931.3]

### cmd:sprite.repeat_last_export — Run the remembered export again

- **Satisfies:** REQ-PXL-931
- **Gating:** REQ-PXL-931
- **Effects:** eff:WriteFiles, eff:PickFile
- **Limits:** none
- **Payload:** `SpriteRepeatLastExport { document: Id<Document> }`.
- **Result:** `RepeatExportResult`, one of `File(SpriteExportFileResult)` and `Sheet(SheetExportResult)`, the result of the repeated command.
- **Errors:** err:document.not_found, err:sprite.no_last_export, err:sprite.not_found, and every code of the repeated command (`cmd:sprite.export_file` or `cmd:sheet.export`).
- **Undo:** none. The document is not changed.
- **Surfaces:** UI: `ui:menu.file.repeat_last_export` (label "Repeat last export", File menu, enabled by `last_export_available`, which is `qry:sprite.last_export` of the active document being `Some`) with the default chord `Mod+Shift+X` (the same chord on the web, which reserves nothing on it); MCP tool `sprite_repeat_last_export`; CLI `eidovra sprite repeat-export`. The rows are requested in WG-6967.
[checks: PC-C1-43, PC-C1-44, PC-C1-45, PC-C1-46, AC-PXL-931.11, AC-PXL-931.12, AC-PXL-931.14, PC-C1-47, PC-C1-48, PC-C1-49, AC-PXL-931.13]

**Decision predicates of §3.** `export.document_exists(State, Document)` holds when the document is open. `export.last_none(State, Document)` holds when `SessionState.last_exports` has no record for the document. `export.last_sprite_missing(State, Document)` holds when the record is of kind `File` and its sprite is no longer in the document. `export.repeated_state(State, Document)` and `export.repeated_result(State, Document)` are the state and the result of the repeated command run on the record's payload, and `export.repeat_pick(State, Document)` and `export.repeat_write(State, Document)` are its `FilePickRequest` and `FileWriteRequest` (`LastExportKind::File` runs `cmd:sprite.export_file` with `{ sprite, options }`, `Sheet` runs `cmd:sheet.export` with `request`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ export.document_exists(State, Document)` | `err:document.not_found` | `REQ-PXL-931` |
| 2 | `export.last_none(State, Document)` | `err:sprite.no_last_export` | `REQ-PXL-931` |
| 3 | `export.last_sprite_missing(State, Document)` | `err:sprite.not_found` | `REQ-PXL-931` |
| 4 | `true` | `ok(export.repeated_state(State, Document), export.repeated_result(State, Document), [PickFile(export.repeat_pick(State, Document)), WriteFiles(export.repeat_write(State, Document))])` | `REQ-PXL-931` |

**Semantics.** The repeated command re-encodes the current sprite with the remembered options, so the file reflects the edits made since the last export. Every refusal of the repeated command (a format limit, a changed frame range, a layer selection that no longer matches) is returned as the repeated command returns it, with the state unchanged.
Where the record holds a retained destination (`destination` is `Some`), the bytes are written there with no dialog. The effect list is the same in both cases (`PickFile` then `WriteFiles`, as for `cmd:sprite.export_file`), with the remembered file name as `suggested_name`: where a destination is retained, the host answers the pick request from the retained token and shows no dialog; where none is retained, the dialog opens. Which of the two applies is decided by the record at the time of the command: `Some` and usable means no dialog; `None`, or a token the host reports as unusable when it answers the pick request, means the dialog opens with the remembered file name and the remembered options, and a cancelled dialog leaves the state unchanged with no write. A repeated export that fell back to the dialog stores the newly chosen token under rule 4.
A successful repeat replaces the record with the same options and a new `serial`. [checks: AC-PXL-931.15, AC-PXL-931.16, AC-PXL-931.4, AC-PXL-931.4, AC-PXL-931.17, AC-PXL-931.18, AC-PXL-931.1]

### qry:sprite.last_export — Read the remembered export of a document

- **Satisfies:** REQ-PXL-931
- **Gating:** REQ-PXL-931
- **Limits:** none
- **Parameters:** `{ document: Id<Document> }`.
- **Result:** `Option<LastExport>`; its being `Some` decides whether the Repeat Last Export row is enabled.
- **Errors:** err:document.not_found.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ export.document_exists(State, Document)` | `err:document.not_found` | `REQ-PXL-931` |
| 2 | `true` | `ok(export.last_record(State, Document))` | `REQ-PXL-931` |

## 4. Close All

### cmd:sprite.close_all — Close every open document

- **Satisfies:** REQ-PXL-932
- **Gating:** REQ-PXL-932
- **Effects:** eff:Store
- **Limits:** none
- **Payload:** `SpriteCloseAll { confirmed: bool }`. `confirmed` has the meaning it has for `cmd:document.close` (ADR-0869): the dirty documents are reset to their saved head before they close.
- **Result:** `Vec<Id<Document>>`, the closed documents in tab order.
- **Errors:** err:sprite.no_open_documents, err:document.unsaved_changes, err:document.in_use
- **Undo:** NoEntry (part D §4.1 class `NoEntry`: it removes tabs and creates no history entry).
- **Surfaces:** UI: `ui:menu.file.close_all` (label "Close all", File menu, below Close document, enabled by `document_open`) with the default chord `Mod+Shift+W`, which the web reserves (`frontend/application-shell/menus-predicates.md` §4.2) and so drops under §4.3 of `shortcuts/index.md`, where the menu row is the surface; MCP tool `sprite_close_all`; CLI `eidovra sprite close-all`. The rows are requested in WG-6967.
[checks: PC-C1-50, PC-C1-51, PC-C1-52, PC-C1-53, PC-C1-54, AC-PXL-932.3, AC-PXL-932.4, AC-PXL-932.5]

**Decision predicates of §4.** `close_all.open_documents(State)` is the open documents in tab order. `close_all.any_dirty(State)` holds when one of them is dirty (its checked-out head differs from its saved head). `close_all.any_in_use(State)` holds when an agent session holds a branch of one of them. `close_all.closed_state(State)` and `close_all.closed_ids(State)` are the state and the documents after `cmd:document.close` with `confirmed` ran on each open document in tab order, and `close_all.reset_recovery(State)` is the store request that resets the dirty heads (`reset_recovery` of `cmd:document.close`).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `array.len(close_all.open_documents(State)) == 0` | `err:sprite.no_open_documents` | `REQ-PXL-932` |
| 2 | `close_all.any_in_use(State)` | `err:document.in_use` | `REQ-PXL-932` |
| 3 | `close_all.any_dirty(State) and Confirmed == false` | `err:document.unsaved_changes` | `REQ-PXL-932` |
| 4 | `true` | `ok(close_all.closed_state(State), close_all.closed_ids(State), [Store(close_all.reset_recovery(State))])` | `REQ-PXL-932` |

**Semantics.** The refusals are decided for the whole set before any document closes, so the command either closes every open document or none. This differs from pixel editor, which asks per document and stops at the first Cancel: Eidovra's modal of `frontend/application-shell/documents-and-fullscreen.md` §3.5 lists the dirty documents once, in tab order, and its `Discard and close all` button submits the command with `confirmed` true (ADR-1643 item 5). With `confirmed`, each dirty document is reset to its saved head first (`RefUpdate` reason `Recovery`), as `cmd:document.close` does.
The documents close in tab order, and each closed document is retained for reopening by the rules of `classic-gaps/session-help.md` §2.1, so after the command the newest record is that of the last tab and Reopen Closed File reopens it first. `active_document` becomes `None`, and the `last_exports` records of the closed documents are removed (§3 rule 2). The project stays open (`cmd:project.close` is a separate command). [checks: AC-PXL-932.6, AC-PXL-932.7, AC-PXL-932.8, AC-PXL-932.9]

## 5. Requirements

### REQ-PXL-930 — Save Copy As leaves the document unchanged

- **Statement:** `cmd:sprite.export_file` writes a copy of the sprite in the chosen export format and leaves the project, the document location, the checked-out head, the dirty state and the history of the document unchanged; a native `.pixel-editor` copy is among its formats.
- **Priority:** must

#### AC-PXL-930.1 — No change to the document

- **Criterion:** For 300 generated documents (clean and dirty, each of the formats `Pxl`, `Png`, `Gif`, `Bmp`, `Tga`, `Ico`, `Jpeg`, `Pcx` and `Svg` for which the sprite is exportable), a successful `cmd:sprite.export_file` returns a state in which the document's saved head, checked-out head, dirty flag, project location and undo stack equal their values before. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "documents, clean and dirty", "exportable format of formats/types.md section 1.1")].
do := [cmd("cmd:sprite.export_file")].
expect := [saved_head_after == saved_head_before, checked_out_head_after == checked_out_head_before, dirty_after == dirty_before, project_location_after == project_location_before, undo_stack_after == undo_stack_before].
```

#### AC-PXL-930.2 — A native copy decodes to the same sprite

- **Criterion:** For 100 generated sprites, the bytes written by `cmd:sprite.export_file` with `format: Pxl` decode (`cmd:sprite.import`) to a sprite equal by `PartialEq` to the exported sprite. Zero differences.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [generated(100, "sprites")].
forward := cmd("cmd:sprite.export_file").
backward := cmd("cmd:sprite.import").
expect := [sprite_after_roundtrip == sprite_before].
samples := 100.
```

#### AC-PXL-930.3 — Save copy as writes the chosen format to the chosen destination
- **Criterion:** For each exportable format of `formats/types.md` section 1.1 (a native `Pxl` copy, `Png`, `Gif` and the others), `cmd:sprite.export_file` with that format and a destination chosen by the user writes the encoded bytes of the sprite to that destination in that format. Fails when the bytes are written to another destination or are not encoded in the chosen format.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [sprite_active(), exportable_formats("formats/types.md section 1.1")].
do := [for_each(F, exportable_formats, [cmd("cmd:sprite.export_file", format(F), destination_chosen_by_user())])].
expect := [written_destination == chosen_destination, written_format_of_bytes == chosen_format, bytes_encode_sprite == true].
```


### REQ-PXL-931 — Repeat Last Export

- **Statement:** `cmd:sprite.repeat_last_export` runs the export that the document last completed again with the remembered options, returns `err:sprite.no_last_export` for a document that has none, changes no document state, and is enabled exactly when `qry:sprite.last_export` is `Some`.
- **Priority:** must

#### AC-PXL-931.1 — Remembered options are used

- **Criterion:** For 200 generated documents and export option sets (file and sheet exports), after a successful export an edit of the sprite and `cmd:sprite.repeat_last_export`, the encoded bytes equal the bytes of a fresh export of the edited sprite with the same options. Zero differing bytes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "documents", "export option sets", "kinds File and Sheet")].
do := [cmd("cmd:sprite.export_file"), cmd("cmd:frame.set_duration"), cmd("cmd:sprite.repeat_last_export")].
expect := [bytes_equal(repeated_bytes, fresh_export_bytes_of_edited_sprite_with_same_options) == true].
```

#### AC-PXL-931.2 — Refusals and enablement

- **Criterion:** A document with no completed export returns `err:sprite.no_last_export` from `cmd:sprite.repeat_last_export` with the state unchanged and `qry:sprite.last_export` returns `None`; an unknown document returns `err:document.not_found`; after a refused export (`err:sprite.export_would_drop_data`) the previous record is unchanged; after the document closes the record is gone. 100 of 100 runs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        all(D, id(document),
            (holds(open_document.exists(S, D) and export.last_none(S, D))
                => holds(cmd:sprite.repeat_last_export(S, D) == Err("sprite.no_last_export") and qry:sprite.last_export(S, D) == Ok(None())))
            & (holds(\+ open_document.exists(S, D))
                => holds(cmd:sprite.repeat_last_export(S, D) == Err("document.not_found"))))).
evidence := sampled(gen.RepeatExportSession, 100).
```

#### AC-PXL-931.3 — Record lifetime

- **Criterion:** In 100 generated sessions with 1 to 4 documents and random exports, closes and reopens, `qry:sprite.last_export` of a document returns the record of its last successful export since it was last opened, and `None` for a document with no successful export since then. Zero differences.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(100, "sessions with 1 to 4 documents", "random exports, closes and reopens")].
do := [cmd("cmd:sprite.export_file"), cmd("cmd:sheet.export"), cmd("cmd:document.close"), cmd("cmd:sprite.reopen_closed")].
expect := [last_export_record_equals_last_successful_export_since_open == true, last_export_is_none_without_successful_export == true].
```

#### AC-PXL-931.4 — Retained destination and dialog fallback

- **Criterion:** With a host double that retains tokens, Repeat Last Export after a dialog export answers the `PickFile` from the retained token, shows no dialog and writes the bytes to the same destination; with a double that cannot retain, or whose token is reported unusable, the dialog opens with the remembered file name and options, and a cancelled dialog changes nothing and writes nothing; an export whose destination did not come from a dialog leaves `destination` `None`; no token appears in `qry:sprite.last_export` output of an MCP or CLI surface. 100 of 100 generated sessions.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions with exports through a dialog, through the CLI and through a host double that retains, cannot retain or loses the token")].
do := [cmd("cmd:sprite.export_file"), cmd("cmd:sprite.repeat_last_export")].
expect := [dialogs_shown_equals_expected_by_retention == true, bytes_written_to_retained_destination == true, cancelled_dialog_writes_nothing == true, cli_export_destination_is_none == true, token_not_in_agent_output == true].
```

#### AC-PXL-931.5 — A refused export keeps the record
- **Criterion:** For every open document of 100 generated sessions, when `cmd:sprite.export_file` returns `err:sprite.export_would_drop_data` for that document, `qry:sprite.last_export` of that document after the command equals its value before the command. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(array.all(export.documents(S), D =>
            ( command.result(cmd:sprite.export_file(S, export.request(D))) == Err("sprite.export_would_drop_data")
              -> qry:sprite.last_export(state_of(cmd:sprite.export_file(S, export.request(D))), D) == qry:sprite.last_export(S, D)
              ; true )))).
evidence := sampled(gen.RepeatExportSession, 100).
```

#### AC-PXL-931.6 — The record is lost at the end of the session
- **Criterion:** After 100 generated sessions with random exports are ended and the application is started again, `qry:sprite.last_export` returns `None` for every document that had a record before the end. Fails when any such document still returns a `Some` record in the new session.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [generated(100, "sessions with random exports", "one or more documents with a record")].
do := [cmd("cmd:sprite.export_file"), session_end(), application_start()].
expect := [last_export_is_none_for_every_document_before_end == true].
```

#### AC-PXL-931.7 — A retaining host keeps the picked token
- **Criterion:** With a host double that retains grants, after 100 generated successful dialog exports the `destination` of the new record is `Some` and holds the `FileToken` that answered the `PickFile`. Fails when any such record has `destination` `None` or a token different from the one the host answered.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "successful dialog exports", "host double that retains the grant")].
do := [cmd("cmd:sprite.export_file")].
expect := [destination_is_some_on_every_run == true, destination_token_equals_pick_answer == true].
```

#### AC-PXL-931.8 — A host that cannot keep the token leaves destination None
- **Criterion:** With a host double that cannot retain a grant, after 100 generated successful dialog exports `destination` of the new record is `None`. Fails when any record has `destination` `Some`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "successful dialog exports", "host double that cannot retain the grant")].
do := [cmd("cmd:sprite.export_file")].
expect := [destination_is_none_on_every_run == true].
```

#### AC-PXL-931.9 — An export not chosen by a dialog leaves destination None
- **Criterion:** After 100 generated exports made through the CLI and through the SDK, `destination` of the resulting record is `None` in every run. Fails when any CLI or SDK export leaves `destination` `Some`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "exports through the CLI and the SDK")].
do := [cmd("cmd:sprite.export_file")].
expect := [destination_is_none_on_every_run == true].
```

#### AC-PXL-931.10 — An unusable token leaves destination None
- **Criterion:** With a host double that reports the token as no longer usable (the permission lapsed, the file or folder gone), after 100 generated repeats the `destination` of the record is `None`. Fails when a repeat that receives an unusable token leaves `destination` `Some`.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "host doubles that report the token as no longer usable")].
do := [cmd("cmd:sprite.repeat_last_export")].
expect := [destination_is_none_on_every_run == true].
```

#### AC-PXL-931.11 — Refused repeat returns its code and keeps the state
- **Criterion:** For a document with no remembered export, `cmd:sprite.repeat_last_export` returns `err:sprite.no_last_export`, and for an unknown document it returns `err:document.not_found`; in both cases the state is unchanged. Fails when either code differs or the state after the command differs from the state before.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(array.all(export.documents_without_record(S), D =>
            command.result(cmd:sprite.repeat_last_export(S, D)) == Err("sprite.no_last_export")
            and command.leaves_state_unchanged(cmd:sprite.repeat_last_export(S, D))))
        & holds(command.result(cmd:sprite.repeat_last_export(S, export.unknown_document())) == Err("document.not_found")
            and command.leaves_state_unchanged(cmd:sprite.repeat_last_export(S, export.unknown_document())))).
evidence := sampled(gen.RepeatExportSession, 100).
```

#### AC-PXL-931.12 — Unknown sprite is refused
- **Criterion:** When the record of a document is of kind `File` and its sprite is no longer in the document, `cmd:sprite.repeat_last_export` returns `err:sprite.not_found` and the state is unchanged. Fails when the code differs or the state changes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(array.all(export.documents_with_missing_sprite(S), D =>
            command.result(cmd:sprite.repeat_last_export(S, D)) == Err("sprite.not_found")
            and command.leaves_state_unchanged(cmd:sprite.repeat_last_export(S, D))))).
evidence := sampled(gen.RepeatExportSession, 100).
```

#### AC-PXL-931.13 — Last export query of an unknown document
- **Criterion:** `qry:sprite.last_export` called with a document id that is not open returns `err:document.not_found`. Fails when the query returns any other value for an unknown document.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(array.all(export.unopened_document_ids(S), D => qry:sprite.last_export(S, D) == Err("document.not_found")))).
evidence := sampled(gen.RepeatExportSession, 100).
```

#### AC-PXL-931.14 — Repeat does not change the document
- **Criterion:** After 100 generated sessions in which `cmd:sprite.repeat_last_export` succeeds, the saved head, checked-out head, dirty flag, project location and history of the document equal their values before the command. Fails when any of them differs.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions with a remembered export of an open document")].
do := [cmd("cmd:sprite.repeat_last_export")].
expect := [saved_head_unchanged == true, checked_out_head_unchanged == true, dirty_unchanged == true, project_location_unchanged == true, history_unchanged == true].
```

#### AC-PXL-931.15 — Repeat refusals are returned as the repeated command returns them
- **Criterion:** In 100 generated sessions where the repeated command is refused for a format limit, a changed frame range or a layer selection that no longer matches, `cmd:sprite.repeat_last_export` returns the same error code as the repeated command run alone, and the state is unchanged. Fails when the code differs or the state changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions where the repeated export hits a format limit, a changed frame range or a changed layer selection")].
do := [cmd("cmd:sprite.repeat_last_export")].
expect := [error_code_equals_repeated_command_code == true, state_unchanged == true].
```

#### AC-PXL-931.16 — Repeat effect list
- **Criterion:** For every record of 100 generated sessions, with a retained destination and without one, `cmd:sprite.repeat_last_export` emits the effects `PickFile` followed by `WriteFiles`, and the `suggested_name` of the pick request equals the file name remembered in the record. Fails when the order differs or `suggested_name` differs.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(array.all(export.documents_with_file_record(S), D =>
            command.effect_kinds(cmd:sprite.repeat_last_export(S, D)) == ["PickFile", "WriteFiles"]
            and command.suggested_name(cmd:sprite.repeat_last_export(S, D)) == export.remembered_file_name(S, D)))).
evidence := sampled(gen.RepeatExportSession, 100).
```

#### AC-PXL-931.17 — Fallback dialog stores the new token
- **Criterion:** After 100 generated repeats that fell back to the dialog because no destination was retained, the `destination` of the record written by the repeat equals the `FileToken` the dialog returned. Fails when `destination` holds a different token or `None` after a successful write.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "repeats that fall back to the dialog and are completed by a picked file")].
do := [cmd("cmd:sprite.repeat_last_export")].
expect := [destination_equals_picked_token == true].
```

#### AC-PXL-931.18 — Successful repeat replaces the record
- **Criterion:** After 100 generated successful repeats, the `LastExport` record of the document has the same `options` as before the repeat and a new `serial`, greater than every `serial` issued earlier in the session (a serial is never reused). Fails when `options` differ or the serial is not greater than every earlier serial.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "successful repeats of a remembered export")].
do := [cmd("cmd:sprite.repeat_last_export")].
expect := [options_equal_before == true, serial_greater_than_every_earlier_serial == true].
```

#### AC-PXL-931.19 — A browser host keeps the token only while the permission is granted
- **Criterion:** With a browser host whose file handle answers `queryPermission` with `granted`, `denied` or `prompt`, after a successful dialog export `destination` is `Some` only when the answer was `granted`, and no permission prompt is shown (`requestPermission` is not called). Fails when `destination` is `Some` for an answer other than `granted`, or when `requestPermission` is called during the export.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [browser_host(), file_handle("write")].
do := [for_each(A, ["granted", "denied", "prompt"], [set_query_permission(A), cmd("cmd:sprite.export_file")])].
expect := [destination_some_only_when_granted == true, request_permission_calls == 0].
```

#### AC-PXL-931.20 — The token is in no saved file, document or command envelope
- **Criterion:** After a session in which a dialog export through a host that retains the token is followed by `cmd:document.close` or by `cmd:project.save`, the `FileToken` of `destination` appears in no saved file, in no document and in no command envelope other than the host's answer to a pick request. Fails when the token appears in a saved file, in the document, or in any other command envelope.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [host_retains_token(), dialog_export_completed()].
do := [for_each(C, ["cmd:document.close", "cmd:project.save"], [cmd(C)])].
expect := [token_in_saved_files == false, token_in_document == false, token_in_command_envelopes_except_pick_answer == false].
```


### REQ-PXL-932 — Close All

- **Statement:** `cmd:sprite.close_all` closes every open document in tab order as one transition, refuses the whole set without change when a document is dirty and `confirmed` is false, in use by an agent session, or when none is open, and retains each closed document for reopening.
- **Priority:** must

#### AC-PXL-932.1 — All or none

- **Criterion:** For 300 generated sessions with 0 to 8 open documents, some dirty and some held by an agent session, `cmd:sprite.close_all` with `confirmed` false returns `err:document.unsaved_changes` when any is dirty (and none is in use), with the state equal by `PartialEq` before and after; with `confirmed` true and no document in use it closes all of them and returns their ids in tab order; with no open document it returns `err:sprite.no_open_documents`; with a document in use it returns `err:document.in_use`. Zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        (holds(array.len(close_all.open_documents(S)) == 0)
            => holds(cmd:sprite.close_all(S, false) == Err("sprite.no_open_documents")))
        & (holds(array.len(close_all.open_documents(S)) > 0 and close_all.any_in_use(S))
            => holds(cmd:sprite.close_all(S, true) == Err("document.in_use")))
        & (holds(array.len(close_all.open_documents(S)) > 0 and (\+ close_all.any_in_use(S)) and close_all.any_dirty(S))
            => holds(cmd:sprite.close_all(S, false) == Err("document.unsaved_changes")))
        & (holds(array.len(close_all.open_documents(S)) > 0 and (\+ close_all.any_in_use(S)))
            => holds(result.is_ok(cmd:sprite.close_all(S, true))))).
evidence := sampled(gen.CloseAllSession, 300).
```

#### AC-PXL-932.2 — Retention and active document

- **Criterion:** After a successful `cmd:sprite.close_all` of 300 generated sessions with `files.closed_retention_min` greater than 0, `qry:sprite.closed_documents` lists the closed documents newest first, so that the record of the last tab is first, `active_document` is `None`, no `LastExport` record remains, and each `cmd:sprite.reopen_closed` restores one document with its title. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "sessions with 1 to 8 open documents", "files.closed_retention_min greater than 0")].
do := [cmd("cmd:sprite.close_all"), cmd("qry:sprite.closed_documents"), cmd("cmd:sprite.reopen_closed")].
expect := [closed_documents_newest_first_is_reverse_tab_order == true, active_document_is_none == true, last_export_records_remaining == 0, reopened_title_equals_closed_title == true].
```

#### AC-PXL-932.3 — Successful close returns ids in tab order
- **Criterion:** For 300 generated sessions with at least one open document and none in use, `cmd:sprite.close_all` with `confirmed` true returns `Ok` with the list of the open documents' ids in tab order. Fails when the list is in another order, misses a document or holds a document that was not open.

- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        holds(array.len(close_all.open_documents(S)) > 0 and (\+ close_all.any_in_use(S)))
        => holds(command.result(cmd:sprite.close_all(S, true)) == Ok(close_all.open_documents(S)))).
evidence := sampled(gen.CloseAllSession, 300).
```

#### AC-PXL-932.4 — Refusals return their code and keep the state
- **Criterion:** For 300 generated sessions, each refusal of `cmd:sprite.close_all` returns its code (`err:sprite.no_open_documents` when none is open, `err:document.in_use` when one is held by an agent session, `err:document.unsaved_changes` when one is dirty and `confirmed` is false) and leaves the state unchanged. Fails when a code differs or the state after the refusal differs from the state before.
- **Verification:** unit
- **Class:** exact

- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        (holds(array.len(close_all.open_documents(S)) == 0)
            => holds(command.result(cmd:sprite.close_all(S, false)) == Err("sprite.no_open_documents")
                     and command.leaves_state_unchanged(cmd:sprite.close_all(S, false))))
        & (holds(array.len(close_all.open_documents(S)) > 0 and close_all.any_in_use(S))
            => holds(command.result(cmd:sprite.close_all(S, true)) == Err("document.in_use")
                     and command.leaves_state_unchanged(cmd:sprite.close_all(S, true))))
        & (holds(array.len(close_all.open_documents(S)) > 0 and (\+ close_all.any_in_use(S)) and close_all.any_dirty(S))
            => holds(command.result(cmd:sprite.close_all(S, false)) == Err("document.unsaved_changes")
                     and command.leaves_state_unchanged(cmd:sprite.close_all(S, false))))).
evidence := sampled(gen.CloseAllSession, 300).
```

#### AC-PXL-932.5 — Close all removes tabs and adds no history
- **Criterion:** After `cmd:sprite.close_all` succeeds in 300 generated sessions, the number of open tabs is zero and the length of the history is equal to its length before the command. Fails when a tab remains open or the history length changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "sessions with 1 to 8 open documents, none in use")].
do := [cmd("cmd:sprite.close_all")].
expect := [open_tab_count_after == 0, history_length_after == history_length_before].
```

#### AC-PXL-932.6 — Every success closes all, every refusal closes none
- **Criterion:** For 300 generated sessions, when `cmd:sprite.close_all` returns `Ok` every document open before it is closed afterwards, and when it returns `Err` no open document is closed. Fails when an `Ok` leaves an open document open or an `Err` closes any document.
- **Verification:** unit
- **Class:** exact

- **Verification:** unit
- **Class:** exact

```formal
statement := all(S, app_state,
        (holds(result.is_ok(command.result(cmd:sprite.close_all(S, true))))
            => holds(array.len(close_all.open_documents(state_of(cmd:sprite.close_all(S, true)))) == 0))
        & (holds(result.is_err(command.result(cmd:sprite.close_all(S, true))))
            => holds(close_all.open_documents(state_of(cmd:sprite.close_all(S, true))) == close_all.open_documents(S)))).
evidence := sampled(gen.CloseAllSession, 300).
```

#### AC-PXL-932.7 — Confirmed close resets dirty documents first
- **Criterion:** With `confirmed` true in 100 generated sessions with dirty documents, each dirty document is reset to its saved head before it closes, through a `RefUpdate` with reason `Recovery`. Fails when a dirty document closes at any other head or no `Recovery` update is emitted for it.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions with one or more dirty documents, none in use")].
do := [cmd("cmd:sprite.close_all")].
expect := [each_dirty_document_reset_to_saved_head == true, ref_update_reason_is_recovery_for_each_dirty_document == true].
```

#### AC-PXL-932.8 — Close all keeps the project open
- **Criterion:** After `cmd:sprite.close_all` succeeds in 100 generated sessions, the project is still open with the same project id as before the command. Fails when the project is closed or its id changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sessions with a project open and documents open")].
do := [cmd("cmd:sprite.close_all")].
expect := [project_open_after == true, project_id_after == project_id_before].
```

#### AC-PXL-932.9 — Confirmed Close All lists each dirty document once
- **Criterion:** When `cmd:sprite.close_all` is refused with `err:document.unsaved_changes` the shell opens `ui:modal.close_all` (`frontend/application-shell/documents-and-fullscreen.md` §3.5), and when the user presses `Discard and close all` in the modal, the modal lists each dirty document once and the command is then submitted with `confirmed` true. Fails when a dirty document is listed twice or not at all, or when the command is submitted with `confirmed` false.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("three open documents D1, D2, D3 in tab order, D1 and D3 dirty, none in use")].
do := [click("ui:menu.file.close_all"), observe("ui:modal.close_all"), click("ui:modal.close_all.discard")].
expect := [modal_title == "Close all documents?", modal_dirty_names == ["D1", "D3"], modal_buttons == ["Discard and close all", "Cancel"], open_tabs_after_discard == [], commands_sent_last == [cmd:sprite.close_all(true)]].
```


### REQ-PXL-1760 — The File menu rows of the parity commands submit their commands and enable as their rows state

- **Statement:** Each File menu row this file defines (`ui:menu.file.save_copy_as`, `ui:menu.file.repeat_last_export`, `ui:menu.file.close_all`) submits the command of its row, is enabled only when the predicate named by its row holds, and the browser host binds no chord to Close all.
- **Priority:** must

#### AC-PXL-1760.1 — Save copy as row submits the export with a file pick

- **Criterion:** Choosing `ui:menu.file.save_copy_as` with a sprite active submits `cmd:sprite.export_file` and requests a file pick, and with no sprite active the row is disabled. Fails when the submitted command differs, no file pick is requested, or the row is enabled with no sprite active.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_active()].
do := [click("ui:menu.file.save_copy_as"), set_no_sprite_active(), read_row_enabled("ui:menu.file.save_copy_as")].
expect := [command_submitted == "cmd:sprite.export_file", file_pick_requested == true, row_enabled_without_sprite_active == false].
```

#### AC-PXL-1760.2 — Repeat last export row runs the last export again

- **Criterion:** The row `ui:menu.file.repeat_last_export` has the label "Repeat last export"; choosing it with a document that has a remembered export runs `cmd:sprite.repeat_last_export` again, and with no remembered export the row is disabled (`last_export_available` false). Fails when the label differs, the repeat does not run or the row is enabled while `last_export_available` is false.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [document_with_last_export()].
do := [click("ui:menu.file.repeat_last_export"), set_no_last_export(), read_row_enabled("ui:menu.file.repeat_last_export"), read_row_label("ui:menu.file.repeat_last_export")].
expect := [command_submitted == "cmd:sprite.repeat_last_export", repeat_export_runs == 1, row_enabled_without_last_export == false, row_label == "Repeat last export"].
```

#### AC-PXL-1760.3 — Close all row submits the unconfirmed close

- **Criterion:** Choosing `ui:menu.file.close_all` with documents open submits `cmd:sprite.close_all` with `confirmed` false, and with no document open the row is disabled (`document_open` false). Fails when the submitted `confirmed` is not false or the row is enabled with no document open.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [documents_open(1)].
do := [click("ui:menu.file.close_all"), set_no_document_open(), read_row_enabled("ui:menu.file.close_all")].
expect := [command_submitted == "cmd:sprite.close_all", confirmed_field == false, row_enabled_without_document_open == false].
```

#### AC-PXL-1760.4 — Mod+Shift+W runs no Close all in the browser host

- **Criterion:** In the browser host, with documents open, pressing `Mod+Shift+W` runs no `cmd:sprite.close_all`, because the browser profile binds no chord to Close all. Fails when any `cmd:sprite.close_all` runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [browser_host(), documents_open(1)].
do := [key("Mod+Shift+W")].
expect := [close_all_commands_run == 0].
```


## 6. Tests

### TEST-PXL-930 — Verification of Save Copy As

- **Verifies:** AC-PXL-930.1, AC-PXL-930.2, AC-PXL-930.3
- **Method:** integration test over generated documents with a before and after comparison of the session state, and a round-trip test through `cmd:sprite.import`.

### TEST-PXL-931 — Verification of Repeat Last Export

- **Verifies:** AC-PXL-931.1, AC-PXL-931.2, AC-PXL-931.3, AC-PXL-931.4, AC-PXL-931.5, AC-PXL-931.6, AC-PXL-931.7, AC-PXL-931.8, AC-PXL-931.9, AC-PXL-931.10, AC-PXL-931.11, AC-PXL-931.12, AC-PXL-931.13, AC-PXL-931.14, AC-PXL-931.15, AC-PXL-931.16, AC-PXL-931.17, AC-PXL-931.18, AC-PXL-931.19, AC-PXL-931.20
- **Method:** integration test against a fresh export of the same sprite, table unit test of the refusals, a replay test of the record lifetime and a host-double test of the retained destination.

### TEST-PXL-932 — Verification of Close All

- **Verifies:** AC-PXL-932.1, AC-PXL-932.2, AC-PXL-932.3, AC-PXL-932.4, AC-PXL-932.5, AC-PXL-932.6, AC-PXL-932.7, AC-PXL-932.8, AC-PXL-932.9
- **Method:** unit test over generated sessions with a state-equality check after each refused command, and an integration test of the retained records.

### TEST-PXL-1760 — Verification of the File menu rows of the parity commands

- **Verifies:** AC-PXL-1760.1, AC-PXL-1760.2, AC-PXL-1760.3, AC-PXL-1760.4
- **Method:** ui-interaction


## 7. UI rows defined here

The menu tables of `frontend/application-shell/menus-file-edit-view-image-layer-select.md` are numbered by position (their `noema` definitions give each entry the id `1000 * (menu number + 1)` plus its position), so this file defines the three File menu rows and the UI owner merges them into section 1 of that file after `ui:menu.file.close_document` (Close all), after `ui:menu.file.export_as` (Save copy as) and after `ui:menu.file.export_sheet` (Repeat last export).

| ID | Label | Action | Shortcut | Enabled | Checked | Description |
|---|---|---|---|---|---|---|
| `ui:menu.file.save_copy_as` | Save copy as… | `cmd:sprite.export_file` (file pick) | `Mod+E` | `sprite_active` | — | Writes a copy of the active sprite in a chosen format and leaves the document, its location and its dirty state unchanged (REQ-PXL-930). |
| `ui:menu.file.repeat_last_export` | Repeat last export | `cmd:sprite.repeat_last_export { document: <active document> }` | `Mod+Shift+X` | `last_export_available` | — | Runs the last export of the active document again with its remembered options (REQ-PXL-931). |
| `ui:menu.file.close_all` | Close all | `cmd:sprite.close_all { confirmed: false }` (the confirmed form is submitted after the modal of `documents-and-fullscreen.md` §3.5) | `Mod+Shift+W` (browser: not bound) | `document_open` | — | Closes every open document (REQ-PXL-932). |
[checks: AC-PXL-932.6]

## 8. Errors and other tables

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.no_last_export` | The document has no remembered export. | `cmd:sprite.repeat_last_export` |
| `err:sprite.no_open_documents` | No document is open. | `cmd:sprite.close_all` |

`SessionState` gains the field `last_exports: Map<Id<Document>, LastExport>` (empty at the start of a session; session state, never saved) and `LastExport` takes serials from one counter, `next_export_serial: u64` (starts at 1). `cmd:sprite.export_file` and `cmd:sheet.export` set the record of §3 rule 1; `cmd:sheet.export` already keeps its last-used options in session state and now keeps them in this field. The fields are raised for ARCH `state-model.md` §2.

## 9. Export Area (REQ-PXL-1120)

Sources, fetched 2026-12-12. The pixel editor Exporting page (https://www.pixel-editor.org/docs/exporting/) describes File > Export > Export As with the fields Frames, Resize, Animation Direction, Apply pixel ratio and Export for Twitter, and does not name an area. The menu definition (https://github.com/pixel-editor/pixel-editor/blob/main/data/gui.xml) has under File > Export the entries Export As, Export Sprite Sheet, Export Tileset and Repeat Last Export, and no entry named Export Area. The dialog source (`src/app/ui/export_file_window.cpp` and `data/widgets/export_file.xml`) has an Area field next to Resize, filled by `fill_area_combobox` from the sprite and the area saved with the document, and the issue that asked for it (https://github.com/pixel-editor/pixel-editor/issues/645, "Export selection", closed in August 2022) says the field offers exporting only the selection; the community pages and the CLI option `--slice` name the area of a slice as the third choice. The entry labels of `fill_area_combobox` were not read, so the labels are not claimed here. Result of the check: "File > Export Area" is not an pixel editor menu item. The feature behind the name is the Area field of Export As, whose choices are the whole sprite, the selection when one exists, and a slice. Eidovra specifies the selection and rectangle choices as their own command and menu row (ADR-1270) and leaves the whole sprite to `cmd:sprite.export_file` and a slice to its `crop` (REQ-PXL-820). Where the pages are silent, the behaviour below is an Eidovra decision.

### type:ExportArea

- **Owner:** PXL

```rust
/// The area rule of cmd:sprite.export_area (payload only; never stored, never part of a document).
pub enum ExportArea {
    Selection,              // the bounding rectangle of the sprite's current selection (qry:mask.get, MaskInfo.bounds)
    Rect(RasterRect),       // an explicit rectangle in canvas pixels; for MCP, CLI and SDK callers and for a rectangle typed in the dialog
}
```

### cmd:sprite.export_area — Export one rectangle of the sprite

- **Satisfies:** REQ-PXL-1120
- **Gating:** REQ-PXL-1120
- **Effects:** eff:PickFile, eff:WriteFiles
- **Limits:** limit.pxl_encode_output_max
- **Payload:** `SpriteExportAreaRequest { document: Id<Document>, sprite: Id<Sprite>, area: ExportArea, options: ExportOptions }`. `options` is the `ExportOptions` of `formats/types.md` §2 with `crop` at `None`.
- **Result:** `SpriteExportFileResult { report: ExportReport }`, the result of the `cmd:sprite.export_file` it runs.
- **Errors:** err:document.not_found, err:sprite.not_found, err:sprite.export_area_no_selection, err:sprite.export_area_crop_set, err:sheet.crop_outside_canvas, err:sprite.export_would_drop_data, err:sprite.format_limit_exceeded, err:sprite.export_option_unsupported, err:sprite.export_frame_range, err:sprite.export_layer_not_found.
- **Undo:** none. The document is not changed.
- **Surfaces:** UI: `ui:menu.file.export_area` (section 9.2); MCP tool `sprite_export_area`; CLI `eidovra sprite export-area (--selection | --rect <x,y,w,h>) --save-as <file>` with the option flags of `--save-as` (`classic/part-d.md` §3); the CLI option `--crop` of REQ-PXL-820 is the same rule for the one-shot command line.
[checks: PC-C1-56, PC-C1-57, PC-C1-58, PC-C1-59, PC-C1-60, PC-C1-61, PC-C1-62, AC-PXL-1120.5, AC-PXL-1120.6]

**Decision predicates of §9.** `export_area.document_exists(State, Document)` and `export_area.sprite_exists(State, Document, Sprite)` hold when the document is open and the sprite belongs to it. `export_area.crop_set(Options)` holds when `Options.crop` is `Some`. `export_area.no_selection(State, Document, Sprite, Area)` holds when `Area` is `Selection` and `MaskInfo.bounds` of `qry:mask.get` for the pair is `None`. `export_area.rect_invalid(State, Sprite, Area)` holds when `Area` is `Rect(r)` and `r` has a width or height of 0 or is not wholly inside the canvas. `export_area.rect_of(State, Document, Sprite, Area)` is `MaskInfo.bounds` for `Selection` and `r` for `Rect(r)`. `export_area.effective(State, Document, Sprite, Area, Options)` is `Options` with `crop` set to `Some(export_area.rect_of(State, Document, Sprite, Area))`; rows 6 to 10 apply the guards of `cmd:sprite.export_file` (`formats/pxl-chunks.md` §8.3, same predicates) to it. `export_area.exported_state(State, Sprite, Options)`, `export_area.exported_result(State, Sprite, Options)`, `export_area.pick(Sprite, Options)` and `export_area.write(State, Sprite, Options)` are the state, the result, the `FilePickRequest` and the `FileWriteRequest` of `cmd:sprite.export_file` run on `{ sprite, options }`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ export_area.document_exists(State, Document)` | `err:document.not_found` | `REQ-PXL-1120` |
| 2 | `\+ export_area.sprite_exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-1120` |
| 3 | `export_area.crop_set(Options)` | `err:sprite.export_area_crop_set` | `REQ-PXL-1120` |
| 4 | `export_area.no_selection(State, Document, Sprite, Area)` | `err:sprite.export_area_no_selection` | `REQ-PXL-1120` |
| 5 | `export_area.rect_invalid(State, Sprite, Area)` | `err:sheet.crop_outside_canvas` | `REQ-PXL-1120` |
| 6 | `options_allow_drop(export_area.effective(State, Document, Sprite, Area, Options)) == false and eidovra_only_data_present(State, Sprite)` | `err:sprite.export_would_drop_data` | `REQ-PXL-1120` |
| 7 | `encoded_output_bytes(State, Sprite, export_area.effective(State, Document, Sprite, Area, Options)) > limit.pxl_encode_output_max` | `err:sprite.format_limit_exceeded` | `REQ-PXL-1120` |
| 8 | `option_unsupported(export_area.effective(State, Document, Sprite, Area, Options), format(Options))` | `err:sprite.export_option_unsupported` | `REQ-PXL-1120` |
| 9 | `frame_selection_invalid(State, Sprite, export_area.effective(State, Document, Sprite, Area, Options))` | `err:sprite.export_frame_range` | `REQ-PXL-1120` |
| 10 | `layer_selection_not_unique(State, Sprite, export_area.effective(State, Document, Sprite, Area, Options))` | `err:sprite.export_layer_not_found` | `REQ-PXL-1120` |
| 11 | `true` | `ok(export_area.exported_state(State, Sprite, export_area.effective(State, Document, Sprite, Area, Options)), export_area.exported_result(State, Sprite, export_area.effective(State, Document, Sprite, Area, Options)), [PickFile(export_area.pick(Sprite, export_area.effective(State, Document, Sprite, Area, Options))), WriteFiles(export_area.write(State, Sprite, export_area.effective(State, Document, Sprite, Area, Options)))])` | `REQ-PXL-1120` |

**Semantics.**

1. **The area rule.** `Selection` is the bounding rectangle of the selection at the moment the command runs (`MaskInfo.bounds`, always inside the canvas because a selection is clipped to it, `selection/commands.md` section on `qry:mask.get`). The rectangle is the area, not the mask: pixels inside the bounds that the selection does not cover are exported as they are, and the shape of the selection never cuts the image. With no selection the command is refused with `err:sprite.export_area_no_selection`; it never falls back to the whole sprite. `Rect(r)` is used as given and must lie wholly inside the canvas with a width and height of at least 1, the rule of the CLI `--crop` (`classic-gaps/sequence-cli.md` §5); a rectangle outside the canvas is `err:sheet.crop_outside_canvas`.
2. **The export.** The command is `cmd:sprite.export_file` run with `crop` set to the area rectangle, so the crop applies before trim and scale as `formats/types.md` §2 and `sheets/index.md` §2.6 state. Everything else in `options` is used as given: the format and its options (a format that refuses `crop`, the `.pixel-editor` format among them, returns `err:sprite.export_option_unsupported` with detail `crop`), the frame selection (default every frame, each cropped to the same rectangle, because the selection belongs to the sprite and not to a frame), the layer selection, the direction, the scale, the trim and the file name pattern.
3. **A caller's crop.** `options.crop` must be `None`: a second rectangle is `err:sprite.export_area_crop_set`, so the area is never ambiguous.
4. **Effects.** The effect list is that of `cmd:sprite.export_file`: `PickFile` for the destination (the dialog is the Export As dialog, with its fields of `formats/modern-formats.md` §10 and the area shown as a read-only line giving the rectangle) and `WriteFiles`, gated by the capability `export.write`. The command never names a path.
5. **Record.** A successful export replaces the `LastExport` record of the document (section 3) with kind `File` and the options that include the computed `crop`. Repeat Last Export therefore repeats the same rectangle, not the selection at the time of the repeat.
6. **The document.** Nothing in the document, its location, its dirty state or its history changes.
[checks: PC-C1-63, AC-PXL-1120.9, AC-PXL-1120.10, AC-PXL-1120.7, AC-PXL-1120.11, AC-PXL-1120.8]

### 9.2 The File menu row

Placed in section 1 of `frontend/application-shell/menus-file-edit-view-image-layer-select.md` after `ui:menu.file.export_project` and before the last separator, as the entry 1021 of the File menu.

The row `ui:menu.file.export_area` (label "Export area…", action `cmd:sprite.export_area { document: <active document>, sprite: <active sprite>, area: Selection }` with an options form and a file pick, enabled by `mask_active`, description "Exports the bounds of the selection of the active sprite as an image") is defined in that file, section 1. [checks: PC-C1-64]

The row has no default chord (pixel editor names none; the check presses every default chord of the keymap, ADR-1643 item 6), and is disabled while the sprite has no selection, so `err:sprite.export_area_no_selection` is reached only by MCP, CLI and SDK callers and by a selection cleared between the row's state and its submission. [checks: PC-C1-65, AC-PXL-1120.14]

### 9.3 Requirement

#### REQ-PXL-1120 — Export Area

- **Statement:** `cmd:sprite.export_area` exports the bounding rectangle of the sprite's selection (or a given rectangle inside the canvas) with the options of `cmd:sprite.export_file`, changes nothing in the document, refuses a missing selection, a rectangle outside the canvas and a second crop with its own error, and its File menu row is enabled exactly when a selection exists.
- **Priority:** must

##### AC-PXL-1120.1 — The area is the selection bounds

- **Criterion:** For 300 generated sprites with a non-empty selection (rectangular, elliptical and lasso shapes, 1 to 8 frames, formats `Png`, `Gif`, `Bmp`, `Tga`, `Jpeg` and `Svg`), the bytes written by `cmd:sprite.export_area` with `area: Selection` equal the bytes written by `cmd:sprite.export_file` with the same options and `crop` equal to `MaskInfo.bounds`, and the exported image size equals the bounds size. Zero differing bytes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "sprites with a non-empty selection of any shape", "1 to 8 frames", "formats Png, Gif, Bmp, Tga, Jpeg and Svg")].
do := [cmd("cmd:sprite.export_area"), cmd("cmd:sprite.export_file")].
expect := [bytes_equal(area_bytes, file_bytes_with_crop_equal_to_mask_bounds) == true, exported_size_equals_bounds_size == true].
```

##### AC-PXL-1120.2 — Refusals leave the state unchanged

- **Criterion:** In 300 generated cases the command returns `err:sprite.export_area_no_selection` for `Selection` with no selection, `err:sheet.crop_outside_canvas` for a `Rect` that is empty or not wholly inside the canvas, `err:sprite.export_area_crop_set` when `options.crop` is `Some`, `err:sprite.export_option_unsupported` for `format: Pxl`, `err:document.not_found` and `err:sprite.not_found` for unknown ids, each with the state equal by `PartialEq` before and after and no effect emitted. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(300, "export area requests with no selection, an empty or outside rectangle, a set crop, the Pxl format and unknown ids")].
do := [cmd("cmd:sprite.export_area")].
expect := [error_code_equals_decision_table_row == true, state_after == state_before, effects_emitted == 0].
```

##### AC-PXL-1120.3 — The document is unchanged and the record is fixed

- **Criterion:** For 200 generated documents (clean and dirty), after a successful `cmd:sprite.export_area` the saved head, checked-out head, dirty flag, project location and undo stack equal their values before; `qry:sprite.last_export` returns a `File` record whose `options.crop` equals the exported rectangle; after the selection is changed, `cmd:sprite.repeat_last_export` writes the same rectangle. Zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(200, "documents, clean and dirty, with a selection")].
do := [cmd("cmd:sprite.export_area"), cmd("cmd:mask.select_rect"), cmd("cmd:sprite.repeat_last_export")].
expect := [document_state_equal_before_and_after == true, last_export_crop_equals_exported_rectangle == true, repeated_rectangle_equals_first_rectangle == true].
```

##### AC-PXL-1120.4 — The menu row

- **Criterion:** In 100 generated sessions the row `ui:menu.file.export_area` is enabled exactly when the active sprite has a selection, and its action payload names the active document and sprite with `area: Selection`. Zero mismatches.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [generated(100, "sessions with and without a selection")].
do := [open_menu("ui:menu.file")].
expect := [export_area_row_enabled_equals_selection_present == true, export_area_row_payload_names_active_document_and_sprite == true].
```

##### AC-PXL-1120.5 — Format limit and dropped data are refused unchanged
- **Criterion:** For 100 generated export area requests whose effective options hit `err:sprite.format_limit_exceeded` or `err:sprite.export_would_drop_data`, `cmd:sprite.export_area` returns exactly that code and the state is unchanged. Fails when a different code is returned or the state changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "export area requests whose encoded output exceeds the format limit or whose options would drop eidovra-only data")].
do := [cmd("cmd:sprite.export_area")].
expect := [error_code_equals_expected_code == true, state_after == state_before].
```

##### AC-PXL-1120.6 — Invalid frame range and missing layer are refused unchanged
- **Criterion:** For 100 generated export area requests with an invalid frame range or a layer selection that is missing, `cmd:sprite.export_area` returns `err:sprite.export_frame_range` or `err:sprite.export_layer_not_found` respectively and the state is unchanged. Fails when a different code is returned or the state changes.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "export area requests with an invalid frame range or a missing layer")].
do := [cmd("cmd:sprite.export_area")].
expect := [error_code_equals_expected_code == true, state_after == state_before].
```

##### AC-PXL-1120.7 — A format that refuses crop reports the detail crop
- **Criterion:** For every format that refuses `crop`, including `format: Pxl`, `cmd:sprite.export_area` returns `Err("sprite.export_option_unsupported")` with the detail `crop`. Fails when the code differs or the detail is any other value.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(F, export_format,
        holds(export.refuses_crop(F) => command.error_detail(cmd:sprite.export_area(export.request_with_format(F)), "crop") == "crop"
              and command.result(cmd:sprite.export_area(export.request_with_format(F))) == Err("sprite.export_option_unsupported"))).
evidence := exhaustive.
```

##### AC-PXL-1120.8 — Export area effects are the export effects
- **Criterion:** For every export area request the effect list of `cmd:sprite.export_area` is `PickFile` for the destination followed by `WriteFiles`, and the capability required of `WriteFiles` is `export.write`. Fails when the list differs, the order differs, or the capability is any other name.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(R, export_area_request,
        holds(command.effect_kinds(cmd:sprite.export_area(R)) == ["PickFile", "WriteFiles"]
              and command.required_capability(cmd:sprite.export_area(R), "WriteFiles") == "export.write")).
evidence := sampled(gen.ExportAreaRequest, 300).
```

##### AC-PXL-1120.9 — Selection area keeps uncovered pixels
- **Criterion:** For 100 generated selections with a non-rectangular shape (elliptical and lasso), the golden image of `cmd:sprite.export_area` with `area: Selection` contains the pixels inside the bounding rectangle that the selection does not cover as they are in the sprite, and no pixel is cut by the shape of the selection. Fails when any pixel of the bounds differs from the sprite pixel at that position by even one channel value.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(100, "sprites with an elliptical or lasso selection", "bounds inside the canvas")].
do := [cmd("cmd:sprite.export_area")].
golden := sprite_pixels_within_bounds_per_case().
tolerance := exact.
expect := [exported_pixels == golden].
```

##### AC-PXL-1120.10 — Crop applies before trim and scale
- **Criterion:** For 50 generated export area requests with `trim` and a scale set, the exported image equals the image of the same sprite cropped to the area first, then trimmed, then scaled, pixel for pixel. Fails when any exported pixel differs from that reference.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(50, "export area requests with trim and a scale")].
do := [cmd("cmd:sprite.export_area")].
golden := crop_then_trim_then_scale_reference().
tolerance := exact.
expect := [exported_pixels == golden].
```

##### AC-PXL-1120.11 — Remaining options are used as given
- **Criterion:** For 50 generated export area requests with format and format options, frame, layer, direction, scale, trim and name options, the exported files equal the files of the same options run through `cmd:sprite.export_file` with `crop` set to the area rectangle, pixel for pixel and name for name. Fails when any file, pixel or name differs.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [generated(50, "export area requests with format and format options, frame, layer, direction, scale, trim and name options")].
do := [cmd("cmd:sprite.export_area")].
golden := export_file_with_crop_reference().
tolerance := exact.
expect := [exported_files_equal_golden == true, exported_names_equal_golden == true].
```

#### AC-PXL-1120.12 — The Export area row opens an options form and a file pick

- **Criterion:** Choosing `ui:menu.file.export_area` with a sprite that has a selection shows an options form and a file pick. Fails when no options form is shown or no file pick is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_selection()].
do := [click("ui:menu.file.export_area")].
expect := [options_form_shown == true, file_pick_shown == true].
```

#### AC-PXL-1120.13 — The Export As dialog shows the area as a read-only rectangle

- **Criterion:** When the Export As dialog opens from `cmd:sprite.export_area`, it shows the area as a read-only line giving the rectangle that the command exports, for `area: Selection` and for `area: Rect(r)`. Fails when the area line is editable or gives a rectangle other than the one exported.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_selection(), export_as_dialog_opened_from("cmd:sprite.export_area")].
do := [for_each(A, ["Selection", "Rect(r)"], [cmd("cmd:sprite.export_area", area(A))])].
expect := [area_line_read_only == true, area_line_rectangle == exported_rectangle].
```

#### AC-PXL-1120.14 — A pressed chord runs no Export area action

- **Criterion:** With a sprite that has a selection, pressing in turn every default chord of the keymap (`shortcuts/index.md` §5; ADR-1643 item 6) runs no `cmd:sprite.export_area`, because the row `ui:menu.file.export_area` names no default chord. Fails when a pressed chord runs `cmd:sprite.export_area`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("a sprite with a selection"), fixture("the default keymap of shortcuts/index.md section 5, every default chord listed")].
do := [array.map(keymap.default_chords, C => press(C))].
expect := [commands_sent_named("cmd:sprite.export_area") == 0].
```


### TEST-PXL-1120 — Verification of Export Area

- **Verifies:** AC-PXL-1120.1, AC-PXL-1120.2, AC-PXL-1120.3, AC-PXL-1120.4, AC-PXL-1120.5, AC-PXL-1120.6, AC-PXL-1120.7, AC-PXL-1120.8, AC-PXL-1120.9, AC-PXL-1120.10, AC-PXL-1120.11, AC-PXL-1120.12, AC-PXL-1120.13, AC-PXL-1120.14
- **Method:** integration test against a plain export with the same crop, table unit test of the refusals with a state-equality check, an integration test of the record and the unchanged document, and a UI interaction test of the menu row.

### 9.4 Errors

| Code | Meaning | Returned by |
|---|---|---|
| `err:sprite.export_area_no_selection` | The area is `Selection` and the sprite has no selection. | `cmd:sprite.export_area` |
| `err:sprite.export_area_crop_set` | `options.crop` is already set; the area is the only rectangle. | `cmd:sprite.export_area` |
