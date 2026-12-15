# Tile layers

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1450 to REQ-UI-1451 and REQ-UI-1221. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`).

## ui:panel.scene_tile_layers — Tile layers

Lists the tile layers of the active scene in draw order and edits their properties: grid, tile size, orientation, tile kit, plane, elevation, depth band, occlusion, render order, visibility, opacity and seed. It is the layer manager of `environments/tile-layers.md`; painting happens in `ui:panel.scene_tile_editor`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Tile layers: forest_level -------------------------------------- [+] [conv] [del] --+ 24
| [eye] Ground          ortho 16x16   kit: grass_kit          1024 cells               | 20
| [eye] Water           ortho 16x16   kit: water_kit           310 cells               | 20
| [eye] Canopy          ortho 16x16   kit: (none)               88 cells               | 20
+--------------------------------------------------------------------------------------+
| Grid [ortho v]  Cell [16] x [16]   Origin [0] [0]   Kit [grass_kit v]               | 24..
| Plane [Ground v] Elevation [0.0] Band [auto v] Occlusion [flat v] Order [RightDown v]| 24
| Opacity [255]  Seed [0x...]  [New seed]                                              | 24
| Name [Ground]                                                             [Re-resolve]| 24
+--------------------------------------------------------------------------------------+
```

- The list occupies the upper part with 20 px rows (`ROW_H`): visibility eye (16 px, 22 px hit), name, grid summary, kit name, painted-cell count. The property block below it uses 24 px rows (`PROP_ROW_H`) with the label column `LABEL_W` 120 px; the list takes the remaining height, at least 3 rows.
- Draw order is top row = drawn last (above). Layers are ordered by `tile_layer_order`.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group left top (tabs scene_hierarchy, scene_tile_layers, document_hierarchy). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 40, 56, 300, 460 | Full layout as drawn; body 436 px. |
| 1366x768 | 40, 56, 300, 460 | Same as 1920x1080. |
| 1024x640 | 64, 56, 200, 560 | Width 200: the grid summary and cell count columns are hidden; the property block shows one field per row. Body 536 px. |

### Data source

- `qry:tilelayer.list` for the active scene (rows and counts).
- `qry:tilelayer.get` for the selected layer's properties.
- `qry:tilerule.kit_list` for the kit drop-down.
- `qry:selection.get` for the selected layer.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| `+` button | Create a layer with the property block's current values (or defaults) | `cmd:tilelayer.create` |
| Delete button, Delete key | Delete the selected layers after the impact dry run | `cmd:tilelayer.delete` |
| Convert button | Open the Convert grid dialog (new grid kind and tile size, with the preview of cell counts) | `cmd:tilelayer.convert` |
| Eye toggle, name, plane, elevation, band, occlusion, order, opacity, seed fields | Edit the selected layer (the whole property value is replaced) | `cmd:tilelayer.set_properties` |
| Kit drop-down | Assign the tile kit; refuses a kit of another grid | `cmd:tilelayer.set_kit` |
| Drag a row | Reorder | `cmd:tilelayer.reorder` |
| Re-resolve button | Show the unresolved-cell list for the layer (view only) | `qry:tilelayer.cells` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

Layers are `SelectionTarget::TileLayer(Id<TileLayer>)` items of `selection.items`. Click replaces, Ctrl-click toggles, Shift-click selects a range in display order (`common.md` §5 rule 2). The property block edits all selected layers when they agree, and shows a mixed state otherwise.

Virtualization: the layer list can exceed 200 rows. It builds only the rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A list with no cursor shows its first 512 rows with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3).

### States

