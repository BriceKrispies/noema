# Asset browser

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-310 to REQ-UI-314 and REQ-UI-460.

## ui:panel.asset_browser — Asset browser

Lists the assets of the active document (`Document::assets`) and of the other documents of the open
project, as thumbnails in a grid. It is the entry point for placing an asset into a scene and for
asset-level file operations (rename, duplicate, delete).

### Layout (px)

```
+-- Asset browser ----------------------------------------- [filter ______] [grid|list] [+] --+  24
| Project: Forest (3 docs)                                              Sort: Name v           |  20
+---------------------------------------------------------------------------------------------+
| +--------+ +--------+ +--------+ +--------+                                                 |
| | 64x64  | | 64x64  | | 64x64  | | 64x64  |    cell 80 x 96: thumbnail 64 x 64 at (8, 4)    |
| | thumb  | | thumb  | | thumb  | | thumb  |    label 16 px tall at y = 72, 8 px gap         |
| +--------+ +--------+ +--------+ +--------+                                                 |
| oak_tree   pine_tall   rock_a     fern                                                       |
|                                                                                             |
| 4 assets · 1 selected                                                                   20  |
+---------------------------------------------------------------------------------------------+
```

- Grid cell: 80 × 96 px, 8 px horizontal and vertical gap. Columns = `floor((panel_w - 8) / 88)`, minimum 1.
- Thumbnail: 64 × 64 px, nearest-sampled from the derived render cache (`qry:render.inspect_pixel` is not used
  for thumbnails; the thumbnail is the canonical render of the asset's default view, requested through
  `qry:render.cache_status`). Missing thumbnail shows a checker pattern of 8 px squares in DS neutral tones.
- List mode: one row of 20 px per asset: icon 16 px, name, document name right-aligned, kind tag.

### Window sizes

The panel sits in four workspaces, one row group for each. The panel body is the group rectangle below its 24 px tab strip.
The list area is the body less the 24 px panel header, the 20 px project line and the 20 px footer. Grid rows are 104 px apart
(96 px cell plus the 8 px gap) and columns are 88 px apart (`floor((panel_w - 8) / 88)`, minimum 1).

| Workspace | Window | Group rectangle (x, y, w, h) | Body and panel behaviour |
|---|---|---|---|
| `ui:ws.asset_management` (`workspaces/asset-management.md`, group "Left top") | 1920×1080 | 40, 56, 380, 640 | Body 616. List area 552: 5 rows of 4 columns. |
| | 1366×768 | 40, 56, 380, 563 | Body 539. List area 475: 4 rows of 4 columns. |
| | 1024×640 | 64, 56, 200, 560 | Body 536. List area 472: 4 rows of 2 columns. The group is not a rail. |
| `ui:ws.export_compilation` (`workspaces/export-compilation.md`, group "Left", tabs `document_hierarchy`, `asset_browser`) | 1920×1080 | 40, 56, 300, 1000 | Body 976. List area 912: 8 rows of 3 columns. |
| | 1366×768 | 40, 56, 300, 688 | Body 664. List area 600: 5 rows of 3 columns. |
| | 1024×640 | 40, 56, 200, 560 | Body 536. List area 472: 4 rows of 2 columns. |
| `ui:ws.material_lighting` (`workspaces/material-lighting.md`, group "Left bottom", tabs `asset_browser`, `palettes`) and `ui:ws.scene_composition` (`workspaces/scene-composition.md`, group "Left bottom", tabs `asset_browser`, `tilesets`, `biomes`) | 1920×1080 | 40, 521, 300, 535 | Body 511. List area 447: 4 rows of 3 columns. |
| | 1366×768 | 40, 521, 300, 223 | Body 199. List area 135: 1 row of 3 columns; the list scrolls. |
| | 1024×640 | rail 40, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high: body 536, list area 472: 4 rows of 2 columns. |

### Data source

- `qry:asset.list` for the open documents of the project; the panel groups the result by document in
  document tab order.
