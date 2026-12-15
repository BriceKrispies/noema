# Project explorer and new-sprite modal

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-315 to REQ-UI-319 and REQ-UI-461. This file also defines
`ui:menu.file.new_sprite`, the modal that creates a sprite document, because it opens from the explorer.

## ui:panel.project_explorer — Project explorer

Shows the open projects and, inside each, its documents and the shared libraries (palettes, materials,
brushes, generator definitions, export profiles). It is the place to open, create, close and
rename documents.

### Layout (px)

```
+-- Project explorer ---------------------------------------------- [+] [filter ____] --+  24
| v Forest.eidp                                                                        |  20 row
|     v Documents                                                                      |
|         * forest_scene.eidd        (scene)       [active]                            |
|         o creature_fox.eidd       (asset)                                           |
|     > Libraries                                                                      |
|         > Palettes                                                                   |
|         > Materials                                                                  |
|         > Generators                                                                 |
|     > Export profiles                                                                |
| > Other.eidp  (closed; click to open)                                                |
+--------------------------------------------------------------------------------------+
```

- Row height 20 px; indent 14 px per level; disclosure 12 px; icon 16 px.
- Document rows show the kind hint (`DocumentKind`, a hint only; `decisions/ADR-0151`) and a dirty dot
  (6 px circle, DS warning colour) when `OpenDocument::is_dirty` is true.

### Data source

- `qry:asset.list` for the document's asset count only; the explorer does not list assets (that is the
  asset browser).
- `qry:palette.get`, `qry:material.list`, `qry:generator.list`, `qry:export.profile_list` for library
  children. These are read on expansion only, and the group rows show no count until expanded; when expanded, a
  group row shows its count in its header, for example "Palettes (2)" (DEF-UI-R1-318: the Layout and this rule agree).
- Open document set and dirty state come from `SessionState::documents` (ARCH) through `qry:app.status`.

### Controls

| Control | Action | Command |
|---|---|---|
| `+` | New document menu: New sprite (opens `ui:menu.file.new_sprite`), New scene, New asset document | New scene: `cmd:scene.create`; New asset document: `cmd:asset.create`; New sprite: the modal below |
| Double-click document | Make active; open its tab | `cmd:document.open` (PER, `{ project, document }`), local tab focus |
| Context > Rename | Inline rename | `cmd:document.rename` `{ document, name }` (PER) |
| Context > Duplicate | Copy the document | `cmd:sprite.duplicate` for sprite documents |
| Context > Close | Close, prompting when dirty | `cmd:document.close` `{ document, confirmed }` (PER; ADR-0869, REQ-PER-056: no `force` field); a clean document sends it with `confirmed` absent, a dirty one opens the prompt of REQ-UI-317 |
| Closed project row (click) | Open the project | `cmd:project.open` (PER) with the project's location; the browser lists OPFS projects first |
| "Open" button (no project open) | Open a project file | `Effect::PickFile` (PLAT); the chosen location then goes to `cmd:project.open` in the result's `Command::EffectResult` (see `common.md` §4.2 and `export-settings.md` for the same pattern) |
| "New" button (no project open) | Create a project | `cmd:project.new` (PER) |
| Library rows | Open the library's panel (Palettes, Materials, ...) | none (`LocalAction::OpenPanel`) |

Documents are created through `cmd:document.create` `{ project, name, kind, description }` (PER) and then populated by
the owner's command (for example `cmd:sprite.create`). The explorer never sends a document-creating command inside
the same transaction as the command that needs the new document's id, because a flat transaction cannot pass a result
forward; the two commands are separate envelopes (DEF-UI-R1-316). Commands named `document.*` and `project.*` belong to
PER (`contracts.md` section 9.1); this panel names them and does not define them.

### Selection

- A document row click makes that document active. The document is the active-document value
  (`SessionState::active_document`), not a selection target; the explorer shows the active row with a
  2 px DS accent bar on its left edge.
