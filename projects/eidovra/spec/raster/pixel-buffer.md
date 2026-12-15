# Pixel buffers: tiles, storage, structural sharing

Owner: RAS. Scope: the persistent pixel grid that holds every raster cel, layer, mask and
palette-indexed image. Value types (`Rgba8`, `Gray8`, `PaletteIndex`, `ColorMode`) and the canonical
form of values are in `colour-modes.md`. Compositing is in `compositing.md`. Palette index remapping
is in `palette.md`.

## 6. Data structures

Constants, all `pub const` in the `raster` crate:

```rust
pub const TILE_SIDE: u32 = 64;                    // pixels per tile side
pub const TILE_PIXELS: usize = 4096;              // 64 * 64
pub const PIXEL_COORD_MIN: i32 = -(1 << 30);      // inclusive
pub const PIXEL_COORD_MAX: i32 = (1 << 30) - 1;   // inclusive
pub const MAX_TILES_PER_BUFFER: usize = 65_536;
pub const RAW_DIMENSION_MAX: u32 = 65_535;        // per axis, for from_raw and to_raw
pub const RAW_BYTES_MAX: usize = 268_435_456;     // 2^28 bytes: the largest to_raw output (256 MiB, fits wasm32 with headroom)
```

Payload sizes: RGBA tile 16 384 bytes (4 bytes times 4096), Grayscale tile 8 192 bytes (2 bytes times
4096), Indexed tile 4 096 bytes (1 byte times 4096). A buffer of `MAX_TILES_PER_BUFFER` fully populated
RGBA tiles holds 1 GiB of tile payload.

### type:TileCoord

- **Owner:** RAS

Tile address. Tile `(tx, ty)` covers pixels `x` in `[tx*64, tx*64+64)` and `y` in `[ty*64, ty*64+64)`.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct TileCoord {
    pub tx: i32,
    pub ty: i32,
}
```

### type:Tile

- **Owner:** RAS

Immutable tile content, always held as `Arc<Tile>`. Row-major: the pixel at local `(lx, ly)` is at
index `ly * 64 + lx`. The variant matches the buffer's `ColorMode` (INV-RAS-002).

```rust
pub enum Tile {
    Rgba(Box<[Rgba8; TILE_PIXELS]>),
    Gray(Box<[Gray8; TILE_PIXELS]>),
    Indexed(Box<[PaletteIndex; TILE_PIXELS]>),
}
```

### type:PixelValue

- **Owner:** RAS

A pixel value of one colour mode. Its variant must equal the buffer's mode.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PixelValue {
    Rgba(Rgba8),
    Gray(Gray8),
    Indexed(PaletteIndex),
}
```

### type:RasterRect

- **Owner:** RAS

Half-open pixel rectangle `[x, x+w) x [y, y+h)`. Every operation that takes a `RasterRect` requires
`w >= 1`, `h >= 1`, and `x + w - 1` and `y + h - 1` inside the coordinate range, evaluated in `i64`.
Otherwise the result is `err:raster.invalid_rect`.

```rust
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RasterRect {
    pub x: i32,
    pub y: i32,
    pub w: u32,
    pub h: u32,
}
```

### type:PixelBuffer

- **Owner:** RAS

Persistent pixel grid. Unbounded within the coordinate range; absent tiles hold the empty value of
the mode. Fields are private. The only constructors are `PixelBuffer::empty` and the functions of §7,
so the invariants of §12 cannot be bypassed.

```rust
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PixelBuffer {
    mode: ColorMode,                            // fixes the mode of every pixel and tile
    width: u32,                                 // the authored width in pixels (ADR-1171, decision D2)
    height: u32,                                // the authored height in pixels (ADR-1171, decision D2)
    tiles: imbl::OrdMap<TileCoord, Arc<Tile>>,  // only tiles with a non-empty pixel are present
}
```

`ColorMode` is defined in `colour-modes.md` §6. `imbl::OrdMap` is the ordered persistent map of
ADR-0009; a `HashMap` is not used. `width` and `height` are the size of the buffer: the rectangle `0 .. width` by
`0 .. height` is its authored area (ADR-1171, decision D2). A constructor sets them and the functions of §7 that
return a new buffer keep them. A write (`set`, `with_tile`, `fill_rect`) of a non-empty pixel outside that rectangle
returns `raster.out_of_bounds`; a write never changes the size, and a stored buffer whose tile holds a non-empty pixel
outside the size is not canonical (ADR-1171, decision D6; §8.6).

## 7. Public interface (pure functions)

| Function | Input | Output | Errors |
|---|---|---|---|
| `PixelBuffer::empty(mode, width, height)` | `ColorMode`, `u32`, `u32` | empty buffer of that size, zero tiles | none |
| `width(&self)` | none | `u32` | none |
| `height(&self)` | none | `u32` | none |
| `mode(&self)` | none | `ColorMode` | none |
| `get(&self, x, y)` | `i32, i32` | `PixelValue` (empty value outside stored tiles) | `raster.coord_out_of_range` |
| `set(&self, x, y, v)` | coordinates, `PixelValue` | new buffer | `raster.coord_out_of_range`, `raster.out_of_bounds`, `raster.mode_mismatch` |
| `tile(&self, c)` | `TileCoord` | `Option<Arc<Tile>>` (a clone of the stored Arc) | none |
| `with_tile(&self, c, t)` | `TileCoord`, `Option<Arc<Tile>>` | new buffer; `None` removes the tile | `raster.coord_out_of_range`, `raster.out_of_bounds`, `raster.mode_mismatch`, `raster.tile_limit_exceeded` |
| `bounds(&self)` | none | `Option<RasterRect>`; `None` when no tile is stored | none |
| `fill_rect(&self, r, v)` | `RasterRect`, `PixelValue` | new buffer | `raster.invalid_rect`, `raster.coord_out_of_range`, `raster.out_of_bounds`, `raster.mode_mismatch`, `raster.tile_limit_exceeded` |
| `from_raw(mode, w, h, bytes)` | `ColorMode`, `u32`, `u32`, `&[u8]` | buffer with origin at `(0, 0)` | `raster.invalid_rect`, `raster.dimension_limit`, `raster.buffer_length_mismatch`, `raster.tile_limit_exceeded` |
| `to_raw(&self, r)` | `RasterRect` | `Vec<u8>`, row-major, bytes per pixel per mode | `raster.invalid_rect`, `raster.dimension_limit`, `raster.area_limit_exceeded` |
| `remap_indices(&self, map)` | `&PaletteIndexMap` (`palette.md` §6.4) | new Indexed buffer | `raster.mode_mismatch`, `palette.index_out_of_range`, `raster.index_unmapped` |
| `non_empty_tile_count(&self)` | none | `usize` | none |

