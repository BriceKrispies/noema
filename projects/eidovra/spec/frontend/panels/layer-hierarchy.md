# Layer hierarchy

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-325 to REQ-UI-329. This is the sprite
layer panel (`ui:panel.layer_hierarchy`); it is the tree that `qry:layer.tree` returns (ASE, ADR-0457).

## ui:panel.layer_hierarchy — Layer hierarchy

Shows the layers of the active sprite as the tree of groups and layers, bottom first in each sibling
list. Visibility, lock, opacity, blend and the reference flag are edited here. Since ADR-1648 no preset
that has a timeline docks this panel: in the pixel editor the timeline is the layer list
(`animation-timeline.md`), and this panel is the layer list of the workspaces without a timeline, opened
on demand (`workspaces/material-lighting.md`, Window › Panels). Where both are open they show the same
layers in the same order. [checks: AC-UI-326.2, AC-UI-325.2, AC-UI-325.1]

### Layout (px)

```
+-- Layers: fox_sprite -------------------------------------------- [+] [grp] [dup] [del] --+ 24
| [eye] [lock] v Body (group)                                  opacity 100%  Normal      |  20
| [eye] [lock]     > Legs                                     opacity  80%  Multiply    |  20
| [eye] [lock]     o Outline                                  opacity 100%  Normal      |  20
| [eye] [lock] * Shading                                      opacity 100%  Normal      |  20
| [eye] [lock]   Background                                   opacity 100%  Normal  bg  |  20
+---------------------------------------------------------------------------------------+
| 5 layers · 1 selected                                                                   |  20
+---------------------------------------------------------------------------------------+
```

- Columns: visibility 22 px, lock 22 px, icon 16 px, name (flexible), opacity 64 px, blend 88 px. Column
  widths are `PanelLocalState::column_widths_px` values (`common.md` §4.3).
- Group rows show a disclosure triangle (12 px) and the group marker.
- The background layer shows the `bg` mark and cannot be moved or grouped (ADR-0460).
- Reference layers show a `ref` mark and are drawn in the viewport only (ADR-0461).

### Data source

- `qry:layer.tree` for the structure, in bottom-first order; the panel derives the parent of each row
  from the tree, never from a stored field (ADR-0457).
- `qry:layer.get` for a layer's full properties on the properties panel's request; not used per row.

### Controls

