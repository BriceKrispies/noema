# Camera presets

Owner: UI (WG-6849 slice gen). Shared rules: `common.md`, `common-requirements.md`. Identifier `ui:panel.gen_camera_presets` (right-dock panel). Requirements REQ-UI-1407. Domain specification: `rendering/pixel-3d.md` sections 2 and 4. The registry row proposed for `application-shell/panel-registry.md` is in the table below until the coordinator moves it.

| ID | Title | Default side | Dockable | Requires document | Behaviour defined in |
|---|---|---|---|---|---|
| `ui:panel.gen_camera_presets` | Camera presets | right | yes | no | `panels/gen-camera-presets.md` |

## 1. Purpose

Lists, creates, edits and applies reusable camera presets (orthographic, isometric by angles or slope, front, top-down, perspective) and shows the exact projection each produces.

A `local:` action in the tables below is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

## 2. Layout (px, egui logical points)

```
+-- Camera presets ------------------------------------------------ [x] --+ 24
| [+ New] [Duplicate] [Delete]     Search [ iso........ ]               | 24
+----------------------------------------------------------------------+
| dimetric-2-1        128x128  2:1                                       | 20
| isometric-true      128x128  yaw 45 pitch 35.264                       | 20
| isometric-slope-2-1 128x128  slope 2:1                                 | 20
| military            128x128  ...                                       | 20
+----------------------------------------------------------------------+
| Name [ isometric-true ]  Spec (o) Preset ( ) Angles ( ) Slope          | 24
| Yaw [45] Pitch [35.264]  Size [128] x [128]  ppm [16]                  | 24
| Projection: gx (0.707, 0.408) gz (-0.707, 0.408) v 0.816  exact: no    | 24
| [Apply to camera] [Save]                                               | 24
+----------------------------------------------------------------------+
```

| Region | Size | Tokens |
|---|---|---|
| Toolbar | 24 | `control_fill` |
| List | `ROW_H` 20 virtualized | `panel`, selection `selection_bg` |
| Editor form | 4 rows of `PROP_ROW_H` 24 | `control_fill`, projection line `numeric_small` |
| Action row | 24 | Apply uses the `accent` primary style |

Density: the metrics are the `Standard` values of `design-system/tokens.md` section 5; at `Compact` density row and field heights take the `Compact` values of that table and no region changes order.

### Window sizes

| Window | Panel rectangle | Behaviour |
|---|---|---|
| 1920 x 1080 | 1580, 56, 340, 480 | Default preset rectangle of `ui:ws.three_d` (workspace file section 2) |
| 1366 x 768 | 1026, 56, 340, 480 | Same order of regions; the panel keeps its default width, height follows the dock |
| 1024 x 640 | 800, 56, 200, 560 | Compact collapse steps of the workspace; below `PANEL_MIN_W` 180 and `PANEL_MIN_H` 120 the panel becomes a rail tab and opens as an overlay |

## 3. Data sources

- `qry:camera.preset_list`, `qry:camera.iso_projection` (each field edit, pure), `qry:camera.get` (target camera).

No other data path exists (`common.md` section 4.1).

## 4. Controls and command bindings

| Control | Sends or reads | Enabled when | Result |
|---|---|---|---|
| New, Save (new) | `cmd:camera.preset_create` | form valid | Preset added; refusal shows `err:camera.invalid_projection`, `err:camera.duplicate_name` |
| Save (existing) | `cmd:camera.preset_update` | a preset is selected and the form changed | Preset replaced; cameras that applied it are unchanged (copy semantics) |
| Delete | `cmd:camera.preset_delete` | selected preset is not shipped | Shipped presets cannot be deleted (button disabled with tooltip) |
| Duplicate | `cmd:camera.preset_create` with the copied value and name `<name>-copy` | preset selected | Preset added |
| Spec kind, yaw, pitch, slope, size, ppm fields | `qry:camera.iso_projection` | always | Projection line refreshes; `exact: no` in `warning` for non power-of-two slopes |
| Spec kind choice Perspective, with field of view, near and far fields | `qry:camera.iso_projection` is not used; the projection line is the entered values and nothing is sent | always | The preset holds `ProjectionFamily::Perspective` (owner decision 2026-12-12, `rendering/camera.md` section 7.3 as amended); applying it sends `cmd:camera.preset_apply`, and the binding's pixel render is a perspective render, not a view mode |
| Apply to camera | `cmd:camera.preset_apply` | a camera target is active (binding or scene view) | Camera replaced by a copy; one history entry |
| Search | `local:filter` | always | List filtered by name and tags |

## 5. Selection

Panel-local (selected preset).

## 6. States