Raw byte layouts (little-endian is not relevant; every field is one byte): RGBA is `r, g, b, a`
(4 bytes per pixel); Grayscale is `v, a` (2 bytes); Indexed is `i` (1 byte).

`to_raw` checks, before any allocation, in this order: `r.w > RAW_DIMENSION_MAX` or `r.h > RAW_DIMENSION_MAX`
returns `raster.dimension_limit`; then `r.w * r.h * bytes_per_pixel > RAW_BYTES_MAX` (computed in `u64`) returns
`raster.area_limit_exceeded`. A 65 535 x 65 535 request in any mode fails with `raster.area_limit_exceeded` and
allocates nothing (AC-RAS-006.3).

The filled buffer `pixel_buffer.filled(Mode, Size, V)` is the buffer whose pixels in the rectangle `0 .. width(Size)` by `0 .. height(Size)`
hold `V` and whose other pixels hold the empty value (`PixelBuffer::empty(mode, width(Size), height(Size))` followed by `fill_rect` of that rectangle, §8.3). Filling with the empty
value gives the empty buffer, as §8.3 states. Tiles are 64 by 64 pixels (§6), the tile at `(tx, ty)` covers pixels `tx * 64 ..` and `ty * 64 ..`, and every tile
that meets the rectangle holds at least its pixel `(0, 0)` or another covered pixel, so every such tile is stored (INV-RAS-001). The tile count is
`(width - 1) / 64 + 1` in each axis. `V` is a value of `Mode`: the callers refuse another variant before the call (`sprite.background_mismatch`, `layers.md`/`cels.md`), so the mode arms that do not match `V` are unreachable.

```noema pixel_buffer
def color_mode.empty_value :: color_mode -> pixel_value.
color_mode.empty_value(M) :=
    case(M, [ Rgba() => Rgba(Rgba8(0, 0, 0, 0)), Grayscale() => Gray(Gray8(0, 0)), Indexed(T) => Indexed(T) ]).

def pixel_buffer.tile_count_x :: sprite_size -> int.
pixel_buffer.tile_count_x(Size) := (width(Size) - 1) / 64 + 1.

def pixel_buffer.tile_count_y :: sprite_size -> int.
pixel_buffer.tile_count_y(Size) := (height(Size) - 1) / 64 + 1.

def pixel_buffer.covered :: sprite_size -> int -> int -> int -> bool.
pixel_buffer.covered(Size, TX, TY, I) :=
    X is TX * 64 + (I rem 64),
    Y is TY * 64 + (I / 64),
    ( X < width(Size) -> Y < height(Size) ; false ).

def pixel_buffer.rgba_at :: sprite_size -> int -> int -> rgba8 -> int -> rgba8.
pixel_buffer.rgba_at(Size, TX, TY, C, I) :=
    ( pixel_buffer.covered(Size, TX, TY, I) -> C ; Rgba8(0, 0, 0, 0) ).

def pixel_buffer.gray_at :: sprite_size -> int -> int -> gray8 -> int -> gray8.
pixel_buffer.gray_at(Size, TX, TY, C, I) :=
    ( pixel_buffer.covered(Size, TX, TY, I) -> C ; Gray8(0, 0) ).

def pixel_buffer.indexed_at :: sprite_size -> int -> int -> palette_index -> palette_index -> int -> palette_index.
pixel_buffer.indexed_at(Size, TX, TY, C, T, I) :=
    ( pixel_buffer.covered(Size, TX, TY, I) -> C ; T ).

def pixel_buffer.tile_of :: color_mode -> sprite_size -> pixel_value -> int -> int -> tile.
pixel_buffer.tile_of(M, Size, V, TX, TY) :=
    case(V,
         [ Rgba(C) => Rgba(array.tabulate(4096, pixel_buffer.rgba_at(Size, TX, TY, C)))
         , Gray(C) => Gray(array.tabulate(4096, pixel_buffer.gray_at(Size, TX, TY, C)))
         , Indexed(C) => Indexed(array.tabulate(4096, pixel_buffer.indexed_at(Size, TX, TY, C, pixel_buffer.transparent(M)))) ]).

def pixel_buffer.transparent :: color_mode -> palette_index.
pixel_buffer.transparent(M) := case(M, [ Indexed(T) => T, _ => PaletteIndex(0) ]).

def pixel_buffer.add_tile :: color_mode -> sprite_size -> pixel_value -> int -> map(tile_coord, tile) -> int -> map(tile_coord, tile).
pixel_buffer.add_tile(M, Size, V, NX, Acc, K) :=
    map.insert(Acc, TileCoord(K rem NX, K / NX), pixel_buffer.tile_of(M, Size, V, K rem NX, K / NX)).

def pixel_buffer.filled :: color_mode -> sprite_size -> pixel_value -> pixel_buffer.
pixel_buffer.filled(M, Size, V) :=
    ( V == color_mode.empty_value(M) -> PixelBuffer(M, width(Size), height(Size), map.empty())
    ; PixelBuffer(M, width(Size), height(Size), array.fold(pixel_buffer.add_tile(M, Size, V, pixel_buffer.tile_count_x(Size)), map.empty(),
                               array.range(0, pixel_buffer.tile_count_x(Size) * pixel_buffer.tile_count_y(Size)))) ).

def pixel_buffer.area :: pixel_buffer -> int.
pixel_buffer.area(B) := case(B, [ PixelBuffer(_, W, H, _) => W * H ]).
```

## 8. Functional transformations and algorithms

