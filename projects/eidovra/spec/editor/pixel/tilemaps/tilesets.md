# Tilesets: tiles, grid, base index, edit modes and flips

Owner: PXL (part C). Defines the tileset entity, `cmd:tileset.*`, `qry:tileset.*`, the tile edit modes and the
flip and rotation rules of a tile reference. The types `Tileset`, `Tilemap` and `TileCell` are defined in
`structure/types.md` §8 (`TileCell`, `Tilemap`) and here (`Tileset`).

Sources: the pixel editor Tilemap documentation (`https://www.pixel-editor.org/docs/tilemap/`): a tilemap layer where each cell
references a tile of its tileset; tile index 0 is the empty tile; each tilemap has one tileset; Draw Pixels and Draw Tiles
modes (Space+Tab); tileset modes Manual (Space+1), Auto (Space+2, default; removes tiles no tilemap references) and Stack
(Space+3, each edit creates a new tile). The Space chords of the documentation are not bound (§4.3); the modes are pointer controls. The flip and rotate bits are from the file format tilemap masks
(`https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md`). The documentation does not describe tileset
creation steps, flip or rotate in the UI, or the base index; those are decisions (ADR-0464).

## 1. Model

- A tileset is a set of tiles of one size. Tile `0` is the **empty tile** and is always present; its pixels are fully transparent
  and it cannot be removed or written.
- A tilemap layer has one tileset (`LayerKind::Tilemap { tileset }`, `structure/types.md` §5). Every tilemap cel of the layer
  references tile indices of that tileset (INV-PXL-404).
- A tile is an image of the tileset's size in the sprite's colour mode (RAS `PixelBuffer`).

## 2. Tileset type

### type:Tileset

- **Owner:** PXL

```rust
pub struct Tileset {
    pub id: Id<Tileset>,
    pub name: TilesetName,           // 1..=128 bytes UTF-8, unique within the sprite
    pub tile_width: u32,             // 1..=256
    pub tile_height: u32,            // 1..=256
    pub tiles: Vector<PixelBuffer>,  // index is the tile index; tiles[0] is the empty tile; len <= 65536
    pub base_index: u32,             // export offset of tile index 0, 0..=65535 (ADR-0464)
    pub user_data: UserData,
}

pub struct TilesetName(pub SmolStr);
```

`tiles[i]` has size `tile_width x tile_height`. `tiles[0]` is fully transparent (INV-PXL-405 in this file). The tile grid of the tileset
image is `tile_width x tile_height`; a tileset has no separate image of its own.

### 2.1 Base index

`base_index` is added to a tile index when the tile is written to an export (a sprite-sheet tile index, a file tile id). It does not change
any `TileCell`, so changing it never changes a tilemap. Its default is 0 (decision, ADR-0464). The export mapping is part D's and EXP's.

## 3. Tile references

### 3.1 Flags

`TileCell` (`structure/types.md` §8) has three flags and an index:

| Bit | Name | Effect on the drawn tile |
|---|---|---|
| 31 | `FLIP_X` | horizontal mirror: `x -> w - 1 - x` |
| 30 | `FLIP_Y` | vertical mirror: `y -> h - 1 - y` |
| 29 | `DIAGONAL` | transpose: `(x, y) -> (y, x)` (valid for square tiles; for non-square tiles the transpose maps a `w x h` tile to an `h x w` area, and such a cell is refused, see §3.3) |

The index is bits 0 to 28 (`INDEX_MASK = 0x1FFF_FFFF`).

### 3.2 Order and rotations

A cell is drawn by applying the transforms in this order: `DIAGONAL` first, then `FLIP_X`, then `FLIP_Y`. For square tiles:

| Rotation (clockwise) | Flags | Mapping of pixel `(x, y)` of the source |
|---|---|---|
| 0 | none | `(x, y)` |
| 90 | `DIAGONAL \| FLIP_X` | `(h-1-y, x)` |
| 180 | `FLIP_X \| FLIP_Y` | `(w-1-x, h-1-y)` |
| 270 | `DIAGONAL \| FLIP_Y` | `(y, w-1-x)` |

Rotation is never a separate bit. The table is a property tested against a reference pixel rotation (TEST-PXL-566).

The destination of a source pixel `(x, y)` in a tile of width `W` and height `H` is given by the block below: the diagonal swaps the coordinates first, then `FLIP_X` mirrors `x` and `FLIP_Y` mirrors `y`, as the rows of the table above state for square tiles.

```noema tile.drawn_pixel
def tile.flip :: bool -> u64 -> u64 -> u64.
tile.flip(false, _, X) := X.
tile.flip(true, N, X) := N - 1 - X.

def tile.after_diagonal_x :: bool -> u64 -> u64 -> u64.
tile.after_diagonal_x(false, X, _) := X.
tile.after_diagonal_x(true, _, Y) := Y.

def tile.after_diagonal_y :: bool -> u64 -> u64 -> u64.
tile.after_diagonal_y(false, _, Y) := Y.
tile.after_diagonal_y(true, X, _) := X.

def tile.dest_x :: bool -> bool -> u64 -> u64 -> u64 -> u64.
tile.dest_x(D, FX, W, X, Y) := tile.flip(FX, W, tile.after_diagonal_x(D, X, Y)).

def tile.dest_y :: bool -> bool -> u64 -> u64 -> u64 -> u64.
tile.dest_y(D, FY, H, X, Y) := tile.flip(FY, H, tile.after_diagonal_y(D, X, Y)).
```

### 3.3 Non-square tiles and rotations

A cell with `DIAGONAL` on a non-square tile is refused: the tile would change its dimensions, and the cell's bounds are fixed by the
tile size. `err:tilemap.non_square_transform`. Flips alone are valid on any tile size.

## 4. Edit modes

### 4.1 Tilemap edit mode (session)

`TileEditMode` is `DrawPixels` or `DrawTiles`. `DrawPixels` edits tile contents (the tile editor writes through `cmd:tileset.write_tile`).
`DrawTiles` places or removes tile references (`cmd:tilemap.set_cells`). The mode is session state (ADR-0464), not undoable.

