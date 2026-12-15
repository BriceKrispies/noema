# Reference board panel

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2114 and REQ-UI-2115. The domain data and commands are EDIT's and RAS's (`editor/non-destructive/pt-refboard.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Reference board (`ui:panel.reference_board`)

Shows one reference board: images placed freely, with their folders, tags and search. Any number of these panels can be open at once, docked or floating, each on its own board; a floating board can stay on top and be click-through. A board never changes a sprite or an export.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.reference_board` | Reference board | floating | no | no | `panels/` (edit) |

### Layout (px)

```
+-- Reference board: Hero poses ---------- [Add] [Arrange v] [search...] [pin] -+ 24
| Folders       |                                                             |
| v Poses  (4)  |      +--------+     +----------+                            |
|   Faces  (2)  |      | image  |     |  image   |    (board canvas,           |
|   Colours(3)  |      +--------+     +----------+     pan and zoom)           |
| Tags: hero    |                                                             |
+-----------------------------------------------------------------------------+
| 9 items, 3.2 MB                      Zoom 100%   Snap: Grid 8              | 20
+-----------------------------------------------------------------------------+
```

The folder column is 160 px wide with `ROW_H` 20 px rows; the board canvas fills the rest; the status line is `ROW_H` 20 px. A floating board window uses the shell's floating window sizes (`floating_default_w` and `floating_default_h` tokens, not restated). Image handles are 8 by 8 px with a 22 by 22 hit area. Zoom is 25 to 800 percent in the steps of the viewport; the default filter is nearest-neighbour so pixel references stay sharp.

**Text table: ui:panel.reference_board.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_boards(Project)` | `"No reference boards. Use New board."` | `-` | `REQ-UI-2114` |
| 2 | `board_empty(Board)` | `"Drop images here or use Add."` | `-` | `REQ-UI-2114` |
| 3 | `search_no_hits(Hits)` | `"No images match."` | `-` | `REQ-UI-2114` |
| 4 | `true` | `"{count} {count, plural, one {item} other {items}}"` | `count (en-1)` | `REQ-UI-2114` |

### Data source

- `qry:refboard.list` for the board menu.
- `qry:refboard.get` for the items, folders and tags of the shown board.
- `qry:refboard.search` for the search results.
- `qry:refboard.sample` for the eyedropper over the board.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| New board | `cmd:refboard.board_create` `{ name }` | Always |
| Add, drop, paste | `cmd:refboard.item_add` `{ board, name, bytes, position, folder }` (the host reads the file) | The board is below the item and byte limits |
| Drag, resize, rotate handles | `cmd:refboard.item_set` `{ items, position_delta or position, scale, angle }` on release | Items are unlocked |
| Opacity, visible, lock, flip, crop, filter, grayscale, tags, note (item inspector) | `cmd:refboard.item_set` with the field | An item is selected |
| Bring to front, Send to back | `cmd:refboard.item_reorder` `{ items, to }` | An item is selected |
| Delete | `cmd:refboard.item_remove` `{ items }` | Items are unlocked |
| Folder tree edits | `cmd:refboard.folder_set` `{ op }` | Always |
| Arrange menu | `cmd:refboard.items_arrange` `{ items, mode }` | Two or more items are selected |
| Replace image | `cmd:refboard.item_replace` `{ item, bytes }` | The item is unlocked |
| Use as reference layer | `cmd:refboard.item_to_layer` `{ item, document, sprite, placement, at, apply_crop }` | A sprite is active |
| Extract palette | `cmd:refboard.palette_extract` `{ item, max_colours, method, target, mode }` | An item is selected |
| Eyedropper (Alt+click on the board) | `qry:refboard.sample`, then `cmd:tool.set_settings` with the sampled colour | A sprite is active |
| Board settings (name, background, snap) | `cmd:refboard.board_set` `{ name, background, snap }` | Always |
| Delete board | `cmd:refboard.board_delete` `{ confirm_lose }` after the dry run shows the count | Always |
| Pan, zoom, pin, click-through | Session state of the panel; sends no command | Always |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

The selected items are panel-local (a board item is not a `SelectionTarget` kind); the panel writes no document selection. The eyedropper sets the foreground colour, not a selection.

### States

| State | Text |
|---|---|
| No boards | "No reference boards. Use New board." |
| Empty board | "Drop images here or use Add." |
| No search hits | "No images match." |
| Image refused | The refusal line of `err:refboard.undecodable` or `err:refboard.image_too_large` inline |
| Item locked | Handles hidden; layout fields disabled with the reason "Item is locked" |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Use as reference layer | `cmd:refboard.item_to_layer` | A sprite is active |
| Extract palette | `cmd:refboard.palette_extract` | Always |
| Bring to front | `cmd:refboard.item_reorder` | Not at the front |
| Send to back | `cmd:refboard.item_reorder` | Not at the back |
| Lock / unlock | `cmd:refboard.item_set` | Always |
| Replace image | `cmd:refboard.item_replace` | Unlocked |
| Remove | `cmd:refboard.item_remove` | Unlocked |

### Keyboard

Keymap context: `Panel:reference_board` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Arrow keys | Nudge the selected items by 1 board unit (Shift 8), one `cmd:refboard.item_set` per key release |
| Delete | Remove the selected items |
| Mod+A | Select all items on the board (panel-local) |
| 0 | Fit the board to the panel |
| Escape | Cancel a drag and send nothing |

### Accessibility

The canvas is an `application` region named "Reference board" with an item list for keyboard access (each item announces its name, size and lock state); the folder tree follows the tree view pattern. Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Native: files are dropped onto the panel and read by the host. Browser: files come from the file picker or paste; large images follow the host's size limits (`err:platform.file_too_large`).

### REQ-UI-2114 — Boards are shown many at once and never change a sprite
- **Statement:** Several board panels can be open together; panning, zooming, pinning and moving windows send no command; a layout edit sends one `cmd:refboard.item_set` on release.
- **Priority:** must

#### AC-UI-2114.1 — Drag and view state
- **Criterion:** Dragging an item 40 board units right sends one `cmd:refboard.item_set` with `position_delta` (40, 0) on release and none while dragging; panning and zooming the board 20 times sends 0 commands; the active sprite's hash is unchanged by all of it.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("two-boards"), panel("ui:panel.reference_board")].
do := [drag_item(1, (40, 0)), pan_zoom(20)].
expect := [commands_sent == ["cmd:refboard.item_set"], position_delta == (40, 0), envelopes_during_drag == 0, sprite_hash_unchanged == true].
```

### REQ-UI-2115 — Using a reference
- **Statement:** Use as reference layer, Extract palette and the eyedropper act through their commands and queries only.
- **Priority:** must

#### AC-UI-2115.1 — Reference layer
- **Criterion:** Use as reference layer sends one `cmd:refboard.item_to_layer`; the eyedropper over a board pixel sends 0 document commands and sets the foreground colour equal to `qry:refboard.sample`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("board-with-image"), sprite_active(), panel("ui:panel.reference_board")].
do := [context_menu(1, "Use as reference layer"), alt_click_board((10, 10))].
expect := [commands_sent == ["cmd:refboard.item_to_layer"], document_commands_for_eyedropper == 0, foreground_equals_sample == true].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.view.reference_boards` | Reference boards | `cmd:panel.open { panel: reference_board }` | — | `project_open` | — | Opens a reference board panel (submenu: one entry per board and New board). |

## Tests

### TEST-UI-2114 — Boards are shown many at once and never change a sprite
- **Verifies:** AC-UI-2114.1
- **Method:** ui-interaction

### TEST-UI-2115 — Using a reference
- **Verifies:** AC-UI-2115.1
- **Method:** ui-interaction

