# Asset catalog

Owner: UI (added by the scene slice, request CR-UI-scene-1). Shared rules: `common.md`. Requirements: REQ-UI-1464 to REQ-UI-1465. Window arrangement: `workspaces/asset-management.md`.

## ui:panel.scene_asset_catalog — Asset catalog

The project-wide asset library view: search across all documents, folders, tags, collections, thumbnails in grid or list, asset variants and templates, an inspector with usage and history, and drag to place. It extends the asset browser (`asset-browser.md`) with the catalog of `persistence/asset-catalog.md`; the asset browser remains the per-document view.

Registry: the row is in `application-shell/panel-registry.md` §1 (WG-6849 integration).

### Layout (px)

```
+-- Catalog: Forest (3 docs, 214 assets) ---------- [search ____________] [grid|list] [+] 24
| Folders          | +------+ +------+ +------+ +------+                                |
| v All            | |thumb | |thumb | |thumb | |thumb |   cell 96 x 112               |
|   v props        | +------+ +------+ +------+ +------+                                |
|     rocks        | oak_tree  oak_dead  pine    rock_a                                |
|   trees          |  [variant] [template]                                              |
| Tags: nature (41)| Collections: Level 1 (12)                                          |
+------------------+-----------------------------------------------------------------+
| Inspector: oak_tree  folder props/trees  tags nature, tree  used in 6 scenes  [history]|
+----------------------------------------------------------------------------------------+
```

- Folder tree width 120 px (resizable 90 to 200); grid cell 96 × 112 px (thumbnail 80 × 80 at (8, 4), label 16 px, badges 16 px), 8 px gap. List mode rows are 20 px with columns name, kind, folder, tags, uses.
- The inspector strip is 48 px high and expands to 160 px.
- Thumbnails come from the derived thumbnail cache (`catalog.thumbnail`); a pending thumbnail shows the 8 px checker pattern of the asset browser.

Metrics: `PANEL_HEADER_H` 24, `ROW_H` 20, `PROP_ROW_H` 24, `FIELD_H` 24, `LABEL_W` 120, `INDENT_W` 14, `HIT_MIN` 22 (`common.md` §9.1). Colours and type come from the DS tokens of `design-system/tokens.md` and `color.md`: surfaces `panel` and `surface_alt`, text `text` and `text_muted`, the single `accent` only for the selection bar and the focus ring (`egui-mapping.md` §4), status `error`, `warning`, `success`, `info` always with a text or shape cue.

### Window sizes

Workspace `ui:ws.asset_management` (`workspaces/asset-management.md` §2): the group "Left bottom" with the tabs `scene_asset_catalog` and `scene_external_changes`. The panel body is the group rectangle below its 24 px tab strip.

| Window | Group rectangle (x, y, w, h) | Panel behaviour |
|---|---|---|
| 1920×1080 | 40, 701, 380, 355 | Body 331 px high. Folder tree, grid and inspector strip (48 px) all shown; the grid shows 2 columns. |
| 1366×768 | 40, 624, 380, 120 | Body 96 px high. The inspector strip is hidden and its Show history entry stays in the context menu; the grid scrolls vertically with 2 columns. |
| 1024×640 | rail 40, 56, 24, 560 | The rail opens the panel as an overlay 200 wide and 560 high. The folder tree collapses to a drop-down above the grid; the grid shows 1 column. |

### Data source

- `qry:catalog.search` (text, folders, tags, collections, kinds; paged).
- `qry:catalog.folders`, `qry:catalog.tags`, `qry:catalog.get` for the inspector.
- `qry:catalog.thumbnail` for thumbnails and `qry:catalog.variants` for the variant badge.
- `qry:dep.graph` for the "used in" count (lazily, for the selected asset).

The panel has no other data path (`common.md` §4); it holds no document state.

### Controls

| Control | Action | Command |
|---|---|---|
| Search field | Local text; the query is sent after 200 ms idle | `qry:catalog.search` |
| Folder tree click, tag chip, collection chip | Filter (panel state) | `qry:catalog.search` |
| Set folder, tags, collections, description, keep, template (inspector) | Edit the catalog facts of the selection | `cmd:catalog.info_set` |
| Create variant | Create a variant lineage of the selected asset | `cmd:catalog.variant_create` |
| Instantiate template | Create a new asset from a template | `cmd:catalog.template_instantiate` |
| Drag onto a scene | Place an instance | `cmd:scene.object_add` |
| Rename, Duplicate, Delete (context) | Asset operations with the delete dry run of the asset browser | `cmd:asset.rename`, `cmd:asset.duplicate`, `cmd:asset.delete` |
| Bulk bar: Tag, Move, Delete unused… | Open the Plan view of `ui:panel.dependencies` | `qry:project.batch_plan` via `ui:control.dependencies.plan` |

