# Instance overrides

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1460 to REQ-UI-1461 and REQ-UI-1226. Window arrangement: `ui:ws.scene_composition` (`workspaces/scene-composition.md`).

## ui:panel.scene_instance_overrides — Instance overrides

Shows, for the selected scene object, scene or variant, every property with its inherited value, its override and where it comes from, and edits overrides. One panel for instances of assets, nested scenes, asset variants and derived scenes, because they share one overlay model (`environments/composition.md` §2).

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Overrides: oak_tree #3 (instance of oak_tree)  ----------------- [prune] [detach] --+ 24
| [filter ________]   [x] only overridden   Source: asset oak_tree v2                    |
| Property              Value            Inherited       State                          |
| transform/x           124.0            100.0           overridden   [revert] [promote]|
| transform/rotation    0.0              0.0             inherited                      |
| tint                  #88CC66          #FFFFFF         overridden   [revert] [promote]|
| props/loot_table      "rare"           (none)          orphaned     [remove]          |
+-----------------------------------------------------------------------------------------+
| 2 overridden, 1 orphaned                                                                |
+-----------------------------------------------------------------------------------------+
```

- Rows 24 px (`PROP_ROW_H`); columns Property (`LABEL_W` 120 plus indent), Value, Inherited, State and row actions. An overridden row has a 2 px accent bar at its left edge and the text "overridden"; an orphaned row has the warning mark and the text "orphaned" (never colour alone).
- Paths follow the override schema table of `composition.md` §2; compound values (vectors, colours) edit as one value.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.scene_composition`, group right top (tabs transform, properties, scene_instance_overrides). The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 1580, 56, 340, 420 | All columns; body 396 px. |
| 1366x768 | 1026, 56, 340, 420 | Same as 1920x1080. |
| 1024x640 | 800, 56, 200, 560 | Width 200: Value and State only; Inherited shows as a tooltip; row actions move to the context menu. Body 536 px. |

### Data source

- `qry:scene.overrides` for the rows of the selected holder (property, value, inherited value, state, source).
- `qry:scene.resolve_object` for the resolved value shown when no override exists.
- `qry:selection.get`.

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Value field of a row | Set an override of that property on the holder | `cmd:scene.override_set` |
| Revert button | Remove the override so the property inherits again | `cmd:scene.override_clear` |
| Promote button | Write the override into the source (asset or template) so every holder sees it; shows the affected holders first | `cmd:scene.override_promote` |
| Prune | Remove every orphaned entry after listing them | `cmd:scene.overrides_prune` (guarded: a dry run first shows the count, and the command sends it as `confirm_lose`; `architecture/derived-content.md` 6.7) |
| Detach | Make the instance independent (copies the resolved content) | `cmd:scene.instance_detach` |
| Custom property add or remove | Add or remove an entry under `props/` | `cmd:scene.property_set`, `cmd:scene.property_remove` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

The panel follows the first selected `SelectionTarget::SceneObject` (or the active scene when no object is selected, for derived-scene overrides). With several objects selected the panel shows the properties that all of them share and edits all of them in one envelope per object inside one group.

Virtualization: the override rows of a holder can exceed 200 rows when it has many custom properties. It builds only the rows of its `ListWindow`: from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2). A holder with no cursor shows its first 512 rows with the notice "Showing first 512 of N" (`common.md` section 4.1); the row limit is 65 536 (`common.md` section 9.3).

### States

| State | Text |
|---|---|
| Nothing selected (Empty) | "Select an object to see its overrides." |
| No overrides (Empty) | "This instance has no overrides. Edit a property to create one." |
| Orphaned entries | "N orphaned" with the Prune button; the entries stay until pruned |
| Source missing | "The source asset is missing. Overrides are kept. Use Dependencies to repair." |
| Loading | "Loading..." after 150 ms (`common.md` section 2) |
| Partial | A holder with more rows than it shows reads "Showing first 512 of N" (`common.md` section 4.1) |
| Stale | The rows keep the last `qry:scene.overrides` answer, with no text, until the answer for the new `AppState::epoch` arrives; an edit re-reads its row before it sends |
| Error | `scene.<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Revert override on an inherited row "The row is not overridden"; Promote to source… when the source is not editable "The source is not editable"; Detach instance on an asset "Only instances and nested scenes can be detached"; Remove orphaned entry on a row that is not orphaned "The row is not orphaned"; Revert all overrides… with no overridden row "The holder has no overridden row" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Revert override | `cmd:scene.override_clear` | the row is overridden |
| Promote to source… | `cmd:scene.override_promote` | the row is overridden and the source is editable |
| Copy value from inherited | `cmd:scene.override_set` | the row is inherited |
| Remove orphaned entry | `cmd:scene.override_clear` | the row is orphaned |
| Detach instance | `cmd:scene.instance_detach` | the holder is an instance or a nested scene |
| Revert all overrides… | `cmd:txn.apply` of `cmd:scene.override_clear`, one history entry | the holder has at least one overridden row; the confirmation lists them |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Up and Down move rows; Enter edits the value; Backspace on an overridden row reverts it; Ctrl+Shift+R reverts every override of the holder after a confirmation listing them.

Keymap context: the chords of this panel (Up, Down, Enter, Backspace and Ctrl+Shift+R) are default bindings of commands in the keymap context `Panel:ui:panel.scene_instance_overrides`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18). Ctrl+Shift+R is the browser hard-reload chord, so the browser profile binds nothing to it; Revert all overrides… is then reached through its context menu row.

### Accessibility

A `treegrid` with column headers Property, Value, Inherited and State. State text is in the accessible name: "transform x, 124.0, overridden, inherited 100.0". Promote announces the number of affected holders before confirmation. Reduced motion: the row expansion and the confirmation list appear at once, with no easing.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1460 — Override edits go through the override commands
- **Statement:** Editing a value, reverting, promoting, pruning and detaching send one envelope of the named kind; promotion first shows the affected holders; orphaned entries are never removed except by Prune or Remove.
- **Priority:** must

#### AC-UI-1460.1 — One envelope per edit
- **Criterion:** Editing transform/x, reverting tint, pruning and detaching each send one `scene.override_set`, `scene.override_clear`, `scene.overrides_prune` and `scene.instance_detach` envelope.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [instance_with_overrides(2), orphaned_entry(1)].
do := [edit("transform/x", 124), revert("tint"), press(prune()), press(detach())].
expect := [envelope_kinds == ["scene.override_set", "scene.override_clear", "scene.overrides_prune", "scene.instance_detach"]].
```