### 4.2 Tileset edit mode (session, used in DrawPixels)

| Mode | Rule for `cmd:tileset.write_tile` |
|---|---|
| `Manual` | The tile at `index` is replaced in place. No other index changes. |
| `Auto` (default) | The pixels are compared with every tile (equality of `PixelBuffer`). If an equal tile exists, the cell is re-pointed at it; otherwise a new tile is appended. Tiles that no tilemap of the sprite references are removed by the compaction of §5.2. |
| `Stack` | A new tile is appended with the written pixels, and the cell is re-pointed at it. Existing tiles are unchanged. |

### 4.3 Mode controls (pointer, no keyboard chord)

The two tilemap modes of §4.1 and the three tileset modes of §4.2 are chosen by pointer controls in the tileset panel (`ui:panel.tilesets`): `ui:panel.tilesets.tile_edit_mode`, a
two-state control for Draw Pixels or Draw Tiles, and `ui:panel.tilesets.tileset_edit_mode`, a three-state control for Manual, Auto or Stack; both issue `cmd:tilemap.set_edit_mode`. The pixel editor keys Space+Tab, Space+1,
Space+2, Space+3 and Space+N are not bound: Space is a hold key of the shortcut grammar and never a chord modifier (`shortcuts/index.md` §1 and §3),
so a chord of that form is refused (`err:keymap.unsupported_key`). A mode change is session state, changes no document data and records no history
entry. The panel controls are the only surface of the mode commands; their keyboard operation (arrow keys move the selection and Enter confirms) is defined in `frontend/application-shell/panel-registry.md` §1.3.

The mode is a session value stored with the tileset edit state; `write_tile` takes the mode as an explicit payload field, so replay does not
read session state (ADR-0450 principle applied to tiles). Tile indices are dense (`0..len`, no holes: compaction of §5.2 renumbers), so an appended
tile in `Auto` or `Stack` has index `len`. Index reuse follows §5.2.

## 5. Commands

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.tile_dim_max` | `256` | pixels | `REQ-PXL-561` |
| `limit.tileset_name_max` | `128` | bytes | `REQ-PXL-560` |
| `limit.tileset_base_index_max` | `65535` | index | `REQ-PXL-563` |
| `limit.tilesets_per_sprite_max` | `256` | tilesets | `REQ-PXL-560` |
| `limit.tileset_tiles_max` | `65536` | tiles | `REQ-PXL-560` |
| `limit.tileset_area_max` | `16777216` | pixels | `REQ-PXL-560` |

### type:TilesetCommand — Payload enum of the `tileset` namespace

- **Owner:** PXL

One variant per `cmd:tileset.*` command of the specification, named by the camel-cased suffix of the command and in the order of the specification; the fields of a variant are the `Payload` of the command (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TilesetCommand {
    Create { document: Id<Document>, sprite: Id<Sprite>, name: TilesetName, tile_width: u32, tile_height: u32, base_index: u32, user_data: UserData },
    Delete { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset> },
    SetProperties { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset>, patch: TilesetPatch },
    WriteTile { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset>, index: u32, pixels: PixelBuffer, mode: TilesetEditMode, cell: Option<CellRef> },
    RemoveUnused { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset> },
}
```

### cmd:tileset.create — Create a tileset

- **Satisfies:** REQ-PXL-560, REQ-PXL-561
- **Gating:** REQ-PXL-497, REQ-PXL-499, REQ-PXL-560, REQ-PXL-561, REQ-PXL-563
- **Effects:** none
- **Limits:** limit.tilesets_per_sprite_max, limit.tile_dim_max, limit.tileset_name_max, limit.tileset_base_index_max, limit.authored_pixels_max
- **Generator:** gen.TilesetCreate
- **Payload:** `TilesetCreate { document: Id<Document>, sprite: Id<Sprite>, name: TilesetName, tile_width: u32, tile_height: u32, base_index: u32, user_data: UserData }`.
- **Result:** `TilesetReceipt` (§12): `tileset` is the new id, `tile_count` is 1.
- **Errors:** err:sprite.not_found, err:tileset.name_taken, err:tileset.invalid_name, err:tileset.invalid_tile_size, err:tileset.invalid_property, err:tileset.limit_exceeded, err:sprite.pixel_budget_exceeded, err:document.not_found, err:validate.id_exhausted
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.sprite.new_tilemap` (via the form, panel or submenu it opens) and the tileset panel `ui:panel.tilesets`, whose mode groups `ui:panel.tilesets.tile_edit_mode` and `ui:panel.tilesets.tileset_edit_mode` (`tilesets.md` §4.3, no keyboard chord); MCP `tileset_create`; CLI `eidovra tileset create`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `tileset_name_taken(State, Document, Sprite, Name)` | `err:tileset.name_taken` | `REQ-PXL-560` |
| 4 | `str.byte_len(Name) < 1 or str.byte_len(Name) > limit.tileset_name_max` | `err:tileset.invalid_name` | `REQ-PXL-560` |
| 5 | `TileWidth < 1 or TileWidth > limit.tile_dim_max or TileHeight < 1 or TileHeight > limit.tile_dim_max` | `err:tileset.invalid_tile_size` | `REQ-PXL-561` |
| 6 | `BaseIndex > limit.tileset_base_index_max` | `err:tileset.invalid_property` | `REQ-PXL-563` |
| 7 | `tilesets_in_sprite(State, Document, Sprite) >= limit.tilesets_per_sprite_max` | `err:tileset.limit_exceeded` | `REQ-PXL-560` |
| 8 | `sprite.authored_pixels_with(State, Document, Sprite, TileWidth * TileHeight) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 9 | `id.exhausted(State, Replica, 1)` | `err:validate.id_exhausted` | `REQ-PXL-401` |
| 10 | `true` | `ok(tileset.created_state(State, Replica, Document, Sprite, Name, TileWidth, TileHeight, BaseIndex, UserData), tileset.created_receipt(State, Replica, Document, Sprite), [])` | `REQ-PXL-560`, `REQ-PXL-561` |