### 8.1 Coordinate mapping

For pixel `(x, y)` in the coordinate range:

```
tx = x.div_euclid(64)        // floor(x / 64), correct for negative x
ty = y.div_euclid(64)
lx = x.rem_euclid(64)        // 0..=63
ly = y.rem_euclid(64)
local index = ly * 64 + lx   // 0..=4095
```

The mapping `(x, y) -> (TileCoord, local index)` is a bijection onto the set of valid coordinates.
Extreme values: `PIXEL_COORD_MIN` maps to tile `-2^24` with local `0`; `PIXEL_COORD_MAX` maps to tile
`2^24 - 1` with local `63`.

```noema ras.pixel_at
def ras.tile_x :: int -> int.
ras.tile_x(X) := (X - ras.rem_euclid(X, 64)) / 64.

def ras.tile_y :: int -> int.
ras.tile_y(Y) := (Y - ras.rem_euclid(Y, 64)) / 64.

def ras.local_index :: int -> int -> int.
ras.local_index(X, Y) := ras.rem_euclid(Y, 64) * 64 + ras.rem_euclid(X, 64).

def ras.empty_value :: color_mode -> pixel_value.
ras.empty_value(M) :=
    case(M, [ Rgba() => Rgba(Rgba8(0, 0, 0, 0))
            , Grayscale() => Gray(Gray8(0, 0))
            , Indexed(T) => Indexed(T) ]).

def ras.tile_value :: tile -> int -> pixel_value.
ras.tile_value(T, I) :=
    case(T, [ Rgba(Px) => Rgba(array.at(Px, I))
            , Gray(Gr) => Gray(array.at(Gr, I))
            , Indexed(Ix) => Indexed(array.at(Ix, I)) ]).

def ras.pixel_at :: pixel_buffer -> int -> int -> pixel_value.
ras.pixel_at(Buf, X, Y) :=
    case(map.find(tiles(Buf), TileCoord(ras.tile_x(X), ras.tile_y(Y))),
         [ Some(T) => ras.tile_value(T, ras.local_index(X, Y))
         , None() => ras.empty_value(mode(Buf)) ]).
```

### 8.2 Point write with structural sharing

`set(x, y, v)`:

1. Check the coordinates against the coordinate range (`raster.coord_out_of_range`), then against `0 .. width` by
   `0 .. height` of `self` (`raster.out_of_bounds`, ADR-1171 decision D6), and check the variant of `v` against
   `self.mode`. Any `PaletteIndex` value `0..=255` is valid in an Indexed buffer.
2. Canonicalise `v` with `colour-modes.md` §8.1.
3. Let `c` be the tile coordinate of `(x, y)` and `old = self.tiles.get(c)`.
4. If the canonical value equals the current value of the pixel (`old` absent and the value is the
   empty value, or `old` present and its pixel equals the value), return `self.clone()`. No tile is
   allocated.
5. Build `new_pixels`: clone the array of `old` if present, otherwise fill with the empty value.
   Write the canonical value at the local index.
6. If `new_pixels` equals the empty value at every index, the new buffer is `self.tiles.without(c)`.
   Otherwise it is `self.tiles.update(c, Arc::new(tile_from(new_pixels)))`. Before step 6, if the
   result would make `non_empty_tile_count()` exceed `MAX_TILES_PER_BUFFER`, return
   `raster.tile_limit_exceeded`.

Cost: one payload copy (at most 16 384 bytes) and O(log n) node updates, where n is the number of
stored tiles. Every other tile is the same tile value as in the input (equal content hash); the emitted representation
holds it once (ADR-0015).

The block below restates `set` of this section. The accessors `pixel_buffer.rgba_of`, `pixel_buffer.gray_of` and `pixel_buffer.index_of` read a value of another mode as the empty value of the requested mode (only where a decision row has refused the mismatch first: `err:draw.color_mode_mismatch`, `err:override.pixel_mode_mismatch`): transparent black, the transparent gray `Gray8(0, 0)`, and palette index 0. A tile absent from `tiles` reads as the empty value of the buffer's mode (`ras.pixel_at`), so `pixel_buffer.set` of a pixel whose tile is absent takes the `None()` branch of `map.find`. A tile can become empty only by writing the empty value, so step 6
compares the tile with the empty tile only then (WG-6867: the comparison of all 4096 pixels on every write was most of
the cost of a stroke). Step 1 (the variant check) and the coordinate range are the callers'
precondition in the drawing pipeline (`stroke-model.md` §4, where every written pixel is inside the canvas). The tile
limit of step 6 is not in the block: no drawing error code is stated for it (ledger WG-6781-C, question 6).