#### AC-UI-1460.2 — Promote lists holders
- **Criterion:** Promote opens a list of the holders that will change (`qry:dep.graph` of the source, count shown) and sends `scene.override_promote` only after Confirm; Cancel sends nothing.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_placed_in_4_scenes(), overridden_property()].
do := [press(promote()), cancel(), press(promote()), confirm()].
expect := [holders_listed == 4, envelope_kinds == ["scene.override_promote"]].
```

#### AC-UI-1460.3 — Orphans survive
- **Criterion:** After the source loses the overridden node, the entry is listed as orphaned with its value kept and no command removed it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [override_on_node("n5")].
do := [remove_node_in_source("n5")].
expect := [entry_state == "orphaned", entry_value_kept == true, removal_envelopes == 0].
```

### REQ-UI-1461 — Overrides panel layout
- **Statement:** The rows, states and marks match the wireframe, and inherited, overridden and orphaned are distinguishable without colour.
- **Priority:** must

#### AC-UI-1461.1 — Layout golden
- **Criterion:** The panel with 4 rows (inherited, overridden twice, orphaned) matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_instance_overrides"), instance_with_overrides(2), orphaned_entry(1), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1461.1")).
tolerance := exact.
```

#### AC-UI-1461.2 — Text cues
- **Criterion:** Every overridden row has the text "overridden" and every orphaned row the text "orphaned", in the accessible name and on screen.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [instance_with_overrides(2), orphaned_entry(1)].
do := [open_panel()].
expect := [text_cue_rows == 3, accessible_name_has_state == true].
```

### REQ-UI-1226 — Overrides states, sizes and keymap context
- **Statement:** The overrides panel shows its states with the texts of its States table, its group rectangle at the three reference sizes equals its Window sizes table, and Revert all overrides is bound to Ctrl+Shift+R on the native profile only, with the context menu row as its browser path.
- **Priority:** must

#### AC-UI-1226.1 — States, sizes and bindings
- **Criterion:** The group rectangle is 1580, 56, 340, 420 at 1920x1080, 1026, 56, 340, 420 at 1366x768 and 800, 56, 200, 560 at 1024x640, at tolerance 0; the Revert control on an inherited row shows "The row is not overridden" and sends zero envelopes; Revert all overrides… is enabled on a holder with 2 overridden rows and shows "The holder has no overridden row" on a holder with none; Ctrl+Shift+R has 1 binding on the native profile and 0 on the browser profile.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [instance_with_overrides(2), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), activate_on_inherited_row("Revert"), read_context_entry("Revert all overrides…", holder("no_overrides")), read_context_entry("Revert all overrides…", holder("two_overrides")), read_keymap_binding("Ctrl+Shift+R", profile("native")), read_keymap_binding("Ctrl+Shift+R", profile("browser"))].
expect := [rect_1920 == (1580, 56, 340, 420), rect_1366 == (1026, 56, 340, 420), rect_1024 == (800, 56, 200, 560), revert_inherited_disabled_text == "The row is not overridden", envelopes_for_inherited_revert == 0, revert_all_disabled_text == "The holder has no overridden row", revert_all_enabled_with_two == true, binding_native_count == 1, binding_browser_count == 0].
```

### TEST-UI-1460 — Override edits go through the override commands
- **Verifies:** AC-UI-1460.1, AC-UI-1460.2, AC-UI-1460.3
- **Method:** ui-interaction

### TEST-UI-1461 — Overrides panel layout
- **Verifies:** AC-UI-1461.1, AC-UI-1461.2
- **Method:** ui-interaction

### TEST-UI-1226 — Overrides states, sizes and bindings
- **Verifies:** AC-UI-1226.1
- **Method:** ui-interaction