| Control | Action | Command |
|---|---|---|
| Eye | Toggle visibility | `cmd:layer.set_properties` with `visible` |
| Lock | Toggle lock | `cmd:layer.set_properties` with `locked` |
| Name (double-click or F2) | Rename | `cmd:layer.set_properties` with `name` [route: L2] |
| Opacity field | Set opacity 0 to 255 (shown as percent) | `cmd:layer.set_properties` with `opacity` |
| Blend drop-down | Choose blend mode | `cmd:layer.set_properties` with `blend` |
| `+` | New layer above the selection | `cmd:layer.create` |
| `grp` | Group selected layers | `cmd:layer.group` |
| `dup` | Duplicate | `cmd:layer.duplicate` |
| `del` | Delete | `cmd:layer.delete` |
| Drag row | Move layer or group | `cmd:layer.move` with `LayerPlacement` (ASE) [route: L3] |
| Ctrl-drag row | Copy the layer | `cmd:layer.duplicate` at the drop place (ADR-0462) [route: L4] |
[checks: layer-hierarchy-panel#lock-control-sends-lock, layer-hierarchy-panel#plus-adds-layer, layer-hierarchy-panel#duplicate-adds-row, AC-UI-326.1]

Enable rules: eye and lock are enabled for every layer; opacity and blend are disabled on the background
layer with the reason "Background layer has fixed opacity and blend" (`err:layer.background_fixed_property`
shown as the reason, the command is not sent); `grp` needs at least two selected layers that are not
the background. [checks: layer-hierarchy-panel#new-layer-controls-enabled, AC-UI-327.2]

Opacity and blend on a locked layer are changed as usual: lock protects pixels, not properties (ASE
structure rules). [checks: AC-UI-326.4]

### Selection

- A row click selects one layer (`SelectionTarget::Layer`); Ctrl-click toggles; Shift-click selects a [route: L1]
  range in display order. Group rows select the group layer as `Layer`.
- Requested variant: none, because layers are already a `SelectionTarget` variant.
[checks: PC-C3-12]

### Interaction routes

Every interaction stated above is tied to its node and route, or to the task that tracks it (`tools/interactions.py`, WG-6947):

| Row | Interaction | Ids | Handler | Status |
|---|---|---|---|---|
| L1 | row click (Replace), Ctrl-click (Toggle), Shift-click (Range), a group row selecting the group layer | - | - | gap WG-7008 |
| L2 | rename by double-click (`Click` with count 2) or F2; the row's context menu by a secondary click | - | - | gap WG-6880 |
| L3 | drag a row to move it | - | - | gap WG-6880 |
| L4 | Ctrl-drag a row to copy it | - | - | gap WG-6880 |

### States

| State | Text |
|---|---|
| No active sprite | "No sprite is active. Open or create a sprite." |
| Sprite with one layer (the minimum) | the layer row; no empty-state text exists, because a sprite always has at least one layer (REQ-UI-2432) and the delete of the last layer is refused with `err:layer.last_layer` (REQ-ASE-413) |
| Loading | 3 skeleton rows at 150 ms delay |
| Error | `code — message` with Retry |
[checks: AC-UI-2430.1, AC-UI-2689.2]

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| New layer | `cmd:layer.create` | always with an active sprite |
| Properties | `LocalAction::OpenPanel(PanelKind::Properties)`: makes the properties panel visible and focused in the workspace; no command | one layer selected |
| Duplicate, Delete | `cmd:layer.duplicate`, `cmd:layer.delete` | at least one non-background selected |
| Group, Ungroup | `cmd:layer.group`, `cmd:layer.ungroup` | group rule above; ungroup needs one group selected |
| Convert to layer / to background / to tilemap | `cmd:layer.convert_background`, `cmd:layer.convert_to_tilemap` | per ASE structure rules |
| Toggle reference | `cmd:layer.set_properties` with `reference` | image layers only |

[checks: AC-UI-2685.1, AC-UI-2685.2, AC-UI-2685.3, AC-UI-2685.4, AC-UI-2685.5, AC-UI-2685.6, AC-UI-2685.7]

### Keyboard

Tree model of `common.md` §11. Space toggles the focused row's selection; Alt+Up and Alt+Down move
the focused layer one place in its sibling list (`cmd:layer.move`); V toggles visibility of the
focused layer (`cmd:layer.set_properties`), L toggles its lock. [checks: PC-C3-13]

Key scope (DEF-UI-R1-331). The keymap of profile `default` holds two entries for these keys, each with a scope:

| Keymap entry | Key | Scope | Action |
|---|---|---|---|
| `panel.layers.toggle_visibility` | `V` | focus inside the layer panel (`common.md` §7) | `cmd:layer.set_properties` with `visible` flipped |
| `panel.layers.toggle_lock` | `L` | focus inside the layer panel | `cmd:layer.set_properties` with `locked` flipped |
| `tool.select` (ASE, `input-mapping.md`) | `L` | focus on the canvas or any non-panel region | `tool.select` with the tool that `input-mapping.md` binds to `L` |

[checks: AC-UI-2686.3, AC-UI-2686.4, AC-UI-2686.5]

The focus rule decides: when the focus is inside the layer panel, `V` and `L` are the panel entries; in every other
focus region they keep their ASE meaning. A conflict test (TEST-UI-455) sends `L` with focus in the canvas and with
focus in the layer panel and asserts the two results (AC-UI-2686.6): with focus in the canvas the Line tool becomes the active tool and the layer's lock is unchanged; with focus in the layer panel the focused layer's lock flips and the active tool is unchanged (ADR-1643 item 40). The entries are decisions of this file (ADR-0497 defaults
marked as Eidovra decisions). [checks: PC-C3-14, AC-UI-2686.6]

### Accessibility

Tree role. The eye and lock controls are toggle buttons whose name includes the layer name ("Hide Body"
or "Show Body"; "Unlock Body" or "Lock Body"). The blend and opacity values are in the accessible name. [checks: AC-UI-2688.1, AC-UI-2688.2]

### Native and browser

Identical. [unchecked: see docs/prose-pilot-unchecked.md]

### REQ-UI-325 — Tree order and marks
- **Statement:** The layer tree shows layers bottom first within each sibling list, with group children indented one level, and marks the background (`bg`) and reference (`ref`) layers.
- **Priority:** must

#### AC-UI-325.1 — Order
- **Criterion:** For a sprite with root layers [Background, A, Group{B, C}], the row order is Background, A, Group, then B and C indented, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(row_names(layer_tree(sprite_roots("Background", "A", group("Group", ["B", "C"])))) == ["Background", "A", "Group", "B", "C"] and row_depths(layer_tree(sprite_roots("Background", "A", group("Group", ["B", "C"])))) == [0, 0, 0, 1, 1]).
evidence := concrete.
```

#### AC-UI-325.2 — Timeline and panel show the same layers in the same order
- **Criterion:** For each of 100 generated sprites with 1 to 8 layers (groups and nested layers included), the timeline and the layer hierarchy panel show the same layers in the same order, with zero differences. Fails when any layer is missing from one of them or the two orders differ.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [generated(100, "sprites with 1 to 8 layers, groups and nested layers included"), panel("ui:panel.timeline"), panel("ui:panel.layer_hierarchy")].
do := [open_both_panels_for_each_sprite()].
expect := [timeline_layer_order == panel_layer_order, timeline_layer_set == panel_layer_set, differences == 0].
```

### REQ-UI-326 — Property edits are single commands
- **Statement:** Eye, lock, name, opacity and blend each send one `cmd:layer.set_properties` with only the changed field.
- **Priority:** must

#### AC-UI-326.1 — Field-only payload
- **Criterion:** Setting opacity from 255 to 128 sends one envelope whose payload names only `opacity`; the eye toggle sends one envelope naming only `visible`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A", opacity(255))].
do := [set_opacity("A", 128), toggle_eye("A")].
expect := [envelopes_after_opacity == 1, opacity_payload_fields == ["opacity"], envelopes_after_eye == 1, eye_payload_fields == ["visible"]].
```

#### AC-UI-326.2 — Each property control sends one field-named envelope
- **Criterion:** On one layer, the visibility, lock, opacity, blend and reference-flag controls of this panel each send exactly one envelope of `cmd:layer.set_properties`, and each envelope names only the field that the control edits. Fails when a control sends zero or more than one envelope, or an envelope names a field other than its own.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A")].
do := [toggle_eye("A"), toggle_lock("A"), set_opacity("A", 128), set_blend("A", other_blend_mode), toggle_reference_flag("A")].
expect := [envelopes_per_control == [1, 1, 1, 1, 1], payload_field_per_control == ["visible", "locked", "opacity", "blend", "reference"]].
```

#### AC-UI-326.3 — Rename sends one name-only command
- **Criterion:** Double-clicking the name of layer "A" and entering "B", and then pressing F2 on the name of layer "A" and entering "C", each send one `cmd:layer.set_properties` whose payload names only `name`. Fails when either rename sends zero or more than one envelope or names another field.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A")].
do := [double_click_name("A"), type("B"), key("Enter"), focus_row("A"), key("F2"), type("C"), key("Enter")].
expect := [envelopes_after_double_click == 1, name_payload_fields == ["name"], envelopes_after_f2 == 1, f2_payload_fields == ["name"]].
```

#### AC-UI-326.4 — A locked layer's opacity and blend change as usual
- **Criterion:** On a locked layer "A", setting opacity from 255 to 128 and setting the blend to another mode each send one `cmd:layer.set_properties` naming only that field. Fails when either change sends zero envelopes, or is refused because the layer is locked.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A", locked(true), opacity(255))].
do := [set_opacity("A", 128), set_blend("A", other_blend_mode)].
expect := [envelopes_after_opacity == 1, opacity_payload_fields == ["opacity"], envelopes_after_blend == 1, blend_payload_fields == ["blend"]].
```

### REQ-UI-327 — Background restrictions
- **Statement:** Opacity and blend controls of the background layer are disabled with the stated reason, and no envelope is sent for them.
- **Priority:** must

#### AC-UI-327.1 — Disabled background controls
- **Criterion:** On a sprite with a background layer, the opacity and blend controls of that row are disabled and a click on them sends zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_background()].
do := [click("opacity", background_row), click("blend", background_row)].
expect := [opacity_control_disabled == true, blend_control_disabled == true, envelopes_sent == 0].
```

#### AC-UI-327.2 — Disabled background controls show the fixed-property reason
- **Criterion:** On a sprite with a background layer, the disabled opacity and blend controls of that row show the reason "Background layer has fixed opacity and blend" and sending them sends no command. Fails when either control shows a different reason or any command is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_background()].
do := [click("opacity", background_row), click("blend", background_row)].
expect := [opacity_reason == "Background layer has fixed opacity and blend", blend_reason == "Background layer has fixed opacity and blend", commands_sent == 0].
```

### REQ-UI-328 — Drag move and ctrl-copy
- **Statement:** A plain drag sends `cmd:layer.move` and a Ctrl-drag sends `cmd:layer.duplicate` at the drop place, each as one envelope, and a drop onto the same place sends nothing.
- **Priority:** must

#### AC-UI-328.1 — Same-place drop
- **Criterion:** A drop at the row's own position sends zero envelopes; a move to another place sends exactly one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_layers(), layer("A")].
do := [drop_row("A", own_position), drop_row("A", other_place)].
expect := [envelopes_after_own_position == 0, envelopes_after_other_place == 1].
```

### REQ-UI-329 — Selection mirror
- **Statement:** A row shows as selected if and only if its layer is in `selection.items`.
- **Priority:** must

#### AC-UI-329.1 — Mirror
- **Criterion:** Over 200 scripted selections made by the timeline and this panel, the selected rows equal the selection set with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scripted_selections(200)].
do := [select_each_by_timeline_or_panel(200)].
expect := [selected_rows == selection_items_layers(), differences == 0].
```

#### AC-UI-329.2 — A row click selects one layer and makes it active
- **Criterion:** With two layers, a left click on the row of layer L (in the pixel editor the timeline's row, `Click(36000 + R, 0)`, ADR-1648) leaves `selection.items` equal to {Layer(L)}, makes L the active layer, draws that row and only that row selected, and the next stroke on the canvas adds pixels to L and to no other layer.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_layers(2)].
do := [click_row(1), stroke_canvas()].
expect := [selection_items == [layer(1)], active_layer == layer(1), selected_rows == [1], stroke_layer == layer(1)].
```

#### AC-UI-329.3 — Ctrl-click toggles a layer in the selection
- **Criterion:** With layer A selected, Ctrl-click (or Command-click) on the row of layer B (`Click(36000 + R, 2)` in the pixel editor) leaves `selection.items` equal to {A, B} and draws both rows selected; a second Ctrl-click on B leaves {A}.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_layers(2), selected([layer(1)])].
do := [ctrl_click_row(0)].
expect := [selection_items == [layer(0), layer(1)], selected_rows == [0, 1]].
```

#### AC-UI-329.4 — Shift-click selects the range from the anchor
- **Criterion:** With layer A the anchor of the selection, Shift-click on the row of layer B (`Click(36000 + R, 1)` in the pixel editor) selects every layer between A and B in the list order of layers, as one `Replace`, and makes B the active layer; with no anchor it is a plain click.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_layers(3), selected([layer(2)])].
do := [shift_click_row(0)].
expect := [selection_items == [layer(0), layer(1), layer(2)], active_layer == layer(0)].
```

#### AC-UI-329.5 — A group row selects the group layer
- **Criterion:** A left click on the row of a group layer selects that group as `Layer(G)` and makes it the active layer, exactly as for an image layer.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_group(1)].
do := [click_row(0)].
expect := [selection_items == [layer(0)], active_layer == layer(0)].
```

#### AC-UI-329.6 — The timeline's row selects the layer as this panel's row does
- **Criterion:** A click on timeline row R (`Click(36000 + R, M)`) has the effect of a click with the same modifiers M on row R of this panel where the panel is open: the same `cmd:selection.set` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_with_layers(2)].
do := [click_timeline_name(1), ctrl_click_row(0)].
expect := [selection_items == [layer(0), layer(1)], selected_rows == [0, 1]].
```

### REQ-UI-2430 — Loading state of the layer list
- **Statement:** While the layer list load is pending, the panel shows three skeleton rows after a 150 ms delay.
- **Priority:** must

#### AC-UI-2430.1 — Skeleton rows after 150 ms
- **Criterion:** When the layer list load is still pending after 150 ms, exactly 3 skeleton rows are shown, for each of 100 generated pending loads. Fails when the row count is not 3 or the rows appear at another delay.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), generated(100, "layer list loads that stay pending")].
do := [wait_ms(150)].
expect := [skeleton_row_count == 3, skeleton_delay_ms == 150].
```