```noema pixel_buffer.set
def pixel_buffer.zero_rgba :: int -> rgba8.
pixel_buffer.zero_rgba(K) := Rgba8(0, 0, 0, 0).

def pixel_buffer.zero_gray :: int -> gray8.
pixel_buffer.zero_gray(K) := Gray8(0, 0).

def pixel_buffer.empty_index :: palette_index -> int -> palette_index.
pixel_buffer.empty_index(T, K) := T.

def pixel_buffer.tile_empty :: color_mode -> tile.
pixel_buffer.tile_empty(M) :=
    case(M, [ Rgba() => Rgba(array.tabulate(4096, pixel_buffer.zero_rgba)),
              Grayscale() => Gray(array.tabulate(4096, pixel_buffer.zero_gray)),
              Indexed(T) => Indexed(array.tabulate(4096, pixel_buffer.empty_index(T))) ]).

def pixel_buffer.rgba_of :: pixel_value -> rgba8.
pixel_buffer.rgba_of(V) := case(V, [ Rgba(C) => C, _ => Rgba8(0, 0, 0, 0) ]).

def pixel_buffer.gray_of :: pixel_value -> gray8.
pixel_buffer.gray_of(V) := case(V, [ Gray(C) => C, _ => Gray8(0, 0) ]).

def pixel_buffer.index_of :: pixel_value -> palette_index.
pixel_buffer.index_of(V) := case(V, [ Indexed(I) => I, _ => PaletteIndex(0) ]).

def pixel_buffer.tile_with :: tile -> int -> pixel_value -> tile.
pixel_buffer.tile_with(T, I, V) :=
    case(T, [ Rgba(Px) => Rgba(array.set(Px, I, pixel_buffer.rgba_of(V))),
              Gray(Gr) => Gray(array.set(Gr, I, pixel_buffer.gray_of(V))),
              Indexed(Ix) => Indexed(array.set(Ix, I, pixel_buffer.index_of(V))) ]).

def pixel_buffer.set_in :: pixel_buffer -> tile_coord -> int -> pixel_value -> option(tile) -> pixel_buffer.
pixel_buffer.set_in(B, TC, I, V, Old) :=
    M is mode(B),
    New is pixel_buffer.tile_with(case(Old, [ Some(T) => T, None() => pixel_buffer.tile_empty(M) ]), I, V),
    ( V == color_mode.empty_value(M) and New == pixel_buffer.tile_empty(M) -> PixelBuffer(M, width(B), height(B), map.remove(tiles(B), TC))
    ; PixelBuffer(M, width(B), height(B), map.insert(tiles(B), TC, New)) ).

def pixel_buffer.set :: pixel_buffer -> int -> int -> pixel_value -> pixel_buffer.
pixel_buffer.set(B, X, Y, V) :=
    Cv is colour.canonical_pixel(V),
    TC is TileCoord(ras.tile_x(X), ras.tile_y(Y)),
    ( ras.pixel_at(B, X, Y) == Cv -> B
    ; pixel_buffer.set_in(B, TC, ras.local_index(X, Y), Cv, map.find(tiles(B), TC)) ).
```

### 8.3 Region fill

`fill_rect(r, v)` validates `r` and `v` as in §7, and returns `raster.out_of_bounds` when `r` is not inside `0 .. width` by
`0 .. height` of `self` (ADR-1171 decision D6; the rectangle is refused, not clipped). Then, before any tile is built, it computes the number of tiles
intersecting `r`: `(tx1 - tx0 + 1) * (ty1 - ty0 + 1)`, where `tx0 = floor(r.x / 64)`, `tx1 = floor((r.x + r.w - 1) / 64)`
and likewise for y, computed in `i64`. If `v` is non-empty, every intersecting tile becomes non-empty, so the result
stores at least that many tiles; when that count exceeds `MAX_TILES_PER_BUFFER` the call returns
`raster.tile_limit_exceeded` with no tile built (AC-RAS-003.3). If `v` is the empty value, the result never stores more
tiles than the input, so the post-check of §8.2 suffices. It then visits the tiles intersecting `r` in ascending
`TileCoord` order. For each intersecting tile it builds one new tile (one copy-on-write per tile):

- A tile fully covered by `r`, filled with the empty value, is removed.
- A tile fully covered by `r`, filled with a non-empty value, is created directly without reading the
  old tile.
- A partially covered tile copies the old tile (or the empty value when absent) and writes the covered
  pixels.

Tiles outside `r` are shared with the input. The tile limit of §8.2 applies to the result.

### 8.4 Bounds

`bounds()` scans the stored tiles in ascending `TileCoord` order. For each tile it finds the minimum and
maximum local coordinates of pixels that differ from the empty value and converts them to pixel
coordinates. The result is `[min_x, max_x + 1) x [min_y, max_y + 1)` over all tiles. INV-RAS-001
guarantees each stored tile has at least one non-empty pixel, so `bounds` is `None` only for an empty
buffer. The cost is O(N * 4096) for N stored tiles in the worst case. An implementation may stop
scanning a tile's pixels early when it has found the tile's extremes, but the result must be identical.

### 8.5 Raw import and export

`from_raw(mode, w, h, bytes)`, in this order:

1. If `w == 0` or `h == 0`, return `raster.invalid_rect`.
2. If `w > 65 535` or `h > 65 535`, return `raster.dimension_limit`.
3. If `bytes.len() != w * h * mode.bytes_per_pixel()` (computed in `u64`), return
   `raster.buffer_length_mismatch`.
4. Occupancy scan, no tile payload allocated: let `tw = ceil(w / 64)`, `th = ceil(h / 64)`. Allocate one flag per
   tile position (`tw * th` flags, at most 1 048 576 bytes). For each pixel of the input in row-major order, canonicalise
   its value; if it is not the empty value, set the flag of its tile. Count the set flags.
5. If the count exceeds `MAX_TILES_PER_BUFFER`, return `raster.tile_limit_exceeded`. No tile has been built.
6. Build one tile for each set flag, reading the canonical pixel values of step 4. Tiles containing only the empty
   value are never created.

Cost O(w * h) for the scan and the build. The order means a short byte slice is rejected at step 3, and a raw image that
needs more than `MAX_TILES_PER_BUFFER` tiles is rejected at step 5 before the first payload is allocated (AC-RAS-006.4).

`to_raw(r)`: validates `r` (`raster.invalid_rect`) and the dimensions (`raster.dimension_limit`) and the byte area
(`raster.area_limit_exceeded`, §7), then produces `r.w * r.h * bytes_per_pixel` bytes in row-major order from the
top-left pixel of `r`. Absent tiles produce the empty value's bytes. Cost O(r.w * r.h).

### 8.6 Serialisation for persistence

A buffer is serialised as a postcard value (serde, ordered maps only; ADR-0006) of this shape:

```rust
#[derive(Serialize, Deserialize)]
struct PixelBufferRecord {
    mode: ColorMode,                    // variant tag and transparent index for Indexed
    width: u32,                         // ADR-1171, decision D2
    height: u32,
    tiles: Vec<(TileCoord, Vec<u8>)>,  // ascending by TileCoord; payload is the raw row-major bytes of the tile
}
```

The payload of each tile is the 4096 pixels of the tile in row-major order, with the byte layout of
§7. Deserialisation checks, in this order, and rejects on the first failure:

