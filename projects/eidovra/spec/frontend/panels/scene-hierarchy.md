# Scene hierarchy

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-330 to REQ-UI-334, REQ-UI-462 and REQ-UI-1220.

## ui:panel.scene_hierarchy — Scene hierarchy

Shows the active scene (ENV `Scene`): its terrain, scene objects (placed asset instances, scatter
rules, lights, wind zones), and the scene's layer partition. Scene objects are placed by dragging
assets (asset browser) and are moved, duplicated and deleted here.

### Layout (px)

```
+-- Scene: forest_scene -------------------------------------------- [+] [filter] --+  24
| > Terrain  (64 x 64 heights, 1 terrain)                                           |  20
| v Objects (212)                                                                   |  20
|     fox_01          asset fox     layer 3     [eye]                               |  20
|     oak_tree_17     asset oak     layer 1     [eye]                               |  20
| > Scatter rules (2)                                                               |  20
| > Lights (1)                                                                      |  20
| > Wind zones (0)                                                                  |  20
| > Layer partition (4 bands)                                                       |  20
+-----------------------------------------------------------------------------------+
| 212 objects · 1 selected                                                          |  20
+-----------------------------------------------------------------------------------+
```

- Rows 20 px; indent 14 px. Object rows show asset name, depth band (ENV layer index) and visibility.
- Object rows are paged and virtualized (ADR-0964, `common.md` §4.1 and §9.2): the panel holds the loaded page window
  and builds only the rows of its `ListWindow`. The visible window is the rows from `scroll_row` to the last visible row, plus `OVERSCAN_ROWS` 8 above and below (`common.md` section 9.2); a page holds 512 rows (`QUERY_PAGE_ROWS_MAX`) and the list limit is 65 536 rows (`common.md` section 9.3). At 1024x640 at most 41 row widgets (25 visible plus 16 overscan) are built per frame.
- The group row counts of the Layout are read from `qry:scene.get`, so the Objects count is the scene's object count.

### Window sizes

Workspace `ui:ws.scene_composition`, group left top (tabs scene_hierarchy, scene_tile_layers, document_hierarchy). The panel body is the group rectangle below its 24 px tab strip, and the 20 px footer is part of the body.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920x1080 | 40, 56, 300, 460 | Full layout as drawn; body 436 px, so 20 object rows (400 px) above the footer. |
| 1366x768 | 40, 56, 300, 460 | Same as 1920x1080. |
| 1024x640 | 64, 56, 200, 560 | Width 200: the Layer column is hidden and asset names clip with an ellipsis (full text in the tooltip); the eye stays. Body 536 px, so 25 object rows above the footer. |

### Data source

- `qry:scene.get` for the scene record and group counts (terrain, lights, wind, partition).
- `qry:scene.objects` for the object list, with its `Page` cursor (ENV). The first page is requested with the
  panel's `QUERY_PAGE_ROWS_MAX = 512` rows; further pages are requested as the scroll position reaches the last loaded
  row (`common.md` §4.1).
- `qry:scene.inspect_object` when an object row's tooltip opens (effective values, read-only). Every object edit builds
  its whole `SceneObjectValue` from the authored value in `qry:scene.objects` (§ Controls), never from this query.
- `qry:scene.visible` for the visibility flag of each object in the current view.

### Controls

Scene object edits are whole-value replacements (`cmd:scene.object_update` replaces the authored object,
`environments/commands-scene.md`). The panel builds `value: SceneObjectValue` from the authored value of that object,
read through `qry:scene.objects` (`{ project, document, scene, after, limit }`, which returns `(Id<SceneObject>,
SceneObjectValue)` pairs). It does not use `qry:scene.inspect_object` as the base: that query returns the effective
content and transform with overrides and grounding applied, and writing it back would bake them into the authored
object. The panel replaces only the field the control edits and sends the command. No command carries a field patch.
The value is read in the current `AppState::epoch`; a query answered for an older epoch is re-issued before the control
sends (`common.md` §4.1).