Numeric and text fields follow `common.md` §4.3 (draft, validate, commit on Enter or blur, Escape reverts). A control whose command would be refused is disabled with its reason as tooltip; the owner's refusal is still shown if it arrives.

### Selection

Assets are `SelectionTarget::Asset` items (`selection-commands.md` §1); click, Ctrl-click and Shift-click follow `common.md` §5. The inspector shows the first selected asset; the bulk bar acts on all selected.

Virtualization: the grid can exceed 200 cells (a project with 214 assets does). It renders the cells inside one `ListWindow` per axis (`common.md` §9.2): rows `[scroll_row - 8, scroll_row + visible_rows + 8)` and columns `[first_col - 4, last_col + 4)` with `OVERSCAN_ROWS` 8 and `OVERSCAN_COLUMNS` 4, so at most `(visible_rows + 16) × (visible_columns + 8)` cells are built per frame. The list in list mode uses the row window only, with 8 rows of overscan. The result is paged by `qry:catalog.search`; a result larger than the 65 536-row limit of `common.md` §9.3 shows the Partial state text of the table above.

### States

| State | Text and the action that fixes it |
|---|---|
| Empty: no project | "No open project. Open a project to list its assets." |
| Empty: no results | "No asset matches the search. Clear the search or remove a filter chip." |
| Empty: catalog | "This project has no assets yet. Create one with New asset in the context menu." |
| Loading | "Loading..." in the grid area, shown after 150 ms (`common.md` §2) |
| Partial | "Showing the first N. Refine the search." where N is the number of rows shown (`common.md` §9.3) |
| Stale | Not applicable: every grid row is read from `qry:catalog.search` at the current epoch. The inspector's used-in count reads "counting..." until `qry:dep.graph` answers, then shows the count |
| Thumbnails pending | Checker cell with the text "rendering" in its accessible name |
| Error | `<code> — <message>` (`common.md` §8), with a Retry button that re-sends the failed query |

Disabled controls show their reason as a tooltip and as the accessible description (`common.md` §11):

| Control | Reason text |
|---|---|
| Create variant | "Select one asset to create a variant." |
| New from template | "Select one template asset to instantiate it." |
| Set tags… and the bulk bar | "Select at least one asset." |
| Show history | "Select one asset to show its history." |
| New asset | "Open a document first." |
| Drag onto a scene | "Open a scene to place into." |
| Tag, Move, Delete unused… | "Select at least one asset." |

### Context menu

| Entry | Command | Enabled when |
|---|---|---|
| New asset | `cmd:asset.create` | a document is active |
| Create variant | `cmd:catalog.variant_create` | one asset selected |
| New from template | `cmd:catalog.template_instantiate` | one template asset selected |
| Set tags… | `cmd:catalog.info_set` | at least one asset selected |
| Rename, Duplicate, Delete | `cmd:asset.rename`, `cmd:asset.duplicate`, `cmd:asset.delete` | as the asset browser |
| Show history | `qry:revision.asset_history` | one asset selected |

### Keyboard and focus

Shared keys of `common.md` §7 apply. Ctrl+F focuses search; arrow keys move one cell; Enter places the focused asset in the active scene; F2 renames; Ctrl+T opens tag editing; Escape clears the search.

Keymap context: the chords above are default bindings of commands in the keymap context `Panel:ui:panel.scene_asset_catalog` (ADR-1515); users rebind them with `cmd:prefs.keymap_bind`, and the conflict domain is this panel context. Ctrl+F is not reserved by a browser. Ctrl+T is reserved by the browser, so the browser profile binds tag editing to Ctrl+Alt+T instead and binds nothing to Ctrl+T. No chord of this panel uses Ctrl+W, Ctrl+N, Ctrl+Tab, F5, Ctrl+L or Ctrl+Shift+N.

### Accessibility

The folder tree is a `tree`; the grid is a `listbox` with `aria-multiselectable`; each cell is an option named "<name>, <kind>, <folder>, <variant or template>". Chips are toggle buttons. The grid's name is "Asset catalog, <N> assets" where N is the number of rows returned.

- Selection: moving the selection announces once "Selected <name>, <kind>, <folder>". Arrow keys inside one selection change are not announced per cell step; a thumbnail completing is not announced.
- Non-colour cues: the selected cell carries the 4 px accent selection bar and `selected = true`; a pending thumbnail carries the checker and the text "rendering"; variant and template badges are text labels; the status items carry text, not only colour.
- Reduced motion: the inspector's expansion from 48 to 160 px, grid scrolling to a cell and the thumbnail swap are instant; no easing is used.

### Native and browser

Identical. No OS file dialog is opened by this panel except where a row says so; those use `eff:PickFile` and are unavailable only where the platform lacks the capability (`platforms/` capability table), in which case the control is disabled with that reason.