| State | Text |
|---|---|
| No scene (Empty) | "No active scene. Open a scene to edit its tile layers." |
| Scene without layers (Empty) | "This scene has no tile layers. Create one with +." |
| Loading | "Loading..." after 150 ms (`common.md` section 2), with a row skeleton of 4 rows |
| Partial | Not used: the layer list is the scene's bounded set of layers, so it is never partial; above 512 rows the notice "Showing first 512 of N" applies |
| Stale | The rows keep the last `qry:tilelayer.list` answer, with no text, until the answer for the new `AppState::epoch` arrives |
| Error | `tilelayer.<code> — <message>` with a Retry button (`common.md` section 8) |
| Unresolved cells | A warning mark and the count "3 unresolved" on the layer row; Re-resolve lists them |
| Disabled controls | Delete with no layer selected "Select a layer to delete"; Convert grid… with other than one layer selected "Select one layer to convert"; a kit of another grid in the Kit drop-down is disabled with "Kit is for another grid"; Re-resolve on a layer with no unresolved cells "No unresolved cells" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| New layer | `cmd:tilelayer.create` | a scene is active |
| Duplicate layer | `cmd:tilelayer.create` with the same properties, then `cmd:tilelayer.edit_cells` with the copied cells | one layer selected |
| Convert grid… | `cmd:tilelayer.convert` | one layer selected |
| Delete | `cmd:tilelayer.delete` | at least one selected (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Select in viewport | `cmd:selection.set` | at least one selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Up and Down move the focused row, Space toggles the eye (`cmd:tilelayer.set_properties`), Alt+Up and Alt+Down reorder the selected layer (`cmd:tilelayer.reorder`), F2 renames inline, Delete deletes.

Keymap context: the chords of this panel (Space, Alt+Up, Alt+Down, F2 and Delete) are default bindings of commands in the keymap context `Panel:ui:panel.scene_tile_layers`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

The list is a `listbox` (`aria-multiselectable`); each row is an `option` named "<name>, <grid kind>, <visible or hidden>". The eye is a toggle button with `pressed` state. Selecting a row announces "<name> selected" once per change of the selection. Visible or hidden is carried by the word in the name, and the unresolved-cells mark is a shape with its count, so colour is never the only cue. Reorder announces "<name> moved to position N" in a polite live region. Reduced motion: the reorder moves the row at once, with no easing.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1450 — Tile layer manager commands
- **Statement:** The tile layer panel changes a scene's layers only by the `tilelayer` commands named in its controls table, one envelope per user action, and reads only the stated queries.
- **Priority:** must

#### AC-UI-1450.1 — One envelope per action
- **Criterion:** Creating a layer, toggling visibility, changing the kit, reordering and deleting each send exactly one envelope of the named kind; typing in a field sends nothing until commit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_layers(3), panel("ui:panel.scene_tile_layers")].
do := [press(add()), toggle(eye("Ground")), set_kit("Ground", "water_kit"), drag_row("Canopy", 0), type_in(opacity_field(), "5"), press(delete())].
expect := [envelope_kinds == ["tilelayer.create", "tilelayer.set_properties", "tilelayer.set_kit", "tilelayer.reorder", "tilelayer.delete"], envelopes_while_typing == 0].
```

#### AC-UI-1450.2 — Refusal shown
- **Criterion:** A kit of another grid returns `err:tilelayer.kit_grid_mismatch` and the panel shows `tilelayer.kit_grid_mismatch` in its error line while the layer is unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layer_ortho("Ground"), kit_hex("hex_kit")].
do := [set_kit("Ground", "hex_kit")].
expect := [error_line_code == "tilelayer.kit_grid_mismatch", layer_kit_after == layer_kit_before].
```

#### AC-UI-1450.3 — Delete preview
- **Criterion:** Delete first shows the dry-run impact list and sends the real command only after confirmation; cancel sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layer_with_pinned_cells()].
do := [press(delete()), cancel_dialog(), press(delete()), confirm_dialog()].
expect := [dry_runs == 2, real_deletes == 1].
```

### REQ-UI-1451 — Tile layer panel layout and states
- **Statement:** The panel draws the rows, property block and states exactly as the wireframe states at the three reference window sizes.
- **Priority:** must

#### AC-UI-1451.1 — Layout golden
- **Criterion:** The panel with 3 layers matches the stored golden image at 1920x1080, 1366x768 and 1024x640 exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_tile_layers"), scene_with_layers(3), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1451.1")).
tolerance := exact.
```

#### AC-UI-1451.2 — Keyboard reorder
- **Criterion:** Alt+Down on the first of 3 layers sends one `tilelayer.reorder` envelope moving it to position 1, and the live region announces the new position.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_layers(3), focus_row(0)].
do := [key("Alt+Down")].
expect := [envelope_kinds == ["tilelayer.reorder"], new_position == 1, live_region_text == "Ground moved to position 2"].
```

### REQ-UI-1221 — Tile layers states, sizes and keymap context
- **Statement:** The tile layer panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, and its chords are default bindings in the keymap context `Panel:ui:panel.scene_tile_layers`, with no browser-reserved chord bound on the browser profile.
- **Priority:** must

#### AC-UI-1221.1 — States, sizes and context
- **Criterion:** The group rectangle is 40, 56, 300, 460 at 1920x1080 and at 1366x768 and 64, 56, 200, 560 at 1024x640, at tolerance 0; Loading shows "Loading..." at 150 ms and not at 149 ms; the chords Space, Alt+Up, Alt+Down, F2 and Delete resolve in `Panel:ui:panel.scene_tile_layers`; the browser profile binds 0 of the seven reserved chords.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene_with_layers(3), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), show_state("loading", elapsed_ms(149)), show_state("loading", elapsed_ms(150)), read_keymap_context(["Space", "Alt+Up", "Alt+Down", "F2", "Delete"]), count_reserved_chords_bound()].
expect := [rect_1920 == (40, 56, 300, 460), rect_1366 == (40, 56, 300, 460), rect_1024 == (64, 56, 200, 560), loading_text_at_149ms == none, loading_text_at_150ms == "Loading...", keymap_context == "Panel:ui:panel.scene_tile_layers", reserved_chords_bound == 0].
```

### TEST-UI-1450 — Tile layer manager commands
- **Verifies:** AC-UI-1450.1, AC-UI-1450.2, AC-UI-1450.3
- **Method:** ui-interaction

### TEST-UI-1451 — Tile layer panel layout and states
- **Verifies:** AC-UI-1451.1, AC-UI-1451.2
- **Method:** ui-interaction

### TEST-UI-1221 — Tile layers states, sizes and keymap context
- **Verifies:** AC-UI-1221.1
- **Method:** ui-interaction