| Control | Action | Command and payload |
|---|---|---|
| `+` | Add the selected assets of the asset browser as objects at the centre of the view | `cmd:txn.apply` of `cmd:scene.object_add` `{ project, document, scene, object: SceneObjectValue }` for each asset, one history entry (a single asset is one `cmd:scene.object_add`) |
| Drop of an asset on the Objects group at a row index | Place the object at the drop position and at the drop index | `cmd:txn.apply` of `cmd:scene.object_add` (its `transform.translation` is the drop point projected onto the ground plane with `ground_snap = true`) followed by `cmd:scene.object_move` `{ project, document, scene, object, index }` (ENV, `environments/commands-scene.md`; `_interfaces.md` C-26) when the drop index is not the end of the list |
| Eye | Visibility of an object | `cmd:scene.object_update` `{ ..., object, value }` with `value` = the authored value with `visible` replaced |
| Name (F2) | Object name | `cmd:scene.object_update` `{ ..., object, value }` with `value` = the authored value with `name` replaced |
| Drag object row | Reorder within the scene's object list. The draw order is the object's position in the list (lower index draws first; `Scene::object_order`, `_interfaces.md` C-26) | `cmd:scene.object_move` `{ ..., object, index }`, one envelope per drop |
| Alt+Up, Alt+Down | Move the focused object one position up or down the list | `cmd:scene.object_move` with `index` − 1 or + 1; disabled at the ends of the list with the reason "Already first" or "Already last" |
| Context > Duplicate | Copy the object with a new authored id; the copy is named `<name> copy` and offset by (1.0, 0.0, 1.0) m | `cmd:scene.object_duplicate` `{ ..., object, name: "<name> copy", offset: (1.0, 0.0, 1.0) }` |
| Context > Mount generator instance… | Mount a generator instance at the root node of the asset that the selected object places. A picker lists the document's generator instances (the Generator instances group of `document-hierarchy.md`) | `cmd:generator.instance_mount` `{ document, instance, asset, node }` with `asset` the asset of the selected object (read from its authored `SceneObjectValue`) and `node` that asset's `root` (`qry:asset.get`); one envelope |
| Context > Delete | Delete the object(s) | `cmd:scene.object_delete` `{ ..., object }`, one envelope per object in a `cmd:txn.apply` |
| Scene settings group (activate a row) | Opens the section of `ui:panel.scene_settings` for extent, seed, chunking, LOD, wind (the Wind zones group), atmosphere, or `ui:panel.depth_layers` for the depth partition; the commands are sent from there | `cmd:panel.open`; the section commands are `cmd:scene.set_extent`, `cmd:scene.set_seed`, `cmd:scene.set_chunking`, `cmd:scene.set_lod`, `cmd:scene.set_wind`, `cmd:scene.set_atmosphere`, `cmd:scene.set_layers` |
| Light objects (`SceneObjectKind::Light` rows of the object list) | Add light, edit, move, delete | `cmd:scene.object_add` with kind `Light`, `cmd:scene.object_update`, `cmd:scene.object_move`, `cmd:scene.object_delete`; there is no separate lights command (ADR-0717, rulings-r1 R9.1). Select all lights: `cmd:selection.set` with `SelectionScope::AllLights` (ADR-0138) |

Editing of scene settings is in `ui:panel.scene_settings` (`scene-settings.md`), not in the properties panel; this panel only names the groups and shows their counts. Activating a row of the Scene settings group, and the Wind zones group row in particular, opens the matching section of `ui:panel.scene_settings` with `cmd:panel.open` (the Wind zones section is the zone list editor of `scene-settings.md`, REQ-UI-870); it sends no scene command itself. The depth partition group opens `ui:panel.depth_layers`. A scatter rule
row opens the scatter editor of `ENV` in the properties panel; its commands are the scatter rule commands.

