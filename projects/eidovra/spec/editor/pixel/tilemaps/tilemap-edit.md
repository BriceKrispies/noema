# Tilemaps: cells, drawing tiles, resize and conversion of a layer

Owner: ASE (part C). Defines `cmd:tilemap.*`, `qry:tilemap.*`, the session tile edit mode and the conversion
`cmd:layer.convert_to_tilemap`. The types `Tilemap` and `TileCell` are in `structure/types.md` §8. Tilesets are in
`tilesets.md`.

Sources: the pixel editor Tilemap documentation (`https://www.pixel-editor.org/docs/tilemap/`): New Tilemap Layer (Space+N),
Layer > Convert To > Tilemap from a transparent layer using the active grid, the Draw Pixels and Draw Tiles modes (Space+Tab).
The documentation does not give the conversion algorithm or the resize behaviour; both are decided here (ADR-0464).

## 1. Model

### 1.1 Tilemap entity

- A tilemap is the cell grid of one tilemap cel: `width x height` cells in row-major order, each a `TileCell`.
- A tilemap cel is a cel of a tilemap layer whose `content` is `CelContent::Tilemap(id)` (`structure/cels.md` §1).
- The layer's tileset is the tileset named in `LayerKind::Tilemap { tileset }`. INV-ASE-404 requires every index of every cell to be in range.

### 1.2 Tile grid

A tilemap's grid is the tileset's tile size: cell `(cx, cy)` covers the cel bounds `[position.x + cx * tw, position.x + (cx+1) * tw) x [position.y + cy * th, ...)`.
The sprite grid (`structure/grid-guides.md`) is not a constraint on a tilemap after creation; it is used only by the conversion of §4.

### 1.3 Bounds

The bounds of a tilemap cel are `RasterRect { x: position.x, y: position.y, w: width * tile_width, h: height * tile_height }` (`cels.md` §2).

## 2. Session tile edit mode

`TileEditMode` is `DrawPixels` or `DrawTiles` (`tilesets.md` §4.1). Its session value is changed by `cmd:tilemap.set_edit_mode` (session, not undoable). The
tileset edit mode (`Manual`, `Auto`, `Stack`) is also session state and is an explicit field of each write (`tilesets.md` §4.2).

## 3. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.tilemap_dim_max` | `4096` | cells | `REQ-ASE-571` |
| `limit.tilemap_cells_max` | `16777216` | cells | `REQ-ASE-571` |
| `limit.set_cells_max` | `16777216` | cells | `REQ-ASE-572` |

### type:TilemapCommand — Payload enum of the `tilemap` namespace

- **Owner:** ASE

One variant per `cmd:tilemap.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TilemapCommand {
    Create { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, position: Position, width: u32, height: u32 },
    SetCells { document: Id<Document>, sprite: Id<Sprite>, tilemap: Id<Tilemap>, rect: CellRect, cells: Vector<TileCell> },
    Resize { document: Id<Document>, sprite: Id<Sprite>, tilemap: Id<Tilemap>, width: u32, height: u32 },
    SetEditMode { document: Id<Document>, mode: TileEditMode, tileset_mode: TilesetEditMode },
}
```

### cmd:tilemap.create — Create a tilemap cel

- **Satisfies:** REQ-ASE-570, REQ-ASE-571
- **Gating:** REQ-ASE-400, REQ-ASE-497, REQ-ASE-570, REQ-ASE-571
- **Effects:** none
- **Limits:** limit.tilemap_dim_max, limit.tilemap_cells_max
- **Generator:** gen.TilemapCreate
- **Payload:** `TilemapCreate { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, frame: Id<Frame>, position: Position, width: u32, height: u32 }`. The layer must be a tilemap layer. Cells are all `TileCell(0)`.
- **Result:** `TilemapReceipt` (§5) with one tilemap and one cel.
- **Errors:** err:sprite.not_found, err:layer.not_found, err:frame.not_found, err:tilemap.wrong_layer_kind, err:cel.exists, err:tilemap.invalid_size, err:layer.locked, err:cel.invalid_position, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry: removes the cel and the tilemap.
- **Surfaces:** UI: `ui:panel.timeline` empty cell of a tilemap layer (double-click); MCP `tilemap_create`; CLI `eidovra tilemap create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-ASE-570` |
| 4 | `\+ frame.exists(State, Document, Sprite, Frame)` | `err:frame.not_found` | `REQ-ASE-570` |
| 5 | `\+ layer.is_tilemap(State, Document, Sprite, Layer)` | `err:tilemap.wrong_layer_kind` | `REQ-ASE-570`, `REQ-ASE-412` |
| 6 | `cel.occupied(State, Document, Sprite, Layer, Frame)` | `err:cel.exists` | `AC-ASE-570.1` |
| 7 | `Width < 1 or Width > limit.tilemap_dim_max or Height < 1 or Height > limit.tilemap_dim_max or Width * Height > limit.tilemap_cells_max` | `err:tilemap.invalid_size` | `REQ-ASE-571` |
| 8 | `layer.is_locked(State, Document, Sprite, Layer)` | `err:layer.locked` | `REQ-ASE-416` |
| 9 | `\+ cel.position_free(State, Document, Sprite, Layer, Frame, Position)` | `err:cel.invalid_position` | `REQ-ASE-468` |
| 10 | `id.exhausted(State, Replica, 2)` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 11 | `true` | `ok(tilemap.created_state(State, Replica, Document, Sprite, Layer, Frame, Position, Width, Height), tilemap.created_receipt(State, Replica, Document, Sprite, Layer, Frame), [])` | `REQ-ASE-570`, `REQ-ASE-571` |

Row 10 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The command allocates two ids, the cel and the tilemap entity it owns.

