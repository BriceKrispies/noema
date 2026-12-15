# Dither tiles panel

Owner: UI (slice edit, WG-6849). Shared rules: `common.md`. Requirements: REQ-UI-2109. The domain data and commands are EDIT's and RAS's (`raster/dither-brush.md`). The rows below that define `ui:` identifiers are the panel and menu rows of this file; the shell registry rows are requested in `tools/eidovra-spec/requests-WG-6849-edit.md`.

## Dither tiles (`ui:panel.dither_tiles`)

Lists the built-in and custom dither tiles, edits a custom tile's rank grid, previews a tile across all levels and sets the active dither brush. A tile is a permutation of ranks; the editor paints ranks, never colours.

**Identity.**

| Id | Title | Default side | Requires document | Singleton | Directory |
|---|---|---|---|---|---|
| `ui:panel.dither_tiles` | Dither tiles | left | yes | no | `panels/` (edit) |

### Layout (px)

```
+-- Dither tiles -------------------------------- [+ new] [from selection] --+ 24
| [4x4] Bayer 4   [4x4] Checker   [8x8] Bayer 8   [4x4] My tile             | 52
+-----------------------------------------------------------------------------+
| Tile: My tile (4 x 4)   Name [ My tile ]  Width [4] Height [4]              | 24
|  rank grid (cell 24x24):                                                    | 96
|   [ 0 ][ 8 ][ 2 ][10 ]                                                      |
|   [12 ][ 4 ][14 ][ 6 ]                                                      |
|   [ 3 ][11 ][ 1 ][ 9 ]                                                      |
|   [15 ][ 7 ][13 ][ 5 ]                                                      |
| Level strip: [..][..][..][..][..][..][..][..][..]  17 steps                 | 24
| Anchor: Canvas v    [Use as brush]  [Delete]                                | 28
+-----------------------------------------------------------------------------+
```

Tile thumbnails are 40 by 40 px, nearest-neighbour; rank cells are 24 by 24 px with the rank as text; the level strip cells are 16 by 16 px (`cell` 1..=8 scaled to fit). List rows are 52 px (thumbnail and name).

**Text table: ui:panel.dither_tiles.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `no_document(Doc)` | `"Open a sprite to edit its dither tiles."` | `-` | `REQ-UI-2109` |
| 2 | `no_custom_tiles(Tiles)` | `"No custom tiles. Use + new or From selection."` | `-` | `REQ-UI-2109` |
| 3 | `loading(Tiles)` | `"Loading"` | `-` | `REQ-UI-2109` |
| 4 | `error(Tiles, Err)` | `"{code} - {message}"` | `-` | `REQ-UI-2109` |
| 5 | `no_selection(Sel)` | `"Select pixels to make a tile from them."` | `-` | `REQ-UI-2109` |
| 6 | `no_drawing_tool(Tool)` | `"Activate a drawing tool to use a tile as the brush."` | `-` | `REQ-UI-2109` |
| 7 | `built_in_tile(Tile)` | `"Built-in tiles are not editable. Duplicate to edit."` | `-` | `REQ-UI-2109` |
| 8 | `true` | `"{count} {count, plural, one {tile} other {tiles}}"` | `count (en-1)` | `REQ-UI-2109` |

Six states: ready (row 8), empty (rows 1 to 2), loading (row 3, shown after 150 ms), error (row 4, with Retry), disabled (rows 5 to 7), and the panel-specific states (no rows: the file shows no panel-specific message).

### Data source

- `qry:dither.tile_list` for the tiles.
- `qry:dither.tile_get` for the focused tile's ranks.
- `qry:dither.level_strip` for the preview strip.

### Controls

| Control | Command | Enabled when |
|---|---|---|
| + new | `cmd:dither.tile_create` `{ name, width, height, ranks }` with the Bayer ranks of the chosen size | Always |
| From selection | `cmd:dither.tile_from_image` `{ layer, frame, rect, name }` | A selection exists |
| Name, width, height, rank cell edits | `cmd:dither.tile_update` `{ tile, name, width, height, ranks }`; one envelope per edit | The focused tile is custom |
| Fill selection | `cmd:dither.fill_region` `{ tile, colour_a, colour_b, region }` (the selection as `region`; the other fields of its registry payload come from the active cel) | A selection exists and a tile is focused |
| Delete | `cmd:dither.tile_delete` `{ tile, replace_with }` after the inline replacement choice when the tile is in use | The focused tile is custom |
| Use as brush | `cmd:tool.set_settings` with the dither tile of the tool settings | A drawing tool is active |
| Anchor drop-down | `cmd:tool.set_settings` with the anchor | A drawing tool is active |