- `qry:asset.get` when a tooltip opens, for the asset's summary (node count, component kinds).
- `qry:render.cache_status` for thumbnail readiness.

### Controls

| Control | Action | Command |
|---|---|---|
| `+` button | New asset in the active document | `cmd:asset.create` |
| Context > Rename, or F2 | Rename inline (commit on Enter) | `cmd:asset.rename` |
| Context > Duplicate | Copy with a fresh authored id set | `cmd:asset.duplicate` |
| Context > Delete | Delete after the reference dry run | `cmd:asset.delete` |
| Drag onto a scene (scene hierarchy or viewport) | Place an instance in the target scene (rule below) | `cmd:scene.object_add` `{ project, document, scene, object: SceneObjectValue }` with `scene` = the target scene; the hierarchy drop also moves the object to the drop index (`cmd:scene.object_move`, `scene-hierarchy.md`) |
| Context > Mount generator instance… | Opens a picker of the document's generator instances (the rows of the Generator instances group of `document-hierarchy.md`) and mounts the chosen one at the root node of the selected asset | `cmd:generator.instance_mount` `{ document, instance, asset, node }` with `asset` the selected asset and `node` its `root` (read through `qry:asset.get`) |
| Filter field | Local filter, no command | `local:` |
| Grid / List toggle | View state | `local:` |

Delete rule: the panel first sends `cmd:asset.delete` as a dry run. The result lists referrers
(DATA policy `Reject`, ADR-0205, and ENV scene placements). If any referrer exists, the confirmation
dialog lists them and the delete command is not sent; the user removes the referrers or cancels.
With no referrers, one confirmation dialog states "Delete asset NAME?" and the delete is one history entry.

### Selection

- Assets are `SelectionTarget::Asset(Id<Asset>)` items of `selection.items` (`frontend/interactions/selection-commands.md` §1). The
  panel reads the set through `qry:selection.get`; the footer says "1 selected".
- A click is `cmd:selection.set` with mode `Replace`, Ctrl-click is mode `Toggle`, Shift-click is mode `Range { to }` over the
  display order (`common.md` §5 rule 2).
- Right-click on an asset outside the selection replaces the selection with that asset (`common.md` §6). The Rename, Delete,
  Duplicate and Mount rules act on `selection.items` of kind `Asset`.

Virtualization: a project can hold more than 200 assets. The grid builds only the cells inside one `ListWindow` per axis (`common.md` §9.2): rows `[scroll_row - 8, scroll_row + visible_rows + 8)` with `OVERSCAN_ROWS` 8, and columns `[first_col - 4, last_col + 4)` with `OVERSCAN_COLUMNS` 4, so at most `(visible_rows + 16) × (visible_columns + 8)` cells are built per frame. List mode uses the row window only, with 20 px rows. The listing is limited to 65 536 assets (`common.md` §9.3); beyond that the panel shows "Showing the first N. Refine the filter." in its error region.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty, no document | "No open document. Create one with File > New." |
| Empty, document without assets | "This document has no assets. Create one with + or drop a sprite here." |
| Filtered out | "No asset matches the filter. Clear the filter to see all assets." |
| Loading | "Loading..." as a grid skeleton of 8 cells, shown after 150 ms (`common.md` §2) |
| Partial | A document whose assets could not be listed is a group with the line `asset.<code> — message` and a Retry button; the other groups list normally |
| Stale | The list shows the previous epoch's assets until `qry:asset.list` answers; the rows then refresh in place |
| Thumbnail pending | Checker cell with the text "rendering" in its accessible name |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| `+` and New asset | "Open a document first." |
| Rename | "Select exactly one asset." |
| Duplicate | "Select at least one asset." |
| Delete | "Select at least one asset." (once the dry run lists referrers: "N references block this delete.") |
| Mount generator instance… | "Select exactly one asset." (or "This document has no generator instance.") |
| Drag onto a scene | "Open a scene to place into." |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| New asset | `cmd:asset.create` | a document is active |
| Rename | `cmd:asset.rename` | exactly one asset selected |
| Duplicate | `cmd:asset.duplicate` | at least one selected |
| Delete | `cmd:asset.delete` | at least one selected and the dry run lists no referrers |
| Mount generator instance… | `cmd:generator.instance_mount` | exactly one asset selected and the document has at least one generator instance |
| Reset columns, Reset panel | local | always |