Row 9 is the id check of `sprite.md` section 1: `id.exhausted(State, Replica, N)` holds when the counter of `Replica` plus `N` minus one reaches `limit.id_counter_max`. The new tileset takes one id; tile 0 is an index of the tileset, not an entity with an id.

The payload fields are `Document`, `Sprite`, `Name`, `TileWidth`, `TileHeight`, `BaseIndex` and `UserData`; `State` and `Replica` are as in `cmd:tilemap.create`. The document and sprite checks come first (AC-PXL-497.2), then the other checks in the order of the `Errors` field. Tile 0 is part of every new tileset, so the budget of row 8 counts one tile area (REQ-PXL-499).

```noema gen.TilesetCreate
def gen.TilesetCreate :: u64 -> u64 -> id(document) -> id(sprite) -> tileset_create.
gen.TilesetCreate(Seed, Case, Document, Sprite) :=
    TilesetCreate(Document, Sprite,
                  TilesetName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.tileset_name_max))),
                  rand.range(seed.derive(Seed, "tile_width"), Case, 1, limit.tile_dim_max),
                  rand.range(seed.derive(Seed, "tile_height"), Case, 1, limit.tile_dim_max),
                  rand.range(seed.derive(Seed, "base"), Case, 0, limit.tileset_base_index_max),
                  UserData()).
```

The generator draws only valid tile sizes (each side 1 to 256, so the tile area is within `limit.tileset_area_max`) and a base index in range, which AC-PXL-560.1 needs for its 500 created tilesets.


### cmd:tileset.delete — Delete a tileset

- **Satisfies:** REQ-PXL-562
- **Gating:** REQ-PXL-497, REQ-PXL-562
- **Effects:** none
- **Limits:** none
- **Payload:** `TilesetDelete { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset> }`.
- **Result:** `TilesetReceipt`.
- **Errors:** err:sprite.not_found, err:tileset.not_found, err:tileset.in_use, err:document.not_found
- **Undo:** Undoable as one entry: restores the tileset with its id and tiles.
- **Surfaces:** UI: `ui:panel.tilesets` context menu; MCP `tileset_delete`; CLI `eidovra tileset delete`.

**Semantics.** A tileset referenced by a tilemap layer is refused (`err:tileset.in_use`). A tileset with no layer is removed with its tiles.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `\+ tileset.exists(State, Document, Sprite, Tileset)` | `err:tileset.not_found` | `REQ-PXL-562` |
| 4 | `tileset_in_use(State, Document, Sprite, Tileset)` | `err:tileset.in_use` | `AC-PXL-562.1` |
| 5 | `true` | `ok(tileset.removed_state(State, Document, Sprite, Tileset), tileset.removed_receipt(State, Document, Sprite, Tileset), [])` | `REQ-PXL-562` |

The payload fields are `Document`, `Sprite` and `Tileset`. A tileset with no layer is removed with its tiles; the undo entry restores it with its id (Undo line).


### cmd:tileset.set_properties — Set name, base index and user data

- **Satisfies:** REQ-PXL-563
- **Gating:** REQ-PXL-497, REQ-PXL-560, REQ-PXL-563
- **Effects:** none
- **Limits:** limit.tileset_name_max, limit.tileset_base_index_max
- **Generator:** gen.TilesetSetProperties
- **Payload:** `TilesetSetProperties { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset>, patch: TilesetPatch }` (§12) with `name`, `base_index`, `user_data`. Tile size is not in the patch.
- **Result:** `TilesetReceipt`.
- **Errors:** err:sprite.not_found, err:tileset.not_found, err:tileset.name_taken, err:tileset.invalid_name, err:tileset.invalid_property, err:document.not_found
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:panel.properties` of a tileset; MCP `tileset_set_properties`; CLI `eidovra tileset set`.

**Semantics.** Changing the tile size is not a patch: it is refused by the type (no field) and a decoder that receives one returns `err:tileset.invalid_property`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `\+ tileset.exists(State, Document, Sprite, Tileset)` | `err:tileset.not_found` | `REQ-PXL-563` |
| 4 | `patch_has_name(Patch) and tileset_name_taken_by_other(State, Document, Sprite, Tileset, patch_name(Patch))` | `err:tileset.name_taken` | `REQ-PXL-560` |
| 5 | `patch_has_name(Patch) and (str.byte_len(patch_name(Patch)) < 1 or str.byte_len(patch_name(Patch)) > limit.tileset_name_max)` | `err:tileset.invalid_name` | `REQ-PXL-560` |
| 6 | `payload_has_tile_size(Patch) or (patch_has_base_index(Patch) and patch_base_index(Patch) > limit.tileset_base_index_max)` | `err:tileset.invalid_property` | `REQ-PXL-563` |
| 7 | `true` | `ok(tileset.patched_state(State, Document, Sprite, Tileset, Patch), tileset.receipt(State, Document, Sprite, Tileset), [])` | `REQ-PXL-563` |

The payload is `TilesetSetProperties { document, sprite, tileset, patch }`. The patch has no tile-size field, so a payload that carries one is `err:tileset.invalid_property` (Semantics of this command); row 6 tests that. Setting a tileset to the name it already has is not a clash: row 4 tests the other tilesets of the sprite (`tileset_name_taken_by_other`), which is the reading of "unique within the sprite" in the type comment of `type:Tileset`.

```noema gen.TilesetSetProperties
def gen.TilesetSetProperties :: u64 -> u64 -> id(document) -> id(sprite) -> id(tileset) -> tileset_set_properties.
gen.TilesetSetProperties(Seed, Case, Document, Sprite, Tileset) :=
    TilesetSetProperties(Document, Sprite, Tileset,
        TilesetPatch(Some(TilesetName(str.printable_ascii(seed.derive(Seed, "name"), Case, rand.range(seed.derive(Seed, "name_len"), Case, 1, limit.tileset_name_max)))),
                     Some(rand.range(seed.derive(Seed, "base"), Case, 0, limit.tileset_base_index_max)),
                     None())).
