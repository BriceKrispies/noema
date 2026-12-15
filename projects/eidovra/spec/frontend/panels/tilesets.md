# Tilesets

Owner: UI. Shared rules: `common.md`. Requirements: REQ-UI-415 to REQ-UI-419. The tileset model, tile references
and tilemap rules are ASE's (`editor/pixel-editor/tilemaps/`, ADR-0464). This file defines `ui:panel.tilesets`, the
tile picker and tileset manager that `tilesets.md` and `tilemap-edit.md` name.

## ui:panel.tilesets — Tilesets

Lists the tilesets of the active sprite, shows the selected tileset's tile grid as a picker (the tile under the
cursor is the drawing brush for the tile draw tool), and includes the tile editor (DrawPixels mode) for one tile.

### Layout (px)

```
+-- Tilesets: fox_sprite ----------------------------------------- [+] [dup] [del] [clean] --+ 24
| list (160 px)            | tileset "terrain" 16 × 16 px tiles · 9 cols · 64 tiles          |
| * terrain   64 tiles     | +---------------------------------------------------------+       |
|   props     12 tiles     | | tile grid: each cell = tile size × zoom 2 (32 px), gap 0 | 288   |
|                          | | selected tile: 2 px outline  · tile 0 = empty           |       |
|                          | +---------------------------------------------------------+       |
|                          | tile 5  · used in 14 cells · [edit tile]                        | 20
+--------------------------+-------------------------------------------------------------------+
```

- Tile picker zoom is 2 by default (32 px cells), range 1 to 8 (view state, `PanelLocalState::zoom_step` mapped to the
  zoom values 1 to 8). It changes with the header drop-down "Zoom", Ctrl+wheel over the picker, and the menu entries
  "Zoom in" and "Zoom out" (DEF-UI-R1-346); the drop-down is the control that the earlier draft lacked.
- Grid window: the picker is a two-axis grid and uses one `ListWindow` per axis (`common.md` §9.2). A tileset's tile count
  is limited by ASE (`err:tileset.limit_exceeded`, `editor/pixel-editor/tilemaps/tilesets.md`); the picker shows the tiles of
  its windows only and shows the limit error line when a tile creation is refused.
- Tile 0 is the empty tile (ADR-0464) and is marked with a checker and cannot be edited.

### Data source