| Check | Error |
|---|---|
| `tiles.len() > MAX_TILES_PER_BUFFER` | `raster.tile_limit_exceeded` |
| A payload length is not `4096 * bytes_per_pixel` | `raster.buffer_length_mismatch` |
| A coordinate is outside the coordinate range | `raster.coord_out_of_range` |
| Coordinates are not strictly ascending | `raster.record_not_canonical` |
| A tile has only empty pixels | `raster.record_not_canonical` |
| A tile holds a non-empty pixel outside `0 .. width` by `0 .. height` | `err:validate.non_canonical` (ADR-1171 decision D6) |

The checks run in this order so that the count and the payload lengths are verified before any tile is
allocated. `raster.record_not_canonical` is a `raster` code (`errors.md`); the persistence layer maps
it to its validation error (PER owns that mapping). The size check is the one row that returns
`err:validate.non_canonical` directly, the code the decoder raises for bytes that are not canonical
(`data-model/serialization.md` section 2); it is not a `raster` code and is not listed in `errors.md`.

## 9. Algorithms

Tile lookup, insertion and removal are `imbl::OrdMap` operations, O(log n). Pixel access is O(1) after
lookup. A structural update copies the path from the root to the changed node; every other node and
every other tile is held once and shared by the result (ADR-0009, ADR-0350).

## 10. State transitions

`PixelBuffer` has no state transitions. Every change produces a new value. Undo is provided by PER
revisions that reference the previous buffer by content hash; RAS keeps no undo stack. A document
that stores a buffer reaches the previous buffer by its revision, never by mutation.

## 11. Mathematical semantics

- A buffer is a function `pixel coordinates -> values of its mode`. Outside stored tiles the function
  returns the empty value. Inside the coordinate range the function is total.
- Two buffers are equal (`==`) if and only if they have the same mode and are equal as functions on the
  whole coordinate range. INV-RAS-001 makes the stored representation canonical, so derived `PartialEq`
  on `PixelBuffer` implements this equality.
- `bounds` returns the smallest half-open rectangle that contains every pixel whose value is not the
  empty value.

## 12. Invariants

#### INV-RAS-001 — Canonical sparsity
- **Statement:** No stored tile has every one of its 4096 pixels equal to the empty value of the buffer's mode.
- **Verification:** property

```formal
statement := all(B, pixel_buffer, all(TC, tile_coord,
        holds(map.has(tiles(B), TC)) => holds(map.get(tiles(B), TC) \== pixel_buffer.tile_empty(mode(B))))).
evidence := universal.
```

#### INV-RAS-002 — Tile shape
- **Statement:** Every stored tile is a `Tile` of the buffer's mode with exactly `TILE_PIXELS` pixels, and its key `TileCoord` maps every one of its pixels inside `[PIXEL_COORD_MIN, PIXEL_COORD_MAX]`.
- **Verification:** property

```formal
statement := all(B, pixel_buffer, all(TC, tile_coord,
        holds(map.has(tiles(B), TC))
        => holds(pixel_buffer.tile_kind(map.get(tiles(B), TC)) == pixel_buffer.mode_kind(mode(B))
                 and pixel_buffer.tile_pixel_count(map.get(tiles(B), TC)) == 4096
                 and limit.pixel_coord_min =< tile_x(TC) * 64 and tile_x(TC) * 64 + 63 =< limit.pixel_coord_max
                 and limit.pixel_coord_min =< tile_y(TC) * 64 and tile_y(TC) * 64 + 63 =< limit.pixel_coord_max))).
evidence := universal.
```

#### INV-RAS-003 — Immutability
- **Statement:** No function in §7 mutates a buffer or a tile. After any call returns, every input compares equal (`==`) to its value before the call.
- **Verification:** property

```formal
statement := all(C, ras.buffer_function_call,
        holds(raster.call_inputs_after(C) == raster.call_inputs_before(C))).
evidence := universal.
```

#### INV-RAS-004 — Sharing
- **Statement:** `set`, `with_tile` and `fill_rect` change only tiles whose pixels they write. Every other tile in the result has the same content hash as the tile at the same `TileCoord` in the input, or is absent in both.
- **Verification:** property

```formal
statement := all(C, ras.write_call, all(TC, tile_coord,
        holds(\+ pixel_buffer.call_writes_tile(C, TC))
        => holds(((\+ map.has(tiles(input_buffer(C)), TC)) and (\+ map.has(tiles(result.ok(raster.write_call_result(C))), TC)))
                 or (map.has(tiles(input_buffer(C)), TC) and map.has(tiles(result.ok(raster.write_call_result(C))), TC)
                     and pixel_buffer.tile_hash(map.get(tiles(input_buffer(C)), TC)) == pixel_buffer.tile_hash(map.get(tiles(result.ok(raster.write_call_result(C))), TC)))))).
evidence := universal.
```

## 13. Error behaviour

Every function in §7 returns a typed `Err` from `errors.md` on invalid input. No function panics on any
input. Partial results are never returned: a call that fails returns no buffer.

## 14. Edge cases

- Coordinates at `PIXEL_COORD_MIN` and `PIXEL_COORD_MAX` are valid (§8.1).
- Writing the empty value to an absent tile returns the same buffer (§8.2 step 4).
- Writing a value that makes a tile all-empty removes the tile, so `bounds`, `non_empty_tile_count`
  and equality stay canonical.
- `fill_rect` with `w == 0` or `h == 0` returns `raster.invalid_rect`; it is not a no-op.
- `from_raw` with `w == 0` returns `raster.invalid_rect`; with `w > 65 535` returns
  `raster.dimension_limit`.
- A rectangle that ends exactly at `PIXEL_COORD_MAX` is valid; one that ends one pixel beyond is not.

## 15. Resource constraints

| Resource | Limit | Enforced by |
|---|---|---|
| Stored tiles per buffer | 65 536 | `with_tile`, `set`, `fill_rect`, `from_raw`, deserialisation |
| Pixel coordinate range | `[-2^30, 2^30 - 1]` | every coordinate-taking function |
| Tile payload | 16 384 bytes (RGBA), 8 192 (Grayscale), 4 096 (Indexed) | fixed by type |
| Raw dimension per axis | 1 to 65 535 | `from_raw` (minimum 1), `to_raw` (maximum) |
| Raw output bytes | 2^28 (`RAW_BYTES_MAX`) | `to_raw`, before allocation (`raster.area_limit_exceeded`) |
| Occupancy flags in `from_raw` | at most 1 048 576 | `from_raw` step 4 |
| Mask and fill area | 2^28 pixels | `fill-and-masks.md` §15 |