### REQ-UI-1464 — Catalog operations are commands
- **Statement:** Catalog edits, variant and template creation and asset operations send only the named commands; search and filters send only `qry:catalog.search`; the bulk bar sends no document command itself.
- **Priority:** must

#### AC-UI-1464.1 — Search is a query
- **Criterion:** Typing a search sends zero commands and one `catalog.search` query after 200 ms idle; the grid shows exactly the returned entities in the returned order.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [project_with_assets(200)].
do := [type_in(search(), "oak"), wait_ms(250)].
expect := [commands_sent == 0, queries_sent == ["catalog.search"], displayed_order == result_order].
```

#### AC-UI-1464.2 — Facts edit
- **Criterion:** Setting 2 tags on 3 selected assets sends one `catalog.info_set` envelope per asset inside one group; undo restores all three.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [assets_selected(3)].
do := [set_tags(["nature", "tree"]), undo()].
expect := [envelopes == 3, same_group == true, tags_after_undo == tags_before].
```

#### AC-UI-1464.3 — Bulk bar opens the plan
- **Criterion:** Tag, Move and Delete unused open `ui:control.dependencies.plan` with the operation filled in and send no document command.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [assets_selected(3)].
do := [press(bulk_tag()), cancel(), press(bulk_delete_unused()), cancel()].
expect := [plan_views_opened == 2, commands_sent == 0].
```

### REQ-UI-1465 — Catalog layout and thumbnails
- **Statement:** The catalog draws folder tree, grid cells, badges and inspector as the wireframe, with pending thumbnails shown as such.
- **Priority:** must

#### AC-UI-1465.1 — Layout golden
- **Criterion:** The panel with 12 assets, 2 variants and 1 template matches the stored golden image at the three reference sizes exactly.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.scene_asset_catalog"), project_with_assets(12), window_sizes(["1920x1080", "1366x768", "1024x640"])].
golden := stored_golden_image(criterion("AC-UI-1465.1")).
tolerance := exact.
```

#### AC-UI-1465.2 — Grid columns
- **Criterion:** Panel widths 300, 420 and 720 px give 2, 3 and 6 columns with cell origins at x = 8 + k × 104 after the 120 px tree.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.scene_asset_catalog")].
do := [set_widths([300, 420, 720])].
expect := [columns == [2, 3, 6]].
```

#### AC-UI-1465.3 — Pending thumbnails
- **Criterion:** A cell with a pending thumbnail shows the checker and the accessible text "rendering", and swaps to the image when `qry:catalog.thumbnail` reports Ready without moving other cells.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [asset_with_pending_thumbnail()].
do := [complete_thumbnail()].
expect := [checker_before == true, accessible_text_before == "rendering", image_after == true, other_cells_moved == 0].
```

### REQ-UI-1240 — Scene asset catalog states, sizes and keymap context
- **Statement:** The catalog shows the exact texts of its States table, its group rectangle at each of the three window sizes is the Window sizes table, and its chords are bindings in the keymap context `Panel:ui:panel.scene_asset_catalog`.
- **Priority:** must

#### AC-UI-1240.1 — States, sizes and context
- **Criterion:** The six states no_project, no_results, empty_catalog, loading, partial and error render the exact texts of the States table (string equality, 6 of 6); the disabled reasons "Open a document first." and "Open a scene to place into." render as tooltip text (2 of 2); the group rectangles at 1920x1080, 1366x768 and 1024x640 are 40,701,380,355, 40,624,380,120 and rail 40,56,24,560 with overlay 200 wide and 560 high, at tolerance 0; the chords Ctrl+F, Ctrl+T, Ctrl+Alt+T and the arrow keys are bound in `Panel:ui:panel.scene_asset_catalog` and no chord of the browser reserved list is bound in the browser profile.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [panel("ui:panel.scene_asset_catalog"), window_sizes(["1920x1080", "1366x768", "1024x640"])].
do := [render_states(["no_project", "no_results", "empty_catalog", "loading", "partial", "error"]), read_group_rects(), read_keymap_context(["Ctrl+F", "Ctrl+T", "Ctrl+Alt+T"])].
expect := [state_texts == table_texts, group_rects == [[40, 701, 380, 355], [40, 624, 380, 120], [40, 56, 24, 560]], overlay_1024 == [200, 560], keymap_context == "Panel:ui:panel.scene_asset_catalog", browser_reserved_bound == 0].
```

### TEST-UI-1240 — Scene asset catalog states, sizes and keymap context
- **Verifies:** AC-UI-1240.1
- **Method:** ui-interaction

### TEST-UI-1464 — Catalog operations are commands
- **Verifies:** AC-UI-1464.1, AC-UI-1464.2, AC-UI-1464.3
- **Method:** ui-interaction

### TEST-UI-1465 — Catalog layout and thumbnails
- **Verifies:** AC-UI-1465.1, AC-UI-1465.2, AC-UI-1465.3
- **Method:** ui-interaction