- `qry:tileset.list`, `qry:tileset.get`, `qry:tileset.tile` (one tile's pixels for the tile editor and the picker
  thumbnails), tilemap reads for the use count (usage comes from the
  tilemap layers' cell data through `qry:tileset.get`).

### Controls

| Control | Command |
|---|---|
| `+` | `cmd:tileset.create` |
| `dup` | `cmd:tileset.create` with the copy of the tiles |
| `del` | `cmd:tileset.delete` (dry run lists the tilemaps that use it) |
| `clean` | `cmd:tileset.remove_unused` (dry run lists the tiles removed) |
| Name, tile size, grid fields | `cmd:tileset.set_properties` |
| Edit tile (DrawPixels mode) | `cmd:tileset.write_tile` `TilesetWriteTile { sprite, tileset, index, pixels, mode: DrawPixels, cell: None }` on release of a stroke, one envelope per stroke (DEF-UI-R1-345: this is the one path; see the next row) |
| Pick a tile (click) | view and brush selection only; no command |
| Tile editor pen and brush | The drawing tools compose the stroke in a draft `PixelBuffer` of the tile size, held by the tool session (not by this panel and not in `AppState`) while the pointer is down. Release sends the whole buffer with `cmd:tileset.write_tile`. `cmd:draw.stroke` is not used: it targets a cel raster (ADR-0450), and a tile is not a cel. Escape before release discards the draft and sends nothing |

Tile size is 1 to 256 px per side (ASE tileset rule). Changing the tile size of a tileset in use is refused by
the owner's error and shown.

### Selection

- The tileset row is `SelectionTarget::Tileset(Id<Tileset>)` and a tile of the picker is `SelectionTarget::Tile(TileCoord)`,
  both items of `selection.items` with the gestures of `common.md` §5 rule 2. A plain click on a tile replaces the whole set,
  so it also removes a selected tileset row, and a plain click on a tileset row removes the selected tiles.
- The tile brush (session, `tool.set_settings`) is not a selection: picking a tile sets the brush as well as the selection.

### States

| State | Text |
|---|---|
| No tilesets | "This sprite has no tilesets. Use + to create one." |
| Tileset with only the empty tile | "This tileset has no tiles yet. Use the tile editor to draw one." |
| Refused size change | Error line with the owner's code |
| Loading, error | As `common.md` §2, §8 |

### Context menu

On a tile: Edit tile, Set as brush, Copy, Paste, Clear (write empty). On a tileset: Rename, Duplicate, Delete,
Remove unused tiles.

### Keyboard

Picker: arrows move the tile focus; Enter sets the brush. Tile editor: the drawing tool shortcuts of the keymap.

### Accessibility

The picker is a `grid` of `gridcell` tiles named "Tile 5, used in 14 cells"; the empty tile is "Tile 0, empty".

### Native and browser

Identical.

### REQ-UI-415 — Tileset list and picker
- **Statement:** The list shows every tileset of `qry:tileset.list`, and the picker shows the selected tileset's tiles in a grid of `tile size × zoom` cells with tile 0 first.
- **Priority:** must

#### AC-UI-415.1 — Grid cell size
- **Criterion:** For a 16 × 16 tileset at zoom 2 the picker cells are 32 × 32 px and tile 0 is at the top-left, with zero differences in the golden render.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [panel("ui:panel.tilesets"), tileset_fixture(width(16), height(16)), zoom(2)].
golden := stored_golden_image(criterion("AC-UI-415.1")).
tolerance := exact.
expect := [array.all(picker_cells, C => cell_size_px(C) == size(32, 32)), tile_cell_position(0) == top_left()].
```

### REQ-UI-416 — Tile 0 is protected
- **Statement:** Tile 0 cannot be written by the tile editor, and any attempt sends nothing.
- **Priority:** must

#### AC-UI-416.1 — No write to tile 0
- **Criterion:** A stroke on tile 0 sends zero envelopes and shows "Tile 0 is the empty tile".
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tileset("terrain"), tile_editor_on(tile(0))].
do := [stroke_on(tile(0))].
expect := [envelopes_sent == 0, message == "Tile 0 is the empty tile"].
```

### REQ-UI-417 — One envelope per stroke
- **Statement:** A tile-editor stroke sends one `cmd:tileset.write_tile` on release.
- **Priority:** must

#### AC-UI-417.1 — Stroke count
- **Criterion:** A 40-sample stroke sends one envelope; a stroke cancelled with Escape sends none.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tile_editor_on(tile(5))].
do := [stroke(samples(40)), release(), stroke(samples(40)), cancel_with_escape()].
expect := [envelopes_after_40_sample_stroke == 1, envelopes_after_escape_cancel == 0].
```

### REQ-UI-418 — Delete and clean show referrers
- **Statement:** Delete and remove-unused each run a dry run and show the affected tilemaps or tiles before the real command.
- **Priority:** must

#### AC-UI-418.1 — Dry runs
- **Criterion:** Each delete and clean sends one dry-run envelope before any real envelope, verified over 10 runs.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tileset_in_use(), runs(10)].
do := [run_delete_or_clean_each_run(10)].
expect := [dry_run_envelopes_per_operation == 1, real_envelopes_before_own_dry_run == 0].
```

### REQ-UI-419 — Tile size range
- **Statement:** Tile size accepts 1 to 256 px per side and rejects other values without an envelope.
- **Priority:** must

#### AC-UI-419.1 — Boundaries
- **Criterion:** 0 and 257 send zero envelopes; 1 and 256 each send one `tileset.set_properties`.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [tileset("terrain")].
do := [enter_tile_size(0), enter_tile_size(257), enter_tile_size(1), enter_tile_size(256)].
expect := [envelopes_for_0 == 0, envelopes_for_257 == 0, envelopes_for_1 == 1, envelopes_for_256 == 1, envelope_for_1 == cmd:tileset.set_properties(tile_size(1)), envelope_for_256 == cmd:tileset.set_properties(tile_size(256))].
```

### TEST-UI-415 — Picker geometry
- **Verifies:** AC-UI-415.1
- **Method:** golden-image

### TEST-UI-416 — Tile 0
- **Verifies:** AC-UI-416.1
- **Method:** ui-interaction

### TEST-UI-417 — Stroke envelope
- **Verifies:** AC-UI-417.1
- **Method:** ui-interaction

### TEST-UI-418 — Dry runs
- **Verifies:** AC-UI-418.1
- **Method:** ui-interaction

### TEST-UI-419 — Tile size range
- **Verifies:** AC-UI-419.1
- **Method:** ui-interaction
