# Recover files

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-145 (defined with the registry row, `application-shell/panel-registry.md` §1.5) and REQ-UI-874. The panel kind is `PanelKind::Recovery` (`common.md` §1). The panel's identifier `ui:panel.recovery` and its four control identifiers (the list, Refresh, Recover and Discard) are defined by the rows of `application-shell/panel-registry.md` §1 and §1.3, and this document defines none of them a second time: it states the layout, the data, the states, the focus order and the acceptance criteria of that panel. The recovery data and commands are PER's (`persistence/autosave-recovery.md` §4: `qry:autosave.recoverable`, `cmd:autosave.probe`, `cmd:autosave.recover`; `persistence/commands-project-document.md`: `cmd:project.discard_recovery`).

## Recover files panel

Lists the projects that a crash left with pending recovery and recovers or discards them. It is a left-region panel that no preset holds; it is opened from Window › Panels and by the start-up notification (REQ-UI-145). It does not require a document (`requires_document` is false in the registry row).

### Layout (px)

```
+-- Recover files ------------------------------------------ [Refresh] --+ 24
| Project           Last autosave          Unsaved documents   State     | 20
| meadow_scene      2026-12-07 22:41       3                   -         | 20
| fox_study         2026-12-06 09:12       1                   open      | 20
+-------------------------------------------------------------------------+
| 2 projects can be recovered              [Recover]   [Discard]          | 24
+-------------------------------------------------------------------------+
```

- Rows 20 px; the footer 24 px; the Last autosave column shows "no autosave" when `last_autosave_at` is absent; the State column is empty for an entry not yet recovered and reads "open" when `open_project` is `Some`.
- The state is shown as a word, never by colour alone.

### Data source

- `qry:autosave.recoverable` for every row: `RecoverableProject { location, name, last_autosave_at, dirty_documents, open_project }`, in the order of the session list. No other data path exists. The panel re-reads it when `cmd:autosave.probe` completes (the receipt `evt:app.receipt` reports the number of entries) and when `cmd:autosave.recover` or `cmd:project.discard_recovery` completes.

### Controls

The control identifiers are those of the registry (`application-shell/panel-registry.md` §1.3); this table states the enable rules only.

| Control | Enable rule | Command |
|---|---|---|
| Refresh | always | `cmd:autosave.probe` with the recent-project locations held in the session, at most `RECOVERY_PROBE_MAX`; disabled while a probe is running |
| Recover (button, double-click, Enter on a row) | a row is focused and its `open_project` is `None` | `cmd:autosave.recover { location, wait_lock_ms: 0 }` for that row |
| Discard (button, Delete on a row) | a row is focused | opens the destructive Confirm modal "Discard the unsaved work of <name>? This cannot be undone." with Cancel (default) and Discard; Discard sends `cmd:autosave.recover` first for an entry not yet open, then `cmd:project.discard_recovery { project, confirmed: true }`; for an entry already open it sends only the second; Cancel sends nothing |

A row whose recovery is running shows "recovering" in the State column and its buttons are disabled until the command completes. A refusal is shown under the list with its code and message (`err:autosave.not_recoverable`, `err:project.limit_exceeded`, `err:project.opening`, `err:project.already_open`, `err:store.locked`, `err:store.corrupt`, `err:store.not_found`, `err:store.unsupported_format`, `err:project.no_recovery`, `err:store.confirmation_required`), and the entry stays in the list.

### Selection

The focused row is panel-local focus. The panel writes no selection. A project leaves the list when it is saved, discarded or no longer pending (`persistence/autosave-recovery.md` §4.2), and the focus then moves to the next row, or to Refresh when the list is empty.

### States

| State | Text |
|---|---|
| Empty list | "No projects to recover." |
| Probing | The Refresh button reads "Refreshing…" and is disabled; the rows already known stay visible |
| Row recovering | "recovering" in the State column |
| Refused | The code and message under the list |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