Sort (DEF-UI-R1-317): the header control "Sort: Name" chooses the panel's sort key from `Name`, `Kind` and `Document order`.
It is view state in `PanelLocalState::sort_key` (no command). Display order is (document tab index, sort key, id), so
`Name` is the default and matches AC-UI-311.1.

Target scene of a drop (DEF-UI-R1-317): a drop on the scene hierarchy or the viewport places the asset in the scene the
target belongs to. If the drop target is a scene-less area, the scene is `UiState.active_scene` of the document (set by the
last focus of a scene hierarchy or viewport in that document; default: the lowest scene id). If the document has no scene,
the drop is refused with the message "Create a scene first (File > New Scene)" and no command is sent.

### Keyboard

Shared keys of `common.md` §7. In grid mode Left and Right move one cell, Up and Down move one row;
Home and End go to the first and last asset; Space toggles selection of the focused cell.

Keymap context: the keys and chords of this panel are default bindings of commands in the keymap context `Panel:ui:panel.asset_browser` (ADR-1515): F2 is Rename, and the arrow, Home, End and Space keys move or toggle focus. Users rebind them with `cmd:prefs.keymap_bind`; the conflict domain is this panel context. The four workspaces that place the panel bind none of these chords in `Workspace:<id>`. F2 and the arrow keys are not browser-reserved, so the browser profile binds the same chords and no reserved chord (Ctrl+W, Ctrl+T, Ctrl+N, Ctrl+Tab, F5, Ctrl+L, Ctrl+Shift+N) is used.

### Accessibility

Grid: role `listbox` with `aria-multiselectable`; each cell is `option` named by the asset name and
its document. Thumbnails are decorative (`aria-hidden`); the name carries the meaning. The grid's name is "Assets, <N> assets in <M> documents".

- Selection: a click, Ctrl-click or Shift-click announces once "<N> selected" (the footer count), not per arrow step; moving focus with the arrow keys announces the focused cell's name only.
- Non-colour cues: the selected cell carries the selection state (`selected = true`) and the footer text "N selected"; a pending thumbnail carries the checker and the text "rendering"; a drop refusal is text in the error region.
- Reduced motion: scrolling to a focused cell and the grid skeleton are shown without easing; the skeleton has no animation.

### Native and browser

Identical. Drag from the asset browser to the viewport uses the in-application drag; no OS file drag
exists in either build.

### REQ-UI-310 — Asset grid layout
- **Statement:** The asset browser lays assets in a grid of 80 × 96 px cells with an 8 px gap and a column count of `floor((panel_w - 8) / 88)`, minimum 1.
- **Priority:** must

#### AC-UI-310.1 — Column count
- **Criterion:** For panel widths 180, 360, 720 px, the grid has 1, 4, 8 columns (`floor((180 - 8) / 88)` = 1, `floor((360 - 8) / 88)` = 4, `floor((720 - 8) / 88)` = 8) with cell origins at x = 8 + k × 88, exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.asset_browser"), panel_widths_px([180, 360, 720])].
golden := stored_golden_image(criterion("AC-UI-310.1")).
tolerance := exact.
expect := [column_count(180) == 1, column_count(360) == 4, column_count(720) == 8, array.all(grid_cells, C => cell_x(C) == 8 + column(C) * 88)].
```

#### AC-UI-310.2 — Cell size
- **Criterion:** Every grid cell is 80 × 96 px and every thumbnail is 64 × 64 px at scale 1.0.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.asset_browser"), scale_factor(1.0)].
golden := stored_golden_image(criterion("AC-UI-310.2")).
tolerance := exact.
expect := [array.all(grid_cells, C => cell_size_px(C) == size(80, 96)), array.all(grid_cells, C => thumbnail_size_px(C) == size(64, 64))].
```

