# Export settings

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-425 to REQ-UI-429. Export profiles, targets, compile and
write are EXP's (`export/compile-pipeline.md`, commands and queries of section 8 and 9 there). This file defines
`ui:panel.export_settings` (registry: `application-shell/panel-registry.md`) and the `ui:control` ids of that file that the compile pipeline names as its surfaces.

## ui:panel.export_settings — Export settings

Edits the export profiles of the project or the active document, shows the sources and targets of the selected
profile, compiles it (a job), shows the compiled package's manifest and validation, and writes the package to a
destination.

### Layout (px)

```
+-- Export ------------------------------------------------------------------------------------+ 24
| Profiles       | Profile "forest_runtime"  [+ profile] [del] [duplicate]                       |
| * forest_rt    | v Targets (2)                                 [ui:control.export_settings.targets]        | 20
|   sprite_sheet | Target  format ERF 1.0   frames all   atlas MaxRects                           | 24
| + New          | Target  png sheet        frames tag walk                                       | 24
|                | v Sources (3)                                 [ui:control.export_settings.sources]        | 20
|                | fox_sprite   forest_scene   tree_set                                          | 20
|                | [ Compile ]  [ Validate ]  [ Write… ]                                         | 24
|                | v Package  request 9f3c…  files 12  256 KB  valid (0 errors)                 | 20
+--------------------------------------------------------------------------------------------------+
```

- Profile list 160 px; right column flexible. Rows 20 px; buttons 24 px high, minimum width 72 px.
- The package section appears after a compile and shows the manifest summary from `qry:export.package`.

### Window sizes

Workspace `ui:ws.export_compilation` (`workspaces/export-compilation.md`): the group "Right top" with the tab `export_settings`.
The panel body is the group rectangle below its 24 px tab strip. The panel header is 24 px and the package section 20 px when shown;
the editor column is the body less the header.

| Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|
| 1920×1080 | 1560, 56, 360, 520 | Body 496. Profile list 160 px beside the editor (200 px). Header 24 leaves 472 px for the editor column: the buttons row (24) and the package row (20) leave 428 px, 21 rows of 20 px for the targets and sources. |
| 1366×768 | 1006, 56, 360, 520 | Body 496, as at 1920×1080: profile list 160 px beside the editor; 21 rows. |
| 1024×640 | 800, 56, 200, 560 | Not a rail: body 536. The profile list and the editor cannot sit side by side in 200 px, so they are two steps: the profile list, then the editor with a Back button. The editor column is 512 px high after the header; less the buttons row and the package row (44 px) that leaves 468 px: 23 rows of 20 px. |

### Controls and sections (identifiers named by the compile pipeline)

The registry (`application-shell/panel-registry.md`) is the only list of `ui:panel.*` ids (rulings-r1 R10.4). The controls and sections of this panel therefore carry ids of the kind `ui:control`, which the compile pipeline cites as its surfaces. Each of the nine former `ui:panel.export_settings.*` ids is withdrawn and superseded by the `ui:control` id of the same last segment (DEF-UI-R4-751). In prose a section is named by its heading, for example "the package section".

| Identifier | Meaning | Command |
|---|---|---|
| `ui:control.export_settings.profiles` | The profile list | `qry:export.profile_list` (view) |
| `ui:control.export_settings.add_profile` | The `+` button and New row | `cmd:export.profile_create` |
| `ui:control.export_settings.delete_profile` | The `del` button | `cmd:export.profile_delete` |
| `ui:control.export_settings.targets` | The target editor (format, frames, atlas options) | reads the profile with `qry:export.profile_get`; writes `cmd:export.profile_update` with the whole profile (the command replaces the value; there is no field patch) |
| `ui:control.export_settings.sources` | The source list and its add/remove controls. Add opens a picker of the document's assets and scenes (`qry:asset.list`, `qry:scene.get`); the picked source is appended to the profile value, and `cmd:export.profile_update` sends the whole profile (DEF-UI-R1-340) | `cmd:export.profile_update` |
| `ui:control.export_settings.compile` | The Compile button | `cmd:export.compile` (job) |
| `ui:control.export_settings.package` | The package section (manifest, files, sizes) | `qry:export.package` (view) |
| `ui:control.export_settings.validate` | The Validate button | `qry:export.validate_package` (query, no envelope) |
| `ui:control.export_settings.write` | The Write… button, destination pick and confirmation (flow below) | `cmd:ui.export_pick_destination`, `cmd:ui.export_cancel` (UI shell, requested in `_interfaces.md` C-29), then `cmd:export.write` |