### REQ-UI-2432 — A sprite has at least one layer
- **Statement:** Every sprite has at least one layer.
- **Priority:** must

#### AC-UI-2432.1 — Layer count is at least one
- **Criterion:** For 1000 generated sprites with 1 to 8 layers, the number of layers of the sprite is at least 1. Fails when any generated sprite has no layer.

```formal
statement := all(S, sprite_layers_case,
        holds(array.len(ui.layers_of(S)) >= 1)).
evidence := sampled(gen.SpriteLayers(8), 1000).
```
- **Verification:** property
- **Class:** exact

### REQ-UI-2684 — Layer panel buttons and drag copy
- **Statement:** The `grp` and `del` buttons send `cmd:layer.group` and `cmd:layer.delete`, a Ctrl-drag of a row sends `cmd:layer.duplicate` at the drop place, and `grp` is enabled only with at least two selected layers that are not the background.
- **Priority:** must

#### AC-UI-2684.1 — grp sends group
- **Criterion:** With layers "A" and "B" selected, clicking `grp` sends one `cmd:layer.group` and no other command. Fails when zero or more than one envelope is sent, or another command is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B"]), selected(["A", "B"])].
do := [click("grp")].
expect := [command_sent == "cmd:layer.group", envelopes_sent == 1].
```

#### AC-UI-2684.2 — del sends delete
- **Criterion:** With the non-background layer "A" selected, clicking `del` sends one `cmd:layer.delete` and no other command. Fails when zero or more than one envelope is sent, or another command is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A"), selected(["A"])].
do := [click("del")].
expect := [command_sent == "cmd:layer.delete", envelopes_sent == 1].
```