- Library rows are not selectable as domain entities; they open panels.
- The Generators group lists the generators of `qry:generator.list` (`{ project }`, ascending id order), the fourteen native libraries
  first, each row with its name, its latest version and its `origin` (`GeneratorOrigin`, SYN `libraries-and-mounts.md`). A native
  row shows the badge "Native" and has no Rename, Delete or Replace source entry and no editing control, because SYN refuses
  every change of a native library with `err:generator.native_readonly` (`libraries-and-mounts.md` §3, rule N4); the panel
  disables those entries with the reason "Native library, read only" and sends no command. An Eidos row (`origin` Eidos) offers
  Rename (`cmd:generator.rename`) and Delete (`cmd:generator.delete`). Double-click on any generator row opens it in
  `ui:panel.generator_graph` as a local action; a native library opens there in the read-only state of that panel (`generator-graph.md`, States).

### States

| State | Text |
|---|---|
| No project open | "No project is open. Open a project file or create one." with two buttons (Open, New) |
| Project with no documents | "This project has no documents. Use + to create one." |
| Filtered out | "No item matches the filter." |
| Loading | 3 skeleton rows at 150 ms delay |
| Error | `code — message` with Retry |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| New sprite | `cmd:sprite.create` | a project is open |
| Duplicate | `cmd:sprite.duplicate` | sprite document selected |
| Rename | `cmd:document.rename` | document row |
| Close | `cmd:document.close` | document row |
| Rename generator | `cmd:generator.rename` | an Eidos generator row (origin Eidos); disabled with "Native library, read only" on a native row |
| Delete generator | `cmd:generator.delete` | an Eidos generator row; disabled with "Native library, read only" on a native row |
| Expand all, Collapse all | local | always |

### Keyboard

Tree model of `common.md` §11: Up and Down move, Right and Left expand and collapse, Enter makes a
document active, F2 renames, Delete closes a document after the dirty prompt (never deletes a file).

### Accessibility

Tree role with `treeitem` rows; the dirty state is in the accessible name ("forest_scene, unsaved changes").

### Native and browser

Native: opening a project uses `PickFile` (PLAT). Browser: the project is in OPFS (ADR-0904) and the
open action lists OPFS projects, and offers the file picker for an external file. The explorer shows
the same rows in both.

### REQ-UI-315 — Explorer tree structure
- **Statement:** The explorer shows every open project with its documents and four library groups, in the order projects by open order, documents by tab order, libraries in the fixed order Palettes, Materials, Generators, Export profiles.
- **Priority:** must

#### AC-UI-315.1 — Fixed order
- **Criterion:** For two projects of 3 and 1 documents, the rows equal the fixed order with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(explorer_row_kinds(two_projects(3, 1)) == explorer_fixed_order(two_projects(3, 1))).
evidence := concrete.
```

### REQ-UI-316 — Dirty marker
- **Statement:** A document row shows the dirty dot exactly when `OpenDocument::is_dirty` returns true.
- **Priority:** must

#### AC-UI-316.1 — Dirty state follows revision
- **Criterion:** After an edit command the dot appears on the next frame; after save it is removed on the next frame; zero frames of mismatch over a scripted run of 50 edits and saves.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [document(), scripted_run(50)].
do := [apply_each_edit_or_save(50)].
expect := [dot_after_edit == true, dot_after_save == false, frame_mismatches == 0].
```

### REQ-UI-317 — Close with prompt
- **Statement:** Closing a dirty document opens a three-choice prompt (Save, Discard, Cancel). Save and Discard send one `cmd:document.close`-bearing envelope; Cancel sends nothing.
- **Priority:** must

Close choices (DEF-UI-R1-315):