The payload fields are the variables `Document`, `Sprite`, `Layer`, `Frame`, `Position`, `Width` and `Height`; `State` is the application state before the command and `Replica` the replica of the command envelope. The rows are tested in order: the document check comes first and the sprite check second (AC-ASE-497.2), then the remaining checks in the order of the `Errors` field. A created tilemap has `TileCell(0)` in every cell (AC-ASE-570.1). The size bounds of row 7 (REQ-ASE-571) are the only size limit of this command, and a tilemap cel adds no image pixel and no tile area to the authored total, which REQ-ASE-499 counts, so the command has neither a count row nor a budget row.

```noema gen.TilemapCreate
def gen.TilemapCreate :: u64 -> u64 -> id(document) -> id(sprite) -> id(layer) -> id(frame) -> tilemap_create.
gen.TilemapCreate(Seed, Case, Document, Sprite, Layer, Frame) :=
    TilemapCreate(Document, Sprite, Layer, Frame, Position(0, 0),
                  rand.range(seed.derive(Seed, "width"), Case, 1, 4096),
                  rand.range(seed.derive(Seed, "height"), Case, 1, 4096)).
```

The generator draws only valid sizes (each dimension 1 to 4096, so the product is at most `limit.tilemap_cells_max`), which is what AC-ASE-570.1 asks for with random sizes.


### cmd:tilemap.set_cells — Write tile references

- **Satisfies:** REQ-ASE-568, REQ-ASE-572, REQ-ASE-573
- **Gating:** REQ-ASE-497, REQ-ASE-572, REQ-ASE-573, REQ-ASE-568
- **Effects:** none
- **Limits:** limit.set_cells_max
- **Generator:** gen.TilemapSetCells
- **Payload:** `TilemapSetCells { document: Id<Document>, sprite: Id<Sprite>, tilemap: Id<Tilemap>, rect: CellRect, cells: Vector<TileCell> }` where `CellRect { x: u32, y: u32, w: u32, h: u32 }` in cell coordinates, `w, h >= 1`, `cells.len() == w * h`, row-major.
- **Result:** `TilemapReceipt`.
- **Errors:** err:sprite.not_found, err:tilemap.not_found, err:tilemap.out_of_bounds, err:tilemap.tile_index_out_of_range, err:tilemap.non_square_transform, err:tilemap.cell_count_mismatch, err:tilemap.limit_exceeded, err:layer.locked, err:document.not_found
- **Undo:** Undoable as one entry: restores the previous cells of `rect`.
- **Surfaces:** UI: `ui:tool.tile_draw` in Draw Tiles mode (pointer and paint bucket on the tilemap), `ui:panel.tilesets` tile picker; MCP `tilemap_set_cells`; CLI `eidovra tilemap set-cells`.

**Semantics.** A write applies all cells in `rect` at once. Each index must be in the range of the layer's tileset (`tile_index_out_of_range` otherwise,
INV-ASE-404). A cell with `DIAGONAL` on a non-square tileset is refused (`tilesets.md` §3.3). A write whose cells equal the stored cells is a no-op
and records no history entry (`timeline/behaviour.md` §2): writing the same index again changes nothing and is not an undo step.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ tilemap.exists(State, Document, Sprite, Tilemap)` | `err:tilemap.not_found` | `REQ-ASE-572` |
| 4 | `rect_w(Rect) < 1 or rect_h(Rect) < 1 or rect_x(Rect) + rect_w(Rect) > tilemap_width(State, Document, Sprite, Tilemap) or rect_y(Rect) + rect_h(Rect) > tilemap_height(State, Document, Sprite, Tilemap)` | `err:tilemap.out_of_bounds` | `REQ-ASE-572` |
| 5 | `sprite.index_out_of_range(State, Document, Sprite, Tilemap, Cells)` | `err:tilemap.tile_index_out_of_range` | `REQ-ASE-572`, `REQ-ASE-573` |
| 6 | `sprite.diagonal_on_non_square(State, Document, Sprite, Tilemap, Cells)` | `err:tilemap.non_square_transform` | `AC-ASE-568.2` |
| 7 | `array.len(Cells) \== rect_w(Rect) * rect_h(Rect)` | `err:tilemap.cell_count_mismatch` | `REQ-ASE-572` |
| 8 | `rect_w(Rect) * rect_h(Rect) > limit.set_cells_max` | `err:tilemap.limit_exceeded` | `REQ-ASE-572` |
| 9 | `layer.is_locked(State, Document, Sprite, tilemap_layer(State, Document, Sprite, Tilemap))` | `err:layer.locked` | `REQ-ASE-416` |
| 10 | `sprite.cells_equal(State, Document, Sprite, Tilemap, Rect, Cells)` | `ok(State, tilemap.empty_receipt(), [])` | `REQ-ASE-572` |
| 11 | `true` | `ok(tilemap.written_state(State, Document, Sprite, Tilemap, Rect, Cells), tilemap.receipt(State, Document, Sprite, Tilemap), [])` | `REQ-ASE-572`, `REQ-ASE-573` |

The payload fields are `Document`, `Sprite`, `Tilemap`, `Rect` (a `CellRect`) and `Cells`; `State` is the state before the command. The rows follow the order of the `Errors` field after the document and sprite checks (AC-ASE-497.2). Row 10 is the no-op of the Semantics paragraph: a write whose cells equal the stored cells changes no state, produces no effect and records no history entry. A rect whose width or height is below 1 is outside the tilemap, as an empty rect is for `qry:tilemap.cells`.

```noema gen.TilemapSetCells
def gen.TilemapSetCells :: u64 -> u64 -> id(document) -> id(sprite) -> id(tilemap) -> u64 -> tilemap_set_cells.
gen.TilemapSetCells(Seed, Case, Document, Sprite, Tilemap, Tiles) :=
    W is rand.range(seed.derive(Seed, "w"), Case, 1, 4),
    H is rand.range(seed.derive(Seed, "h"), Case, 1, 4),
    TilemapSetCells(Document, Sprite, Tilemap, CellRect(0, 0, W, H),
                    array.make(W * H, TileCell(rand.range(seed.derive(Seed, "cell"), Case, 0, Tiles - 1)))).