#### AC-UI-2684.3 — Ctrl-drag copies the layer at the drop place
- **Criterion:** Dragging the row of layer "A" onto the row of layer "B" with Ctrl held sends one `cmd:layer.duplicate` at the drop place, and no `cmd:layer.move`. Fails when the command is not `cmd:layer.duplicate`, is sent at another place, or is sent more than once.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B"])].
do := [drag_row_with_ctrl("A", onto("B"))].
expect := [command_sent == "cmd:layer.duplicate", duplicate_place == drop_place, envelopes_sent == 1].
```

#### AC-UI-2684.4 — grp is enabled only with two or more selected non-background layers
- **Criterion:** For 1000 generated layer selections of a sprite, if the `grp` button is enabled then the selection holds at least two layers that are not the background. Fails when a selection with fewer than two non-background selected layers enables `grp`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, layer_selection,
        holds(ui.grp_enabled(S)) => holds(array.count(non_background(S)) >= 2)).
evidence := sampled(gen.LayerSelection, 1000).
```

### REQ-UI-2685 — Layer context menu
- **Statement:** Each entry of the layer context menu is enabled under the condition of its row and sends the command of its row; Properties opens the properties panel and sends no command.
- **Priority:** must

#### AC-UI-2685.1 — New layer
- **Criterion:** With an active sprite, the context menu entry "New layer" sends one `cmd:layer.create` and no other command. Fails when the entry is not enabled, or another command or none is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), sprite_with_active_sprite()].
do := [context_menu_choose("New layer")].
expect := [command_sent == "cmd:layer.create", envelopes_sent == 1].
```

#### AC-UI-2685.2 — Properties opens the panel with no command
- **Criterion:** With layer "A" selected, the context menu entry "Properties" makes the properties panel visible and focused and sends no command. Fails when the panel is not visible and focused afterwards or any envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A"), selected(["A"])].
do := [context_menu_choose("Properties")].
expect := [properties_panel_visible == true, properties_panel_focused == true, envelopes_sent == 0].
```

#### AC-UI-2685.3 — Duplicate and Delete are enabled with a non-background selection
- **Criterion:** For 1000 generated layer selections of a sprite, the context menu entries "Duplicate" and "Delete" are enabled exactly when the selection holds at least one layer that is not the background. Fails when an entry is enabled for a selection without such a layer, or is disabled for a selection with one.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, layer_selection,
        holds(ui.menu_enabled("Duplicate", S) == (array.count(non_background(S)) >= 1)
              and ui.menu_enabled("Delete", S) == (array.count(non_background(S)) >= 1))).
evidence := sampled(gen.LayerSelection, 1000).
```

#### AC-UI-2685.4 — Group entry
- **Criterion:** With two non-background layers "A" and "B" selected, the context menu entry "Group" is enabled and sends one `cmd:layer.group`. Fails when the entry is disabled or another command is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B"]), selected(["A", "B"])].
do := [context_menu_choose("Group")].
expect := [group_entry_enabled == true, command_sent == "cmd:layer.group"].
```