Withdrawn identifiers (kept so that references in other areas resolve until they are updated):

| Identifier | Status |
|---|---|
| `ui:panel.export_settings.profiles` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.profiles`. |
| `ui:panel.export_settings.add_profile` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.add_profile`. |
| `ui:panel.export_settings.delete_profile` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.delete_profile`. |
| `ui:panel.export_settings.targets` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.targets`. |
| `ui:panel.export_settings.sources` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.sources`. |
| `ui:panel.export_settings.compile` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.compile`. |
| `ui:panel.export_settings.package` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.package`. |
| `ui:panel.export_settings.validate` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.validate`. |
| `ui:panel.export_settings.write` | Withdrawn: a dotted `ui:panel` id is not a registry row (R10.4); superseded by `ui:control.export_settings.write`. |

Profile edits send the whole profile value. `cmd:export.profile_update` takes `expected_revision` as a payload field
(`{ id, expected_revision: Option<RevisionId>, profile }`, `export/compile-pipeline.md`); it is the one place the stale-edit
check is made, so the envelope carries no separate precondition for this command (DEF-UI-R1-340; `common.md` §4.2 applies
to commands that have no such field). The panel sends the profile's `expected_revision` in the payload. A refused revision
re-reads the profile and shows its error line.

### Data source

- `qry:export.profile_list` (document-scoped and project-scoped lists), `qry:export.profile_get` (selected profile),
  `qry:export.package` after compile, `qry:export.validate_package` for the validation report.
- Source names come from `qry:asset.list` and `qry:scene.get` for the scene sources.

### Compile and write

- Compile sends `cmd:export.compile` and displays the job's progress from `qry:job.get`; the result is the request hash.
  When the job completes the package section updates from `qry:export.package` (the job result re-enters through
  `Command::EffectResult`, ARCH).
- Write needs a compiled package: the button is disabled with "Compile first" otherwise.
- Destination flow (DEF-UI-R1-339; the panel never calls `transition` and never waits for an effect, `contracts.md` §4, §5):
  1. Write sends `cmd:ui.export_pick_destination` `{ request_hash }`. The shell's transition records `UiState::pending_export = { request_hash, request_id, destination: None }` and returns `Effect::PickFile(FilePickRequest { purpose: export directory, request_id })`.
  2. The picker result re-enters as `Command::EffectResult` carrying `request_id`. The shell's transition stores the chosen `ExportDestination::Directory(token)` (or `BrowserStorage` on the browser) in `pending_export.destination`. A cancelled picker clears `pending_export` and shows no error.
  3. While `pending_export.destination` is set, the panel shows the confirmation "Write 12 files to <destination name>?" with Write and Cancel. Write sends `cmd:export.write` `{ request_hash, destination, overwrite: false }`, with `destination` read from `pending_export`. Cancel sends `cmd:ui.export_cancel`.
  4. On `err:export.destination_exists` the panel shows the overwrite confirmation. Its OK sends `cmd:export.write` with the same `destination` (still in `pending_export`) and `overwrite: true`; Cancel sends `cmd:ui.export_cancel`. A successful write clears `pending_export`.
  5. Refusal (DEF-UI-R3-625). If `cmd:export.write` returns `err:permission.path_refused` (SEC rule F-SEC-08: the destination is outside the filesystem scope), the shell shows the notification of that code (`application-shell/commands-queries.md` section 6), clears `pending_export` as `cmd:ui.export_cancel` does, and the Write… button returns to its initial state. The compiled package is unchanged. No picker state survives the refusal: no destination is shown, and the user picks one again through `cmd:ui.export_pick_destination`.

### Selection

The selected profile is panel-local. The profile is not a `SelectionTarget` kind and is not in CR-2: profiles are not domain selection, so the selected profile id is a
view value held in `UiState` for this panel instance (never written to the document).