```


### cmd:tileset.write_tile — Write the pixels of a tile

- **Satisfies:** REQ-PXL-564, REQ-PXL-565
- **Gating:** REQ-PXL-497, REQ-PXL-499, REQ-PXL-560, REQ-PXL-564, REQ-PXL-565, REQ-PXL-566
- **Effects:** none
- **Limits:** limit.tileset_tiles_max, limit.tileset_area_max, limit.authored_pixels_max
- **Payload:** `TilesetWriteTile { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset>, index: u32, pixels: PixelBuffer, mode: TilesetEditMode, cell: Option<CellRef> }`. `cell` names the
  tilemap cell to re-point in `Auto` and `Stack` (§5.1).
- **Result:** `TilesetReceipt` (§12) with `index` set to the tile index written or appended.
- **Errors:** err:sprite.not_found, err:tileset.not_found, err:tileset.tile_not_found, err:tileset.empty_tile_write, err:tileset.tile_size_mismatch, err:tileset.limit_exceeded, err:tileset.cell_required, err:tileset.cell_not_allowed, err:draw.color_mode_mismatch (part A code: pixels of another colour mode), err:tilemap.cell_out_of_range, err:layer.locked, err:sprite.pixel_budget_exceeded, err:document.not_found
- **Undo:** Undoable as one entry: restores the tile table and every re-pointed cell.
- **Surfaces:** UI: tile editor in `ui:panel.tilesets` (DrawPixels mode); MCP `tileset_write_tile`; CLI `eidovra tileset write-tile`.

**Semantics.** `index = 0` is refused (`err:tileset.empty_tile_write`) in every mode. `Manual` requires `index < len` and `cell` = None. `Auto` and `Stack`
require `cell` = Some and ignore `index`; they append or reuse. `Stack` never reuses. After a successful `Auto` write, the compaction of §5.2 runs in the
same entry.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `\+ tileset.exists(State, Document, Sprite, Tileset)` | `err:tileset.not_found` | `REQ-PXL-564` |
| 4 | `mode_is_manual(Mode) and Index >= tileset_tile_count(State, Document, Sprite, Tileset)` | `err:tileset.tile_not_found` | `REQ-PXL-564` |
| 5 | `Index == 0` | `err:tileset.empty_tile_write` | `REQ-PXL-565`, `AC-PXL-565.1` |
| 6 | `pixel_width(Pixels) \== tile_width(State, Document, Sprite, Tileset) or pixel_height(Pixels) \== tile_height(State, Document, Sprite, Tileset)` | `err:tileset.tile_size_mismatch` | `REQ-PXL-560` |
| 7 | `appends_tile(State, Document, Sprite, Tileset, Mode, Pixels) and (tileset_tile_count(State, Document, Sprite, Tileset) >= limit.tileset_tiles_max or tileset_tile_area(State, Document, Sprite, Tileset) + tile_area_of(State, Document, Sprite, Tileset) > limit.tileset_area_max)` | `err:tileset.limit_exceeded` | `REQ-PXL-560` |
| 8 | `mode_repoints(Mode) and cell_absent(Cell)` | `err:tileset.cell_required` | `REQ-PXL-564` |
| 9 | `mode_is_manual(Mode) and cell_present(Cell)` | `err:tileset.cell_not_allowed` | `REQ-PXL-564` |
| 10 | `\+ pixel_value.in_mode(sprite_colour_mode(State, Document, Sprite), Pixels)` | `err:draw.color_mode_mismatch` | `ADR-0453` |
| 11 | `mode_repoints(Mode) and cell_present(Cell) and \+ tilemap.cell_in_range(State, Document, Sprite, Cell)` | `err:tilemap.cell_out_of_range` | `REQ-PXL-564` |
| 12 | `tileset_used_by_locked_layer(State, Document, Sprite, Tileset)` | `err:layer.locked` | `REQ-PXL-416` |
| 13 | `appends_tile(State, Document, Sprite, Tileset, Mode, Pixels) and sprite.authored_pixels_with(State, Document, Sprite, tile_area_of(State, Document, Sprite, Tileset)) > limit.authored_pixels_max` | `err:sprite.pixel_budget_exceeded` | `REQ-PXL-499` |
| 14 | `true` | `ok(tileset.written_state(State, Document, Sprite, Tileset, Index, Pixels, Mode, Cell), tileset.write_receipt(State, Document, Sprite, Tileset, Index, Mode, Cell), [])` | `REQ-PXL-564`, `REQ-PXL-565`, `REQ-PXL-566` |

The payload fields are `Document`, `Sprite`, `Tileset`, `Index`, `Pixels`, `Mode` (a `TilesetEditMode`) and `Cell` (an `Option<CellRef>`). The rows follow the order of the `Errors` field after the document, sprite and tileset checks. `Manual` changes only the tile at `Index`; `Auto` and `Stack` append or reuse a tile and re-point `Cell`, and in `Auto` the compaction of section 5.2 runs in the same entry (row 14, REQ-PXL-566). `appends_tile` is true for a `Stack` write, and for an `Auto` write that finds no equal tile. A write is refused before any change (section 5.1).




### 5.1 Cell and lock rules of write_tile

- `Manual`: `cell` must be None (`err:tileset.cell_not_allowed` otherwise), because no cell changes. `Auto` and `Stack`: `cell` must be Some
  (`err:tileset.cell_required` otherwise), and the named cell is re-pointed to the written tile. A write without a cell would leave an unreferenced tile,
  which compaction removes at once, so it is refused rather than defined (decision of this file).
- A write is refused with `err:layer.locked` when a locked tilemap layer uses the tileset (lock table, `structure/layers.md` §4.1), because its drawn output
  would change. The check comes before any change.
- A write that would add a tile counts its tile area against the pixel budget (`structure/sprite.md` REQ-PXL-499).

### cmd:tileset.remove_unused — Remove unreferenced tiles

- **Satisfies:** REQ-PXL-566
- **Gating:** REQ-PXL-497, REQ-PXL-566
- **Effects:** none
- **Limits:** none
- **Payload:** `TilesetRemoveUnused { document: Id<Document>, sprite: Id<Sprite>, tileset: Id<Tileset> }`.
- **Result:** `TilesetReceipt { tile_count }`.
- **Errors:** err:sprite.not_found, err:tileset.not_found, err:document.not_found
- **Undo:** Undoable as one entry.
- **Surfaces:** UI: `ui:menu.tileset.remove_unused`; MCP `tileset_remove_unused`; CLI `eidovra tileset compact`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ open_document.exists(State, Document)` | `err:document.not_found` | `AC-PXL-497.2` |
| 2 | `\+ sprite.exists(State, Document, Sprite)` | `err:sprite.not_found` | `REQ-PXL-400` |
| 3 | `\+ tileset.exists(State, Document, Sprite, Tileset)` | `err:tileset.not_found` | `REQ-PXL-566` |
| 4 | `true` | `ok(tileset.compacted_state(State, Document, Sprite, Tileset), tileset.compacted_receipt(State, Document, Sprite, Tileset), [])` | `REQ-PXL-566` |