Numeric fields and drags follow `common.md` §4.3: one envelope on release, Escape cancels and sends nothing. Each control sends exactly one command.

### Selection

No selection is read except for From selection (`qry:selection.get`); the focused tile is panel-local; the panel writes no selection.

### States

| State | Text |
|---|---|
| No custom tiles | row 2 of the text table |
| Built-in tile focused | Rank grid shown read-only with the reason row 7 of the text table |
| Invalid ranks | The refusal line of `err:dither.invalid_ranks` inline; the tile is unchanged |
| Tile in use | The Delete choice offers a replacement and shows `err:dither.tile_in_use` if none is chosen |
| Loading, error | As `common.md` §2 and §8 |

### Context menu

| Entry | Command or action | Available when |
|---|---|---|
| Duplicate | `cmd:dither.tile_create` with the focused tile's ranks | Always |
| Rename | `cmd:dither.tile_update` | Custom tile |
| Delete | `cmd:dither.tile_delete` | Custom tile |
| Use as brush | `cmd:tool.set_settings` | A drawing tool is active |

### Keyboard

Keymap context: `Panel:dither_tiles` (ADR-1515); a chord bound in it shadows no `Global` or `Canvas` chord of the drawing workspace (REQ-UI-2207).

Shared keys: `common.md` §7. Keys of this panel (default bindings, conflict domain: this panel):

| Key | Action |
|---|---|
| Arrow keys on the rank grid | Move between cells |
| Enter | Edit the rank of the focused cell |
| Swap (S then arrow) | Swap the ranks of two cells (sends one update on commit) |
| Delete | Delete the focused tile |
| Escape | Cancel an edit |

### Accessibility

The tile list is a `listbox` named "Dither tiles"; the rank grid is a `grid` whose cells announce their rank and position; the level strip is a decorative image with the text alternative "Dither levels preview". Every control has an accessible name equal to its visible label; the focus ring is the `focus_ring` token drawn outside the bounds; no state is shown by colour alone.

### Window sizes

The panel works from `PANEL_MIN_W` 180 by `PANEL_MIN_H` 120 px at UI scale 100 percent; below 240 px width the label column shrinks to 80 px and values move under their labels. At UI scale 75 to 200 percent minimum sizes scale and the 24 px touch targets do not.

### Native and browser

Identical. The browser profile binds no chord that the browser reserves.

### REQ-UI-2109 — Rank edits keep a permutation
- **Statement:** Every edit of the rank grid sends one `cmd:dither.tile_update` whose ranks are a permutation of `0..w*h`; an edit that would break it is blocked in the editor with the inline reason and sends nothing.
- **Priority:** must

#### AC-UI-2109.1 — Swap
- **Criterion:** Swapping the ranks of cells (0,0) and (1,0) of a 4 by 4 custom tile sends one `cmd:dither.tile_update` with ranks equal to the old ranks with entries 0 and 1 exchanged; typing rank 3 into a cell that already holds 3 elsewhere sends none and shows the inline reason.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [fixture_project("custom-dither-tile"), panel("ui:panel.dither_tiles")].
do := [swap_cells((0, 0), (1, 0)), type_rank((2, 0), 3)].
expect := [commands_sent == ["cmd:dither.tile_update"], ranks_are_permutation == true, inline_reason_visible == true].
```


## Menu rows

| Id | Label | Command | Chord | Predicate | Check | Description |
|---|---|---|---|---|---|---|
| `ui:menu.edit.dither_tile_from_selection` | Dither tile from selection | `cmd:dither.tile_from_image` | — | `sprite_active` | — | Creates a custom dither tile from the selected pixels of the active cel. |

## Tests

### TEST-UI-2109 — Rank edits keep a permutation
- **Verifies:** AC-UI-2109.1
- **Method:** ui-interaction

