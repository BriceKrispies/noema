# Terrain and tile rules

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1454 to REQ-UI-1455 and REQ-UI-1223. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`).

## ui:panel.scene_terrain_rules — Terrain and tile rules

Edits the tile kit of the active layer: terrain types and priorities, terrain sets (corner, edge, mixed), labelled tiles with weights, flips and symmetry, and placement rules, with a live preview of the resolution of a sample region. It is the editor of `environments/tile-rules.md`.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Tile kit: grass_kit ------------------------- [new] [dup] [gen set] [gen flips] [del] --+ 24
| Terrains                | Sets                    | Preview (8 x 6 sample)                  |
| grass   prio 2  [col]   | grass-dirt  corner  16  |  +--------------------------------+     |
| dirt    prio 1  [col]   | grass-sand  edge     4  |  |  resolved tiles of the sample   |     |
| sand    prio 0  [col]   +-------------------------+  +--------------------------------+     |
| [+] [-]                 | Tiles (weights)          |  [paint sample] [clear] seed [0x..]    |
|                         | t41 grass  w 3 [x][y][r] |  Validation: 0 errors, 2 warnings      |
+-------------------------------------------------------------------------------------------+
```

- Three columns separated by 1 px rules: terrains (list rows 20 px), sets and tiles (list rows 20 px, with weight and flip toggles), preview (a 8 × 6 cell sample rendered at the layer's tile size, scaled to fit). Validation text sits under the preview.
- The rules table opens below the tiles column when a tile or rule is selected (24 px property rows).

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group right bottom (tabs scene_terrain_rules, scene_collision_editor first; scene_align_snap, scene_settings, depth_layers and lights are reached through the group's tab overflow list). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 1580, 481, 340, 575 | All three columns visible; body 551 px. |
| 1366x768 | 1026, 481, 340, 263 | Preview column below the lists (two columns above); body 239 px, and the height scrolls. |
| 1024x640 | rail 1000, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: one column at a time, with a segmented control Terrains, Sets, Tiles, Rules, Preview. |

### Data source

- `qry:tilerule.kit_get` for the open kit and `qry:tilerule.kit_list` for the kit selector.
- `qry:tilerule.preview` for the sample region resolution (debounced to 100 ms after an edit).
- `qry:tilerule.validate` for the validation line.
- `qry:tileset.list` through the tileset drop-down of a tile.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| New, Duplicate, Delete kit | Create, copy or delete a kit | `cmd:tilerule.kit_create`, `cmd:tilerule.kit_duplicate`, `cmd:tilerule.kit_delete` |
| Any edit of terrains, sets, tiles, rules, symmetry, weights | Commit the whole edited kit value on Enter, blur or Apply | `cmd:tilerule.kit_update` |
| Gen set | Generate a terrain set of the chosen kind from a tileset | `cmd:tilerule.generate_set` |
| Gen flips | Generate flipped and rotated variants of the selected tiles | `cmd:tilerule.generate_flips` |
| Paint sample, Clear, seed | `local:sample`: edit the preview sample (session state) and its seed | none (no command) |
| Apply to layer | Assign this kit to the selected layer | `cmd:tilelayer.set_kit` |

A `local:` action in the table above is panel-local or session state (`common.md` section 6, `LocalAction`): it sends no envelope, appends no history entry and changes no document value. Every other control sends exactly the command or reads exactly the query named.

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

A kit is selected through the kit drop-down (session state). Terrains, sets, tiles and rules are selected by click inside the panel (panel-local, `PanelLocalState`); they are not document selection targets.

Virtualization: the terrains, sets and tiles columns can exceed 200 rows. Each column builds only the rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A column with no cursor shows its first 512 rows with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3).

### States

| State | Text |
|---|---|
| No kit (Empty) | "No tile kit. Create one with New." |
| Kit in use, edit refused | `tilerule.<code> — <message>` with a Retry button; the kit is unchanged and the draft keeps the user's values |
| Validation errors | A red count and a list of issues under Validation; Apply is disabled with "Fix the errors listed under Validation before applying." while any error remains |
| Loading | "Loading..." after 150 ms (`common.md` section 2), with skeleton rows |
| Partial | A column with more than 512 rows shows "Showing first 512 of N" (`common.md` section 4.1); the kit itself is read whole |
| Stale | The preview keeps the last `qry:tilerule.preview` answer, with no text, until the 100 ms debounce completes and the answer for the new `AppState::epoch` arrives |
| Disabled controls | Apply with no change "No changes to apply"; Gen set with no tileset chosen "Choose a tileset first"; Gen flips with no tile selected "Select tiles first"; Apply to layer with no tile layer selected "Select a tile layer" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Add terrain | `cmd:tilerule.kit_update` | a kit is open |
| Add terrain set | `cmd:tilerule.kit_update` | a kit is open |
| Generate set… | `cmd:tilerule.generate_set` | a tileset is chosen |
| Generate flips | `cmd:tilerule.generate_flips` | tiles selected |
| Remove | `cmd:tilerule.kit_update` | a row is selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Ctrl+Enter applies the draft kit; Tab moves between columns; Delete removes the selected row; Escape reverts the draft.

Keymap context: the chords of this panel (Ctrl+Enter, Tab, Delete and Escape) are default bindings of commands in the keymap context `Panel:ui:panel.scene_terrain_rules`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

Each column is a `listbox`; the preview is an `img` with the text alternative "Sample resolution, 48 cells, 0 unresolved". Validation issues are an alert region when a count becomes non-zero. Selecting a row announces "<name> selected" once per change. Errors are named in text ("2 errors"), so the red count is not the only cue. Reduced motion: the preview refresh is instant, with no easing.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1454 — Kit edits are whole-value commands
- **Statement:** The terrain rules panel edits a kit only by `cmd:tilerule.kit_update` with the complete edited value, sends nothing until Apply or commit, and shows the owner's refusals without losing the draft.
- **Priority:** must

#### AC-UI-1454.1 — Draft then one envelope
- **Criterion:** Editing 5 fields of a kit sends zero envelopes; Apply sends one `tilerule.kit_update` envelope with all 5 changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [kit_open("grass_kit")].
do := [edit_fields(5), press(apply())].
expect := [envelopes_before_apply == 0, envelope_kinds == ["tilerule.kit_update"], changed_fields(1) == 5].
```

#### AC-UI-1454.2 — Refusal keeps the draft
- **Criterion:** `err:tilerule.rule_invalid` is shown and the draft still holds the 5 edited values.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [kit_open("grass_kit"), invalid_rule_in_draft()].
do := [press(apply())].
expect := [error_line_code == "tilerule.rule_invalid", draft_field_count == 5].
```

#### AC-UI-1454.3 — Generators send their commands
- **Criterion:** Gen set and Gen flips send one `tilerule.generate_set` and one `tilerule.generate_flips` envelope with the chosen tileset and tiles.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [kit_open("grass_kit"), tileset_chosen(), tiles_selected(3)].
do := [press(gen_set()), press(gen_flips())].
expect := [envelope_kinds == ["tilerule.generate_set", "tilerule.generate_flips"]].
```

### REQ-UI-1455 — Preview and layout
- **Statement:** The preview equals `qry:tilerule.preview` for the draft and the sample, and the panel layout matches the wireframe at the reference sizes.
- **Priority:** must

#### AC-UI-1455.1 — Layout golden
- **Criterion:** The panel with a kit of 3 terrains and 2 sets matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_terrain_rules"), kit_with(3, 2), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1455.1")).
tolerance := exact.
```

#### AC-UI-1455.2 — Preview equals the query
- **Criterion:** After painting a sample and editing a weight, the preview cells equal the tile ids of `qry:tilerule.preview` for the draft and the seed, within 100 ms of the edit.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [kit_open("grass_kit"), sample_painted()].
do := [set_weight("t41", 5)].
expect := [preview_cells == preview_query_cells, update_delay_within_ms(100) == true].
```

### REQ-UI-1223 — Terrain rules states, sizes and keymap context
- **Statement:** The terrain rules panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, Apply is disabled with the validation text while the draft has errors, and Ctrl+Enter, Delete and Escape are default bindings in `Panel:ui:panel.scene_terrain_rules`.
- **Priority:** must

#### AC-UI-1223.1 — States, sizes and context
- **Criterion:** The group rectangle is 1580, 481, 340, 575 at 1920x1080, 1026, 481, 340, 263 at 1366x768 and the rail 1000, 56, 24, 560 at 1024x640 (overlay 200 by 560), at tolerance 0; with one validation error Apply is disabled with "Fix the errors listed under Validation before applying." and sends zero envelopes, and it is enabled with zero errors; Clear and Paint sample send zero envelopes; Ctrl+Enter, Delete and Escape resolve in `Panel:ui:panel.scene_terrain_rules`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [kit_open("grass_kit"), draft_with_errors(1), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), press(apply()), resolve_errors(0), press(apply()), press(clear()), press(paint_sample()), read_keymap_context(["Ctrl+Enter", "Delete", "Escape"])].
expect := [rect_1920 == (1580, 481, 340, 575), rect_1366 == (1026, 481, 340, 263), rail_1024 == (1000, 56, 24, 560), overlay_1024 == (200, 560), apply_disabled_text == "Fix the errors listed under Validation before applying.", envelopes_while_invalid == 0, apply_enabled_at_zero_errors == true, envelopes_for_clear_and_sample == 0, keymap_context == "Panel:ui:panel.scene_terrain_rules"].
```

### TEST-UI-1454 — Kit edits are whole-value commands
- **Verifies:** AC-UI-1454.1, AC-UI-1454.2, AC-UI-1454.3
- **Method:** ui-interaction

### TEST-UI-1455 — Preview and layout
- **Verifies:** AC-UI-1455.1, AC-UI-1455.2
- **Method:** ui-interaction

### TEST-UI-1223 — Terrain rules states, sizes and keymap context
- **Verifies:** AC-UI-1223.1
- **Method:** ui-interaction