The payload fields are `Document`, `Sprite` and `Tileset`. The state is the one of section 5.2: `compact(tileset, tilemaps)` removes every tile with index above 0 that no cell of a tilemap of the tileset references, and renumbers the rest.


### 5.2 Compaction rule

Compaction removes every tile with index `> 0` that no tilemap cell of any tilemap using the tileset references. The remaining tiles keep
their order and are renumbered `1, 2, ...`; every `TileCell` index is re-mapped through the same table, and flags are preserved. Index 0 is
never removed. The compaction is one function `compact(tileset, tilemaps) -> (tileset', index_map)`, pure and deterministic.

## 6. Queries

### type:TilesetQuery — Payload enum of the `tileset` namespace

- **Owner:** PXL

One variant per `qry:tileset.*` query of the specification, named by the camel-cased suffix of the query and in the order of the specification; the fields of a variant are the `Parameters` of the query (`traceability/mechanical-forms.md` section 3.2).

```rust
pub enum TilesetQuery {
    Get { sprite: Id<Sprite>, tileset: Id<Tileset> },
    Tile { sprite: Id<Sprite>, tileset: Id<Tileset>, index: u32 },
    List { sprite: Id<Sprite> },
}
```

### qry:tileset.get — Read a tileset

- **Satisfies:** REQ-PXL-567
- **Gating:** REQ-PXL-567
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, tileset: Id<Tileset> }`.
- **Result:** `TilesetInfo { id, name, tile_width, tile_height, base_index, tile_count, user_data, in_use_by: Vector<Id<Layer>> }`.
- **Errors:** err:sprite.not_found, err:tileset.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-PXL-567` |
| 2 | `\+ map.has(tilesets(sprite_of(State, Sprite)), Tileset)` | `err:tileset.not_found` | `REQ-PXL-567` |
| 3 | `true` | `ok(tileset.info_of(tileset_of(State, Sprite, Tileset), tilemap_users(State, Sprite, Tileset)))` | `REQ-PXL-567` |

The payload fields are `Sprite` and `Tileset`. Every tileset query reads the state and changes nothing (AC-PXL-567.1).


### qry:tileset.tile — Read one tile

- **Satisfies:** REQ-PXL-567
- **Gating:** REQ-PXL-567
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite>, tileset: Id<Tileset>, index: u32 }`.
- **Result:** `PixelBuffer` (a copy of the tile's pixels).
- **Errors:** err:sprite.not_found, err:tileset.not_found, err:tileset.tile_not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-PXL-567` |
| 2 | `\+ map.has(tilesets(sprite_of(State, Sprite)), Tileset)` | `err:tileset.not_found` | `REQ-PXL-567` |
| 3 | `Index >= tileset_tile_count(State, Sprite, Tileset)` | `err:tileset.tile_not_found` | `REQ-PXL-567` |
| 4 | `true` | `ok(tileset.tile_pixels(State, Sprite, Tileset, Index))` | `REQ-PXL-567` |

The payload fields are `Sprite`, `Tileset` and `Index`. The result is a copy of the stored pixels of the tile.


### qry:tileset.list — List tilesets

- **Satisfies:** REQ-PXL-567
- **Gating:** REQ-PXL-567
- **Limits:** none
- **Parameters:** `{ sprite: Id<Sprite> }`.
- **Result:** `Vector<TilesetInfo>` sorted by name bytes then id.
- **Errors:** err:sprite.not_found

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ map.has(sprites(State), Sprite)` | `err:sprite.not_found` | `REQ-PXL-567` |
| 2 | `true` | `ok(tileset.list_of(State, Sprite))` | `REQ-PXL-567` |

The payload field is `Sprite`. The list is sorted by name bytes, then by id (the `Result` line).


## 7. Requirements

### REQ-PXL-560 — A tileset has an empty tile zero

- **Statement:** Every tileset holds tile 0 as a fully transparent tile of its size, and holds no tile with a size other than its own.
- **Priority:** must

#### AC-PXL-560.1 — Empty tile zero

- **Criterion:** For 500 created tilesets and 1000 random write sequences, tile 0 is fully transparent and every tile has size `tile_width x tile_height` (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, pxl_tileset_create_case,
        holds(array.all([tileset_of(tileset.created_state(state(C), replica(C), document(C), sprite(C), name(C), tile_width(C), tile_height(C), base_index(C), user_data(C)),
                                    sprite(C), tileset(tileset.created_receipt(state(C), replica(C), document(C), sprite(C))))],
                        T => pixel_buffer.is_clear(array.get(tiles(T), 0))
                             and array.all(tiles(T), B => pixel_width(B) == tile_width(T) and pixel_height(B) == tile_height(T)))))
    & all(W, pxl_tile_write_sequence_case,
        holds(array.all([tileset_of(tileset.after_writes(state(W), writes(W)), sprite(W), tileset(W))],
                        T => pixel_buffer.is_clear(array.get(tiles(T), 0))
                             and array.all(tiles(T), B => pixel_width(B) == tile_width(T) and pixel_height(B) == tile_height(T))))).
evidence := [sampled(gen.TilesetCreateCase, 500), sampled(gen.TileWriteSequence, 1000)].
```