#### AC-UI-2685.5 — Ungroup needs one selected group
- **Criterion:** With one group "G" selected, the context menu entry "Ungroup" is enabled and sends one `cmd:layer.ungroup`; with the non-group layer "A" selected it is disabled. Fails when the entry is disabled with the group selected, enabled with the layer selected, or another command is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), group("G", layers(["A"])), layer("A")].
do := [select("G"), read_menu_enabled("Ungroup"), select("A"), read_menu_enabled("Ungroup"), select("G"), context_menu_choose("Ungroup")].
expect := [ungroup_enabled_with_group == true, ungroup_enabled_with_layer == false, command_sent == "cmd:layer.ungroup"].
```

#### AC-UI-2685.6 — Convert entries send the ASE conversion command
- **Criterion:** When the ASE structure rules allow it, the context menu entry "Convert to background" sends `cmd:layer.convert_background` and the entry "Convert to tilemap" sends `cmd:layer.convert_to_tilemap`, each as one envelope, and when the rules forbid the conversion the entry is disabled and sends nothing. Fails when a named entry sends another command or none, or an entry is enabled or sends a command when the rules forbid the conversion.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A", structure_rules_allow_conversion()), layer("B", structure_rules_forbid_conversion())].
do := [select("A"), context_menu_choose("Convert to background"), context_menu_choose("Convert to tilemap"), select("B"), context_menu_choose("Convert to background"), context_menu_choose("Convert to tilemap")].
expect := [first_command_sent == "cmd:layer.convert_background", second_command_sent == "cmd:layer.convert_to_tilemap", entries_enabled_for_b == [false, false], envelopes_sent == 2].
```

#### AC-UI-2685.7 — Toggle reference on an image layer
- **Criterion:** On an image layer "A", the context menu entry "Toggle reference" sends one `cmd:layer.set_properties` naming only `reference`. Fails when the entry is disabled, zero or more than one envelope is sent, or the payload names another field.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), image_layer("A")].
do := [select("A"), context_menu_choose("Toggle reference")].
expect := [envelopes_sent == 1, command_sent == "cmd:layer.set_properties", payload_field_set == ["reference"]].
```

#### AC-UI-2685.8 — Convert to layer
- **Criterion:** The context menu entry "Convert to layer" sends the command the owner names for it. Fails when the command is not the one named.
- **Verification:** ui-interaction
- **Class:** exact
- **Test:** ? The context menu row "Convert to layer / to background / to tilemap" names `cmd:layer.convert_background` and `cmd:layer.convert_to_tilemap` only, and no command for "Convert to layer". Which command does "Convert to layer" send, or does it send none and only close the menu?

### REQ-UI-2686 — Layer panel keys
- **Statement:** With focus in the layer panel, Space toggles the focused row's selection, Alt+Up and Alt+Down move the focused layer one place in its sibling list, V and L edit visibility and lock; with focus outside the layer panel L selects the Line tool, and V and L in the layer panel act only as the panel entries.
- **Priority:** must

#### AC-UI-2686.1 — Space toggles the focused row
- **Criterion:** With layer "A" focused in the layer panel, pressing Space selects the row, and pressing Space again deselects it, with no command sent. Fails when either press leaves the selection unchanged or any envelope is sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B"]), focus_in_panel("A")].
do := [key("Space"), key("Space")].
expect := [row_selected_after_first == true, row_selected_after_second == false, envelopes_sent == 0].
```

#### AC-UI-2686.2 — Alt+Up and Alt+Down move the focused layer one place
- **Criterion:** With layer "B" focused in a sibling list "A", "B", "C", pressing Alt+Up sends one `cmd:layer.move` and moves "B" by exactly one place in its sibling list. Fails when the command is not `cmd:layer.move`, or the layer moves by another number of places.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B", "C"]), focus_in_panel("B")].
do := [key("Alt+Up")].
expect := [command_sent == "cmd:layer.move", sibling_places_moved_abs == 1].
```

#### AC-UI-2686.3 — V in the layer panel flips visibility
- **Criterion:** With visible layer "A" focused in the layer panel, pressing V sends one `cmd:layer.set_properties` naming only `visible`, and the layer becomes hidden. Fails when the command or the payload field differs, or the layer stays visible.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A", visible(true)), focus_in_panel("A")].
do := [key("V")].
expect := [command_sent == "cmd:layer.set_properties", payload_field_set == ["visible"], visible_after == false, envelopes_sent == 1].
```

#### AC-UI-2686.4 — L in the layer panel flips the lock
- **Criterion:** With unlocked layer "A" focused in the layer panel, pressing L sends one `cmd:layer.set_properties` naming only `locked`, and the layer becomes locked. Fails when the command or the payload field differs, or the layer stays unlocked.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A", locked(false)), focus_in_panel("A")].
do := [key("L")].
expect := [command_sent == "cmd:layer.set_properties", payload_field_set == ["locked"], locked_after == true, envelopes_sent == 1].
```

#### AC-UI-2686.5 — L outside the layer panel selects the Line tool
- **Criterion:** With focus on the canvas and layer "A" in the sprite, pressing L sends one `cmd:tool.select` for the tool `line` and does not change the lock of "A". Fails when the command is not `cmd:tool.select`, the tool is not `line`, or the lock of "A" changes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_document(), layer("A", locked(false)), focus_on_canvas()].
do := [key("L")].
expect := [command_sent == "cmd:tool.select", selected_tool == "line", locked_after == false].
```

