# Effects and effect parameters panels

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2100 to REQ-UI-2102. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/fx-model.md`, `fx-bake.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Effects (`ui:panel.fx_stack`)

Shows and edits the modifier stack of the active layer, group, clone or smart object: effects in evaluation order, each with enablement, opacity and an optional mask, plus the effect presets and the rasterize action. It never evaluates anything itself; the preview of the canvas is the viewport's, and the values shown are read from `qry:fx.stack_get`.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.fx_stack` | Effects | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Effects ---------------------------- [+ effect v] [preset v] [rasterize] --+ 24
| Layer: Armour (Raster)                          Grid warnings: 0            | 20
+-----------------------------------------------------------------------------+
| [eye] [grip] Outline            opacity [ 100 ]  [mask]  [x]                | 24
| [eye] [grip] Drop shadow        opacity [  60 ]  [mask]  [x]                | 24
| [off] [grip] Gradient map       opacity [ 100 ]  [mask]  [x]                | 24
+-----------------------------------------------------------------------------+
| Corrections: 2 cels drifted                                   [Review]      | 20
+-----------------------------------------------------------------------------+
```

Rows are `ROW_H` 20 px, except effect rows, which are `PROP_ROW_H` 24 px. The grip is a 16 px icon in a 22 by 22 hit area; the eye, mask and remove buttons are 22 by 22 hit areas. The opacity field is 56 px wide and `FIELD_H` 24 px high. The header and the layer line are `PANEL_HEADER_H` 24 and `ROW_H` 20. Colours are tokens only (`surface`, `text`, `text_muted`, `accent`, `focus_ring`, `warning`); no gradients or shadows. Icons: `ui:icon.drag_grip`, `ui:icon.close`, and the icons 'eye' and 'mask' that are requested from the design system (request row 16).

**Text table: ui:panel.fx_stack.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `stack_empty(Stack)` | `"No effects. Use + effect."` | `-` | `REQ-UI-2100` |
| 2 | `grid_warning_count(Report) > 0` | `"{count} {count, plural, one {warning} other {warnings}} about the pixel grid"` | `count (en-1)` | `REQ-UI-2100` |
| 3 | `drifted_count(Drift) > 0` | `"{count} {count, plural, one {cel} other {cels}} with drifted corrections"` | `count (en-1)` | `REQ-UI-2100` |
| 4 | `true` | `"{count} {count, plural, one {effect} other {effects}}"` | `count (en-1)` | `REQ-UI-2100` |

### Data source

- `qry:fx.stack_get` for the modifiers, their order, enablement, opacity, masks and the layer's kind, keyed by the document epoch.
- `qry:fx.preset_list` for the preset menu (filtered by the sprite's colour mode).
- `qry:fx.grid_report` for the grid warning count.
- `qry:fx.correction_drift` for the drifted corrections line.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| + effect menu (each entry) | `cmd:fx.modifier_add` `{ effect, index: None }` | A layer is active; the effect is accepted by the sprite's colour mode |
| Eye button of a row | `cmd:fx.modifier_set` `{ modifier, enabled }` | Always |
| Opacity field of a row | `cmd:fx.modifier_set` `{ modifier, opacity }`, one envelope on release or Enter | Always |
| Grip drag of a row | `cmd:fx.modifier_move` `{ modifier, to_index }` on release | The stack has two or more effects |
| Mask button of a row | `cmd:fx.modifier_set_mask` `{ modifier, mask }` (attach new or detach) | Always |
| Remove button of a row | `cmd:fx.modifier_remove` `{ modifier }` | Always |
| Rename (row text, F2) | `cmd:fx.modifier_set` `{ modifier, name }` | Always |
| Preset menu, entry | `cmd:fx.preset_apply` `{ preset, mode }` (Replace or Append by the modifier key shown in the menu) | At least one preset exists |
| Preset menu, Save as preset | `cmd:fx.preset_save` `{ name, replace }` | The stack has an effect |
| Preset menu, Delete preset | `cmd:fx.preset_delete` `{ preset }` | A preset is focused |
| Rasterize | `cmd:fx.bake` `{ scope: Stack, into: InPlace or NewLayer }` chosen in the inline choice below the button | The stack has an enabled effect (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Review | Opens `ui:panel.fx_corrections`; sends no command | A drifted correction exists |
| Selecting a row | Sets the focused modifier of `ui:panel.fx_params`; sends no command | Always |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

The panel shows the effects of the active layer, which it reads through `qry:selection.get` (kind `Layer`); with several layers selected the panel is disabled with the reason "Select one layer". The focused row is panel-local state and is read by `ui:panel.fx_params`. The panel writes no selection.

### States

| State | Text |
|---|---|
| Empty stack | "No effects. Use + effect." |
| No layer | "Select a layer to edit its effects." |
| Several layers | Controls disabled with the reason "Select one layer" |
| Effect not allowed in the colour mode | The menu entry is disabled with the reason of `err:fx.colour_mode_mismatch` |
| Refused | The refusal line of the error code (`common.md` §8) under the header; the stack is unchanged |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Rename | `cmd:fx.modifier_set` (name) | Always |
| Duplicate effect | `cmd:fx.modifier_add` with the effect value of the row, at the next index | Always |
| Move up | `cmd:fx.modifier_move` | Not the top row |
| Move down | `cmd:fx.modifier_move` | Not the bottom row |
| Add mask | `cmd:fx.modifier_set_mask` | The row has no mask |
| Remove mask | `cmd:fx.modifier_set_mask` with `None` | The row has a mask |
| Remove | `cmd:fx.modifier_remove` | Always |

### Keyboard

Keymap context: `Panel:fx_stack`, `Panel:fx_params` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Up, Down | Move the focused row |
| Space | Toggle enablement of the focused row |
| Alt+Up, Alt+Down | Reorder the focused row by one (`cmd:fx.modifier_move`) |
| Delete | Remove the focused row (`cmd:fx.modifier_remove`) |
| F2 | Rename the focused row |
| Enter | Focus the opacity field of the row |
| Escape | Leave the field with nothing sent |

### Accessibility

The list is a `list` named "Effects" and each row a `listitem` that announces its name, enablement, opacity and mask state once when focused; reordering announces "moved to position {n} of {m}". The drag has the Alt+Up and Alt+Down alternative. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2100 — One command per effect edit
- **Statement:** Every edit of the Effects panel sends exactly one command of its controls table, with the values shown; a drag of the grip or the opacity field sends one envelope on release and none on Escape.
- **Priority:** must

#### AC-UI-2100.1 — Envelopes
- **Criterion:** Adding an Outline effect sends one `cmd:fx.modifier_add`; toggling the eye of row 2 sends one `cmd:fx.modifier_set` with `enabled` false; dragging the grip of row 3 above row 1 sends one `cmd:fx.modifier_move` with `to_index` 0 on release and none while dragging; pressing Escape in the middle of the drag sends none and restores the rows.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("three-effects"), layer_active("Armour"), panel("ui:panel.fx_stack")].
do := [choose_menu("+ effect", "Outline"), click_eye(2), drag_grip(3, to(0)), begin_drag_grip(2), press("Escape")].
expect := [commands_sent == ["cmd:fx.modifier_add", "cmd:fx.modifier_set", "cmd:fx.modifier_move"], move_to_index == 0, envelopes_during_drag == 0, rows_after_escape == rows_before_drag].
```