Draw order: the draw tie-break is the object's index in the scene's object list (`Scene::object_order`). A reorder
changes the index of every object between the old and new positions; `cmd:scene.object_move` changes them in one
command (ENV defines the order and the command; `_interfaces.md` C-26 is satisfied by them).

### Selection

- Object rows select `SelectionTarget::SceneObject` through `cmd:selection.set` (plain click Replace, Ctrl-click Toggle,
  Shift-click Add of the range; `common.md` §5 rule 2). Object kinds are in `SelectionTarget` (owned by UI, `frontend/interactions/selection-commands.md`), so they use
  `selection.items`, not a local selection.
- Terrain and group rows are not selectable; their selection shows the Not applicable state. Activating the Terrain group row opens `ui:panel.terrain` (`terrain.md`) with `cmd:panel.open { panel: terrain, placement: Restore }`; it sends no scene command.
- The footer count is the number of `selection.items` of kind `SceneObject`.

### States

| State | Text |
|---|---|
| No active scene | "No scene is active. Create one with File > New Scene." |
| Scene with no objects (Empty) | "This scene has no objects. Drag an asset here or use +." |
| Filtered out | "No object matches the filter." |
| Loading | "Loading..." after 150 ms (`common.md` section 2 rule 1), with 4 skeleton rows |
| Partial | While the next page of objects is requested, the last row reads "Loading more objects..." after 150 ms; the rows already loaded stay selectable |
| Stale | The rows keep the last answer until the query for the new `AppState::epoch` answers, with no text; the next control activation re-reads its object (`common.md` section 4.1) |
| Error | `<code> — <message>` with a Retry button (`common.md` section 8) |
| Disabled controls | Each disabled entry shows its reason as its tooltip and description: Duplicate and Delete "Select one or more objects"; Mount generator instance… "Select one object that places an asset, and add a generator instance first"; Alt+Up on the first row "Already first"; Alt+Down on the last row "Already last" |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| Duplicate | `cmd:scene.object_duplicate` | one or more objects selected |
| Delete | `cmd:scene.object_delete` | one or more objects selected |
| Mount generator instance… | `cmd:generator.instance_mount` | exactly one object selected, it places an asset, and the document has a generator instance |
| Show only selected | `LocalAction::ToggleShowSelectedOnly` (view filter, `PanelLocalState::show_selected_only`) | always |
| Reset panel | `LocalAction::ResetPanel` | always |

### Keyboard

Tree model of `common.md` §11. Delete deletes selected objects after one confirmation. Alt+Up and Alt+Down
reorder the focused object (one `cmd:scene.object_move` per key press).

Keymap context: the chords of this panel (Delete, F2, Alt+Up and Alt+Down) are default bindings of commands in the keymap context `Panel:ui:panel.scene_hierarchy`; users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is that panel context. No chord is shared with the whole workspace `Workspace:ui:ws.scene_composition`. No chord of this panel uses Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N. The shared Ctrl+Tab of `common.md` section 7 is not bound on the browser profile; there the arrow keys move between tabs of a tab group (`workspaces/index.md` section 18).

### Accessibility

The panel is a `tree` with `treeitem` rows, following `common.md` section 11. Each object row's name includes asset and band ("fox_01, asset fox, band 3, visible"), and the panel's name is "Scene hierarchy, <scene name>". Selecting a row announces "<name>, selected, <n> selected" politely, once per change of the selection and never per scroll position. Visibility is spoken as the word visible or hidden, never by the colour of the eye icon. Reduced motion: the expansion of group rows and the scroll to a focused row are instant, with no easing.

### Native and browser

Identical.

### REQ-UI-330 — Scene groups and counts
- **Statement:** The hierarchy shows Terrain, Objects, Scatter rules, Lights, Wind zones and Layer partition in that order, with each group's count from `qry:scene.get`.
- **Priority:** must