Recover (`cmd:autosave.recover`); Discard… (as the Controls table); Copy project name (`CopyText` of the project name); Copy location (`CopyText` of the location text). The two copy entries are local actions (`common.md` §6) and send no envelope.

### Keyboard

Focus order: Refresh, the list, Recover, Discard. In the list ArrowUp and ArrowDown move the focused row, Home and End go to the first and last row, Enter is Recover, Delete starts Discard. In the Confirm modal focus starts on Cancel, Escape cancels, and focus returns to the row that opened it.

### Accessibility

The list is a `listbox` named "Recoverable projects"; each row name reads the project, its last autosave, its unsaved document count and its state, for example "meadow_scene, last autosave 22:41, 3 unsaved documents". A change of the list, for example after Refresh, is announced as "2 projects can be recovered" or "No projects to recover.".

### Native and browser

The listed locations differ by host (native paths, browser origin storage) and are PER's. The panel's behaviour is identical in both.

### REQ-UI-874 — The recovery panel shows only the list and sends only the four commands
- **Statement:** The panel's rows are exactly the entries of `qry:autosave.recoverable`, in order, with the empty text when the list is empty; Refresh sends `cmd:autosave.probe`, Recover sends `cmd:autosave.recover`, and Discard sends `cmd:project.discard_recovery` only after the confirmation; selecting a row and opening the panel send nothing.
- **Priority:** must

#### AC-UI-874.1 — Rows and empty text
- **Criterion:** For lists of 0, 1 and 3 generated entries the panel shows 0, 1 and 3 rows in list order with the three columns equal to the entry fields, the empty list shows "No projects to recover.", and focusing every row and opening the panel send 0 envelopes, with zero differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [recoverable_list(0), recoverable_list(1), recoverable_list(3), runs(20)].
do := [open_panel(), focus_each_row()].
expect := [rows_for_list_0 == 0, rows_for_list_1 == 1, rows_for_list_3 == 3, rows_in_list_order == true, columns_equal_entry_fields == true, empty_list_text == "No projects to recover.", envelopes_sent == 0, differences_over_runs == 0].
```

#### AC-UI-874.2 — Refresh, Recover and Discard envelopes
- **Criterion:** Refresh sends exactly 1 `cmd:autosave.probe` and is disabled until it completes; Recover on an entry with `open_project` `None` sends exactly 1 `cmd:autosave.recover` with that entry's location and `wait_lock_ms` 0, and Recover is disabled for an entry that is open; Discard on an entry not yet open sends, after Confirm, exactly 1 `cmd:autosave.recover` and then exactly 1 `cmd:project.discard_recovery` with `confirmed: true`, and Cancel sends 0 envelopes, with zero differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [recoverable_entry(open_project(None())), recoverable_entry(open_project(Some(open))), confirm_modal(), runs(20)].
do := [click("Refresh"), click("Recover"), click("Discard"), click("Confirm"), click("Discard"), click("Cancel")].
expect := [refresh_envelopes == [cmd:autosave.probe()], refresh_disabled_until_complete == true, recover_envelopes == [cmd:autosave.recover(location(entry), wait_lock_ms(0))], recover_disabled_when_open == true, discard_envelopes == [cmd:autosave.recover(location(entry), wait_lock_ms(0)), cmd:project.discard_recovery(confirmed(true))], cancel_envelopes == 0, differences_over_runs == 0].
```

#### AC-UI-874.3 — Refusal keeps the entry
- **Criterion:** When `cmd:autosave.recover` answers `err:store.locked`, the code and message are shown under the list, the entry stays in the list, and its buttons are enabled again, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [recoverable_entry(), recover_answers(Err("store.locked")), runs(10)].
do := [click("Recover")].
expect := [error_line == Err("store.locked"), error_line_shows_code_and_message == true, entry_in_list == true, buttons_enabled == true, differences_over_runs == 0].
```

### TEST-UI-874 — Recovery panel
- **Verifies:** AC-UI-874.1, AC-UI-874.2, AC-UI-874.3
- **Method:** ui-interaction
