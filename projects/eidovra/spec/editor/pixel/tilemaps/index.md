# Tilemaps and tilesets: index

Owner: PXL (part C). Tilemaps are grids of tile references drawn from a tileset. A tilemap layer holds tilemap
cels; each cel holds a `Tilemap` entity; each tilemap layer has one `Tileset`.

## 1. Files

| File | Content |
|---|---|
| `tilesets.md` | `Tileset` entity, tile 0, base index, tile references (flip, rotate), the Manual, Auto and Stack modes, tileset commands and queries |
| `tilemap-edit.md` | `Tilemap` cells, `cmd:tilemap.*`, the tile edit mode, conversion of a transparent layer to a tilemap layer |

The types `Tilemap` and `TileCell` are defined in `../structure/types.md` §8. The tilemap layer kind and tilemap cel content are in
`../structure/types.md` §5 and §6.

## 2. Decisions

- Tile 0 is the empty tile, always present and never written (ADR-0464).
- A tile reference is one `u32` with an index and three flags; rotation is a combination of flags, never a bit (ADR-0464).
- Tile edit modes are session state, and every write names its tileset mode explicitly (ADR-0464).
- Compaction of unreferenced tiles is a pure function, and it preserves the drawn image of every cell (`tilesets.md` §5.2).
- A tilemap is owned by exactly one tilemap cel, created only by `cmd:tilemap.create` or `cmd:layer.convert_to_tilemap` (INV-PXL-407).

## 3. Relationship to the sprite grid

The sprite grid (`../structure/grid-guides.md`) is used only by `cmd:layer.convert_to_tilemap` and by the drawing of tile grids in the UI.
A tilemap has its own cell size from its tileset, so changing the sprite grid does not change an existing tilemap.

## 4. Limits

| Quantity | Limit | Where |
|---|---|---|
| Tilesets per sprite | 256 | `tilesets.md` §11 |
| Tiles per tileset, including tile 0 | 65536 | `tilesets.md` §11 |
| Tile width and height | 1..=256 | `tilesets.md` §11 |
| Tilemap width and height | 1..=4096 cells | `tilemap-edit.md` §8 |
| Tilemap cells | 16,777,216 | `tilemap-edit.md` §8 |
| Tile index | 0..=536,870,911 (29 bits), further limited by the tileset count | `types.md` §8 |
| Tile area per tileset | 16,777,216 pixels | `tilesets.md` §11 |
| Authored pixels per sprite, tile areas included | 67,108,864 pixels | `../structure/sprite.md` REQ-PXL-499 |

## References

- pixel editor Tilemap documentation: https://www.pixel-editor.org/docs/tilemap/ (fetched 2026-12-07).
- pixel editor file format specification (tilemap masks, tileset flags): https://github.com/pixel-editor/pixel-editor/blob/main/docs/pxl-file-specs.md (fetched 2026-12-07; the flip and rotate bit values are not stated there and are Eidovra's encoding, ADR-0464).