### REQ-PXL-561 — Tile size bounds

- **Statement:** Tile width and height are each 1..=256.
- **Priority:** must

#### AC-PXL-561.1 — Tile size bounds

- **Criterion:** Sizes 0, 1, 256, 257 in each dimension are accepted or refused exactly as stated, by table test.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(P, pxl_tile_size_probe,
        holds((cmd:tileset.create(document(P), sprite(P), name(P), tile_width(P), tile_height(P), base_index(P), user_data(P), replica(P), state(P))
               == Err("tileset.invalid_tile_size"))
              == (tile_width(P) < 1 or tile_width(P) > limit.tile_dim_max
                  or tile_height(P) < 1 or tile_height(P) > limit.tile_dim_max))).
evidence := exhaustive.
```

### REQ-PXL-562 — A used tileset cannot be deleted

- **Statement:** A tileset referenced by a tilemap layer is never deleted.
- **Priority:** must

#### AC-PXL-562.1 — In-use refusal

- **Criterion:** For 300 random layouts, deleting a tileset with a referencing layer returns `err:tileset.in_use` and changes nothing.
- **Verification:** property
- **Class:** exact

```formal
statement := all(L, pxl_tileset_in_use_case,
        holds(cmd:tileset.delete(document(L), sprite(L), tileset(L), state(L)) == Err("tileset.in_use"))).
evidence := sampled(gen.TilesetInUseLayout, 300).
```

### REQ-PXL-563 — Tileset properties exclude tile size

- **Statement:** A tileset's tile size changes only by creating a new tileset; no patch changes it.
- **Priority:** must

#### AC-PXL-563.1 — Tile size is fixed

- **Criterion:** For 300 random patches, tile width and height of the tileset are unchanged (zero tolerance).
- **Verification:** property
- **Class:** exact

```formal
statement := all(P, pxl_tileset_patch_case,
        holds(array.all([tileset_of(tileset.patched_state(state(P), document(P), sprite(P), tileset(P), patch(P)), sprite(P), tileset(P))],
                        T => tile_width(T) == tile_width(tileset_of(state(P), sprite(P), tileset(P)))
                             and tile_height(T) == tile_height(tileset_of(state(P), sprite(P), tileset(P)))))).
evidence := sampled(gen.TilesetPatchCase, 300).
```

### REQ-PXL-564 — Write modes produce the rules of §4.2

- **Statement:** `write_tile` in `Manual`, `Auto` and `Stack` produces the tile table and cell references of §4.2.
- **Priority:** must

#### AC-PXL-564.1 — Mode reference

- **Criterion:** For 1000 random write sequences in each mode, the tile table and cells equal a reference model of §4.2, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(W, pxl_tile_write_sequence_in_mode_case,
        holds(tileset.table_and_cells(tileset.after_writes(state(W), writes(W)), sprite(W), tileset(W))
              == tileset.mode_model(state(W), sprite(W), tileset(W), writes(W), mode(W)))).
evidence := sampled(gen.TileWriteSequenceInMode, 1000).
```

### REQ-PXL-565 — Tile zero is never written

- **Statement:** No command writes or removes tile 0, and no cell is re-pointed to a different tile in a way that changes its drawn image.
- **Priority:** must

#### AC-PXL-565.1 — Tile zero preserved

- **Criterion:** For 1000 random sequences, tile 0 is equal before and after every command; writing index 0 returns `err:tileset.empty_tile_write`.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_tileset_command_sequence_case,
        holds(array.all(tileset.tile_zero_after_each(state(Q), sprite(Q), tileset(Q), commands(Q)),
                        B => B == array.get(tiles(tileset_of(state(Q), sprite(Q), tileset(Q))), 0))))
    & all(W, pxl_write_index_zero_case,
        holds(cmd:tileset.write_tile(document(W), sprite(W), tileset(W), 0, pixels(W), mode(W), cell(W), state(W))
              == Err("tileset.empty_tile_write"))).
evidence := [sampled(gen.TilesetCommandSequence, 1000), sampled(gen.WriteIndexZero, 1000)].
```

### REQ-PXL-566 — Compaction keeps every drawn image

- **Statement:** Compaction removes only unreferenced tiles and every tilemap cell draws the same image before and after (§5.2).
- **Priority:** must

#### AC-PXL-566.1 — Drawn images unchanged

- **Criterion:** For 500 random tilemaps, the drawn image of every cell after compaction equals the image before (zero tolerance), and the tile count equals 1 plus the number of distinct referenced indices.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, pxl_compaction_case,
        holds(tileset.drawn_cells(tileset.compacted_state(state(T), document(T), sprite(T), tileset(T)), sprite(T), tileset(T))
                == tileset.drawn_cells(state(T), sprite(T), tileset(T))
              and array.len(tiles(tileset_of(tileset.compacted_state(state(T), document(T), sprite(T), tileset(T)), sprite(T), tileset(T))))
                == 1 + array.len(tileset.referenced_indices(state(T), sprite(T), tileset(T))))).
evidence := sampled(gen.CompactionCase, 500).
```

### REQ-PXL-567 — Tileset queries

- **Statement:** Tileset queries are pure and report the stored state.
- **Priority:** must

#### AC-PXL-567.1 — Query purity

- **Criterion:** For 500 random states, every tileset query leaves the state and history unchanged, zero tolerance.
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, pxl_tileset_query_case,
        (qry.after(state(Q), query(Q)) ~~ state(Q))
        & holds(pxl.history_length(qry.after(state(Q), query(Q)), document(Q)) == pxl.history_length(state(Q), document(Q)))).
