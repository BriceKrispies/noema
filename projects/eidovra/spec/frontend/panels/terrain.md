# Terrain

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-875 and REQ-UI-876, with REQ-UI-146 of the shell. The panel kind is `PanelKind::Terrain` (`common.md` §1). The panel identifier `ui:panel.terrain` and the eight control identifiers of the terrain group (summary, elevation, cliffs, layers, water level, delete, sculpt, brush) are defined by the rows of `application-shell/panel-registry.md` §1 and §1.6, and this document defines none of them a second time (the same arrangement as `recovery.md`): it states the layout, the data, the exact payloads, the states, the context menu, the focus order and the acceptance criteria of that panel. The terrain model and commands are ENV's (`environments/model-terrain-biome.md`, `environments/commands-terrain-biome.md`: `cmd:terrain.update`, `cmd:terrain.delete`, `cmd:terrain.set_heights`). Raised to the shell owner: turn the controls of §1.6 into a `see` row of this file (DEF-UI-R7-930).

## Terrain panel

Shows the one terrain of the active scene (`MAX_TERRAINS_PER_SCENE = 1`) and edits its writable values and, for an authored grid, its heights. It requires a document and a scene (the registry row). Creating a terrain is the menu row `ui:menu.scene.terrain` (`cmd:terrain.create`), not a panel control.

### Layout (px)

```
+-- Terrain: foothills (Authored, 64 x 64, cell 4 m) ------------------ [Sculpt] --+ 24
| Elevation   base [ 0.0 ] m     height scale [ 1.00 ]                              | 24
| Cliffs      slope threshold [ 0.90 ] rad     cliff layer [ 3 v ]                  | 24
| Layers (4)  1 grass base | 2 dirt 0-40 m | 3 rock 40-90 m | 4 snow 90-200 m      | 20 each
|             [add] [remove] [move up] [move down]                                  | 24
| Water level [ ] none   [ 12.0 ] m                                                  | 24
| Brush       radius [ 4 ]   strength [ 25 ] %   mode [ Raise v ]                    | 24
| [ Delete terrain ]                                                                 | 24
+------------------------------------------------------------------------------------+
```

- Field rows 24 px, layer rows 20 px (`ROW_H`). The title shows the name, the source word (`Authored` or `Generated`), the grid `nx × nz` and `cell_m`; this is the summary control.
- The Brush row is shown only while Sculpt is on.

### Data source

- `qry:scene.get` `{ project, document, scene }` for the `Terrain` record of the scene (`scene.terrains`, at most one): `id`, `name`, `source`, `elevation`, `cliffs`, `layers`, `water_level_m`, and the grid size. No other data path exists; heights are not read by the panel (a sculpt stroke builds its heights from the stroke gesture, `PanelGesture::TerrainStroke`, `application-shell/view-models.md` §6).
- Layer material names for the layer rows come from `qry:material.list` (ART).

### Controls

The control identifiers and the sculpt rules are those of the registry (`application-shell/panel-registry.md` §1.6); this table states the exact payloads and enable rules.