### REQ-UI-311 — Asset listing from queries
- **Statement:** The asset browser lists exactly the assets returned by `qry:asset.list` for the open documents, grouped by document in tab order and sorted by name then id.
- **Priority:** must

#### AC-UI-311.1 — Order and grouping
- **Criterion:** For a project of 3 documents and 200 assets, the displayed order equals the sorted-by-(document tab index, name, id) order with zero differences.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(P, ui.project_listing, holds(ui.document_count(P) == 3 and ui.asset_count(P) == 200) => holds(ui.displayed_order(P) == array.sort(ui.assets(P), ui.before_tab_name_id))).
evidence := universal.
```

### REQ-UI-312 — Asset file operations go through commands with reference checks
- **Statement:** Rename, duplicate and delete send only `cmd:asset.rename`, `cmd:asset.duplicate` and `cmd:asset.delete`, and delete sends the dry run first and sends the real command only when no referrer exists.
- **Priority:** must

#### AC-UI-312.1 — Delete blocked by referrer
- **Criterion:** Deleting an asset placed in a scene sends one dry run, displays the referrer list, and sends zero real delete envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_placed_in_scene()].
do := [press(delete())].
expect := [dry_run_envelopes == 1, referrer_list_shown == true, real_delete_envelopes == 0].
```

#### AC-UI-312.2 — Delete undo
- **Criterion:** After an unreferenced delete, one undo restores the asset with its id, and the undo count increases by exactly one.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [asset_unreferenced(), undo_count_recorded()].
do := [delete_asset(), undo()].
expect := [undo_count_after_delete == undo_count_before + 1, asset_after_undo == asset_before_delete, asset_id_after_undo == asset_id_before_delete].
```

### REQ-UI-313 — Drag to place
- **Statement:** Dropping an asset on a scene target sends one `cmd:scene.object_add` with the asset id, and dropping elsewhere sends nothing.
- **Priority:** must

#### AC-UI-313.1 — Single placement envelope
- **Criterion:** A drop on the scene hierarchy sends exactly one envelope of kind `scene.object_add`; drops on the asset browser itself and on the title bar send zero envelopes.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_selected(), scene_hierarchy_target(), asset_browser_target(), title_bar_target()].
do := [drop(scene_hierarchy_target()), drop(asset_browser_target()), drop(title_bar_target())].
expect := [object_add_envelopes_on_hierarchy_drop == 1, envelopes_on_asset_browser_drop == 0, envelopes_on_title_bar_drop == 0].
```

### REQ-UI-460 — Mount control of the asset browser
- **Statement:** The asset browser mounts a generator instance at the root node of the selected asset only by one `cmd:generator.instance_mount`, and shows the command's refusal (`err:generator.already_mounted`, `err:generator.mount_point_invalid`) in its error line without changing state.
- **Priority:** must

#### AC-UI-460.1 — One mount envelope
- **Criterion:** With one asset selected and instance `i1` chosen in the picker, exactly one envelope of kind `generator.instance_mount` is sent, with `asset` the selected id and `node` the asset's `root`; with zero or two assets selected the entry is disabled and zero envelopes are sent.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [one_asset_selected(), instance("i1")].
do := [activate(mount_entry()), select_no_assets(), activate(mount_entry()), select_two_assets(), activate(mount_entry())].
expect := [mount_envelopes == 1, mount_asset == selected_asset, mount_node == root_of(selected_asset), entry_enabled_for_zero_or_two_assets == false, envelopes_for_zero_or_two_assets == 0].
```

#### AC-UI-460.2 — Refusal is shown
- **Criterion:** When the owner returns `err:generator.already_mounted` for the chosen instance, the error line shows that code and the instance and asset ids of its details, and the next `qry:asset.get` result is equal to the one before the command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [owner_refuses_mount_with(Err("generator.already_mounted"), instance("i1"), asset("a1"))].
do := [activate(mount_entry()), query_asset_get()].
expect := [error_line_code == "generator.already_mounted", error_line_ids == [instance("i1"), asset("a1")], asset_get_after == asset_get_before].
```