Virtualization: the profile list, the sources and targets, and the validation rows can each exceed 200 rows in a large project. Each list renders only its `ListWindow` of `[scroll_row - 8, scroll_row + visible_rows + 8)` (`OVERSCAN_ROWS` 8, `common.md` §9.2) with the 20 px row height. Each list is limited to 65 536 rows (`common.md` §9.3); beyond that the list shows "Showing the first N. Refine the search." in its error region.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no profile | "No export profile. Use + profile to create one." |
| Empty: no compiled package | "Not compiled. Use Compile." |
| Loading | "Loading..." in the editor column, shown after 150 ms (`common.md` §2) |
| Stale | "Package out of date. Compile again." when the profile changed after the package was compiled; Write is disabled until Compile runs |
| Validation errors | Count "N errors" in the package line; each error is a row with its `err:export.*` code |
| Compile running | Compile button shows the job percent and a Cancel that sends `cmd:job.cancel` |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |
| Destination refused | The notification of `err:permission.path_refused` (`application-shell/commands-queries.md` section 6); no destination is shown; Write… is enabled again and the package stays compiled |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Compile, Delete profile, Duplicate | "Select a profile first." |
| Write… | "Compile first." |
| Validate | "Compile first." |
| Remove, Move up, Move down | "Select a target or source first." (Move up on the first row: "This is the first row."; Move down on the last: "This is the last row.") |
| Cancel (job) | "No job is running." |

### Context menu

On a profile: Duplicate (`cmd:export.profile_create` with a copy), Delete, Compile, Write. On a target or source:
Remove (`cmd:export.profile_update`), Move up, Move down.

### Keyboard

Profile list: Up and Down. Ctrl+Enter starts Compile (the keymap's compile binding, the keymap's binding).
Escape cancels a running job's button focus only; the job is cancelled by its Cancel button.

Keymap context: Up, Down, Ctrl+Enter and Escape are default bindings of commands in the keymap context `Panel:ui:panel.export_settings` (ADR-1515). Ctrl+Enter is the default of `cmd:export.compile`; users rebind it with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. The workspace context `Workspace:ui:ws.export_compilation` binds none of them. None is browser-reserved (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L, Ctrl+Shift+N), so the browser profile binds the same chords.

### Accessibility

The package status is a live region (polite). Compile progress is announced at each 10 % step.

- The profile list is a `listbox` named "Export profiles, <N> profiles"; the editor is named "Export settings, profile <name>".
- Selection: choosing a profile announces "Profile <name> selected" once; moving focus with Up and Down announces nothing.
- Non-colour cues: the selected profile carries the `*` mark (as in the layout) and `selected = true`; a validation error carries the text "error" and its `err:export.*` code; a disabled control's reason is its description.
- Reduced motion: the progress percentage is text and the bar fills without easing; the two-step view change at 1024×640 is instant.

### Native and browser

Native writes to the chosen directory. Browser: `ExportDestination::BrowserStorage` (OPFS folder) or the download
path of PLAT (ADR-0904); the panel offers the choice the platform supports and names the destination in the status.

### REQ-UI-425 — Profile list and target editing
- **Statement:** The profile list shows `qry:export.profile_list` sorted by name; target and source edits send one `cmd:export.profile_update` each with the whole profile value.
- **Priority:** must

#### AC-UI-425.1 — Whole-value update
- **Criterion:** Changing one target's format sends one `export.profile_update` whose payload contains the full profile and a precondition equal to the profile's `expected_revision`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("export-profile", "one target"), panel("ui:control.export_settings.targets")].
do := [edit_format("ui:control.export_settings.targets", target(1))].
expect := [envelopes_sent == 1, last_envelope_name == "export.profile_update", payload_contains_full_profile == true, payload_expected_revision == expected_revision(profile)].
```

### REQ-UI-426 — Compile is a job with progress
- **Statement:** Compile sends one `cmd:export.compile`, shows progress from `qry:job.get`, and updates the package section only after the job completes.
- **Priority:** must

#### AC-UI-426.1 — Package after completion
- **Criterion:** The package section shows "Not compiled" until the job's status is Done, and then shows the manifest of `qry:export.package`, with zero mismatches over 5 compiles.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("export-profile"), compiles(5)].
do := [click("ui:control.export_settings.compile"), until_job_status("Done")].
expect := [package_text_before_done == "Not compiled", package_section == qry:export.package(request), mismatches == 0].
```

