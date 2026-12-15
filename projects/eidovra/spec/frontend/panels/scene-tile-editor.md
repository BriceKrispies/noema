# Tile editor

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1452 to REQ-UI-1453 and REQ-UI-1222. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`).

## ui:panel.scene_tile_editor — Tile editor

The tile painting tool options and palette for the viewport: terrain brush, explicit tile stamp, fill, rectangle, line, eraser, pin, with the terrain and tile palette of the layer's kit. The painting itself happens in the viewport; this panel holds the tool, brush and palette and reports the resolution of the hovered cell. Uncommitted strokes are previews in the viewport (`frontend/viewport/`); one stroke ends in one command.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Tile editor: Ground -------------------------------------------------- [pin] [grid] --+ 24
| Tool: (B)rush  (S)tamp  (F)ill  (R)ect  (L)ine  (E)raser  (P)in     Size [1] [x]        |
| Terrain: [grass v]   Mode: ( ) Paint  ( ) Erase     Variant: [auto v]   Random [ ]      |
| +-----+ +-----+ +-----+ +-----+ +-----+ +-----+ +-----+ +-----+     cell (12, 7)          |
| |grass| |dirt | |sand | |water| |stone| | ... |                    intent: grass         |
| +-----+ +-----+ +-----+ +-----+ +-----+ +-----+                     tile: 41 (rule 3)      |
+---------------------------------------------------------------------------------------+
```

- Tool row 24 px with 22 px hit squares; option rows 24 px. The palette is a grid of 40 × 40 px swatches (tile thumbnail 32 × 32 at (4, 4)), 4 px gap, wrapping; it scrolls vertically.
- The readout at the right shows the cell under the pointer: coordinates, intent, resolved tile id and the rule or terrain-set entry that produced it (`qry:tilelayer.cell_info`).
- Tool shortcuts are session state, not commands.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group centre bottom (tabs timeline (scene view), scene_tile_editor, scatter_rules, log). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 345, 816, 1230, 240 | Palette 6 swatches per row, readout at the right; body 216 px. |
| 1366x768 | 345, 504, 676, 240 | Palette 4 swatches per row; readout below the tool row; body 216 px. |
| 1024x640 | 269, 496, 526, 120 | Height 120, body 96 px: tool row and options only; the palette is a drop-down of the swatches (one row of 24 px), the readout is hidden. |

### Data source

- `qry:tilelayer.get` for the active layer, `qry:tilerule.kit_get` for the terrains and tiles of its kit.
- `qry:tilelayer.cell_info` for the hovered cell (debounced to 50 ms).
- `qry:tilelayer.convert_coords` for the status bar position in the viewport's grid.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Tool buttons | `local:tool`: select the tool (session state) | none (no command) |
| Terrain drop-down and swatches | `local:brush`: choose the terrain or tile that strokes paint (session state) | none (no command) |
| Mode, size, variant, random | `local:brush_options`: brush options (session state) | none (no command) |
| Paint stroke in the viewport | On pointer release, send the cells of the stroke as one edit | `cmd:tilelayer.edit_cells` |
| Fill, Rect, Line in the viewport | One fill or one edit of the shape's cells | `cmd:tilelayer.fill`, `cmd:tilelayer.edit_cells` |
| Pin tool | Pin or unpin the resolved tile of a region so rules no longer change it | `cmd:tilelayer.pin_region` |
| Grid toggle | Show the cell grid overlay | `cmd:viewport.set_overlay` |

A `local:` action in the table above is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

The panel acts on the active layer, which is the first selected `SelectionTarget::TileLayer`. With no layer or more than one layer selected the tools are disabled with the reason "Select one tile layer".

Virtualization: the palette of a kit can exceed 200 entries. It is a grid of swatch rows (one row is one wrap of the palette at its column count), and it builds only the swatch rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A kit list with no cursor shows its first 512 entries with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3).

### States

| State | Text |
|---|---|
| No layer selected (Empty) | "Select one tile layer to paint." |
| Layer without a kit | "Assign a tile kit to paint terrain. Explicit tiles still need a tileset." |
| Hidden layer | "Layer is hidden. Strokes are applied but not shown." |
| Loading | "Loading..." after 150 ms (`common.md` section 2) while the kit answers |
| Partial | The palette reads "Showing first 512 of N" when the kit has more entries than it shows |
| Stale | The palette keeps the last `qry:tilerule.kit_get` answer, with no text, until the answer for the new `AppState::epoch` arrives; the cell readout clears on each epoch change |
| Error | `tilelayer.<code> — <message>` with a Retry button; a refused stroke is removed from the preview and the layer is unchanged |
| Disabled controls | Painting tools with no kit: "Assign a tile kit to paint terrain. Explicit tiles still need a tileset."; Fill, Rect, Line, Pin and the tools with no layer or with more than one layer selected: "Select one tile layer"; Unpin cell on a cell that is not pinned: "The cell is not pinned" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Pick terrain here | none (sets the session brush) | pointer over a cell with intent |
| Pin cell | `cmd:tilelayer.pin_region` | pointer over a cell |
| Unpin cell | `cmd:tilelayer.pin_region` | the cell is pinned |
| Show cell info | `qry:tilelayer.cell_info` | pointer over a cell |

### Keyboard and focus