## 16. Platform considerations

Layout is defined by bytes, not by Rust struct layout. `to_raw`, the persisted record and the tile
payloads do not depend on endianness because every field is one byte. Pointer width does not change
any result. On wasm32, memory use is bounded by the 4 GiB address space and the 1 GiB tile limit per
buffer, and the tile count is checked before any allocation.

## 17. Security considerations

Deserialised buffers, raw bytes and command coordinates are untrusted. Every limit of §15 is checked
before the allocation it guards. Coordinates from commands are range-checked before any arithmetic
that could overflow; `RasterRect` end coordinates are computed in `i64`.

## 18. Interaction behaviour

Not applicable: RAS defines no user interface. Pixel buffers reach the user through ASE tools and the
viewport (UI, REN).

## 19. Testing requirements

Tests are listed in `testing.md` (`TEST-RAS-001` to `TEST-RAS-006`).

## 20. Acceptance criteria

### REQ-RAS-001 — Tile grid and coordinate mapping

- **Statement:** Every pixel buffer is partitioned into 64 by 64 tiles addressed by `TileCoord`. The mapping from pixel coordinates to tile and local coordinates uses floor division, so negative coordinates map correctly.
- **Priority:** must

#### AC-RAS-001.1 — Coordinate mapping is exact over the full range

- **Criterion:** For every integer `x` in `[-200, 200]` and for every `x` in `{PIXEL_COORD_MIN, PIXEL_COORD_MIN + 1, PIXEL_COORD_MAX - 1, PIXEL_COORD_MAX}`, `tx * 64 + lx == x`, `0 <= lx <= 63`, and `tx == floor(x / 64)`, using exact integer arithmetic. Every checked value matches.
- **Verification:** exhaustive
- **Class:** exact

```formal
statement := all(X, int,
        holds((-200 =< X and X =< 200) or X == limit.pixel_coord_min or X == limit.pixel_coord_min + 1 or X == limit.pixel_coord_max - 1 or X == limit.pixel_coord_max)
        => holds(raster.tile_coord_of(X) * 64 + raster.local_coord_of(X) == X
                 and 0 =< raster.local_coord_of(X) and raster.local_coord_of(X) =< 63
                 and raster.tile_coord_of(X) == ras.floor_div(X, 64))).
evidence := exhaustive.
```

#### AC-RAS-001.2 — Tile size constants

- **Criterion:** `TILE_SIDE == 64`, `TILE_PIXELS == 4096`, and the size of an RGBA tile payload is exactly 16 384 bytes.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(limit.tile_side == 64 and limit.tile_pixels == 4096 and pixel_buffer.tile_payload_bytes(Rgba()) == 16384).
evidence := concrete.
```

### REQ-RAS-002 — Sparse storage with canonical empty tiles

- **Statement:** A buffer stores only tiles that contain at least one non-empty pixel. Absent tiles read as the empty value, and no stored tile is all-empty.
- **Priority:** must

#### AC-RAS-002.1 — Reading absent tiles

- **Criterion:** On an empty buffer of each mode, `get` returns the empty value for 10 000 coordinates drawn by `draw_u64` with seed `0x5241_5300_0000_0001` (ADR-0012, contracts.md §12) mapped into the coordinate range, and `non_empty_tile_count() == 0`.
- **Verification:** property
- **Class:** exact

```formal
statement := (all(C, ras.empty_buffer_coordinate,
        holds(ras.pixel_at(PixelBuffer(coordinate_mode(C), map.empty()), cx(C), cy(C)) == color_mode.empty_value(coordinate_mode(C)))))
    & (all(M, color_mode, holds(pixel_buffer.non_empty_tile_count(PixelBuffer(M, map.empty())) == 0))).
evidence := [sampled(gen.EmptyBufferCoordinate, 10000, "0x5241_5300_0000_0001"), universal].
```

#### AC-RAS-002.2 — Erasing a pixel removes its tile

- **Criterion:** After writing a non-empty value to an absent tile and then writing the empty value to the same pixel, the result compares equal (`==`) to the original empty buffer and `non_empty_tile_count()` is 0.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.write_case,
        holds(pixel_value_matches_mode(written_value(Q), coordinate_mode(Q)) and written_value(Q) \== color_mode.empty_value(coordinate_mode(Q)))
        => holds(pixel_buffer.set(pixel_buffer.set(PixelBuffer(coordinate_mode(Q), map.empty()), at_x(Q), at_y(Q), written_value(Q)), at_x(Q), at_y(Q), color_mode.empty_value(coordinate_mode(Q)))
                 == PixelBuffer(coordinate_mode(Q), map.empty())
                 and pixel_buffer.non_empty_tile_count(pixel_buffer.set(pixel_buffer.set(PixelBuffer(coordinate_mode(Q), map.empty()), at_x(Q), at_y(Q), written_value(Q)), at_x(Q), at_y(Q), color_mode.empty_value(coordinate_mode(Q)))) == 0)).
evidence := universal.
```

### REQ-RAS-003 — Immutable tiles with structural sharing on edit

- **Statement:** Tiles are immutable `Arc<Tile>` values. An edit copies only the tile it writes and the path of the tile map. Every other tile is shared with the input value.
- **Priority:** must

#### AC-RAS-003.1 — Single-pixel edit shares all other tiles

- **Criterion:** For a buffer with 1 000 stored tiles, `set` changes exactly one tile. For every `TileCoord` other than the written one, `result.tile(c)` and `input.tile(c)` are both `None`, or both `Some` with equal content hashes (the same tile value).
- **Verification:** property
- **Class:** exact

