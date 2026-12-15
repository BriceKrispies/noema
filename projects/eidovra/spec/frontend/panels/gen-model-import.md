# Model import

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_model_import` (dialog-style panel). Requirements REQ-UI-1404. Domain specification: `geometry/model-import.md` sections 1 and 4. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_model_import` | Model import | right | yes | yes | `panels/gen-model-import.md` |

## 1. Purpose

Chooses a 3D model file (glTF, GLB, OBJ with MTL), previews what it contains and what would be dropped, sets import options, imports it as an asset and re-imports a changed file into an existing asset.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Model import ------------------------------------------------- [x] --+ 24
| File [ knight.glb ............................ ] [Choose...]          | 24
| Up axis [Y v]  Unit scale [1.0]  Ramp [nearest v]  Normals [file v]   | 24
+----------------------------------------------------------------------+
| Preview: 3 nodes · 200 triangles · 1 material · 1 texture · 1 skin    |
|  dropped: UV set 2 (x1), vertex colours (x1), camera (x1), light (x1) |
|  approximated: skin influences (x1: 6 to 4)                           |
+----------------------------------------------------------------------+
| Import mode (o) New asset  ( ) Re-import into [ knight v ]  [Import]  | 24
+----------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Form rows | `PROP_ROW_H` 24, label `LABEL_W` 120 | `control_fill` |
| Preview block | grows, rows `ROW_H` | `panel`; dropped lines `warning`, approximated `info` |
| Action row | 24 | `accent` fill on Import (accent-role list entry for the primary action) |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 40, 56, 300, 460 | Default preset rectangle of `ui:ws.three_d` (workspace file section 2) |
| 1366 x 768 | 40, 56, 300, 460 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | 64, 56, 200, 560 | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:model.import_preview` (refreshes when the file or an option changes; the file bytes come from the platform file picker effect, never from a path typed by the user), the re-import target list is `qry:model.hierarchy` roots of assets with import provenance.

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| Choose | `local:pick_file` (platform file effect) | always | Fills the file draft; the preview query runs |
| Companion files (buffers, textures, MTL) | `local:pick_companions` | file chosen | Listed under the file; an unsupplied reference shows `err:model.external_reference` with the URI |
| Options | `local:import_options` | always | Preview refreshed |
| Import | `cmd:model.import` | preview has no error | A job starts; the new asset opens in the 3D workspace on commit |
| Re-import | `cmd:model.reimport` | a target asset with import provenance chosen | A job; the conflict count is shown on completion |
| Cancel | `cmd:job.cancel` | job running | Job cancelled; nothing is committed |

## 5. Selection

None.

## 6. States

**Text table: ui:panel.gen_model_import.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Project)` | `"Open a document to import a model into."` | `-` | `REQ-UI-1404` |
| 2 | `no_file(File)` | `"Choose a model file (glTF, GLB or OBJ)."` | `-` | `REQ-UI-1404` |
| 3 | `loading(Preview)` | `"Loading"` | `-` | `REQ-UI-1404` |
| 4 | `error(Command)` | `"{code} - {message}"` | `-` | `REQ-UI-1404` |
| 5 | `preview_error(Preview)` | `"Fix the preview error first."` | `-` | `REQ-UI-1404` |
| 6 | `no_file_chosen(File)` | `"Choose a model file first."` | `-` | `REQ-UI-1404` |
| 7 | `no_import_target(Target)` | `"Choose an asset to re-import into."` | `-` | `REQ-UI-1404` |
| 8 | `no_job_running(Job)` | `"No import is running."` | `-` | `REQ-UI-1404` |
| 9 | `unsupported_format(File)` | `"FBX, Collada and Blender files are not supported."` | `-` | `REQ-UI-1404` |
| 10 | `limit_exceeded(Limit)` | `"{limit} is {value}, above the maximum of {maximum}."` | `-` | `REQ-UI-1404` |
| 11 | `nothing_importable(Preview)` | `"Every element was dropped."` | `-` | `REQ-UI-1404` |
| 12 | `external_reference(Companion)` | `"{code} - {uri}"` | `-` | `REQ-UI-1404` |
| 13 | `dropped_items(Preview)` | `"dropped: {items}"` | `-` | `REQ-UI-1404` |
| 14 | `approximated_items(Preview)` | `"approximated: {items}"` | `-` | `REQ-UI-1404` |
| 15 | `true` | `"Preview: {count} {count, plural, one {node} other {nodes}}, {triangles} triangles"` | `count (en-1)` | `REQ-UI-1404` |

Six states: ready (row 15), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 8), and the panel-specific states (rows 9 to 14).

| State | Text and placement |
|---|---|
| No file | row 2 of the text table |
| Unsupported | row 9 of the text table (`err:model.unsupported_format`) |
| Over limit | Names the limit, value and maximum: row 10 of the text table (`err:model.limit_exceeded`) |
| Nothing importable | row 11 of the text table (`err:model.nothing_importable`); Import disabled |
| Importing | Progress bar from the job; Cancel enabled |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- Dropping a file on the viewport opens this panel with the file chosen.
- The preview is a query on the file bytes; nothing is written to the document until Import.
- After import the report stays visible in the panel until closed so dropped and approximated items can be read.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Copy report | `local:copy` | preview shown |
| Remove companion | `local:pick_companions`: removes the row from the `companions` list that the next `cmd:model.import` or `qry:model.import_preview` carries in its payload; no command is sent by the removal itself | companion row |

## 9. Keyboard and focus

Keymap context: `Panel:gen_model_import` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Ctrl+Enter | Import |
| Alt+Down (file field) | Open file chooser |

Focus order: file field, Choose, option fields in order, mode radio group, target selector, Import.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| File field | role `textbox` read-only, name "Model file" | Announces the chosen file name |
| Preview block | role `region`, name "Import preview" | Announces counts and the number of dropped item kinds after each refresh |
| Import | role `button`, name "Import model" | Announces job progress at 25 % steps |

## 11. Native and browser

The file chooser is the platform picker; the browser profile reads the chosen file into memory and supplies companions by multi-select; no path is ever sent.

### REQ-UI-1404 — Import previews before it commits

- **Statement:** The panel shows the `qry:model.import_preview` report before any document change and sends `cmd:model.import` or `cmd:model.reimport` only on the Import press.
- **Priority:** must

#### AC-UI-1404.1 — Preview first

- **Criterion:** Choosing a file and changing 3 options sends 0 commands and 4 `qry:model.import_preview` queries; pressing Import sends 1 `cmd:model.import` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("lossy-gltf-file")].
do := [choose_file(), change_options(3), press_import()].
expect := [command_envelopes_before_import == 0, preview_queries == 4, import_envelopes == 1].
```

### TEST-UI-1404 — Model import
- **Verifies:** AC-UI-1404.1
- **Method:** ui-interaction