| Choice | Envelope |
|---|---|
| Save | One `cmd:txn.apply` whose items are `cmd:project.save` `{ project }` (PER saves the project, which holds the document) and then `cmd:document.close` `{ document }` (`confirmed` absent, ADR-0869). The transaction is atomic: if the save fails, the transaction returns the save's error, the document stays open and dirty, and the close is not applied |
| Discard | The prompt is the destructive confirmation dialog "<name> has unsaved changes. Discard them? This cannot be undone." (Cancel is the default button); choosing Discard in it sends `cmd:document.close` `{ document, confirmed: true }` (ADR-0869, REQ-PER-056); without the dialog no envelope carries `confirmed: true` |
| Cancel | None |

#### AC-UI-317.1 — Prompt
- **Criterion:** Closing a dirty document shows the prompt with exactly three buttons; Cancel leaves the document open with zero envelopes sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [dirty_document()].
do := [close_document(), click("Cancel")].
expect := [prompt_button_count == 3, document_open_after_cancel == true, cancel_envelopes == 0].
```

#### AC-UI-317.2 — Save then close
- **Criterion:** Choosing Save on a dirty document sends one `cmd:txn.apply` whose first item is `cmd:project.save` and whose second is `cmd:document.close` with `confirmed` absent and no `force` field (ADR-0869, REQ-PER-056), and choosing Discard in the prompt sends exactly one `cmd:document.close` with `confirmed: true` and no `force` field, while Cancel sends none; with a failing save (`err:` code from PER) the document remains open and the error line is shown, with zero close effects.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [dirty_document(), failing_save_scenario()].
do := [close_document(), choose("Save"), close_document(), choose("Discard"), close_document(), choose("Cancel"), save_fails_then_close()].
expect := [save_envelope == cmd:txn.apply(items([cmd:project.save(), cmd:document.close(confirmed_absent())])), no_force_field == true, discard_envelopes == [cmd:document.close(confirmed(true))], cancel_envelopes == 0, failing_save_document_open == true, failing_save_error_line_shown == true, failing_save_close_effects == 0].
```

### REQ-UI-318 — New-sprite modal fields
- **Statement:** `ui:menu.file.new_sprite` collects the fields of `cmd:sprite.create` (`SpriteCreate { document, name, size, colour_mode, pixel_ratio, background: Option<PixelValue> }`), and sends one command on OK. The modal's own rules are in § ui:menu.file.new_sprite below.
- **Priority:** must

#### AC-UI-318.1 — Range
- **Criterion:** Width 0 or 4 097 shows `err:panel.invalid_number` and disables OK; width 1 and 4 096 are accepted; zero envelopes are sent while invalid.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [new_sprite_modal()].
do := [enter_width(0), enter_width(4097), enter_width(1), enter_width(4096)].
expect := [error_shown_at_0 == Err("panel.invalid_number"), ok_enabled_at_0 == false, ok_enabled_at_4097 == false, accepted_at_1 == true, accepted_at_4096 == true, envelopes_while_invalid == 0].
```

#### AC-UI-318.2 — Payload and refusal display
- **Criterion:** OK on a valid form with name "fox", 64 × 64, RGBA, pixel ratio 1:1, Transparent sends one `cmd:sprite.create` with `document` = the target document, `background = None`, `pixel_ratio` = 1:1. A name of 0 bytes is refused by the modal (`err:sprite.invalid_name` shown as the field tooltip, OK disabled, zero envelopes); a size the owner refuses returns `err:sprite.invalid_size`, shown in the modal's error line, and the document has no new sprite.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [new_sprite_modal(name("fox"), size(64, 64), colour_mode("RGBA"), pixel_ratio("1:1"), background("Transparent")), target_document()].
do := [click("OK"), enter_name(""), owner_refuses_size()].
expect := [envelopes_sent == 1, envelope == cmd:sprite.create(document(target_document()), background(None()), pixel_ratio("1:1")), name_zero_tooltip == Err("sprite.invalid_name"), ok_enabled_on_name_zero == false, envelopes_on_name_zero == 0, size_refusal_line == Err("sprite.invalid_size"), sprites_added_after_size_refusal == 0].
```

### REQ-UI-319 — Explorer keyboard and states
- **Statement:** The explorer follows the tree keyboard model and shows the state texts of this file.
- **Priority:** must