| Control | Payload | Enable rule |
|---|---|---|
| Elevation fields | `cmd:terrain.update { project, document, scene, terrain, value }` with `value: TerrainValue` = the stored `name`, `elevation`, `cliffs`, `layers` and `water_level_m` with only the edited field of `elevation` replaced | a terrain exists; each field is checked on commit as `common.md` §4.3, `base_m` in [−4096, 4096], `height_scale` in [0, 4] |
| Cliff fields | `cmd:terrain.update` with the whole stored `TerrainValue` and `cliffs` replaced (`slope_threshold_rad` in (0, π/2), `cliff_layer` an index into `layers` or none) | as above |
| Layers (add, remove, move) | `cmd:terrain.update` with the whole stored `TerrainValue` and `layers` replaced: add appends a layer with the first library material, role `Surface`, `min_m` 0, `max_m` 1 and `max_slope_rad` π/2; remove and move rewrite the list; `cliffs.cliff_layer` is re-indexed in the same value | Add disabled at 16 layers (`MAX_TERRAIN_LAYERS`) with the reason "At most 16 layers"; Remove disabled for layer 1 (the base layer) with the reason "The base layer cannot be removed" |
| Water level | `cmd:terrain.update` with the stored value and `water_level_m` replaced (`Some(m)`, finite, within ±4096, or `None` when the none box is ticked) | a terrain exists |
| Delete terrain | `cmd:terrain.delete { project, document, scene, terrain }` after the destructive Confirm modal "Delete terrain <name>? Scatter rules then see no terrain." with Cancel (default) and Delete; Cancel sends nothing | a terrain exists (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Sculpt toggle and Brush | none (session state, `PanelUiState.options` keys `sculpt`, `radius`, `strength`, `mode`) | Sculpt disabled with "Generated terrain is read-only." when the source is `Generated` |
| Sculpt stroke (gesture over the viewport) | one `cmd:terrain.set_heights { project, document, scene, terrain, rect, heights }` on release, `rect` the half-open bounding rectangle of the touched samples and `heights` its final values in row-major order, length `(ix1 − ix0) × (iz1 − iz0)` | Sculpt on and the source `Authored` |

Every edit of the terrain value is one envelope, and the value sent is always built from the `Terrain` just read, so a stale panel cannot write back another field. A refusal (`err:terrain.elevation_invalid`, `err:terrain.layer_invalid`, `err:terrain.base_layer_invalid`, `err:terrain.cliff_layer_invalid`, `err:terrain.non_finite`, `err:material.not_found`, `err:terrain.not_authored`, `err:terrain.height_out_of_range`, `err:terrain.sculpt_too_large`) is shown in the error line with its code and message, the field returns to the stored value, and the panel re-reads the scene.

### Selection

The focused layer row is panel-local focus. The panel writes no selection. A terrain is named in the Terrain group of `ui:panel.scene_hierarchy`, whose row opens this panel through `cmd:panel.open` (`scene-hierarchy.md`).

### States

| State | Text |
|---|---|
| No scene | "No scene is active. Create one from the project explorer." |
| No terrain | "No terrain. Use Scene > New terrain." (only the empty text is shown, no control) |
| Generated terrain | The Sculpt toggle is disabled with "Generated terrain is read-only."; value fields stay editable |
| Refused | The code and message in the error line, as `common.md` §8 |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

On a layer row: Move up and Move down (`cmd:terrain.update` as above), Remove layer (`cmd:terrain.update`, disabled for layer 1), Copy material name (local action `CopyText` of the material name). On the panel: Delete terrain (as the Controls table), Reset panel (local action `ResetPanel`).

### Keyboard

Focus order: summary, elevation fields, cliff fields, the layer list, water level, Sculpt, Brush fields, Delete terrain. In the layer list ArrowUp and ArrowDown move the focused row, Alt+Up and Alt+Down move the layer (one `cmd:terrain.update`), Delete removes the focused layer, Home and End go to the first and last row. `S` toggles Sculpt while the panel has focus. In the Confirm modal focus starts on Cancel, Escape cancels and focus returns to Delete terrain.

### Accessibility

The layer list is a `listbox` named "Terrain layers"; each row name reads its position, material, role and range, for example "Layer 3, rock, surface, 40 to 90 metres". The Sculpt toggle is named "Sculpt, on" or "Sculpt, off". A refusal is announced through the assertive live region (`common.md` §11).

### Native and browser

Identical. A pen drag is a sculpt stroke like a primary-pointer drag (ADR-0905).

### REQ-UI-875 — Terrain edits send the whole value
- **Statement:** Each committed edit of the elevation, cliff, layer or water-level controls sends exactly one `cmd:terrain.update` whose `value` equals the stored `TerrainValue` with only the edited field changed; Delete terrain sends `cmd:terrain.delete` only after the confirmation; with no terrain the panel shows the empty text and no control.
- **Priority:** must

#### AC-UI-875.1 — One field, one envelope
- **Criterion:** For a stored terrain named foothills with `base_m` 0, `height_scale` 1, `slope_threshold_rad` 0.9 and 4 layers, editing `height_scale` to 2 sends exactly 1 `cmd:terrain.update` whose `value` equals the stored value except `elevation.height_scale` = 2; adding a layer sends exactly 1 with 5 layers whose first 4 equal the stored layers; removing layer 1 is disabled with the reason "The base layer cannot be removed"; a value of 5 000 for `base_m` sends 0 envelopes and shows `err:panel.invalid_number`; with 16 layers Add is disabled with the reason "At most 16 layers"; with zero differences over 20 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [terrain("foothills", base_m(0.0), height_scale(1.0), slope_threshold_rad(0.9), layers(4)), layers_at(16), runs(20)].
do := [edit_height_scale(2.0), add_layer(), remove_layer(1), enter_base_m(5000.0), add_at_sixteen_layers()].
expect := [height_scale_envelopes == [cmd:terrain.update(value(stored_terrain_value(), elevation(height_scale(2.0))))], add_layer_envelopes == 1, add_layer_layer_count == 5, add_layer_first_four_equal_stored == true, remove_layer_1_disabled_reason == "The base layer cannot be removed", base_m_5000_envelopes == 0, base_m_5000_error == Err("panel.invalid_number"), add_at_16_disabled_reason == "At most 16 layers", differences_over_runs == 0].
```

#### AC-UI-875.2 — Delete and empty state
- **Criterion:** Delete terrain opens the modal "Delete terrain foothills? Scatter rules then see no terrain."; Cancel sends 0 envelopes and Delete sends exactly 1 `cmd:terrain.delete` with the terrain id; for a scene with no terrain the panel shows "No terrain. Use Scene > New terrain." and zero controls, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [terrain("foothills"), scene_without_terrain(), runs(10)].
do := [click("Delete terrain"), click("Cancel"), click("Delete terrain"), click("Delete"), open_panel_without_terrain()].
expect := [modal_text == "Delete terrain foothills? Scatter rules then see no terrain.", envelopes_after_cancel == 0, envelopes_after_delete == [cmd:terrain.delete(terrain_id("foothills"))], empty_text == "No terrain. Use Scene > New terrain.", controls_shown == 0, differences_over_runs == 0].
```

### REQ-UI-876 — Generated terrain is read-only for heights and a refusal leaves the value
- **Statement:** A `Generated` terrain disables Sculpt, so no `cmd:terrain.set_heights` is sent for it; a refused `cmd:terrain.update` leaves every field at its stored value and shows the code.
- **Priority:** must

#### AC-UI-876.1 — Generated terrain
- **Criterion:** For a terrain whose source is `Generated`, the Sculpt toggle is disabled with "Generated terrain is read-only.", pressing `S` and dragging over the viewport send 0 envelopes, and an edit of `base_m` to 10 still sends exactly 1 `cmd:terrain.update`; with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [terrain(source("Generated")), runs(10)].
do := [observe_sculpt_toggle(), press("S"), drag_over_viewport(), enter_base_m(10.0)].
expect := [sculpt_disabled == true, sculpt_disabled_reason == "Generated terrain is read-only.", envelopes_after_s_and_drag == 0, base_m_update_envelopes == 1, differences_over_runs == 0].
```

#### AC-UI-876.2 — Refusal shown, value kept
- **Criterion:** When `cmd:terrain.update` answers `err:terrain.elevation_invalid` for `height_scale` 4, the line "terrain.elevation_invalid — " followed by the message is shown, the field shows the stored value again, and the panel issues one `qry:scene.get`; zero other envelopes are sent, with zero differences over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [terrain("foothills"), refusal("terrain.elevation_invalid", height_scale(4.0)), runs(10)].
do := [enter_height_scale(4.0)].
expect := [error_line_prefix == "terrain.elevation_invalid — ", error_line_has_message == true, field_value_after == stored_height_scale, scene_get_queries == 1, other_envelopes == 0, differences_over_runs == 0].
```

### TEST-UI-875 — Terrain value edits
- **Verifies:** AC-UI-875.1, AC-UI-875.2
- **Method:** ui-interaction

### TEST-UI-876 — Generated terrain and refusal
- **Verifies:** AC-UI-876.1, AC-UI-876.2
- **Method:** ui-interaction