```

The generator writes rects of 1 to 4 cells on a side at the origin of a tilemap of at least 4 by 4 cells, with every index below `Tiles`, the tile count of the layer's tileset; it is used with random writes of AC-ASE-572.1 and AC-ASE-573.1.


### cmd:tilemap.resize — Resize a tilemap

- **Satisfies:** REQ-ASE-574
- **Gating:** REQ-ASE-497, REQ-ASE-571, REQ-ASE-574
- **Effects:** none
- **Limits:** limit.tilemap_dim_max, limit.tilemap_cells_max
- **Generator:** gen.TilemapResize
- **Payload:** `TilemapResize { document: Id<Document>, sprite: Id<Sprite>, tilemap: Id<Tilemap>, width: u32, height: u32 }`.
- **Result:** `TilemapReceipt`.
- **Errors:** err:sprite.not_found, err:tilemap.not_found, err:tilemap.invalid_size, err:layer.locked, err:document.not_found
- **Undo:** Undoable as one entry: restores the previous size and cells.
- **Surfaces:** UI: tilemap properties `ui:panel.properties`; MCP `tilemap_resize`; CLI `eidovra tilemap resize`.

**Semantics.** The cells are kept at their coordinates from the top-left. New cells are `TileCell(0)`; cells outside the new size are dropped and their
content is restored by undo. Width and height are each 1..=4096 and the product at most 16,777,216 (`tilemaps/index.md` §4).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ tilemap.exists(State, Document, Sprite, Tilemap)` | `err:tilemap.not_found` | `REQ-ASE-574` |
| 4 | `Width < 1 or Width > limit.tilemap_dim_max or Height < 1 or Height > limit.tilemap_dim_max or Width * Height > limit.tilemap_cells_max` | `err:tilemap.invalid_size` | `REQ-ASE-571`, `REQ-ASE-574` |
| 5 | `layer.is_locked(State, Document, Sprite, tilemap_layer(State, Document, Sprite, Tilemap))` | `err:layer.locked` | `REQ-ASE-416` |
| 6 | `true` | `ok(tilemap.resized_state(State, Document, Sprite, Tilemap, Width, Height), tilemap.receipt(State, Document, Sprite, Tilemap), [])` | `REQ-ASE-574` |

The payload fields are `Document`, `Sprite`, `Tilemap`, `Width` and `Height`. The cells keep their coordinates from the top-left, so the new cell at `(cx, cy)` is the old cell there when it lies inside the old size and `TileCell(0)` otherwise (`tilemap.resized_state`, REQ-ASE-574). The size bounds of row 4 (REQ-ASE-571) are the only size refusal of this command.

```noema gen.TilemapResize
def gen.TilemapResize :: u64 -> u64 -> id(document) -> id(sprite) -> id(tilemap) -> tilemap_resize.
gen.TilemapResize(Seed, Case, Document, Sprite, Tilemap) :=
    TilemapResize(Document, Sprite, Tilemap,
                  rand.range(seed.derive(Seed, "width"), Case, 1, 4096),
                  rand.range(seed.derive(Seed, "height"), Case, 1, 4096)).
```


### cmd:tilemap.set_edit_mode — Set the tile edit mode (session)

- **Satisfies:** REQ-ASE-575
- **Gating:** REQ-ASE-497, REQ-ASE-575
- **Effects:** none
- **Limits:** none
- **Generator:** gen.TilemapSetEditMode
- **Payload:** `TilemapSetEditMode { document: Id<Document>, mode: TileEditMode, tileset_mode: TilesetEditMode }`.
- **Result:** `TilemapReceipt` with empty lists.
- **Errors:** err:document.not_found. No other code: the shared envelope errors are the only ones.
- **Undo:** None: session state.
- **Surfaces:** UI: `ui:panel.tilesets.tile_edit_mode` (Draw Pixels or Draw Tiles) and `ui:panel.tilesets.tileset_edit_mode` (Manual, Auto or Stack) of `ui:panel.tilesets` (`tilesets.md` §4.3, no keyboard chord); MCP `tilemap_set_edit_mode`; CLI `eidovra tilemap mode`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `true` | `ok(tilemap.mode_state(State, Mode, TilesetMode), tilemap.empty_receipt(), [])` | `REQ-ASE-575` |

The payload fields are `Document`, `Mode` and `TilesetMode`. The new modes are session values: the state's document data is unchanged and the result is an empty receipt (AC-ASE-575.1). The command has no effect.

```noema gen.TilemapSetEditMode
def gen.TilemapSetEditMode :: u64 -> u64 -> id(document) -> tilemap_set_edit_mode.
gen.TilemapSetEditMode(Seed, Case, Document) :=
    TilemapSetEditMode(Document,
                       rand.pick(seed.derive(Seed, "tile"), Case, [DrawPixels(), DrawTiles()]),
                       rand.pick(seed.derive(Seed, "tileset"), Case, [Manual(), Auto(), Stack()])).
```


### cmd:layer.convert_to_tilemap — Convert an image layer to a tilemap layer