#### AC-UI-2686.6 — Focus decides the meaning of V and L
- **Criterion:** With focus inside the layer panel, V and L run the panel entries, and with focus on the canvas or any other non-panel region, the same keys run their ASE meaning. Fails when a panel entry does not run in the panel or the ASE meaning does not run outside it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("A", visible, unlocked), active_tool("Pencil"), focus_in_panel("A")].
do := [key("V"), key("L"), focus_on_canvas(), key("L")].
expect := [layer_A_eye_after_V_in_panel == hidden, layer_A_padlock_after_L_in_panel == locked, active_tool_after_L_in_panel == "Pencil", active_tool_after_L_on_canvas == "Line", layer_A_padlock_after_L_on_canvas == locked].
```

### REQ-UI-2687 — Row click selection
- **Statement:** A row click selects one layer as `SelectionTarget::Layer`, Ctrl-click toggles the row, Shift-click selects a range in display order, and a group row selects the group layer.
- **Priority:** must

#### AC-UI-2687.1 — Plain click selects one layer
- **Criterion:** With no layer selected, a click on the row of layer "A" leaves exactly one selected item, the layer "A" as `SelectionTarget::Layer`. Fails when the selection holds another number of items or another variant.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B"]), selected([])].
do := [click_row("A")].
expect := [selection_item_count == 1, selection_item_variant == "SelectionTarget::Layer", selection_item_layer == "A"].
```

#### AC-UI-2687.2 — Ctrl-click toggles a row
- **Criterion:** With layer "A" selected, a Ctrl-click on layer "B" selects "B" and a second Ctrl-click on "B" deselects it, with "A" still selected. Fails when either Ctrl-click leaves "B" in the wrong state or "A" is changed.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B"]), selected(["A"])].
do := [click_row_ctrl("B"), click_row_ctrl("B")].
expect := [b_selected_after_first == true, b_selected_after_second == false, a_selected_after == true].
```

#### AC-UI-2687.3 — Shift-click selects a range in display order
- **Criterion:** With layer "A" clicked plainly in the display order "A", "B", "C", "D", a Shift-click on "C" selects exactly "A", "B" and "C". Fails when the selected layers differ from that range.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layers(["A", "B", "C", "D"]), selected(["A"])].
do := [click_row_shift("C")].
expect := [selected_layers == ["A", "B", "C"]].
```

#### AC-UI-2687.4 — A group row selects the group layer
- **Criterion:** A click on the row of group "G" selects the group layer "G" as `SelectionTarget::Layer`. Fails when the selected item is another layer or another variant.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), group("G", layers(["G1"]))].
do := [click_row("G")].
expect := [selection_item_variant == "SelectionTarget::Layer", selection_item_layer == "G"].
```

### REQ-UI-2688 — Accessible names of the row controls
- **Statement:** The eye and lock controls are toggle buttons whose name includes the layer name and the state, and a layer row's accessible name includes its blend and opacity values.
- **Priority:** must

#### AC-UI-2688.1 — Eye and lock names
- **Criterion:** For layer "Body", the eye toggle is named "Hide Body" while visible and "Show Body" while hidden, and the lock toggle is named "Lock Body" while unlocked and "Unlock Body" while locked, and all four are toggle buttons. Fails when a name differs from these or a control is not a toggle button.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("Body", visible(true), locked(false))].
do := [read_accessible_names("Body"), set_visible("Body", false), set_locked("Body", true), read_accessible_names("Body")].
expect := [eye_name_visible == "Hide Body", eye_name_hidden == "Show Body", lock_name_unlocked == "Lock Body", lock_name_locked == "Unlock Body", eye_role == "toggle button", lock_role == "toggle button"].
```

#### AC-UI-2688.2 — Blend and opacity are in the row name
- **Criterion:** The accessible name of the row of layer "Body" with blend "Multiply" and opacity 80 contains the text "Multiply" and the opacity value 80. Fails when the name lacks either value.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer("Body", blend("Multiply"), opacity(80))].
do := [read_row_accessible_name("Body")].
expect := [name_contains_blend == true, name_contains_opacity_value == true].
```

### REQ-UI-2689 — States of the layer list
- **Statement:** With no active sprite the layer list shows the no-sprite text, a load failure shows the code and message with a Retry control, and a sprite always shows at least one layer row, so no no-layers text exists (REQ-UI-2432, ADR-1643 item 16).
- **Priority:** must

#### AC-UI-2689.1 — No-sprite text in the list
- **Criterion:** With no active sprite, the body of the layer list shows exactly the text "No sprite is active. Open or create a sprite." and no layer row. Fails when the text differs or a row is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), no_active_sprite()].
do := [open_layer_panel()].
expect := [body_text == "No sprite is active. Open or create a sprite.", row_count == 0].
```

#### AC-UI-2689.2 — The last layer cannot be deleted, so no empty-state text appears
- **Criterion:** In a sprite whose only layer is "Layer 1", selecting that row and pressing the `del` button leaves the row "Layer 1" in the list, shows an `Error` notification with the code `layer.last_layer`, and the list never shows a "no layers" text (REQ-UI-2432, ADR-1643 item 16). Fails when the row disappears, the list shows an empty-state text, or no error is shown.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), sprite_with_layers(["Layer 1"])].
do := [click("row Layer 1"), click("del")].
expect := [listed_rows == ["Layer 1"], notification_error_code == "layer.last_layer", empty_state_text_shown == false].
```

#### AC-UI-2689.3 — Load failure shows code, message and Retry
- **Criterion:** When loading the layer list fails, the panel shows the error code and message as one line of the form `code — message` and a Retry control. Fails when the code, the message or the Retry control is missing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), layer_list_load_fails()].
do := [open_layer_panel()].
expect := [error_line_shows_code == true, error_line_shows_message == true, error_line_separator == "—", retry_control_present == true].
```

### REQ-UI-2690 — Layers panel without an active sprite
- **Statement:** With no active sprite the layers panel header reads `Layers`, and its header controls (`+`, `grp`, `dup`, `del`) are not drawn (ADR-1643 item 17).
- **Priority:** must