#### AC-UI-319.1 — Empty project text
- **Criterion:** A project with zero documents shows exactly the text of the States table for that case.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_zero_documents()].
do := [open_project_explorer()].
expect := [panel_text == "This project has no documents. Use + to create one.", text_differences == 0].
```

### REQ-UI-461 — Native generator libraries are listed read only
- **Statement:** The Generators group lists every row of `qry:generator.list`, shows each native library with origin Native, and offers no editing control on it; Eidos generators keep Rename and Delete.
- **Priority:** must

#### AC-UI-461.1 — Native rows
- **Criterion:** For a project with the fourteen native libraries and 2 Eidos generators, the group shows 16 rows, the first 14 with the badge "Native" and with Rename and Delete disabled with the reason "Native library, read only"; activating a disabled entry sends zero envelopes, and Rename and Delete on an Eidos row send one envelope each.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_generators(native(14), eidos(2))].
do := [expand("Generators"), activate_disabled_entry(native_row(1)), rename(eidos_row(1)), delete(eidos_row(1))].
expect := [generator_rows == 16, native_rows_badged == 14, native_rename_disabled == true, native_delete_disabled == true, disabled_reason == "Native library, read only", disabled_activation_envelopes == 0, eidos_rename_envelopes == 1, eidos_delete_envelopes == 1].
```

### TEST-UI-461 — Native generator rows
- **Verifies:** AC-UI-461.1
- **Method:** ui-interaction

### TEST-UI-315 — Explorer order
- **Verifies:** AC-UI-315.1
- **Method:** unit

### TEST-UI-316 — Dirty dot
- **Verifies:** AC-UI-316.1
- **Method:** ui-interaction

### TEST-UI-317 — Close prompt
- **Verifies:** AC-UI-317.1, AC-UI-317.2
- **Method:** ui-interaction

### TEST-UI-318 — New sprite fields
- **Verifies:** AC-UI-318.1, AC-UI-318.2
- **Method:** ui-interaction

### TEST-UI-319 — Empty text
- **Verifies:** AC-UI-319.1
- **Method:** ui-interaction

## New sprite modal (opened by `ui:menu.file.new_sprite`)

A modal dialog of the shell (`common.md` §6 uses the shell's modal). Fields and their mapping to `SpriteCreate`:

| Field | Control | Payload field |
|---|---|---|
| Target document | drop-down: the active document if it is a sprite document (default), any other sprite document of the project, or "New sprite document" | `document`. "New sprite document" sends `cmd:document.create` `{ project, name, kind: Sprite, description: "" }` as its own envelope first (`kind` as PER's `DocumentKind`), reads the new document id from its receipt, and then sends `cmd:sprite.create` as a second envelope (two history entries; the dialog says so) |
| Name | text, 1 to 128 UTF-8 bytes | `name: SpriteName` |
| Width, height | integers, 1 to 4 096 px, default 64 | `size: SpriteSize` |
| Colour mode | RGBA, Grayscale, Indexed; default RGBA | `colour_mode: ColorMode`. For Indexed the sprite gets the default palette that ASE creates for new Indexed sprites; the dialog shows no palette field |
| Pixel ratio | 1:1 default, or the owner's list of ratios | `pixel_ratio: PixelRatio` |
| Background | Transparent (default) or Background colour with a colour swatch | `background: None` for Transparent; `Some(rgba)` for a colour (replaces the earlier "Background layer" choice, which has no `SpriteCreate` field; DEF-UI-R1-316) |

Frame count and duration are set afterwards in the timeline (`cmd:frame.create`), so the dialog does not create frames.
OK sends the command(s) once; Cancel sends nothing. Owner refusals `err:sprite.invalid_name` and `err:sprite.invalid_size`
are shown on the field named in their `path` (tooltip) and in the error line of § Error line format (`common.md` §8). The dialog validates each field as the user types, and OK is disabled while any field is
invalid. Escape cancels; Enter activates OK when it is enabled.