```formal
statement := all(Q, ras.set_case,
        holds(map.size(tiles(target_buffer(Q))) == 1000)
        => (all(TC, tile_coord,
              holds(TC \== TileCoord(ras.tile_x(at_x(Q)), ras.tile_y(at_y(Q))))
              => holds(((\+ map.has(tiles(target_buffer(Q)), TC)) and (\+ map.has(tiles(pixel_buffer.set(target_buffer(Q), at_x(Q), at_y(Q), written_value(Q))), TC)))
                       or (map.has(tiles(target_buffer(Q)), TC) and map.has(tiles(pixel_buffer.set(target_buffer(Q), at_x(Q), at_y(Q), written_value(Q))), TC)
                           and pixel_buffer.tile_hash(map.get(tiles(target_buffer(Q)), TC)) == pixel_buffer.tile_hash(map.get(tiles(pixel_buffer.set(target_buffer(Q), at_x(Q), at_y(Q), written_value(Q))), TC))))))
            & (holds(ras.pixel_at(target_buffer(Q), at_x(Q), at_y(Q)) \== colour.canonical_pixel(written_value(Q)))
               => holds(map.get(tiles(target_buffer(Q)), TileCoord(ras.tile_x(at_x(Q)), ras.tile_y(at_y(Q)))) \== map.get(tiles(pixel_buffer.set(target_buffer(Q), at_x(Q), at_y(Q), written_value(Q))), TileCoord(ras.tile_x(at_x(Q)), ras.tile_y(at_y(Q))))))).
evidence := sampled(gen.BufferWith1000Tiles, 1000).
```

#### AC-RAS-003.3 — Fill tile count is checked before any tile is built

- **Criterion:** `fill_rect` of `RasterRect { x: 0, y: 0, w: 65 535 * 64, h: 65 535 * 64 }` on an empty buffer of that size (`65 535 * 64` by `65 535 * 64` pixels, so the rectangle is inside the buffer and intersects 65 535 x 65 535 tiles, which exceeds `MAX_TILES_PER_BUFFER`) with a non-empty value returns `raster.tile_limit_exceeded`, and a counting allocator records zero tile payload allocations. The same rectangle filled with the empty value on that empty buffer returns the empty buffer.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(raster.fill_rect(PixelBuffer(Rgba(), 4194240, 4194240, map.empty()), RasterRect(0, 0, 4194240, 4194240), Rgba(Rgba8(255, 255, 255, 255))) == Err("raster.tile_limit_exceeded")
                   and raster.fill_rect_payload_allocations(PixelBuffer(Rgba(), 4194240, 4194240, map.empty()), RasterRect(0, 0, 4194240, 4194240), Rgba(Rgba8(255, 255, 255, 255))) == 0
                   and raster.fill_rect(PixelBuffer(Rgba(), 4194240, 4194240, map.empty()), RasterRect(0, 0, 4194240, 4194240), color_mode.empty_value(Rgba())) == Ok(PixelBuffer(Rgba(), 4194240, 4194240, map.empty()))).
evidence := concrete.
```

#### AC-RAS-003.2 — Copy cost bounded to the touched tile

- **Criterion:** A sequence of 1 000 `set` calls inside one tile allocates at most 1 000 tile payloads of 16 384 bytes, one per call, and copies no other tile payload. Measured with a counting allocator in the test harness.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Q, ras.set_sequence_case,
        holds(array.len(calls(Q)) == 1000 and ras.set_calls_within_one_tile(calls(Q)))
        => holds(raster.payload_allocations(Q) =< 1000
                 and raster.allocation_payload_bytes(Q) == 16384
                 and raster.payload_copies_of_other_tiles(Q) == 0)).
evidence := universal.
```

### REQ-RAS-004 — Pure pixel operations with typed errors

- **Statement:** The functions of §7 are pure. Every failure is one of the typed codes of `errors.md`, and no input causes a panic.
- **Priority:** must

#### AC-RAS-004.1 — Fuzzed inputs never panic

- **Criterion:** 10 000 000 fuzz iterations with random modes, coordinates (including `i32::MIN` and `i32::MAX`), rectangles (including zero sizes and sizes that overflow `i32` when added to the origin) and byte lengths each return `Ok` or a typed `Err`, with zero panics.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := all(F, ras.fuzz_call,
        holds((result.is_ok(raster.call(F)) or array.any(ras.section_8_codes(), str.same(ras_error.code(result.error(raster.call(F))))))
              and (\+ raster.panics(raster.call(F))))).
evidence := sampled(gen.PixelBufferFuzzInput, 10000000).
```

#### AC-RAS-004.2 — Out-of-range coordinates are rejected

- **Criterion:** `get(PIXEL_COORD_MAX + 1, 0)` and `set(0, PIXEL_COORD_MIN - 1, v)` return `raster.coord_out_of_range`. `get(PIXEL_COORD_MAX, PIXEL_COORD_MIN)` returns the empty value.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, color_mode, all(V, pixel_value,
        holds(raster.get(PixelBuffer(M, map.empty()), limit.pixel_coord_max + 1, 0) == Err("raster.coord_out_of_range")
              and raster.set(PixelBuffer(M, map.empty()), 0, limit.pixel_coord_min - 1, V) == Err("raster.coord_out_of_range")
              and raster.get(PixelBuffer(M, map.empty()), limit.pixel_coord_max, limit.pixel_coord_min) == Ok(color_mode.empty_value(M))))).
evidence := universal.
```

### REQ-RAS-005 — Canonical persisted record

- **Statement:** A buffer serialises to the `PixelBufferRecord` of §8.6 in canonical form. Deserialisation rejects every non-canonical or out-of-limit record with the code named in §8.6.
- **Priority:** must

#### AC-RAS-005.1 — Round trip is byte-identical