- **Satisfies:** REQ-ASE-576
- **Gating:** REQ-ASE-497, REQ-ASE-412, REQ-ASE-416, REQ-ASE-422, REQ-ASE-499, REQ-ASE-560, REQ-ASE-561, REQ-ASE-576
- **Effects:** none
- **Limits:** limit.tile_dim_max, limit.tilesets_per_sprite_max, limit.tileset_tiles_max, limit.tileset_area_max, limit.authored_pixels_max
- **Payload:** `LayerConvertToTilemap { document: Id<Document>, sprite: Id<Sprite>, layer: Id<Layer>, tileset_name: TilesetName, grid: Grid }`. A new tileset is created in the same command
  with the grid cell size as its tile size. `grid` is the sprite grid at the time of the command, passed by the boundary.
- **Result:** `TilemapReceipt` (§5) listing every tilemap and every cel the command created, and the new `tileset`.
- **Errors:** err:sprite.not_found, err:layer.not_found, err:layer.not_image, err:layer.background_immovable, err:layer.linked_cels_present, err:tilemap.invalid_grid_cell, err:tileset.name_taken, err:tileset.limit_exceeded, err:layer.locked, err:sprite.pixel_budget_exceeded, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry: restores the image cels, the layer kind, and removes the tileset and every created tilemap and cel.
- **Surfaces:** UI: `ui:menu.layer.to_tilemap` (Layer > Convert To > Tilemap); MCP `layer_convert_to_tilemap`; CLI `eidovra layer to-tilemap`.

**Scope (decision of this file).** The command converts any image layer whatever its pixels: a transparent layer and a layer with opaque content are both
converted, and the conversion is lossless because each cell is cut exactly (REQ-ASE-576). A layer with linked cels is refused with
`err:layer.linked_cels_present`, because a link group would have to be re-pointed across tilemaps; the caller unlinks first (`cmd:cel.unlink`).

**Conversion algorithm.**

1. Let `(ox, oy)` be `grid.origin` and `(cw, ch)` be `grid.cell`. The cell grid covers the canvas: cell `(i, j)` covers `[ox + i*cw, ox + (i+1)*cw) x [oy + j*ch, oy + (j+1)*ch)`.
   The cell range is every cell intersecting the bounds of any cel of the layer, in the frame order and row-major within a frame.
2. For each frame in `frame_order` with a cel, each cell of the range is cut from the cel's pixels (transparent outside the cel bounds). A cell that is
   fully transparent is the empty tile (index 0).
3. The tileset's tiles are the distinct cell images in first-appearance order (equality of `PixelBuffer`), each assigned the next index from 1. Index 0 is
   the empty tile of size `cw x ch`.
4. Each frame's tilemap has the size of the cell range, with the cell indices of step 3. Its position is the first cell's top-left corner.
5. The layer's kind becomes `Tilemap { tileset }` and every image cel is replaced by a tilemap cel with the new tilemap. Each new tilemap is owned by its
   cel (INV-ASE-407). The layer has no linked cel (refused above), so no holder is re-homed.