#### AC-UI-2690.1 — Header title
- **Criterion:** With no active sprite, the layers panel header reads "Layers". Fails when the header text differs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), no_active_sprite()].
do := [open_layer_panel()].
expect := [header_text == "Layers"].
```

#### AC-UI-2690.2 — Header controls without a sprite
- **Criterion:** With no active sprite, the layers panel header shows "Layers" and none of the controls `+`, `grp`, `dup`, `del`: they are not drawn, not even disabled; after a sprite is opened the four controls appear (ADR-1643 item 17). Fails when a header control is drawn without a sprite or missing with one.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.layer_hierarchy"), no_active_sprite()].
do := [open_layer_panel(), open_new_sprite()].
expect := [header_controls_before_sprite == [], header_controls_after_sprite == ["+", "grp", "dup", "del"]].
```

### TEST-UI-2430 — Loading state
- **Verifies:** AC-UI-2430.1
- **Method:** ui-interaction

### TEST-UI-2432 — Sprite has a layer
- **Verifies:** AC-UI-2432.1
- **Method:** property

### TEST-UI-325 — Order
- **Verifies:** AC-UI-325.1, AC-UI-325.2
- **Method:** unit

### TEST-UI-326 — Field-only edits
- **Verifies:** AC-UI-326.1, AC-UI-326.2, AC-UI-326.3, AC-UI-326.4
- **Method:** ui-interaction

### TEST-UI-327 — Background controls
- **Verifies:** AC-UI-327.1, AC-UI-327.2
- **Method:** ui-interaction

### TEST-UI-328 — Drag and copy
- **Verifies:** AC-UI-328.1
- **Method:** ui-interaction

### TEST-UI-329 — Mirror
- **Verifies:** AC-UI-329.1
- **Method:** integration

### TEST-UI-2684 — Layer panel buttons and drag copy
- **Verifies:** AC-UI-2684.1, AC-UI-2684.2, AC-UI-2684.3, AC-UI-2684.4
- **Method:** ui-interaction and property

### TEST-UI-2685 — Layer context menu
- **Verifies:** AC-UI-2685.1, AC-UI-2685.2, AC-UI-2685.3, AC-UI-2685.4, AC-UI-2685.5, AC-UI-2685.6, AC-UI-2685.7, AC-UI-2685.8
- **Method:** ui-interaction and property

### TEST-UI-2686 — Layer panel keys
- **Verifies:** AC-UI-2686.1, AC-UI-2686.2, AC-UI-2686.3, AC-UI-2686.4, AC-UI-2686.5, AC-UI-2686.6
- **Method:** ui-interaction

### TEST-UI-2687 — Row click selection
- **Verifies:** AC-UI-2687.1, AC-UI-2687.2, AC-UI-2687.3, AC-UI-2687.4
- **Method:** ui-interaction

### TEST-UI-2688 — Accessible names of row controls
- **Verifies:** AC-UI-2688.1, AC-UI-2688.2
- **Method:** ui-interaction

### TEST-UI-2689 — States of the layer list
- **Verifies:** AC-UI-2689.1, AC-UI-2689.2, AC-UI-2689.3
- **Method:** ui-interaction

### TEST-UI-2690 — Layers panel without a sprite
- **Verifies:** AC-UI-2690.1, AC-UI-2690.2
- **Method:** ui-interaction

### TEST-UI-1947 — Row clicks
- **Verifies:** AC-UI-329.2, AC-UI-329.3, AC-UI-329.4, AC-UI-329.5, AC-UI-329.6
- **Method:** ui-interaction, by the e2e scenarios `tools/eidovra-e2e/scenarios/ui/layer-row-select.yaml` (plain click, Shift-click, the stroke on the chosen layer) and `layer-row-toggle.yaml` (Ctrl-click), which click the timeline's rows (`36000 + R`, ADR-1648), realistic input through the host's human model. AC-UI-329.5 waits for a group to be creatable from the interface (New group is disabled, WG-6880).

## 6. Data types

### type:LayerRow

- **Owner:** UI

```rust
pub struct LayerRow {
    pub layer: Id<Layer>,               // ASE
    pub depth: u8,                      // 0 for root list
    pub is_group: bool,
    pub is_background: bool,
    pub is_reference: bool,
    pub visible: bool,
    pub locked: bool,
    pub opacity: u8,                    // 0..=255, shown as percent rounded half-even
    pub blend_label: SmolStr,
    pub selected: bool,                 // derived from selection.items
}
```

## 7. The layer listing as definitions (WG-6736, ADR-1648)

The pixel_edit window draws no body for this panel: `preset(pixel_edit)` does not dock it (ADR-1648), and the
timeline is the workspace's layer list (`animation-timeline.md` section 7). The definitions below are the layer
listing that both panels read, in the order of `qry:layer.tree`: depth first, bottom first in each sibling list,
children after their group and indented `INDENT_W` per level (REQ-UI-325, AC-UI-325.1); the children of a group whose
`collapsed` flag is set are not listed (`structure/layers.md`, the layer flag `collapsed` and `LayerPatch.collapsed`).
Each row is the `LayerRow` of section 6. Drawing this panel's body where a workspace opens it on demand is WG-7008.

**States.** Where a workspace opens this panel, with no active sprite (no active document, or a document with no sprite) the body is the title `Layers` in the header row and, in the rest of the body, the text "No sprite is active. Open or create a sprite." of the
States table (`EmptyReason::NoDocument`, `common.md` section 2). The header controls are not drawn: every one exists only with an active sprite (context menu and Controls tables; ADR-1643 item 17). A sprite always has at least one layer
(States table, second row), so no "no layers" text exists in this specification. [checks: PC-C3-16, PC-C3-17, AC-UI-2432.1, AC-UI-2689.2, AC-UI-2690.2]