**Text table: ui:panel.gen_camera_presets.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `search_no_hits(Presets)` | `"No presets match the search."` | `-` | `REQ-UI-1407` |
| 2 | `loading(Presets)` | `"Loading"` | `-` | `REQ-UI-1407` |
| 3 | `error(Command)` | `"{code} - {message}"` | `-` | `REQ-UI-1407` |
| 4 | `no_preset_selected(Selection)` | `"Select a preset first."` | `-` | `REQ-UI-1407` |
| 5 | `form_invalid(Form)` | `"Fix the invalid fields first."` | `-` | `REQ-UI-1407` |
| 6 | `form_unchanged(Form)` | `"Change a field to save."` | `-` | `REQ-UI-1407` |
| 7 | `shipped_preset(Preset)` | `"Shipped presets cannot be deleted."` | `-` | `REQ-UI-1407` |
| 8 | `no_camera_target(Camera)` | `"Open a render binding or scene view."` | `-` | `REQ-UI-1407` |
| 9 | `invalid_spec(Projection)` | `"{code} - {message}"` | `-` | `REQ-UI-1407` |
| 10 | `inexact_slope(Projection)` | `"exact: no"` | `-` | `REQ-UI-1407` |
| 11 | `ppm_differs(Camera)` | `"ppm differs from the art direction; Apply does not change it."` | `-` | `REQ-UI-1407` |
| 12 | `true` | `"Camera presets"` | `-` | `REQ-UI-1407` |

Six states: ready (row 12), empty (row 1), loading (row 2, shown after 150 ms), error (row 3, with Retry), disabled (rows 4 to 8), and the panel-specific states (rows 9 to 11).

| State | Text and placement |
|---|---|
| No presets match | row 1 of the text table |
| No camera target | Apply disabled with the tooltip row 8 of the text table |
| Invalid spec | Projection line in `error` with the code, row 9 of the text table |
| Loading, error, stale | As `common.md` sections 2 and 8; a failed command shows its `err:` code and message on the error line (20 px) at the bottom of the panel and leaves the panel value unchanged |

## 7. Interactions

- Double-click on a row applies the preset.
- Editing a field never changes any camera until Apply or Save; the list shows an unsaved marker.
- ppm is advisory and is shown with a warning if it differs from the art direction `pixels_per_metre`; Apply never changes the art direction.

## 8. Context menu

| Entry | Sends | Available when |
|---|---|---|
| Apply | `cmd:camera.preset_apply` | preset, camera target |
| Duplicate | `cmd:camera.preset_create` | preset |
| Delete | `cmd:camera.preset_delete` | not shipped |

## 9. Keyboard and focus

Keymap context: `Panel:gen_camera_presets` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

| Key | Behaviour |
|---|---|
| Tab, Shift+Tab | Next or previous control in the panel, then the next panel (`common.md` section 7) |
| Escape | Cancel the current gesture or draft; then leave an inline editor; never closes the panel |
| Shift+F10, Menu | Open the context menu at the focused row or node |
| Delete | Delete the focused item through its command, with the confirmation rule of `common.md` section 6 |
| Enter | Activate the focused control or row (default action) |
| Enter | Apply the focused preset |
| F2 | Focus the name field |
| Up, Down, Home, End | List navigation |

Focus order: toolbar, search, list, form fields in order, Apply, Save.

The focus ring is the `focus_ring` token at `focus_w` (2 px), drawn outside the control; focus never lands on a disabled control.

## 10. Accessibility

| Element | Role and accessible name | Announcements |
|---|---|---|
| List | role `listbox`, name "Camera presets"; option name "<name>, <w> by <h>, <spec summary>" | Announces apply results |
| Projection line | role `status` | Announces the exactness flag |
| Fields | role `spinbutton`, name "Yaw, degrees" | Announces the new projection |

## 11. Native and browser

Identical.

### REQ-UI-1407 — Presets are applied by copy and validated

- **Statement:** Apply sends `cmd:camera.preset_apply`; Save sends `cmd:camera.preset_create` or `cmd:camera.preset_update`; field edits send only `qry:camera.iso_projection`.
- **Priority:** must

#### AC-UI-1407.1 — Field edits are queries

- **Criterion:** Editing yaw 5 times and pitch 5 times sends 10 queries and 0 commands; pressing Apply sends 1 `cmd:camera.preset_apply`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture("camera-presets-binding-open")].
do := [edit_yaw(5), edit_pitch(5), press_apply()].
expect := [iso_queries == 10, command_envelopes_before_apply == 0, apply_envelopes == 1].
```

### TEST-UI-1407 — Camera presets
- **Verifies:** AC-UI-1407.1
- **Method:** ui-interaction