evidence := sampled(gen.TilesetQueryCase, 500).
```

### REQ-PXL-568 — Tile references map a cell to its drawn image by the flag table

- **Statement:** The image drawn by a `TileCell` is the tile's pixels transformed by §3.1 and §3.2: the flags are applied in the order DIAGONAL, FLIP_X,
  FLIP_Y, and the four rotations of §3.2 are exactly the flag combinations of that table. A cell with DIAGONAL on a non-square tileset is refused (§3.3).
- **Priority:** must

#### AC-PXL-568.1 — Flag table equals pixel rotation for every square size

- **Criterion:** For every square tile size 1..=32, every combination of the three flags (8 combinations) and 200 random pixel buffers of that size, the drawn image
  equals the reference transform of §3.1 and §3.2 pixel by pixel; the four flag sets that rotate clockwise 0, 90, 180 and 270 equal the clockwise rotation of the
  tile (zero tolerance).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := (all(N, u8, holds(1 =< N and N =< 32)
              => all(F, pxl_tile_flag_set,
                     holds(array.all(pxl.tile_buffers(N, 200),
                                     B => tile.drawn(B, F) == tile.transformed(B, diagonal(F), flip_x(F), flip_y(F)))))))
    & (all(N, u8, holds(1 =< N and N =< 32)
              => holds(array.all(pxl.tile_buffers(N, 200),
                                 B => tile.drawn(B, pxl.rotation_flags(0)) == B
                                      and tile.drawn(B, pxl.rotation_flags(90)) == image.rotate_cw(B, 1)
                                      and tile.drawn(B, pxl.rotation_flags(180)) == image.rotate_cw(B, 2)
                                      and tile.drawn(B, pxl.rotation_flags(270)) == image.rotate_cw(B, 3))))).
evidence := [exhaustive, exhaustive].
```

#### AC-PXL-568.2 — Diagonal on a non-square tileset is refused

- **Criterion:** For every non-square tile size with both dimensions in 1..=32 and every cell with DIAGONAL set, `cmd:tilemap.set_cells` returns
  `err:tilemap.non_square_transform` and changes no cell; flip-only cells on the same tileset are accepted (zero tolerance).
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(C, pxl_diagonal_write_case,
        holds(cmd:tilemap.set_cells(document(C), sprite(C), tilemap(C), rect(C), cells(C), state(C)) == Err("tilemap.non_square_transform")))
    & all(C, pxl_flip_only_write_case,
        holds(not_err(cmd:tilemap.set_cells(document(C), sprite(C), tilemap(C), rect(C), cells(C), state(C)), "tilemap.non_square_transform"))).
evidence := [exhaustive, exhaustive].
```

## 8. Invariants

### INV-PXL-405 — Tile table shape

- **Statement:** `tiles[0]` is fully transparent; every tile has size `tile_width x tile_height`; `tiles.len() <= 65536`.
- **Verification:** property

```formal
statement := all(T, tileset,
        holds(pixel_buffer.is_clear(array.get(tiles(T), 0))
              and array.all(tiles(T), B => pixel_width(B) == tile_width(T) and pixel_height(B) == tile_height(T))
              and array.len(tiles(T)) =< limit.tileset_tiles_max)).
evidence := universal.
```

### INV-PXL-406 — Tile transform validity

- **Statement:** A cell with `DIAGONAL` is never stored on a non-square tileset.
- **Verification:** property

```formal
statement := all(M, pxl_tilemap_case,
        holds(array.all(cells(M),
                        C => (\+ tile_cell.diagonal(C)) or tile_width(tileset_of_owning_layer(M)) == tile_height(tileset_of_owning_layer(M))))).