Shared keys of `common.md` §7 apply. B, S, F, R, L, E, P select the tools; [ and ] change the brush size; X swaps paint and erase; Escape cancels the stroke in progress (nothing is sent).

Keymap context: the chords of this panel (B, S, F, R, L, E, P, X, [, ] and Escape) are default bindings of commands in the keymap context `Panel:ui:panel.scene_tile_editor`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

The tool row is a `radiogroup`; each tool is a `radio` with its shortcut as description, and the selected tool's name ends in "selected", so the cue is text and not colour. The palette is a `listbox` of options named by terrain or tile name. Selecting a tool announces "<tool> tool" once. The hovered-cell readout is a polite live region that updates at most every 250 ms. A refused stroke announces its code assertively. Reduced motion: stroke previews are drawn at once, with no easing.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1452 — A stroke is one command
- **Statement:** Each completed stroke, fill, shape or pin in the tile editor sends exactly one envelope on pointer release; nothing is sent while the pointer is down; Escape sends nothing.
- **Priority:** must

#### AC-UI-1452.1 — One envelope per stroke
- **Criterion:** A drag over 40 cells sends zero envelopes during the drag and one `tilelayer.edit_cells` envelope holding 40 cells on release; Escape during a drag sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layer_with_kit("Ground"), tool("brush"), terrain("grass")].
do := [drag_over_cells(40), release(), drag_over_cells(10), key("Escape")].
expect := [envelopes_during_drag == 0, envelope_kinds == ["tilelayer.edit_cells"], cells_in_envelope(1) == 40].
```

#### AC-UI-1452.2 — Fill is one command
- **Criterion:** A fill on an empty region sends one `tilelayer.fill` envelope; the over-limit refusal `err:tilelayer.limit_exceeded` is shown and the layer is unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [empty_layer(), fill_region_over_limit()].
do := [fill_at(cell(0, 0)), fill_at_over_limit()].
expect := [envelope_kinds_1 == ["tilelayer.fill"], error_line_code_2 == "tilelayer.limit_exceeded", layer_unchanged_by(2)].
```

#### AC-UI-1452.3 — Disabled without a kit
- **Criterion:** With no kit the painting tools are disabled with the stated reason and a stroke sends nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layer_without_kit()].
do := [drag_over_cells(5), release()].
expect := [tools_disabled == true, reason_text == "Assign a tile kit to paint terrain. Explicit tiles still need a tileset.", envelopes == 0].
```

### REQ-UI-1453 — Tile editor layout and readout
- **Statement:** The tile editor draws tools, options, palette and cell readout as the wireframe states and compacts at 120 px height.
- **Priority:** must

#### AC-UI-1453.1 — Layout golden
- **Criterion:** The panel with a 12-swatch palette matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_tile_editor"), layer_with_kit("Ground"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1453.1")).
tolerance := exact.
```

#### AC-UI-1453.2 — Cell readout
- **Criterion:** Hovering cell (12, 7) shows its coordinates, intent, resolved tile id and the producing rule exactly as `qry:tilelayer.cell_info` returns them, updated within 50 ms of a pointer stop.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [painted_layer()].
do := [hover(cell(12, 7))].
expect := [readout_equals_cell_info, update_delay_within_ms(50) == true].
```

### REQ-UI-1222 — Tile editor states, sizes and keymap context
- **Statement:** The tile editor shows its states with the texts of its States table, its group rectangle and palette columns at the reference sizes equal its Window sizes table, its tool letters are default bindings in the keymap context `Panel:ui:panel.scene_tile_editor`, and its tool buttons, terrain choice and brush options are local state that sends nothing.
- **Priority:** must

#### AC-UI-1222.1 — States, sizes and local controls
- **Criterion:** The group rectangle is 345, 816, 1230, 240 at 1920x1080, 345, 504, 676, 240 at 1366x768 and 269, 496, 526, 120 at 1024x640, at tolerance 0; the palette of a 12-swatch kit shows 6 swatches per row at 1920x1080 and 4 at 1366x768; with no kit the painting tools show "Assign a tile kit to paint terrain. Explicit tiles still need a tileset." and pressing B, S, F, R, L, E and P sends zero envelopes; the tool buttons, the terrain drop-down, the mode and the size controls send zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [layer_without_kit(), layer_with_kit("Ground", swatches(12)), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), read_swatches_per_row("1920x1080"), read_swatches_per_row("1366x768"), press_keys(["B", "S", "F", "R", "L", "E", "P"]), operate(["tool_buttons", "terrain_drop_down", "mode", "size"])].
expect := [rect_1920 == (345, 816, 1230, 240), rect_1366 == (345, 504, 676, 240), rect_1024 == (269, 496, 526, 120), swatches_per_row_1920 == 6, swatches_per_row_1366 == 4, tools_disabled_reason == "Assign a tile kit to paint terrain. Explicit tiles still need a tileset.", envelopes_sent == 0].
```

### TEST-UI-1452 — A stroke is one command
- **Verifies:** AC-UI-1452.1, AC-UI-1452.2, AC-UI-1452.3
- **Method:** ui-interaction

### TEST-UI-1453 — Tile editor layout and readout
- **Verifies:** AC-UI-1453.1, AC-UI-1453.2
- **Method:** ui-interaction

### TEST-UI-1222 — Tile editor states, sizes and local controls
- **Verifies:** AC-UI-1222.1
- **Method:** ui-interaction