If the grid cell is not representable (`cw` or `ch` outside 1..=256), the command is refused with `err:tilemap.invalid_grid_cell`. The tileset's
tile size is the grid cell size. The conversion is deterministic: the same input yields the same tile order (step 3). A layer that is the background
is refused with `err:layer.background_immovable`, because a tilemap layer cannot be the background (`structure/layers.md` §3).

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-ASE-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-ASE-400` |
| 3 | `\+ layer.exists(State, Document, Sprite, Layer)` | `err:layer.not_found` | `REQ-ASE-576` |
| 4 | `\+ layer.is_image(State, Document, Sprite, Layer)` | `err:layer.not_image` | `REQ-ASE-412`, `REQ-ASE-576` |
| 5 | `layer.is_background(State, Document, Sprite, Layer)` | `err:layer.background_immovable` | `REQ-ASE-422` |
| 6 | `layer.has_linked_cels(State, Document, Sprite, Layer)` | `err:layer.linked_cels_present` | `AC-ASE-576.2` |
| 7 | `grid_cell_w(Grid) < 1 or grid_cell_w(Grid) > limit.tile_dim_max or grid_cell_h(Grid) < 1 or grid_cell_h(Grid) > limit.tile_dim_max` | `err:tilemap.invalid_grid_cell` | `REQ-ASE-561`, `REQ-ASE-576` |
| 8 | `tileset_name_taken(State, Document, Sprite, TilesetName)` | `err:tileset.name_taken` | `REQ-ASE-560` |
| 9 | `tilesets_in_sprite(State, Document, Sprite) >= limit.tilesets_per_sprite_max or conversion.tile_count(State, Document, Sprite, Layer, Grid) > limit.tileset_tiles_max or conversion.tile_area(State, Document, Sprite, Layer, Grid) > limit.tileset_area_max` | `err:tileset.limit_exceeded` | `REQ-ASE-560` |
| 10 | `layer.is_locked(State, Document, Sprite, Layer)` | `err:layer.locked` | `REQ-ASE-416` |
| 11 | `sprite.pixels_after_conversion(State, Document, Sprite, Layer, Grid) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-ASE-499` |
| 12 | `id.exhausted(State, Replica, tilemap.conversion_id_count(State, Document, Sprite, Layer))` | `err:validate.id_exhausted` | `REQ-ASE-401` |
| 13 | `true` | `ok(tilemap.converted_state(State, Replica, Document, Sprite, Layer, TilesetName, Grid), tilemap.conversion_receipt(State, Replica, Document, Sprite, Layer, Grid), [])` | `REQ-ASE-576`, `AC-ASE-576.2` |

Row 12 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. `tilemap.conversion_id_count` is one id for the new tileset plus, for each image cel of the layer, one id for the new tilemap and one for the replacing cel.

The payload fields are `Document`, `Sprite`, `Layer`, `TilesetName` and `Grid`; `State` and `Replica` are as in `cmd:tilemap.create`. The rows follow the order of the `Errors` field after the document and sprite checks. The tile count and tile area of row 9 are those of the distinct cell images of step 3 of the algorithm, the same count as the new tileset has after the conversion. Row 5 precedes row 6 in the order of the `Errors` field. Every refusal is decided before the first change, so a refused conversion changes no cel, layer or tileset.


## 4. Queries

### type:TilemapQuery — Payload enum of the `tilemap` namespace

- **Owner:** ASE

One variant per `qry:tilemap.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TilemapQuery {
    Cells { sprite: Id<Sprite>, tilemap: Id<Tilemap>, rect: CellRect },
    Get { sprite: Id<Sprite>, tilemap: Id<Tilemap> },
}
```

### qry:tilemap.cells — Read a rectangle of cells

- **Satisfies:** REQ-ASE-577
- **Gating:** REQ-ASE-577
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, tilemap: Id<Tilemap>, rect: CellRect }`.
- **Result:** `Vector<TileCell>` row-major for the rect (clipped to the tilemap; an empty rect is `err:tilemap.out_of_bounds`).
- **Errors:** err:sprite.not_found, err:tilemap.not_found, err:tilemap.out_of_bounds

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-ASE-577` |
| 2 | `\+ map.has(tilemaps(sprite_of(State, Sprite)), Tilemap)` | `err:tilemap.not_found` | `REQ-ASE-577` |
| 3 | `rect_w(Rect) < 1 or rect_h(Rect) < 1` | `err:tilemap.out_of_bounds` | `REQ-ASE-577` |
| 4 | `true` | `ok(tilemap.cells_in(State, Sprite, Tilemap, Rect))` | `REQ-ASE-577`, `AC-ASE-577.1` |

The parameters are `Sprite`, `Tilemap` and `Rect`. The result is the stored cells of the rect, clipped to the tilemap, row-major. Row 3 refuses an empty input rect. A rect that lies wholly outside the tilemap is clipped to the empty set and returns the empty vector: the clipping is not an error, so no row refuses it.


### Cell grids as arrays

A cell grid is the array of the stored cells of a tilemap, row-major, `width` cells to a row (§1.1). The four functions below are the arithmetic that the decision tables and the criteria of this file use on it: `rect_x`, `rect_y`, `rect_w` and `rect_h` read a `CellRect`; `tilemap.sub_grid` is the result of `qry:tilemap.cells` (the rect clipped to the grid, row-major); `tilemap.overlay` is the grid after a write of `cmd:tilemap.set_cells` (the rect replaced by the cells, row-major, every other cell unchanged); `tilemap.resize_grid` is the grid after `cmd:tilemap.resize` (the cell at `(cx, cy)` is the old cell there when it lies inside the old size and `TileCell(0)` otherwise).

```noema tilemap.cell_grids
def rect_x :: cell_rect -> int.
rect_x(R) := x(R).
def rect_y :: cell_rect -> int.
rect_y(R) := y(R).
def rect_w :: cell_rect -> int.
rect_w(R) := w(R).
def rect_h :: cell_rect -> int.
rect_h(R) := h(R).

def tilemap.clipped_w :: int -> cell_rect -> int.
tilemap.clipped_w(Width, R) := ( rect_x(R) + rect_w(R) < Width -> rect_x(R) + rect_w(R) ; Width ) - rect_x(R).
def tilemap.clipped_h :: int -> int -> cell_rect -> int.
tilemap.clipped_h(Width, Cells, R) := ( rect_y(R) + rect_h(R) < Cells / Width -> rect_y(R) + rect_h(R) ; Cells / Width ) - rect_y(R).
def tilemap.sub_cell :: array(tile_cell) -> int -> cell_rect -> int -> int -> tile_cell.
tilemap.sub_cell(Grid, Width, R, ClippedW, I) :=
    array.get(Grid, (rect_y(R) + I / ClippedW) * Width + rect_x(R) + I rem ClippedW).
def tilemap.sub_grid :: array(tile_cell) -> int -> cell_rect -> array(tile_cell).
tilemap.sub_grid(Grid, Width, R) :=
    ( tilemap.clipped_w(Width, R) < 1 or tilemap.clipped_h(Width, array.len(Grid), R) < 1
      -> []
      ; array.tabulate(tilemap.clipped_w(Width, R) * tilemap.clipped_h(Width, array.len(Grid), R),
                       tilemap.sub_cell(Grid, Width, R, tilemap.clipped_w(Width, R)))).

def tilemap.overlay_cell :: array(tile_cell) -> int -> cell_rect -> array(tile_cell) -> int -> tile_cell.
tilemap.overlay_cell(Grid, Width, R, Cells, I) :=
    ( I rem Width >= rect_x(R) and I rem Width < rect_x(R) + rect_w(R) and I / Width >= rect_y(R) and I / Width < rect_y(R) + rect_h(R)
      -> array.get(Cells, (I / Width - rect_y(R)) * rect_w(R) + I rem Width - rect_x(R))
      ; array.get(Grid, I)).
def tilemap.overlay :: array(tile_cell) -> int -> cell_rect -> array(tile_cell) -> array(tile_cell).
tilemap.overlay(Grid, Width, R, Cells) := array.tabulate(array.len(Grid), tilemap.overlay_cell(Grid, Width, R, Cells)).