`view.layer_subtree(S, L)` is the number of rows of the layer `L` and the rows of its listed descendants; `view.layer_list_size(S, Ids, I)` the sum for `Ids` from index `I`; `view.layer_at(S, Ids, I, K, D, Primary)` the `LayerRow` of

```noema view.layers_data
def view.blend_label :: blend_mode -> str.
view.blend_label(B) :=
    case(B,
         [ Normal() => "Normal", Multiply() => "Multiply", Screen() => "Screen", Overlay() => "Overlay", Darken() => "Darken",
           Lighten() => "Lighten", ColorDodge() => "Color Dodge", ColorBurn() => "Color Burn", HardLight() => "Hard Light",
           SoftLight() => "Soft Light", Difference() => "Difference", Exclusion() => "Exclusion", Hue() => "Hue",
           Saturation() => "Saturation", Color() => "Color", Luminosity() => "Luminosity", Addition() => "Addition",
           Subtract() => "Subtract", Divide() => "Divide" ]).

def view.layer_name :: layer -> str.
view.layer_name(Ly) := case(name(Ly), [ LayerName(N) => N ]).

def view.layer_is_group :: layer -> bool.
view.layer_is_group(Ly) := case(kind(Ly), [ Group() => true, _ => false ]).

def view.layer_record :: sprite -> id(layer) -> layer.
view.layer_record(S, L) := case(map.find(layers(S), L), [ Some(Ly) => Ly, None() => layer.vacant(L) ]).

def view.layer_subtree :: sprite -> id(layer) -> int.
view.layer_subtree(S, L) := array.len(view.layer_rows(S, [L], 0, 0, None())).

def view.layer_list_size :: sprite -> array(id(layer)) -> int -> int.
view.layer_list_size(S, Ids, I) := array.len(view.layer_rows(S, Ids, I, 0, None())).

def view.no_rows :: array(layer_row).
view.no_rows := array.empty().

def view.rev_rows :: sprite -> array(id(layer)) -> int -> int -> option(selection_target) -> array(layer_row).
view.rev_rows(S, Ids, I, D, Primary) :=
    array.tabulate(max(0, array.len(Ids) - I), K, view.layer_row(S, array.at(Ids, array.len(Ids) - 1 - K), D, Primary)).

def view.primary_is_layer :: option(selection_target) -> id(layer) -> bool.
view.primary_is_layer(Primary, L) :=
    case(Primary,
         [ None() => false
         , Some(Target) => case(Target, [ Layer(X) => X == L, _ => false ]) ]).

def view.layer_row :: sprite -> id(layer) -> int -> option(selection_target) -> layer_row.
view.layer_row(S, L, D, Primary) :=
    Ly is view.layer_record(S, L),
    LayerRow(L, D, view.layer_is_group(Ly), background(flags(Ly)), reference(flags(Ly)), visible(flags(Ly)), locked(flags(Ly)),
             opacity(Ly), view.blend_label(blend(Ly)), view.primary_is_layer(Primary, L)).

def view.layer_walk_step :: sprite -> option(selection_target) -> (array(layer_row), array(layer_row)) -> int -> (array(layer_row), array(layer_row)).
view.layer_walk_step(S, Primary, Acc, J) :=
    Stack is fst(Acc),
    Out is snd(Acc),
    ( array.len(Stack) == 0 -> Acc
    ; Top is array.at(Stack, array.len(Stack) - 1),
      Rest is array.tabulate(array.len(Stack) - 1, K, array.at(Stack, K)),
      Ly is view.layer_record(S, layer(Top)),
      Kids is ( collapsed(flags(Ly)) -> view.no_rows ; view.rev_rows(S, children(Ly), 0, depth(Top) + 1, Primary) ),
      ( array.concat(Rest, Kids), array.push(Out, Top) ) ).

def view.layer_walk_go :: sprite -> option(selection_target) -> (array(layer_row), array(layer_row)) -> array(layer_row).
view.layer_walk_go(S, Primary, Acc) :=
    ( array.len(fst(Acc)) == 0 -> snd(Acc) ; view.layer_walk_go(S, Primary, view.layer_walk_step(S, Primary, Acc, 0)) ).

def view.layer_rows :: sprite -> array(id(layer)) -> int -> int -> option(selection_target) -> array(layer_row).
view.layer_rows(S, Ids, I, D, Primary) := view.layer_walk_go(S, Primary, (view.rev_rows(S, Ids, I, D, Primary), view.no_rows)).

def view.layer_at :: sprite -> array(id(layer)) -> int -> int -> int -> option(selection_target) -> layer_row.
view.layer_at(S, Ids, I, K, D, Primary) := array.at(view.layer_rows(S, Ids, I, D, Primary), K).
```

`view.row_picked(State, Row)` holds when the row's layer is picked: the row's `selected` flag (the primary item) or the
layer's presence in `selection.items` of the interactive actor.

```noema view.layers
def view.layer_picked :: app_state -> id(layer) -> bool.
view.layer_picked(State, L) :=
    case(active_document(session(State)),
         [ None() => false
         , Some(D) => array.any(set.elements(items(selection_of(session(State), ActorId("user"), D))), X => X == Layer(L)) ]).

def view.row_picked :: app_state -> layer_row -> bool.
view.row_picked(State, Row) := ( selected(Row) -> true ; view.layer_picked(State, layer(Row)) ).
```