- **Criterion:** For 1 000 random buffers (each mode, 0 to 500 stored tiles), `serialize(deserialize(serialize(b)))` equals `serialize(b)` byte for byte, and `deserialize(serialize(b)) == b`.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [random_buffers(1000, modes([Rgba(), Grayscale(), Indexed(PaletteIndex(0))]), stored_tiles(0, 500))].
forward := [serialize(B)].
backward := [deserialize(Bytes)].
samples := 1000.
expect := [serialize(result.ok(deserialize(serialize(B)))) == serialize(B), deserialize(serialize(B)) == Ok(B)].
```

#### AC-RAS-005.2 — Rejection of malformed records

- **Criterion:** Each of the malformed records of §8.6 (unsorted tiles, a duplicate coordinate, an all-empty tile, a payload one byte short, and 65 537 tiles) is rejected with the code named in §8.6 in 100% of 500 generated records of each kind.
- **Verification:** fuzz
- **Class:** exact

```formal
statement := (all(Q, ras.malformed_record_case, holds(raster.deserialize(record_bytes(Q)) == Err("raster.record_not_canonical"))))
    & (all(Q, ras.malformed_record_case, holds(raster.deserialize(record_bytes(Q)) == Err("raster.record_not_canonical"))))
    & (all(Q, ras.malformed_record_case, holds(raster.deserialize(record_bytes(Q)) == Err("raster.record_not_canonical"))))
    & (all(Q, ras.malformed_record_case, holds(raster.deserialize(record_bytes(Q)) == Err("raster.buffer_length_mismatch"))))
    & (all(Q, ras.malformed_record_case, holds(raster.deserialize(record_bytes(Q)) == Err("raster.tile_limit_exceeded")))).
evidence := [sampled(gen.MalformedRecord(unsorted), 500), sampled(gen.MalformedRecord(duplicate_coordinate), 500), sampled(gen.MalformedRecord(all_empty_tile), 500), sampled(gen.MalformedRecord(payload_one_byte_short), 500), sampled(gen.MalformedRecord(tiles_65537), 500)].
```

### REQ-RAS-006 — Raw import and export

- **Statement:** Buffers import from and export to row-major raw bytes in each mode's byte layout, with canonicalisation on import.
- **Priority:** must

#### AC-RAS-006.1 — Raw round trip with canonicalisation

- **Criterion:** For random raw images of sizes 1x1 to 300x300 in each mode, `to_raw(from_raw(bytes))` equals `bytes` after canonicalisation: a transparent pixel with non-zero colour becomes the empty value's bytes, and no other byte changes.
- **Verification:** round-trip
- **Class:** exact

```test
kind := round_trip.
given := [random_raw_images(sizes_from_to(1, 1, 300, 300), modes([Rgba(), Grayscale(), Indexed(PaletteIndex(0))]))].
forward := [from_raw(Mode, W, H, Bytes)].
backward := [to_raw(Buffer, RasterRect(0, 0, W, H))].
expect := [to_raw(result.ok(from_raw(Mode, W, H, Bytes)), RasterRect(0, 0, W, H)) == Ok(raster.canonicalise_raw(Mode, Bytes))].
```

#### AC-RAS-006.3 — to_raw area limit is checked before allocation

- **Criterion:** `to_raw(RasterRect { x: 0, y: 0, w: 65 535, h: 65 535 })` returns `raster.area_limit_exceeded` in each of Rgba, Grayscale and Indexed, with a counting allocator recording zero bytes allocated. `to_raw` of a 16 384 x 16 384 Rgba rectangle (2^30 bytes) returns `raster.area_limit_exceeded`; of a 8 192 x 8 192 Rgba rectangle (2^28 bytes) returns a vector of exactly 2^28 bytes.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(B, pixel_buffer,
        holds(raster.to_raw(B, RasterRect(0, 0, 65535, 65535)) == Err("raster.area_limit_exceeded")
              and raster.to_raw_allocated_bytes(B, RasterRect(0, 0, 65535, 65535)) == 0)
        & (holds(mode(B) == Rgba())
           => holds(raster.to_raw(B, RasterRect(0, 0, 16384, 16384)) == Err("raster.area_limit_exceeded")
                    and array.len(result.ok(raster.to_raw(B, RasterRect(0, 0, 8192, 8192)))) == 268435456))).
evidence := universal.
```

#### AC-RAS-006.4 — from_raw tile count is checked before any tile is built

- **Criterion:** `from_raw` of a Grayscale image of 65 535 x 65 535 pixels whose every pixel is non-empty (1 024 x 1 024 = 1 048 576 tiles, more than `MAX_TILES_PER_BUFFER`) returns `raster.tile_limit_exceeded` with zero tile payload allocations recorded. An image of the same size with every pixel empty returns an empty buffer.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(Bytes, array(u8),
        (holds(array.len(Bytes) == 65535 * 65535 * 2 and pixel_buffer.raw_empty_pixel_count(Grayscale(), Bytes) == 0))
        => holds(raster.from_raw(Grayscale(), 65535, 65535, Bytes) == Err("raster.tile_limit_exceeded")
                 and raster.from_raw_payload_allocations(Grayscale(), 65535, 65535, Bytes) == 0))
    & all(Bytes, array(u8),
        (holds(array.len(Bytes) == 65535 * 65535 * 2 and pixel_buffer.raw_empty_pixel_count(Grayscale(), Bytes) == 65535 * 65535))
        => holds(raster.from_raw(Grayscale(), 65535, 65535, Bytes) == Ok(PixelBuffer(Grayscale(), map.empty())))).
evidence := [universal, universal].
```

#### AC-RAS-006.2 — Length mismatch rejected

- **Criterion:** `from_raw` with a byte length differing by one byte from `w * h * bpp` returns `raster.buffer_length_mismatch` for every size in 1x1 to 64x64.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(M, color_mode, all(W, int, all(H, int,
        holds(1 =< W and W =< 64 and 1 =< H and H =< 64)
        => holds(raster.from_raw(M, W, H, array.make(W * H * raster.bytes_per_pixel(M) + 1, 0)) == Err("raster.buffer_length_mismatch")
                 and raster.from_raw(M, W, H, array.make(W * H * raster.bytes_per_pixel(M) - 1, 0)) == Err("raster.buffer_length_mismatch"))))).
evidence := exhaustive.
```

## Edge notes for the implementer

- `imbl::OrdMap` is the only tile container (ADR-0009). Do not use `HashMap`.
- Tile payloads are boxed arrays inside `Arc`. A tile is never a `Vec` of unknown length.

## References

- imbl crate documentation (persistent ordered collections), https://docs.rs/imbl.
- ADR-0006, ADR-0009, ADR-0012, ADR-0350 in `spec/decisions/`.