#### AC-UI-330.1 — Group list
- **Criterion:** For a scene with 1 terrain, 212 objects, 2 scatter rules, 1 light, 0 wind zones and 4 bands, the rows show those counts in that order, with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(group_rows(scene_counts(1, 212, 2, 1, 0, 4)) == [group_row("Terrain", 1), group_row("Objects", 212), group_row("Scatter rules", 2), group_row("Lights", 1), group_row("Wind zones", 0), group_row("Layer partition", 4)]).
evidence := concrete.
```

### REQ-UI-331 — Object list paging and virtualization
- **Statement:** The object list loads objects through the paged `qry:scene.objects`, so every object of the scene can be reached by scrolling; it builds row widgets only for its `ListWindow`.
- **Priority:** must

#### AC-UI-331.1 — Every object reachable, bounded widgets
- **Criterion:** For a scene with 65 536 objects, scrolling from the first row to the last row requests pages of 512 rows with the cursor of the previous page, the last row shown is object 65 536 of the scene's order, no notice "Showing first 512" is shown, and at most `visible + 2 × OVERSCAN_ROWS` row widgets are built per frame (for a 400 px viewport, at most 36).
- **Verification:** perf-regression
- **Class:** exact

```test
kind := counted.
workload := "WL-LIST-64K".
unit := "row_widget_per_frame".
threshold := at_most(36).
expect := [page_rows_requested == 512, page_cursor == previous_page_cursor, last_row_shown == object(65536), notice_shown("Showing first 512") == false].
```

### REQ-UI-332 — Object edits through commands
- **Statement:** Visibility, name, order, duplicate and delete send only the commands of the Controls table, one envelope per action; each object edit replaces the whole `SceneObjectValue` built from the authored value read through `qry:scene.objects`.
- **Priority:** must

#### AC-UI-332.1 — Envelope count and whole value
- **Criterion:** Each control of the table sends exactly one envelope per activation, with zero envelopes for the filter field. The Eye control on an object with `name = "fox_01"`, `ground_offset_m = 0.2` and visible true sends `cmd:scene.object_update` whose `value` has `visible = false` and every other field equal to the value read from `qry:scene.objects` for that object id. An object whose effective height differs from its stored `translation.y` (an override or grounding) sends the stored `transform` unchanged.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [object("fox_01", ground_offset(0.2), visible(true)), object_with_effective_height_differs(), filter_field()].
do := [activate_each_control(), click("Eye"), type_in_filter("fox")].
expect := [envelopes_per_activation == 1, filter_envelopes == 0, eye_envelope == cmd:scene.object_update(value(visible(false), other_fields_equal(qry:scene.objects(object_id("fox_01"))))), stored_transform_sent == stored_transform].
```

### REQ-UI-333 — Drag from asset browser accepted here
- **Statement:** A drop of an asset onto the Objects group sends one `cmd:txn.apply` that adds the object at the drop point and, when the drop index is not the end of the list, moves it to that index; a drop of any other kind is refused.
- **Priority:** must

#### AC-UI-333.1 — Accepted and refused drops
- **Criterion:** An asset drop at index 3 of a 212-object scene sends one `cmd:txn.apply` whose items are `cmd:scene.object_add` then `cmd:scene.object_move` with `index = 3`; an asset drop at the end of the list sends a transaction with only `cmd:scene.object_add`; a layer drop sends zero envelopes and shows "Only assets can be placed in a scene".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene(objects(212)), asset_drag(), layer_drag()].
do := [drop_asset_at_index(3), drop_asset_at_end(), drop_layer()].
expect := [txn_drop_index_3 == cmd:txn.apply([cmd:scene.object_add(), cmd:scene.object_move(index(3))]), txn_drop_end == cmd:txn.apply([cmd:scene.object_add()]), layer_drop_envelopes == 0, layer_drop_message == "Only assets can be placed in a scene"].
```

### REQ-UI-334 — Selection mirror for objects
- **Statement:** An object row shows as selected if and only if its object is in `selection.items`.
- **Priority:** must

#### AC-UI-334.1 — Mirror
- **Criterion:** Over 200 scripted selections from the viewport and this panel, the selected rows equal the selection set with zero differences.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [scene(), scripted_selections(200)].
do := [select_each_from_viewport_or_panel(200)].
expect := [selected_rows == selection_set, differences == 0].
```