def tilemap.resize_cell :: array(tile_cell) -> int -> int -> int -> int -> tile_cell.
tilemap.resize_cell(Grid, OldWidth, OldHeight, NewWidth, I) :=
    ( I rem NewWidth < OldWidth and I / NewWidth < OldHeight
      -> array.get(Grid, (I / NewWidth) * OldWidth + I rem NewWidth)
      ; TileCell(0)).
def tilemap.resize_grid :: array(tile_cell) -> int -> int -> int -> int -> array(tile_cell).
tilemap.resize_grid(Grid, OldWidth, OldHeight, NewWidth, NewHeight) :=
    array.tabulate(NewWidth * NewHeight, tilemap.resize_cell(Grid, OldWidth, OldHeight, NewWidth)).
```

### qry:tilemap.get — Read tilemap metadata

- **Satisfies:** REQ-ASE-577
- **Gating:** REQ-ASE-577
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, tilemap: Id<Tilemap> }`.
- **Result:** `TilemapInfo { id, width, height, tileset: Id<Tileset>, cel: Id<Cel> }`.
- **Errors:** err:sprite.not_found, err:tilemap.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-ASE-577` |
| 2 | `\+ map.has(tilemaps(sprite_of(State, Sprite)), Tilemap)` | `err:tilemap.not_found` | `REQ-ASE-577` |
| 3 | `true` | `ok(tilemap.info_of(tilemap_of(State, Sprite, Tilemap)))` | `REQ-ASE-577` |

The parameters are `Sprite` and `Tilemap`. The result is `TilemapInfo`, built from the stored tilemap and the cel that owns it (INV-ASE-407).


## 5. Types

### type:TilemapReceipt

- **Owner:** ASE

```rust
pub struct TilemapReceipt {
    pub tilemaps: Vector<Id<Tilemap>>,   // every tilemap created by the command; empty when none was
    pub cels: Vector<Id<Cel>>,           // every cel created by the command, in frame order
    pub tileset: Option<Id<Tileset>>,    // the tileset created by a conversion
}
```

### type:CellRect

- **Owner:** ASE

```rust
pub struct CellRect { pub x: u32, pub y: u32, pub w: u32, pub h: u32 }   // cell coordinates; w, h >= 1
```

### type:TilemapInfo

- **Owner:** ASE

```rust
pub struct TilemapInfo {
    pub id: Id<Tilemap>,
    pub width: u32,
    pub height: u32,
    pub tileset: Id<Tileset>,          // the tileset of the layer that owns the cel
    pub cel: Id<Cel>,                  // the one cel that owns the tilemap (INV-ASE-407)
}
```

## 6. Requirements

### REQ-ASE-570 — Tilemap creation

- **Statement:** A tilemap cel is created on a tilemap layer at an empty crossing with all cells zero.
- **Priority:** must

#### AC-ASE-570.1 — Created cells are zero

- **Criterion:** For 300 random sizes, every cell of a created tilemap is `TileCell(0)` (zero tolerance), and creating at an occupied crossing returns `err:cel.exists`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, ase_tilemap_create_case,
        holds(qry:tilemap.cells(sprite(C),
                                array.get(tilemaps(tilemap.created_receipt(state(C), replica(C), document(C), sprite(C), layer(C), frame(C))), 0),
                                CellRect(0, 0, width(C), height(C)),
                                tilemap.created_state(state(C), replica(C), document(C), sprite(C), layer(C), frame(C), position(C), width(C), height(C)))
              == Ok(array.make(width(C) * height(C), TileCell(0)))))
    & all(X, ase_occupied_crossing_case,
        holds(cmd:tilemap.create(document(X), sprite(X), layer(X), frame(X), position(X), width(X), height(X), replica(X), state(X))
              == Err("cel.exists"))).
evidence := [sampled(gen.TilemapCreateCase, 300), universal].
```

### REQ-ASE-571 — Tilemap size bounds

- **Statement:** Tilemap width and height are each 1..=4096, and the product is at most 16,777,216.
- **Priority:** must

#### AC-ASE-571.1 — Size bounds

- **Criterion:** Sizes 0, 1, 4096, 4097 each dimension and the product 16,777,217 are refused or accepted exactly as stated, by table test.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, ase_tilemap_size_probe,
        holds((cmd:tilemap.create(document(P), sprite(P), layer(P), frame(P), position(P), width(P), height(P), replica(P), state(P))
               == Err("tilemap.invalid_size"))
              == (width(P) < 1 or width(P) > limit.tilemap_dim_max
                  or height(P) < 1 or height(P) > limit.tilemap_dim_max
                  or width(P) * height(P) > limit.tilemap_cells_max))).
evidence := exhaustive.
```

### REQ-ASE-572 — Cell writes are atomic and range-checked

- **Statement:** `tilemap.set_cells` writes every cell of the rect or none, and refuses an index outside the tileset.
- **Priority:** must

#### AC-ASE-572.1 — Atomic writes

- **Criterion:** For 500 random writes, a write with one out-of-range index changes no cell; a valid write changes exactly the cells of the rect.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, ase_tilemap_write_case,
        (holds(sprite.index_out_of_range(state(W), document(W), sprite(W), tilemap(W), cells(W)))
         => holds(cmd:tilemap.set_cells(document(W), sprite(W), tilemap(W), rect(W), cells(W), state(W))
                  == Err("tilemap.tile_index_out_of_range")))
        & (holds(\+ sprite.index_out_of_range(state(W), document(W), sprite(W), tilemap(W), cells(W)))
           => holds(tilemap.cell_grid(tilemap.written_state(state(W), document(W), sprite(W), tilemap(W), rect(W), cells(W)), sprite(W), tilemap(W))
                    == tilemap.overlay(tilemap.cell_grid(state(W), sprite(W), tilemap(W)),
                                       tilemap_width(state(W), document(W), sprite(W), tilemap(W)), rect(W), cells(W))))).
evidence := sampled(gen.TilemapWriteCase, 500).
```