evidence := universal.
```

## 9. Flip and rotation tests

### TEST-PXL-566 — Rotation table equals pixel rotation
- **Verifies:** AC-PXL-568.1, AC-PXL-568.2, INV-PXL-406
- **Method:** For sizes 1..=32 (square), each of the four rotations on random pixels equals the reference clockwise rotation, zero tolerance; the non-square refusal table of AC-PXL-568.2.

## 10. Tests

### TEST-PXL-560 — Empty tile and tile sizes
- **Verifies:** AC-PXL-560.1, AC-PXL-561.1, INV-PXL-405
- **Method:** Property test over created tilesets and table test over sizes.

### TEST-PXL-561 — In-use deletion
- **Verifies:** AC-PXL-562.1
- **Method:** 300 random layouts.

### TEST-PXL-562 — Tile size is fixed
- **Verifies:** AC-PXL-563.1
- **Method:** 300 random patches.

### TEST-PXL-563 — Write mode reference
- **Verifies:** AC-PXL-564.1, AC-PXL-565.1
- **Method:** 1000 random write sequences per mode against the reference model.

### TEST-PXL-564 — Compaction equivalence
- **Verifies:** AC-PXL-566.1
- **Method:** 500 random tilemaps with image comparison before and after.

### TEST-PXL-565 — Tileset queries purity
- **Verifies:** AC-PXL-567.1
- **Method:** 500 random states with history comparison.

## 11. Limits

| Quantity | Limit | Error |
|---|---|---|
| Tilesets per sprite | 256 | `err:tileset.limit_exceeded` |
| Tiles per tileset | 65536 (including tile 0) | `err:tileset.limit_exceeded` |
| Tile area per tileset (`tile_width x tile_height x tiles.len()`) | 16,777,216 pixels | `err:tileset.limit_exceeded` |
| Authored pixels per sprite, tile areas included | 67,108,864 pixels (`structure/sprite.md` REQ-PXL-499) | `err:sprite.pixel_budget_exceeded` |
| Tile width and height | 1..=256 | `err:tileset.invalid_tile_size` |
| Base index | 0..=65535 | `err:tileset.invalid_property` |

The tile-area limit makes the largest tileset (256 x 256 pixels by 65536 tiles, about 4.3 x 10^9 pixels) impossible: a tileset holds at most
16,777,216 pixels of tiles, so the other limits are reachable only within it (`structure/sprite.md` REQ-PXL-499).

## 12. Types of this file

### type:TileEditMode

- **Owner:** PXL

```rust
pub enum TileEditMode { DrawPixels, DrawTiles }   // session; tilemap-edit.md §2
```

### type:TilesetEditMode

- **Owner:** PXL

```rust
pub enum TilesetEditMode { Manual, Auto, Stack }  // session; the default is Auto (§4.2)
```

### type:TilesetPatch

- **Owner:** PXL

```rust
pub struct TilesetPatch {
    pub name: Option<TilesetName>,
    pub base_index: Option<u32>,      // 0..=65535
    pub user_data: Option<UserData>,
}
```

### type:TilesetReceipt

- **Owner:** PXL

```rust
pub struct TilesetReceipt {
    pub tileset: Option<Id<Tileset>>,   // None for a write that adds no tileset
    pub tile_count: u32,                // tiles after the command, including tile 0
    pub index: Option<u32>,             // write_tile: the tile index written or appended
}
```

### type:TilesetInfo

- **Owner:** PXL

```rust
pub struct TilesetInfo {
    pub id: Id<Tileset>,
    pub name: TilesetName,
    pub tile_width: u32,
    pub tile_height: u32,
    pub base_index: u32,
    pub tile_count: u32,
    pub user_data: UserData,
    pub in_use_by: Vector<Id<Layer>>,   // tilemap layers that use the tileset
}
```

## 13. Generated cases of the criteria

The records the generators of the criteria of this file produce; each is one generated case, drawn by the `gen.*` named in the criterion.

### type:PxlTilesetCreateCase

- **Owner:** PXL

```rust
/// A `cmd:tileset.create` (AC-PXL-560.1).
pub struct PxlTilesetCreateCase {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub name: TilesetName,
    pub tile_width: u32,
    pub tile_height: u32,
    pub base_index: u32,
    pub user_data: UserData,
}
```

### type:PxlTileWriteSequenceCase

- **Owner:** PXL

```rust
/// A sequence of tile writes applied to a tileset (AC-PXL-560.1).
pub struct PxlTileWriteSequenceCase {
    pub state: AppState,
    pub writes: Vec<TilesetCommand>,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
}
```

### type:PxlTileSizeProbe

- **Owner:** PXL

```rust
/// A `cmd:tileset.create` with a tile size, valid or not (AC-PXL-561.1).
pub struct PxlTileSizeProbe {
    pub state: AppState,
    pub replica: ReplicaId,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub name: TilesetName,
    pub tile_width: u32,
    pub tile_height: u32,
    pub base_index: u32,
    pub user_data: UserData,
}
```

### type:PxlTilesetInUseCase

- **Owner:** PXL

```rust
/// A tileset used by a tilemap layer, for `cmd:tileset.delete` (AC-PXL-562.1).
pub struct PxlTilesetInUseCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
}
```

### type:PxlTilesetPatchCase

- **Owner:** PXL

```rust
/// A `cmd:tileset.set_properties` patch (AC-PXL-563.1).
pub struct PxlTilesetPatchCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
    pub patch: TilesetPatch,
}
```

### type:PxlTileWriteSequenceInModeCase

- **Owner:** PXL

```rust
/// Tile writes applied in one tileset edit mode (AC-PXL-564.1).
pub struct PxlTileWriteSequenceInModeCase {
    pub state: AppState,
    pub writes: Vec<TilesetCommand>,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
    pub mode: TilesetEditMode,
}
```

### type:PxlTilesetCommandSequenceCase

- **Owner:** PXL

```rust
/// A sequence of tileset commands (AC-PXL-565.1).
pub struct PxlTilesetCommandSequenceCase {
    pub state: AppState,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
    pub commands: Vec<TilesetCommand>,
}
```

### type:PxlWriteIndexZeroCase

- **Owner:** PXL

```rust
/// A `cmd:tileset.write_tile` at index 0 (AC-PXL-565.1).
pub struct PxlWriteIndexZeroCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
    pub pixels: PixelBuffer,
    pub mode: TilesetEditMode,
    pub cell: Option<CellRef>,
}
```

### type:PxlCompactionCase

- **Owner:** PXL

```rust
/// A `cmd:tileset.remove_unused` of a tileset (AC-PXL-566.1).
pub struct PxlCompactionCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tileset: Id<Tileset>,
}
```

### type:PxlTilesetQueryCase

- **Owner:** PXL

```rust
/// A `tileset` query on a state (AC-PXL-567.1).
pub struct PxlTilesetQueryCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub query: TilesetQuery,
}
```

### type:PxlDiagonalWriteCase

- **Owner:** PXL

```rust
/// A `cmd:tilemap.set_cells` writing a diagonal flag on a non-square tileset (AC-PXL-568.2).
pub struct PxlDiagonalWriteCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tilemap: Id<Tilemap>,
    pub rect: CellRect,
    pub cells: Vec<TileCell>,
}
```

### type:PxlFlipOnlyWriteCase

- **Owner:** PXL

```rust
/// A `cmd:tilemap.set_cells` writing only horizontal and vertical flips on a non-square tileset (AC-PXL-568.2).
pub struct PxlFlipOnlyWriteCase {
    pub state: AppState,
    pub document: Id<Document>,
    pub sprite: Id<Sprite>,
    pub tilemap: Id<Tilemap>,
    pub rect: CellRect,
    pub cells: Vec<TileCell>,
}
```

### type:PxlTileFlagSet

- **Owner:** PXL

```rust
/// One of the 8 combinations of the three tile flags (AC-PXL-568.1).
pub struct PxlTileFlagSet {
    pub diagonal: bool,
    pub flip_x: bool,
    pub flip_y: bool,
}
```

### type:PxlTilemapCase

- **Owner:** PXL

```rust
/// A tilemap with the tileset of its layer (INV-PXL-406).
pub struct PxlTilemapCase {
    pub cells: Vec<TileCell>,
    pub tileset_of_owning_layer: Tileset,
}
```