### REQ-UI-462 — Mount control of the scene hierarchy
- **Statement:** The scene hierarchy mounts a generator instance at the root node of the asset of the selected object only by one `cmd:generator.instance_mount`, and shows a refusal in its error line without changing state.
- **Priority:** must

#### AC-UI-462.1 — One mount envelope
- **Criterion:** With one asset-placing object selected and instance `i1` chosen, exactly one envelope of kind `generator.instance_mount` is sent with `asset` the object's asset and `node` that asset's `root`; with zero or two objects selected the entry is disabled and zero envelopes are sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [object_selected(asset_placing_object()), instance("i1")].
do := [mount_instance("i1"), select_zero_objects(), select_two_objects()].
expect := [envelopes_sent == 1, envelope == cmd:generator.instance_mount(instance("i1"), asset(object_asset()), node(asset_root())), entry_disabled_with_zero_selected == true, entry_disabled_with_two_selected == true, envelopes_when_disabled == 0].
```

### REQ-UI-1220 — Scene hierarchy states, sizes and keymap context
- **Statement:** The scene hierarchy shows its states with the texts of its States table, its group rectangle and visible object rows at the three reference window sizes equal its Window sizes table, and its chords are default bindings in the keymap context `Panel:ui:panel.scene_hierarchy` with no browser-reserved chord bound on the browser profile.
- **Priority:** must

#### AC-UI-1220.1 — States, sizes and context
- **Criterion:** The group rectangle is 40, 56, 300, 460 at 1920x1080 and at 1366x768 and 64, 56, 200, 560 at 1024x640, at tolerance 0; the visible object rows are 20 at 1920x1080, 20 at 1366x768 and 25 at 1024x640; Loading shows "Loading..." at 150 ms and not at 149 ms; the chords Delete, F2, Alt+Up and Alt+Down resolve in `Panel:ui:panel.scene_hierarchy`; the browser profile binds 0 of the seven reserved chords.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [scene("forest_scene", objects(212)), window_sizes(["1920x1080", "1366x768", "1024x640"]), keymap_profile("browser")].
do := [read_group_rect("1920x1080"), read_group_rect("1366x768"), read_group_rect("1024x640"), read_visible_rows("1920x1080"), read_visible_rows("1366x768"), read_visible_rows("1024x640"), show_state("loading", elapsed_ms(149)), show_state("loading", elapsed_ms(150)), read_keymap_context(["Delete", "F2", "Alt+Up", "Alt+Down"]), count_reserved_chords_bound()].
expect := [rect_1920 == (40, 56, 300, 460), rect_1366 == (40, 56, 300, 460), rect_1024 == (64, 56, 200, 560), visible_rows_1920 == 20, visible_rows_1366 == 20, visible_rows_1024 == 25, loading_text_at_149ms == none, loading_text_at_150ms == "Loading...", keymap_context == "Panel:ui:panel.scene_hierarchy", reserved_chords_bound == 0].
```

### TEST-UI-462 — Scene mount control
- **Verifies:** AC-UI-462.1
- **Method:** ui-interaction

### TEST-UI-330 — Groups
- **Verifies:** AC-UI-330.1
- **Method:** unit

### TEST-UI-331 — Paging and virtualization cap
- **Verifies:** AC-UI-331.1
- **Method:** perf-regression

### TEST-UI-332 — Envelopes per action
- **Verifies:** AC-UI-332.1
- **Method:** ui-interaction

### TEST-UI-333 — Drop acceptance
- **Verifies:** AC-UI-333.1
- **Method:** ui-interaction

### TEST-UI-334 — Object selection mirror
- **Verifies:** AC-UI-334.1
- **Method:** integration

### TEST-UI-1220 — Scene hierarchy states, sizes and keymap context
- **Verifies:** AC-UI-1220.1
- **Method:** ui-interaction