### REQ-UI-2101 — Rasterize states what is kept
- **Statement:** The Rasterize control sends `cmd:fx.bake` only after the inline choice (in place or new layer, with or without the clip chain) is made, shows the plan of `qry:fx.bake_plan` before sending, and reports a refusal inline.
- **Priority:** must

#### AC-UI-2101.1 — Inline choice and plan
- **Criterion:** Activating Rasterize sends no command and shows the plan line (pixels changed, corrections kept); choosing "New layer" then Confirm sends one `cmd:fx.bake` with `into` `NewLayer`; Escape closes the choice and sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("three-effects"), layer_active("Armour"), panel("ui:panel.fx_stack")].
do := [click("Rasterize"), choose("New layer"), click("Confirm"), click("Rasterize"), press("Escape")].
expect := [commands_sent == ["cmd:fx.bake"], bake_into == "NewLayer", plan_line_visible_before_confirm == true].
```


## Effect parameters (`ui:panel.fx_params`)

Edits the parameters of the effect that is focused in the Effects panel. The fields are generated from the parameter catalogue of `fx-model.md` §5, so every field is an addressable parameter (`FxParamPath`) that the animation timeline can key; a keyed parameter shows a key marker and the value at the playhead.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.fx_params` | Effect parameters | right | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Effect parameters: Drop shadow ------------------------------------------+ 24
| Colour        [#1B1B2F]  index 3 v                              [key]      | 24
| Offset X      [  2 ]                                            [key]      | 24
| Offset Y      [  2 ]                                            [key]      | 24
| Spread        [  0 ]                                            [key]      | 24
| Kind          ( ) Drop  ( ) Outer  ( ) Inner                               | 24
| Opacity       [ 60 ]  (cover, via the Effects panel)                       | 24
+-----------------------------------------------------------------------------+
```

One parameter per `PROP_ROW_H` 24 px row; label column `LABEL_W` 120 px; fields `FIELD_H` 24 px; the key marker is a 16 px icon in a 22 by 22 hit area (the icon 'key', requested from the design system in row 16, filled when the parameter has a key at the playhead, outlined when it is keyed elsewhere, absent when not keyed). Colour fields show a 16 by 16 swatch and, for an indexed sprite, the palette index drop-down.

**Text table: ui:panel.fx_params.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_modifier(Focus)` | `"Select an effect in the Effects panel."` | `-` | `REQ-UI-2102` |
| 2 | `param_keyed(Param)` | `"{name}: keyed ({count} {count, plural, one {key} other {keys}})"` | `count (en-1)` | `REQ-UI-2102` |
| 3 | `true` | `"{name}"` | `-` | `REQ-UI-2102` |

### Data source

- `qry:fx.stack_get` for the focused modifier's effect value.
- `qry:fx.params` for the list of addressable parameters with their types, ranges and key state.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| Numeric field | `cmd:fx.param_set` `{ path, value }`, one envelope on release or Enter | Always |
| Colour field and palette index drop-down | `cmd:fx.param_set` `{ path, value: Colour }` | Always |
| Choice (radio or drop-down) | `cmd:fx.param_set` `{ path, value }` | Always |
| Key marker | Sends the animation slice's key command for the path (request row 5); it sends no `cmd:fx.*` command | The sprite has an animation tag or frames |
| Reset | `cmd:fx.param_set` with the catalogue default of the parameter | The value differs from the default |

Each control sends exactly one command. The panel never writes a value that `qry:fx.params` marks read-only. The key marker command is the animation slice's; it is not named here because its name is the animation slice's to fix.

### Selection

Reads the focused modifier of `ui:panel.fx_stack`; writes no selection.

### States

| State | Text |
|---|---|
| No effect focused | "Select an effect in the Effects panel." |
| Value out of range | The field shows the refusal line of `err:fx.invalid_param` and keeps the old value |
| Keyed parameter at a frame between keys | The field shows the interpolated value read-only with the reason "Interpolated; edit at a key" |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Reset to default | `cmd:fx.param_set` | Value differs from the default |
| Copy value | Local action | Always |
| Paste value | `cmd:fx.param_set` | The clipboard holds a value of the same type |

### Keyboard

Keymap context: `Panel:fx_stack`, `Panel:fx_params` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Tab, Shift+Tab | Next and previous field |
| Up, Down on a numeric field | Add or subtract 1 (Shift 10) and send on key release |
| Enter | Send the typed value |
| Escape | Restore the value and send nothing |

### Accessibility

Each field is a `spinbutton`, `combobox` or `radiogroup` named by its label and unit; a keyed parameter announces "keyed". Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2102 — Generated fields send addressable edits
- **Statement:** Every field of the panel is one `FxParamPath` of `qry:fx.params` and sends one `cmd:fx.param_set` with that path on release; no field exists for a path the query does not list.
- **Priority:** must

#### AC-UI-2102.1 — Field set equals the catalogue
- **Criterion:** For each of the 17 effect kinds of the catalogue the panel shows exactly the parameters of `qry:fx.params` for that effect, in catalogue order; editing Offset X to 3 sends one `cmd:fx.param_set` whose path ends in `offset_x` and whose value is 3.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_sprite("three-effects"), modifier_focused("Drop shadow"), panel("ui:panel.fx_params")].
do := [type_in("Offset X", "3"), press("Enter")].
expect := [commands_sent == ["cmd:fx.param_set"], path_suffix == "offset_x", value == 3, fields_equal_catalogue == true].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.layer.new_adjustment` | New adjustment layer | `cmd:fx.adjustment_create` | — | `sprite_active` | — | Creates an adjustment layer of the chosen kind above the active layer (submenu: brightness and contrast, hue and saturation, curve, invert, gradient map, threshold, palette remap, replace colour). |
| `ui:menu.layer.rasterize` | Rasterize layer | `cmd:fx.bake` | — | `layer_selected` | — | Opens the inline Rasterize choice of the Effects panel for the active layer. (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |

The rows are requested for the Layer menu of `application-shell/menus-file-edit-view-image-layer-select.md`.

## Tests

### TEST-UI-2100 — One command per effect edit
- **Verifies:** AC-UI-2100.1
- **Method:** ui-interaction

### TEST-UI-2101 — Rasterize states what is kept
- **Verifies:** AC-UI-2101.1
- **Method:** ui-interaction

### TEST-UI-2102 — Generated fields send addressable edits
- **Verifies:** AC-UI-2102.1
- **Method:** ui-interaction