### REQ-UI-314 — Keyboard and selection
- **Statement:** The grid moves focus by one cell per arrow key and selection follows the rules of §Selection.
- **Priority:** must

#### AC-UI-314.1 — Arrow navigation
- **Criterion:** In a 4-column grid, Right from the last column of a row moves focus to the first cell of the next row, and Down from the top row moves focus down by exactly 4 cells, with zero exceptions over 100 presses.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_grid(columns(4))].
do := [repeat(100, focus_on_last_column_of_row(), key("Right")), repeat(100, focus_on_top_row(), key("Down"))].
expect := [focus_after_right == first_cell_of_next_row, focus_moves_after_down == 4, exceptions == 0].
```

### REQ-UI-1246 — Asset browser states, sizes and keymap context
- **Statement:** The asset browser shows the exact texts of its States table, its group rectangle in each of its four workspaces at each window size is the Window sizes table, and its keys are bindings in the keymap context `Panel:ui:panel.asset_browser`.
- **Priority:** must

#### AC-UI-1246.1 — States, sizes and context
- **Criterion:** The states empty-no-document, empty-no-assets, filtered-out and loading render the exact texts of the States table (string equality, 4 of 4); the group rectangles at 1920x1080 are 40,56,380,640 (`ui:ws.asset_management`), 40,56,300,1000 (`ui:ws.export_compilation`) and 40,521,300,535 (`ui:ws.material_lighting` and `ui:ws.scene_composition`), at tolerance 0; the visible grid rows, in the order asset management, export compilation, material lighting and scene composition, are 5, 8, 4 and 4 at 1920x1080 and 4, 5, 1 and 1 at 1366x768; the keys F2, Left, Right, Up, Down, Home, End and Space are bound in `Panel:ui:panel.asset_browser` and none is bound to a browser-reserved chord.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.asset_browser"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_document", "no_assets", "filtered_out", "loading"]), read_group_rects(["ui:ws.asset_management", "ui:ws.export_compilation", "ui:ws.material_lighting", "ui:ws.scene_composition"]), read_grid_rows(), read_keymap_context(["F2", "Left", "Right", "Up", "Down", "Home", "End", "Space"])].
expect := [state_texts == table_texts, group_rects_1920 == [[40, 56, 380, 640], [40, 56, 300, 1000], [40, 521, 300, 535], [40, 521, 300, 535]], grid_rows_1920 == [5, 8, 4, 4], grid_rows_1366 == [4, 5, 1, 1], keymap_context == "Panel:ui:panel.asset_browser", reserved_chords_bound == 0].
```

### TEST-UI-1246 — Asset browser states, sizes and keymap context
- **Verifies:** AC-UI-1246.1
- **Method:** ui-interaction

### TEST-UI-310 — Grid layout golden
- **Verifies:** AC-UI-310.1, AC-UI-310.2
- **Method:** golden-image

### TEST-UI-311 — Asset order
- **Verifies:** AC-UI-311.1
- **Method:** unit

### TEST-UI-312 — Delete with referrers
- **Verifies:** AC-UI-312.1, AC-UI-312.2
- **Method:** integration

### TEST-UI-313 — Drag placement
- **Verifies:** AC-UI-313.1
- **Method:** ui-interaction

### TEST-UI-460 — Mount control
- **Verifies:** AC-UI-460.1, AC-UI-460.2
- **Method:** ui-interaction

### TEST-UI-314 — Grid keyboard
- **Verifies:** AC-UI-314.1
- **Method:** ui-interaction

## 6. Data types

### type:AssetCell

- **Owner:** UI

```rust
pub struct AssetCell {
    pub asset: Id<Asset>,           // DATA
    pub document: Id<Document>,     // DATA
    pub name: SmolStr,
    pub thumbnail: ThumbState,      // Ready(ContentHash) | Pending | Missing
    pub referrer_count: Option<u32>,// known after a dry run only
}

pub enum ThumbState { Ready(ContentHash), Pending, Missing }
```