### REQ-UI-427 — Write requires a package and a destination
- **Statement:** Write is disabled without a compiled package. It sends `cmd:ui.export_pick_destination` first, and sends `cmd:export.write` only after the picker's result has been stored in `pending_export` and the user confirms.
- **Priority:** must

#### AC-UI-427.1 — Gate
- **Criterion:** Write with no package sends zero envelopes. A picker cancelled through `EffectResult` leaves `pending_export` empty and sends no `export.write`. A picked directory followed by the confirmation sends one `cmd:export.write` with `overwrite: false` and the stored destination.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scenario("write_without_package"), scenario("picker_cancelled"), scenario("picked_directory_confirmed")].
do := [click("ui:control.export_settings.write"), effect_result(picker_cancelled), confirm_write(picked_directory_confirmed)].
expect := [envelopes_sent(write_without_package) == 0, pending_export_after(picker_cancelled) == None(), export_write_sent(picker_cancelled) == 0, export_write_count(picked_directory_confirmed) == 1, last_export_write(picked_directory_confirmed) == cmd:export.write(overwrite(false), stored_destination)].
```

### REQ-UI-428 — Overwrite requires confirmation
- **Statement:** A write that receives `err:export.destination_exists` shows a confirmation and sends a second write with `overwrite: true`, to the same stored destination, only when the user confirms.
- **Priority:** must

#### AC-UI-428.1 — Confirmation
- **Criterion:** Declining sends zero further envelopes; confirming sends exactly one with `overwrite: true`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scenario("declined"), scenario("confirmed"), refusal("export.destination_exists")].
do := [write(), decline_overwrite(declined), confirm_overwrite(confirmed)].
expect := [envelopes_after_decline == 0, overwrite_true_sent_after_confirm == 1].
```

### REQ-UI-429 — Validation shows codes
- **Statement:** Each validation error is a row with its `err:export.*` code and message from `qry:export.validate_package`.
- **Priority:** must

#### AC-UI-429.1 — Rows
- **Criterion:** A report with 4 errors produces exactly 4 rows with codes; a valid report produces "0 errors".
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(array.len(ui.validation_rows(ui.validation_report(4))) == 4 and array.all(ui.validation_rows(ui.validation_report(4)), R => ui.row_has_error_code(R)) and ui.validation_summary(ui.validation_report(0)) == "0 errors").
evidence := concrete.
```

### REQ-UI-1248 — Export settings states, sizes and keymap context
- **Statement:** The panel shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.export_settings`.
- **Priority:** must

#### AC-UI-1248.1 — States, sizes and context
- **Criterion:** The states no-profile, no-compiled-package, loading, stale and compile-running render the exact texts of the States table (string equality, 5 of 5); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 1560,56,360,520, 1006,56,360,520 and 800,56,200,560, at tolerance 0; the visible editor rows are 21, 21 and 23 at those sizes; the two-step view at 1024x640 shows the profile list and the editor on separate steps; Ctrl+Enter, Escape, Up and Down are bound in `Panel:ui:panel.export_settings` and none is bound to a browser-reserved chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.export_settings"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_profile", "not_compiled", "loading", "stale", "compile_running"]), read_group_rects(), read_editor_rows(), read_two_step_view(), read_keymap_context(["Ctrl+Enter", "Escape", "Up", "Down"])].
expect := [state_texts == table_texts, group_rects == [[1560, 56, 360, 520], [1006, 56, 360, 520], [800, 56, 200, 560]], editor_rows == [21, 21, 23], two_step_at_1024 == true, keymap_context == "Panel:ui:panel.export_settings", reserved_chords_bound == 0].
```

### TEST-UI-1248 — Export settings states, sizes and keymap context
- **Verifies:** AC-UI-1248.1
- **Method:** ui-interaction

### TEST-UI-425 — Whole-value update
- **Verifies:** AC-UI-425.1
- **Method:** ui-interaction

### TEST-UI-426 — Job and package
- **Verifies:** AC-UI-426.1
- **Method:** integration

### TEST-UI-427 — Write gate
- **Verifies:** AC-UI-427.1
- **Method:** ui-interaction

### TEST-UI-428 — Overwrite
- **Verifies:** AC-UI-428.1
- **Method:** ui-interaction

### TEST-UI-429 — Validation rows
- **Verifies:** AC-UI-429.1
- **Method:** unit