### REQ-ASE-573 — Cell writes preserve INV-ASE-404

- **Statement:** After any sequence of cell writes, every index is in range of the tileset.
- **Priority:** must

#### AC-ASE-573.1 — Index range after random writes

- **Criterion:** For 1000 random sequences, `qry:sprite.validate` reports no INV-ASE-404 issue, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ase_write_sequence_case,
        holds(array.all(sprite.structure_issues(tilemap.after_writes(state(Q), writes(Q)), sprite(Q)), I => rule(I) \== Inv404()))).
evidence := sampled(gen.WriteSequenceCase, 1000).
```

### REQ-ASE-574 — Resize keeps cells at their coordinates

- **Statement:** Resizing keeps every cell whose coordinates remain inside the new size, and fills the rest with zero.
- **Priority:** must

#### AC-ASE-574.1 — Resize preserves overlap

- **Criterion:** For 500 random resizes, the overlap region of the old and new grids is unchanged and the rest is zero, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ase_tilemap_resize_case,
        holds(tilemap.cell_grid(tilemap.resized_state(state(R), document(R), sprite(R), tilemap(R), width(R), height(R)), sprite(R), tilemap(R))
              == tilemap.resize_grid(tilemap.cell_grid(state(R), sprite(R), tilemap(R)),
                                     tilemap_width(state(R), document(R), sprite(R), tilemap(R)), tilemap_height(state(R), document(R), sprite(R), tilemap(R)),
                                     width(R), height(R)))).
evidence := sampled(gen.TilemapResizeCase, 500).
```

### REQ-ASE-575 — Edit mode is session state

- **Statement:** The tile edit mode and tileset mode change only session state and add no history entry.
- **Priority:** must

#### AC-ASE-575.1 — Edit mode is not undoable

- **Criterion:** After 300 random mode changes, the sprite and history length are equal to their values before (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(M, ase_mode_change_case,
        holds(sprite_of(tilemap.mode_state(state(M), mode(M), tileset_mode(M)), document(M), sprite(M)) == sprite_of(state(M), document(M), sprite(M))
              and ase.history_length(tilemap.mode_state(state(M), mode(M), tileset_mode(M)), document(M)) == ase.history_length(state(M), document(M)))).
evidence := sampled(gen.ModeChangeCase, 300).
```

### REQ-ASE-576 — Conversion is deterministic and lossless

- **Statement:** Converting a layer follows the algorithm of this file; the drawn image of every cell of every frame after conversion equals the cut cell image before conversion.
- **Priority:** must

#### AC-ASE-576.1 — Conversion reproduces every cut cell

- **Criterion:** For 300 random image layers (transparent and opaque) and grids, the tilemap cell images after conversion equal the cut cell images (zero tolerance), and two conversions of the same input produce equal tilesets and tilemaps.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, ase_image_layer_and_grid_case,
        holds(tilemap.drawn_cells(tilemap.converted_state(state(L), replica(L), document(L), sprite(L), layer(L), tileset_name(L), grid(L)), document(L), sprite(L), layer(L))
              == tilemap.cut_cells(state(L), document(L), sprite(L), layer(L), grid(L)))
        & (tilemap.converted_state(state(L), replica(L), document(L), sprite(L), layer(L), tileset_name(L), grid(L))
           ~~ tilemap.converted_state(state_copy(L), replica(L), document(L), sprite(L), layer(L), tileset_name(L), grid(L)))).
evidence := sampled(gen.ImageLayerAndGridCase, 300).
```

#### AC-ASE-576.2 — Linked cels refused; two-frame layers convert per frame

- **Criterion:** For 200 random image layers with linked cels, conversion returns `err:layer.linked_cels_present` and changes nothing. For 200 random layers with
  two or more frames and opaque content, conversion creates one tilemap and one cel per frame that had a cel, every created cel is listed in the receipt, and
  `qry:sprite.validate` reports no issue (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, ase_linked_cels_layer_case,
        holds(cmd:layer.convert_to_tilemap(document(L), sprite(L), layer(L), tileset_name(L), grid(L), replica(L), state(L))
              == Err("layer.linked_cels_present")))
    & all(M, ase_multi_frame_opaque_layer_case,
        holds(array.len(tilemaps(tilemap.conversion_receipt(state(M), replica(M), document(M), sprite(M), layer(M), grid(M))))
                == array.len(layer.cel_ids(state(M), document(M), sprite(M), layer(M)))
              and cels(tilemap.conversion_receipt(state(M), replica(M), document(M), sprite(M), layer(M), grid(M)))
                == layer.cel_ids(tilemap.converted_state(state(M), replica(M), document(M), sprite(M), layer(M), tileset_name(M), grid(M)), document(M), sprite(M), layer(M))
              and array.len(sprite.structure_issues(tilemap.converted_state(state(M), replica(M), document(M), sprite(M), layer(M), tileset_name(M), grid(M)), sprite(M))) == 0)).
evidence := [sampled(gen.LinkedCelsLayer, 200), sampled(gen.MultiFrameOpaqueLayer, 200)].
```

### REQ-ASE-577 — Tilemap queries are pure

- **Statement:** Tilemap queries report stored cells and change nothing.
- **Priority:** must

#### AC-ASE-577.1 — Query purity and clipping

- **Criterion:** For 500 random rects, `qry:tilemap.cells` equals the clipped sub-grid of the stored cells, and the state is unchanged, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, ase_cells_query_case,
        holds(rect_w(rect(R)) >= 1 and rect_h(rect(R)) >= 1)
        => holds(qry:tilemap.cells(sprite(R), tilemap(R), rect(R), state(R))
                 == Ok(tilemap.sub_grid(tilemap.cell_grid(state(R), sprite(R), tilemap(R)),
                                        tilemap_width(state(R), document(R), sprite(R), tilemap(R)), rect(R))))).
evidence := sampled(gen.RandomRect, 500).
```

## 7. Tests

### TEST-ASE-570 — Tilemap creation
- **Verifies:** AC-ASE-570.1
- **Method:** 300 random sizes and occupied crossing checks.

### TEST-ASE-571 — Tilemap size table
- **Verifies:** AC-ASE-571.1
- **Method:** Table test of the listed values.

### TEST-ASE-572 — Atomic cell writes
- **Verifies:** AC-ASE-572.1, AC-ASE-573.1
- **Method:** 500 random writes with out-of-range injections; 1000 random sequences with the validator.

### TEST-ASE-573 — Resize overlap
- **Verifies:** AC-ASE-574.1
- **Method:** 500 random resizes with cell comparison.

### TEST-ASE-574 — Edit mode session purity
- **Verifies:** AC-ASE-575.1
- **Method:** 300 random mode changes with history comparison.

### TEST-ASE-575 — Conversion reproduction
- **Verifies:** AC-ASE-576.1, AC-ASE-576.2
- **Method:** 300 random layers and grids against the cut-cell reference, double conversion equality; 200 linked-cel refusals; 200 two-frame conversions with the validator.

### TEST-ASE-576 — Tilemap query purity
- **Verifies:** AC-ASE-577.1
- **Method:** 500 random rects with clipping reference.

## 8. Limits

| Quantity | Limit | Error |
|---|---|---|
| Tilemap width or height | 4096 cells | `err:tilemap.invalid_size` |
| Tilemap cells | 16,777,216 | `err:tilemap.invalid_size` |
| Cells per `set_cells` | 16,777,216 | `err:tilemap.limit_exceeded` |

## 9. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:AseTilemapSizeProbe

- **Owner:** ASE

```rust
/// One call of `cmd:tilemap.create` with a width and a height, valid or not (AC-ASE-571.1).
pub struct AseTilemapSizeProbe {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub layer: Id<Layer>,
    pub frame: Id<Frame>,
    pub position: Position,
    pub width: u32,
    pub height: u32,
}
```

### type:AseTilemapCreateCase

- **Owner:** ASE

```rust
/// A tilemap layer, a frame and a free position, for `cmd:tilemap.create` (AC-ASE-570.1).
pub struct AseTilemapCreateCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub layer: Id<Layer>,
    pub frame: Id<Frame>,
    pub position: Position,
    pub width: u32,
    pub height: u32,
}
```

### type:AseOccupiedCrossingCase

- **Owner:** ASE

```rust
/// A `cmd:tilemap.create` on a crossing that already has a cel (AC-ASE-570.1).
pub struct AseOccupiedCrossingCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub layer: Id<Layer>,
    pub frame: Id<Frame>,
    pub position: Position,
    pub width: u32,
    pub height: u32,
}
```

### type:AseTilemapWriteCase

- **Owner:** ASE

```rust
/// A rectangle of cells written by `cmd:tilemap.set_cells` (AC-ASE-572.1).
pub struct AseTilemapWriteCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tilemap: Id<Tilemap>,
    pub rect: CellRect,
    pub cells: Vec<TileCell>,
}
```

### type:AseWriteSequenceCase

- **Owner:** ASE

```rust
/// A sequence of cell writes applied to a state (AC-ASE-573.1).
pub struct AseWriteSequenceCase {
    pub state: AppState,
    pub writes: Vec<TilemapCommand>,
    pub sprite: Id<Sprite>,
}
```

### type:AseTilemapResizeCase

- **Owner:** ASE

```rust
/// A `cmd:tilemap.resize` of a tilemap (AC-ASE-574.1).
pub struct AseTilemapResizeCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tilemap: Id<Tilemap>,
    pub width: u32,
    pub height: u32,
}
```

### type:AseModeChangeCase

- **Owner:** ASE

```rust
/// A `cmd:tilemap.set_edit_mode` of a document (AC-ASE-575.1).
pub struct AseModeChangeCase {
    pub state: AppState,
    pub mode: TileEditMode,
    pub tileset_mode: TilesetEditMode,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
}
```

### type:AseImageLayerAndGridCase

- **Owner:** ASE

```rust
/// An image layer and a grid for `cmd:layer.convert_to_tilemap`; `state_copy` is the same state rebuilt independently (AC-ASE-576.1).
pub struct AseImageLayerAndGridCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub layer: Id<Layer>,
    pub tileset_name: TilesetName,
    pub grid: Grid,
    pub state_copy: AppState,
}
```

### type:AseLinkedCelsLayerCase

- **Owner:** ASE

```rust
/// An image layer that has linked cels (AC-ASE-576.2).
pub struct AseLinkedCelsLayerCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub layer: Id<Layer>,
    pub tileset_name: TilesetName,
    pub grid: Grid,
}
```

### type:AseMultiFrameOpaqueLayerCase

- **Owner:** ASE

```rust
/// An image layer of several frames with opaque cels (AC-ASE-576.2).
pub struct AseMultiFrameOpaqueLayerCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub layer: Id<Layer>,
    pub tileset_name: TilesetName,
    pub grid: Grid,
}
```

### type:AseCellsQueryCase

- **Owner:** ASE

```rust
/// A rectangle read by `qry:tilemap.cells` (AC-ASE-577.1).
pub struct AseCellsQueryCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tilemap: Id<Tilemap>,
    pub rect: CellRect,
}
```
